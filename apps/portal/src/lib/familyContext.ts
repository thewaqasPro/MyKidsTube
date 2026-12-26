import type { D1Database } from '@cloudflare/workers-types';
import { getAuthenticatedDevice, getAuthenticatedParent } from './auth';
import { getDatabase } from './db';
import { getCorsHeaders } from './cors';

export interface FamilySettingsData {
  family_id: string;
  daily_limit_minutes: number;
  autoplay_enabled: boolean;
  skip_intro_long_videos: boolean;
  skip_intro_shorts: boolean;
  skip_intro_seconds: number;
  remote_paused: boolean;
  remote_lock_message: string;
  multi_profiles_enabled: boolean;
  player_sidebar_enabled: boolean;
  bedtime_start: string | null;
  bedtime_end: string | null;
  pin_reset_at: string | null;
  sync_version: number;
  updated_at: string;
}

export interface ParentAuthContext {
  kind: 'parent';
  userId: string;
  familyId: string;
  user: any;
  db: D1Database;
}

export interface DeviceAuthContext {
  kind: 'device';
  deviceId: string;
  familyId: string;
  profileId: string;
  deviceName: string;
  lastSeenAt: string | null;
  user: any;
  db: D1Database;
}

export type SyncAuthContext = ParentAuthContext | DeviceAuthContext;

function generateId(prefix: string): string {
  return `${prefix}_${crypto.randomUUID().replace(/-/g, '').slice(0, 12)}`;
}

/**
 * Ensures the given Better-Auth user has an isolated Family workspace,
 * default child profile, and family_settings row. Safe to call repeatedly.
 */
export async function ensureFamilyForUser(
  db: D1Database,
  userId: string,
  userName?: string | null
): Promise<string> {
  if (!userId || userId === 'legacy_parent') {
    await ensureFamilySettingsRow(db, 'default_family');
    return 'default_family';
  }

  const existing: any = await db
    .prepare('SELECT id FROM families WHERE owner_user_id = ? LIMIT 1')
    .bind(userId)
    .first()
    .catch(() => null);

  if (existing?.id) {
    await ensureFamilySettingsRow(db, String(existing.id));
    return String(existing.id);
  }

  const familyId = generateId('fam');
  const now = new Date().toISOString();
  const displayName = (userName || '').trim();
  const familyName = displayName ? `${displayName}'s Family` : 'My Family';

  await db
    .prepare('INSERT OR IGNORE INTO families (id, name, owner_user_id, created_at) VALUES (?, ?, ?, ?)')
    .bind(familyId, familyName, userId, now)
    .run();

  // Re-read in case of concurrent creation race on unique owner_user_id
  const confirmed: any = await db
    .prepare('SELECT id FROM families WHERE owner_user_id = ? LIMIT 1')
    .bind(userId)
    .first()
    .catch(() => null);

  const resolvedFamilyId = confirmed?.id ? String(confirmed.id) : familyId;

  // Create default child profile if family has none yet
  const existingProfile: any = await db
    .prepare('SELECT id FROM child_profiles WHERE family_id = ? LIMIT 1')
    .bind(resolvedFamilyId)
    .first()
    .catch(() => null);

  if (!existingProfile?.id) {
    const profileId = generateId('prof');
    await db
      .prepare(
        'INSERT OR IGNORE INTO child_profiles (id, family_id, name, avatar_icon, age_bracket, created_at) VALUES (?, ?, ?, ?, ?, ?)'
      )
      .bind(profileId, resolvedFamilyId, 'All Kids', 'stars', 'all', now)
      .run();
  }

  await ensureFamilySettingsRow(db, resolvedFamilyId);
  return resolvedFamilyId;
}

export async function ensureFamilySettingsRow(db: D1Database, familyId: string): Promise<void> {
  const now = new Date().toISOString();
  await db
    .prepare(
      `INSERT OR IGNORE INTO family_settings (
        family_id, daily_limit_minutes, autoplay_enabled,
        skip_intro_long_videos, skip_intro_shorts, skip_intro_seconds,
        remote_paused, remote_lock_message, sync_version, updated_at
      ) VALUES (?, 60, 1, 1, 0, 5, 0, '', 1, ?)`
    )
    .bind(familyId, now)
    .run()
    .catch(() => null);
}

export async function getFamilySettings(db: D1Database, familyId: string): Promise<FamilySettingsData> {
  await ensureFamilySettingsRow(db, familyId);
  const row: any = await db
    .prepare('SELECT * FROM family_settings WHERE family_id = ? LIMIT 1')
    .bind(familyId)
    .first()
    .catch(() => null);

  return {
    family_id: familyId,
    daily_limit_minutes: Number(row?.daily_limit_minutes ?? 60),
    autoplay_enabled: Boolean(row?.autoplay_enabled ?? 1),
    skip_intro_long_videos: Boolean(row?.skip_intro_long_videos ?? 1),
    skip_intro_shorts: Boolean(row?.skip_intro_shorts ?? 0),
    skip_intro_seconds: Number(row?.skip_intro_seconds ?? 5),
    remote_paused: Boolean(row?.remote_paused ?? 0),
    remote_lock_message: String(row?.remote_lock_message ?? ''),
    multi_profiles_enabled: Boolean(row?.multi_profiles_enabled ?? 0),
    player_sidebar_enabled: Boolean(row?.player_sidebar_enabled ?? 0),
    bedtime_start: row?.bedtime_start ?? null,
    bedtime_end: row?.bedtime_end ?? null,
    pin_reset_at: row?.pin_reset_at ?? null,
    sync_version: Number(row?.sync_version ?? 1),
    updated_at: String(row?.updated_at ?? new Date().toISOString()),
  };
}

/** Family settings with the child's own rules applied, in the same shape every app version understands. */
export async function getEffectiveSettings(
  db: D1Database,
  familyId: string,
  profileId?: string | null
): Promise<FamilySettingsData> {
  const settings = await getFamilySettings(db, familyId);
  if (!profileId) return settings;
  const child = await db
    .prepare(
      'SELECT daily_limit_minutes, bedtime_start, bedtime_end, remote_paused FROM child_profiles WHERE id = ? AND family_id = ?'
    )
    .bind(profileId, familyId)
    .first<any>();
  if (!child) return settings;
  if (child.daily_limit_minutes !== null) settings.daily_limit_minutes = Number(child.daily_limit_minutes);
  if (child.bedtime_start === 'off') {
    settings.bedtime_start = null;
    settings.bedtime_end = null;
  } else if (child.bedtime_start && child.bedtime_end) {
    settings.bedtime_start = child.bedtime_start;
    settings.bedtime_end = child.bedtime_end;
  }
  settings.remote_paused = settings.remote_paused || Boolean(child.remote_paused);
  return settings;
}

/** Validates a daily limit: 0 means unlimited, otherwise 5 to 480 minutes. */
export function normalizeDailyLimit(value: unknown): number {
  const requested = Number(value);
  return requested === 0 ? 0 : Math.max(5, Math.min(480, Math.floor(requested || 60)));
}

/** "HH:MM" on a 24-hour clock, or null. */
export function normalizeClockTime(value: unknown): string | null {
  return typeof value === 'string' && /^([01]\d|2[0-3]):[0-5]\d$/.test(value) ? value : null;
}

export async function bumpFamilySyncVersion(db: D1Database, familyId: string): Promise<number> {
  await ensureFamilySettingsRow(db, familyId);
  const now = new Date().toISOString();
  const res: any = await db
    .prepare(
      'UPDATE family_settings SET sync_version = COALESCE(sync_version, 1) + 1, updated_at = ? WHERE family_id = ? RETURNING sync_version'
    )
    .bind(now, familyId)
    .first()
    .catch(() => null);

  return Number(res?.sync_version ?? 1);
}

function unauthorizedResponse(request: Request, message: string): Response {
  const corsHeaders = getCorsHeaders(request, { methods: ['GET', 'POST', 'PUT', 'PATCH', 'DELETE', 'OPTIONS'], isStateChanging: false });
  return new Response(JSON.stringify({ error: 'unauthorized', message }), {
    status: 401,
    headers: {
      'Content-Type': 'application/json',
      'Cache-Control': 'no-store',
      ...corsHeaders,
    },
  });
}

/**
 * Resolves an authenticated parent session and their isolated family_id.
 */
export async function resolveParentContext(
  context: any
): Promise<{ ctx?: ParentAuthContext; errorResponse?: Response }> {
  const auth = await getAuthenticatedParent(context);
  if (!auth || auth.user?.role !== 'parent') {
    return { errorResponse: unauthorizedResponse(context.request, 'Parent authentication required') };
  }

  const db = await getDatabase(context);
  if (!db) {
    return {
      errorResponse: new Response(JSON.stringify({ error: 'database_unavailable' }), {
        status: 503,
        headers: { 'Content-Type': 'application/json' },
      }),
    };
  }

  const familyId = await ensureFamilyForUser(db, String(auth.user.id), auth.user.name);
  return {
    ctx: {
      kind: 'parent',
      userId: String(auth.user.id),
      familyId,
      user: auth.user,
      db,
    },
  };
}

/**
 * Resolves an authenticated paired kid device and its assigned family_id/profile_id.
 */
export async function resolveDeviceContext(
  context: any
): Promise<{ ctx?: DeviceAuthContext; errorResponse?: Response }> {
  const auth = await getAuthenticatedDevice(context);
  if (!auth || auth.user?.role !== 'device') {
    return { errorResponse: unauthorizedResponse(context.request, 'Device authentication required') };
  }

  const db = await getDatabase(context);
  if (!db) {
    return {
      errorResponse: new Response(JSON.stringify({ error: 'database_unavailable' }), {
        status: 503,
        headers: { 'Content-Type': 'application/json' },
      }),
    };
  }

  const deviceRow: any = await db
    .prepare('SELECT id, family_id, profile_id, device_name, status, last_seen_at FROM devices WHERE id = ? LIMIT 1')
    .bind(auth.user.id)
    .first()
    .catch(() => null);

  if (!deviceRow || deviceRow.status !== 'paired') {
    return { errorResponse: unauthorizedResponse(context.request, 'Device is not paired or has been revoked') };
  }

  return {
    ctx: {
      kind: 'device',
      deviceId: String(deviceRow.id),
      familyId: String(deviceRow.family_id || 'default_family'),
      profileId: String(deviceRow.profile_id || 'kids_all'),
      deviceName: String(deviceRow.device_name || 'Kids Device'),
      lastSeenAt: deviceRow.last_seen_at ?? null,
      user: auth.user,
      db,
    },
  };
}

/**
 * Resolves either a paired device OR an authenticated parent for shared sync endpoints.
 */
export async function resolveSyncContext(
  context: any
): Promise<{ ctx?: SyncAuthContext; errorResponse?: Response }> {
  const devRes = await resolveDeviceContext(context);
  if (devRes.ctx) return { ctx: devRes.ctx };

  const parentRes = await resolveParentContext(context);
  if (parentRes.ctx) return { ctx: parentRes.ctx };

  return { errorResponse: unauthorizedResponse(context.request, 'Device or parent authentication required') };
}

/**
 * Resolves familyId for catalog/profile endpoints.
 * Authenticated parents/devices strictly receive their own familyId.
 * Unauthenticated web/standalone requests are sandboxed to 'default_family'.
 */
export async function resolveCatalogViewerContext(
  context: any
): Promise<{ familyId: string; profileId?: string; isAuthenticated: boolean }> {
  const devRes = await resolveDeviceContext(context).catch(() => ({ ctx: undefined }));
  if (devRes.ctx) {
    return {
      familyId: devRes.ctx.familyId,
      profileId: devRes.ctx.profileId,
      isAuthenticated: true,
    };
  }

  const parentRes = await resolveParentContext(context).catch(() => ({ ctx: undefined }));
  if (parentRes.ctx) {
    return {
      familyId: parentRes.ctx.familyId,
      isAuthenticated: true,
    };
  }

  return {
    familyId: 'default_family',
    isAuthenticated: false,
  };
}
