-- CloudeX Resource Pool (CRP) — Cloudflare D1 & Durable Object SQLite Schema
-- Implements all 15 normalized tables for multi-account Cloudflare bindings,
-- local Docker hosts, Cloudflare Containers adapter, fixed quotas, reservations,
-- distributed job orchestration, health telemetry, and tamper-evident audit logs.

PRAGMA foreign_keys = ON;

-- 1. Connected resource providers (up to 10 Cloudflare accounts + Docker hosts + CF Containers adapters)
CREATE TABLE IF NOT EXISTS crp_providers (
  id TEXT PRIMARY KEY,
  owner_id TEXT NOT NULL,
  name TEXT NOT NULL,
  provider_type TEXT NOT NULL, -- 'cloudflare_account' | 'docker_host' | 'cloudflare_containers'
  endpoint_url TEXT NOT NULL DEFAULT '',
  region TEXT NOT NULL DEFAULT 'auto',
  plan_tier TEXT NOT NULL DEFAULT 'free', -- 'free' | 'workers_paid' | 'local'
  enabled INTEGER NOT NULL DEFAULT 1,
  free_tier_only INTEGER NOT NULL DEFAULT 1,
  health_status TEXT NOT NULL DEFAULT 'unknown', -- 'healthy' | 'degraded' | 'offline' | 'quota_exhausted' | 'unknown'
  last_verified_at INTEGER,
  metadata_json TEXT NOT NULL DEFAULT '{}',
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_crp_providers_owner ON crp_providers(owner_id, provider_type);

-- 2. Bound Cloudflare Accounts (max 10 per admin/owner, independent quotas & eligibility)
CREATE TABLE IF NOT EXISTS crp_accounts (
  id TEXT PRIMARY KEY,
  provider_id TEXT NOT NULL UNIQUE REFERENCES crp_providers(id) ON DELETE CASCADE,
  cf_account_id TEXT NOT NULL,
  account_label TEXT NOT NULL,
  account_email TEXT NOT NULL DEFAULT '',
  plan_name TEXT NOT NULL DEFAULT 'Workers Free',
  workers_paid_enabled INTEGER NOT NULL DEFAULT 0,
  containers_eligible INTEGER NOT NULL DEFAULT 0,
  d1_eligible INTEGER NOT NULL DEFAULT 1,
  workers_ai_eligible INTEGER NOT NULL DEFAULT 1,
  account_status TEXT NOT NULL DEFAULT 'pending', -- 'active' | 'disabled' | 'error' | 'pending'
  verified_at INTEGER,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_crp_accounts_cf_id ON crp_accounts(cf_account_id);

-- 3. Encrypted credentials vault (AES-256-GCM ciphertext; NEVER plaintext, NEVER returned to frontend)
CREATE TABLE IF NOT EXISTS crp_credentials (
  id TEXT PRIMARY KEY,
  provider_id TEXT NOT NULL UNIQUE REFERENCES crp_providers(id) ON DELETE CASCADE,
  encryption_alg TEXT NOT NULL DEFAULT 'AES-256-GCM',
  key_version TEXT NOT NULL DEFAULT 'v1',
  iv_b64 TEXT NOT NULL,
  ciphertext_b64 TEXT NOT NULL,
  token_hint TEXT NOT NULL DEFAULT '****',
  created_at INTEGER NOT NULL,
  rotated_at INTEGER NOT NULL
);

-- 4. Exposed resource capabilities per provider (only what each provider genuinely supports)
CREATE TABLE IF NOT EXISTS crp_resources (
  id TEXT PRIMARY KEY,
  provider_id TEXT NOT NULL REFERENCES crp_providers(id) ON DELETE CASCADE,
  category TEXT NOT NULL, -- 'cpu' | 'ram' | 'ai_inference' | 'storage' | 'network' | 'document_processing' | 'image_processing' | 'audio_processing' | 'video_processing'
  unit TEXT NOT NULL, -- 'millicores' | 'mb' | 'neurons' | 'bytes' | 'jobs' | 'requests'
  capacity_total REAL NOT NULL DEFAULT 0,
  capacity_available REAL NOT NULL DEFAULT 0,
  supports_general_gpu INTEGER NOT NULL DEFAULT 0, -- Strictly 0 for Cloudflare Workers AI Neurons
  capability_notes TEXT NOT NULL DEFAULT '',
  updated_at INTEGER NOT NULL,
  UNIQUE(provider_id, category)
);

-- 5. Fixed per-provider quota definitions (no auto-combining or cross-account bypass)
CREATE TABLE IF NOT EXISTS crp_quotas (
  id TEXT PRIMARY KEY,
  provider_id TEXT NOT NULL REFERENCES crp_providers(id) ON DELETE CASCADE,
  resource_category TEXT NOT NULL,
  quota_limit REAL NOT NULL,
  used_amount REAL NOT NULL DEFAULT 0,
  reserved_amount REAL NOT NULL DEFAULT 0,
  unit TEXT NOT NULL,
  reset_period TEXT NOT NULL DEFAULT 'daily', -- 'hourly' | 'daily' | 'monthly' | 'fixed'
  last_reset_at INTEGER NOT NULL,
  hard_stop INTEGER NOT NULL DEFAULT 1,
  updated_at INTEGER NOT NULL,
  UNIQUE(provider_id, resource_category)
);

-- 6. Administrator fixed allocation policies per provider
CREATE TABLE IF NOT EXISTS crp_allocations (
  id TEXT PRIMARY KEY,
  provider_id TEXT NOT NULL REFERENCES crp_providers(id) ON DELETE CASCADE,
  workload_type TEXT NOT NULL, -- '*' or job_type
  max_concurrent_jobs INTEGER NOT NULL DEFAULT 2,
  max_cpu_millicores INTEGER NOT NULL DEFAULT 1000,
  max_ram_mb INTEGER NOT NULL DEFAULT 512,
  allocation_weight INTEGER NOT NULL DEFAULT 100,
  priority_tier INTEGER NOT NULL DEFAULT 1,
  is_active INTEGER NOT NULL DEFAULT 1,
  updated_by TEXT NOT NULL DEFAULT 'admin',
  updated_at INTEGER NOT NULL,
  UNIQUE(provider_id, workload_type)
);

-- 7. Atomic pre-execution quota reservations (committed on success, released on failure/cancel)
CREATE TABLE IF NOT EXISTS crp_reservations (
  id TEXT PRIMARY KEY,
  job_id TEXT NOT NULL,
  provider_id TEXT NOT NULL REFERENCES crp_providers(id) ON DELETE CASCADE,
  resource_category TEXT NOT NULL,
  reserved_amount REAL NOT NULL,
  committed_amount REAL NOT NULL DEFAULT 0,
  status TEXT NOT NULL DEFAULT 'reserved', -- 'reserved' | 'committed' | 'released' | 'expired'
  created_at INTEGER NOT NULL,
  resolved_at INTEGER
);

CREATE INDEX IF NOT EXISTS idx_crp_reservations_job ON crp_reservations(job_id);

-- 8. Historical resource consumption ledger
CREATE TABLE IF NOT EXISTS crp_usage (
  id TEXT PRIMARY KEY,
  provider_id TEXT NOT NULL REFERENCES crp_providers(id) ON DELETE CASCADE,
  job_id TEXT NOT NULL DEFAULT '',
  resource_category TEXT NOT NULL,
  amount REAL NOT NULL,
  unit TEXT NOT NULL,
  recorded_at INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_crp_usage_provider_time ON crp_usage(provider_id, recorded_at DESC);

-- 9. Distributed processing jobs
CREATE TABLE IF NOT EXISTS crp_jobs (
  id TEXT PRIMARY KEY,
  idempotency_key TEXT UNIQUE,
  owner_id TEXT NOT NULL,
  job_type TEXT NOT NULL, -- 'DOCUMENT_CONVERSION' | 'PDF_PROCESSING' | 'IMAGE_PROCESSING' | 'VIDEO_TRANSCODING' | 'AUDIO_PROCESSING' | 'DATA_PROCESSING' | 'AI_INFERENCE' | 'BATCH_PROCESSING'
  input_ref TEXT NOT NULL,
  output_ref TEXT NOT NULL DEFAULT '',
  required_resources_json TEXT NOT NULL DEFAULT '{}',
  assigned_provider_id TEXT REFERENCES crp_providers(id) ON DELETE SET NULL,
  execution_status TEXT NOT NULL DEFAULT 'pending', -- 'pending' | 'queued' | 'running' | 'completed' | 'failed' | 'cancelled'
  progress REAL NOT NULL DEFAULT 0.0,
  retry_count INTEGER NOT NULL DEFAULT 0,
  max_retries INTEGER NOT NULL DEFAULT 2,
  timeout_ms INTEGER NOT NULL DEFAULT 120000,
  error_info TEXT NOT NULL DEFAULT '',
  usage_json TEXT NOT NULL DEFAULT '{}',
  result_json TEXT NOT NULL DEFAULT '{}',
  created_at INTEGER NOT NULL,
  started_at INTEGER,
  completed_at INTEGER
);

CREATE INDEX IF NOT EXISTS idx_crp_jobs_status ON crp_jobs(execution_status, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_crp_jobs_owner ON crp_jobs(owner_id, created_at DESC);

-- 10. Per-job execution logs
CREATE TABLE IF NOT EXISTS crp_job_logs (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  job_id TEXT NOT NULL REFERENCES crp_jobs(id) ON DELETE CASCADE,
  level TEXT NOT NULL DEFAULT 'INFO',
  message TEXT NOT NULL,
  created_at INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_crp_job_logs_job ON crp_job_logs(job_id, created_at ASC);

-- 11. Cloudflare Worker deployments tracked per bound account
CREATE TABLE IF NOT EXISTS crp_workers (
  id TEXT PRIMARY KEY,
  provider_id TEXT NOT NULL REFERENCES crp_providers(id) ON DELETE CASCADE,
  script_name TEXT NOT NULL,
  route_pattern TEXT NOT NULL DEFAULT '',
  usage_model TEXT NOT NULL DEFAULT 'bundled_free',
  requests_today INTEGER NOT NULL DEFAULT 0,
  daily_limit INTEGER NOT NULL DEFAULT 100000,
  status TEXT NOT NULL DEFAULT 'active',
  updated_at INTEGER NOT NULL
);

-- 12. Docker & Cloudflare Container instances
CREATE TABLE IF NOT EXISTS crp_containers (
  id TEXT PRIMARY KEY,
  provider_id TEXT NOT NULL REFERENCES crp_providers(id) ON DELETE CASCADE,
  container_name TEXT NOT NULL,
  image_id TEXT NOT NULL,
  runtime_kind TEXT NOT NULL DEFAULT 'docker_local', -- 'docker_local' | 'cloudflare_container'
  status TEXT NOT NULL DEFAULT 'created', -- 'created' | 'running' | 'stopped' | 'restarting' | 'error' | 'removed'
  cpu_limit_millicores INTEGER NOT NULL DEFAULT 1000,
  ram_limit_mb INTEGER NOT NULL DEFAULT 512,
  cpu_usage_pct REAL NOT NULL DEFAULT 0.0,
  ram_usage_mb REAL NOT NULL DEFAULT 0.0,
  network_mode TEXT NOT NULL DEFAULT 'none',
  non_root_user TEXT NOT NULL DEFAULT '65534:65534',
  env_keys_json TEXT NOT NULL DEFAULT '[]',
  ports_json TEXT NOT NULL DEFAULT '{}',
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_crp_containers_provider ON crp_containers(provider_id, status);

-- 13. Predefined trusted pinned Docker images
CREATE TABLE IF NOT EXISTS crp_container_images (
  id TEXT PRIMARY KEY,
  workload_key TEXT NOT NULL UNIQUE, -- 'python' | 'nodejs' | 'ffmpeg' | 'libreoffice' | 'imagemagick'
  display_name TEXT NOT NULL,
  image_ref TEXT NOT NULL, -- Pinned tag/version
  default_cpu_millicores INTEGER NOT NULL DEFAULT 1000,
  default_ram_mb INTEGER NOT NULL DEFAULT 512,
  trusted INTEGER NOT NULL DEFAULT 1,
  non_root_uid TEXT NOT NULL DEFAULT '65534:65534',
  updated_at INTEGER NOT NULL
);

-- 14. Provider & container health heartbeat checks
CREATE TABLE IF NOT EXISTS crp_health (
  id TEXT PRIMARY KEY,
  provider_id TEXT NOT NULL REFERENCES crp_providers(id) ON DELETE CASCADE,
  status TEXT NOT NULL, -- 'healthy' | 'degraded' | 'offline'
  latency_ms INTEGER NOT NULL DEFAULT 0,
  details_json TEXT NOT NULL DEFAULT '{}',
  checked_at INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_crp_health_provider ON crp_health(provider_id, checked_at DESC);

-- 15. Tamper-evident security & orchestration audit log
CREATE TABLE IF NOT EXISTS crp_audit_logs (
  id TEXT PRIMARY KEY,
  actor_id TEXT NOT NULL,
  action TEXT NOT NULL,
  target_type TEXT NOT NULL,
  target_id TEXT NOT NULL,
  outcome TEXT NOT NULL DEFAULT 'success', -- 'success' | 'denied' | 'failed'
  details_json TEXT NOT NULL DEFAULT '{}',
  created_at INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_crp_audit_time ON crp_audit_logs(created_at DESC);
