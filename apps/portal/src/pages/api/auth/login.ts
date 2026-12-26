import type { APIRoute } from 'astro';
import { getDatabase } from '../../../lib/db';
import { createParentSession, buildSessionCookie } from '../../../lib/parentAuth';
import { createRateLimitResponse } from '../../../lib/rateLimit';
import { PIN_FAILURES, clearRateLimit, hitRateLimit, isRateLimited } from '../../../lib/durableRateLimit';
import { verifyFamilyPin } from '../../../lib/pin';

const json = (body: unknown, status: number, headers: Record<string, string> = {}) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store', ...headers },
  });

export const POST: APIRoute = async (context) => {
  const { request } = context;
  const db = await getDatabase(context);
  if (!db) return json({ error: 'database_unavailable' }, 503);

  // At most 10 wrong PINs per 15 minutes
  if (await isRateLimited(request, db, PIN_FAILURES)) {
    console.error('[SECURITY] Parent PIN login locked after repeated failures');
    return createRateLimitResponse('Too many wrong PINs. Try again in 15 minutes.');
  }

  try {
    const body = (await request.json().catch(() => ({}))) as Record<string, unknown>;
    const pin = String(body.pin || '').trim();
    if (!pin) return json({ error: 'PIN is required' }, 400);

    // Counted before checking, so parallel guesses can't slip past the limit
    if (!(await hitRateLimit(request, db, PIN_FAILURES)).allowed) {
      return createRateLimitResponse('Too many wrong PINs. Try again in 15 minutes.');
    }
    const { ok, mustChange } = await verifyFamilyPin(db, 'default_family', pin);
    if (!ok) return json({ error: 'Incorrect Parent PIN' }, 401);
    await clearRateLimit(request, db, PIN_FAILURES);

    const sessionToken = await createParentSession(db);
    return json(
      { success: true, message: 'Parent authenticated successfully', must_change_pin: mustChange },
      200,
      { 'Set-Cookie': buildSessionCookie(sessionToken) }
    );
  } catch (error) {
    console.error('Login error:', error);
    return json({ error: 'internal_error' }, 500);
  }
};
