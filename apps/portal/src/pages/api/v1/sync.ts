import type { APIRoute } from 'astro';
import { getDbData } from '../../../lib/db';
import { buildStreamUrl, getYoutubeId, resolveMediaBaseUrl } from '../../../lib/constants';
import { getCorsHeaders, handleOptions } from '../../../lib/cors';
import { getEnv } from '../../../lib/env';
import { getEffectiveSettings, resolveSyncContext, type DeviceAuthContext } from '../../../lib/familyContext';

export const OPTIONS: APIRoute = async ({ request }) => {
  return handleOptions(request, ['GET', 'OPTIONS']);
};

const SEEN_INTERVAL_MS = 5 * 60_000;

/** The child selected on the device if it is one of this family's, otherwise the one it was paired to. */
async function resolveActiveChild(ctx: DeviceAuthContext, requested?: string): Promise<string> {
  if (!requested || requested === ctx.profileId) return ctx.profileId;
  const known = await ctx.db
    .prepare('SELECT id FROM child_profiles WHERE id = ? AND family_id = ?')
    .bind(requested, ctx.familyId)
    .first();
  return known ? requested : ctx.profileId;
}

/** Written at most every 5 minutes, since devices poll far more often than that. */
async function recordDeviceSeen(ctx: DeviceAuthContext, appVersion: string | null): Promise<void> {
  if (ctx.lastSeenAt && Date.now() - new Date(ctx.lastSeenAt).getTime() < SEEN_INTERVAL_MS) return;
  const version = appVersion && /^[\w.+-]{1,20}$/.test(appVersion) ? appVersion : null;
  await ctx.db
    .prepare('UPDATE devices SET last_seen_at = ?, app_version = COALESCE(?, app_version) WHERE id = ?')
    .bind(new Date().toISOString(), version, ctx.deviceId)
    .run()
    .catch((err) => console.warn('Could not record device activity:', err));
}

export const GET: APIRoute = async (context) => {
  const { ctx, errorResponse } = await resolveSyncContext(context);
  if (errorResponse || !ctx) return errorResponse!;

  const corsHeaders = getCorsHeaders(context.request, { methods: ['GET', 'OPTIONS'], isStateChanging: false });

  try {
    const url = new URL(context.request.url);
    const sinceParam = url.searchParams.get('since_version');
    const sinceVersion = sinceParam !== null ? Number(sinceParam) : null;
    const requestedProfile = url.searchParams.get('profile_id') || undefined;
    const profileId = ctx.kind === 'device' ? ctx.profileId : requestedProfile;

    // A shared tablet follows the rules of whichever child is using it. Parents get the plain family settings.
    const settings =
      ctx.kind === 'device'
        ? await getEffectiveSettings(ctx.db, ctx.familyId, await resolveActiveChild(ctx, requestedProfile))
        : await getEffectiveSettings(ctx.db, ctx.familyId);

    if (ctx.kind === 'device') await recordDeviceSeen(ctx, url.searchParams.get('app_version'));

    if (sinceVersion !== null && Number.isFinite(sinceVersion) && sinceVersion === settings.sync_version) {
      return new Response(
        JSON.stringify({
          unchanged: true,
          family_id: ctx.familyId,
          sync_version: settings.sync_version,
          remote_paused: settings.remote_paused,
          settings,
          device:
            ctx.kind === 'device'
              ? {
                  id: ctx.deviceId,
                  name: ctx.deviceName,
                  profile_id: ctx.profileId,
                  status: 'paired',
                }
              : null,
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
    }

    const data = await getDbData(context, profileId, ctx.familyId);
    const { videos = [], categories = [], profiles = [] } = data;
    const origin = url.origin;
    const env = await getEnv(context);
    const mediaBase = resolveMediaBaseUrl(env);

    const formattedVideos = videos.map((v: any) => {
      const ytId = getYoutubeId({ id: v.id, youtube_id: v.youtube_id });
      const vidFile = v.video_file || `${ytId}.mp4`;
      const thumbFile = v.thumbnail_file || `${ytId}.webp`;

      return {
        id: v.id,
        profile_id: v.profile_id || profileId || profiles[0]?.id || 'kids_all',
        title: v.title,
        duration: v.duration || 0,
        duration_formatted: v.duration_formatted || '00:00',
        category_id: v.category_id || 'cartoons',
        source_url:
          v.source_url ||
          (v.category_id === 'shorts' && (!v.duration || v.duration <= 70)
            ? `https://www.youtube.com/shorts/${ytId}`
            : `https://www.youtube.com/watch?v=${ytId}`),
        stream_url: buildStreamUrl(mediaBase, vidFile),
        thumbnail_url: `${origin}/api/assets/thumbs/${thumbFile}`,
        channel_name: v.channel_name || 'YouTube Kids',
        channel_icon_url: v.channel_icon || '',
        file_size_bytes: v.file_size_bytes || 0,
        quality: v.quality || '720p',
        status: v.status || (v.file_verified ? 'ready' : 'pending_download'),
        views: v.views || 0,
        watch_seconds: v.watch_seconds || 0,
        youtube_id: ytId,
      };
    });

    const sections = categories.map((cat: any) => ({
      category: {
        id: cat.id,
        name: cat.name,
        icon: cat.icon || 'tv',
        display_order: cat.display_order ?? 0,
      },
      videos: formattedVideos.filter((v: any) => v.category_id === cat.id),
    }));

    return new Response(
      JSON.stringify({
        unchanged: false,
        family_id: ctx.familyId,
        sync_version: settings.sync_version,
        remote_paused: settings.remote_paused,
        settings,
        device:
          ctx.kind === 'device'
            ? {
                id: ctx.deviceId,
                name: ctx.deviceName,
                profile_id: ctx.profileId,
                status: 'paired',
              }
            : null,
        profiles,
        categories,
        sections,
        all_videos: formattedVideos,
        catalog_cleared: formattedVideos.length === 0,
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
  } catch (error: any) {
    console.error('v1/sync error:', error);
    return new Response(JSON.stringify({ error: 'internal_error' }), {
      status: 500,
      headers: {
        'Content-Type': 'application/json',
        ...corsHeaders,
      },
    });
  }
};
