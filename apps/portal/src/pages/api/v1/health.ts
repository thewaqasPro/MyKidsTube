import type { APIRoute } from 'astro';
import { getCorsHeaders, handleOptions } from '../../../lib/cors';
import { isEmailConfigured } from '../../../lib/email';
import { getEnv } from '../../../lib/env';

export const OPTIONS: APIRoute = async ({ request }) => {
  return handleOptions(request, ['GET', 'OPTIONS']);
};

export const GET: APIRoute = async (context) => {
  const { request } = context;
  const corsHeaders = getCorsHeaders(request, { methods: ['GET', 'OPTIONS'], isStateChanging: false });
  return new Response(
    JSON.stringify({
      status: 'ok',
      service: 'MyKidsTube Cloudflare Edge API',
      password_reset: isEmailConfigured(await getEnv(context)),
      timestamp: new Date().toISOString(),
    }),
    {
      status: 200,
      headers: {
        'Content-Type': 'application/json',
        ...corsHeaders,
      },
    }
  );
};
