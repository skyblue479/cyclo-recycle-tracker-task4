-- CYCLO Task 4 logical SQLite schema reference.
-- This file is a starting schema, not proof of runtime integration.
-- Enable SQLite foreign-key enforcement for every connection:
-- PRAGMA foreign_keys = ON;

PRAGMA foreign_keys = ON;

CREATE TABLE IF NOT EXISTS users (
  user_id TEXT PRIMARY KEY,
  full_name TEXT NOT NULL CHECK (length(trim(full_name)) > 0),
  username TEXT NOT NULL COLLATE NOCASE UNIQUE,
  email TEXT NOT NULL COLLATE NOCASE UNIQUE,
  password_hash TEXT NOT NULL,
  created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS admins (
  admin_id TEXT PRIMARY KEY,
  username TEXT NOT NULL COLLATE NOCASE UNIQUE,
  password_hash TEXT NOT NULL,
  display_name TEXT NOT NULL,
  is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)),
  created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS materials (
  material_id TEXT PRIMARY KEY,
  name TEXT NOT NULL COLLATE NOCASE UNIQUE,
  points_per_kg INTEGER NOT NULL CHECK (points_per_kg > 0),
  is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)),
  created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS recycling_centres (
  centre_id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  address TEXT NOT NULL,
  operating_hours TEXT,
  latitude REAL CHECK (latitude IS NULL OR latitude BETWEEN -90 AND 90),
  longitude REAL CHECK (longitude IS NULL OR longitude BETWEEN -180 AND 180),
  is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)),
  created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- Optional many-to-many mapping of the materials accepted by each centre.
CREATE TABLE IF NOT EXISTS centre_materials (
  centre_id TEXT NOT NULL,
  material_id TEXT NOT NULL,
  PRIMARY KEY (centre_id, material_id),
  FOREIGN KEY (centre_id) REFERENCES recycling_centres(centre_id) ON DELETE RESTRICT,
  FOREIGN KEY (material_id) REFERENCES materials(material_id) ON DELETE RESTRICT
);

CREATE TABLE IF NOT EXISTS records (
  record_id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL,
  material_id TEXT NOT NULL,
  centre_id TEXT NOT NULL,
  photo_path TEXT,
  submitted_weight_kg REAL NOT NULL CHECK (submitted_weight_kg > 0),
  verified_weight_kg REAL CHECK (verified_weight_kg IS NULL OR verified_weight_kg > 0),
  points_per_kg_at_submission INTEGER NOT NULL CHECK (points_per_kg_at_submission > 0),
  estimated_points INTEGER NOT NULL DEFAULT 0 CHECK (estimated_points >= 0),
  awarded_points INTEGER NOT NULL DEFAULT 0 CHECK (awarded_points >= 0),
  status TEXT NOT NULL DEFAULT 'PENDING' CHECK (status IN ('PENDING', 'APPROVED', 'REJECTED')),
  rejection_reason TEXT,
  admin_notes TEXT,
  verified_by TEXT,
  verified_at TEXT,
  points_credited INTEGER NOT NULL DEFAULT 0 CHECK (points_credited IN (0, 1)),
  created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  FOREIGN KEY (user_id) REFERENCES users(user_id) ON DELETE RESTRICT,
  FOREIGN KEY (material_id) REFERENCES materials(material_id) ON DELETE RESTRICT,
  FOREIGN KEY (centre_id) REFERENCES recycling_centres(centre_id) ON DELETE RESTRICT,
  FOREIGN KEY (verified_by) REFERENCES admins(admin_id) ON DELETE RESTRICT,
  CHECK (status != 'REJECTED' OR length(trim(COALESCE(rejection_reason, ''))) > 0),
  CHECK (status != 'PENDING' OR (points_credited = 0 AND awarded_points = 0)),
  CHECK (status != 'REJECTED' OR (points_credited = 0 AND awarded_points = 0)),
  CHECK (status != 'APPROVED' OR (points_credited = 1 AND verified_weight_kg IS NOT NULL AND verified_at IS NOT NULL AND verified_by IS NOT NULL))
);

CREATE TABLE IF NOT EXISTS notifications (
  notification_id TEXT PRIMARY KEY,
  user_id TEXT,
  title TEXT NOT NULL,
  message TEXT NOT NULL,
  type TEXT NOT NULL,
  is_read INTEGER NOT NULL DEFAULT 0 CHECK (is_read IN (0, 1)),
  created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  FOREIGN KEY (user_id) REFERENCES users(user_id) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS idx_records_user_created
  ON records(user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_records_status_created
  ON records(status, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_records_centre
  ON records(centre_id);
CREATE INDEX IF NOT EXISTS idx_notifications_user_created
  ON notifications(user_id, created_at DESC);

-- Seed the existing four material rates. Use INSERT OR IGNORE to keep this
-- script safe to re-run during development.
INSERT OR IGNORE INTO materials (material_id, name, points_per_kg) VALUES
  ('material-plastic', 'Plastic', 10),
  ('material-paper', 'Paper', 5),
  ('material-glass', 'Glass', 8),
  ('material-metal', 'Metal', 15);

-- User points are derived from approved records, not maintained as a second
-- independently mutable balance. Example query:
-- SELECT COALESCE(SUM(awarded_points), 0)
-- FROM records
-- WHERE user_id = ? AND status = 'APPROVED' AND points_credited = 1;

-- Approval must run inside a transaction in the application:
-- BEGIN IMMEDIATE;
-- UPDATE records
-- SET status = 'APPROVED', verified_weight_kg = ?, awarded_points = ?,
--     verified_by = ?, verified_at = CURRENT_TIMESTAMP,
--     points_credited = 1, updated_at = CURRENT_TIMESTAMP
-- WHERE record_id = ? AND status = 'PENDING' AND points_credited = 0;
-- Check that exactly one row was updated. If not, ROLLBACK and report
-- "already processed". Insert the user notification before COMMIT.
-- COMMIT;
