import type { APIRoute } from 'astro';
import { getR2Bucket } from '../../../lib/r2';
import { getCorsHeaders, handleOptions } from '../../../lib/cors';
import { resolveParentContext } from '../../../lib/familyContext';

export const OPTIONS: APIRoute = async ({ request }) => {
  return handleOptions(request, ['POST', 'OPTIONS']);
};

export const POST: APIRoute = async (context) => {
  const { ctx, errorResponse } = await resolveParentContext(context);
  if (errorResponse || !ctx) return errorResponse!;

  const corsHeaders = getCorsHeaders(context.request, { methods: ['POST', 'OPTIONS'], isStateChanging: true });
  const r2 = await getR2Bucket(context);

  if (!r2) {
    return new Response(JSON.stringify({ error: 'R2 binding missing' }), {
      status: 500,
      headers: { 'Content-Type': 'application/json', ...corsHeaders },
    });
  }

  try {
    const res = await ctx.db
      .prepare('SELECT id, thumbnail_file, youtube_id FROM videos WHERE family_id = ? LIMIT 30')
      .bind(ctx.familyId)
      .all();
    const videos = (res.results || []) as any[];

    const results = [];
    for (const v of videos) {
      const id = v.youtube_id || v.id;
      const filename = v.thumbnail_file || `${id}.webp`;
      const r2Key = `thumbs/${filename}`;

      const existing = await r2.get(r2Key);
      if (existing) {
        results.push({ id, status: 'already_cached' });
        continue;
      }

      try {
        const ytRes = await fetch(`https://i.ytimg.com/vi/${id}/hqdefault.jpg`, {
          signal: AbortSignal.timeout(5000),
        });
        if (ytRes.ok) {
          const buf = await ytRes.arrayBuffer();
          await r2.put(r2Key, buf, {
            httpMetadata: { contentType: 'image/jpeg' },
          });
          results.push({ id, status: 'cached' });
        } else {
          results.push({ id, status: 'fetch_failed' });
        }
      } catch (err: any) {
        console.error(`Asset warm fetch error for ${id}:`, err);
        results.push({ id, status: 'error' });
      }
    }

    return new Response(JSON.stringify({ count: results.length, details: results }), {
      status: 200,
      headers: { 'Content-Type': 'application/json', ...corsHeaders },
    });
  } catch (e: any) {
    console.error('assets/warm POST error:', e);
    return new Response(JSON.stringify({ error: 'internal_error' }), {
      status: 500,
      headers: { 'Content-Type': 'application/json', ...corsHeaders },
    });
  }
};
