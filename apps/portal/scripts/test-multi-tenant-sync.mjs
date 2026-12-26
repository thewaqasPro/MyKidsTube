import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { createClient } from '@libsql/client';
import { getDrizzle } from '../src/db/index.ts';
import { CatalogRepository } from '../src/features/catalog/catalog.repository.ts';
import { CatalogService } from '../src/features/catalog/catalog.service.ts';
import {
  ensureFamilyForUser,
  getFamilySettings,
  bumpFamilySyncVersion,
} from '../src/lib/familyContext.ts';
import { getAuthenticatedDevice } from '../src/lib/auth.ts';
import { createParentSession } from '../src/lib/parentAuth.ts';
import { checkRateLimit } from '../src/lib/rateLimit.ts';
import { getCorsHeaders } from '../src/lib/cors.ts';
import { POST as registerDevice } from '../src/pages/api/v1/devices/register.ts';
import { POST as pairDevice } from '../src/pages/api/v1/devices/pair.ts';
import { GET as deviceStatus } from '../src/pages/api/v1/devices/status/[code].ts';
import { GET as syncDevice } from '../src/pages/api/v1/sync.ts';
import { PUT as putSettings } from '../src/pages/api/v1/parent/settings.ts';
import { POST as postWatch } from '../src/pages/api/metrics/watch.ts';
import { GET as parentAnalytics } from '../src/pages/api/v1/parent/analytics.ts';
import { GET as parentOverview } from '../src/pages/api/v1/parent/overview.ts';
import { PATCH as patchProfile } from '../src/pages/api/v1/parent/profiles.ts';
import { GET as catalog } from '../src/pages/api/v1/catalog.ts';
import { POST as pinLogin } from '../src/pages/api/auth/login.ts';
import { GET as getPin, POST as setPin } from '../src/pages/api/studio/pin.ts';
import { ALL as authRoute } from '../src/pages/api/auth/[...all].ts';
import { POST as crashReport } from '../src/pages/api/v1/crash-reports.ts';
import { runMaintenance } from '../src/lib/maintenance.ts';
import * as usersRoute from '../src/pages/api/studio/users.ts';

process.env.BETTER_AUTH_SECRET ||= 'test-only-secret-for-local-assertions';

function createD1Adapter(client) {
  function makeStatement(sql, boundArgs = []) {
    return {
      bind(...args) {
        return makeStatement(sql, args);
      },
      async first(col) {
        const res = await client.execute({ sql, args: boundArgs });
        const row = res.rows?.[0] ? { ...res.rows[0] } : null;
        if (!row) return null;
        return col ? row[col] : row;
      },
      async all() {
        const res = await client.execute({ sql, args: boundArgs });
        return {
          success: true,
          results: (res.rows || []).map((r) => ({ ...r })),
          meta: { changes: res.rowsAffected ?? 0 },
        };
      },
      async run() {
        const res = await client.execute({ sql, args: boundArgs });
        return {
          success: true,
          meta: { changes: res.rowsAffected ?? 0 },
        };
      },
      async raw() {
        const res = await client.execute({ sql, args: boundArgs });
        return (res.rows || []).map((r) => Object.values(r));
      },
    };
  }

  return {
    prepare(sql) {
      return makeStatement(sql);
    },
    async batch(statements) {
      const results = [];
      for (const st of statements) {
        results.push(await st.run());
      }
      return results;
    },
    async exec(sql) {
      await client.executeMultiple(sql);
      return { count: 1, duration: 0 };
    },
  };
}

async function applyMigrations(client) {
  const migrationsDir = path.resolve('migrations');
  const files = fs.readdirSync(migrationsDir).filter((f) => f.endsWith('.sql')).sort();
  for (const file of files) {
    const sql = fs.readFileSync(path.join(migrationsDir, file), 'utf8');
    await client.executeMultiple(sql);
  }
}

async function main() {
  console.log('\n🧪 Running Multi-Tenant Family Isolation & Sync Tests...\n');
  const client = createClient({ url: ':memory:' });
  await applyMigrations(client);
  await client.execute('PRAGMA foreign_keys = ON'); // D1 always enforces them
  const d1 = createD1Adapter(client);
  const drizzleDb = getDrizzle(d1);

  // 1. Provision two isolated parent accounts -> two separate families
  const now = Math.floor(Date.now() / 1000);
  await client.execute({
    sql: `INSERT INTO user (id, name, email, role, created_at, updated_at) VALUES (?, ?, ?, 'parent', ?, ?)`,
    args: ['user_a', 'Alice', 'alice@example.com', now, now],
  });
  await client.execute({
    sql: `INSERT INTO user (id, name, email, role, created_at, updated_at) VALUES (?, ?, ?, 'parent', ?, ?)`,
    args: ['user_b', 'Bob', 'bob@example.com', now, now],
  });

  const famA = await ensureFamilyForUser(d1, 'user_a', 'Alice');
  const famB = await ensureFamilyForUser(d1, 'user_b', 'Bob');
  assert.notEqual(famA, famB, 'Each user must receive a distinct family workspace');
  assert.ok(famA.startsWith('fam_'), 'Family A ID must have fam_ prefix');
  assert.ok(famB.startsWith('fam_'), 'Family B ID must have fam_ prefix');

  // Re-calling ensureFamilyForUser must be idempotent
  const famA2 = await ensureFamilyForUser(d1, 'user_a', 'Alice');
  assert.equal(famA2, famA, 'ensureFamilyForUser must return same familyId');
  console.log('  ✅ Isolated family provisioning verified (Alice:', famA, ', Bob:', famB, ')');

  // 2. Both families ingest the SAME YouTube video ID independently without collision
  const sharedYtId = 'dQw4w9WgXcQ';
  const rowIdA = await CatalogRepository.upsertVideo(drizzleDb, {
    id: sharedYtId,
    youtubeId: sharedYtId,
    familyId: famA,
    title: 'Alice Video',
    categoryId: 'cartoons',
  });
  const rowIdB = await CatalogRepository.upsertVideo(drizzleDb, {
    id: sharedYtId,
    youtubeId: sharedYtId,
    familyId: famB,
    title: 'Bob Video',
    categoryId: 'music',
  });

  assert.notEqual(rowIdA, rowIdB, 'Per-family video row IDs must not collide');
  const videosA = await CatalogRepository.getAllVideos(drizzleDb, famA);
  const videosB = await CatalogRepository.getAllVideos(drizzleDb, famB);
  assert.equal(videosA.length, 1);
  assert.equal(videosA[0].title, 'Alice Video');
  assert.equal(videosB.length, 1);
  assert.equal(videosB[0].title, 'Bob Video');
  assert.equal(await CatalogRepository.countByYoutubeId(drizzleDb, sharedYtId), 2);
  console.log('  ✅ Cross-family catalog isolation & shared YouTube ID deduplication verified');

  // 3. Alice deleting her video must NOT delete Bob's video
  const delRes = await CatalogService.deleteVideo(drizzleDb, sharedYtId, undefined, famA);
  assert.equal(delRes.success, true);
  assert.equal((await CatalogRepository.getAllVideos(drizzleDb, famA)).length, 0);
  assert.equal((await CatalogRepository.getAllVideos(drizzleDb, famB)).length, 1);
  assert.equal(await CatalogRepository.countByYoutubeId(drizzleDb, sharedYtId), 1);
  console.log('  ✅ Cross-family delete isolation verified (Alice delete preserved Bob video)');

  // 4. Sync version bumping & family_settings isolation
  const settingsA0 = await getFamilySettings(d1, famA);
  const settingsB0 = await getFamilySettings(d1, famB);
  assert.equal(settingsA0.sync_version, 1);
  assert.equal(settingsB0.sync_version, 1);

  const nextVerA = await bumpFamilySyncVersion(d1, famA);
  assert.equal(nextVerA, 2);
  assert.equal((await getFamilySettings(d1, famA)).sync_version, 2);
  assert.equal((await getFamilySettings(d1, famB)).sync_version, 1, 'Family B sync_version must be untouched');
  console.log('  ✅ Family settings & incremental sync_version isolation verified');

  // 5. Full pairing flow through the real route handlers (owner session = default_family)
  const env = { DB: d1 };
  const call = (handler, urlPath, { method = 'GET', token, body, params = {}, ip = '198.51.100.1' } = {}) =>
    handler({
      locals: { env },
      params,
      request: new Request(`https://portal.test${urlPath}`, {
        method,
        headers: {
          'Content-Type': 'application/json',
          'CF-Connecting-IP': ip,
          ...(token ? { Authorization: `Bearer ${token}` } : {}),
        },
        body: body ? JSON.stringify(body) : undefined,
      }),
    });
  const parentToken = await createParentSession(d1);

  const reg = await (await call(registerDevice, '/api/v1/devices/register', { method: 'POST', body: {} })).json();
  // The kid device polls while the parent, on the same IP, types the code
  for (let i = 0; i < 12; i++) {
    const poll = await call(deviceStatus, '/status', { params: { code: reg.pairing_code } });
    assert.equal(poll.status, 200);
  }
  const paired = await call(pairDevice, '/api/v1/devices/pair', {
    method: 'POST',
    token: parentToken,
    body: { pairing_code: reg.pairing_code },
  });
  assert.equal(paired.status, 200, 'Status polling must not rate-limit the parent pairing from the same IP');
  const claimed = await (await call(deviceStatus, '/status', { params: { code: reg.pairing_code } })).json();
  assert.ok(claimed.auth_token, 'Paired device must receive its token');

  // Simulate a device paired long ago, including rows written before pairing cleared expires_at
  await client.execute({
    sql: 'UPDATE devices SET expires_at = ? WHERE id = ?',
    args: [new Date(Date.now() - 86400000).toISOString(), reg.device_id],
  });
  const devReq = { locals: { env }, request: new Request('https://portal.test/', { headers: { Authorization: `Bearer ${claimed.auth_token}` } }) };
  assert.ok(await getAuthenticatedDevice(devReq), 'Paired device must outlive its 10-minute pairing code');
  const synced = await call(syncDevice, '/api/v1/sync', { token: claimed.auth_token });
  assert.equal(synced.status, 200);
  await client.execute({ sql: "UPDATE devices SET status = 'revoked' WHERE id = ?", args: [reg.device_id] });
  assert.equal((await call(syncDevice, '/api/v1/sync', { token: claimed.auth_token })).status, 401, 'Unpaired device must be rejected');
  await client.execute({ sql: "UPDATE devices SET status = 'paired' WHERE id = ?", args: [reg.device_id] });
  console.log('  ✅ Pairing survives code expiry and same-network polling; revoked devices are rejected');

  // 6. "Unlimited" screen time round-trips as 0
  const unlimited = await (await call(putSettings, '/s', { method: 'PUT', token: parentToken, body: { daily_limit_minutes: 0 } })).json();
  assert.equal(unlimited.settings.daily_limit_minutes, 0);
  const tooSmall = await (await call(putSettings, '/s', { method: 'PUT', token: parentToken, body: { daily_limit_minutes: 1 } })).json();
  assert.equal(tooSmall.settings.daily_limit_minutes, 5);
  console.log('  ✅ Unlimited session limit preserved');

  // 7. Watch batches: removed videos are acknowledged but not stored; >50 distinct IDs work
  await CatalogRepository.upsertVideo(drizzleDb, {
    id: 'aaaaaaaaaaa', youtubeId: 'aaaaaaaaaaa', familyId: 'default_family', title: 'Kept', categoryId: 'cartoons',
  });
  const events = [{ id: 'e_ok', video_id: 'aaaaaaaaaaa', seconds_watched: 30, device_id: 'spoofed' }];
  for (let i = 0; i < 120; i++) events.push({ id: `e_gone_${i}`, video_id: `gone_${i}`, seconds_watched: 30 });
  const watch = await (await call(postWatch, '/w', { method: 'POST', token: claimed.auth_token, body: { events } })).json();
  assert.equal(watch.synced_ids.length, 121);
  assert.equal(watch.skipped_count, 120);
  const stored = (await client.execute('SELECT id, device_id FROM watch_events')).rows;
  assert.equal(stored.length, 1);
  assert.equal(stored[0].device_id, reg.device_id, 'Device events must use the authenticated device id');
  console.log('  ✅ Watch batches tolerate removed videos and large ID sets');

  // 8. One parent must not see other accounts, nor be able to change roles
  const users = await (await call(usersRoute.GET, '/u', { token: parentToken })).json();
  assert.deepEqual(users.users, [], 'Other families must not be listed');
  assert.equal(usersRoute.POST, undefined);

  // 9. CORS trusts exact hosts only
  const allowed = (origin) =>
    getCorsHeaders(new Request('https://portal.test/', { headers: { Origin: origin } }), { isStateChanging: true })['Access-Control-Allow-Origin'];
  assert.equal(allowed('https://kids.waqas.pro'), 'https://kids.waqas.pro');
  assert.equal(allowed('https://mykidstube.kidstube.workers.dev'), 'https://mykidstube.kidstube.workers.dev');
  assert.equal(allowed('https://waqas.pro.evil.com'), undefined);
  assert.equal(allowed('https://evil.workers.dev'), undefined);

  // 10. Limits still apply inside a bucket
  const ipReq = new Request('https://portal.test/', { headers: { 'x-real-ip': '203.0.113.9' } });
  assert.equal(checkRateLimit(ipReq, 1, 60000, 'a').allowed, true);
  assert.equal(checkRateLimit(ipReq, 1, 60000, 'a').allowed, false);
  assert.equal(checkRateLimit(ipReq, 1, 60000, 'b').allowed, true);
  console.log('  ✅ Account privacy, CORS and rate-limit buckets verified');

  // 11. Watch batches: resends don't double-count, phone-only profile ids map to the paired child, bad dates survive
  const token = claimed.auth_token;
  const one = async (sql, args = []) => (await client.execute({ sql, args })).rows[0];
  await client.execute('DELETE FROM watch_events');
  await client.execute('UPDATE videos SET views = 0, watch_seconds = 0');
  const repeat = { events: [
    { id: 'r1', video_id: 'aaaaaaaaaaa', seconds_watched: 100, video_duration: 100, profile_id: 'kid_1', watched_at: Date.now() },
    { id: 'r2', video_id: 'aaaaaaaaaaa', seconds_watched: 5, profile_id: 'no-profile', watched_at: 'garbage' },
  ] };
  for (let i = 0; i < 2; i++) {
    const res = await call(postWatch, '/w', { method: 'POST', token, body: repeat });
    assert.equal(res.status, 200);
    assert.deepEqual((await res.json()).synced_ids, ['r1', 'r2']);
  }
  const counted = await one("SELECT views, watch_seconds FROM videos WHERE youtube_id = 'aaaaaaaaaaa' AND family_id = 'default_family'");
  assert.deepEqual([Number(counted.views), Number(counted.watch_seconds)], [2, 105], 'A resent event must count once');
  const childId = (await one('SELECT profile_id FROM devices WHERE id = ?', [reg.device_id])).profile_id;
  assert.equal(Number((await one('SELECT COUNT(*) n FROM watch_events WHERE profile_id = ?', [childId])).n), 2);

  // Only what was really saved is acknowledged
  const brokenDb = { ...d1, batch: async () => { throw new Error('D1 down'); } };
  const originalError = console.error;
  console.error = () => {};
  const failedRes = await postWatch({ locals: { env: { DB: brokenDb } }, params: {}, request: new Request('https://portal.test/w', {
    method: 'POST', headers: { Authorization: `Bearer ${token}` }, body: JSON.stringify({ events: [{ id: 'lost', video_id: 'aaaaaaaaaaa', seconds_watched: 30 }] }),
  }) });
  console.error = originalError;
  assert.equal(failedRes.status, 503);
  assert.deepEqual((await failedRes.json()).synced_ids, []);
  console.log('  ✅ Watch events are counted once and only acknowledged when saved');

  // 12. Parent analytics
  const report = await (await call(parentAnalytics, `/a?profile_id=${childId}&device_id=${reg.device_id}&tz_offset=300`, { token: parentToken })).json();
  assert.equal(report.total_seconds, 105);
  assert.equal(report.today_seconds, 105);
  assert.equal(report.total_sessions, 2);
  assert.equal(report.retention_funnel.reduce((n, s) => n + s.count, 0), 2);
  assert.equal(report.daily_breakdown.length, 7);
  assert.equal(report.loved_videos[0].title, 'Kept');
  assert.equal((await (await call(parentAnalytics, '/a?device_id=other', { token: parentToken })).json()).total_seconds, 0);
  assert.equal((await call(parentAnalytics, '/a', { token })).status, 401, 'Kid devices must not read parent analytics');
  console.log('  ✅ Parent analytics verified');

  // 13. Per-child rules, bedtime and PIN reset reach the device; parents still see family settings
  const put = (body) => call(putSettings, '/s', { method: 'PUT', token: parentToken, body });
  const patch = (body) => call(patchProfile, '/p', { method: 'PATCH', token: parentToken, body: { id: childId, ...body } });
  const deviceSettings = async () => (await (await call(syncDevice, '/api/v1/sync?app_version=1.7.0', { token })).json()).settings;
  await put({ daily_limit_minutes: 60, bedtime_start: '20:00', bedtime_end: '07:00', reset_device_pins: true });
  assert.equal((await patch({ daily_limit_minutes: 30, bedtime_start: 'off', remote_paused: true })).status, 200);
  let seen = await deviceSettings();
  assert.deepEqual([seen.daily_limit_minutes, seen.bedtime_start, seen.remote_paused], [30, null, true]);
  assert.ok(seen.pin_reset_at);
  await patch({ daily_limit_minutes: null, bedtime_start: null, remote_paused: false });
  seen = await deviceSettings();
  assert.deepEqual([seen.daily_limit_minutes, seen.bedtime_start, seen.bedtime_end, seen.remote_paused], [60, '20:00', '07:00', false]);
  const overview = await (await call(parentOverview, '/o', { token: parentToken })).json();
  const seenDevice = overview.devices.find((d) => d.id === reg.device_id);
  assert.ok(seenDevice.last_seen_at);
  assert.equal(overview.videos[0].stream_url, '', 'Without a media server clients play from YouTube');
  assert.equal((await call(patchProfile, '/p', { method: 'PATCH', token, body: { id: childId, remote_paused: false } })).status, 401);
  assert.equal((await put({ bedtime_start: '25:00', bedtime_end: '07:00' })).status, 200);
  assert.equal((await deviceSettings()).bedtime_start, null, 'Invalid bedtime must switch it off');
  assert.equal((await call(catalog, '/c')).status, 200);
  console.log('  ✅ Child rules, bedtime, PIN reset and device status verified');

  // 14. PIN: default forces a change, custom one is hashed and logs in, wrong guesses are limited durably
  const login = (pin, ip) => call(pinLogin, '/login', { method: 'POST', body: { pin }, ip });
  assert.equal((await (await login('1234')).json()).must_change_pin, true);
  assert.equal((await call(setPin, '/pin', { method: 'POST', token: parentToken, body: { pin: '1234' } })).status, 400);
  assert.equal((await call(setPin, '/pin', { method: 'POST', token: parentToken, body: { pin: '408215' } })).status, 200);
  const storedPin = await one("SELECT pin_hash, parent_pin FROM families WHERE id = 'default_family'");
  assert.ok(String(storedPin.pin_hash).startsWith('pbkdf2$'));
  assert.equal(storedPin.parent_pin, null);
  assert.equal((await login('408215')).status, 200);
  assert.equal((await login('1234')).status, 401, 'The default PIN stops working once a PIN is set');
  const pinInfo = await (await call(getPin, '/pin', { token: parentToken })).json();
  assert.equal(pinInfo.hasCustomPin, true);
  assert.equal('pinLength' in pinInfo, false);
  let last;
  for (let i = 0; i < 11; i++) last = await login('9999', '203.0.113.77');
  assert.equal(last.status, 429);
  assert.equal((await login('408215', '203.0.113.77')).status, 429, 'A locked-out address stays locked even with the right PIN');
  assert.equal((await login('408215', '203.0.113.78')).status, 200);
  console.log('  ✅ PIN hashing, forced change and lockout verified');

  // 15. Account lifecycle through the real auth route
  const auth = (sub, body, bearer) => call(authRoute, `/api/auth/${sub}`, { method: 'POST', body, token: bearer, params: { all: sub }, ip: '203.0.113.90' });
  const signup = await auth('sign-up/email', { name: 'Cara', email: 'cara@example.com', password: 'first-password', role: 'admin' });
  assert.equal(signup.status, 200, await signup.clone().text());
  const caraToken = signup.headers.get('set-auth-token');
  const caraId = (await signup.json()).user.id;
  const caraFamily = (await one('SELECT id FROM families WHERE owner_user_id = ?', [caraId])).id;
  assert.equal((await one('SELECT role FROM user WHERE id = ?', [caraId])).role, 'parent', 'A role sent by the client is ignored');
  await CatalogRepository.upsertVideo(drizzleDb, { id: 'bbbbbbbbbbb', youtubeId: 'bbbbbbbbbbb', familyId: caraFamily, title: 'Cara Video', categoryId: 'cartoons' });
  const caraReg = await (await call(registerDevice, '/r', { method: 'POST', body: {}, ip: '203.0.113.91' })).json();
  assert.equal((await call(pairDevice, '/p', { method: 'POST', token: caraToken, body: { pairing_code: caraReg.pairing_code }, ip: '203.0.113.91' })).status, 200);
  const caraDevice = await (await call(deviceStatus, '/status', { params: { code: caraReg.pairing_code } })).json();
  assert.equal((await call(postWatch, '/w', { method: 'POST', token: caraDevice.auth_token, body: { events: [{ id: 'c1', video_id: 'bbbbbbbbbbb', seconds_watched: 50 }] } })).status, 200);
  assert.equal(Number((await one('SELECT COUNT(*) n FROM watch_events WHERE family_id = ?', [caraFamily])).n), 1);

  const changed = await auth('change-password', { currentPassword: 'first-password', newPassword: 'second-password', revokeOtherSessions: true }, caraToken);
  assert.equal(changed.status, 200, await changed.clone().text());
  assert.equal((await auth('sign-in/email', { email: 'cara@example.com', password: 'first-password' })).status, 401);
  const again = await auth('sign-in/email', { email: 'cara@example.com', password: 'second-password' });
  const freshToken = again.headers.get('set-auth-token');
  assert.notEqual((await auth('delete-user', { password: 'wrong-password' }, freshToken)).status, 200);
  const gone = await auth('delete-user', { password: 'second-password' }, freshToken);
  assert.equal(gone.status, 200, await gone.clone().text());
  for (const [table, column, value] of [
    ['user', 'id', caraId], ['session', 'user_id', caraId], ['families', 'id', caraFamily], ['videos', 'family_id', caraFamily],
    ['child_profiles', 'family_id', caraFamily], ['family_settings', 'family_id', caraFamily],
    ['devices', 'family_id', caraFamily], ['watch_events', 'family_id', caraFamily],
  ]) {
    assert.equal(Number((await one(`SELECT COUNT(*) n FROM ${table} WHERE ${column} = ?`, [value])).n), 0, `${table} must be empty after deletion`);
  }
  assert.ok(await one("SELECT 1 x FROM videos WHERE family_id = 'default_family'"), 'Other families are untouched');
  assert.notEqual((await auth('request-password-reset', { email: 'alice@example.com' })).status, 200, 'Reset is off until email is configured');
  console.log('  ✅ Sign-up, password change and account deletion verified');

  // 15b. With email configured: the reset link works once
  const realFetch = globalThis.fetch;
  let mail;
  globalThis.fetch = async (_url, init) => { mail = JSON.parse(init.body); return new Response('{}'); };
  Object.assign(env, { RESEND_API_KEY: 'test', EMAIL_FROM: 'KidsTube <noreply@example.com>' });
  await auth('sign-up/email', { name: 'Dan', email: 'dan@example.com', password: 'first-password' });
  assert.equal((await auth('request-password-reset', { email: 'dan@example.com', redirectTo: '/reset-password' })).status, 200);
  globalThis.fetch = realFetch;
  const resetToken = mail.text.match(/reset-password\/([^?\s]+)/)[1];
  assert.equal((await auth('reset-password', { newPassword: 'third-password', token: resetToken })).status, 200);
  assert.notEqual((await auth('reset-password', { newPassword: 'fourth-password', token: resetToken })).status, 200);
  assert.equal((await auth('sign-in/email', { email: 'dan@example.com', password: 'third-password' })).status, 200);
  console.log('  ✅ Password reset verified');

  // 16. Maintenance removes only stale rows
  await client.execute({ sql: "INSERT INTO watch_events (id, family_id, video_id, device_id, seconds_watched, event_at) SELECT 'old', 'default_family', id, 'd', 5, '2020-01-01T00:00:00.000Z' FROM videos WHERE family_id = 'default_family' LIMIT 1", args: [] });
  await client.execute("INSERT INTO devices (id, family_id, device_name, pairing_code, status, created_at, expires_at) VALUES ('stale', 'default_family', 'Old', 'OLD-000', 'pending', '2020-01-01T00:00:00.000Z', '2020-01-01T00:10:00.000Z')");
  await runMaintenance(d1);
  assert.equal(await one("SELECT 1 x FROM watch_events WHERE id = 'old'"), undefined);
  assert.equal(await one("SELECT 1 x FROM devices WHERE id = 'stale'"), undefined);
  assert.ok(await one('SELECT 1 x FROM devices WHERE id = ?', [reg.device_id]), 'Paired devices stay');
  assert.equal(Number((await one('SELECT COUNT(*) n FROM watch_events')).n), 2);

  // 17. Crash reports carry code locations only
  let logged = '';
  console.error = (line) => { logged += line; };
  const crash = await call(crashReport, '/crash', { method: 'POST', body: { type: 'StateError', message: 'secret title', frames: ['package:safe_tube/main.dart 12:3'] } });
  console.error = originalError;
  assert.equal(crash.status, 202);
  assert.ok(logged.includes('safe_tube') && !logged.includes('secret title'));
  console.log('  ✅ Nightly cleanup and crash reports verified');

  console.log('\n🎉 ALL MULTI-TENANT FAMILY ISOLATION & SYNC TESTS PASSED!\n');
}

main().catch((err) => {
  console.error('❌ MULTI-TENANT TEST FAILED:', err);
  process.exit(1);
});
