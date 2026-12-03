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

  console.log('\n🎉 ALL MULTI-TENANT FAMILY ISOLATION & SYNC TESTS PASSED!\n');
}

main().catch((err) => {
  console.error('❌ MULTI-TENANT TEST FAILED:', err);
  process.exit(1);
});
