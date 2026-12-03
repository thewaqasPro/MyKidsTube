import type { APIRoute } from 'astro';
import { getDrizzle } from '../../../db';
import { adminSettings } from '../../../db/schema/devices';
import { families } from '../../../db/schema/profiles';
import { eq } from 'drizzle-orm';
import { resolveParentContext } from '../../../lib/familyContext';
import { getCorsHeaders, handleOptions } from '../../../lib/cors';

export const OPTIONS: APIRoute = async ({ request }) => {
  return handleOptions(request, ['GET', 'POST', 'OPTIONS']);
};

export const GET: APIRoute = async (context) => {
  const { ctx, errorResponse } = await resolveParentContext(context);
  if (errorResponse || !ctx) return errorResponse!;

  const corsHeaders = getCorsHeaders(context.request, { methods: ['GET', 'POST', 'OPTIONS'], isStateChanging: false });
  const drizzleDb = getDrizzle(ctx.db);

  try {
    let pinValue = '1234';
    const familyRow = await drizzleDb
      .select({ parentPin: families.parentPin })
      .from(families)
      .where(eq(families.id, ctx.familyId))
      .get();

    if (familyRow?.parentPin) {
      pinValue = familyRow.parentPin;
    } else if (ctx.familyId === 'default_family') {
      const row = await drizzleDb
        .select()
        .from(adminSettings)
        .where(eq(adminSettings.key, 'parent_pin'))
        .get();
      if (row?.value) pinValue = row.value;
    }

    return new Response(
      JSON.stringify({
        hasCustomPin: Boolean(pinValue && pinValue !== '1234'),
        pinLength: pinValue.length || 4,
      }),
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
  const drizzleDb = getDrizzle(ctx.db);

  try {
    const body = (await context.request.json().catch(() => ({}))) as Record<string, unknown>;
    const pin = String(body.pin || '').trim();

    if (!pin || !/^\d{4,6}$/.test(pin)) {
      return new Response(
        JSON.stringify({ error: 'PIN must be between 4 and 6 digits (numbers only).' }),
        { status: 400, headers: { 'Content-Type': 'application/json', ...corsHeaders } }
      );
    }

    // Update this family's scoped parent PIN
    await drizzleDb
      .update(families)
      .set({ parentPin: pin })
      .where(eq(families.id, ctx.familyId));

    // Also sync legacy admin_settings only for default_family quick PIN compatibility
    if (ctx.familyId === 'default_family') {
      await drizzleDb
        .insert(adminSettings)
        .values({
          key: 'parent_pin',
          value: pin,
        })
        .onConflictDoUpdate({
          target: adminSettings.key,
          set: { value: pin },
        });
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
