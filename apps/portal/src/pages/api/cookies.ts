import type { APIRoute } from 'astro';
import { resolveVpsApiUrl } from '../../lib/constants';
import { resolveParentContext } from '../../lib/familyContext';
import { getCorsHeaders, handleOptions } from '../../lib/cors';
import { getEnv } from '../../lib/env';

export const OPTIONS: APIRoute = async ({ request }) => {
  return handleOptions(request, ['GET', 'POST', 'OPTIONS']);
};

/** The media server's YouTube cookies are shared infrastructure, so only the owner workspace may touch them. */
async function requireOwner(context: any): Promise<Response | null> {
  const { ctx, errorResponse } = await resolveParentContext(context);
  if (errorResponse || !ctx) return errorResponse!;
  if (ctx.familyId === 'default_family') return null;
  return new Response(JSON.stringify({ error: 'forbidden' }), {
    status: 403,
    headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' },
  });
}

export const GET: APIRoute = async (context) => {
  const authErr = await requireOwner(context);
  if (authErr) return authErr;

  const corsHeaders = getCorsHeaders(context.request, { methods: ['GET', 'POST', 'OPTIONS'], isStateChanging: false });
  const env = await getEnv(context);
  const vpsBase = resolveVpsApiUrl(env);
  if (!vpsBase) {
    return new Response(JSON.stringify({ configured: false, valid_cookies_count: 0 }), {
      status: 200,
      headers: { 'Content-Type': 'application/json', ...corsHeaders },
    });
  }

  try {
    const res = await fetch(`${vpsBase}/api/v1/cookies/status`);
    const data = await res.json();
    return new Response(JSON.stringify(data), {
      status: res.status,
      headers: { 'Content-Type': 'application/json', ...corsHeaders },
    });
  } catch (error: any) {
    console.error('cookies status fetch error:', error);
    return new Response(
      JSON.stringify({ configured: false, valid_cookies_count: 0 }),
      { status: 200, headers: { 'Content-Type': 'application/json', ...corsHeaders } }
    );
  }
};

export const POST: APIRoute = async (context) => {
  const authErr = await requireOwner(context);
  if (authErr) return authErr;

  const corsHeaders = getCorsHeaders(context.request, { methods: ['GET', 'POST', 'OPTIONS'], isStateChanging: true });
  const env = await getEnv(context);
  const vpsBase = resolveVpsApiUrl(env);
  if (!vpsBase) {
    return new Response(JSON.stringify({ error: 'No media server is configured' }), {
      status: 503,
      headers: { 'Content-Type': 'application/json', ...corsHeaders },
    });
  }

  try {
    const body = await context.request.json().catch(() => ({}));
    const res = await fetch(`${vpsBase}/api/v1/cookies/upload`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(body),
    });

    const data = await res.json();
    return new Response(JSON.stringify(data), {
      status: res.status,
      headers: { 'Content-Type': 'application/json', ...corsHeaders },
    });
  } catch (error: any) {
    console.error('cookies upload error:', error);
    return new Response(
      JSON.stringify({ error: 'internal_error' }),
      { status: 502, headers: { 'Content-Type': 'application/json', ...corsHeaders } }
    );
  }
};
