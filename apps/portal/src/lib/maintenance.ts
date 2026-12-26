import type { D1Database } from '@cloudflare/workers-types';

const DAY_MS = 86_400_000;

/** Nightly cleanup of rows that no longer serve anyone. Paired devices and catalogs are never touched. */
export async function runMaintenance(db: D1Database, now = Date.now()): Promise<void> {
  const iso = (ms: number) => new Date(ms).toISOString();
  await db.batch([
    db.prepare("DELETE FROM devices WHERE status = 'pending' AND expires_at < ?").bind(iso(now - DAY_MS)),
    db.prepare('DELETE FROM parent_sessions WHERE expires_at < ?').bind(iso(now)),
    db.prepare('DELETE FROM session WHERE expires_at < ?').bind(Math.floor(now / 1000)),
    db.prepare('DELETE FROM verification WHERE expires_at < ?').bind(Math.floor(now / 1000)),
    db.prepare('DELETE FROM rate_limits WHERE reset_at < ?').bind(now),
    db.prepare('DELETE FROM watch_events WHERE event_at < ?').bind(iso(now - 365 * DAY_MS)),
  ]);
}
