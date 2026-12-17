-- Add optional player_sidebar_enabled flag (0 = hidden by default for distraction-free viewing)
ALTER TABLE family_settings ADD COLUMN player_sidebar_enabled INTEGER NOT NULL DEFAULT 0;
