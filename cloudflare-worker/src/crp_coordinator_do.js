import { DurableObject } from 'cloudflare:workers';
import {
  CLOUDFLARE_CONTAINERS_POLICY,
  deployCloudflareContainer,
  verifyCloudflareAccountConnection,
} from './crp_containers_adapter.js';
import { AiVisionEngine, initAiVisionSchema } from './ai_vision.js';

const TRUSTED_CONTAINER_IMAGES = [
  {
    id: 'img_python',
    workloadKey: 'python',
    displayName: 'Python 3.12 Data & Script Runner',
    imageRef: 'python:3.12.8-slim',
    defaultCpuMillicores: 1000,
    defaultRamMb: 512,
    nonRootUid: '65534:65534',
  },
  {
    id: 'img_nodejs',
    workloadKey: 'nodejs',
    displayName: 'Node.js 22 Automation Runtime',
    imageRef: 'node:22.12.0-alpine',
    defaultCpuMillicores: 1000,
    defaultRamMb: 512,
    nonRootUid: '1000:1000',
  },
  {
    id: 'img_ffmpeg',
    workloadKey: 'ffmpeg',
    displayName: 'FFmpeg Media & Video Transcoder',
    imageRef: 'linuxserver/ffmpeg:version-7.0.2-cli',
    defaultCpuMillicores: 2000,
    defaultRamMb: 1024,
    nonRootUid: '65534:65534',
  },
  {
    id: 'img_libreoffice',
    workloadKey: 'libreoffice',
    displayName: 'LibreOffice Headless Document Converter',
    imageRef: 'linuxserver/libreoffice:24.8.2',
    defaultCpuMillicores: 1500,
    defaultRamMb: 1024,
    nonRootUid: '1000:1000',
  },
  {
    id: 'img_imagemagick',
    workloadKey: 'imagemagick',
    displayName: 'ImageMagick Image Processor',
    imageRef: 'dpokidov/imagemagick:7.1.1-41-ubuntu',
    defaultCpuMillicores: 1000,
    defaultRamMb: 512,
    nonRootUid: '65534:65534',
  },
];

const JOB_TYPES = new Set([
  'DOCUMENT_CONVERSION',
  'PDF_PROCESSING',
  'IMAGE_PROCESSING',
  'VIDEO_TRANSCODING',
  'AUDIO_PROCESSING',
  'DATA_PROCESSING',
  'AI_INFERENCE',
  'BATCH_PROCESSING',
]);

const MAX_CLOUDFLARE_ACCOUNTS = 10;

function json(data, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

async function getAesKey(env) {
  const rawSecret =
    (env.CRP_ENCRYPTION_KEY || '').trim() ||
    (env.HF_BYTEX_TOKEN || '').trim() ||
    'cloudex-crp-dev-fallback-key-rotate-in-prod';
  const digest = await crypto.subtle.digest(
    'SHA-256',
    new TextEncoder().encode(rawSecret)
  );
  return crypto.subtle.importKey('raw', digest, { name: 'AES-GCM' }, false, [
    'encrypt',
    'decrypt',
  ]);
}

function bytesToB64(bytes) {
  let bin = '';
  for (let i = 0; i < bytes.length; i++) bin += String.fromCharCode(bytes[i]);
  return btoa(bin);
}

function b64ToBytes(b64) {
  const bin = atob(b64);
  const bytes = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
  return bytes;
}

async function encryptSecret(env, plaintext) {
  const key = await getAesKey(env);
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const cipherBuf = await crypto.subtle.encrypt(
    { name: 'AES-GCM', iv },
    key,
    new TextEncoder().encode(plaintext)
  );
  const trimmed = String(plaintext || '').trim();
  const hint = trimmed.length >= 6 ? `••••${trimmed.slice(-4)}` : '••••';
  return {
    ivB64: bytesToB64(iv),
    ciphertextB64: bytesToB64(new Uint8Array(cipherBuf)),
    tokenHint: hint,
  };
}

async function decryptSecret(env, ivB64, ciphertextB64) {
  const key = await getAesKey(env);
  const plainBuf = await crypto.subtle.decrypt(
    { name: 'AES-GCM', iv: b64ToBytes(ivB64) },
    key,
    b64ToBytes(ciphertextB64)
  );
  return new TextDecoder().decode(plainBuf);
}

function makeId(prefix) {
  const rnd = crypto.getRandomValues(new Uint8Array(6));
  const hex = Array.from(rnd, (b) => b.toString(16).padStart(2, '0')).join('');
  return `${prefix}_${Date.now()}_${hex}`;
}

export class CrpCoordinatorDO extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    this.ctx = ctx;
    this.env = env;
    this.sql = ctx.storage.sql;
    this.ctx.blockConcurrencyWhile(async () => {
      this._initSchema();
      initAiVisionSchema(this.sql);
      this._seedTrustedImages();
    });
    this._visionEngine = new AiVisionEngine(this);
  }

  async _decryptCredential(cred) {
    return decryptSecret(this.env, cred.iv_b64, cred.ciphertext_b64);
  }

  _initSchema() {
    this.sql.exec(`
      CREATE TABLE IF NOT EXISTS crp_providers (
        id TEXT PRIMARY KEY,
        owner_id TEXT NOT NULL,
        name TEXT NOT NULL,
        provider_type TEXT NOT NULL,
        endpoint_url TEXT NOT NULL DEFAULT '',
        region TEXT NOT NULL DEFAULT 'auto',
        plan_tier TEXT NOT NULL DEFAULT 'free',
        enabled INTEGER NOT NULL DEFAULT 1,
        free_tier_only INTEGER NOT NULL DEFAULT 1,
        health_status TEXT NOT NULL DEFAULT 'unknown',
        last_verified_at INTEGER,
        metadata_json TEXT NOT NULL DEFAULT '{}',
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      );

      CREATE TABLE IF NOT EXISTS crp_accounts (
        id TEXT PRIMARY KEY,
        provider_id TEXT NOT NULL UNIQUE,
        cf_account_id TEXT NOT NULL,
        account_label TEXT NOT NULL,
        account_email TEXT NOT NULL DEFAULT '',
        plan_name TEXT NOT NULL DEFAULT 'Workers Free',
        workers_paid_enabled INTEGER NOT NULL DEFAULT 0,
        containers_eligible INTEGER NOT NULL DEFAULT 0,
        d1_eligible INTEGER NOT NULL DEFAULT 1,
        workers_ai_eligible INTEGER NOT NULL DEFAULT 1,
        account_status TEXT NOT NULL DEFAULT 'pending',
        verified_at INTEGER,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      );

      CREATE TABLE IF NOT EXISTS crp_credentials (
        id TEXT PRIMARY KEY,
        provider_id TEXT NOT NULL UNIQUE,
        encryption_alg TEXT NOT NULL DEFAULT 'AES-256-GCM',
        key_version TEXT NOT NULL DEFAULT 'v1',
        iv_b64 TEXT NOT NULL,
        ciphertext_b64 TEXT NOT NULL,
        token_hint TEXT NOT NULL DEFAULT '••••',
        created_at INTEGER NOT NULL,
        rotated_at INTEGER NOT NULL
      );

      CREATE TABLE IF NOT EXISTS crp_resources (
        id TEXT PRIMARY KEY,
        provider_id TEXT NOT NULL,
        category TEXT NOT NULL,
        unit TEXT NOT NULL,
        capacity_total REAL NOT NULL DEFAULT 0,
        capacity_available REAL NOT NULL DEFAULT 0,
        supports_general_gpu INTEGER NOT NULL DEFAULT 0,
        capability_notes TEXT NOT NULL DEFAULT '',
        updated_at INTEGER NOT NULL,
        UNIQUE(provider_id, category)
      );

      CREATE TABLE IF NOT EXISTS crp_quotas (
        id TEXT PRIMARY KEY,
        provider_id TEXT NOT NULL,
        resource_category TEXT NOT NULL,
        quota_limit REAL NOT NULL,
        used_amount REAL NOT NULL DEFAULT 0,
        reserved_amount REAL NOT NULL DEFAULT 0,
        unit TEXT NOT NULL,
        reset_period TEXT NOT NULL DEFAULT 'daily',
        last_reset_at INTEGER NOT NULL,
        hard_stop INTEGER NOT NULL DEFAULT 1,
        updated_at INTEGER NOT NULL,
        UNIQUE(provider_id, resource_category)
      );

      CREATE TABLE IF NOT EXISTS crp_allocations (
        id TEXT PRIMARY KEY,
        provider_id TEXT NOT NULL,
        workload_type TEXT NOT NULL,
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

      CREATE TABLE IF NOT EXISTS crp_reservations (
        id TEXT PRIMARY KEY,
        job_id TEXT NOT NULL,
        provider_id TEXT NOT NULL,
        resource_category TEXT NOT NULL,
        reserved_amount REAL NOT NULL,
        committed_amount REAL NOT NULL DEFAULT 0,
        status TEXT NOT NULL DEFAULT 'reserved',
        created_at INTEGER NOT NULL,
        resolved_at INTEGER
      );

      CREATE TABLE IF NOT EXISTS crp_usage (
        id TEXT PRIMARY KEY,
        provider_id TEXT NOT NULL,
        job_id TEXT NOT NULL DEFAULT '',
        resource_category TEXT NOT NULL,
        amount REAL NOT NULL,
        unit TEXT NOT NULL,
        recorded_at INTEGER NOT NULL
      );

      CREATE TABLE IF NOT EXISTS crp_jobs (
        id TEXT PRIMARY KEY,
        idempotency_key TEXT UNIQUE,
        owner_id TEXT NOT NULL,
        job_type TEXT NOT NULL,
        input_ref TEXT NOT NULL,
        output_ref TEXT NOT NULL DEFAULT '',
        required_resources_json TEXT NOT NULL DEFAULT '{}',
        assigned_provider_id TEXT,
        execution_status TEXT NOT NULL DEFAULT 'pending',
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

      CREATE TABLE IF NOT EXISTS crp_job_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        job_id TEXT NOT NULL,
        level TEXT NOT NULL DEFAULT 'INFO',
        message TEXT NOT NULL,
        created_at INTEGER NOT NULL
      );

      CREATE TABLE IF NOT EXISTS crp_job_shards (
        id TEXT PRIMARY KEY,
        parent_job_id TEXT NOT NULL,
        shard_index INTEGER NOT NULL,
        total_shards INTEGER NOT NULL,
        assigned_provider_id TEXT NOT NULL,
        workload_key TEXT NOT NULL,
        label TEXT NOT NULL DEFAULT '',
        status TEXT NOT NULL DEFAULT 'pending',
        command_json TEXT NOT NULL DEFAULT '[]',
        result_json TEXT NOT NULL DEFAULT '{}',
        error_text TEXT NOT NULL DEFAULT '',
        started_at INTEGER,
        completed_at INTEGER
      );

      CREATE TABLE IF NOT EXISTS crp_workers (
        id TEXT PRIMARY KEY,
        provider_id TEXT NOT NULL,
        script_name TEXT NOT NULL,
        route_pattern TEXT NOT NULL DEFAULT '',
        usage_model TEXT NOT NULL DEFAULT 'bundled_free',
        requests_today INTEGER NOT NULL DEFAULT 0,
        daily_limit INTEGER NOT NULL DEFAULT 100000,
        status TEXT NOT NULL DEFAULT 'active',
        updated_at INTEGER NOT NULL
      );

      CREATE TABLE IF NOT EXISTS crp_containers (
        id TEXT PRIMARY KEY,
        provider_id TEXT NOT NULL,
        container_name TEXT NOT NULL,
        image_id TEXT NOT NULL,
        runtime_kind TEXT NOT NULL DEFAULT 'docker_local',
        status TEXT NOT NULL DEFAULT 'created',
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

      CREATE TABLE IF NOT EXISTS crp_container_images (
        id TEXT PRIMARY KEY,
        workload_key TEXT NOT NULL UNIQUE,
        display_name TEXT NOT NULL,
        image_ref TEXT NOT NULL,
        default_cpu_millicores INTEGER NOT NULL DEFAULT 1000,
        default_ram_mb INTEGER NOT NULL DEFAULT 512,
        trusted INTEGER NOT NULL DEFAULT 1,
        non_root_uid TEXT NOT NULL DEFAULT '65534:65534',
        updated_at INTEGER NOT NULL
      );

      CREATE TABLE IF NOT EXISTS crp_health (
        id TEXT PRIMARY KEY,
        provider_id TEXT NOT NULL,
        status TEXT NOT NULL,
        latency_ms INTEGER NOT NULL DEFAULT 0,
        details_json TEXT NOT NULL DEFAULT '{}',
        checked_at INTEGER NOT NULL
      );

      CREATE TABLE IF NOT EXISTS crp_audit_logs (
        id TEXT PRIMARY KEY,
        actor_id TEXT NOT NULL,
        action TEXT NOT NULL,
        target_type TEXT NOT NULL,
        target_id TEXT NOT NULL,
        outcome TEXT NOT NULL DEFAULT 'success',
        details_json TEXT NOT NULL DEFAULT '{}',
        created_at INTEGER NOT NULL
      );
    `);
  }

  _seedTrustedImages() {
    const now = Date.now();
    for (const img of TRUSTED_CONTAINER_IMAGES) {
      this.sql.exec(
        `INSERT INTO crp_container_images
          (id, workload_key, display_name, image_ref, default_cpu_millicores, default_ram_mb, trusted, non_root_uid, updated_at)
         VALUES (?, ?, ?, ?, ?, ?, 1, ?, ?)
         ON CONFLICT(workload_key) DO UPDATE SET
          display_name = excluded.display_name,
          image_ref = excluded.image_ref,
          default_cpu_millicores = excluded.default_cpu_millicores,
          default_ram_mb = excluded.default_ram_mb,
          non_root_uid = excluded.non_root_uid,
          updated_at = excluded.updated_at`,
        img.id,
        img.workloadKey,
        img.displayName,
        img.imageRef,
        img.defaultCpuMillicores,
        img.defaultRamMb,
        img.nonRootUid,
        now
      );
    }
  }

  _all(sql, ...params) {
    return this.sql.exec(sql, ...params).toArray();
  }

  _one(sql, ...params) {
    const rows = this._all(sql, ...params);
    return rows.length > 0 ? rows[0] : null;
  }

  _audit(actorId, action, targetType, targetId, outcome = 'success', details = {}) {
    this.sql.exec(
      `INSERT INTO crp_audit_logs (id, actor_id, action, target_type, target_id, outcome, details_json, created_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
      makeId('aud'),
      actorId || 'system',
      action,
      targetType,
      targetId || '',
      outcome,
      JSON.stringify(details),
      Date.now()
    );
  }

  _jobLog(jobId, level, message) {
    this.sql.exec(
      `INSERT INTO crp_job_logs (job_id, level, message, created_at) VALUES (?, ?, ?, ?)`,
      jobId,
      level,
      message,
      Date.now()
    );
  }

  _seedDefaultResourcesAndQuotas(providerId, providerType, hostMetrics = null) {
    const now = Date.now();
    let specs = [];
    if (providerType === 'cloudflare_account') {
      specs = [
        { cat: 'ai_inference', unit: 'neurons', cap: 10000, quota: 10000, gpu: 0, note: 'Cloudflare Workers AI Free daily Neurons (NOT general-purpose GPU)' },
        { cat: 'storage', unit: 'mb', cap: 5120, quota: 5120, gpu: 0, note: 'Cloudflare D1 Free tier storage allowance (5 GB)' },
        { cat: 'network', unit: 'requests', cap: 100000, quota: 100000, gpu: 0, note: 'Cloudflare Workers Free daily requests (100k/day)' },
      ];
    } else if (providerType === 'docker_host') {
      const cpuMillicores = ((hostMetrics?.cpuCores || 4) * 1000);
      const ramMb = hostMetrics?.ramTotalMb || 4096;
      specs = [
        { cat: 'cpu', unit: 'millicores', cap: cpuMillicores, quota: cpuMillicores, gpu: 0, note: 'Local Docker host CPU allocation' },
        { cat: 'ram', unit: 'mb', cap: ramMb, quota: ramMb, gpu: 0, note: 'Local Docker host memory allocation' },
        { cat: 'document_processing', unit: 'jobs', cap: 500, quota: 500, gpu: 0, note: 'LibreOffice container jobs' },
        { cat: 'image_processing', unit: 'jobs', cap: 1000, quota: 1000, gpu: 0, note: 'ImageMagick container jobs' },
        { cat: 'audio_processing', unit: 'jobs', cap: 500, quota: 500, gpu: 0, note: 'FFmpeg audio container jobs' },
        { cat: 'video_processing', unit: 'jobs', cap: 200, quota: 200, gpu: 0, note: 'FFmpeg video container jobs' },
      ];
    } else if (providerType === 'cloudflare_containers') {
      specs = [
        { cat: 'cpu', unit: 'vcpu_minutes', cap: 375, quota: 375, gpu: 0, note: 'Workers Paid included 375 vCPU-min/mo (paid plan required)' },
        { cat: 'ram', unit: 'gib_hours', cap: 25, quota: 25, gpu: 0, note: 'Workers Paid included 25 GiB-hrs/mo (paid plan required)' },
        { cat: 'storage', unit: 'gb_hours', cap: 200, quota: 200, gpu: 0, note: 'Workers Paid included 200 GB-hrs/mo' },
      ];
    }

    for (const s of specs) {
      this.sql.exec(
        `INSERT INTO crp_resources
          (id, provider_id, category, unit, capacity_total, capacity_available, supports_general_gpu, capability_notes, updated_at)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
         ON CONFLICT(provider_id, category) DO UPDATE SET
          capacity_total = excluded.capacity_total,
          capacity_available = excluded.capacity_available,
          capability_notes = excluded.capability_notes,
          updated_at = excluded.updated_at`,
        makeId('res'),
        providerId,
        s.cat,
        s.unit,
        s.cap,
        s.cap,
        s.gpu,
        s.note,
        now
      );

      this.sql.exec(
        `INSERT OR IGNORE INTO crp_quotas
          (id, provider_id, resource_category, quota_limit, used_amount, reserved_amount, unit, reset_period, last_reset_at, hard_stop, updated_at)
         VALUES (?, ?, ?, ?, 0, 0, ?, 'daily', ?, 1, ?)`,
        makeId('qta'),
        providerId,
        s.cat,
        s.quota,
        s.unit,
        now,
        now
      );
    }

    this.sql.exec(
      `INSERT OR IGNORE INTO crp_allocations
        (id, provider_id, workload_type, max_concurrent_jobs, max_cpu_millicores, max_ram_mb, allocation_weight, priority_tier, is_active, updated_by, updated_at)
       VALUES (?, ?, '*', 2, 1000, 512, 100, 1, 1, 'admin', ?)`,
      makeId('alc'),
      providerId,
      now
    );
  }

  _requiredCategoryForJob(jobType) {
    switch (jobType) {
      case 'DOCUMENT_CONVERSION':
      case 'PDF_PROCESSING':
        return { category: 'document_processing', amount: 1 };
      case 'IMAGE_PROCESSING':
        return { category: 'image_processing', amount: 1 };
      case 'VIDEO_TRANSCODING':
        return { category: 'video_processing', amount: 1 };
      case 'AUDIO_PROCESSING':
        return { category: 'audio_processing', amount: 1 };
      case 'AI_INFERENCE':
        return { category: 'ai_inference', amount: 150 };
      case 'DATA_PROCESSING':
      case 'BATCH_PROCESSING':
      default:
        return { category: 'cpu', amount: 500 };
    }
  }

  _workloadKeyForJob(jobType) {
    switch (jobType) {
      case 'DOCUMENT_CONVERSION':
      case 'PDF_PROCESSING':
        return 'libreoffice';
      case 'IMAGE_PROCESSING':
        return 'imagemagick';
      case 'VIDEO_TRANSCODING':
      case 'AUDIO_PROCESSING':
        return 'ffmpeg';
      case 'DATA_PROCESSING':
      case 'BATCH_PROCESSING':
      default:
        return 'python';
    }
  }

  _reserveQuota(providerId, category, amount, jobId) {
    const quota = this._one(
      `SELECT * FROM crp_quotas WHERE provider_id = ? AND resource_category = ?`,
      providerId,
      category
    );
    if (!quota) {
      return { ok: false, reason: `Provider does not expose ${category} quota` };
    }
    const projected = quota.used_amount + quota.reserved_amount + amount;
    if (quota.hard_stop && projected > quota.quota_limit) {
      return {
        ok: false,
        reason: `Fixed quota limit reached for ${category} (${quota.used_amount}/${quota.quota_limit} ${quota.unit})`,
      };
    }

    const resId = makeId('rsv');
    const now = Date.now();
    this.sql.exec(
      `UPDATE crp_quotas SET reserved_amount = reserved_amount + ?, updated_at = ? WHERE id = ?`,
      amount,
      now,
      quota.id
    );
    this.sql.exec(
      `INSERT INTO crp_reservations (id, job_id, provider_id, resource_category, reserved_amount, committed_amount, status, created_at)
       VALUES (?, ?, ?, ?, ?, 0, 'reserved', ?)`,
      resId,
      jobId,
      providerId,
      category,
      amount,
      now
    );
    return { ok: true, reservationId: resId, unit: quota.unit };
  }

  _commitReservation(jobId, actualAmount) {
    const res = this._one(
      `SELECT * FROM crp_reservations WHERE job_id = ? AND status = 'reserved'`,
      jobId
    );
    if (!res) return;
    const now = Date.now();
    const used = typeof actualAmount === 'number' && actualAmount >= 0 ? actualAmount : res.reserved_amount;

    this.sql.exec(
      `UPDATE crp_quotas
       SET reserved_amount = MAX(0, reserved_amount - ?),
           used_amount = used_amount + ?,
           updated_at = ?
       WHERE provider_id = ? AND resource_category = ?`,
      res.reserved_amount,
      used,
      now,
      res.provider_id,
      res.resource_category
    );
    this.sql.exec(
      `UPDATE crp_resources
       SET capacity_available = MAX(0, capacity_available - ?),
           updated_at = ?
       WHERE provider_id = ? AND category = ?`,
      used,
      now,
      res.provider_id,
      res.resource_category
    );
    this.sql.exec(
      `UPDATE crp_reservations SET status = 'committed', committed_amount = ?, resolved_at = ? WHERE id = ?`,
      used,
      now,
      res.id
    );
    this.sql.exec(
      `INSERT INTO crp_usage (id, provider_id, job_id, resource_category, amount, unit, recorded_at)
       VALUES (?, ?, ?, ?, ?, '', ?)`,
      makeId('usg'),
      res.provider_id,
      jobId,
      res.resource_category,
      used,
      now
    );
  }

  _releaseReservation(jobId) {
    const res = this._one(
      `SELECT * FROM crp_reservations WHERE job_id = ? AND status = 'reserved'`,
      jobId
    );
    if (!res) return;
    const now = Date.now();
    this.sql.exec(
      `UPDATE crp_quotas
       SET reserved_amount = MAX(0, reserved_amount - ?),
           updated_at = ?
       WHERE provider_id = ? AND resource_category = ?`,
      res.reserved_amount,
      now,
      res.provider_id,
      res.resource_category
    );
    this.sql.exec(
      `UPDATE crp_reservations SET status = 'released', resolved_at = ? WHERE id = ?`,
      now,
      res.id
    );
  }

  _utcDayStartMs() {
    const d = new Date();
    return Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate());
  }

  _refreshDailyQuotasIfNeeded() {
    const dayStart = this._utcDayStartMs();
    const now = Date.now();
    this.sql.exec(
      `UPDATE crp_quotas
       SET used_amount = 0, reserved_amount = 0, last_reset_at = ?, updated_at = ?
       WHERE reset_period = 'daily' AND last_reset_at < ?`,
      now,
      now,
      dayStart
    );
    this.sql.exec(
      `UPDATE crp_resources r
       SET capacity_available = capacity_total, updated_at = ?
       WHERE EXISTS (
         SELECT 1 FROM crp_quotas q
         WHERE q.provider_id = r.provider_id
           AND q.resource_category = r.category
           AND q.reset_period = 'daily'
           AND q.used_amount = 0
           AND q.reserved_amount = 0
       )`,
      now
    );
  }

  _selectEligibleCloudflareAccounts(category, amount, excludeProviderIds = []) {
    this._refreshDailyQuotasIfNeeded();
    const exclude = new Set(excludeProviderIds || []);
    const rows = this._all(
      `SELECT p.id AS provider_id, p.name AS provider_name, p.health_status,
              a.cf_account_id, a.account_label, a.workers_ai_eligible, a.account_status,
              q.quota_limit, q.used_amount, q.reserved_amount, q.hard_stop, q.unit,
              COALESCE(al.allocation_weight, 100) AS allocation_weight,
              COALESCE(al.is_active, 1) AS allocation_active
       FROM crp_providers p
       JOIN crp_accounts a ON a.provider_id = p.id
       JOIN crp_quotas q ON q.provider_id = p.id AND q.resource_category = ?
       LEFT JOIN crp_allocations al ON al.provider_id = p.id AND al.workload_type = '*'
       WHERE p.provider_type = 'cloudflare_account'
         AND p.enabled = 1
         AND p.health_status != 'unhealthy'
         AND a.account_status = 'active'`,
      category
    );

    const eligible = [];
    for (const r of rows) {
      if (exclude.has(r.provider_id)) continue;
      if (r.allocation_active === 0) continue;
      if (category === 'ai_inference' && r.workers_ai_eligible === 0) continue;
      const limit = Math.max(1, Number(r.quota_limit || 0));
      const used = Number(r.used_amount || 0);
      const reserved = Number(r.reserved_amount || 0);
      const remaining = Math.max(0, limit - used - reserved);
      if (r.hard_stop && remaining < amount) continue;
      const weight = Math.max(1, Number(r.allocation_weight || 100));
      const score = weight * (remaining / limit);
      eligible.push({
        ...r,
        remaining,
        score,
      });
    }

    eligible.sort((a, b) => b.score - a.score || b.remaining - a.remaining);
    return eligible;
  }

  async _invokeWorkersAiAccount({ providerId, modelId, payload }) {
    const acc = this._one(`SELECT * FROM crp_accounts WHERE provider_id = ?`, providerId);
    const cred = this._one(`SELECT * FROM crp_credentials WHERE provider_id = ?`, providerId);
    if (!acc || !cred) {
      const err = new Error(`Cloudflare credentials missing for provider ${providerId}`);
      err.retryable = true;
      throw err;
    }

    const token = await this._decryptCredential(cred);
    const runUrl = `https://api.cloudflare.com/client/v4/accounts/${encodeURIComponent(acc.cf_account_id)}/ai/run/${modelId}`;

    const postRun = async (bodyObj) => {
      const res = await fetch(runUrl, {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${token}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify(bodyObj),
      });
      const data = await res.json().catch(() => ({}));
      return { res, data };
    };

    let { res, data } = await postRun(payload);
    if (!res.ok || data?.success === false) {
      const msg = (data?.errors && data.errors[0]?.message) || data?.error || `Cloudflare AI HTTP ${res.status}`;
      if (String(msg).toLowerCase().includes('agree') && String(modelId).includes('llama-3.2-11b-vision')) {
        await postRun({ prompt: 'agree' });
        ({ res, data } = await postRun(payload));
      }
      if (!res.ok || data?.success === false) {
        const finalMsg = (data?.errors && data.errors[0]?.message) || data?.error || `Cloudflare AI HTTP ${res.status}`;
        const err = new Error(finalMsg);
        err.status = res.status;
        err.quotaExhausted = res.status === 429 || String(finalMsg).toLowerCase().includes('quota') || String(finalMsg).toLowerCase().includes('limit');
        err.retryable = err.quotaExhausted || res.status >= 500;
        throw err;
      }
    }

    return {
      ok: true,
      result: data?.result ?? data,
      cfAccountId: acc.cf_account_id,
      accountLabel: acc.account_label,
    };
  }

  _selectDockerClusterNodes(excludeProviderIds = []) {
    const exclude = new Set(excludeProviderIds || []);
    const hosts = this._all(
      `SELECT p.*,
              COALESCE(al.allocation_weight, 100) AS allocation_weight,
              COALESCE(al.is_active, 1) AS allocation_active
       FROM crp_providers p
       LEFT JOIN crp_allocations al ON al.provider_id = p.id AND al.workload_type = '*'
       WHERE p.provider_type = 'docker_host'
         AND p.enabled = 1
         AND p.health_status != 'unhealthy'`
    );
    const nodes = [];
    for (const h of hosts) {
      if (exclude.has(h.id) || h.allocation_active === 0) continue;
      const cpuRes = this._one(
        `SELECT capacity_total, capacity_available FROM crp_resources WHERE provider_id = ? AND category = 'cpu'`,
        h.id
      );
      const ramRes = this._one(
        `SELECT capacity_total, capacity_available FROM crp_resources WHERE provider_id = ? AND category = 'ram'`,
        h.id
      );
      const cpuAvail = Number(cpuRes?.capacity_available ?? 4000);
      const cpuTotal = Number(cpuRes?.capacity_total ?? 4000);
      const ramAvail = Number(ramRes?.capacity_available ?? 4096);
      const ramTotal = Number(ramRes?.capacity_total ?? 4096);
      const weight = Math.max(1, Number(h.allocation_weight || 100));
      nodes.push({
        ...h,
        cpuAvail,
        cpuTotal,
        ramAvail,
        ramTotal,
        score: weight * Math.max(1, cpuAvail),
      });
    }
    nodes.sort((a, b) => b.score - a.score);
    return nodes;
  }

  _getClusterSummary() {
    this._refreshDailyQuotasIfNeeded();
    const cfAccounts = this._all(
      `SELECT p.id, p.name, p.enabled, p.health_status,
              a.cf_account_id, a.account_label, a.plan_name, a.workers_ai_eligible,
              q.quota_limit, q.used_amount, q.reserved_amount
       FROM crp_providers p
       JOIN crp_accounts a ON a.provider_id = p.id
       LEFT JOIN crp_quotas q ON q.provider_id = p.id AND q.resource_category = 'ai_inference'
       WHERE p.provider_type = 'cloudflare_account'`
    );

    let activeCf = 0;
    let totalNeuronsLimit = 0;
    let totalNeuronsUsed = 0;
    let totalNeuronsReserved = 0;
    const accountBreakdown = [];
    for (const c of cfAccounts) {
      const limit = Number(c.quota_limit ?? 10000);
      const used = Number(c.used_amount ?? 0);
      const reserved = Number(c.reserved_amount ?? 0);
      const rem = Math.max(0, limit - used - reserved);
      if (c.enabled && c.health_status !== 'unhealthy') {
        activeCf += 1;
        totalNeuronsLimit += limit;
        totalNeuronsUsed += used;
        totalNeuronsReserved += reserved;
      }
      accountBreakdown.push({
        providerId: c.id,
        label: c.account_label || c.name,
        enabled: Boolean(c.enabled),
        healthStatus: c.health_status,
        planName: c.plan_name,
        quotaLimit: limit,
        usedAmount: used,
        reservedAmount: reserved,
        remaining: rem,
      });
    }

    const dockerNodes = this._selectDockerClusterNodes();
    let totalCpuMillicores = 0;
    let availCpuMillicores = 0;
    let totalRamMb = 0;
    let availRamMb = 0;
    for (const n of dockerNodes) {
      totalCpuMillicores += n.cpuTotal;
      availCpuMillicores += n.cpuAvail;
      totalRamMb += n.ramTotal;
      availRamMb += n.ramAvail;
    }

    return {
      cloudflarePool: {
        mode: 'federated_independent_accounts',
        note: 'Independent per-account Cloudflare quotas orchestrated via quota-aware router.',
        boundAccounts: cfAccounts.length,
        activeAccounts: activeCf,
        maxAccounts: MAX_CLOUDFLARE_ACCOUNTS,
        totalDailyNeuronsLimit: totalNeuronsLimit,
        totalDailyNeuronsUsed: totalNeuronsUsed,
        totalDailyNeuronsReserved: totalNeuronsReserved,
        totalDailyNeuronsRemaining: Math.max(0, totalNeuronsLimit - totalNeuronsUsed - totalNeuronsReserved),
        accounts: accountBreakdown,
      },
      computeCluster: {
        mode: 'scatter_gather_virtual_cpu_pool',
        activeDockerHosts: dockerNodes.length,
        totalCpuMillicores,
        availableCpuMillicores: availCpuMillicores,
        virtualCores: Number((totalCpuMillicores / 1000).toFixed(2)),
        totalRamMb,
        availableRamMb: availRamMb,
        hosts: dockerNodes.map((n) => ({
          providerId: n.id,
          name: n.name,
          cpuTotalMillicores: n.cpuTotal,
          cpuAvailableMillicores: n.cpuAvail,
          ramTotalMb: n.ramTotal,
          ramAvailableMb: n.ramAvail,
        })),
      },
    };
  }

  _buildDistributedShards(jobType, inputRef, body) {
    if (Array.isArray(body.shards) && body.shards.length > 0) {
      return body.shards.map((s, idx) => ({
        label: String(s.label || `shard-${idx + 1}`),
        workloadKey: String(s.workloadKey || this._workloadKeyForJob(jobType)),
        command: Array.isArray(s.command) && s.command.length > 0 ? s.command : ['sh', '-c', 'echo "Shard ok"'],
      }));
    }

    if (jobType === 'VIDEO_TRANSCODING') {
      const presets = {
        '1080p': { scale: 'scale=-2:1080', vb: '3500k', ab: '192k' },
        '720p': { scale: 'scale=-2:720', vb: '2000k', ab: '128k' },
        '480p': { scale: 'scale=-2:480', vb: '1000k', ab: '96k' },
        '360p': { scale: 'scale=-2:360', vb: '600k', ab: '96k' },
      };
      const requested = Array.isArray(body.resolutions) && body.resolutions.length > 0
        ? body.resolutions.map((r) => String(r).toLowerCase())
        : ['1080p', '720p', '480p', '360p'];
      return requested.map((resKey) => {
        const p = presets[resKey] || presets['720p'];
        const outName = `/tmp/out_${resKey}.mp4`;
        const isUrl = inputRef.startsWith('http://') || inputRef.startsWith('https://');
        const cmd = isUrl
          ? ['ffmpeg', '-y', '-i', inputRef, '-vf', p.scale, '-c:v', 'libx264', '-preset', 'veryfast', '-b:v', p.vb, '-c:a', 'aac', '-b:a', p.ab, '-movflags', '+faststart', outName]
          : ['sh', '-c', `ffmpeg -version | head -n 1; echo "ABR-SHARD ${resKey} (${p.scale}, ${p.vb}) -> ${outName} for ${inputRef}"`];
        return { label: `video-${resKey}`, workloadKey: 'ffmpeg', command: cmd };
      });
    }

    if (jobType === 'AUDIO_PROCESSING') {
      const audioPresets = {
        flac: ['-c:a', 'flac', '-sample_fmt', 's24', '-ar', '48000'],
        opus: ['-c:a', 'libopus', '-b:a', '192k', '-vbr', 'on'],
        aac: ['-c:a', 'aac', '-b:a', '256k'],
        eac3: ['-c:a', 'eac3', '-b:a', '448k', '-ac', '6'],
      };
      const formats = Array.isArray(body.audioFormats) && body.audioFormats.length > 0
        ? body.audioFormats.map((f) => String(f).toLowerCase())
        : ['flac', 'opus', 'aac', 'eac3'];
      const isUrl = inputRef.startsWith('http://') || inputRef.startsWith('https://');
      return formats.map((fmt) => {
        const enc = audioPresets[fmt] || audioPresets.opus;
        const ext = fmt === 'aac' ? 'm4a' : fmt;
        const outFile = `/tmp/master_${fmt}.${ext}`;
        const cmd = isUrl
          ? ['ffmpeg', '-y', '-i', inputRef, '-af', 'loudnorm=I=-14:TP=-1.5:LRA=11,equalizer=f=60:width_type=h:width=60:g=2,equalizer=f=8000:width_type=h:width=2000:g=2', ...enc, outFile]
          : ['sh', '-c', `ffmpeg -version | head -n 1; echo "AUDIO-MASTERING ${fmt.toUpperCase()} loudnorm(-14 LUFS) -> ${outFile} for ${inputRef}"`];
        return { label: `audio-${fmt}`, workloadKey: 'ffmpeg', command: cmd };
      });
    }

    const items = Array.isArray(body.items) ? body.items : null;
    if (items && items.length > 0) {
      const wk = this._workloadKeyForJob(jobType);
      return items.map((item, idx) => ({
        label: `item-${idx + 1}`,
        workloadKey: wk,
        command: wk === 'nodejs'
          ? ['node', '-e', `console.log("SHARD ${idx + 1}:", JSON.stringify(${JSON.stringify(item)}))`]
          : ['python3', '-c', `print("SHARD ${idx + 1}:", ${JSON.stringify(String(item))})`],
      }));
    }

    const chunks = Math.min(8, Math.max(2, Number(body.chunks || 2)));
    const wk = this._workloadKeyForJob(jobType);
    const out = [];
    for (let i = 0; i < chunks; i++) {
      out.push({
        label: `chunk-${i + 1}-of-${chunks}`,
        workloadKey: wk,
        command: wk === 'nodejs'
          ? ['node', '-e', `console.log("CHUNK ${i + 1}/${chunks} OK for ${inputRef.slice(0, 80)}")`]
          : ['python3', '-c', `print("CHUNK ${i + 1}/${chunks} OK:", ${JSON.stringify(inputRef.slice(0, 80))})`],
      });
    }
    return out;
  }

  async _fetchDockerAgent(provider, path, method = 'GET', body = null) {
    const endpoint = String(provider.endpoint_url || '').trim().replace(/\/+$/, '');
    if (!endpoint) {
      throw new Error('Docker Host Agent URL is not configured on this provider');
    }
    const cred = this._one(`SELECT * FROM crp_credentials WHERE provider_id = ?`, provider.id);
    let secret = '';
    if (cred) {
      try {
        secret = await decryptSecret(this.env, cred.iv_b64, cred.ciphertext_b64);
      } catch (_) {}
    }

    const res = await fetch(`${endpoint}${path}`, {
      method,
      headers: {
        'Content-Type': 'application/json',
        ...(secret ? { 'X-Crp-Secret': secret } : {}),
      },
      ...(body ? { body: JSON.stringify(body) } : {}),
    });
    const parsed = await res.json().catch(() => ({ ok: false, error: `HTTP ${res.status}` }));
    if (!res.ok) {
      throw new Error(parsed.detail || parsed.error || `Docker agent HTTP ${res.status}`);
    }
    return parsed;
  }

  async fetch(request) {
    const url = new URL(request.url);
    const path = url.pathname;
    const actorId = request.headers.get('X-CRP-Actor') || 'anonymous';

    if (path.startsWith('/vision/')) {
      const visionRes = await this._visionEngine.handleRequest(request, path, actorId);
      if (visionRes) return visionRes;
    }

    // 0. AI CORE <-> CRP CLOUDFLARE WORKERS AI POOL BRIDGE (OpenAI-compatible)
    if (request.method === 'GET' && path === '/ai/v1/models') {
      const eligible = this._selectEligibleCloudflareAccounts('ai_inference', 1);
      if (eligible.length === 0) {
        return json(
          { ok: false, error: 'No active Cloudflare accounts bound in CRP.' },
          404
        );
      }
      const totalRemaining = eligible.reduce((s, a) => s + Number(a.remaining || 0), 0);
      return json({
        object: 'list',
        ok: true,
        crpPoolAccounts: eligible.length,
        crpRemainingUnits: totalRemaining,
        data: [
          { id: '@cf/meta/llama-3.3-70b-instruct-fp8-fast', object: 'model', owned_by: 'cloudflare-crp' },
          { id: '@cf/meta/llama-3.1-8b-instruct-fast', object: 'model', owned_by: 'cloudflare-crp' },
          { id: '@cf/qwen/qwen2.5-coder-32b-instruct', object: 'model', owned_by: 'cloudflare-crp' },
          { id: '@cf/meta/llama-3.2-11b-vision-instruct', object: 'model', owned_by: 'cloudflare-crp' },
        ],
      });
    }

    if (request.method === 'POST' && path === '/ai/v1/chat/completions') {
      const body = await request.json().catch(() => ({}));
      const modelId = String(body.model || '@cf/meta/llama-3.3-70b-instruct-fp8-fast').trim();
      const messages = Array.isArray(body.messages) ? body.messages : [];
      if (messages.length === 0) {
        return json({ ok: false, error: 'messages array is required' }, 400);
      }
      const preferredCfAccountId = String(
        request.headers.get('X-CRP-CF-Account-Id') || body.cf_account_id || ''
      ).trim();

      const eligible = this._selectEligibleCloudflareAccounts('ai_inference', 10);
      if (eligible.length === 0) {
        return json(
          { ok: false, error: 'No eligible Cloudflare accounts bound in CRP with remaining AI quota.' },
          429
        );
      }

      if (preferredCfAccountId) {
        eligible.sort((a, b) => {
          const aMatch = a.cf_account_id === preferredCfAccountId ? 1 : 0;
          const bMatch = b.cf_account_id === preferredCfAccountId ? 1 : 0;
          return bMatch - aMatch;
        });
      }

      const payload = {
        messages,
        max_tokens: Number(body.max_tokens || 2048),
        ...(typeof body.temperature === 'number' ? { temperature: body.temperature } : {}),
        ...(body.response_format ? { response_format: body.response_format } : {}),
      };

      let lastErr = null;
      for (const candidate of eligible) {
        try {
          const out = await this._invokeWorkersAiAccount({
            providerId: candidate.provider_id,
            modelId,
            payload,
          });
          const rawResult = out.result || {};
          let content = '';
          if (typeof rawResult === 'string') {
            content = rawResult;
          } else if (typeof rawResult.response === 'string') {
            content = rawResult.response;
          } else if (rawResult.response && typeof rawResult.response === 'object') {
            content = JSON.stringify(rawResult.response);
          } else if (Array.isArray(rawResult.choices) && rawResult.choices[0]?.message?.content) {
            content = String(rawResult.choices[0].message.content);
          }
          const usageObj = rawResult.usage || {};
          const promptTokens = Number(usageObj.prompt_tokens || Math.max(1, JSON.stringify(messages).length / 4)) | 0;
          const completionTokens = Number(usageObj.completion_tokens || Math.max(1, content.length / 4)) | 0;

          try {
            this._run(
              `UPDATE crp_quotas SET used_amount = used_amount + 10, updated_at = ?
               WHERE provider_id = ? AND resource_category = 'ai_inference'`,
              nowIso(),
              candidate.provider_id
            );
          } catch (_) {}

          return json({
            id: `crp_cf_${Date.now()}`,
            object: 'chat.completion',
            model: modelId,
            choices: [
              {
                index: 0,
                message: { role: 'assistant', content },
                finish_reason: 'stop',
              },
            ],
            usage: {
              prompt_tokens: promptTokens,
              completion_tokens: completionTokens,
              total_tokens: promptTokens + completionTokens,
            },
            crp_account: {
              label: out.accountLabel || candidate.provider_name,
              cfAccountId: out.cfAccountId,
            },
          });
        } catch (err) {
          lastErr = err;
          if (!err?.retryable) break;
        }
      }

      return json(
        {
          ok: false,
          error: lastErr?.message || 'All CRP Cloudflare accounts failed for Workers AI inference.',
        },
        lastErr?.status && lastErr.status >= 400 && lastErr.status < 600 ? lastErr.status : 502
      );
    }

    // 1. LIST PROVIDERS (+ accounts, masked credential hints, health, quotas)
    if (request.method === 'GET' && path === '/providers') {
      const providers = this._all(`SELECT * FROM crp_providers ORDER BY created_at DESC`);
      const enriched = providers.map((p) => {
        const account = this._one(`SELECT * FROM crp_accounts WHERE provider_id = ?`, p.id);
        const cred = this._one(
          `SELECT id, encryption_alg, key_version, token_hint, rotated_at FROM crp_credentials WHERE provider_id = ?`,
          p.id
        );
        const resources = this._all(`SELECT * FROM crp_resources WHERE provider_id = ?`, p.id);
        const quotas = this._all(`SELECT * FROM crp_quotas WHERE provider_id = ?`, p.id);
        const allocation = this._one(
          `SELECT * FROM crp_allocations WHERE provider_id = ? AND workload_type = '*'`,
          p.id
        );
        return {
          ...p,
          enabled: Boolean(p.enabled),
          free_tier_only: Boolean(p.free_tier_only),
          account: account
            ? {
                ...account,
                workers_paid_enabled: Boolean(account.workers_paid_enabled),
                containers_eligible: Boolean(account.containers_eligible),
              }
            : null,
          credentialHint: cred ? cred.token_hint : null,
          resources,
          quotas,
          allocation,
        };
      });
      return json({
        ok: true,
        providers: enriched,
        clusterSummary: this._getClusterSummary(),
        maxCloudflareAccounts: MAX_CLOUDFLARE_ACCOUNTS,
        containersPolicy: CLOUDFLARE_CONTAINERS_POLICY,
      });
    }

    if (request.method === 'GET' && path === '/cluster/summary') {
      return json({
        ok: true,
        ...this._getClusterSummary(),
      });
    }

    // 2. CONNECT PROVIDER (Cloudflare Account [max 10], Local Docker Host, or CF Containers)
    if (request.method === 'POST' && path === '/providers/connect') {
      const body = await request.json().catch(() => ({}));
      const providerType = String(body.providerType || '').trim();
      const name = String(body.name || '').trim();
      const now = Date.now();

      if (!['cloudflare_account', 'docker_host', 'cloudflare_containers'].includes(providerType)) {
        return json({ ok: false, error: 'Invalid providerType' }, 400);
      }

      if (providerType === 'cloudflare_account') {
        const cfCountRow = this._one(`SELECT COUNT(*) AS cnt FROM crp_accounts`);
        if ((cfCountRow?.cnt || 0) >= MAX_CLOUDFLARE_ACCOUNTS) {
          this._audit(actorId, 'provider.connect', 'cloudflare_account', '', 'denied', {
            reason: 'Max 10 Cloudflare accounts limit reached',
          });
          return json(
            { ok: false, error: `Maximum ${MAX_CLOUDFLARE_ACCOUNTS} independent Cloudflare accounts allowed.` },
            409
          );
        }

        const cfAccountId = String(body.cfAccountId || '').trim();
        const apiToken = String(body.apiToken || '').trim();
        if (!cfAccountId || !apiToken) {
          return json({ ok: false, error: 'cfAccountId and apiToken are required' }, 400);
        }

        const duplicate = this._one(`SELECT id FROM crp_accounts WHERE cf_account_id = ?`, cfAccountId);
        if (duplicate) {
          return json({ ok: false, error: 'This Cloudflare Account ID is already connected' }, 409);
        }

        const verify = await verifyCloudflareAccountConnection({ apiToken, cfAccountId });
        if (!verify.ok) {
          this._audit(actorId, 'provider.connect', 'cloudflare_account', cfAccountId, 'failed', {
            error: verify.error,
          });
          return json({ ok: false, error: verify.error || 'Verification failed' }, 422);
        }

        const providerId = makeId('prv');
        const label = name || verify.accountName;
        this.sql.exec(
          `INSERT INTO crp_providers
            (id, owner_id, name, provider_type, endpoint_url, region, plan_tier, enabled, free_tier_only, health_status, last_verified_at, metadata_json, created_at, updated_at)
           VALUES (?, ?, ?, 'cloudflare_account', 'https://api.cloudflare.com/client/v4', 'global', ?, 1, 1, 'healthy', ?, ?, ?, ?)`,
          providerId,
          actorId,
          label,
          verify.workersPaidEnabled ? 'workers_paid' : 'free',
          now,
          JSON.stringify({ verifiedAccountName: verify.accountName }),
          now,
          now
        );

        this.sql.exec(
          `INSERT INTO crp_accounts
            (id, provider_id, cf_account_id, account_label, account_email, plan_name, workers_paid_enabled, containers_eligible, d1_eligible, workers_ai_eligible, account_status, verified_at, created_at, updated_at)
           VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'active', ?, ?, ?)`,
          makeId('acc'),
          providerId,
          cfAccountId,
          label,
          String(body.accountEmail || ''),
          verify.planName,
          verify.workersPaidEnabled ? 1 : 0,
          verify.containersEligible ? 1 : 0,
          verify.d1Eligible ? 1 : 0,
          verify.workersAiEligible ? 1 : 0,
          now,
          now,
          now
        );

        const enc = await encryptSecret(this.env, apiToken);
        this.sql.exec(
          `INSERT INTO crp_credentials (id, provider_id, encryption_alg, key_version, iv_b64, ciphertext_b64, token_hint, created_at, rotated_at)
           VALUES (?, ?, 'AES-256-GCM', 'v1', ?, ?, ?, ?, ?)`,
          makeId('crd'),
          providerId,
          enc.ivB64,
          enc.ciphertextB64,
          enc.tokenHint,
          now,
          now
        );

        this._seedDefaultResourcesAndQuotas(providerId, 'cloudflare_account');
        this.sql.exec(
          `INSERT INTO crp_health (id, provider_id, status, latency_ms, details_json, checked_at) VALUES (?, ?, 'healthy', 0, ?, ?)`,
          makeId('hlt'),
          providerId,
          JSON.stringify({ planName: verify.planName }),
          now
        );
        this._audit(actorId, 'provider.connect', 'cloudflare_account', providerId, 'success', {
          cfAccountId,
          planName: verify.planName,
        });

        return json({ ok: true, providerId, verification: { ...verify, tokenHint: enc.tokenHint } }, 201);
      }

      if (providerType === 'docker_host') {
        const endpointUrl = String(body.endpointUrl || '').trim().replace(/\/+$/, '');
        const agentSecret = String(body.agentSecret || '').trim();
        if (!endpointUrl.startsWith('http://') && !endpointUrl.startsWith('https://')) {
          return json({ ok: false, error: 'Valid Docker Host Agent URL (http/https) is required' }, 400);
        }

        let healthData = null;
        let healthStatus = 'healthy';
        try {
          const t0 = Date.now();
          const res = await fetch(`${endpointUrl}/health`, {
            headers: agentSecret ? { 'X-Crp-Secret': agentSecret } : {},
          });
          if (!res.ok) throw new Error(`Agent HTTP ${res.status}`);
          healthData = await res.json();
          healthData.latencyMs = Date.now() - t0;
          if (!healthData.docker?.available) healthStatus = 'degraded';
        } catch (err) {
          return json({
            ok: false,
            error: `Could not connect to Local Docker Agent at ${endpointUrl}: ${err?.message || err}`,
          }, 422);
        }

        const providerId = makeId('prv');
        this.sql.exec(
          `INSERT INTO crp_providers
            (id, owner_id, name, provider_type, endpoint_url, region, plan_tier, enabled, free_tier_only, health_status, last_verified_at, metadata_json, created_at, updated_at)
           VALUES (?, ?, ?, 'docker_host', ?, 'local', 'local', 1, 1, ?, ?, ?, ?, ?)`,
          providerId,
          actorId,
          name || 'Local Docker Host',
          endpointUrl,
          healthStatus,
          now,
          JSON.stringify(healthData || {}),
          now,
          now
        );

        if (agentSecret) {
          const enc = await encryptSecret(this.env, agentSecret);
          this.sql.exec(
            `INSERT INTO crp_credentials (id, provider_id, encryption_alg, key_version, iv_b64, ciphertext_b64, token_hint, created_at, rotated_at)
             VALUES (?, ?, 'AES-256-GCM', 'v1', ?, ?, ?, ?, ?)`,
            makeId('crd'),
            providerId,
            enc.ivB64,
            enc.ciphertextB64,
            enc.tokenHint,
            now,
            now
          );
        }

        this._seedDefaultResourcesAndQuotas(providerId, 'docker_host', healthData?.hostMetrics);
        this._audit(actorId, 'provider.connect', 'docker_host', providerId, 'success', {
          endpointUrl,
          dockerAvailable: Boolean(healthData?.docker?.available),
        });
        return json({ ok: true, providerId, health: healthData }, 201);
      }

      // cloudflare_containers adapter (requires paid plan approval)
      if (!body.approvePaidDeployment) {
        return json(
          {
            ok: false,
            code: 'FREE_FIRST_BLOCKED',
            requiresApproval: true,
            policy: CLOUDFLARE_CONTAINERS_POLICY,
            error:
              'Cloudflare Containers adapter requires Workers Paid plan ($5/mo+) and explicit approvePaidDeployment=true.',
          },
          403
        );
      }
      const providerId = makeId('prv');
      this.sql.exec(
        `INSERT INTO crp_providers
          (id, owner_id, name, provider_type, endpoint_url, region, plan_tier, enabled, free_tier_only, health_status, last_verified_at, metadata_json, created_at, updated_at)
         VALUES (?, ?, ?, 'cloudflare_containers', 'cloudflare://containers', 'global', 'workers_paid', 1, 0, 'healthy', ?, '{}', ?, ?)`,
        providerId,
        actorId,
        name || 'Cloudflare Containers Adapter',
        now,
        now,
        now
      );
      this._seedDefaultResourcesAndQuotas(providerId, 'cloudflare_containers');
      this._audit(actorId, 'provider.connect', 'cloudflare_containers', providerId, 'success', {
        paidApprovedBy: actorId,
      });
      return json({ ok: true, providerId }, 201);
    }

    // 3. DISCONNECT PROVIDER
    const delMatch = path.match(/^\/providers\/([^/]+)$/);
    if (request.method === 'DELETE' && delMatch) {
      const pid = delMatch[1];
      const existing = this._one(`SELECT * FROM crp_providers WHERE id = ?`, pid);
      if (!existing) return json({ ok: false, error: 'Provider not found' }, 404);
      this.sql.exec(`DELETE FROM crp_credentials WHERE provider_id = ?`, pid);
      this.sql.exec(`DELETE FROM crp_accounts WHERE provider_id = ?`, pid);
      this.sql.exec(`DELETE FROM crp_resources WHERE provider_id = ?`, pid);
      this.sql.exec(`DELETE FROM crp_quotas WHERE provider_id = ?`, pid);
      this.sql.exec(`DELETE FROM crp_allocations WHERE provider_id = ?`, pid);
      this.sql.exec(`DELETE FROM crp_providers WHERE id = ?`, pid);
      this._audit(actorId, 'provider.disconnect', existing.provider_type, pid, 'success');
      return json({ ok: true, deletedId: pid });
    }

    // 4. TOGGLE ENABLE/DISABLE PROVIDER
    const toggleMatch = path.match(/^\/providers\/([^/]+)\/toggle$/);
    if (request.method === 'POST' && toggleMatch) {
      const pid = toggleMatch[1];
      const existing = this._one(`SELECT * FROM crp_providers WHERE id = ?`, pid);
      if (!existing) return json({ ok: false, error: 'Provider not found' }, 404);
      const body = await request.json().catch(() => ({}));
      const nextEnabled = typeof body.enabled === 'boolean' ? (body.enabled ? 1 : 0) : existing.enabled ? 0 : 1;
      this.sql.exec(
        `UPDATE crp_providers SET enabled = ?, updated_at = ? WHERE id = ?`,
        nextEnabled,
        Date.now(),
        pid
      );
      this._audit(actorId, 'provider.toggle', existing.provider_type, pid, 'success', {
        enabled: Boolean(nextEnabled),
      });
      return json({ ok: true, providerId: pid, enabled: Boolean(nextEnabled) });
    }

    // 5. VERIFY PROVIDER HEALTH LIVE
    const verifyMatch = path.match(/^\/providers\/([^/]+)\/verify$/);
    if (request.method === 'POST' && verifyMatch) {
      const pid = verifyMatch[1];
      const existing = this._one(`SELECT * FROM crp_providers WHERE id = ?`, pid);
      if (!existing) return json({ ok: false, error: 'Provider not found' }, 404);
      const now = Date.now();

      if (existing.provider_type === 'cloudflare_account') {
        const acc = this._one(`SELECT * FROM crp_accounts WHERE provider_id = ?`, pid);
        const cred = this._one(`SELECT * FROM crp_credentials WHERE provider_id = ?`, pid);
        if (!acc || !cred) return json({ ok: false, error: 'Missing encrypted credential' }, 404);
        const apiToken = await decryptSecret(this.env, cred.iv_b64, cred.ciphertext_b64);
        const res = await verifyCloudflareAccountConnection({ apiToken, cfAccountId: acc.cf_account_id });
        const status = res.ok ? 'healthy' : 'offline';
        this.sql.exec(
          `UPDATE crp_providers SET health_status = ?, last_verified_at = ?, updated_at = ? WHERE id = ?`,
          status,
          now,
          now,
          pid
        );
        this.sql.exec(
          `INSERT INTO crp_health (id, provider_id, status, latency_ms, details_json, checked_at) VALUES (?, ?, ?, 0, ?, ?)`,
          makeId('hlt'),
          pid,
          status,
          JSON.stringify(res),
          now
        );
        return json({ ok: res.ok, providerId: pid, status, details: res });
      }

      if (existing.provider_type === 'docker_host') {
        try {
          const t0 = Date.now();
          const h = await this._fetchDockerAgent(existing, '/health', 'GET');
          const status = h.docker?.available ? 'healthy' : 'degraded';
          this.sql.exec(
            `UPDATE crp_providers SET health_status = ?, last_verified_at = ?, updated_at = ? WHERE id = ?`,
            status,
            now,
            now,
            pid
          );
          this.sql.exec(
            `INSERT INTO crp_health (id, provider_id, status, latency_ms, details_json, checked_at) VALUES (?, ?, ?, ?, ?, ?)`,
            makeId('hlt'),
            pid,
            status,
            Date.now() - t0,
            JSON.stringify(h),
            now
          );
          return json({ ok: true, providerId: pid, status, details: h });
        } catch (err) {
          this.sql.exec(
            `UPDATE crp_providers SET health_status = 'offline', updated_at = ? WHERE id = ?`,
            now,
            pid
          );
          return json({ ok: false, providerId: pid, status: 'offline', error: err.message }, 502);
        }
      }

      return json({ ok: true, providerId: pid, status: existing.health_status });
    }

    // 6. UPDATE FIXED QUOTA PER PROVIDER (Admin manual allocation)
    const quotaUpdateMatch = path.match(/^\/providers\/([^/]+)\/quota$/);
    if (request.method === 'POST' && quotaUpdateMatch) {
      const pid = quotaUpdateMatch[1];
      const body = await request.json().catch(() => ({}));
      const cat = String(body.resourceCategory || '').trim();
      const limit = Number(body.quotaLimit);
      if (!cat || !Number.isFinite(limit) || limit < 0) {
        return json({ ok: false, error: 'Valid resourceCategory and non-negative quotaLimit required' }, 400);
      }
      const now = Date.now();
      this.sql.exec(
        `UPDATE crp_quotas SET quota_limit = ?, hard_stop = ?, updated_at = ? WHERE provider_id = ? AND resource_category = ?`,
        limit,
        body.hardStop === false ? 0 : 1,
        now,
        pid,
        cat
      );
      this._audit(actorId, 'quota.update', 'provider', pid, 'success', {
        resourceCategory: cat,
        quotaLimit: limit,
      });
      return json({ ok: true });
    }

    // 7. RESOURCES & QUOTAS & ALLOCATIONS & ANALYTICS
    if (request.method === 'GET' && path === '/resources') {
      const resources = this._all(`
        SELECT r.*, p.name AS provider_name, p.provider_type, p.enabled
        FROM crp_resources r
        JOIN crp_providers p ON p.id = r.provider_id
        ORDER BY p.name, r.category
      `);
      return json({ ok: true, resources });
    }

    if (request.method === 'GET' && (path === '/resources/usage' || path === '/analytics')) {
      const quotas = this._all(`
        SELECT q.*, p.name AS provider_name, p.provider_type, p.enabled, p.health_status
        FROM crp_quotas q
        JOIN crp_providers p ON p.id = q.provider_id
      `);
      const recentUsage = this._all(`SELECT * FROM crp_usage ORDER BY recorded_at DESC LIMIT 60`);
      const jobCounts = this._all(
        `SELECT execution_status, COUNT(*) AS cnt FROM crp_jobs GROUP BY execution_status`
      );
      const containerCounts = this._all(
        `SELECT status, COUNT(*) AS cnt FROM crp_containers GROUP BY status`
      );
      return json({
        ok: true,
        quotas,
        recentUsage,
        jobCounts,
        containerCounts,
        clusterSummary: this._getClusterSummary(),
        freeFirstPolicy: true,
      });
    }

    if (request.method === 'GET' && path === '/quotas') {
      const quotas = this._all(`
        SELECT q.*, p.name AS provider_name, p.provider_type
        FROM crp_quotas q
        JOIN crp_providers p ON p.id = q.provider_id
      `);
      return json({ ok: true, quotas });
    }

    if (request.method === 'GET' && path === '/allocations') {
      const allocations = this._all(`
        SELECT a.*, p.name AS provider_name, p.provider_type
        FROM crp_allocations a
        JOIN crp_providers p ON p.id = a.provider_id
      `);
      return json({ ok: true, allocations });
    }

    if (request.method === 'POST' && path === '/allocations') {
      const body = await request.json().catch(() => ({}));
      const pid = String(body.providerId || '').trim();
      const workloadType = String(body.workloadType || '*').trim();
      const now = Date.now();
      if (!pid) return json({ ok: false, error: 'providerId required' }, 400);
      this.sql.exec(
        `INSERT INTO crp_allocations
          (id, provider_id, workload_type, max_concurrent_jobs, max_cpu_millicores, max_ram_mb, allocation_weight, priority_tier, is_active, updated_by, updated_at)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
         ON CONFLICT(provider_id, workload_type) DO UPDATE SET
          max_concurrent_jobs = excluded.max_concurrent_jobs,
          max_cpu_millicores = excluded.max_cpu_millicores,
          max_ram_mb = excluded.max_ram_mb,
          allocation_weight = excluded.allocation_weight,
          priority_tier = excluded.priority_tier,
          is_active = excluded.is_active,
          updated_by = excluded.updated_by,
          updated_at = excluded.updated_at`,
        makeId('alc'),
        pid,
        workloadType,
        Number(body.maxConcurrentJobs || 2),
        Number(body.maxCpuMillicores || 1000),
        Number(body.maxRamMb || 512),
        Number(body.allocationWeight || 100),
        Number(body.priorityTier || 1),
        body.isActive === false ? 0 : 1,
        actorId,
        now
      );
      this._audit(actorId, 'allocation.update', 'provider', pid, 'success', body);
      return json({ ok: true });
    }

    // 8. DOCKER IMAGES & CONTAINER LIFECYCLE
    if (request.method === 'GET' && path === '/docker/images') {
      const images = this._all(`SELECT * FROM crp_container_images`);
      return json({ ok: true, images });
    }

    if (request.method === 'GET' && path === '/docker/containers') {
      const dockerHosts = this._all(
        `SELECT * FROM crp_providers WHERE provider_type = 'docker_host' AND enabled = 1`
      );
      const liveContainers = [];
      const errors = [];

      for (const host of dockerHosts) {
        try {
          const data = await this._fetchDockerAgent(host, '/containers', 'GET');
          for (const c of data.containers || []) {
            liveContainers.push({
              ...c,
              providerId: host.id,
              providerName: host.name,
              runtimeKind: 'docker_local',
            });
            // Sync status into crp_containers telemetry table
            this.sql.exec(
              `INSERT INTO crp_containers
                (id, provider_id, container_name, image_id, runtime_kind, status, cpu_usage_pct, ram_usage_mb, created_at, updated_at)
               VALUES (?, ?, ?, ?, 'docker_local', ?, ?, ?, ?, ?)
               ON CONFLICT(id) DO UPDATE SET
                status = excluded.status,
                cpu_usage_pct = excluded.cpu_usage_pct,
                ram_usage_mb = excluded.ram_usage_mb,
                updated_at = excluded.updated_at`,
              c.id,
              host.id,
              c.name,
              c.image,
              c.state || 'unknown',
              c.cpuUsagePct || 0,
              c.ramUsageMb || 0,
              Date.now(),
              Date.now()
            );
          }
        } catch (err) {
          errors.push({ providerId: host.id, name: host.name, error: err.message });
        }
      }

      const storedNonLocal = this._all(
        `SELECT c.*, p.name AS provider_name
         FROM crp_containers c
         JOIN crp_providers p ON p.id = c.provider_id
         WHERE c.runtime_kind != 'docker_local' AND c.status != 'removed'`
      );

      return json({
        ok: true,
        containers: [...liveContainers, ...storedNonLocal],
        hostErrors: errors,
      });
    }

    if (request.method === 'POST' && path === '/docker/deploy') {
      const body = await request.json().catch(() => ({}));
      const workloadKey = String(body.workloadKey || '').trim();
      const imageSpec = TRUSTED_CONTAINER_IMAGES.find((i) => i.workloadKey === workloadKey);
      if (!imageSpec) {
        return json({ ok: false, error: 'Unsupported or untrusted container workloadKey' }, 400);
      }

      let provider = null;
      if (body.providerId) {
        provider = this._one(
          `SELECT * FROM crp_providers WHERE id = ? AND enabled = 1`,
          String(body.providerId)
        );
      } else {
        provider = this._one(
          `SELECT * FROM crp_providers WHERE provider_type = 'docker_host' AND enabled = 1 ORDER BY created_at DESC LIMIT 1`
        );
      }
      if (!provider) {
        return json(
          { ok: false, error: 'No enabled Local Docker Host connected. Connect a Docker Host first.' },
          400
        );
      }

      if (provider.provider_type === 'cloudflare_containers') {
        const acc = this._one(`SELECT * FROM crp_accounts WHERE provider_id = ?`, provider.id);
        const cfDeploy = await deployCloudflareContainer({
          env: this.env,
          accountRecord: acc,
          imageRef: imageSpec.imageRef,
          instanceName: body.name || `crp-${workloadKey}`,
          approvePaidDeployment: Boolean(body.approvePaidDeployment),
        });
        return json(cfDeploy, cfDeploy.ok ? 201 : 403);
      }

      try {
        const deployed = await this._fetchDockerAgent(provider, '/containers/deploy', 'POST', {
          workloadKey,
          name: body.name || undefined,
          cpuMillicores: Number(body.cpuMillicores || imageSpec.defaultCpuMillicores),
          ramMb: Number(body.ramMb || imageSpec.defaultRamMb),
          networkMode: body.networkMode === 'bridge' ? 'bridge' : 'none',
          env: body.env && typeof body.env === 'object' ? body.env : {},
        });

        const now = Date.now();
        this.sql.exec(
          `INSERT INTO crp_containers
            (id, provider_id, container_name, image_id, runtime_kind, status, cpu_limit_millicores, ram_limit_mb, network_mode, non_root_user, created_at, updated_at)
           VALUES (?, ?, ?, ?, 'docker_local', 'running', ?, ?, ?, ?, ?, ?)`,
          deployed.containerId,
          provider.id,
          deployed.name,
          deployed.imageRef,
          Number(body.cpuMillicores || imageSpec.defaultCpuMillicores),
          Number(body.ramMb || imageSpec.defaultRamMb),
          deployed.networkMode || 'none',
          deployed.nonRootUser || imageSpec.nonRootUid,
          now,
          now
        );
        this._audit(actorId, 'docker.deploy', 'container', deployed.containerId, 'success', deployed);
        return json({ ok: true, ...deployed, providerId: provider.id }, 201);
      } catch (err) {
        this._audit(actorId, 'docker.deploy', 'provider', provider.id, 'failed', { error: err.message });
        return json({ ok: false, error: err.message }, 502);
      }
    }

    const dockerCtrlMatch = path.match(/^\/docker\/containers\/([^/]+)\/(start|stop|restart)$/);
    if (request.method === 'POST' && dockerCtrlMatch) {
      const [, cid, action] = dockerCtrlMatch;
      const body = await request.json().catch(() => ({}));
      let provider = null;
      if (body.providerId) {
        provider = this._one(`SELECT * FROM crp_providers WHERE id = ?`, body.providerId);
      } else {
        const cont = this._one(`SELECT provider_id FROM crp_containers WHERE id = ?`, cid);
        if (cont) provider = this._one(`SELECT * FROM crp_providers WHERE id = ?`, cont.provider_id);
        if (!provider) {
          provider = this._one(`SELECT * FROM crp_providers WHERE provider_type = 'docker_host' AND enabled = 1 LIMIT 1`);
        }
      }
      if (!provider) return json({ ok: false, error: 'Docker host not found for container' }, 404);

      try {
        const res = await this._fetchDockerAgent(provider, `/containers/${encodeURIComponent(cid)}/${action}`, 'POST');
        const nextStatus = action === 'stop' ? 'stopped' : 'running';
        this.sql.exec(
          `UPDATE crp_containers SET status = ?, updated_at = ? WHERE id = ?`,
          nextStatus,
          Date.now(),
          cid
        );
        this._audit(actorId, `docker.${action}`, 'container', cid, 'success');
        return json({ ok: true, ...res, status: nextStatus });
      } catch (err) {
        return json({ ok: false, error: err.message }, 502);
      }
    }

    const dockerDelMatch = path.match(/^\/docker\/containers\/([^/]+)$/);
    if (request.method === 'DELETE' && dockerDelMatch) {
      const cid = dockerDelMatch[1];
      const cont = this._one(`SELECT provider_id FROM crp_containers WHERE id = ?`, cid);
      const provider = cont
        ? this._one(`SELECT * FROM crp_providers WHERE id = ?`, cont.provider_id)
        : this._one(`SELECT * FROM crp_providers WHERE provider_type = 'docker_host' AND enabled = 1 LIMIT 1`);
      if (!provider) return json({ ok: false, error: 'Docker host not found' }, 404);
      try {
        await this._fetchDockerAgent(provider, `/containers/${encodeURIComponent(cid)}/remove`, 'POST');
        this.sql.exec(
          `UPDATE crp_containers SET status = 'removed', updated_at = ? WHERE id = ?`,
          Date.now(),
          cid
        );
        this._audit(actorId, 'docker.remove', 'container', cid, 'success');
        return json({ ok: true, containerId: cid });
      } catch (err) {
        return json({ ok: false, error: err.message }, 502);
      }
    }

    const dockerLogsMatch = path.match(/^\/docker\/containers\/([^/]+)\/logs$/);
    if (request.method === 'GET' && dockerLogsMatch) {
      const cid = dockerLogsMatch[1];
      const cont = this._one(`SELECT provider_id FROM crp_containers WHERE id = ?`, cid);
      const provider = cont
        ? this._one(`SELECT * FROM crp_providers WHERE id = ?`, cont.provider_id)
        : this._one(`SELECT * FROM crp_providers WHERE provider_type = 'docker_host' AND enabled = 1 LIMIT 1`);
      if (!provider) return json({ ok: false, error: 'Docker host not found' }, 404);
      try {
        const res = await this._fetchDockerAgent(provider, `/containers/${encodeURIComponent(cid)}/logs?tail=120`, 'GET');
        return json(res);
      } catch (err) {
        return json({ ok: false, error: err.message }, 502);
      }
    }

    // 9. JOB PROCESSING ENGINE (8 job types, fixed quota reservation, idempotency, retries/timeout)
    if (request.method === 'POST' && path === '/jobs') {
      const body = await request.json().catch(() => ({}));
      const jobType = String(body.jobType || '').trim().toUpperCase();
      const inputRef = String(body.inputRef || '').trim();
      const idempotencyKey = body.idempotencyKey ? String(body.idempotencyKey).trim() : null;

      if (!JOB_TYPES.has(jobType)) {
        return json({ ok: false, error: `Unsupported jobType: ${jobType}` }, 400);
      }
      if (!inputRef) {
        return json({ ok: false, error: 'inputRef is required' }, 400);
      }

      if (idempotencyKey) {
        const existing = this._one(`SELECT * FROM crp_jobs WHERE idempotency_key = ?`, idempotencyKey);
        if (existing) {
          return json({ ok: true, deduplicated: true, job: existing });
        }
      }

      const reqSpec = this._requiredCategoryForJob(jobType);
      const targetProviderType = jobType === 'AI_INFERENCE' ? 'cloudflare_account' : 'docker_host';
      const wantsDistributed =
        jobType !== 'AI_INFERENCE' &&
        (body.distributed === true ||
          (Array.isArray(body.shards) && body.shards.length > 0) ||
          (Array.isArray(body.resolutions) && body.resolutions.length > 0) ||
          (Array.isArray(body.audioFormats) && body.audioFormats.length > 0));

      if (wantsDistributed) {
        const clusterNodes = this._selectDockerClusterNodes();
        if (clusterNodes.length === 0) {
          return json(
            { ok: false, error: `No active Local Docker Hosts available to distribute ${jobType}.` },
            409
          );
        }

        const shards = this._buildDistributedShards(jobType, inputRef, body);
        const jobId = makeId('job');
        const now = Date.now();
        this.sql.exec(
          `INSERT INTO crp_jobs
            (id, idempotency_key, owner_id, job_type, input_ref, output_ref, required_resources_json, assigned_provider_id, execution_status, progress, timeout_ms, created_at, started_at)
           VALUES (?, ?, ?, ?, ?, '', ?, ?, 'running', 0.1, ?, ?, ?)`,
          jobId,
          idempotencyKey,
          actorId,
          jobType,
          inputRef,
          JSON.stringify({ ...reqSpec, distributed: true, shardCount: shards.length }),
          clusterNodes[0].id,
          Number(body.timeoutMs || 120000),
          now,
          now
        );
        this._jobLog(
          jobId,
          'INFO',
          `Scatter-Gather started: ${shards.length} shards across ${clusterNodes.length} Docker host(s)`
        );

        const timeoutSec = Math.min(180, Math.max(5, Math.round(Number(body.timeoutMs || 120000) / 1000)));
        const runShard = async (shard, shardIdx) => {
          const primaryNode = clusterNodes[shardIdx % clusterNodes.length];
          const shardId = makeId('shd');
          const shardJobRef = `${jobId}_${shardIdx}`;
          this.sql.exec(
            `INSERT INTO crp_job_shards
              (id, parent_job_id, shard_index, total_shards, assigned_provider_id, workload_key, label, status, command_json, started_at)
             VALUES (?, ?, ?, ?, ?, ?, ?, 'running', ?, ?)`,
            shardId,
            jobId,
            shardIdx,
            shards.length,
            primaryNode.id,
            shard.workloadKey,
            shard.label,
            JSON.stringify(shard.command),
            Date.now()
          );

          const candidates = [primaryNode, ...clusterNodes.filter((n) => n.id !== primaryNode.id)];
          let lastErr = null;
          for (const node of candidates) {
            const subRef = `${shardJobRef}_${node.id}`;
            const rsv = this._reserveQuota(node.id, reqSpec.category, reqSpec.amount, subRef);
            if (!rsv.ok) {
              lastErr = new Error(rsv.reason);
              continue;
            }
            try {
              const out = await this._fetchDockerAgent(node, '/jobs/execute', 'POST', {
                jobId: subRef,
                workloadKey: shard.workloadKey,
                command: shard.command,
                timeoutSec,
              });
              this._commitReservation(subRef, reqSpec.amount);
              this.sql.exec(
                `UPDATE crp_job_shards
                 SET assigned_provider_id = ?, status = 'completed', result_json = ?, completed_at = ?
                 WHERE id = ?`,
                node.id,
                JSON.stringify(out),
                Date.now(),
                shardId
              );
              return {
                ok: true,
                shardId,
                shardIndex: shardIdx,
                label: shard.label,
                providerId: node.id,
                providerName: node.name,
                output: out,
              };
            } catch (err) {
              this._releaseReservation(subRef);
              lastErr = err;
            }
          }

          this.sql.exec(
            `UPDATE crp_job_shards
             SET status = 'failed', error_text = ?, completed_at = ?
             WHERE id = ?`,
            lastErr?.message || 'All Docker nodes failed shard execution',
            Date.now(),
            shardId
          );
          return {
            ok: false,
            shardId,
            shardIndex: shardIdx,
            label: shard.label,
            error: lastErr?.message || 'Shard failed',
          };
        };

        const shardResults = await Promise.all(shards.map((s, idx) => runShard(s, idx)));
        const succeeded = shardResults.filter((s) => s.ok);
        const failed = shardResults.filter((s) => !s.ok);
        const completedAt = Date.now();
        const status = failed.length === 0 ? 'completed' : succeeded.length > 0 ? 'partial' : 'failed';

        this.sql.exec(
          `UPDATE crp_jobs
           SET execution_status = ?, progress = ?, output_ref = ?, usage_json = ?, result_json = ?, error_info = ?, completed_at = ?
           WHERE id = ?`,
          status,
          succeeded.length / Math.max(1, shards.length),
          `crp://outputs/${jobId}`,
          JSON.stringify({
            category: reqSpec.category,
            amount: succeeded.length * reqSpec.amount,
            unit: 'shards',
            nodesUsed: [...new Set(succeeded.map((s) => s.providerId))].length,
          }),
          JSON.stringify({
            mode: 'scatter_gather',
            totalShards: shards.length,
            succeeded: succeeded.length,
            failed: failed.length,
            shards: shardResults,
          }),
          failed.map((f) => `${f.label}: ${f.error}`).join('; '),
          completedAt,
          jobId
        );
        this._jobLog(
          jobId,
          failed.length === 0 ? 'INFO' : 'WARN',
          `Scatter-Gather finished: ${succeeded.length}/${shards.length} shards completed`
        );
        this._audit(actorId, 'job.distributed', 'job', jobId, status === 'failed' ? 'failed' : 'success', {
          jobType,
          totalShards: shards.length,
          succeeded: succeeded.length,
        });

        const finalJob = this._one(`SELECT * FROM crp_jobs WHERE id = ?`, jobId);
        return json({ ok: failed.length < shards.length, job: finalJob, shards: shardResults }, status === 'failed' ? 422 : 201);
      }

      if (jobType === 'AI_INFERENCE') {
        const eligibleAccounts = body.providerId
          ? this._selectEligibleCloudflareAccounts(reqSpec.category, reqSpec.amount).filter(
              (a) => a.provider_id === String(body.providerId)
            )
          : this._selectEligibleCloudflareAccounts(reqSpec.category, reqSpec.amount);

        if (eligibleAccounts.length === 0 && !this.env.AI) {
          return json(
            {
              ok: false,
              error: 'No active Cloudflare Account with remaining daily Neuron quota available for AI_INFERENCE.',
            },
            429
          );
        }

        const primaryId = eligibleAccounts[0]?.provider_id || 'worker_env_ai';
        const jobId = makeId('job');
        const now = Date.now();
        this.sql.exec(
          `INSERT INTO crp_jobs
            (id, idempotency_key, owner_id, job_type, input_ref, output_ref, required_resources_json, assigned_provider_id, execution_status, progress, timeout_ms, created_at, started_at)
           VALUES (?, ?, ?, ?, ?, '', ?, ?, 'running', 0.2, ?, ?, ?)`,
          jobId,
          idempotencyKey,
          actorId,
          jobType,
          inputRef,
          JSON.stringify(reqSpec),
          primaryId,
          Number(body.timeoutMs || 60000),
          now,
          now
        );

        let lastErr = null;
        for (const acct of eligibleAccounts) {
          const rsv = this._reserveQuota(acct.provider_id, reqSpec.category, reqSpec.amount, jobId);
          if (!rsv.ok) continue;
          try {
            const out = await this._invokeWorkersAiAccount({
              providerId: acct.provider_id,
              modelId: String(body.modelId || '@cf/meta/llama-3.1-8b-instruct-fast'),
              payload: {
                messages: [
                  { role: 'system', content: 'You are CloudeX CRP Free-Tier AI Worker. Be concise.' },
                  { role: 'user', content: inputRef.slice(0, 1800) },
                ],
                max_tokens: 256,
              },
            });
            this._commitReservation(jobId, reqSpec.amount);
            const completedAt = Date.now();
            this.sql.exec(
              `UPDATE crp_jobs
               SET assigned_provider_id = ?, execution_status = 'completed', progress = 1.0, output_ref = ?, usage_json = ?, result_json = ?, completed_at = ?
               WHERE id = ?`,
              acct.provider_id,
              `crp://outputs/${jobId}`,
              JSON.stringify({ category: reqSpec.category, amount: reqSpec.amount, unit: rsv.unit }),
              JSON.stringify({
                text: out.result?.response || String(out.result || ''),
                accountLabel: out.accountLabel,
                cfAccountId: out.cfAccountId,
                unitNote: 'Cloudflare Workers AI Neurons (Federated Independent Account)',
              }),
              completedAt,
              jobId
            );
            this._jobLog(jobId, 'INFO', `Executed on Cloudflare account ${out.accountLabel}`);
            this._audit(actorId, 'job.complete', 'job', jobId, 'success', {
              jobType,
              providerId: acct.provider_id,
            });
            const finalJob = this._one(`SELECT * FROM crp_jobs WHERE id = ?`, jobId);
            return json({ ok: true, job: finalJob }, 201);
          } catch (err) {
            this._releaseReservation(jobId);
            lastErr = err;
          }
        }

        if (this.env.AI) {
          try {
            const aiRes = await this.env.AI.run('@cf/meta/llama-3.1-8b-instruct-fast', {
              messages: [
                { role: 'system', content: 'You are CloudeX CRP Free-Tier AI Worker. Be concise.' },
                { role: 'user', content: inputRef.slice(0, 1800) },
              ],
              max_tokens: 256,
            });
            const completedAt = Date.now();
            this.sql.exec(
              `UPDATE crp_jobs
               SET assigned_provider_id = 'worker_env_ai', execution_status = 'completed', progress = 1.0, output_ref = ?, usage_json = ?, result_json = ?, completed_at = ?
               WHERE id = ?`,
              `crp://outputs/${jobId}`,
              JSON.stringify({ category: reqSpec.category, amount: reqSpec.amount, unit: 'neurons' }),
              JSON.stringify({ text: aiRes?.response || String(aiRes || ''), unitNote: 'Worker host binding fallback' }),
              completedAt,
              jobId
            );
            const finalJob = this._one(`SELECT * FROM crp_jobs WHERE id = ?`, jobId);
            return json({ ok: true, job: finalJob }, 201);
          } catch (fallbackErr) {
            lastErr = fallbackErr;
          }
        }

        this.sql.exec(
          `UPDATE crp_jobs SET execution_status = 'failed', error_info = ?, completed_at = ? WHERE id = ?`,
          lastErr?.message || 'All Cloudflare accounts exhausted or failed',
          Date.now(),
          jobId
        );
        const failedJob = this._one(`SELECT * FROM crp_jobs WHERE id = ?`, jobId);
        return json({ ok: false, error: lastErr?.message || 'AI_INFERENCE failed', job: failedJob }, 422);
      }

      let provider = null;
      if (body.providerId) {
        provider = this._one(
          `SELECT * FROM crp_providers WHERE id = ? AND enabled = 1`,
          String(body.providerId)
        );
      } else {
        provider = this._selectDockerClusterNodes()[0] || null;
      }

      if (!provider) {
        return json(
          {
            ok: false,
            error: `No active Local Docker Host available for ${jobType}.`,
          },
          409
        );
      }

      const jobId = makeId('job');
      const now = Date.now();
      const reserve = this._reserveQuota(provider.id, reqSpec.category, reqSpec.amount, jobId);
      if (!reserve.ok) {
        this._audit(actorId, 'job.submit', 'provider', provider.id, 'denied', {
          jobType,
          reason: reserve.reason,
        });
        return json({ ok: false, error: reserve.reason }, 429);
      }

      this.sql.exec(
        `INSERT INTO crp_jobs
          (id, idempotency_key, owner_id, job_type, input_ref, output_ref, required_resources_json, assigned_provider_id, execution_status, progress, timeout_ms, created_at, started_at)
         VALUES (?, ?, ?, ?, ?, '', ?, ?, 'running', 0.15, ?, ?, ?)`,
        jobId,
        idempotencyKey,
        actorId,
        jobType,
        inputRef,
        JSON.stringify(reqSpec),
        provider.id,
        Number(body.timeoutMs || 60000),
        now,
        now
      );
      this._jobLog(jobId, 'INFO', `Quota reserved (${reqSpec.amount} ${reserve.unit}) on ${provider.name}`);

      // Execute synchronously/asynchronously via real adapter
      try {
        let resultData = {};
        let actualUsage = reqSpec.amount;

        if (provider.provider_type !== 'docker_host') {
          throw new Error('Selected provider is not a Local Docker Host');
        }
        const workloadKey = this._workloadKeyForJob(jobType);
        const cmd = Array.isArray(body.command) && body.command.length > 0
          ? body.command
          : workloadKey === 'python'
            ? ['python3', '-c', `print("CRP OK:", ${JSON.stringify(inputRef.slice(0, 120))})`]
            : ['sh', '-c', 'echo "CRP Docker container ready"'];
        const dockerOut = await this._fetchDockerAgent(provider, '/jobs/execute', 'POST', {
          jobId,
          workloadKey,
          command: cmd,
          timeoutSec: Math.min(120, Math.max(5, Math.round(Number(body.timeoutMs || 60000) / 1000))),
        });
        resultData = dockerOut;

        const completedAt = Date.now();
        this._commitReservation(jobId, actualUsage);
        this.sql.exec(
          `UPDATE crp_jobs
           SET execution_status = 'completed', progress = 1.0, output_ref = ?, usage_json = ?, result_json = ?, completed_at = ?
           WHERE id = ?`,
          `crp://outputs/${jobId}`,
          JSON.stringify({ category: reqSpec.category, amount: actualUsage, unit: reserve.unit }),
          JSON.stringify(resultData),
          completedAt,
          jobId
        );
        this._jobLog(jobId, 'INFO', `Job completed & quota committed`);
        this._audit(actorId, 'job.complete', 'job', jobId, 'success', { jobType, providerId: provider.id });

        const finalJob = this._one(`SELECT * FROM crp_jobs WHERE id = ?`, jobId);
        return json({ ok: true, job: finalJob }, 201);
      } catch (err) {
        this._releaseReservation(jobId);
        const completedAt = Date.now();
        this.sql.exec(
          `UPDATE crp_jobs
           SET execution_status = 'failed', error_info = ?, completed_at = ?
           WHERE id = ?`,
          err?.message || String(err),
          completedAt,
          jobId
        );
        this._jobLog(jobId, 'ERROR', `Job failed (quota released): ${err?.message || err}`);
        this._audit(actorId, 'job.fail', 'job', jobId, 'failed', { error: err?.message || String(err) });
        const failedJob = this._one(`SELECT * FROM crp_jobs WHERE id = ?`, jobId);
        return json({ ok: false, error: err?.message || String(err), job: failedJob }, 422);
      }
    }

    if (request.method === 'GET' && path === '/jobs') {
      const jobs = this._all(`
        SELECT j.*, p.name AS provider_name
        FROM crp_jobs j
        LEFT JOIN crp_providers p ON p.id = j.assigned_provider_id
        ORDER BY j.created_at DESC
        LIMIT 80
      `);
      return json({ ok: true, jobs });
    }

    const jobShardsMatch = path.match(/^\/jobs\/([^/]+)\/shards$/);
    if (request.method === 'GET' && jobShardsMatch) {
      const shards = this._all(
        `SELECT s.*, p.name AS provider_name
         FROM crp_job_shards s
         LEFT JOIN crp_providers p ON p.id = s.assigned_provider_id
         WHERE s.parent_job_id = ?
         ORDER BY s.shard_index ASC`,
        jobShardsMatch[1]
      );
      return json({ ok: true, shards });
    }

    const jobDetailMatch = path.match(/^\/jobs\/([^/]+)$/);
    if (request.method === 'GET' && jobDetailMatch) {
      const job = this._one(`SELECT * FROM crp_jobs WHERE id = ?`, jobDetailMatch[1]);
      if (!job) return json({ ok: false, error: 'Job not found' }, 404);
      const logs = this._all(`SELECT * FROM crp_job_logs WHERE job_id = ? ORDER BY created_at ASC`, job.id);
      const shards = this._all(
        `SELECT * FROM crp_job_shards WHERE parent_job_id = ? ORDER BY shard_index ASC`,
        job.id
      );
      return json({ ok: true, job, logs, shards });
    }

    const jobCancelMatch = path.match(/^\/jobs\/([^/]+)\/cancel$/);
    if (request.method === 'POST' && jobCancelMatch) {
      const jid = jobCancelMatch[1];
      const job = this._one(`SELECT * FROM crp_jobs WHERE id = ?`, jid);
      if (!job) return json({ ok: false, error: 'Job not found' }, 404);
      if (['completed', 'failed', 'cancelled'].includes(job.execution_status)) {
        return json({ ok: false, error: `Job already ${job.execution_status}` }, 409);
      }
      this._releaseReservation(jid);
      this.sql.exec(
        `UPDATE crp_jobs SET execution_status = 'cancelled', completed_at = ? WHERE id = ?`,
        Date.now(),
        jid
      );
      this._jobLog(jid, 'WARN', `Cancelled by ${actorId}; reserved quota released`);
      this._audit(actorId, 'job.cancel', 'job', jid, 'success');
      return json({ ok: true, jobId: jid, executionStatus: 'cancelled' });
    }

    if (request.method === 'GET' && path === '/audit-logs') {
      const logs = this._all(`SELECT * FROM crp_audit_logs ORDER BY created_at DESC LIMIT 80`);
      return json({ ok: true, logs });
    }

    if (request.method === 'GET' && path === '/containers/cloudflare/policy') {
      return json({ ok: true, policy: CLOUDFLARE_CONTAINERS_POLICY });
    }

    return json({ ok: false, error: `Unknown CRP route: ${path}` }, 404);
  }
}
