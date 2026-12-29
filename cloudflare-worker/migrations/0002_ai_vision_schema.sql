-- CloudeX AI Vision — D1 / Durable Object SQLite Extension Schema
-- Tracks vision analysis history, deduplication cache, rate limits,
-- quota-exhaustion queue, and configurable Free-First Vision settings.

CREATE TABLE IF NOT EXISTS ai_vision_settings (
  owner_id TEXT PRIMARY KEY,
  selected_model TEXT NOT NULL DEFAULT '@cf/meta/llama-3.2-11b-vision-instruct',
  default_profile TEXT NOT NULL DEFAULT 'BALANCED', -- 'FAST' | 'BALANCED' | 'HIGH_DETAIL'
  max_upload_bytes INTEGER NOT NULL DEFAULT 6291456, -- 6 MB
  max_dimension_px INTEGER NOT NULL DEFAULT 2048,
  daily_neuron_limit INTEGER NOT NULL DEFAULT 10000, -- Free-tier Cloudflare Workers AI cap
  fallback_enabled INTEGER NOT NULL DEFAULT 0,
  fallback_consent INTEGER NOT NULL DEFAULT 0,
  fallback_endpoint TEXT NOT NULL DEFAULT '',
  updated_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS ai_vision_models_cache (
  model_id TEXT PRIMARY KEY,
  display_name TEXT NOT NULL,
  task TEXT NOT NULL DEFAULT 'Image-to-Text',
  supports_multi_image INTEGER NOT NULL DEFAULT 0,
  max_images INTEGER NOT NULL DEFAULT 1,
  free_tier_eligible INTEGER NOT NULL DEFAULT 1,
  verified INTEGER NOT NULL DEFAULT 1,
  schema_kind TEXT NOT NULL DEFAULT 'cf_prompt_bytes', -- 'cf_prompt_bytes' | 'cf_messages_data_uri'
  updated_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS ai_vision_cache (
  cache_key TEXT PRIMARY KEY,
  model_id TEXT NOT NULL,
  profile TEXT NOT NULL,
  mode TEXT NOT NULL,
  response_json TEXT NOT NULL,
  neurons_saved INTEGER NOT NULL DEFAULT 0,
  hit_count INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL,
  last_hit_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS ai_vision_history (
  id TEXT PRIMARY KEY,
  owner_id TEXT NOT NULL,
  mode TEXT NOT NULL, -- 'analyze' | 'compare' | 'ocr'
  prompt TEXT NOT NULL,
  provider TEXT NOT NULL,
  model_id TEXT NOT NULL,
  profile TEXT NOT NULL,
  image_count INTEGER NOT NULL DEFAULT 1,
  image_dimensions_json TEXT NOT NULL DEFAULT '[]',
  input_tokens_est INTEGER NOT NULL DEFAULT 0,
  output_tokens_est INTEGER NOT NULL DEFAULT 0,
  neurons_estimated INTEGER NOT NULL DEFAULT 0,
  neurons_consumed INTEGER NOT NULL DEFAULT 0,
  processing_ms INTEGER NOT NULL DEFAULT 0,
  cached INTEGER NOT NULL DEFAULT 0,
  status TEXT NOT NULL DEFAULT 'completed', -- 'completed' | 'failed' | 'queued'
  error_info TEXT NOT NULL DEFAULT '',
  result_text TEXT NOT NULL DEFAULT '',
  structured_json TEXT NOT NULL DEFAULT '{}',
  created_at INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_ai_vision_history_owner ON ai_vision_history(owner_id, created_at DESC);

CREATE TABLE IF NOT EXISTS ai_vision_queue (
  id TEXT PRIMARY KEY,
  owner_id TEXT NOT NULL,
  mode TEXT NOT NULL,
  prompt TEXT NOT NULL,
  profile TEXT NOT NULL,
  payload_meta_json TEXT NOT NULL DEFAULT '{}',
  status TEXT NOT NULL DEFAULT 'queued', -- 'queued' | 'dispatched' | 'cancelled'
  reason TEXT NOT NULL DEFAULT '',
  created_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS ai_vision_rate_limits (
  owner_id TEXT PRIMARY KEY,
  window_start_ms INTEGER NOT NULL,
  request_count INTEGER NOT NULL DEFAULT 0
);
