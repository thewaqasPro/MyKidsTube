import type { APIRoute } from 'astro';
import { getCorsHeaders, handleOptions } from '../../../../lib/cors';
import {
  bumpFamilySyncVersion,
  ensureFamilySettingsRow,
  getFamilySettings,
  normalizeClockTime,
  normalizeDailyLimit,
  resolveParentContext,
} from '../../../../lib/familyContext';

export const OPTIONS: APIRoute = async ({ request }) => {
  return handleOptions(request, ['GET', 'PUT', 'POST', 'OPTIONS']);
};

export const GET: APIRoute = async (context) => {
  const { ctx, errorResponse } = await resolveParentContext(context);
  if (errorResponse || !ctx) return errorResponse!;

  const corsHeaders = getCorsHeaders(context.request, {
    methods: ['GET', 'PUT', 'POST', 'OPTIONS'],
    isStateChanging: false,
  });

  try {
    const settings = await getFamilySettings(ctx.db, ctx.familyId);
    return new Response(JSON.stringify(settings), {
      status: 200,
      headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store', ...corsHeaders },
    });
  } catch (error) {
    console.error('v1/parent/settings GET error:', error);
    return new Response(JSON.stringify({ error: 'internal_error' }), {
      status: 500,
      headers: { 'Content-Type': 'application/json', ...corsHeaders },
    });
  }
};

export const PUT: APIRoute = async (context) => {
  const { ctx, errorResponse } = await resolveParentContext(context);
  if (errorResponse || !ctx) return errorResponse!;

  const corsHeaders = getCorsHeaders(context.request, {
    methods: ['GET', 'PUT', 'POST', 'OPTIONS'],
    isStateChanging: true,
  });

  try {
    await ensureFamilySettingsRow(ctx.db, ctx.familyId);
    const body = (await context.request.json().catch(() => ({}))) as Record<string, unknown>;

    const updates: string[] = [];
    const args: unknown[] = [];

    if (body.daily_limit_minutes !== undefined) {
      // 0 means "Unlimited" in both the app and the Studio
      updates.push('daily_limit_minutes = ?');
      args.push(normalizeDailyLimit(body.daily_limit_minutes));
    }

    if (body.autoplay_enabled !== undefined) {
      updates.push('autoplay_enabled = ?');
      args.push(body.autoplay_enabled ? 1 : 0);
    }

    if (body.skip_intro_long_videos !== undefined) {
      updates.push('skip_intro_long_videos = ?');
      args.push(body.skip_intro_long_videos ? 1 : 0);
    }

    if (body.skip_intro_shorts !== undefined) {
      updates.push('skip_intro_shorts = ?');
      args.push(body.skip_intro_shorts ? 1 : 0);
    }

    if (body.skip_intro_seconds !== undefined) {
      const secs = Math.max(0, Math.min(60, Math.floor(Number(body.skip_intro_seconds) || 0)));
      updates.push('skip_intro_seconds = ?');
      args.push(secs);
    }

    if (body.remote_paused !== undefined) {
      updates.push('remote_paused = ?');
      args.push(body.remote_paused ? 1 : 0);
    }

    if (body.remote_lock_message !== undefined) {
      const msg = String(body.remote_lock_message || '')
        .replace(/[\x00-\x1F\x7F]/g, '')
        .trim()
        .slice(0, 200);
      updates.push('remote_lock_message = ?');
      args.push(msg);
    }

    if (body.multi_profiles_enabled !== undefined) {
      updates.push('multi_profiles_enabled = ?');
      args.push(body.multi_profiles_enabled ? 1 : 0);
    }

    if (body.player_sidebar_enabled !== undefined) {
      updates.push('player_sidebar_enabled = ?');
      args.push(body.player_sidebar_enabled ? 1 : 0);
    }

    // Both ends travel together; anything invalid or missing turns bedtime off
    if (body.bedtime_start !== undefined || body.bedtime_end !== undefined) {
      const start = normalizeClockTime(body.bedtime_start);
      const end = normalizeClockTime(body.bedtime_end);
      const valid = start !== null && end !== null && start !== end;
      updates.push('bedtime_start = ?', 'bedtime_end = ?');
      args.push(valid ? start : null, valid ? end : null);
    }

    if (body.reset_device_pins === true) {
      updates.push('pin_reset_at = ?');
      args.push(new Date().toISOString());
    }

    if (updates.length > 0) {
      args.push(ctx.familyId);
      await ctx.db
        .prepare(`UPDATE family_settings SET ${updates.join(', ')} WHERE family_id = ?`)
        .bind(...args)
        .run();
      await bumpFamilySyncVersion(ctx.db, ctx.familyId);
    }

    const updated = await getFamilySettings(ctx.db, ctx.familyId);
    return new Response(JSON.stringify({ success: true, settings: updated }), {
      status: 200,
      headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store', ...corsHeaders },
    });
  } catch (error) {
    console.error('v1/parent/settings PUT error:', error);
    return new Response(JSON.stringify({ error: 'internal_error' }), {
      status: 500,
      headers: { 'Content-Type': 'application/json', ...corsHeaders },
    });
  }
};

export const POST: APIRoute = PUT;
