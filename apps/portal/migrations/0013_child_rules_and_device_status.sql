-- Bedtime window as local "HH:MM"; NULL means no bedtime
ALTER TABLE family_settings ADD COLUMN bedtime_start TEXT;
ALTER TABLE family_settings ADD COLUMN bedtime_end TEXT;
-- Changing this value makes paired devices forget their parent PIN once
ALTER TABLE family_settings ADD COLUMN pin_reset_at TEXT;

-- Per-child overrides; NULL inherits the family value, bedtime_start 'off' disables bedtime for the child
ALTER TABLE child_profiles ADD COLUMN daily_limit_minutes INTEGER;
ALTER TABLE child_profiles ADD COLUMN bedtime_start TEXT;
ALTER TABLE child_profiles ADD COLUMN bedtime_end TEXT;
ALTER TABLE child_profiles ADD COLUMN remote_paused INTEGER NOT NULL DEFAULT 0;

ALTER TABLE devices ADD COLUMN last_seen_at TEXT;
ALTER TABLE devices ADD COLUMN app_version TEXT;
