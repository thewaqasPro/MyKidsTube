-- Migration 0009: Multi-Tenant Family Isolation & Cloud Sync Settings
ALTER TABLE families ADD COLUMN owner_user_id TEXT;
CREATE UNIQUE INDEX IF NOT EXISTS idx_families_owner_user ON families (owner_user_id);

ALTER TABLE videos ADD COLUMN family_id TEXT NOT NULL DEFAULT 'default_family';
CREATE INDEX IF NOT EXISTS idx_videos_family_id ON videos (family_id);

ALTER TABLE categories ADD COLUMN family_id TEXT;

ALTER TABLE watch_events ADD COLUMN family_id TEXT DEFAULT 'default_family';
CREATE INDEX IF NOT EXISTS idx_watch_events_family_id ON watch_events (family_id, event_at);

CREATE INDEX IF NOT EXISTS idx_devices_family_id ON devices (family_id);
CREATE INDEX IF NOT EXISTS idx_child_profiles_family_id ON child_profiles (family_id);

CREATE TABLE IF NOT EXISTS family_settings (
    family_id TEXT PRIMARY KEY REFERENCES families (id) ON DELETE CASCADE,
    daily_limit_minutes INTEGER NOT NULL DEFAULT 60,
    autoplay_enabled INTEGER NOT NULL DEFAULT 1,
    skip_intro_long_videos INTEGER NOT NULL DEFAULT 1,
    skip_intro_shorts INTEGER NOT NULL DEFAULT 0,
    skip_intro_seconds INTEGER NOT NULL DEFAULT 5,
    remote_paused INTEGER NOT NULL DEFAULT 0,
    remote_lock_message TEXT DEFAULT '',
    sync_version INTEGER NOT NULL DEFAULT 1,
    updated_at TEXT NOT NULL
);

INSERT OR IGNORE INTO family_settings (
    family_id,
    daily_limit_minutes,
    autoplay_enabled,
    skip_intro_long_videos,
    skip_intro_shorts,
    skip_intro_seconds,
    remote_paused,
    remote_lock_message,
    sync_version,
    updated_at
) VALUES (
    'default_family',
    60,
    1,
    1,
    0,
    5,
    0,
    '',
    1,
    CURRENT_TIMESTAMP
);
