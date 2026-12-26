-- The live table predates the migrations and still required a created_at value that nothing supplies,
-- so no watch event could ever be saved. Rebuild it in the shape the code expects.
CREATE TABLE watch_events_new (
    id TEXT PRIMARY KEY,
    family_id TEXT DEFAULT 'default_family',
    video_id TEXT NOT NULL,
    device_id TEXT,
    profile_id TEXT DEFAULT 'kids_all',
    seconds_watched INTEGER NOT NULL DEFAULT 0,
    video_duration INTEGER DEFAULT 0,
    completion_rate REAL DEFAULT 0.0,
    is_completed INTEGER DEFAULT 0,
    is_skipped INTEGER DEFAULT 0,
    event_at TEXT NOT NULL
);
INSERT INTO watch_events_new (
    id, family_id, video_id, device_id, profile_id, seconds_watched,
    video_duration, completion_rate, is_completed, is_skipped, event_at
)
SELECT id, family_id, video_id, device_id, profile_id, COALESCE(seconds_watched, 0),
    video_duration, completion_rate, is_completed, is_skipped, COALESCE(event_at, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
FROM watch_events;
DROP TABLE watch_events;
ALTER TABLE watch_events_new RENAME TO watch_events;
CREATE INDEX idx_watch_events_video_id ON watch_events (video_id);
CREATE INDEX idx_watch_events_device ON watch_events (device_id, event_at);
CREATE INDEX idx_watch_events_profile ON watch_events (profile_id, event_at);
CREATE INDEX idx_watch_events_family_id ON watch_events (family_id, event_at);
