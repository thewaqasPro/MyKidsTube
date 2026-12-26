import type { APIRoute } from 'astro';
import { getCorsHeaders, handleOptions } from '../../../lib/cors';
import { bumpFamilySyncVersion, resolveParentContext } from '../../../lib/familyContext';

export const OPTIONS: APIRoute = async ({ request }) => {
  return handleOptions(request, ['GET', 'PATCH', 'DELETE', 'OPTIONS']);
};

export const GET: APIRoute = async (context) => {
  const { ctx, errorResponse } = await resolveParentContext(context);
  if (errorResponse || !ctx) return errorResponse!;

  const corsHeaders = getCorsHeaders(context.request, { methods: ['GET', 'OPTIONS'], isStateChanging: false });

  try {
    const res: any = await ctx.db
      .prepare(`
        SELECT 
          d.id,
          d.device_name,
          d.pairing_code,
          d.status,
          d.created_at,
          d.profile_id,
          d.family_id,
          d.last_seen_at,
          d.app_version,
          cp.name as profile_name,
          CASE WHEN d.auth_token IS NOT NULL THEN 1 ELSE 0 END as has_token
        FROM devices d
        LEFT JOIN child_profiles cp ON d.profile_id = cp.id
        WHERE d.family_id = ?
        ORDER BY d.created_at DESC
      `)
      .bind(ctx.familyId)
      .all();

    return new Response(JSON.stringify(res.results || []), {
      status: 200,
      headers: { 'Content-Type': 'application/json', ...corsHeaders },
    });
  } catch (error: any) {
    console.error('studio/devices GET error:', error);
    return new Response(JSON.stringify({ error: 'internal_error' }), {
      status: 500,
      headers: { 'Content-Type': 'application/json', ...corsHeaders },
    });
  }
};

export const PATCH: APIRoute = async (context) => {
  const { ctx, errorResponse } = await resolveParentContext(context);
  if (errorResponse || !ctx) return errorResponse!;

  const corsHeaders = getCorsHeaders(context.request, { methods: ['PATCH', 'OPTIONS'], isStateChanging: true });

  try {
    const body = (await context.request.json().catch(() => ({}))) as Record<string, unknown>;
    const id = String(body.id || '').trim();
    const profileId = body.profile_id ? String(body.profile_id).trim() : null;
    const rawName = body.device_name ? String(body.device_name) : null;
    const sanitizedName = rawName ? rawName.replace(/[\x00-\x1F\x7F]/g, '').trim().slice(0, 64) : null;

    if (!id) {
      return new Response(JSON.stringify({ error: 'Device ID is required' }), {
        status: 400,
        headers: { 'Content-Type': 'application/json', ...corsHeaders },
      });
    }

    if (profileId) {
      const profileExists = await ctx.db
        .prepare('SELECT id FROM child_profiles WHERE id = ? AND family_id = ?')
        .bind(profileId, ctx.familyId)
        .first();
      if (!profileExists) {
        return new Response(JSON.stringify({ error: 'Profile does not belong to your family' }), {
          status: 400,
          headers: { 'Content-Type': 'application/json', ...corsHeaders },
        });
      }
    }

    const updates: string[] = [];
    const args: unknown[] = [];
    if (profileId) {
      updates.push('profile_id = ?');
      args.push(profileId);
    }
    if (sanitizedName) {
      updates.push('device_name = ?');
      args.push(sanitizedName);
    }

    if (updates.length === 0) {
      return new Response(JSON.stringify({ error: 'Nothing to update' }), {
        status: 400,
        headers: { 'Content-Type': 'application/json', ...corsHeaders },
      });
    }

    args.push(id, ctx.familyId);
    const updateRes = await ctx.db
      .prepare(`UPDATE devices SET ${updates.join(', ')} WHERE id = ? AND family_id = ?`)
      .bind(...args)
      .run();

    if (updateRes.meta.changes === 0) {
      return new Response(JSON.stringify({ error: 'Device not found in family' }), {
        status: 404,
        headers: { 'Content-Type': 'application/json', ...corsHeaders },
      });
    }

    const syncVersion = await bumpFamilySyncVersion(ctx.db, ctx.familyId);
    return new Response(JSON.stringify({ success: true, sync_version: syncVersion }), {
      status: 200,
      headers: { 'Content-Type': 'application/json', ...corsHeaders },
    });
  } catch (error: any) {
    console.error('studio/devices PATCH error:', error);
    return new Response(JSON.stringify({ error: 'internal_error' }), {
      status: 500,
      headers: { 'Content-Type': 'application/json', ...corsHeaders },
    });
  }
};

export const DELETE: APIRoute = async (context) => {
  const { ctx, errorResponse } = await resolveParentContext(context);
  if (errorResponse || !ctx) return errorResponse!;

  const corsHeaders = getCorsHeaders(context.request, { methods: ['DELETE', 'OPTIONS'], isStateChanging: true });

  try {
    const body = (await context.request.json().catch(() => ({}))) as Record<string, unknown>;
    const id = String(body.id || '').trim();

    if (!id) {
      return new Response(JSON.stringify({ error: 'Device ID is required' }), {
        status: 400,
        headers: { 'Content-Type': 'application/json', ...corsHeaders },
      });
    }

    const res = await ctx.db
      .prepare('DELETE FROM devices WHERE id = ? AND family_id = ?')
      .bind(id, ctx.familyId)
      .run();

    if (res.meta.changes === 0) {
      return new Response(JSON.stringify({ error: 'Device not found in family' }), {
        status: 404,
        headers: { 'Content-Type': 'application/json', ...corsHeaders },
      });
    }

    await bumpFamilySyncVersion(ctx.db, ctx.familyId);

    return new Response(JSON.stringify({ success: true }), {
      status: 200,
      headers: { 'Content-Type': 'application/json', ...corsHeaders },
    });
  } catch (error: any) {
    console.error('studio/devices DELETE error:', error);
    return new Response(JSON.stringify({ error: 'internal_error' }), {
      status: 500,
      headers: { 'Content-Type': 'application/json', ...corsHeaders },
    });
  }
};
