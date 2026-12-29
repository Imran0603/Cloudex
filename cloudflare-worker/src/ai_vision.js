// CloudeX AI Vision Router & OCR / Multimodal Intelligence Engine
// Integrates Cloudflare Workers AI Vision models with CRP Fixed Quota reservation,
// deduplication cache, rate limiting, and Free-First safeguards.

const DEFAULT_VISION_MODELS = [
  {
    model_id: '@cf/meta/llama-3.2-11b-vision-instruct',
    display_name: 'Llama 3.2 11B Vision Instruct',
    task: 'Image-to-Text',
    supports_multi_image: 0,
    max_images: 1,
    free_tier_eligible: 1,
    verified: 1,
    schema_kind: 'cf_prompt_bytes',
  },
  {
    model_id: '@cf/meta/llama-4-scout-17b-16e-instruct',
    display_name: 'Llama 4 Scout 17B Multimodal',
    task: 'Image-to-Text',
    supports_multi_image: 1,
    max_images: 4,
    free_tier_eligible: 1,
    verified: 1,
    schema_kind: 'cf_messages_data_uri',
  },
  {
    model_id: '@cf/llava-hf/llava-1.5-7b-hf',
    display_name: 'LLaVA 1.5 7B Vision',
    task: 'Image-to-Text',
    supports_multi_image: 0,
    max_images: 1,
    free_tier_eligible: 1,
    verified: 1,
    schema_kind: 'cf_prompt_bytes',
  },
  {
    model_id: '@cf/unum/uform-gen2-qwen-500m',
    display_name: 'UForm Gen2 Qwen 500M Fast',
    task: 'Image-to-Text',
    supports_multi_image: 0,
    max_images: 1,
    free_tier_eligible: 1,
    verified: 1,
    schema_kind: 'cf_prompt_bytes',
  },
];

const ALLOWED_MIME_TYPES = new Set([
  'image/jpeg',
  'image/jpg',
  'image/png',
  'image/webp',
  'image/gif',
  'image/heic',
  'image/heif',
]);

const PROFILE_CONFIG = {
  FAST: { maxDim: 768, neuronsPerImage: 140, maxTokens: 320 },
  BALANCED: { maxDim: 1280, neuronsPerImage: 240, maxTokens: 640 },
  HIGH_DETAIL: { maxDim: 2048, neuronsPerImage: 420, maxTokens: 1024 },
};

function makeVisionId(prefix) {
  const rnd = crypto.getRandomValues(new Uint8Array(6));
  const hex = Array.from(rnd, (b) => b.toString(16).padStart(2, '0')).join('');
  return `${prefix}_${Date.now()}_${hex}`;
}

function jsonRes(data, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

async function sha256Hex(str) {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(str));
  return Array.from(new Uint8Array(digest), (b) => b.toString(16).padStart(2, '0')).join('');
}

function base64ToUint8Array(b64) {
  const clean = String(b64 || '').replace(/^data:[^;]+;base64,/, '').trim();
  const bin = atob(clean);
  const bytes = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
  return bytes;
}

function utcDayStartMs() {
  const now = new Date();
  return Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate());
}

export function initAiVisionSchema(sql) {
  sql.exec(`
    CREATE TABLE IF NOT EXISTS ai_vision_settings (
      owner_id TEXT PRIMARY KEY,
      selected_model TEXT NOT NULL DEFAULT '@cf/meta/llama-3.2-11b-vision-instruct',
      default_profile TEXT NOT NULL DEFAULT 'BALANCED',
      max_upload_bytes INTEGER NOT NULL DEFAULT 6291456,
      max_dimension_px INTEGER NOT NULL DEFAULT 2048,
      daily_neuron_limit INTEGER NOT NULL DEFAULT 10000,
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
      schema_kind TEXT NOT NULL DEFAULT 'cf_prompt_bytes',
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
      mode TEXT NOT NULL,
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
      status TEXT NOT NULL DEFAULT 'completed',
      error_info TEXT NOT NULL DEFAULT '',
      result_text TEXT NOT NULL DEFAULT '',
      structured_json TEXT NOT NULL DEFAULT '{}',
      created_at INTEGER NOT NULL
    );

    CREATE TABLE IF NOT EXISTS ai_vision_queue (
      id TEXT PRIMARY KEY,
      owner_id TEXT NOT NULL,
      mode TEXT NOT NULL,
      prompt TEXT NOT NULL,
      profile TEXT NOT NULL,
      payload_meta_json TEXT NOT NULL DEFAULT '{}',
      status TEXT NOT NULL DEFAULT 'queued',
      reason TEXT NOT NULL DEFAULT '',
      created_at INTEGER NOT NULL
    );

    CREATE TABLE IF NOT EXISTS ai_vision_rate_limits (
      owner_id TEXT PRIMARY KEY,
      window_start_ms INTEGER NOT NULL,
      request_count INTEGER NOT NULL DEFAULT 0
    );
  `);

  const now = Date.now();
  for (const m of DEFAULT_VISION_MODELS) {
    sql.exec(
      `INSERT INTO ai_vision_models_cache
        (model_id, display_name, task, supports_multi_image, max_images, free_tier_eligible, verified, schema_kind, updated_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
       ON CONFLICT(model_id) DO UPDATE SET
        display_name = excluded.display_name,
        supports_multi_image = excluded.supports_multi_image,
        max_images = excluded.max_images,
        schema_kind = excluded.schema_kind,
        updated_at = excluded.updated_at`,
      m.model_id,
      m.display_name,
      m.task,
      m.supports_multi_image,
      m.max_images,
      m.free_tier_eligible,
      m.verified,
      m.schema_kind,
      now
    );
  }
}

export class AiVisionEngine {
  constructor(coordinator) {
    this.do = coordinator;
    this.sql = coordinator.sql;
    this.env = coordinator.env;
  }

  _getSettings(ownerId) {
    let row = this.do._one(`SELECT * FROM ai_vision_settings WHERE owner_id = ?`, ownerId);
    if (!row) {
      const now = Date.now();
      this.sql.exec(
        `INSERT INTO ai_vision_settings (owner_id, updated_at) VALUES (?, ?)`,
        ownerId,
        now
      );
      row = this.do._one(`SELECT * FROM ai_vision_settings WHERE owner_id = ?`, ownerId);
    }
    return row;
  }

  _getDailyNeuronsConsumed(ownerId) {
    const dayStart = utcDayStartMs();
    const row = this.do._one(
      `SELECT COALESCE(SUM(neurons_consumed), 0) AS total
       FROM ai_vision_history
       WHERE owner_id = ? AND status = 'completed' AND created_at >= ?`,
      ownerId,
      dayStart
    );
    return Number(row?.total || 0);
  }

  _checkRateLimit(ownerId) {
    const now = Date.now();
    const row = this.do._one(`SELECT * FROM ai_vision_rate_limits WHERE owner_id = ?`, ownerId);
    if (!row || now - row.window_start_ms > 60_000) {
      this.sql.exec(
        `INSERT INTO ai_vision_rate_limits (owner_id, window_start_ms, request_count)
         VALUES (?, ?, 1)
         ON CONFLICT(owner_id) DO UPDATE SET window_start_ms = excluded.window_start_ms, request_count = 1`,
        ownerId,
        now
      );
      return true;
    }
    if (row.request_count >= 25) return false;
    this.sql.exec(
      `UPDATE ai_vision_rate_limits SET request_count = request_count + 1 WHERE owner_id = ?`,
      ownerId
    );
    return true;
  }

  async _discoverModelsDynamic() {
    // Check if an enabled CRP Cloudflare account exists to query live Cloudflare Vision catalog
    const accounts = this.do._all(`SELECT * FROM crp_accounts WHERE account_status = 'active' LIMIT 1`);
    if (accounts.length > 0) {
      const acc = accounts[0];
      const cred = this.do._one(`SELECT * FROM crp_credentials WHERE provider_id = ?`, acc.provider_id);
      if (cred && this.do._decryptCredential) {
        try {
          const token = await this.do._decryptCredential(cred);
          const res = await fetch(
            `https://api.cloudflare.com/client/v4/accounts/${encodeURIComponent(acc.cf_account_id)}/ai/models/search?task=Image-to-Text`,
            { headers: { Authorization: `Bearer ${token}` } }
          );
          if (res.ok) {
            const payload = await res.json().catch(() => ({}));
            const list = Array.isArray(payload.result) ? payload.result : [];
            const now = Date.now();
            for (const m of list) {
              const id = String(m.name || '').trim();
              if (!id) continue;
              const isMulti = id.includes('llama-4-scout') ? 1 : 0;
              this.sql.exec(
                `INSERT INTO ai_vision_models_cache
                  (model_id, display_name, task, supports_multi_image, max_images, free_tier_eligible, verified, schema_kind, updated_at)
                 VALUES (?, ?, 'Image-to-Text', ?, ?, 1, 1, ?, ?)
                 ON CONFLICT(model_id) DO UPDATE SET updated_at = excluded.updated_at, verified = 1`,
                id,
                String(m.name || id).split('/').pop(),
                isMulti,
                isMulti ? 4 : 1,
                isMulti ? 'cf_messages_data_uri' : 'cf_prompt_bytes',
                now
              );
            }
          }
        } catch (_) {}
      }
    }
    return this.do._all(`SELECT * FROM ai_vision_models_cache WHERE verified = 1 ORDER BY supports_multi_image DESC, model_id ASC`);
  }

  async _runAiModel({ modelId, payload, accountProviderId = null }) {
    if (accountProviderId && this.do._invokeWorkersAiAccount) {
      const res = await this.do._invokeWorkersAiAccount({
        providerId: accountProviderId,
        modelId,
        payload,
      });
      return res.result;
    }
    if (!this.env.AI) {
      throw new Error('Workers AI binding (env.AI) is not enabled and no active CRP Cloudflare account was selected');
    }
    try {
      return await this.env.AI.run(modelId, payload);
    } catch (err) {
      const msg = String(err?.message || err || '');
      if (msg.toLowerCase().includes('agree') && modelId.includes('llama-3.2-11b-vision')) {
        await this.env.AI.run(modelId, { prompt: 'agree' });
        return await this.env.AI.run(modelId, payload);
      }
      throw err;
    }
  }

  async _invokeSingleVisionModel({ modelId, schemaKind, prompt, imageObj, maxTokens, accountProviderId = null }) {
    const bytes = base64ToUint8Array(imageObj.base64);

    if (schemaKind === 'cf_messages_data_uri') {
      const dataUri = `data:${imageObj.mimeType};base64,${imageObj.base64.replace(/^data:[^;]+;base64,/, '')}`;
      const res = await this._runAiModel({
        modelId,
        accountProviderId,
        payload: {
          messages: [
            {
              role: 'user',
              content: [
                { type: 'text', text: prompt },
                { type: 'image_url', image_url: { url: dataUri } },
              ],
            },
          ],
          max_tokens: maxTokens,
        },
      });
      return res?.response || res?.description || res?.choices?.[0]?.message?.content || JSON.stringify(res);
    }

    const input = {
      prompt,
      image: Array.from(bytes),
      max_tokens: maxTokens,
    };

    const res = await this._runAiModel({
      modelId,
      accountProviderId,
      payload: input,
    });
    return res?.description || res?.response || JSON.stringify(res);
  }

  async _invokeVisionPipeline({ modelRow, fallbackModels, prompt, images, profileCfg, mode, accountProviderId = null }) {
    const candidates = [modelRow, ...fallbackModels.filter((m) => m.model_id !== modelRow.model_id)];
    let lastError = null;

    for (const candidate of candidates) {
      try {
        // Multi-image native support (e.g. Llama 4 Scout)
        if (images.length > 1 && candidate.schema_kind === 'cf_messages_data_uri') {
          const content = [{ type: 'text', text: prompt }];
          for (const img of images) {
            content.push({
              type: 'image_url',
              image_url: {
                url: `data:${img.mimeType};base64,${img.base64.replace(/^data:[^;]+;base64,/, '')}`,
              },
            });
          }
          const res = await this._runAiModel({
            modelId: candidate.model_id,
            accountProviderId,
            payload: {
              messages: [{ role: 'user', content }],
              max_tokens: profileCfg.maxTokens,
            },
          });
          const text = res?.response || res?.description || res?.choices?.[0]?.message?.content || JSON.stringify(res);
          return { text, usedModelId: candidate.model_id };
        }

        // Sequential analysis + synthesis for multi-image on single-image vision models
        if (images.length > 1) {
          const perImageNotes = [];
          for (let i = 0; i < images.length; i++) {
            const singlePrompt =
              mode === 'compare'
                ? `Analyze Image ${i + 1} accurately in detail (objects, text, numbers, layout, defects) to prepare for comparing with another image. User focus: ${prompt}`
                : `Extract all relevant details from Image ${i + 1} to help answer: ${prompt}`;
            const part = await this._invokeSingleVisionModel({
              modelId: candidate.model_id,
              schemaKind: candidate.schema_kind,
              prompt: singlePrompt,
              imageObj: images[i],
              maxTokens: Math.min(512, profileCfg.maxTokens),
              accountProviderId,
            });
            perImageNotes.push(`[Image ${i + 1}]: ${part}`);
          }

          if (accountProviderId || this.env.AI) {
            const synthPrompt =
              `${mode === 'compare' ? 'Compare and contrast these images thoroughly based on their extracted visual details.' : 'Synthesize one cohesive answer across all images.'}\n\n` +
              `User Question: ${prompt}\n\n${perImageNotes.join('\n\n')}`;
            const synth = await this._runAiModel({
              modelId: '@cf/meta/llama-3.1-8b-instruct-fast',
              accountProviderId,
              payload: {
                messages: [
                  { role: 'system', content: 'You are CloudeX Multimodal Vision Assistant. Be precise, clear, and factual.' },
                  { role: 'user', content: synthPrompt.slice(0, 6000) },
                ],
                max_tokens: profileCfg.maxTokens,
              },
            });
            return {
              text: synth?.response || perImageNotes.join('\n\n'),
              usedModelId: candidate.model_id,
            };
          }
          return { text: perImageNotes.join('\n\n'), usedModelId: candidate.model_id };
        }

        // Single image path
        const text = await this._invokeSingleVisionModel({
          modelId: candidate.model_id,
          schemaKind: candidate.schema_kind,
          prompt,
          imageObj: images[0],
          maxTokens: profileCfg.maxTokens,
          accountProviderId,
        });
        return { text, usedModelId: candidate.model_id };
      } catch (err) {
        lastError = err;
        if (err?.quotaExhausted) break;
      }
    }
    throw lastError || new Error('All verified Cloudflare Workers AI vision models failed');
  }

  _validateImages(images, settings) {
    if (!Array.isArray(images) || images.length === 0) {
      return 'At least one image attachment is required.';
    }
    if (images.length > 4) {
      return 'Maximum 4 images per Vision request.';
    }
    for (let i = 0; i < images.length; i++) {
      const img = images[i];
      if (!img || typeof img.base64 !== 'string' || img.base64.trim().length < 16) {
        return `Image ${i + 1} is empty or corrupted.`;
      }
      const mime = String(img.mimeType || 'image/jpeg').toLowerCase();
      if (!ALLOWED_MIME_TYPES.has(mime)) {
        return `Unsupported MIME type on image ${i + 1}: ${mime}`;
      }
      const estBytes = Math.floor((img.base64.length * 3) / 4);
      if (estBytes > settings.max_upload_bytes) {
        return `Image ${i + 1} exceeds configured max upload limit (${Math.round(settings.max_upload_bytes / 1048576)} MB).`;
      }
    }
    return null;
  }

  async _handleVisionInference({ request, ownerId, mode }) {
    const t0 = Date.now();
    if (!this._checkRateLimit(ownerId)) {
      return jsonRes({ ok: false, error: 'Rate limit exceeded (max 25 Vision requests/minute).' }, 429);
    }

    const settings = this._getSettings(ownerId);
    const body = await request.json().catch(() => ({}));
    const images = Array.isArray(body.images) ? body.images : [];
    const validationErr = this._validateImages(images, settings);
    if (validationErr) {
      return jsonRes({ ok: false, error: validationErr }, 400);
    }

    const profile = String(body.profile || settings.default_profile || 'BALANCED').toUpperCase();
    const profileCfg = PROFILE_CONFIG[profile] || PROFILE_CONFIG.BALANCED;
    const rawPrompt = String(body.prompt || '').trim();
    const effectivePrompt =
      mode === 'ocr'
        ? `Extract ALL visible text cleanly (English, Bahasa Melayu, numbers, tables, mathematical formulas, and handwriting if present). Preserve structure.\n${rawPrompt ? `Additional instruction: ${rawPrompt}\n` : ''}Return valid JSON with keys: {"ocrText": "...", "languageDetected": "...", "hasMath": boolean, "hasTables": boolean, "tablesMarkdown": "...", "equations": ["..."], "explanation": "..."}.`
        : mode === 'compare'
          ? (rawPrompt || 'Compare these images in detail: highlight similarities, differences, key elements, and discrepancies.')
          : (rawPrompt || 'Describe and explain everything shown in this image accurately, including any text, diagrams, circuits, or formulas.');

    const models = await this._discoverModelsDynamic();
    const requestedModel = String(body.modelId || settings.selected_model || '').trim();
    const modelRow =
      models.find((m) => m.model_id === requestedModel) ||
      models[0] ||
      DEFAULT_VISION_MODELS[0];

    const imageHashes = [];
    const dims = [];
    for (const img of images) {
      const h = img.sha256 ? String(img.sha256) : await sha256Hex(img.base64.slice(0, 4096));
      imageHashes.push(h);
      dims.push({ width: img.width || 0, height: img.height || 0, mimeType: img.mimeType || 'image/jpeg' });
    }

    const cacheKey = await sha256Hex(`${mode}|${modelRow.model_id}|${profile}|${effectivePrompt}|${imageHashes.join(',')}`);
    const estNeurons = profileCfg.neuronsPerImage * images.length;

    // 1. Safe Analysis Cache Check
    const cachedRow = this.do._one(`SELECT * FROM ai_vision_cache WHERE cache_key = ?`, cacheKey);
    if (cachedRow && body.bypassCache !== true) {
      const now = Date.now();
      this.sql.exec(
        `UPDATE ai_vision_cache SET hit_count = hit_count + 1, last_hit_at = ? WHERE cache_key = ?`,
        now,
        cacheKey
      );
      const parsed = JSON.parse(cachedRow.response_json);
      const histId = makeVisionId('vis');
      this.sql.exec(
        `INSERT INTO ai_vision_history
          (id, owner_id, mode, prompt, provider, model_id, profile, image_count, image_dimensions_json, input_tokens_est, output_tokens_est, neurons_estimated, neurons_consumed, processing_ms, cached, status, result_text, structured_json, created_at)
         VALUES (?, ?, ?, ?, 'cloudflare_workers_ai', ?, ?, ?, ?, 0, 0, ?, 0, ?, 1, 'completed', ?, ?, ?)`,
        histId,
        ownerId,
        mode,
        rawPrompt || mode.toUpperCase(),
        cachedRow.model_id,
        profile,
        images.length,
        JSON.stringify(dims),
        estNeurons,
        Date.now() - t0,
        parsed.text || '',
        JSON.stringify(parsed.structured || {}),
        now
      );
      return jsonRes({
        ok: true,
        id: histId,
        cached: true,
        provider: 'cloudflare_workers_ai',
        modelId: cachedRow.model_id,
        profile,
        estimatedNeurons: estNeurons,
        neuronsConsumed: 0,
        cacheNote: 'Served from verified analysis cache; image validation & hashing still executed.',
        processingMs: Date.now() - t0,
        resultText: parsed.text || '',
        structured: parsed.structured || {},
      });
    }

    // 2. Federated Multi-Account Quota Check & Free-First Guardrail
    const cluster = this.do._getClusterSummary ? this.do._getClusterSummary() : null;
    const cfPool = cluster?.cloudflarePool || { activeAccounts: 0, totalDailyNeuronsLimit: 10000, totalDailyNeuronsUsed: 0 };
    const dailyUsed = this._getDailyNeuronsConsumed(ownerId);
    const effectiveDailyCap = cfPool.activeAccounts > 0
      ? Math.max(settings.daily_neuron_limit, cfPool.totalDailyNeuronsLimit)
      : settings.daily_neuron_limit;
    const currentPoolUsed = cfPool.activeAccounts > 0 ? cfPool.totalDailyNeuronsUsed : dailyUsed;

    if (currentPoolUsed + estNeurons > effectiveDailyCap) {
      // Optional authorized fallback ONLY if consent & endpoint explicitly configured
      if (settings.fallback_enabled && settings.fallback_consent && settings.fallback_endpoint) {
        try {
          const fbRes = await fetch(settings.fallback_endpoint, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ mode, prompt: effectivePrompt, images, profile }),
          });
          if (fbRes.ok) {
            const fbJson = await fbRes.json();
            const text = String(fbJson.resultText || fbJson.response || '');
            const histId = makeVisionId('vis');
            this.sql.exec(
              `INSERT INTO ai_vision_history
                (id, owner_id, mode, prompt, provider, model_id, profile, image_count, image_dimensions_json, neurons_estimated, neurons_consumed, processing_ms, cached, status, result_text, created_at)
               VALUES (?, ?, ?, ?, 'authorized_fallback', 'external_fallback', ?, ?, ?, ?, 0, ?, 0, 'completed', ?, ?)`,
              histId,
              ownerId,
              mode,
              rawPrompt || mode.toUpperCase(),
              profile,
              images.length,
              JSON.stringify(dims),
              estNeurons,
              Date.now() - t0,
              text,
              Date.now()
            );
            return jsonRes({
              ok: true,
              id: histId,
              provider: 'authorized_fallback',
              modelId: 'external_fallback',
              profile,
              resultText: text,
              processingMs: Date.now() - t0,
            });
          }
        } catch (_) {}
      }

      // Queue cleanly instead of exceeding Free-First Neuron limit
      const qId = makeVisionId('vq');
      this.sql.exec(
        `INSERT INTO ai_vision_queue (id, owner_id, mode, prompt, profile, payload_meta_json, status, reason, created_at)
         VALUES (?, ?, ?, ?, ?, ?, 'queued', ?, ?)`,
        qId,
        ownerId,
        mode,
        rawPrompt || mode.toUpperCase(),
        profile,
        JSON.stringify({ imageCount: images.length, dims }),
        `Daily free Neuron quota reached (${currentPoolUsed}/${effectiveDailyCap})`,
        Date.now()
      );
      return jsonRes(
        {
          ok: false,
          queued: true,
          queueId: qId,
          dailyUsed: currentPoolUsed,
          dailyLimit: effectiveDailyCap,
          error: `Daily free Neuron limit reached (${currentPoolUsed}/${effectiveDailyCap}). Request safely queued until reset at 00:00 UTC.`,
        },
        429
      );
    }

    // 3. Select Eligible CRP Cloudflare Accounts (Quota-Aware + Weight-Sorted across up to 10 accounts)
    const eligibleAccounts = this.do._selectEligibleCloudflareAccounts
      ? this.do._selectEligibleCloudflareAccounts('ai_inference', estNeurons)
      : [];
    const crpJobId = makeVisionId('vjob');

    if (cfPool.activeAccounts > 0 && eligibleAccounts.length === 0) {
      const qId = makeVisionId('vq');
      const reason = `All ${cfPool.activeAccounts} bound Cloudflare account(s) have reached their daily free Neuron quota.`;
      this.sql.exec(
        `INSERT INTO ai_vision_queue (id, owner_id, mode, prompt, profile, payload_meta_json, status, reason, created_at)
         VALUES (?, ?, ?, ?, ?, ?, 'queued', ?, ?)`,
        qId,
        ownerId,
        mode,
        rawPrompt || mode.toUpperCase(),
        profile,
        JSON.stringify({ imageCount: images.length }),
        reason,
        Date.now()
      );
      return jsonRes({ ok: false, queued: true, queueId: qId, error: reason }, 429);
    }

    // 4. Execute Cloudflare Workers AI Vision across eligible accounts (failover if an account rejects/429s)
    const histId = makeVisionId('vis');
    let out = null;
    let usedAccountLabel = 'worker_env_ai';
    let lastErr = null;

    if (eligibleAccounts.length > 0) {
      for (const acct of eligibleAccounts) {
        const subJobId = `${crpJobId}_${acct.provider_id}`;
        const rsv = this.do._reserveQuota(acct.provider_id, 'ai_inference', estNeurons, subJobId);
        if (!rsv.ok) continue;
        try {
          out = await this._invokeVisionPipeline({
            modelRow,
            fallbackModels: models,
            prompt: effectivePrompt,
            images,
            profileCfg,
            mode,
            accountProviderId: acct.provider_id,
          });
          this.do._commitReservation(subJobId, estNeurons);
          usedAccountLabel = acct.account_label || acct.provider_name;
          break;
        } catch (err) {
          this.do._releaseReservation(subJobId);
          lastErr = err;
        }
      }
    } else if (this.env.AI) {
      try {
        out = await this._invokeVisionPipeline({
          modelRow,
          fallbackModels: models,
          prompt: effectivePrompt,
          images,
          profileCfg,
          mode,
          accountProviderId: null,
        });
      } catch (err) {
        lastErr = err;
      }
    }

    if (!out) {
      const errMsg = lastErr?.message || 'All Cloudflare Workers AI accounts/bindings failed or are exhausted';
      this.sql.exec(
        `INSERT INTO ai_vision_history
          (id, owner_id, mode, prompt, provider, model_id, profile, image_count, image_dimensions_json, neurons_estimated, neurons_consumed, processing_ms, cached, status, error_info, created_at)
         VALUES (?, ?, ?, ?, 'cloudflare_workers_ai', ?, ?, ?, ?, ?, 0, ?, 0, 'failed', ?, ?)`,
        histId,
        ownerId,
        mode,
        rawPrompt || mode.toUpperCase(),
        modelRow.model_id,
        profile,
        images.length,
        JSON.stringify(dims),
        estNeurons,
        Date.now() - t0,
        errMsg,
        Date.now()
      );
      this.do._audit(ownerId, `ai.vision.${mode}`, 'vision_history', histId, 'failed', { error: errMsg });
      return jsonRes({ ok: false, id: histId, error: errMsg }, 422);
    }

    try {
      const elapsed = Date.now() - t0;
      const inTokens = Math.ceil(effectivePrompt.length / 4) + images.length * 256;
      const outTokens = Math.ceil((out.text || '').length / 4);
      const actualNeurons = estNeurons;

      let structured = {};
      let finalText = String(out.text || '').trim();
      if (mode === 'ocr') {
        try {
          const match = finalText.match(/\{[\s\S]*\}/);
          if (match) {
            structured = JSON.parse(match[0]);
            if (structured.ocrText) finalText = String(structured.ocrText);
          }
        } catch (_) {
          structured = { ocrText: finalText, languageDetected: 'auto', hasMath: false, hasTables: false };
        }
        if (!structured.ocrText) {
          structured = { ocrText: finalText, languageDetected: 'auto', ...structured };
        }
      }

      const now = Date.now();
      this.sql.exec(
        `INSERT INTO ai_vision_history
          (id, owner_id, mode, prompt, provider, model_id, profile, image_count, image_dimensions_json, input_tokens_est, output_tokens_est, neurons_estimated, neurons_consumed, processing_ms, cached, status, result_text, structured_json, created_at)
         VALUES (?, ?, ?, ?, 'cloudflare_workers_ai', ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, 'completed', ?, ?, ?)`,
        histId,
        ownerId,
        mode,
        rawPrompt || mode.toUpperCase(),
        out.usedModelId,
        profile,
        images.length,
        JSON.stringify(dims),
        inTokens,
        outTokens,
        estNeurons,
        actualNeurons,
        elapsed,
        finalText,
        JSON.stringify(structured),
        now
      );

      this.sql.exec(
        `INSERT INTO ai_vision_cache (cache_key, model_id, profile, mode, response_json, neurons_saved, hit_count, created_at, last_hit_at)
         VALUES (?, ?, ?, ?, ?, ?, 0, ?, ?)
         ON CONFLICT(cache_key) DO UPDATE SET response_json = excluded.response_json, last_hit_at = excluded.last_hit_at`,
        cacheKey,
        out.usedModelId,
        profile,
        mode,
        JSON.stringify({ text: finalText, structured }),
        actualNeurons,
        now,
        now
      );

      this.do._audit(ownerId, `ai.vision.${mode}`, 'vision_history', histId, 'success', {
        modelId: out.usedModelId,
        neurons: actualNeurons,
        imageCount: images.length,
        routedAccount: usedAccountLabel,
      });

      return jsonRes({
        ok: true,
        id: histId,
        cached: false,
        provider: 'cloudflare_workers_ai',
        routedAccount: usedAccountLabel,
        modelId: out.usedModelId,
        profile,
        inputTokensEst: inTokens,
        outputTokensEst: outTokens,
        estimatedNeurons: estNeurons,
        neuronsConsumed: actualNeurons,
        processingMs: elapsed,
        resultText: finalText,
        structured,
      });
    } catch (err) {
      const errMsg = err?.message || String(err);
      this.do._audit(ownerId, `ai.vision.${mode}`, 'vision_history', histId, 'failed', { error: errMsg });
      return jsonRes({ ok: false, id: histId, error: errMsg }, 422);
    }
  }

  async handleRequest(request, path, ownerId) {
    if (request.method === 'POST' && path === '/vision/analyze') {
      return this._handleVisionInference({ request, ownerId, mode: 'analyze' });
    }
    if (request.method === 'POST' && path === '/vision/compare') {
      return this._handleVisionInference({ request, ownerId, mode: 'compare' });
    }
    if (request.method === 'POST' && path === '/vision/ocr') {
      return this._handleVisionInference({ request, ownerId, mode: 'ocr' });
    }

    if (request.method === 'GET' && path === '/vision/models') {
      const models = await this._discoverModelsDynamic();
      return jsonRes({ ok: true, models });
    }

    if (request.method === 'GET' && (path === '/vision/usage' || path === '/vision/status')) {
      const settings = this._getSettings(ownerId);
      const dayStart = utcDayStartMs();
      const dailyNeuronsUsed = this._getDailyNeuronsConsumed(ownerId);
      const statsRow = this.do._one(
        `SELECT
           COUNT(*) AS total_requests,
           SUM(CASE WHEN status = 'completed' THEN 1 ELSE 0 END) AS successful_requests,
           SUM(CASE WHEN status = 'failed' THEN 1 ELSE 0 END) AS failed_requests,
           SUM(CASE WHEN cached = 1 THEN 1 ELSE 0 END) AS cache_hits,
           COALESCE(AVG(CASE WHEN status = 'completed' AND processing_ms > 0 THEN processing_ms END), 0) AS avg_ms,
           COALESCE(SUM(image_count), 0) AS total_images
         FROM ai_vision_history
         WHERE owner_id = ?`,
        ownerId
      );
      const history = this.do._all(
        `SELECT id, mode, prompt, provider, model_id, profile, image_count, image_dimensions_json, neurons_consumed, processing_ms, cached, status, error_info, result_text, created_at
         FROM ai_vision_history
         WHERE owner_id = ?
         ORDER BY created_at DESC
         LIMIT 40`,
        ownerId
      );
      const queued = this.do._all(
        `SELECT * FROM ai_vision_queue WHERE owner_id = ? AND status = 'queued' ORDER BY created_at DESC LIMIT 20`,
        ownerId
      );
      const clusterSummary = this.do._getClusterSummary ? this.do._getClusterSummary() : null;
      const cfPool = clusterSummary?.cloudflarePool || null;
      const poolActive = cfPool && cfPool.activeAccounts > 0;

      return jsonRes({
        ok: true,
        provider: 'cloudflare_workers_ai',
        workerAiAvailable: Boolean(this.env.AI) || Boolean(poolActive),
        freeTierDailyLimit: poolActive ? cfPool.totalDailyNeuronsLimit : 10000,
        utcResetAtMs: dayStart + 86400000,
        dailyNeuronsUsed: poolActive ? cfPool.totalDailyNeuronsUsed : dailyNeuronsUsed,
        clusterPool: cfPool,
        settings: {
          selectedModel: settings.selected_model,
          defaultProfile: settings.default_profile,
          maxUploadBytes: settings.max_upload_bytes,
          maxDimensionPx: settings.max_dimension_px,
          dailyNeuronLimit: poolActive ? Math.max(settings.daily_neuron_limit, cfPool.totalDailyNeuronsLimit) : settings.daily_neuron_limit,
          fallbackEnabled: Boolean(settings.fallback_enabled),
          fallbackConsent: Boolean(settings.fallback_consent),
          fallbackEndpoint: settings.fallback_endpoint,
        },
        stats: {
          totalRequests: Number(statsRow?.total_requests || 0),
          successfulRequests: Number(statsRow?.successful_requests || 0),
          failedRequests: Number(statsRow?.failed_requests || 0),
          cacheHits: Number(statsRow?.cache_hits || 0),
          avgProcessingMs: Math.round(Number(statsRow?.avg_ms || 0)),
          totalImagesProcessed: Number(statsRow?.total_images || 0),
          queuedCount: queued.length,
        },
        history,
        queued,
      });
    }

    if (request.method === 'POST' && path === '/vision/settings') {
      const settings = this._getSettings(ownerId);
      const body = await request.json().catch(() => ({}));
      const selectedModel = String(body.selectedModel || settings.selected_model).trim();
      const defaultProfile = ['FAST', 'BALANCED', 'HIGH_DETAIL'].includes(
        String(body.defaultProfile || '').toUpperCase()
      )
        ? String(body.defaultProfile).toUpperCase()
        : settings.default_profile;
      const maxUploadBytes = Math.min(
        10 * 1024 * 1024,
        Math.max(512 * 1024, Number(body.maxUploadBytes || settings.max_upload_bytes))
      );
      const maxDimensionPx = Math.min(
        2048,
        Math.max(512, Number(body.maxDimensionPx || settings.max_dimension_px))
      );
      const dailyNeuronLimit = Math.min(
        100000,
        Math.max(500, Number(body.dailyNeuronLimit || settings.daily_neuron_limit))
      );
      const fallbackEnabled = body.fallbackEnabled === true ? 1 : 0;
      const fallbackConsent = body.fallbackConsent === true ? 1 : 0;
      const fallbackEndpoint = String(body.fallbackEndpoint || '').trim();

      this.sql.exec(
        `UPDATE ai_vision_settings
         SET selected_model = ?, default_profile = ?, max_upload_bytes = ?, max_dimension_px = ?,
             daily_neuron_limit = ?, fallback_enabled = ?, fallback_consent = ?, fallback_endpoint = ?, updated_at = ?
         WHERE owner_id = ?`,
        selectedModel,
        defaultProfile,
        maxUploadBytes,
        maxDimensionPx,
        dailyNeuronLimit,
        fallbackEnabled,
        fallbackConsent,
        fallbackEndpoint,
        Date.now(),
        ownerId
      );
      this.do._audit(ownerId, 'ai.vision.settings', 'ai_vision_settings', ownerId, 'success', {
        selectedModel,
        defaultProfile,
        dailyNeuronLimit,
      });
      return jsonRes({ ok: true });
    }

    const delHistMatch = path.match(/^\/vision\/history\/([^/]+)$/);
    if (request.method === 'DELETE' && delHistMatch) {
      const hid = delHistMatch[1];
      const existing = this.do._one(
        `SELECT id FROM ai_vision_history WHERE id = ? AND owner_id = ?`,
        hid,
        ownerId
      );
      if (!existing) {
        return jsonRes({ ok: false, error: 'History item not found or unauthorized' }, 404);
      }
      this.sql.exec(`DELETE FROM ai_vision_history WHERE id = ? AND owner_id = ?`, hid, ownerId);
      this.do._audit(ownerId, 'ai.vision.history.delete', 'vision_history', hid, 'success');
      return jsonRes({ ok: true, deletedId: hid });
    }

    return null;
  }
}
