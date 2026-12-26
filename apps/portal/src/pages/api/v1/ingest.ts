import type { APIRoute } from 'astro';
import { extractYoutubeId, isValidYoutubeHost, fetchYoutubeOembed, upsertVideo } from '../../../lib/db';
import { getR2Bucket } from '../../../lib/r2';
import { getCorsHeaders, handleOptions } from '../../../lib/cors';
import { buildStreamUrl, resolveMediaBaseUrl } from '../../../lib/constants';
import { getEnv } from '../../../lib/env';
import { bumpFamilySyncVersion, resolveParentContext } from '../../../lib/familyContext';

export const OPTIONS: APIRoute = async ({ request }) => {
  return handleOptions(request, ['POST', 'OPTIONS']);
};

export const POST: APIRoute = async (context) => {
  const { ctx, errorResponse } = await resolveParentContext(context);
  if (errorResponse || !ctx) return errorResponse!;

  const corsHeaders = getCorsHeaders(context.request, { methods: ['POST', 'OPTIONS'], isStateChanging: true });

  try {
    const body = (await context.request.json().catch(() => ({}))) as Record<string, any>;
    const { url, category_id = 'cartoons', quality = '720p', allowed_profile_ids = [] } = body;

    if (!url || typeof url !== 'string') {
      return new Response(JSON.stringify({ error: 'URL is required' }), {
        status: 400,
        headers: { 'Content-Type': 'application/json', ...corsHeaders },
      });
    }

    const trimmedUrl = url.trim();

    if (!isValidYoutubeHost(trimmedUrl)) {
      return new Response(
        JSON.stringify({ error: 'Invalid URL: Only youtube.com, youtu.be, and m.youtube.com URLs are permitted' }),
        {
          status: 400,
          headers: { 'Content-Type': 'application/json', ...corsHeaders },
        }
      );
    }

    const youtubeId = extractYoutubeId(trimmedUrl);
    if (!youtubeId) {
      return new Response(
        JSON.stringify({ error: 'Could not extract valid 11-character YouTube video ID from URL' }),
        {
          status: 400,
          headers: { 'Content-Type': 'application/json', ...corsHeaders },
        }
      );
    }

    const isShort = trimmedUrl.includes('/shorts/');
    const finalCategory = isShort ? 'shorts' : category_id === 'shorts' ? 'cartoons' : category_id;

    // 1. Fetch metadata via oEmbed with timeout
    const meta = await fetchYoutubeOembed(youtubeId, 5000);

    // 2. Pre-cache thumbnail to R2 if available
    const r2 = await getR2Bucket(context).catch(() => null);
    if (r2 && meta.thumbnail_url) {
      try {
        const thumbRes = await fetch(meta.thumbnail_url, { signal: AbortSignal.timeout(5000) });
        if (thumbRes.ok) {
          const thumbBuffer = await thumbRes.arrayBuffer();
          await r2.put(`thumbs/${youtubeId}.webp`, thumbBuffer, {
            httpMetadata: { contentType: 'image/jpeg' },
          });
        }
      } catch (r2Err) {
        console.error('Failed to pre-cache thumb to R2:', r2Err);
      }
    }

    // 3. Insert or update in D1 scoped to parent's familyId
    const rowId = await upsertVideo(
      ctx.db,
      {
        id: youtubeId,
        youtubeId,
        familyId: ctx.familyId,
        title: meta.title,
        duration: 0,
        durationFormatted: '--:--',
        categoryId: finalCategory,
        sourceUrl: trimmedUrl,
        channelName: meta.channel_name,
        channelIcon: meta.thumbnail_url,
        thumbnailUrl: meta.thumbnail_url,
        quality,
        status: 'pending_download',
        allowedProfileIds: Array.isArray(allowed_profile_ids) ? allowed_profile_ids : [],
      },
      context
    );

    const syncVersion = await bumpFamilySyncVersion(ctx.db, ctx.familyId);
    const origin = new URL(context.request.url).origin;
    const env = await getEnv(context);
    const mediaBase = resolveMediaBaseUrl(env);

    return new Response(
      JSON.stringify({
        success: true,
        sync_version: syncVersion,
        message: 'Video added to family catalog!',
        video: {
          id: rowId || youtubeId,
          youtube_id: youtubeId,
          title: meta.title,
          category_id: finalCategory,
          status: 'pending_download',
          stream_url: buildStreamUrl(mediaBase, `${youtubeId}.mp4`),
          thumbnail_url: `${origin}/api/assets/thumbs/${youtubeId}.webp`,
          channel_name: meta.channel_name,
        },
      }),
      {
        status: 200,
        headers: { 'Content-Type': 'application/json', ...corsHeaders },
      }
    );
  } catch (error: any) {
    console.error('v1/ingest error:', error);
    return new Response(JSON.stringify({ error: 'internal_error' }), {
      status: 500,
      headers: { 'Content-Type': 'application/json', ...corsHeaders },
    });
  }
};
