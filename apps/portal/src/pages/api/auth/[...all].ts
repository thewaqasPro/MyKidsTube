import type { APIRoute } from 'astro';
import { getAuth } from '../../../lib/auth';
import { getEnv } from '../../../lib/env';
import { checkRateLimit, createRateLimitResponse } from '../../../lib/rateLimit';
import { getCorsHeaders, handleOptions } from '../../../lib/cors';

/**
 * Whitelist of permitted subpaths under /api/auth/*.
 * Supports email/password sign-up & sign-in (with Bearer tokens for mobile apps),
 * session inspection, sign-out, and biometric passkeys.
 */
const ALLOWED_EXACT_FLOWS = new Set([
  'sign-up',
  'sign-up/email',
  'sign-in',
  'sign-in/email',
  'sign-out',
  'get-session',
  'session',
  'ok',
  'csrf',
]);

const ALLOWED_PREFIXES = [
  'passkey/',
];

export const OPTIONS: APIRoute = async ({ request }) => {
  return handleOptions(request, ['GET', 'POST', 'OPTIONS']);
};

export const ALL: APIRoute = async (context) => {
  const url = new URL(context.request.url);
  const rawPath = context.params.all || url.pathname.replace(/^\/api\/auth\/?/, '');
  const subpath = (Array.isArray(rawPath) ? rawPath.join('/') : String(rawPath))
    .replace(/^\/+|\/+$/g, '')
    .toLowerCase();

  // 1. Audit against allowed flow whitelist
  const isAllowed =
    ALLOWED_EXACT_FLOWS.has(subpath) ||
    ALLOWED_PREFIXES.some((prefix) => subpath.startsWith(prefix));

  if (!isAllowed) {
    return new Response(
      JSON.stringify({
        error: 'not_found',
        message: `Auth route "${subpath}" is disabled or not found.`,
      }),
      {
        status: 404,
        headers: {
          'Content-Type': 'application/json',
          'Cache-Control': 'no-store',
        },
      }
    );
  }

  // 2. Rate-limit credential endpoints (20 attempts/minute per IP)
  if (subpath.startsWith('sign-up') || subpath.startsWith('sign-in')) {
    const rateLimit = checkRateLimit(context.request, 20, 60000, 'auth');
    if (!rateLimit.allowed) {
      return createRateLimitResponse();
    }
  }

  const env = await getEnv(context);
  if (!env?.DB) {
    return new Response(JSON.stringify({ error: 'Database binding missing' }), {
      status: 500,
      headers: { 'Content-Type': 'application/json' },
    });
  }

  try {
    const auth = getAuth(env, context.request);
    const response = await auth.handler(context.request);

    // Ensure Better-Auth set-auth-token header is exposed cleanly for CORS clients
    const corsHeaders = getCorsHeaders(context.request, { methods: ['GET', 'POST', 'OPTIONS'], isStateChanging: true });
    const mergedHeaders = new Headers(response.headers);
    for (const [k, v] of Object.entries(corsHeaders)) {
      if (!mergedHeaders.has(k)) {
        mergedHeaders.set(k, String(v));
      }
    }
    const existingExpose = mergedHeaders.get('Access-Control-Expose-Headers') || '';
    if (!existingExpose.toLowerCase().includes('set-auth-token')) {
      mergedHeaders.set(
        'Access-Control-Expose-Headers',
        existingExpose ? `${existingExpose}, set-auth-token` : 'set-auth-token'
      );
    }

    return new Response(response.body, {
      status: response.status,
      statusText: response.statusText,
      headers: mergedHeaders,
    });
  } catch (err: any) {
    console.error('Better Auth route handler error:', err);
    return new Response(JSON.stringify({ error: 'auth_handler_error', details: err?.message }), {
      status: 500,
      headers: { 'Content-Type': 'application/json' },
    });
  }
};
