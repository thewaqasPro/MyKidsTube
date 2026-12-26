import type { APIRoute } from 'astro';
import { getCorsHeaders, handleOptions } from '../../../../lib/cors';
import { getFamilySettings, resolveParentContext } from '../../../../lib/familyContext';
import { getDbData, getStudioStats } from '../../../../lib/db';
import { buildStreamUrl, getYoutubeId, resolveMediaBaseUrl } from '../../../../lib/constants';
import { getEnv } from '../../../../lib/env';

export const OPTIONS: APIRoute = async ({ request }) => {
  return handleOptions(request, ['GET', 'OPTIONS']);
};

export const GET: APIRoute = async (context) => {
  const { ctx, errorResponse } = await resolveParentContext(context);
  if (errorResponse || !ctx) return errorResponse!;

  const corsHeaders = getCorsHeaders(context.request, { methods: ['GET', 'OPTIONS'], isStateChanging: false });

  try {
    const origin = new URL(context.request.url).origin;
    const env = await getEnv(context);
    const mediaBase = resolveMediaBaseUrl(env);
    const [familyRow, settings, data, stats, devicesRes] = await Promise.all([
      ctx.db.prepare('SELECT id, name, created_at FROM families WHERE id = ? LIMIT 1').bind(ctx.familyId).first(),
      getFamilySettings(ctx.db, ctx.familyId),
      getDbData(context, undefined, ctx.familyId),
      getStudioStats(context, ctx.familyId),
      ctx.db
        .prepare(
          `SELECT d.id, d.device_name, d.pairing_code, d.status, d.created_at, d.profile_id,
                  d.last_seen_at, d.app_version,
                  cp.name as profile_name
           FROM devices d
           LEFT JOIN child_profiles cp ON d.profile_id = cp.id
           WHERE d.family_id = ?
           ORDER BY d.created_at DESC`
        )
        .bind(ctx.familyId)
        .all(),
    ]);

    const videos = (data.videos || []).map((v: any) => {
      const ytId = getYoutubeId({ id: v.id, youtube_id: v.youtube_id });
      const thumbFile = v.thumbnail_file || `${ytId}.webp`;
      const vidFile = v.video_file || `${ytId}.mp4`;
      return {
        ...v,
        youtube_id: ytId,
        stream_url: buildStreamUrl(mediaBase, vidFile),
        thumbnail_url: `${origin}/api/assets/thumbs/${thumbFile}`,
      };
    });

    return new Response(
      JSON.stringify({
        user: {
          id: ctx.user.id,
          name: ctx.user.name,
          email: ctx.user.email,
          role: ctx.user.role,
        },
        family: familyRow || { id: ctx.familyId, name: 'My Family' },
        settings,
        profiles: data.profiles || [],
        categories: data.categories || [],
        videos,
        devices: devicesRes.results || [],
        stats,
      }),
      {
        status: 200,
        headers: {
          'Content-Type': 'application/json',
          'Cache-Control': 'no-store',
          ...corsHeaders,
        },
      }
    );
  } catch (error) {
    console.error('v1/parent/overview GET error:', error);
    return new Response(JSON.stringify({ error: 'internal_error' }), {
      status: 500,
      headers: { 'Content-Type': 'application/json', ...corsHeaders },
    });
  }
};
