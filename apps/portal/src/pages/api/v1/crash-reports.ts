import type { APIRoute } from 'astro';
import { getCorsHeaders, handleOptions } from '../../../lib/cors';
import { getDatabase } from '../../../lib/db';
import { hitRateLimit } from '../../../lib/durableRateLimit';
import { createRateLimitResponse } from '../../../lib/rateLimit';

export const OPTIONS: APIRoute = async ({ request }) => handleOptions(request, ['POST', 'OPTIONS']);

const clean = (value: unknown, max: number) => String(value ?? '').replace(/[^\w .:/()<>$-]/g, '').slice(0, max);

/** Opt-in reports from the app: error type and code locations only. Written to the Worker log, never stored. */
export const POST: APIRoute = async (context) => {
  const headers = {
    'Content-Type': 'application/json',
    ...getCorsHeaders(context.request, { methods: ['POST', 'OPTIONS'], isStateChanging: true }),
  };
  const db = await getDatabase(context);
  const limit = await hitRateLimit(context.request, db, { bucket: 'crash', max: 10, windowMs: 60 * 60_000 });
  if (!limit.allowed) return createRateLimitResponse();

  const body = (await context.request.json().catch(() => null)) as any;
  if (!body?.type || !Array.isArray(body.frames)) {
    return new Response(JSON.stringify({ error: 'bad_request' }), { status: 400, headers });
  }
  console.error(
    JSON.stringify({
      event: 'app_crash',
      type: clean(body.type, 80),
      app_version: clean(body.app_version, 20),
      platform: clean(body.platform, 20),
      frames: body.frames.slice(0, 15).map((frame: unknown) => clean(frame, 160)),
    })
  );
  return new Response(JSON.stringify({ success: true }), { status: 202, headers });
};
