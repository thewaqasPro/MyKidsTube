import type { APIRoute } from 'astro';
import { getParentReport } from '../../../../features/analytics/parentReport';
import { getCorsHeaders, handleOptions } from '../../../../lib/cors';
import { resolveParentContext } from '../../../../lib/familyContext';

export const OPTIONS: APIRoute = async ({ request }) => handleOptions(request, ['GET', 'OPTIONS']);

export const GET: APIRoute = async (context) => {
  const { ctx, errorResponse } = await resolveParentContext(context);
  if (errorResponse || !ctx) return errorResponse!;
  const headers = {
    'Content-Type': 'application/json',
    'Cache-Control': 'no-store',
    ...getCorsHeaders(context.request, { methods: ['GET', 'OPTIONS'], isStateChanging: false }),
  };

  try {
    const { searchParams, origin } = new URL(context.request.url);
    const offset = Math.trunc(Number(searchParams.get('tz_offset')) || 0);
    const report = await getParentReport(ctx.db, {
      familyId: ctx.familyId,
      profileId: searchParams.get('profile_id'),
      deviceId: searchParams.get('device_id'),
      tzOffsetMinutes: Math.max(-840, Math.min(840, offset)),
    });
    for (const video of [...report.loved_videos, ...report.skipped_videos]) {
      video.thumbnail_url = origin + video.thumbnail_url;
    }
    return new Response(JSON.stringify(report), { status: 200, headers });
  } catch (error) {
    console.error('v1/parent/analytics GET error:', error);
    return new Response(JSON.stringify({ error: 'internal_error' }), { status: 500, headers });
  }
};
