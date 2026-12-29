-- Phase 2 Scalable Cloud Metadata Index Schema for Cloudflare D1 (1M+ files ready)
-- Separates fast indexed file metadata & cursor pagination from object storage
-- (Hugging Face / Cloudflare R2 / S3), making move/rename/delete/album ops O(1).

CREATE TABLE IF NOT EXISTS cloud_file_index (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL,
  repo_id TEXT NOT NULL,
  storage_provider TEXT NOT NULL DEFAULT 'huggingface',
  object_path TEXT NOT NULL,
  filename TEXT NOT NULL,
  mime_type TEXT NOT NULL,
  extension TEXT NOT NULL DEFAULT '',
  size_bytes INTEGER NOT NULL DEFAULT 0,
  sha256 TEXT,
  is_vault INTEGER NOT NULL DEFAULT 0,
  is_deleted INTEGER NOT NULL DEFAULT 0,
  is_favorite INTEGER NOT NULL DEFAULT 0,
  folder_name TEXT,
  album_name TEXT,
  deleted_at_ms INTEGER,
  created_at_ms INTEGER NOT NULL,
  modified_at_ms INTEGER NOT NULL,
  UNIQUE(user_id, repo_id, is_vault, object_path)
);

-- Composite cursor index for instant <50ms LIMIT 100 Gallery pagination even at 1M+ rows
CREATE INDEX IF NOT EXISTS idx_cfi_gallery_cursor
  ON cloud_file_index (user_id, repo_id, is_vault, is_deleted, modified_at_ms DESC, id);

CREATE INDEX IF NOT EXISTS idx_cfi_collection_filter
  ON cloud_file_index (user_id, repo_id, is_vault, is_deleted, folder_name, album_name, modified_at_ms DESC);

CREATE INDEX IF NOT EXISTS idx_cfi_trash_expiry
  ON cloud_file_index (user_id, is_deleted, deleted_at_ms);

CREATE TABLE IF NOT EXISTS cloud_sync_checkpoints (
  user_id TEXT NOT NULL,
  repo_id TEXT NOT NULL,
  head_sha TEXT NOT NULL,
  total_files INTEGER NOT NULL DEFAULT 0,
  updated_at_ms INTEGER NOT NULL,
  PRIMARY KEY (user_id, repo_id)
);
