import type { APIRoute } from 'astro';
import { getCorsHeaders, handleOptions } from '@/lib/cors';
import { AnalyticsService } from '@/features/analytics/analytics.service';
import { resolveParentContext } from '@/lib/familyContext';

export const OPTIONS: APIRoute = async ({ request }) => {
  return handleOptions(request, ['GET', 'OPTIONS']);
};

export const GET: APIRoute = async (context) => {
  const { ctx, errorResponse } = await resolveParentContext(context);
  if (errorResponse || !ctx) return errorResponse!;

  const corsHeaders = getCorsHeaders(context.request, {
    methods: ['GET', 'OPTIONS'],
    isStateChanging: false,
  });

  try {
    const url = new URL(context.request.url);
    const deviceId = url.searchParams.get('device_id') || 'all';
    const profileId = url.searchParams.get('profile_id') || 'all';
    const range = url.searchParams.get('range') || '7d';

    const report = await AnalyticsService.getAnalyticsReport(ctx.db, {
      familyId: ctx.familyId,
      deviceId,
      profileId,
      range,
    });

    return new Response(JSON.stringify(report), {
      status: 200,
      headers: { 'Content-Type': 'application/json', ...corsHeaders },
    });
  } catch (error) {
    console.error('studio/analytics GET error:', error);
    return new Response(JSON.stringify({ error: 'internal_error' }), {
      status: 500,
      headers: { 'Content-Type': 'application/json', ...corsHeaders },
    });
  }
};
