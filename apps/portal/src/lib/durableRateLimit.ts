import type { D1Database } from '@cloudflare/workers-types';
import { checkRateLimit, getClientIp } from './rateLimit';
import { hashToken } from './parentAuth';

export interface DurableLimit {
  bucket: string;
  max: number;
  windowMs: number;
}

export const PIN_FAILURES: DurableLimit = { bucket: 'pin-failures', max: 10, windowMs: 15 * 60_000 };

const keyFor = (request: Request, bucket: string) => hashToken(`${bucket}:${getClientIp(request)}`);

/** Counts one hit in D1, so the limit is shared by all Worker instances and survives restarts. */
export async function hitRateLimit(
  request: Request,
  db: D1Database | null | undefined,
  { bucket, max, windowMs }: DurableLimit
): Promise<{ allowed: boolean; remaining: number }> {
  if (!db) return checkRateLimit(request, max, windowMs, bucket);
  try {
    const now = Date.now();
    const row = await db
      .prepare(
        `INSERT INTO rate_limits (key, count, reset_at) VALUES (?1, 1, ?2)
         ON CONFLICT (key) DO UPDATE SET
           count = CASE WHEN reset_at <= ?3 THEN 1 ELSE count + 1 END,
           reset_at = CASE WHEN reset_at <= ?3 THEN ?2 ELSE reset_at END
         RETURNING count`
      )
      .bind(await keyFor(request, bucket), now + windowMs, now)
      .first<{ count: number }>();
    const count = Number(row?.count ?? 1);
    return { allowed: count <= max, remaining: Math.max(0, max - count) };
  } catch (err) {
    console.error('Durable rate limit unavailable, using per-instance limit:', err);
    return checkRateLimit(request, max, windowMs, bucket);
  }
}

/** True once the limit is used up, without counting a hit. */
export async function isRateLimited(request: Request, db: D1Database, limit: DurableLimit): Promise<boolean> {
  const row = await db
    .prepare('SELECT count FROM rate_limits WHERE key = ? AND reset_at > ?')
    .bind(await keyFor(request, limit.bucket), Date.now())
    .first<{ count: number }>()
    .catch(() => null);
  return Number(row?.count ?? 0) >= limit.max;
}

export async function clearRateLimit(request: Request, db: D1Database, limit: DurableLimit): Promise<void> {
  await db.prepare('DELETE FROM rate_limits WHERE key = ?').bind(await keyFor(request, limit.bucket)).run().catch(() => null);
}
