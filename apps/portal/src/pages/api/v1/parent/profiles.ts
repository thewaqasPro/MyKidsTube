import type { APIRoute } from 'astro';
import { getCorsHeaders, handleOptions } from '../../../../lib/cors';
import {
  bumpFamilySyncVersion,
  normalizeClockTime,
  normalizeDailyLimit,
  resolveParentContext,
} from '../../../../lib/familyContext';

export const OPTIONS: APIRoute = async ({ request }) => {
  return handleOptions(request, ['GET', 'POST', 'PATCH', 'DELETE', 'OPTIONS']);
};

export const GET: APIRoute = async (context) => {
  const { ctx, errorResponse } = await resolveParentContext(context);
  if (errorResponse || !ctx) return errorResponse!;

  const corsHeaders = getCorsHeaders(context.request, {
    methods: ['GET', 'POST', 'PATCH', 'DELETE', 'OPTIONS'],
    isStateChanging: false,
  });

  try {
    const res: any = await ctx.db
      .prepare('SELECT id, family_id, name, avatar_icon, age_bracket, daily_limit_minutes, bedtime_start, bedtime_end, remote_paused, created_at FROM child_profiles WHERE family_id = ? ORDER BY created_at ASC')
      .bind(ctx.familyId)
      .all();

    return new Response(JSON.stringify({ profiles: res.results || [] }), {
      status: 200,
      headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store', ...corsHeaders },
    });
  } catch (error) {
    console.error('v1/parent/profiles GET error:', error);
    return new Response(JSON.stringify({ error: 'internal_error' }), {
      status: 500,
      headers: { 'Content-Type': 'application/json', ...corsHeaders },
    });
  }
};

export const POST: APIRoute = async (context) => {
  const { ctx, errorResponse } = await resolveParentContext(context);
  if (errorResponse || !ctx) return errorResponse!;

  const corsHeaders = getCorsHeaders(context.request, {
    methods: ['GET', 'POST', 'PATCH', 'DELETE', 'OPTIONS'],
    isStateChanging: true,
  });

  try {
    const body = (await context.request.json().catch(() => ({}))) as Record<string, unknown>;
    const rawName = String(body.name || '').replace(/[\x00-\x1F\x7F]/g, '').trim().slice(0, 48);
    const avatarIcon = String(body.avatar_icon || 'bear').trim().slice(0, 24) || 'bear';
    const ageBracket = String(body.age_bracket || 'all').trim().slice(0, 24) || 'all';
    const requestedId = body.id ? String(body.id).trim() : null;

    if (!rawName) {
      return new Response(JSON.stringify({ error: 'Profile name is required' }), {
        status: 400,
        headers: { 'Content-Type': 'application/json', ...corsHeaders },
      });
    }

    const now = new Date().toISOString();
    let profileId = requestedId || `prof_${crypto.randomUUID().replace(/-/g, '').slice(0, 12)}`;

    if (requestedId) {
      const existing: any = await ctx.db
        .prepare('SELECT id FROM child_profiles WHERE id = ? AND family_id = ? LIMIT 1')
        .bind(requestedId, ctx.familyId)
        .first();
      if (!existing) {
        return new Response(JSON.stringify({ error: 'Profile not found in your family' }), {
          status: 404,
          headers: { 'Content-Type': 'application/json', ...corsHeaders },
        });
      }
      await ctx.db
        .prepare('UPDATE child_profiles SET name = ?, avatar_icon = ?, age_bracket = ? WHERE id = ? AND family_id = ?')
        .bind(rawName, avatarIcon, ageBracket, requestedId, ctx.familyId)
        .run();
    } else {
      await ctx.db
        .prepare(
          'INSERT INTO child_profiles (id, family_id, name, avatar_icon, age_bracket, created_at) VALUES (?, ?, ?, ?, ?, ?)'
        )
        .bind(profileId, ctx.familyId, rawName, avatarIcon, ageBracket, now)
        .run();
    }

    const syncVersion = await bumpFamilySyncVersion(ctx.db, ctx.familyId);

    return new Response(
      JSON.stringify({
        success: true,
        sync_version: syncVersion,
        profile: {
          id: profileId,
          family_id: ctx.familyId,
          name: rawName,
          avatar_icon: avatarIcon,
          age_bracket: ageBracket,
        },
      }),
      {
        status: 200,
        headers: { 'Content-Type': 'application/json', ...corsHeaders },
      }
    );
  } catch (error) {
    console.error('v1/parent/profiles POST error:', error);
    return new Response(JSON.stringify({ error: 'internal_error' }), {
      status: 500,
      headers: { 'Content-Type': 'application/json', ...corsHeaders },
    });
  }
};

/** Sets one child's own rules. `null` goes back to the family rule. */
export const PATCH: APIRoute = async (context) => {
  const { ctx, errorResponse } = await resolveParentContext(context);
  if (errorResponse || !ctx) return errorResponse!;

  const headers = {
    'Content-Type': 'application/json',
    ...getCorsHeaders(context.request, {
      methods: ['GET', 'POST', 'PATCH', 'DELETE', 'OPTIONS'],
      isStateChanging: true,
    }),
  };

  try {
    const body = (await context.request.json().catch(() => ({}))) as Record<string, unknown>;
    const updates: string[] = [];
    const args: unknown[] = [];

    if (body.daily_limit_minutes !== undefined) {
      updates.push('daily_limit_minutes = ?');
      args.push(body.daily_limit_minutes === null ? null : normalizeDailyLimit(body.daily_limit_minutes));
    }
    if (body.bedtime_start !== undefined) {
      const start = normalizeClockTime(body.bedtime_start);
      const end = normalizeClockTime(body.bedtime_end);
      const valid = start !== null && end !== null && start !== end;
      updates.push('bedtime_start = ?', 'bedtime_end = ?');
      args.push(body.bedtime_start === 'off' ? 'off' : valid ? start : null, valid ? end : null);
    }
    if (body.remote_paused !== undefined) {
      updates.push('remote_paused = ?');
      args.push(body.remote_paused ? 1 : 0);
    }
    if (!body.id || updates.length === 0) {
      return new Response(JSON.stringify({ error: 'id and at least one rule are required' }), { status: 400, headers });
    }

    const res = await ctx.db
      .prepare(`UPDATE child_profiles SET ${updates.join(', ')} WHERE id = ? AND family_id = ?`)
      .bind(...args, String(body.id), ctx.familyId)
      .run();
    if (res.meta.changes === 0) {
      return new Response(JSON.stringify({ error: 'Profile not found in your family' }), { status: 404, headers });
    }
    const syncVersion = await bumpFamilySyncVersion(ctx.db, ctx.familyId);
    return new Response(JSON.stringify({ success: true, sync_version: syncVersion }), { status: 200, headers });
  } catch (error) {
    console.error('v1/parent/profiles PATCH error:', error);
    return new Response(JSON.stringify({ error: 'internal_error' }), { status: 500, headers });
  }
};

export const DELETE: APIRoute = async (context) => {
  const { ctx, errorResponse } = await resolveParentContext(context);
  if (errorResponse || !ctx) return errorResponse!;

  const corsHeaders = getCorsHeaders(context.request, {
    methods: ['GET', 'POST', 'PATCH', 'DELETE', 'OPTIONS'],
    isStateChanging: true,
  });

  try {
    const url = new URL(context.request.url);
    const body = (await context.request.json().catch(() => ({}))) as Record<string, unknown>;
    const profileId = String(url.searchParams.get('id') || body.id || '').trim();

    if (!profileId) {
      return new Response(JSON.stringify({ error: 'Profile ID is required' }), {
        status: 400,
        headers: { 'Content-Type': 'application/json', ...corsHeaders },
      });
    }

    const allProfiles: any = await ctx.db
      .prepare('SELECT id FROM child_profiles WHERE family_id = ? ORDER BY created_at ASC')
      .bind(ctx.familyId)
      .all();
    const list = allProfiles.results || [];
    if (!list.some((p: any) => p.id === profileId)) {
      return new Response(JSON.stringify({ error: 'Profile not found in your family' }), {
        status: 404,
        headers: { 'Content-Type': 'application/json', ...corsHeaders },
      });
    }

    if (list.length <= 1) {
      return new Response(JSON.stringify({ error: 'Cannot delete the last child profile in a family' }), {
        status: 400,
        headers: { 'Content-Type': 'application/json', ...corsHeaders },
      });
    }

    const fallbackId = String(list.find((p: any) => p.id !== profileId).id);

    await ctx.db
      .prepare('UPDATE devices SET profile_id = ? WHERE profile_id = ? AND family_id = ?')
      .bind(fallbackId, profileId, ctx.familyId)
      .run();
    await ctx.db
      .prepare('DELETE FROM profile_video_assignments WHERE profile_id = ?')
      .bind(profileId)
      .run();
    await ctx.db
      .prepare('DELETE FROM child_profiles WHERE id = ? AND family_id = ?')
      .bind(profileId, ctx.familyId)
      .run();

    const syncVersion = await bumpFamilySyncVersion(ctx.db, ctx.familyId);
    return new Response(JSON.stringify({ success: true, sync_version: syncVersion }), {
      status: 200,
      headers: { 'Content-Type': 'application/json', ...corsHeaders },
    });
  } catch (error) {
    console.error('v1/parent/profiles DELETE error:', error);
    return new Response(JSON.stringify({ error: 'internal_error' }), {
      status: 500,
      headers: { 'Content-Type': 'application/json', ...corsHeaders },
    });
  }
};
