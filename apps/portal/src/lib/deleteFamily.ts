import type { D1Database } from '@cloudflare/workers-types';

/** Permanently removes a parent's family and everything in it, children and watch history included. */
export async function deleteFamilyOfUser(db: D1Database, userId: string): Promise<void> {
  const { results } = await db
    .prepare('SELECT id FROM families WHERE owner_user_id = ?')
    .bind(userId)
    .all<{ id: string }>();
  for (const { id } of results) {
    // The shared starter library belongs to no single account
    if (id === 'default_family') continue;
    const run = (sql: string) => db.prepare(sql).bind(id);
    await db.batch([
      run('DELETE FROM watch_events WHERE family_id = ?'),
      run('DELETE FROM profile_video_assignments WHERE video_id IN (SELECT id FROM videos WHERE family_id = ?)'),
      run('DELETE FROM profile_video_assignments WHERE profile_id IN (SELECT id FROM child_profiles WHERE family_id = ?)'),
      run('DELETE FROM videos WHERE family_id = ?'),
      run('DELETE FROM device_profile_links WHERE device_id IN (SELECT id FROM devices WHERE family_id = ?)'),
      run('DELETE FROM device_profile_links WHERE profile_id IN (SELECT id FROM child_profiles WHERE family_id = ?)'),
      run('DELETE FROM devices WHERE family_id = ?'),
      run('DELETE FROM categories WHERE family_id = ?'),
      run('DELETE FROM child_profiles WHERE family_id = ?'),
      run('DELETE FROM family_settings WHERE family_id = ?'),
      run('DELETE FROM families WHERE id = ?'),
    ]);
  }
}
