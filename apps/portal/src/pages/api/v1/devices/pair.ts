import type { APIRoute } from 'astro';
import { hashToken } from '../../../../lib/parentAuth';
import { createRateLimitResponse } from '../../../../lib/rateLimit';
import { hitRateLimit } from '../../../../lib/durableRateLimit';
import { getCorsHeaders, handleOptions } from '../../../../lib/cors';
import { bumpFamilySyncVersion, resolveParentContext } from '../../../../lib/familyContext';

export const OPTIONS: APIRoute = async ({ request }) => {
  return handleOptions(request, ['POST', 'OPTIONS']);
};

export const POST: APIRoute = async (context) => {
  const { ctx, errorResponse } = await resolveParentContext(context);
  if (errorResponse || !ctx) return errorResponse!;

  const corsHeaders = getCorsHeaders(context.request, { methods: ['POST', 'OPTIONS'], isStateChanging: true });

  // Rate-limit: 10 attempts/minute per IP
  const rateLimit = await hitRateLimit(context.request, ctx.db, { bucket: 'device-pair', max: 10, windowMs: 60_000 });
  if (!rateLimit.allowed) {
    return createRateLimitResponse();
  }

  try {
    const body = (await context.request.json().catch(() => ({}))) as Record<string, unknown>;
    const rawCode = String(body.pairing_code || '').trim();
    let profileId = String(body.profile_id || '').trim();
    const rawDeviceName = body.device_name ? String(body.device_name) : null;
    const sanitizedDeviceName = rawDeviceName
      ? rawDeviceName.replace(/[\x00-\x1F\x7F]/g, '').trim().slice(0, 64)
      : null;

    if (!rawCode) {
      return new Response(JSON.stringify({ error: 'Pairing code is required' }), {
        status: 400,
        headers: { 'Content-Type': 'application/json', ...corsHeaders },
      });
    }

    // Normalize code (e.g. ABC234 -> ABC-234, uppercase, trim)
    let normalizedCode = rawCode.toUpperCase().replace(/\s+/g, '');
    if (/^[A-Z0-9]{3}[A-Z0-9]{3}$/.test(normalizedCode)) {
      normalizedCode = normalizedCode.slice(0, 3) + '-' + normalizedCode.slice(3);
    }

    const db = ctx.db;

    // 1. Validate that the profile belongs to THIS parent's family (or default to first profile in family)
    if (profileId) {
      const profileExists = await db
        .prepare('SELECT id FROM child_profiles WHERE id = ? AND family_id = ?')
        .bind(profileId, ctx.familyId)
        .first();

      if (!profileExists) {
        // Fallback when client sends generic 'kids_all' for a user-created family
        if (profileId === 'kids_all') {
          const fallback: any = await db
            .prepare('SELECT id FROM child_profiles WHERE family_id = ? ORDER BY created_at ASC LIMIT 1')
            .bind(ctx.familyId)
            .first();
          if (fallback?.id) {
            profileId = String(fallback.id);
          } else {
            return new Response(JSON.stringify({ error: 'Selected child profile does not exist' }), {
              status: 400,
              headers: { 'Content-Type': 'application/json', ...corsHeaders },
            });
          }
        } else {
          return new Response(JSON.stringify({ error: 'Selected child profile does not belong to your family' }), {
            status: 400,
            headers: { 'Content-Type': 'application/json', ...corsHeaders },
          });
        }
      }
    } else {
      const defaultProf: any = await db
        .prepare('SELECT id FROM child_profiles WHERE family_id = ? ORDER BY created_at ASC LIMIT 1')
        .bind(ctx.familyId)
        .first();
      if (!defaultProf?.id) {
        return new Response(JSON.stringify({ error: 'No child profile found for family' }), {
          status: 400,
          headers: { 'Content-Type': 'application/json', ...corsHeaders },
        });
      }
      profileId = String(defaultProf.id);
    }

    // 2. Fetch the device pairing record
    const device: any = await db
      .prepare('SELECT id, status, used, expires_at FROM devices WHERE pairing_code = ? OR pairing_code = ?')
      .bind(normalizedCode, rawCode)
      .first();

    if (!device) {
      return new Response(JSON.stringify({ error: 'Invalid or expired pairing code' }), {
        status: 404,
        headers: { 'Content-Type': 'application/json', ...corsHeaders },
      });
    }

    if (device.used === 1 || device.status === 'paired') {
      return new Response(JSON.stringify({ error: 'Pairing code has already been used' }), {
        status: 400,
        headers: { 'Content-Type': 'application/json', ...corsHeaders },
      });
    }

    if (device.expires_at) {
      const expiresAt = new Date(device.expires_at).getTime();
      if (expiresAt <= Date.now()) {
        return new Response(JSON.stringify({ error: 'Pairing code has expired' }), {
          status: 400,
          headers: { 'Content-Type': 'application/json', ...corsHeaders },
        });
      }
    }

    // 3. Generate secure random auth_token for device
    const randomBytes = new Uint8Array(32);
    crypto.getRandomValues(randomBytes);
    const rawToken = 'tok_' + Array.from(randomBytes).map((b) => b.toString(16).padStart(2, '0')).join('');
    const tokenHash = await hashToken(rawToken);

    // 4. Bind device strictly to parent's ctx.familyId
    const updateQuery = sanitizedDeviceName
      ? `UPDATE devices SET status = 'paired', used = 1, profile_id = ?, family_id = ?, auth_token = ?, raw_token_pending = ?, expires_at = NULL, device_name = ? WHERE id = ? AND (used = 0 OR used IS NULL)`
      : `UPDATE devices SET status = 'paired', used = 1, profile_id = ?, family_id = ?, auth_token = ?, raw_token_pending = ?, expires_at = NULL WHERE id = ? AND (used = 0 OR used IS NULL)`;

    const bindArgs = sanitizedDeviceName
      ? [profileId, ctx.familyId, tokenHash, rawToken, sanitizedDeviceName, device.id]
      : [profileId, ctx.familyId, tokenHash, rawToken, device.id];

    const updateRes = await db.prepare(updateQuery).bind(...bindArgs).run();

    if (updateRes.meta.changes === 0) {
      return new Response(JSON.stringify({ error: 'Pairing code already used or invalid' }), {
        status: 400,
        headers: { 'Content-Type': 'application/json', ...corsHeaders },
      });
    }

    await bumpFamilySyncVersion(db, ctx.familyId);

    return new Response(
      JSON.stringify({
        success: true,
        message: 'Device successfully paired to your family!',
        pairing_code: normalizedCode,
        family_id: ctx.familyId,
        profile_id: profileId,
        device_id: device.id,
      }),
      {
        status: 200,
        headers: { 'Content-Type': 'application/json', ...corsHeaders },
      }
    );
  } catch (error: any) {
    console.error('v1/devices/pair error:', error);
    return new Response(JSON.stringify({ error: 'internal_error' }), {
      status: 500,
      headers: { 'Content-Type': 'application/json', ...corsHeaders },
    });
  }
};
