import type { APIRoute } from 'astro';
import { recordWatchMetric } from '../../../lib/db';
import { getCorsHeaders, handleOptions } from '../../../lib/cors';
import { resolveSyncContext } from '../../../lib/familyContext';

const MAX_BATCH = 500;

const clampSeconds = (value: unknown) => Math.max(0, Math.min(86400, Math.floor(Number(value) || 0)));

/** Device clocks can be wrong or missing; an unusable time becomes "now" instead of failing the batch. */
function toIsoTime(value: unknown): string {
  const time = new Date(typeof value === 'number' || typeof value === 'string' ? value : Date.now());
  const ms = time.getTime();
  return (Number.isNaN(ms) || ms > Date.now() + 86_400_000 ? new Date() : time).toISOString();
}

export const OPTIONS: APIRoute = async ({ request }) => {
  return handleOptions(request, ['POST', 'OPTIONS']);
};

export const POST: APIRoute = async (context) => {
  const corsHeaders = getCorsHeaders(context.request, { methods: ['POST', 'OPTIONS'], isStateChanging: true });

  // 1. Authenticate: Requires paired device token OR authenticated parent session
  const { ctx, errorResponse } = await resolveSyncContext(context);
  if (errorResponse || !ctx) {
    return (
      errorResponse ||
      new Response(
        JSON.stringify({ error: 'unauthorized', message: 'Device authentication or parent session required' }),
        {
          status: 401,
          headers: {
            'Content-Type': 'application/json',
            'Cache-Control': 'no-store',
            ...corsHeaders,
          },
        }
      )
    );
  }

  const isDevice = ctx.kind === 'device';
  const db = ctx.db;

  try {
    const body = (await context.request.json().catch(() => ({}))) as Record<string, any>;

    // 2. Support batch sync for local-first clients
    if (Array.isArray(body.events)) {
      if (body.events.length === 0) {
        return new Response(JSON.stringify({ success: true, synced_count: 0, synced_ids: [] }), {
          status: 200,
          headers: { 'Content-Type': 'application/json', ...corsHeaders },
        });
      }

      if (body.events.length > MAX_BATCH) {
        return new Response(JSON.stringify({ error: 'bad_request', message: `At most ${MAX_BATCH} events per batch` }), {
          status: 400,
          headers: { 'Content-Type': 'application/json', ...corsHeaders },
        });
      }

      // Check all events have non-empty string video_id
      for (const ev of body.events) {
        if (!ev || typeof ev.video_id !== 'string' || !ev.video_id.trim()) {
          return new Response(
            JSON.stringify({ error: 'bad_request', message: 'All batch events must provide a valid video_id' }),
            {
              status: 400,
              headers: { 'Content-Type': 'application/json', ...corsHeaders },
            }
          );
        }
      }

      // Validate every video_id against this family's videos table
      const uniqueVideoIds = Array.from(
        new Set(body.events.map((ev: any) => String(ev.video_id).trim()))
      );

      // D1 allows 100 bound parameters per statement; each ID is bound twice plus the family ID
      const existingRows: any[] = [];
      for (let i = 0; i < uniqueVideoIds.length; i += 45) {
        const chunk = uniqueVideoIds.slice(i, i + 45);
        const placeholders = chunk.map(() => '?').join(',');
        const found = await db
          .prepare(`SELECT id, youtube_id FROM videos WHERE family_id = ? AND (id IN (${placeholders}) OR youtube_id IN (${placeholders}))`)
          .bind(ctx.familyId, ...chunk, ...chunk)
          .all();
        existingRows.push(...((found?.results as any[]) || []));
      }

      const validIdSet = new Set<string>();
      const ytToRowId = new Map<string, string>();
      for (const row of existingRows) {
        if (row.id) validIdSet.add(row.id);
        if (row.youtube_id) {
          validIdSet.add(row.youtube_id);
          ytToRowId.set(row.youtube_id, row.id);
        }
      }

      // Older devices send profile ids that only exist on the phone; those count for the paired child
      const profileRows = await db.prepare('SELECT id FROM child_profiles WHERE family_id = ?').bind(ctx.familyId).all();
      const familyProfiles = new Set((profileRows.results || []).map((r: any) => String(r.id)));
      const fallbackProfile = isDevice ? ctx.profileId : 'kids_all';

      const syncedIds: string[] = [];
      const pending: { id?: string; statements: any[] }[] = [];
      let skippedCount = 0;

      for (const ev of body.events) {
        const rawVId = String(ev.video_id).trim();
        const secs = clampSeconds(ev.seconds_watched);

        // Videos no longer in the catalog are never recorded, but they are acknowledged:
        // rejecting the batch would make the device resend it forever and block newer events.
        if (!validIdSet.has(rawVId) || secs <= 0) {
          if (!validIdSet.has(rawVId)) skippedCount++;
          if (ev.id) syncedIds.push(ev.id);
          continue;
        }
        const vId = ytToRowId.get(rawVId) || rawVId;
        const dId = isDevice ? ctx.deviceId : String(ev.device_id || 'kids_tablet');
        const pId = familyProfiles.has(String(ev.profile_id)) ? String(ev.profile_id) : fallbackProfile;
        const duration = clampSeconds(ev.video_duration);
        const completionRate = duration > 0 ? Math.min(1, Number((secs / duration).toFixed(3))) : 0;
        const isCompleted = ev.is_completed || (duration > 0 && secs >= 0.75 * duration) ? 1 : 0;
        const isSkipped = ev.is_skipped || secs < 10 ? 1 : 0;
        const eventAt = toIsoTime(ev.watched_at);
        // Scoped to the device, so two phones can't produce the same event id
        const eventId = ev.id ? `${dId}:${ev.id}` : 'ev_' + crypto.randomUUID();

        const statements = [
          db
            .prepare(
              `INSERT INTO watch_events (
                id, family_id, video_id, device_id, profile_id, seconds_watched,
                video_duration, completion_rate, is_completed, is_skipped, event_at
              ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
              ON CONFLICT(id) DO NOTHING`
            )
            .bind(eventId, ctx.familyId, vId, dId, pId, secs, duration, completionRate, isCompleted, isSkipped, eventAt),
          // changes() is 0 when the event above was already stored, so a resend never counts twice
          db
            .prepare(
              `UPDATE videos SET views = COALESCE(views, 0) + 1, watch_seconds = COALESCE(watch_seconds, 0) + ?
               WHERE id = ? AND family_id = ? AND changes() > 0`
            )
            .bind(secs, vId, ctx.familyId),
        ];
        if (isDevice && familyProfiles.has(pId)) {
          statements.push(
            db
              .prepare(
                `INSERT OR REPLACE INTO device_profile_links (device_id, profile_id, is_active, last_switched_at)
                 VALUES (?, ?, 1, ?)`
              )
              .bind(dId, pId, eventAt)
          );
        }
        pending.push({ id: ev.id, statements });
      }

      // Each batch is one transaction. Only what was really saved is acknowledged; the device resends the rest.
      let failed = false;
      for (let i = 0; i < pending.length; i += 25) {
        const chunk = pending.slice(i, i + 25);
        try {
          await db.batch(chunk.flatMap((p) => p.statements));
          for (const p of chunk) if (p.id) syncedIds.push(p.id);
        } catch (err) {
          failed = true;
          console.error('Batch watch sync error:', err);
        }
      }

      const nothingSaved = failed && syncedIds.length === 0;
      return new Response(
        JSON.stringify({
          success: !nothingSaved,
          synced_count: syncedIds.length,
          synced_ids: syncedIds,
          skipped_count: skippedCount,
        }),
        {
          status: nothingSaved ? 503 : 200,
          headers: { 'Content-Type': 'application/json', ...corsHeaders },
        }
      );
    }

    // 3. Single event flow
    const videoId = typeof body.video_id === 'string' ? body.video_id.trim() : '';
    const deviceId = body.device_id || (isDevice ? ctx.deviceId : body.profile_id || 'kids_all');

    if (!videoId) {
      return new Response(JSON.stringify({ error: 'video_id or events array is required' }), {
        status: 400,
        headers: { 'Content-Type': 'application/json', ...corsHeaders },
      });
    }

    const secondsRaw = Number(body.seconds_watched);
    if (isNaN(secondsRaw) || secondsRaw < 0 || secondsRaw > 86400) {
      return new Response(
        JSON.stringify({ error: 'seconds_watched must be a valid number between 0 and 86400' }),
        {
          status: 400,
          headers: { 'Content-Type': 'application/json', ...corsHeaders },
        }
      );
    }

    const videoExists = await db
      .prepare('SELECT id FROM videos WHERE family_id = ? AND (id = ? OR youtube_id = ?) LIMIT 1')
      .bind(ctx.familyId, videoId, videoId)
      .first();

    if (!videoExists) {
      return new Response(JSON.stringify({ error: 'Video not found' }), {
        status: 400,
        headers: { 'Content-Type': 'application/json', ...corsHeaders },
      });
    }

    const ok = await recordWatchMetric(
      videoId,
      deviceId,
      Math.max(0, Math.min(86400, Math.floor(secondsRaw))),
      context,
      ctx.familyId
    );

    return new Response(JSON.stringify({ success: ok }), {
      status: 200,
      headers: { 'Content-Type': 'application/json', ...corsHeaders },
    });
  } catch (error: any) {
    console.error('Watch metric recording error:', error);
    return new Response(JSON.stringify({ error: 'internal_error' }), {
      status: 500,
      headers: { 'Content-Type': 'application/json', ...corsHeaders },
    });
  }
};
