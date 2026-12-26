import type { APIRoute } from 'astro';
import { getCorsHeaders, handleOptions } from '../../../lib/cors';
import { resolveParentContext } from '../../../lib/familyContext';

export const OPTIONS: APIRoute = async ({ request }) => {
  return handleOptions(request, ['GET', 'OPTIONS']);
};

/**
 * GET /api/studio/users
 * Returns only the signed-in parent's own account.
 *
 * Sign-up is public and every account gets role 'parent', so 'parent' is not an admin role:
 * this route must never list other families' accounts or let one parent change another's role.
 */
export const GET: APIRoute = async (context) => {
  const { ctx, errorResponse } = await resolveParentContext(context);
  if (errorResponse || !ctx) return errorResponse!;

  const corsHeaders = getCorsHeaders(context.request, { methods: ['GET', 'OPTIONS'], isStateChanging: false });

  try {
    const res: any = await ctx.db
      .prepare('SELECT id, name, email, email_verified, role, created_at, updated_at FROM user WHERE id = ?')
      .bind(ctx.userId)
      .all();

    return new Response(JSON.stringify({ users: res.results || [] }), {
      status: 200,
      headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store', ...corsHeaders },
    });
  } catch (error: any) {
    console.error('studio/users GET error:', error);
    return new Response(JSON.stringify({ error: 'internal_error' }), {
      status: 500,
      headers: { 'Content-Type': 'application/json', ...corsHeaders },
    });
  }
};
