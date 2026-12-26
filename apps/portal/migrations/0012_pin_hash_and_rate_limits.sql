-- Salted PIN hashes replace the plain-text parent_pin (existing PINs are upgraded at their next login)
ALTER TABLE families ADD COLUMN pin_hash TEXT;

-- Limits shared by every Worker instance; keys are hashed so no IP address is stored
CREATE TABLE IF NOT EXISTS rate_limits (
    key TEXT PRIMARY KEY,
    count INTEGER NOT NULL,
    reset_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_rate_limits_reset_at ON rate_limits (reset_at);
