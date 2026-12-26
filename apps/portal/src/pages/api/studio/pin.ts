import type { APIRoute } from 'astro';
import { resolveParentContext } from '../../../lib/familyContext';
import { DEFAULT_PIN, hasCustomPin, setFamilyPin } from '../../../lib/pin';
import { extractSessionToken, hashToken } from '../../../lib/parentAuth';
import { getCorsHeaders, handleOptions } from '../../../lib/cors';

export const OPTIONS: APIRoute = async ({ request }) => {
  return handleOptions(request, ['GET', 'POST', 'OPTIONS']);
};

export const GET: APIRoute = async (context) => {
  const { ctx, errorResponse } = await resolveParentContext(context);
  if (errorResponse || !ctx) return errorResponse!;

  const corsHeaders = getCorsHeaders(context.request, { methods: ['GET', 'POST', 'OPTIONS'], isStateChanging: false });

  try {
    return new Response(
      JSON.stringify({ hasCustomPin: await hasCustomPin(ctx.db, ctx.familyId) }),
      { status: 200, headers: { 'Content-Type': 'application/json', ...corsHeaders } }
    );
  } catch (error: any) {
    console.error('Error reading parent PIN status:', error);
    return new Response(JSON.stringify({ error: 'Failed to read PIN status' }), {
      status: 500,
      headers: { 'Content-Type': 'application/json', ...corsHeaders },
    });
  }
};

export const POST: APIRoute = async (context) => {
  const { ctx, errorResponse } = await resolveParentContext(context);
  if (errorResponse || !ctx) return errorResponse!;

  const corsHeaders = getCorsHeaders(context.request, { methods: ['GET', 'POST', 'OPTIONS'], isStateChanging: true });

  try {
    const body = (await context.request.json().catch(() => ({}))) as Record<string, unknown>;
    const pin = String(body.pin || '').trim();

    if (!pin || !/^\d{4,6}$/.test(pin)) {
      return new Response(
        JSON.stringify({ error: 'PIN must be between 4 and 6 digits (numbers only).' }),
        { status: 400, headers: { 'Content-Type': 'application/json', ...corsHeaders } }
      );
    }

    if (pin === DEFAULT_PIN) {
      return new Response(
        JSON.stringify({ error: 'Choose a PIN other than 1234.' }),
        { status: 400, headers: { 'Content-Type': 'application/json', ...corsHeaders } }
      );
    }

    await setFamilyPin(ctx.db, ctx.familyId, pin);

    // Anyone else who got in with the old PIN is signed out
    if (ctx.familyId === 'default_family') {
      const token = extractSessionToken(context.request);
      await ctx.db
        .prepare('DELETE FROM parent_sessions WHERE token_hash != ?')
        .bind(token ? await hashToken(token) : '')
        .run();
    }

    return new Response(
      JSON.stringify({
        success: true,
        message: 'Parent PIN updated successfully.',
      }),
      { status: 200, headers: { 'Content-Type': 'application/json', ...corsHeaders } }
    );
  } catch (error: any) {
    console.error('Failed to update parent PIN:', error);
    return new Response(
      JSON.stringify({ error: 'Failed to update PIN in database.' }),
      { status: 500, headers: { 'Content-Type': 'application/json', ...corsHeaders } }
    );
  }
};
