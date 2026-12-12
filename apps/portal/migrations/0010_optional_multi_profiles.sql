-- Migration 0010: Make Multi-Kid Profiles Optional (Disabled by Default)
ALTER TABLE family_settings ADD COLUMN multi_profiles_enabled INTEGER NOT NULL DEFAULT 0;
