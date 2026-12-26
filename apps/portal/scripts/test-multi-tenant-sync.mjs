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
  const call = (handler, urlPath, { method = 'GET', token, body, params = {} } = {}) =>
    handler({
      locals: { env },
      params,
      request: new Request(`https://portal.test${urlPath}`, {
        method,
        headers: {
          'Content-Type': 'application/json',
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

  console.log('\n🎉 ALL MULTI-TENANT FAMILY ISOLATION & SYNC TESTS PASSED!\n');
}

main().catch((err) => {
  console.error('❌ MULTI-TENANT TEST FAILED:', err);
  process.exit(1);
});
