import type { APIRoute } from 'astro';
import { getAuth } from '../../../lib/auth';
import { getEnv } from '../../../lib/env';
import { hitRateLimit } from '../../../lib/durableRateLimit';
import { createRateLimitResponse } from '../../../lib/rateLimit';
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
  'list-sessions',
  'revoke-session',
  'revoke-other-sessions',
  'request-password-reset',
  'reset-password',
  'change-password',
  'delete-user',
  'csrf',
]);

const ALLOWED_PREFIXES = [
  'passkey/',
  'reset-password/',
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

  const env = await getEnv(context);
  if (!env?.DB) {
    return new Response(JSON.stringify({ error: 'Database binding missing' }), {
      status: 500,
      headers: { 'Content-Type': 'application/json' },
    });
  }

  // 2. Rate-limit every endpoint that takes or resets a password
  const isCredentialFlow = /^(sign-up|sign-in|reset-password|change-password|delete-user)/.test(subpath);
  if (isCredentialFlow) {
    const limit = await hitRateLimit(context.request, env.DB, { bucket: 'auth', max: 20, windowMs: 60_000 });
    if (!limit.allowed) return createRateLimitResponse();
  }
  if (subpath === 'request-password-reset') {
    const limit = await hitRateLimit(context.request, env.DB, { bucket: 'reset', max: 5, windowMs: 60 * 60_000 });
    if (!limit.allowed) return createRateLimitResponse();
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
