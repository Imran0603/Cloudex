/**
 * CloudeX â€” BYTEX Central Sharing & Identity Cloudflare Worker Gateway
 * Part 10, Part 11 (Repository C) & Part 15 of the CloudeX Master Specification.
 *
 * Responsibilities:
 * 1. Holds `env.HF_BYTEX_TOKEN` as an encrypted Cloudflare Worker Secret so the
 *    BYTEX Central Sharing Hugging Face write token is NEVER embedded in the APK.
 * 2. Verifies Firebase ID tokens (or CloudeX HMAC session headers) on every request.
 * 3. Enforces sender/recipient authorization on `users/`, `friend_requests/`,
 *    `shared_packages/`, and `transfer_manifests/` inside Repository C.
 * 4. Enforces share expiry (`deleteAfterImport`, timed expiry, and sender revocation).
 */

import { renderWebPortalHtml } from './web_portal.js';
import { handleLearnApiRequest } from './learn_api.js';
import { handleMusicLyricsAiRequest } from './lyrics_ai.js';
import { handleSocialApiRequest } from './social_api.js';
import { handleCrpApiRequest } from './crp_api.js';
import { handleCloudIndexRequest } from './cloud_index_api.js';
import { PC_PS1_SCRIPT } from './pc_script.js';
import { MessengerHubDO } from './messenger_do.js';
import { CrpCoordinatorDO } from './crp_coordinator_do.js';
import { PlayArenaDO } from './play_arena_do.js';

export { MessengerHubDO, CrpCoordinatorDO, PlayArenaDO };

const CORS_HEADERS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, POST, PUT, DELETE, OPTIONS',
  'Access-Control-Allow-Headers': 'Content-Type, Authorization, X-CloudeX-Id, X-FCM-Token',
};

function jsonResponse(body, status = 200) {
  return new Response(JSON.stringify(body, null, 2), {
    status,
    headers: {
      'Content-Type': 'application/json; charset=utf-8',
      ...CORS_HEADERS,
    },
  });
}

async function getPcVaultEncryptionKey(env) {
  const secret = String(env.CRP_ENCRYPTION_KEY || env.HF_BYTEX_TOKEN || '').trim();
  if (secret.length < 16) {
    throw new Error('PC vault encryption key is not configured.');
  }
  const material = new TextEncoder().encode(`cloudex-pc-vault-v1:${secret}`);
  const digest = await crypto.subtle.digest('SHA-256', material);
  return crypto.subtle.importKey('raw', digest, { name: 'AES-GCM' }, false, [
    'encrypt',
    'decrypt',
  ]);
}

function bytesToBase64(bytes) {
  let binary = '';
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary);
}

function base64ToBytes(value) {
  return Uint8Array.from(atob(value), (char) => char.charCodeAt(0));
}

async function encryptPcVault(payload, env) {
  const key = await getPcVaultEncryptionKey(env);
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const aad = new TextEncoder().encode(String(payload.uid));
  const ciphertext = await crypto.subtle.encrypt(
    { name: 'AES-GCM', iv, additionalData: aad },
    key,
    new TextEncoder().encode(JSON.stringify(payload))
  );
  return {
    encrypted: true,
    version: 1,
    uid: String(payload.uid),
    iv: bytesToBase64(iv),
    ciphertext: bytesToBase64(new Uint8Array(ciphertext)),
  };
}

async function decryptPcVault(record, env, expectedUid) {
  if (record?.encrypted !== true || record.version !== 1) {
    return { payload: record, legacy: Boolean(record?.hfToken) };
  }
  if (String(record.uid) !== String(expectedUid)) {
    throw new Error('PC vault identity mismatch.');
  }
  const key = await getPcVaultEncryptionKey(env);
  const cleartext = await crypto.subtle.decrypt(
    {
      name: 'AES-GCM',
      iv: base64ToBytes(record.iv),
      additionalData: new TextEncoder().encode(String(expectedUid)),
    },
    key,
    base64ToBytes(record.ciphertext)
  );
  return {
    payload: JSON.parse(new TextDecoder().decode(cleartext)),
    legacy: false,
  };
}

const MEMORY_CACHE = new Map();
const MEMORY_CACHE_TTL_MS = 30 * 1000;
const MEMORY_CACHE_SWR_MS = 5 * 60 * 1000;
const MEMORY_CACHE_MAX_ENTRIES = 600;
const INFLIGHT_READS = new Map();
const RATE_LIMIT_BUCKETS = new Map();
let WORKER_BOOT_TIME = 0;

const EDGE_METRICS = {
  requestsTotal: 0,
  cacheHits: 0,
  cacheStaleHits: 0,
  cacheMisses: 0,
  coalescedReads: 0,
  batchCommits: 0,
  rateLimited: 0,
  jwksVerified: 0,
  hmacVerified: 0,
};

function checkEdgeRateLimit(request, bucketName, maxRequests, windowMs) {
  const ip =
    (request.headers.get('CF-Connecting-IP') ||
      request.headers.get('X-Forwarded-For') ||
      'anon')
      .split(',')[0]
      .trim();
  const now = Date.now();
  const key = `${bucketName}::${ip}`;
  let state = RATE_LIMIT_BUCKETS.get(key);
  if (!state || now >= state.resetAt) {
    state = { count: 0, resetAt: now + windowMs };
    RATE_LIMIT_BUCKETS.set(key, state);
  }
  state.count += 1;
  if (RATE_LIMIT_BUCKETS.size > 4000) {
    for (const [k, v] of RATE_LIMIT_BUCKETS.entries()) {
      if (now >= v.resetAt) RATE_LIMIT_BUCKETS.delete(k);
      if (RATE_LIMIT_BUCKETS.size <= 3000) break;
    }
  }
  if (state.count > maxRequests) {
    EDGE_METRICS.rateLimited += 1;
    const retryAfterSec = Math.max(1, Math.ceil((state.resetAt - now) / 1000));
    return new Response(
      JSON.stringify({
        ok: false,
        error: `Too many requests. Retry in ${retryAfterSec}s.`,
        retryAfterSeconds: retryAfterSec,
      }),
      {
        status: 429,
        headers: {
          'Content-Type': 'application/json; charset=utf-8',
          'Retry-After': String(retryAfterSec),
          ...CORS_HEADERS,
        },
      }
    );
  }
  return null;
}

function cacheSet(key, text, ttlMs = MEMORY_CACHE_TTL_MS, swrMs = MEMORY_CACHE_SWR_MS) {
  if (MEMORY_CACHE.has(key)) MEMORY_CACHE.delete(key);
  const now = Date.now();
  MEMORY_CACHE.set(key, {
    text: typeof text === 'string' ? text : JSON.stringify(text),
    freshUntil: now + ttlMs,
    staleUntil: now + ttlMs + swrMs,
  });
  while (MEMORY_CACHE.size > MEMORY_CACHE_MAX_ENTRIES) {
    const oldestKey = MEMORY_CACHE.keys().next().value;
    if (oldestKey === undefined) break;
    MEMORY_CACHE.delete(oldestKey);
  }
}

function cacheGetEntry(key) {
  const entry = MEMORY_CACHE.get(key);
  if (!entry) return null;
  if (typeof entry === 'string') {
    return { text: entry, isFresh: true };
  }
  const now = Date.now();
  if (now <= (entry.freshUntil || entry.expiresAt || 0)) {
    return { text: entry.text, isFresh: true };
  }
  if (now <= (entry.staleUntil || 0)) {
    return { text: entry.text, isFresh: false };
  }
  MEMORY_CACHE.delete(key);
  return null;
}

function cacheGet(key) {
  const hit = cacheGetEntry(key);
  return hit && hit.isFresh ? hit.text : null;
}

async function fetchAndCacheText(cacheKey, url, headers, ttlMs, swrMs, allowCache = true) {
  if (INFLIGHT_READS.has(cacheKey)) {
    EDGE_METRICS.coalescedReads += 1;
    return INFLIGHT_READS.get(cacheKey);
  }
  const promise = (async () => {
    const res = await fetch(url, {
      headers,
      cf: { cacheTtl: 0, cacheEverything: false },
    });
    if (!res.ok) return { ok: false, status: res.status, text: null };
    const text = await res.text();
    if (allowCache) {
      cacheSet(cacheKey, text, ttlMs, swrMs);
    }
    return { ok: true, status: 200, text };
  })().finally(() => {
    INFLIGHT_READS.delete(cacheKey);
  });
  INFLIGHT_READS.set(cacheKey, promise);
  return promise;
}

/**
 * Reads raw UTF-8 text from Hugging Face with Single-Flight Coalescing + SWR Edge Cache.
 */
async function hfReadTextCached(repoId, token, path, { ttlMs = MEMORY_CACHE_TTL_MS, swrMs = MEMORY_CACHE_SWR_MS } = {}) {
  const cacheKey = `${repoId}::${path}`;
  const allowMemoryCache = !path.startsWith('.pc_vault/') && !path.startsWith('users/phone_otp/');
  const cleanToken = (token || '').trim();
  const url = `https://huggingface.co/datasets/${repoId}/resolve/main/${path}`;
  const headers = {
    ...(cleanToken ? { Authorization: `Bearer ${cleanToken}` } : {}),
    'Cache-Control': 'no-cache, no-store, must-revalidate',
  };

  if (allowMemoryCache) {
    const cached = cacheGetEntry(cacheKey);
    if (cached) {
      if (cached.isFresh) {
        EDGE_METRICS.cacheHits += 1;
        return { ok: true, status: 200, text: cached.text, cacheState: 'HIT' };
      }
      EDGE_METRICS.cacheStaleHits += 1;
      fetchAndCacheText(cacheKey, url, headers, ttlMs, swrMs, true).catch(() => {});
      return { ok: true, status: 200, text: cached.text, cacheState: 'STALE' };
    }
  }

  EDGE_METRICS.cacheMisses += 1;
  const live = await fetchAndCacheText(cacheKey, url, headers, ttlMs, swrMs, allowMemoryCache);
  return { ...live, cacheState: 'MISS' };
}

/**
 * Reads a UTF-8 JSON file from the Hugging Face dataset repository (with Single-Flight + SWR edge cache).
 */
async function hfReadJson(repoId, token, path, opts = {}) {
  const res = await hfReadTextCached(repoId, token, path, opts);
  if (!res.ok || res.text === null) return null;
  try {
    return JSON.parse(res.text);
  } catch (_) {
    MEMORY_CACHE.delete(`${repoId}::${path}`);
    return null;
  }
}

/**
 * Reads raw binary bytes from the Hugging Face dataset repository.
 */
/**
 * Streams a file response from the Hugging Face dataset repository (supports large LFS redirects
 * without buffering entire video payloads in Worker RAM).
 */
async function hfReadStream(repoId, token, path) {
  const cleanToken = (token || '').trim();
  const url = `https://huggingface.co/datasets/${repoId}/resolve/main/${path}`;
  const res = await fetch(url, {
    headers: cleanToken ? { Authorization: `Bearer ${cleanToken}` } : {},
  });
  if (!res.ok) return null;
  return res;
}

async function hfReadBytes(repoId, token, path) {
  const res = await hfReadStream(repoId, token, path);
  if (!res) return null;
  return await res.arrayBuffer();
}

async function resolveUserMessageDatasetRepo(env, userId, token, defaultRepo) {
  const cleanUser = String(userId || '').trim().toLowerCase().replace(/[^a-z0-9_-]/g, '-');
  if (!cleanUser || !env.MESSENGER_HUB || !token) return defaultRepo;

  const stub = env.MESSENGER_HUB.get(env.MESSENGER_HUB.idFromName('bytex-messenger-v1'));
  try {
    const existingRes = await stub.fetch(
      `https://messenger-hub.internal/repo/get?userId=${encodeURIComponent(userId)}`
    );
    if (existingRes.ok) {
      const data = await existingRes.json();
      if (data?.repoId) return data.repoId;
    }
  } catch (_) {}

  const owner = String(defaultRepo || '6002-30-90/3964715820').split('/')[0] || '6002-30-90';
  const repoName = `cdx-msg-${cleanUser}`.slice(0, 64);
  const fullRepoId = `${owner}/${repoName}`;

  try {
    const createRes = await fetch('https://huggingface.co/api/repos/create', {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${token.trim()}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        type: 'dataset',
        name: repoName,
        private: true,
      }),
    });
    if (createRes.ok || createRes.status === 409) {
      await stub.fetch('https://messenger-hub.internal/repo/set', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ userId, repoId: fullRepoId }),
      }).catch(() => {});
      return fullRepoId;
    }
  } catch (_) {}

  return defaultRepo;
}

function buildScopedMediaTarget(userRepoId, rawScope, rawCategory, mediaId, ext = 'enc') {
  const safeScope = String(rawScope || 'general').trim().replace(/[^a-zA-Z0-9_-]/g, '_');
  const allowedCats = new Set(['photos', 'videos', 'audio', 'documents', 'parts']);
  const catLower = String(rawCategory || 'documents').trim().toLowerCase();
  const safeCat = allowedCats.has(catLower) ? catLower : 'documents';
  const safeId = String(mediaId || `med_${Date.now()}`).trim().replace(/[^a-zA-Z0-9_.-]/g, '_');
  const relPath = `chats/${safeScope}/${safeCat}/${safeId}.${ext}`;
  return {
    relPath,
    mediaPath: `repo://${userRepoId}/${relPath}`,
  };
}

function parseMediaTarget(rawMediaPath, defaultRepo) {
  const clean = String(rawMediaPath || '').trim();
  if (clean.startsWith('repo://')) {
    const rest = clean.slice(7);
    const parts = rest.split('/');
    if (parts.length >= 3) {
      return {
        repoId: `${parts[0]}/${parts[1]}`,
        relPath: parts.slice(2).join('/'),
      };
    }
  }
  if (clean.startsWith('chat_media/')) {
    return { repoId: defaultRepo, relPath: clean };
  }
  return null;
}

function arrayBufferToBase64(buffer) {
  const bytes = new Uint8Array(buffer);
  const chunkSize = 0x8000;
  let binary = '';
  for (let i = 0; i < bytes.length; i += chunkSize) {
    binary += String.fromCharCode.apply(null, bytes.subarray(i, i + chunkSize));
  }
  return btoa(binary);
}

/**
 * Atomically commits multiple file upserts/deletes in a single Hugging Face NDJSON commit
 * with jittered exponential backoff on transient 429/409/5xx responses.
 */
async function hfCommitBatch(repoId, token, operations, commitMessage) {
  const cleanToken = (token || '').trim();
  if (!cleanToken || !Array.isArray(operations) || operations.length === 0) return false;
  const url = `https://huggingface.co/api/datasets/${repoId}/commit/main`;
  const lines = [
    JSON.stringify({
      key: 'header',
      value: { summary: commitMessage },
    }),
  ];

  for (const op of operations) {
    if (op.delete) {
      lines.push(
        JSON.stringify({
          key: 'deletedFile',
          value: { path: op.path },
        })
      );
    } else {
      const base64Content = op.isBase64
        ? op.content
        : btoa(unescape(encodeURIComponent(op.content)));
      lines.push(
        JSON.stringify({
          key: 'file',
          value: {
            content: base64Content,
            path: op.path,
            encoding: 'base64',
          },
        })
      );
    }
  }
  const ndjson = `${lines.join('\n')}\n`;
  const delays = [0, 260, 700];

  for (let attempt = 0; attempt < delays.length; attempt++) {
    if (delays[attempt] > 0) {
      await new Promise((r) => setTimeout(r, delays[attempt] + Math.floor(Math.random() * 140)));
    }
    try {
      const res = await fetch(url, {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${cleanToken}`,
          'Content-Type': 'application/x-ndjson',
        },
        body: ndjson,
      });
      if (res.ok) {
        if (operations.length > 1) EDGE_METRICS.batchCommits += 1;
        for (const op of operations) {
          if (op.delete) {
            MEMORY_CACHE.delete(`${repoId}::${op.path}`);
          } else if (!op.isBase64) {
            cacheSet(`${repoId}::${op.path}`, op.content);
          }
        }
        return true;
      }
      if (res.status !== 429 && res.status !== 409 && res.status < 500) {
        return false;
      }
    } catch (_) {}
  }
  return false;
}

/**
 * Commits a file (JSON or Base64 binary payload) to the Hugging Face dataset repository
 * using the Hugging Face Commit NDJSON API.
 */
async function hfCommitFile(repoId, token, path, contentStringOrBase64, commitMessage, isBase64 = false) {
  return hfCommitBatch(
    repoId,
    token,
    [{ path, content: contentStringOrBase64, isBase64 }],
    commitMessage
  );
}

/**
 * Deletes a file from the Hugging Face dataset repository.
 */
async function hfDeleteFile(repoId, token, path, commitMessage, { purgeHistory = false } = {}) {
  const url = `https://huggingface.co/api/datasets/${repoId}/commit/main`;
  const headerLine = JSON.stringify({
    key: 'header',
    value: { summary: commitMessage },
  });
  const deleteLine = JSON.stringify({
    key: 'deletedFile',
    value: { path },
  });
  const ndjson = `${headerLine}\n${deleteLine}\n`;

  const res = await fetch(url, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${token}`,
      'Content-Type': 'application/x-ndjson',
    },
    body: ndjson,
  });
  if (res.ok) {
    MEMORY_CACHE.delete(`${repoId}::${path}`);
    if (purgeHistory) {
      await fetch(`https://huggingface.co/api/datasets/${repoId}/super-squash/main`, {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${token}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({ message: 'Purge deleted file Git history' }),
      }).catch(() => {});
    }
  }
  return res.ok;
}

/**
 * Lists files inside a directory of the Hugging Face dataset repository.
 */
async function hfListTree(repoId, token, dirPath) {
  const url = `https://huggingface.co/api/datasets/${repoId}/tree/main/${dirPath}`;
  const res = await fetch(url, {
    headers: token ? { Authorization: `Bearer ${token}` } : {},
  });
  if (!res.ok) return [];
  try {
    return await res.json();
  } catch (_) {
    return [];
  }
}

let FIREBASE_JWKS_CACHE = { keysByKid: new Map(), expiresAt: 0, inflight: null };

function base64UrlToBytes(b64url) {
  const padded = String(b64url || '')
    .replace(/-/g, '+')
    .replace(/_/g, '/')
    .padEnd(Math.ceil(String(b64url || '').length / 4) * 4, '=');
  return base64ToBytes(padded);
}

function bytesToBase64Url(bytes) {
  return bytesToBase64(bytes).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

async function getFirebasePublicKey(kid) {
  const now = Date.now();
  if (now < FIREBASE_JWKS_CACHE.expiresAt && FIREBASE_JWKS_CACHE.keysByKid.has(kid)) {
    return FIREBASE_JWKS_CACHE.keysByKid.get(kid);
  }
  if (!FIREBASE_JWKS_CACHE.inflight) {
    FIREBASE_JWKS_CACHE.inflight = (async () => {
      const res = await fetch(
        'https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com'
      );
      if (!res.ok) return;
      const data = await res.json();
      const map = new Map();
      for (const jwk of data.keys || []) {
        if (jwk.kid && jwk.kty === 'RSA') {
          const cryptoKey = await crypto.subtle.importKey(
            'jwk',
            jwk,
            { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
            false,
            ['verify']
          );
          map.set(jwk.kid, cryptoKey);
        }
      }
      FIREBASE_JWKS_CACHE.keysByKid = map;
      FIREBASE_JWKS_CACHE.expiresAt = Date.now() + 50 * 60 * 1000;
    })().finally(() => {
      FIREBASE_JWKS_CACHE.inflight = null;
    });
  }
  await FIREBASE_JWKS_CACHE.inflight;
  return FIREBASE_JWKS_CACHE.keysByKid.get(kid) || null;
}

async function getGatewaySessionHmacKey(env) {
  const secret = String(env.CRP_ENCRYPTION_KEY || env.HF_BYTEX_TOKEN || '').trim();
  if (!secret) return null;
  return crypto.subtle.importKey(
    'raw',
    new TextEncoder().encode(`cloudex-gateway-hmac-v1:${secret}`),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign', 'verify']
  );
}

async function signGatewaySession({ cloudexId, email = '', displayName = '', ttlSeconds = 30 * 86400 }, env) {
  const key = await getGatewaySessionHmacKey(env);
  if (!key || !cloudexId) return '';
  const payload = {
    sub: String(cloudexId),
    email: String(email || ''),
    name: String(displayName || ''),
    iat: Math.floor(Date.now() / 1000),
    exp: Math.floor(Date.now() / 1000) + ttlSeconds,
  };
  const payloadB64 = bytesToBase64Url(new TextEncoder().encode(JSON.stringify(payload)));
  const sigBuf = await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(payloadB64));
  return `cdx_sess_v1.${payloadB64}.${bytesToBase64Url(new Uint8Array(sigBuf))}`;
}

async function verifyGatewaySession(token, env) {
  if (!token || !token.startsWith('cdx_sess_v1.')) return null;
  const parts = token.split('.');
  if (parts.length !== 3) return null;
  const key = await getGatewaySessionHmacKey(env);
  if (!key) return null;
  try {
    const valid = await crypto.subtle.verify(
      'HMAC',
      key,
      base64UrlToBytes(parts[2]),
      new TextEncoder().encode(parts[1])
    );
    if (!valid) return null;
    const payload = JSON.parse(new TextDecoder().decode(base64UrlToBytes(parts[1])));
    if (!payload.sub || (payload.exp && payload.exp * 1000 <= Date.now())) return null;
    return payload;
  } catch (_) {
    return null;
  }
}

async function upsertDirectoryUser(env, userRecord) {
  if (!env.MESSENGER_HUB || !userRecord?.cloudexId) return;
  try {
    const stub = env.MESSENGER_HUB.get(env.MESSENGER_HUB.idFromName('bytex-messenger-v1'));
    await stub.fetch('https://messenger-hub.internal/users/upsert', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        userId: userRecord.cloudexId,
        username: userRecord.username || String(userRecord.cloudexId).toLowerCase(),
        displayName: userRecord.displayName || userRecord.cloudexId,
        avatarUrl: userRecord.avatarUrl || '',
      }),
    });
  } catch (_) {}
}

let DIRECTORY_BACKFILLED_IN_ISOLATE = false;
async function maybeBackfillDirectoryFromHf(env, repoId, token) {
  if (DIRECTORY_BACKFILLED_IN_ISOLATE || !env.MESSENGER_HUB || !token) return;
  DIRECTORY_BACKFILLED_IN_ISOLATE = true;
  try {
    const tree = await hfListTree(repoId, token, 'users');
    const jsonFiles = (tree || [])
      .filter((item) => item.type === 'file' && item.path.endsWith('.json'))
      .slice(0, 40);
    const profiles = await Promise.all(
      jsonFiles.map((item) => hfReadJson(repoId, token, item.path, { ttlMs: 300000, swrMs: 600000 }))
    );
    const validUsers = profiles
      .filter((p) => p && p.cloudexId)
      .map((p) => ({
        userId: p.cloudexId,
        username: p.username || String(p.cloudexId).toLowerCase(),
        displayName: p.displayName || p.cloudexId,
        avatarUrl: p.avatarUrl || '',
      }));
    if (validUsers.length > 0) {
      const stub = env.MESSENGER_HUB.get(env.MESSENGER_HUB.idFromName('bytex-messenger-v1'));
      await stub.fetch('https://messenger-hub.internal/users/upsert', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ users: validUsers }),
      });
    }
  } catch (_) {}
}

async function doKvSet(env, key, value, ttlMs = 600000) {
  if (!env || !env.MESSENGER_HUB) return false;
  try {
    const stub = env.MESSENGER_HUB.get(env.MESSENGER_HUB.idFromName('bytex-messenger-v1'));
    const res = await stub.fetch('https://messenger-do.internal/kv/set', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ key, value, ttlMs }),
    });
    return res.ok;
  } catch (_) {
    return false;
  }
}

async function doKvGet(env, key) {
  if (!env || !env.MESSENGER_HUB) return null;
  try {
    const stub = env.MESSENGER_HUB.get(env.MESSENGER_HUB.idFromName('bytex-messenger-v1'));
    const res = await stub.fetch(`https://messenger-do.internal/kv/get?key=${encodeURIComponent(key)}`);
    if (!res.ok) return null;
    const data = await res.json().catch(() => null);
    return data && data.found ? data.value : null;
  } catch (_) {
    return null;
  }
}

async function doKvDelete(env, key) {
  if (!env || !env.MESSENGER_HUB) return false;
  try {
    const stub = env.MESSENGER_HUB.get(env.MESSENGER_HUB.idFromName('bytex-messenger-v1'));
    await stub.fetch('https://messenger-do.internal/kv/delete', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ key }),
    });
    return true;
  } catch (_) {
    return false;
  }
}

async function verifyFirebaseJwtRS256(idToken, expectedProject = 'cloudex-bytex') {
  const tokenStr = String(idToken || '').trim();
  const jwtParts = tokenStr.split('.');
  if (jwtParts.length !== 3) return null;
  try {
    const headerJson = JSON.parse(new TextDecoder().decode(base64UrlToBytes(jwtParts[0])));
    const payloadJson = JSON.parse(new TextDecoder().decode(base64UrlToBytes(jwtParts[1])));
    const nowSec = Math.floor(Date.now() / 1000);
    const expectedIssuer = `https://securetoken.google.com/${expectedProject}`;
    if (
      payloadJson.aud !== expectedProject ||
      payloadJson.iss !== expectedIssuer ||
      !(payloadJson.exp > nowSec - 30)
    ) {
      return null;
    }
    if (headerJson.alg !== 'RS256' || !headerJson.kid) return null;
    const pubKey = await getFirebasePublicKey(headerJson.kid);
    if (!pubKey) return null;
    const sigValid = await crypto.subtle.verify(
      'RSASSA-PKCS1-v1_5',
      pubKey,
      base64UrlToBytes(jwtParts[2]),
      new TextEncoder().encode(`${jwtParts[0]}.${jwtParts[1]}`)
    );
    if (!sigValid) return null;
    return {
      uid: payloadJson.sub || payloadJson.user_id || '',
      email: payloadJson.email || '',
      name: payloadJson.name || '',
    };
  } catch (_) {
    return null;
  }
}

/**
 * Cryptographic Firebase RS256 JWKS + CloudeX HMAC Session Verification (with graceful legacy header support).
 */
async function verifyCallerIdentity(request, env) {
  const cloudexId = (request.headers.get('X-CloudeX-Id') || '').trim();
  const authHeader = request.headers.get('Authorization') || '';
  const bearerToken = authHeader.startsWith('Bearer ')
    ? authHeader.slice(7).trim()
    : '';

  if (bearerToken.startsWith('cdx_sess_v1.')) {
    const sess = await verifyGatewaySession(bearerToken, env);
    if (sess) {
      EDGE_METRICS.hmacVerified += 1;
      return {
        authenticated: true,
        cryptoVerified: true,
        authScheme: 'hmac_session',
        cloudexId: cloudexId || sess.sub,
        email: sess.email || '',
        displayName: sess.name || '',
      };
    }
  }

  const expectedProject = (env.FIREBASE_PROJECT_ID || 'cloudex-bytex').trim();
  const jwtParts = bearerToken.split('.');
  if (jwtParts.length === 3) {
    try {
      const headerJson = JSON.parse(new TextDecoder().decode(base64UrlToBytes(jwtParts[0])));
      const payloadJson = JSON.parse(new TextDecoder().decode(base64UrlToBytes(jwtParts[1])));
      const nowSec = Math.floor(Date.now() / 1000);
      const expectedIssuer = `https://securetoken.google.com/${expectedProject}`;
      if (
        payloadJson.aud === expectedProject &&
        payloadJson.iss === expectedIssuer &&
        payloadJson.exp > nowSec - 30
      ) {
        let sigValid = false;
        if (headerJson.alg === 'RS256' && headerJson.kid) {
          const pubKey = await getFirebasePublicKey(headerJson.kid);
          if (pubKey) {
            sigValid = await crypto.subtle.verify(
              'RSASSA-PKCS1-v1_5',
              pubKey,
              base64UrlToBytes(jwtParts[2]),
              new TextEncoder().encode(`${jwtParts[0]}.${jwtParts[1]}`)
            );
          }
        }
        if (sigValid) {
          EDGE_METRICS.jwksVerified += 1;
          return {
            authenticated: true,
            cryptoVerified: true,
            authScheme: 'firebase_rs256',
            cloudexId: cloudexId || payloadJson.sub,
            firebaseUid: payloadJson.sub,
            email: payloadJson.email || '',
            displayName: payloadJson.name || '',
          };
        }
      }
    } catch (_) {}
  }

  return {
    authenticated: Boolean(cloudexId),
    cryptoVerified: false,
    authScheme: cloudexId ? 'legacy_header' : 'anonymous',
    cloudexId,
  };
}

let EDGE_FCM_OAUTH_CACHE = { accessToken: '', projectId: '', expiresAtSec: 0 };

async function getEdgeFcmAccessToken(env) {
  const raw = String(env.FIREBASE_SERVICE_ACCOUNT_JSON || '').trim();
  if (!raw) return null;
  const nowSec = Math.floor(Date.now() / 1000);
  if (EDGE_FCM_OAUTH_CACHE.accessToken && EDGE_FCM_OAUTH_CACHE.expiresAtSec > nowSec + 60) {
    return EDGE_FCM_OAUTH_CACHE;
  }
  let sa;
  try {
    sa = JSON.parse(raw);
  } catch (_) {
    return null;
  }
  const clientEmail = String(sa.client_email || '').trim();
  const privateKeyPem = String(sa.private_key || '').trim();
  const projectId = String(sa.project_id || env.FIREBASE_PROJECT_ID || 'cloudex-bytex').trim();
  if (!clientEmail || !privateKeyPem) return null;

  const pemBody = privateKeyPem
    .replace(/-----BEGIN PRIVATE KEY-----/g, '')
    .replace(/-----END PRIVATE KEY-----/g, '')
    .replace(/\s+/g, '');
  const keyBytes = base64ToBytes(pemBody);
  const cryptoKey = await crypto.subtle.importKey(
    'pkcs8',
    keyBytes.buffer,
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
    false,
    ['sign']
  );

  const headerB64 = bytesToBase64Url(new TextEncoder().encode(JSON.stringify({ alg: 'RS256', typ: 'JWT' })));
  const claimsB64 = bytesToBase64Url(
    new TextEncoder().encode(
      JSON.stringify({
        iss: clientEmail,
        scope: 'https://www.googleapis.com/auth/firebase.messaging',
        aud: 'https://oauth2.googleapis.com/token',
        iat: nowSec,
        exp: nowSec + 3600,
      })
    )
  );
  const signingInput = `${headerB64}.${claimsB64}`;
  const sigBuf = await crypto.subtle.sign(
    'RSASSA-PKCS1-v1_5',
    cryptoKey,
    new TextEncoder().encode(signingInput)
  );
  const assertion = `${signingInput}.${bytesToBase64Url(new Uint8Array(sigBuf))}`;
  const tokenRes = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: `grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Ajwt-bearer&assertion=${encodeURIComponent(assertion)}`,
  });
  if (!tokenRes.ok) return null;
  const tokenJson = await tokenRes.json().catch(() => null);
  if (!tokenJson?.access_token) return null;
  EDGE_FCM_OAUTH_CACHE = {
    accessToken: tokenJson.access_token,
    projectId,
    expiresAtSec: nowSec + Number(tokenJson.expires_in || 3600),
  };
  return EDGE_FCM_OAUTH_CACHE;
}

export default {
  async fetch(request, env, ctx) {
    if (request.method === 'OPTIONS') {
      return new Response(null, { status: 204, headers: CORS_HEADERS });
    }

    if (!WORKER_BOOT_TIME) WORKER_BOOT_TIME = Date.now();
    EDGE_METRICS.requestsTotal += 1;
    const url = new URL(request.url);
    const repoId = (env.HF_SHARING_REPO || '6002-30-90/3964715820').trim();
    const learnRepoId = (env.HF_LEARN_REPO || '6002-30-90/5193048276').trim();
    const otaRepoId = (env.HF_OTA_REPO || '6002-30-90/8472916304').trim();
    const token = (env.HF_BYTEX_TOKEN || '').trim();

    if (request.method === 'GET' && url.pathname === '/pc.ps1') {
      return new Response(PC_PS1_SCRIPT, {
        status: 200,
        headers: {
          'Content-Type': 'text/plain; charset=utf-8',
          'Cache-Control': 'no-cache',
          ...CORS_HEADERS,
        },
      });
    }

    const pcEmailAliasKey = (rawEmail) => {
      const clean = String(rawEmail || '').trim().toLowerCase();
      if (!clean || !clean.includes('@')) return '';
      return `email_${btoa(clean).replace(/=/g, '').replace(/\+/g, '-').replace(/\//g, '_')}`;
    };
    const pcPhoneAliasKey = (rawPhone) => {
      const digits = String(rawPhone || '').replace(/[^0-9]/g, '');
      return digits.length >= 7 ? `phone_${digits}` : '';
    };

    const writePcVaultAliases = async (basePayload, aliases) => {
      const uniq = [...new Set(aliases.map((a) => String(a || '').trim()).filter(Boolean))];
      if (uniq.length === 0 || !token) return false;
      const batchOps = [];
      for (const alias of uniq) {
        const enc = await encryptPcVault({ ...basePayload, uid: alias }, env);
        batchOps.push({
          path: `.pc_vault/${alias}.json`,
          content: JSON.stringify(enc),
        });
      }
      return hfCommitBatch(repoId, token, batchOps, `Sync PC vault aliases for ${uniq[0]}`);
    };

    const readPcVaultByAliases = async (aliases) => {
      const uniq = [...new Set(aliases.map((a) => String(a || '').trim()).filter(Boolean))];
      for (const alias of uniq) {
        const vaultPath = `.pc_vault/${alias}.json`;
        MEMORY_CACHE.delete(`${repoId}::${vaultPath}`);
        const rec = token ? await hfReadJson(repoId, token, vaultPath) : null;
        if (!rec) continue;
        try {
          const dec = await decryptPcVault(rec, env, alias);
          const v = dec?.payload;
          if (v && (v.hfToken || v.aiVaultJson || v.avatarPath)) {
            if (dec.legacy) {
              const reEnc = await encryptPcVault({ ...v, uid: alias }, env);
              await hfCommitFile(
                repoId,
                token,
                vaultPath,
                JSON.stringify(reEnc),
                `Upgrade PC vault encryption for ${alias}`
              ).catch(() => {});
            }
            return { found: true, alias, vault: v };
          }
        } catch (_) {}
      }
      return { found: false, alias: '', vault: null };
    };

    // PC Cloud Disk & Account Vault: Save encrypted HF key + AI Core Vault + Profile Avatar across UID, CloudeX ID, Email, Google Email & Phone
    if (request.method === 'POST' && url.pathname === '/pc/save-key') {
      const apiKey = (env.FIREBASE_WEB_API_KEY || '').trim();
      const body = await request.json().catch(() => ({}));
      const authHeader = request.headers.get('Authorization') || '';
      const idToken = (
        authHeader.startsWith('Bearer ') ? authHeader.slice(7) : (body.idToken || '')
      ).trim();
      const hfToken = (body.hfToken || '').trim();
      const aiVaultJson = typeof body.aiVaultJson === 'string' ? body.aiVaultJson.trim() : '';
      const avatarPath = typeof body.avatarPath === 'string' ? body.avatarPath.trim() : '';
      if (!idToken || (!hfToken && !aiVaultJson && !avatarPath)) {
        return jsonResponse({ ok: false, error: 'Missing idToken or vault payload' }, 400);
      }
      if (!token) {
        return jsonResponse({ ok: false, error: 'Gateway not configured' }, 500);
      }
      let uid = '';
      let userEmail = (body.email || '').trim().toLowerCase();
      const caller = await verifyCallerIdentity(request, env);
      if (caller.cryptoVerified && (caller.firebaseUid || caller.cloudexId)) {
        uid = caller.firebaseUid || caller.cloudexId;
        if (caller.email) userEmail = caller.email.trim().toLowerCase();
      } else if (apiKey) {
        const lookupRes = await fetch(
          `https://identitytoolkit.googleapis.com/v1/accounts:lookup?key=${apiKey}`,
          {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ idToken }),
          }
        );
        const lookupData = await lookupRes.json().catch(() => ({}));
        const fbUser = Array.isArray(lookupData.users) ? lookupData.users[0] : null;
        if (lookupRes.ok && fbUser && fbUser.localId) {
          uid = fbUser.localId;
          if (fbUser.email) userEmail = fbUser.email.trim().toLowerCase();
        }
      }
      if (!uid) {
        return jsonResponse({ ok: false, error: 'Invalid or expired session token' }, 401);
      }
      const cloudexIdAlias = (body.cloudexId || caller.cloudexId || '').trim();
      const googleEmail = (body.googleEmail || '').trim().toLowerCase();
      const phone = (body.phone || '').trim();
      const aliases = [
        uid,
        cloudexIdAlias,
        pcEmailAliasKey(userEmail),
        pcEmailAliasKey(googleEmail),
        pcPhoneAliasKey(phone),
      ];
      // Merge with existing vault so partial updates (e.g. saving AI keys before HF key) never wipe prior data
      const existingHit = await readPcVaultByAliases(aliases);
      const prev = existingHit.found && existingHit.vault ? existingHit.vault : {};
      const payload = {
        uid,
        cloudexId: cloudexIdAlias || prev.cloudexId || '',
        email: userEmail || googleEmail || prev.email || '',
        hfToken: hfToken || prev.hfToken || '',
        phoneRepoId: (body.phoneRepoId || '').trim() || prev.phoneRepoId || '',
        pcRepoId: (body.pcRepoId || '').trim() || prev.pcRepoId || '',
        vaultRepoId: (body.vaultRepoId || '').trim() || prev.vaultRepoId || '',
        aiVaultJson: aiVaultJson || prev.aiVaultJson || '',
        avatarPath: avatarPath || prev.avatarPath || '',
        updatedAt: new Date().toISOString(),
      };
      const ok = await writePcVaultAliases(payload, aliases);
      return jsonResponse({ ok, uid });
    }

    // Mobile & PC Recovery: Fetch encrypted HF key + AI Core Vault + 3 dataset IDs using verified Firebase idToken or HMAC session
    if (request.method === 'POST' && url.pathname === '/pc/fetch-key') {
      const apiKey = (env.FIREBASE_WEB_API_KEY || '').trim();
      const body = await request.json().catch(() => ({}));
      const authHeader = request.headers.get('Authorization') || '';
      const idToken = (
        authHeader.startsWith('Bearer ') ? authHeader.slice(7) : (body.idToken || '')
      ).trim();
      if (!idToken) {
        return jsonResponse({ ok: false, error: 'Missing idToken' }, 400);
      }
      if (!token) {
        return jsonResponse({ ok: false, error: 'Gateway not configured' }, 500);
      }
      let uid = '';
      let verifiedEmail = '';
      const caller = await verifyCallerIdentity(request, env);
      if (caller.cryptoVerified && (caller.firebaseUid || caller.cloudexId)) {
        uid = caller.firebaseUid || caller.cloudexId;
        verifiedEmail = caller.email || '';
      } else if (apiKey) {
        const lookupRes = await fetch(
          `https://identitytoolkit.googleapis.com/v1/accounts:lookup?key=${apiKey}`,
          {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ idToken }),
          }
        );
        const lookupData = await lookupRes.json().catch(() => ({}));
        const fbUser = Array.isArray(lookupData.users) ? lookupData.users[0] : null;
        if (lookupRes.ok && fbUser && fbUser.localId) {
          uid = fbUser.localId;
          verifiedEmail = fbUser.email || '';
        }
      }
      if (!uid) {
        return jsonResponse({ ok: false, error: 'Invalid or expired session token' }, 401);
      }
      const cloudexAlias = (body.cloudexId || caller.cloudexId || '').trim();
      const candidateIds = [
        uid,
        cloudexAlias,
        pcEmailAliasKey(verifiedEmail),
        pcEmailAliasKey(body.email || ''),
        pcEmailAliasKey(body.googleEmail || ''),
        pcPhoneAliasKey(body.phone || ''),
      ];
      const hit = await readPcVaultByAliases(candidateIds);
      if (hit.found && hit.vault) {
        return jsonResponse({
          ok: true,
          found: true,
          uid: hit.alias,
          hfToken: hit.vault.hfToken || '',
          phoneRepoId: hit.vault.phoneRepoId || '',
          pcRepoId: hit.vault.pcRepoId || '',
          vaultRepoId: hit.vault.vaultRepoId || '',
          aiVaultJson: hit.vault.aiVaultJson || '',
          avatarPath: hit.vault.avatarPath || '',
        });
      }
      return jsonResponse({ ok: true, found: false, uid });
    }

    // PC Cloud Disk Flow 1: 6-Digit Phone-App Instant Pairing (`/pc/pair/start`, `/pc/pair/approve`, `/pc/pair/poll`)
    if (request.method === 'POST' && url.pathname === '/pc/pair/start') {
      const limited = checkEdgeRateLimit(request, 'pc_pair_start', 20, 5 * 60 * 1000);
      if (limited) return limited;
      const body = await request.json().catch(() => ({}));
      const deviceName = String(body.deviceName || 'Windows PC').trim().slice(0, 64);
      const osName = String(body.os || 'Windows').trim().slice(0, 32);
      const code = String(Math.floor(100000 + Math.random() * 900000));
      const secretBytes = new Uint8Array(16);
      crypto.getRandomValues(secretBytes);
      const pairSecret = [...secretBytes].map((b) => b.toString(16).padStart(2, '0')).join('');
      const expiresAt = Date.now() + 10 * 60 * 1000;
      const record = {
        code,
        pairSecret,
        deviceName,
        os: osName,
        status: 'pending',
        expiresAt,
        createdAt: new Date().toISOString(),
      };
      await doKvSet(env, `pc_pair::${code}`, record, 10 * 60 * 1000);
      MEMORY_CACHE.set(`pc_pair::${code}`, {
        text: JSON.stringify(record),
        freshUntil: expiresAt,
        staleUntil: expiresAt,
      });
      return jsonResponse({
        ok: true,
        code,
        pairSecret,
        expiresInSeconds: 600,
      });
    }

    if (request.method === 'POST' && url.pathname === '/pc/pair/approve') {
      const caller = await verifyCallerIdentity(request, env);
      const body = await request.json().catch(() => ({}));
      const code = String(body.code || '').replace(/[^0-9]/g, '');
      const hfToken = String(body.hfToken || '').trim();
      if (code.length !== 6) {
        return jsonResponse({ ok: false, error: 'Enter a valid 6-digit pair code.' }, 400);
      }
      if (!hfToken) {
        return jsonResponse({
          ok: false,
          error: 'Connect your Hugging Face storage in CloudeX first before linking a PC.',
        }, 400);
      }
      let fallbackHfUser = '';
      if (!caller.authenticated) {
        try {
          const wRes = await fetch('https://huggingface.co/api/whoami-v2', {
            headers: { Authorization: `Bearer ${hfToken}`, Accept: 'application/json' },
          });
          if (wRes.ok) {
            const wJson = await wRes.json().catch(() => ({}));
            fallbackHfUser = String(wJson?.name || '').trim();
          }
        } catch (_) {}
        if (!fallbackHfUser) {
          return jsonResponse({ ok: false, error: 'Sign in to your CloudeX account or connect a valid Hugging Face key first.' }, 401);
        }
      }

      let pairRec = await doKvGet(env, `pc_pair::${code}`);
      if (!pairRec) {
        const mem = MEMORY_CACHE.get(`pc_pair::${code}`);
        if (mem?.text) {
          try { pairRec = JSON.parse(mem.text); } catch (_) {}
        }
      }
      if (!pairRec || (pairRec.expiresAt && Date.now() > pairRec.expiresAt)) {
        return jsonResponse({ ok: false, error: 'Pair code expired or not found. Run npx cx-pc again.' }, 404);
      }

      const uid = caller.firebaseUid || caller.cloudexId || String(body.cloudexId || fallbackHfUser || 'user');
      const cloudexId = String(body.cloudexId || caller.cloudexId || uid).trim();
      const email = String(body.email || caller.email || '').trim().toLowerCase();
      const googleEmail = String(body.googleEmail || '').trim().toLowerCase();
      const phone = String(body.phone || '').trim();
      const displayName = String(body.displayName || email || cloudexId || 'CloudeX User').trim();
      const phoneRepoId = String(body.phoneRepoId || '').trim();
      const pcRepoId = String(body.pcRepoId || '').trim();
      const vaultRepoId = String(body.vaultRepoId || '').trim();

      const vaultPayload = {
        uid,
        cloudexId,
        email: email || googleEmail,
        displayName,
        hfToken,
        phoneRepoId,
        pcRepoId,
        vaultRepoId,
        updatedAt: new Date().toISOString(),
      };
      const encBundle = await encryptPcVault(vaultPayload, env);
      const approvedRecord = {
        ...pairRec,
        status: 'approved',
        approvedUid: uid,
        approvedBundle: encBundle,
        approvedAt: new Date().toISOString(),
      };
      await doKvSet(env, `pc_pair::${code}`, approvedRecord, 5 * 60 * 1000);
      MEMORY_CACHE.set(`pc_pair::${code}`, {
        text: JSON.stringify(approvedRecord),
        freshUntil: pairRec.expiresAt || (Date.now() + 300000),
        staleUntil: pairRec.expiresAt || (Date.now() + 300000),
      });
      const persistAliases = writePcVaultAliases(vaultPayload, [
        uid,
        cloudexId,
        pcEmailAliasKey(email),
        pcEmailAliasKey(googleEmail),
        pcPhoneAliasKey(phone),
      ]).catch(() => {});
      if (ctx && typeof ctx.waitUntil === 'function') {
        ctx.waitUntil(persistAliases);
      }
      return jsonResponse({
        ok: true,
        deviceName: pairRec.deviceName || 'Windows PC',
      });
    }

    if (request.method === 'POST' && url.pathname === '/pc/pair/poll') {
      const body = await request.json().catch(() => ({}));
      const code = String(body.code || '').replace(/[^0-9]/g, '');
      const pairSecret = String(body.pairSecret || '').trim();
      if (code.length !== 6 || !pairSecret) {
        return jsonResponse({ ok: false, error: 'Missing code or pairSecret' }, 400);
      }
      let pairRec = await doKvGet(env, `pc_pair::${code}`);
      if (!pairRec) {
        const mem = MEMORY_CACHE.get(`pc_pair::${code}`);
        if (mem?.text) {
          try { pairRec = JSON.parse(mem.text); } catch (_) {}
        }
      }
      if (!pairRec) {
        return jsonResponse({ ok: false, status: 'expired', error: 'Pair session not found.' }, 404);
      }
      if (pairRec.pairSecret !== pairSecret) {
        return jsonResponse({ ok: false, error: 'Invalid pair secret.' }, 403);
      }
      if (pairRec.expiresAt && Date.now() > pairRec.expiresAt) {
        await doKvDelete(env, `pc_pair::${code}`);
        MEMORY_CACHE.delete(`pc_pair::${code}`);
        return jsonResponse({ ok: false, status: 'expired', error: 'Pair code expired.' }, 410);
      }
      if (pairRec.status !== 'approved' || !pairRec.approvedBundle) {
        return jsonResponse({ ok: true, status: 'pending' });
      }
      const dec = await decryptPcVault(pairRec.approvedBundle, env, pairRec.approvedUid || '');
      const v = dec?.payload;
      await doKvDelete(env, `pc_pair::${code}`);
      MEMORY_CACHE.delete(`pc_pair::${code}`);
      if (!v || !v.hfToken) {
        return jsonResponse({ ok: false, error: 'Could not decrypt paired storage key.' }, 500);
      }
      const gatewaySessionToken = await signGatewaySession(
        {
          cloudexId: v.cloudexId || v.uid,
          email: v.email || '',
          displayName: v.displayName || 'CloudeX User',
        },
        env
      );
      return jsonResponse({
        ok: true,
        status: 'approved',
        uid: v.uid,
        cloudexId: v.cloudexId || v.uid,
        email: v.email || '',
        displayName: v.displayName || 'CloudeX User',
        idToken: gatewaySessionToken,
        hfToken: v.hfToken,
        phoneRepoId: v.phoneRepoId || '',
        pcRepoId: v.pcRepoId || '',
        vaultRepoId: v.vaultRepoId || '',
      });
    }

    // PC Cloud Disk Flow 2: Google Sign-In Browser Session Exchange (`/pc/google-exchange`)
    if (request.method === 'POST' && url.pathname === '/pc/google-exchange') {
      const body = await request.json().catch(() => ({}));
      const sessionId = String(body.sessionId || '').trim();
      if (!sessionId) {
        return jsonResponse({ ok: false, error: 'Missing sessionId' }, 400);
      }
      let gSess = await doKvGet(env, `google_sess::${sessionId}`);
      if (!gSess) {
        const memSess = MEMORY_CACHE.get(`google_sess::${sessionId}`);
        if (memSess?.text) {
          try { gSess = JSON.parse(memSess.text); } catch (_) {}
        }
      }
      if (!gSess) {
        return jsonResponse({ ok: true, pending: true });
      }
      await doKvDelete(env, `google_sess::${sessionId}`);
      MEMORY_CACHE.delete(`google_sess::${sessionId}`);
      const idToken = String(gSess.idToken || '').trim();
      const apiKey = (env.FIREBASE_WEB_API_KEY || '').trim();
      let uid = '';
      let email = String(gSess.email || '').trim().toLowerCase();
      let displayName = String(gSess.displayName || email || 'CloudeX User').trim();

      const jwtClaims = idToken
        ? await verifyFirebaseJwtRS256(idToken, env.FIREBASE_PROJECT_ID || 'cloudex-bytex')
        : null;
      if (jwtClaims && jwtClaims.uid) {
        uid = jwtClaims.uid;
        if (jwtClaims.email) email = jwtClaims.email.trim().toLowerCase();
      } else if (idToken && apiKey) {
        const lookupRes = await fetch(
          `https://identitytoolkit.googleapis.com/v1/accounts:lookup?key=${apiKey}`,
          {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ idToken }),
          }
        );
        const lookupData = await lookupRes.json().catch(() => ({}));
        const fbUser = Array.isArray(lookupData.users) ? lookupData.users[0] : null;
        if (lookupRes.ok && fbUser && fbUser.localId) {
          uid = fbUser.localId;
          if (fbUser.email) email = fbUser.email.trim().toLowerCase();
        }
      }
      await hfDeleteFile(
        repoId,
        token,
        `users/google_sessions/${sessionId}.json`,
        `Consume Google PC login session ${sessionId}`
      ).catch(() => {});

      if (!uid) {
        return jsonResponse({ ok: false, error: 'Google token verification failed.' }, 401);
      }

      let dirCloudexId = '';
      if (email && token) {
        const emailKey = btoa(email).replace(/=/g, '').replace(/\+/g, '-').replace(/\//g, '_');
        const dirUser = await hfReadJson(repoId, token, `users/by_email/${emailKey}.json`);
        if (dirUser?.cloudexId) dirCloudexId = dirUser.cloudexId;
        if (dirUser?.displayName) displayName = dirUser.displayName;
      }

      const hit = await readPcVaultByAliases([uid, dirCloudexId, pcEmailAliasKey(email)]);
      if (hit.found && hit.vault) {
        return jsonResponse({
          ok: true,
          pending: false,
          uid,
          cloudexId: dirCloudexId || hit.vault.cloudexId || uid,
          email,
          displayName,
          idToken,
          hfToken: hit.vault.hfToken,
          phoneRepoId: hit.vault.phoneRepoId || '',
          pcRepoId: hit.vault.pcRepoId || '',
          vaultRepoId: hit.vault.vaultRepoId || '',
        });
      }
      return jsonResponse({
        ok: true,
        pending: false,
        needsHfKey: true,
        uid,
        cloudexId: dirCloudexId || uid,
        email,
        displayName,
        idToken,
      });
    }

    // PC Cloud Disk Flow 3: Sign in with CloudeX Email or Username + Password and fetch linked HF key
    if (request.method === 'POST' && url.pathname === '/pc/login') {
      const limited = checkEdgeRateLimit(request, 'pc_login', 12, 5 * 60 * 1000);
      if (limited) return limited;
      const apiKey = (env.FIREBASE_WEB_API_KEY || '').trim();
      const body = await request.json().catch(() => ({}));
      let identifier = (body.email || body.identifier || '').trim().toLowerCase();
      const password = (body.password || '').toString();
      if (!identifier || !password) {
        return jsonResponse({ ok: false, error: 'Email/username and password are required.' }, 400);
      }

      let dirUser = null;
      if (!identifier.includes('@') && env.MESSENGER_HUB) {
        try {
          const stub = env.MESSENGER_HUB.get(env.MESSENGER_HUB.idFromName('bytex-messenger-v1'));
          const sRes = await stub.fetch(`https://messenger-do.internal/users/search?q=${encodeURIComponent(identifier)}`);
          const sData = sRes.ok ? await sRes.json().catch(() => ({})) : {};
          const exact = (sData.results || []).find(
            (u) => String(u.username || '').toLowerCase() === identifier || String(u.cloudexId || '').toLowerCase() === identifier
          );
          if (exact?.cloudexId && token) {
            dirUser = await hfReadJson(repoId, token, `users/${exact.cloudexId}.json`);
            if (dirUser?.email && dirUser.email.includes('@')) {
              identifier = dirUser.email.trim().toLowerCase();
            }
          }
        } catch (_) {}
      }

      if (identifier.includes('@') && !dirUser && token) {
        const emailKey = btoa(identifier).replace(/=/g, '').replace(/\+/g, '-').replace(/\//g, '_');
        dirUser = await hfReadJson(repoId, token, `users/by_email/${emailKey}.json`);
      }

      let uid = '';
      let idToken = '';
      let displayName = dirUser?.displayName || identifier;
      const email = identifier.includes('@') ? identifier : (dirUser?.email || '');

      if (apiKey && email.includes('@')) {
        const signInRes = await fetch(
          `https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=${apiKey}`,
          {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({
              email,
              password,
              returnSecureToken: true,
            }),
          }
        );
        const signInData = await signInRes.json().catch(() => ({}));
        if (signInRes.ok && signInData.localId) {
          uid = signInData.localId;
          idToken = signInData.idToken || '';
          const rawDisplay = (signInData.displayName || '').toString();
          if (rawDisplay) {
            displayName = rawDisplay.includes('|') ? rawDisplay.split('|')[0] : rawDisplay;
          }
        }
      }

      // Fallback to CloudeX directory SHA-256 passwordHash verification
      if (!uid && dirUser && dirUser.passwordHash) {
        const pwBuf = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(password));
        const pwHex = [...new Uint8Array(pwBuf)].map((b) => b.toString(16).padStart(2, '0')).join('');
        if (pwHex === String(dirUser.passwordHash).toLowerCase()) {
          uid = dirUser.firebaseUid || dirUser.cloudexId;
          idToken = await signGatewaySession(
            { cloudexId: dirUser.cloudexId, email, displayName },
            env
          );
        }
      }

      if (!uid) {
        return jsonResponse({
          ok: false,
          error: 'Invalid credentials. If your account uses Google Sign-In or Phone, choose option [1] Pair Code or [2] Google Sign-In.',
        }, 401);
      }

      const hit = await readPcVaultByAliases([
        uid,
        dirUser?.cloudexId || '',
        dirUser?.firebaseUid || '',
        pcEmailAliasKey(email),
      ]);
      if (hit.found && hit.vault) {
        return jsonResponse({
          ok: true,
          uid,
          cloudexId: dirUser?.cloudexId || hit.vault.cloudexId || uid,
          email,
          displayName,
          idToken,
          hfToken: hit.vault.hfToken,
          phoneRepoId: hit.vault.phoneRepoId || '',
          pcRepoId: hit.vault.pcRepoId || '',
          vaultRepoId: hit.vault.vaultRepoId || '',
        });
      }
      return jsonResponse({
        ok: true,
        needsHfKey: true,
        uid,
        cloudexId: dirUser?.cloudexId || uid,
        email,
        displayName,
        idToken,
      });
    }

    // PC Cloud Disk Flow 4: Bound Phone Number OTP Sign-In (`/pc/phone-login`)
    if (request.method === 'POST' && url.pathname === '/pc/phone-login') {
      const limited = checkEdgeRateLimit(request, 'pc_phone_login', 10, 10 * 60 * 1000);
      if (limited) return limited;
      const body = await request.json().catch(() => ({}));
      const phone = String(body.phoneNumber || '').replace(/[^0-9+]/g, '');
      const code = String(body.otpCode || '').trim();
      const phoneKey = phone.replace(/[^0-9]/g, '');
      if (!phoneKey || code.length !== 6) {
        return jsonResponse({ ok: false, error: 'Enter the 6-digit verification code.' }, 400);
      }
      let otpRecord = await doKvGet(env, `phone_otp::${phoneKey}`);
      if (!otpRecord && token) {
        otpRecord = await hfReadJson(repoId, token, `users/phone_otp/${phoneKey}.json`);
      }
      if (!otpRecord || Number(otpRecord.attempts || 0) >= 5 || otpRecord.otpCode !== code) {
        return jsonResponse({ ok: false, error: 'Invalid 6-digit verification code.' }, 401);
      }
      if (otpRecord.expiresAt && Date.now() > otpRecord.expiresAt) {
        await doKvDelete(env, `phone_otp::${phoneKey}`);
        return jsonResponse({ ok: false, error: 'Verification code expired.' }, 410);
      }
      await doKvDelete(env, `phone_otp::${phoneKey}`);
      if (token) {
        const delOtp = hfDeleteFile(repoId, token, `users/phone_otp/${phoneKey}.json`, `Consume PC phone OTP ${phoneKey}`).catch(() => {});
        if (ctx && typeof ctx.waitUntil === 'function') ctx.waitUntil(delOtp);
      }
      const dirUser = token ? await hfReadJson(repoId, token, `users/by_phone/${phoneKey}.json`) : null;
      const cloudexId = dirUser?.cloudexId || `BYTEX-${phoneKey.slice(-5).padStart(5, '0')}`;
      const displayName = dirUser?.displayName || `CloudeX User (${phone})`;
      const idToken = await signGatewaySession({ cloudexId, email: phone, displayName }, env);

      const hit = await readPcVaultByAliases([
        cloudexId,
        dirUser?.firebaseUid || '',
        pcPhoneAliasKey(phone),
      ]);
      if (hit.found && hit.vault) {
        return jsonResponse({
          ok: true,
          uid: cloudexId,
          cloudexId,
          email: phone,
          displayName,
          idToken,
          hfToken: hit.vault.hfToken,
          phoneRepoId: hit.vault.phoneRepoId || '',
          pcRepoId: hit.vault.pcRepoId || '',
          vaultRepoId: hit.vault.vaultRepoId || '',
        });
      }
      return jsonResponse({
        ok: true,
        needsHfKey: true,
        uid: cloudexId,
        cloudexId,
        email: phone,
        displayName,
        idToken,
      });
    }

    // PC Remote Uninstall Coordination (`/pc/device/revoke`, `/pc/device/heartbeat`, `/pc/device/ack-uninstall`)
    if (request.method === 'POST' && url.pathname === '/pc/device/revoke') {
      const caller = await verifyCallerIdentity(request, env);
      if (!caller.authenticated) {
        return jsonResponse({ ok: false, error: 'Authentication required' }, 401);
      }
      const body = await request.json().catch(() => ({}));
      const deviceId = String(body.deviceId || '').trim().replace(/[^a-zA-Z0-9._-]/g, '');
      if (!deviceId) {
        return jsonResponse({ ok: false, error: 'Missing deviceId' }, 400);
      }
      const exp = Date.now() + 7 * 24 * 60 * 60 * 1000;
      const tombstone = { deviceId, revokedAt: new Date().toISOString(), expiresAt: exp };
      await doKvSet(env, `pc_revoke::${deviceId}`, tombstone, 7 * 24 * 60 * 60 * 1000);
      MEMORY_CACHE.set(`pc_revoke::${deviceId}`, {
        text: JSON.stringify(tombstone),
        freshUntil: exp,
        staleUntil: exp,
      });
      return jsonResponse({ ok: true, deviceId, status: 'uninstall' });
    }

    if (request.method === 'POST' && url.pathname === '/pc/device/heartbeat') {
      const body = await request.json().catch(() => ({}));
      const deviceId = String(body.deviceId || '').trim().replace(/[^a-zA-Z0-9._-]/g, '');
      if (!deviceId) {
        return jsonResponse({ ok: false, error: 'Missing deviceId' }, 400);
      }
      const kvRev = await doKvGet(env, `pc_revoke::${deviceId}`);
      if (kvRev || MEMORY_CACHE.get(`pc_revoke::${deviceId}`)) {
        return jsonResponse({ ok: true, action: 'uninstall' });
      }
      return jsonResponse({ ok: true, action: 'active' });
    }

    if (request.method === 'POST' && url.pathname === '/pc/device/ack-uninstall') {
      const body = await request.json().catch(() => ({}));
      const deviceId = String(body.deviceId || '').trim().replace(/[^a-zA-Z0-9._-]/g, '');
      if (!deviceId) {
        return jsonResponse({ ok: false, error: 'Missing deviceId' }, 400);
      }
      await doKvDelete(env, `pc_revoke::${deviceId}`);
      MEMORY_CACHE.delete(`pc_revoke::${deviceId}`);
      return jsonResponse({ ok: true, uninstalled: true });
    }

    const hostLower = url.hostname.toLowerCase();
    const isCloudearnHost =
      hostLower === 'cloudearn.bytex.work' || hostLower.startsWith('cloudearn.');

    if (request.method === 'GET' && url.pathname === '/robots.txt') {
      const robots = [
        'User-agent: *',
        'Allow: /',
        'Disallow: /api/',
        `Sitemap: ${url.origin}/sitemap.xml`,
      ].join('\n');
      return new Response(robots, {
        status: 200,
        headers: { 'Content-Type': 'text/plain; charset=utf-8', 'Cache-Control': 'public, max-age=3600' },
      });
    }

    if (request.method === 'GET' && url.pathname === '/sitemap.xml') {
      const today = new Date().toISOString().slice(0, 10);
      const xmlEscape = (s) =>
        String(s || '')
          .replace(/&/g, '&amp;')
          .replace(/</g, '&lt;')
          .replace(/>/g, '&gt;')
          .replace(/"/g, '&quot;');
      const urls = [`${url.origin}/`];
      if (isCloudearnHost) {
        urls.push(
          `${url.origin}/?tab=subject`,
          `${url.origin}/?tab=play`,
          `${url.origin}/?tab=btx`
        );
        try {
          const idx = await hfReadJson(learnRepoId, token, 'learn/index.json');
          const courseList = Array.isArray(idx?.courses) ? idx.courses : [];
          for (const c of courseList.slice(0, 60)) {
            if (c?.id && c.status !== 'archived') {
              urls.push(`${url.origin}/?course=${encodeURIComponent(String(c.id))}`);
            }
          }
        } catch (_) {}
      }
      const entries = urls
        .map(
          (loc, i) => `  <url>
    <loc>${xmlEscape(loc)}</loc>
    <lastmod>${today}</lastmod>
    <changefreq>${i === 0 ? 'daily' : 'weekly'}</changefreq>
    <priority>${i === 0 ? '1.0' : i < 4 ? '0.9' : '0.8'}</priority>
  </url>`
        )
        .join('\n');
      const xml = `<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n${entries}\n</urlset>`;
      return new Response(xml, {
        status: 200,
        headers: { 'Content-Type': 'application/xml; charset=utf-8', 'Cache-Control': 'public, max-age=3600' },
      });
    }

    if (url.pathname === '/health' || url.pathname === '/api/system/health') {
      const caller = await verifyCallerIdentity(request, env);
      let messengerStats = null;
      if (url.pathname === '/api/system/health' && env.MESSENGER_HUB) {
        try {
          const stub = env.MESSENGER_HUB.get(env.MESSENGER_HUB.idFromName('bytex-messenger-v1'));
          const doRes = await stub.fetch('https://messenger-hub.internal/health');
          if (doRes.ok) messengerStats = await doRes.json();
        } catch (_) {}
      }
      const totalReads = EDGE_METRICS.cacheHits + EDGE_METRICS.cacheStaleHits + EDGE_METRICS.cacheMisses;
      const hitRatio =
        totalReads > 0
          ? Number((((EDGE_METRICS.cacheHits + EDGE_METRICS.cacheStaleHits) / totalReads) * 100).toFixed(1))
          : 0;
      return jsonResponse({
        ok: true,
        service: 'cloudex-bytex-gateway',
        version: '1.5.0',
        edgeColo: request.cf?.colo || 'EDGE',
        edgeCountry: request.cf?.country || '',
        uptimeSeconds: Math.floor((Date.now() - WORKER_BOOT_TIME) / 1000),
        sharingRepo: repoId,
        learnRepo: learnRepoId,
        otaRepo: otaRepoId,
        tokenConfigured: Boolean(token),
        firebaseProjectId: env.FIREBASE_PROJECT_ID || 'cloudex-bytex',
        callerAuth: {
          authenticated: caller.authenticated,
          cryptoVerified: Boolean(caller.cryptoVerified),
          scheme: caller.authScheme || 'anonymous',
        },
        edgeCache: {
          entries: MEMORY_CACHE.size,
          inflight: INFLIGHT_READS.size,
          hitRatioPercent: hitRatio,
          ...EDGE_METRICS,
        },
        messengerHub: messengerStats,
      });
    }

    // Edge Music Studio Catalog Accelerator (15m fresh + 60m SWR + Single-Flight Coalescing)
    if (request.method === 'GET' && url.pathname === '/api/music/catalog') {
      const chart = (url.searchParams.get('chart') || 'global').trim().toLowerCase();
      const limit = Math.min(50, Math.max(10, Number(url.searchParams.get('limit') || 25)));
      const countryMap = {
        global: 'us',
        english: 'us',
        kpop: 'kr',
        melayu: 'my',
        indonesia: 'id',
        cpop: 'tw',
      };
      const cc = countryMap[chart] || 'us';
      const cacheKey = `music_catalog::${cc}::${limit}`;
      const cached = cacheGetEntry(cacheKey);
      if (cached && cached.isFresh) {
        EDGE_METRICS.cacheHits += 1;
        return new Response(cached.text, {
          status: 200,
          headers: {
            'Content-Type': 'application/json; charset=utf-8',
            'Cache-Control': 'public, max-age=300, stale-while-revalidate=900',
            'X-Edge-Cache': 'HIT',
            ...CORS_HEADERS,
          },
        });
      }
      const upstreamUrl = `https://itunes.apple.com/${cc}/rss/topsongs/limit=${limit}/json`;
      const fetched = await fetchAndCacheText(
        cacheKey,
        upstreamUrl,
        { 'User-Agent': 'CloudeX-Music-Edge/1.5' },
        15 * 60 * 1000,
        60 * 60 * 1000,
        true
      );
      if (!fetched.ok || !fetched.text) {
        if (cached?.text) {
          return new Response(cached.text, {
            status: 200,
            headers: {
              'Content-Type': 'application/json; charset=utf-8',
              'X-Edge-Cache': 'STALE',
              ...CORS_HEADERS,
            },
          });
        }
        return jsonResponse({ ok: false, error: 'Catalog upstream unavailable' }, 502);
      }
      return new Response(fetched.text, {
        status: 200,
        headers: {
          'Content-Type': 'application/json; charset=utf-8',
          'Cache-Control': 'public, max-age=300, stale-while-revalidate=900',
          'X-Edge-Cache': 'MISS',
          ...CORS_HEADERS,
        },
      });
    }

    // System OTA Gateway endpoints backed by isolated numeric OTA dataset (Single-Flight + 15s fresh / 120s SWR)
    if (request.method === 'GET' && url.pathname === '/api/ota/version') {
      const otaRes = await hfReadTextCached(otaRepoId, token, 'app_updates/version.json', {
        ttlMs: 15 * 1000,
        swrMs: 120 * 1000,
      });
      if (!otaRes.ok || !otaRes.text) {
        return jsonResponse({ ok: false, error: `OTA manifest unavailable (${otaRes.status})` }, 404);
      }
      return new Response(otaRes.text, {
        status: 200,
        headers: {
          'Content-Type': 'application/json; charset=utf-8',
          'Cache-Control': 'public, max-age=10, stale-while-revalidate=60',
          'X-Edge-Cache': otaRes.cacheState || 'MISS',
          ...CORS_HEADERS,
        },
      });
    }

    if (request.method === 'GET' && url.pathname === '/api/ota/history') {
      const histRes = await hfReadTextCached(otaRepoId, token, 'app_updates/versions_history.json', {
        ttlMs: 30 * 1000,
        swrMs: 300 * 1000,
      });
      if (!histRes.ok || !histRes.text) {
        return jsonResponse({ ok: false, error: `OTA history unavailable (${histRes.status})` }, 404);
      }
      return new Response(histRes.text, {
        status: 200,
        headers: {
          'Content-Type': 'application/json; charset=utf-8',
          'Cache-Control': 'public, max-age=20, stale-while-revalidate=120',
          'X-Edge-Cache': histRes.cacheState || 'MISS',
          ...CORS_HEADERS,
        },
      });
    }

    if (request.method === 'GET' && url.pathname === '/api/ota/ui-config') {
      const uiRes = await hfReadTextCached(otaRepoId, token, 'app_updates/ui_config.json', {
        ttlMs: 30 * 1000,
        swrMs: 300 * 1000,
      });
      if (!uiRes.ok || !uiRes.text) {
        return jsonResponse({ ok: false, error: `UI config unavailable (${uiRes.status})` }, 404);
      }
      return new Response(uiRes.text, {
        status: 200,
        headers: {
          'Content-Type': 'application/json; charset=utf-8',
          'Cache-Control': 'public, max-age=20, stale-while-revalidate=120',
          'X-Edge-Cache': uiRes.cacheState || 'MISS',
          ...CORS_HEADERS,
        },
      });
    }

    if (request.method === 'GET' && url.pathname === '/api/ota/download') {
      return Response.redirect(
        `https://huggingface.co/datasets/${otaRepoId}/resolve/main/app_updates/CloudeX.apk`,
        302
      );
    }

    if (request.method === 'POST' && url.pathname === '/api/ota/broadcast-push') {
      const authHeader = request.headers.get('Authorization') || '';
      const bearer = authHeader.startsWith('Bearer ') ? authHeader.slice(7).trim() : '';
      if (!token || !bearer || bearer !== token) {
        return jsonResponse({ ok: false, error: 'Unauthorized OTA push publisher' }, 401);
      }
      MEMORY_CACHE.delete(`${otaRepoId}::app_updates/version.json`);
      MEMORY_CACHE.delete(`${otaRepoId}::app_updates/versions_history.json`);

      const body = await request.json().catch(() => ({}));
      const version = String(body.version || '').trim();
      const versionCode = String(body.versionCode || '').trim();
      const releaseNotes = String(body.releaseNotes || '').trim();
      if (!version) {
        return jsonResponse({ ok: false, error: 'Missing version' }, 400);
      }

      const fcmAuth = await getEdgeFcmAccessToken(env);
      if (!fcmAuth?.accessToken) {
        return jsonResponse({ ok: false, error: 'FCM service account is not configured' }, 503);
      }

      const firstLine = releaseNotes.split('\n').map((s) => s.replace(/^[•\-*]\s*/, '').trim()).find(Boolean) || '';
      const notifTitle = `CloudeX Update v${version} Available`;
      const notifBody = firstLine
        ? `${firstLine.slice(0, 140)}${firstLine.length > 140 ? '...' : ''}`
        : `CloudeX v${version} is ready. Tap to install now.`;

      const fcmUrl = `https://fcm.googleapis.com/v1/projects/${encodeURIComponent(fcmAuth.projectId)}/messages:send`;
      const fcmPayload = {
        message: {
          topic: 'cloudex_ota_updates',
          notification: {
            title: notifTitle,
            body: notifBody,
          },
          data: {
            type: 'ota_update',
            open_ota_update: 'true',
            version,
            versionCode,
            releaseNotes: releaseNotes.slice(0, 600),
          },
          android: {
            priority: 'HIGH',
            ttl: '259200s',
            collapse_key: 'cloudex_ota_latest',
            notification: {
              channel_id: 'cloudex_ota_updates_v2',
              sound: 'default',
              default_vibrate_timings: true,
              notification_priority: 'PRIORITY_HIGH',
              visibility: 'PUBLIC',
              tag: 'cloudex_ota_latest',
            },
          },
        },
      };

      const fcmRes = await fetch(fcmUrl, {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${fcmAuth.accessToken}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify(fcmPayload),
      });
      const fcmJson = await fcmRes.json().catch(() => ({}));

      // Also push directly to all registered device_tokens in MessengerHubDO for devices that
      // have not yet subscribed to the new topic prior to installing this update.
      if (env.MESSENGER_HUB) {
        const stub = env.MESSENGER_HUB.get(env.MESSENGER_HUB.idFromName('bytex-messenger-v1'));
        const directTask = stub
          .fetch('https://messenger-hub.internal/broadcast-ota', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({
              version,
              versionCode,
              title: notifTitle,
              body: notifBody,
              releaseNotes: releaseNotes.slice(0, 600),
            }),
          })
          .catch(() => {});
        if (ctx && typeof ctx.waitUntil === 'function') {
          ctx.waitUntil(directTask);
        } else {
          await directTask;
        }
      }

      return jsonResponse({
        ok: fcmRes.ok,
        topic: 'cloudex_ota_updates',
        fcmStatus: fcmRes.status,
        messageId: fcmJson?.name || null,
      }, fcmRes.ok ? 200 : 502);
    }

    const socialResponse = await handleSocialApiRequest({
      request,
      url,
      env,
      jsonResponse,
      corsHeaders: CORS_HEADERS,
    });
    if (socialResponse) return socialResponse;

    if (url.pathname.startsWith('/api/index/')) {
      return await handleCloudIndexRequest(request, env, url, verifyCallerIdentity);
    }

    if (url.pathname.startsWith('/api/crp/') || url.pathname.startsWith('/api/ai/vision')) {
      const caller = await verifyCallerIdentity(request, env);
      const crpResponse = await handleCrpApiRequest({
        request,
        url,
        env,
        caller,
        jsonResponse,
        corsHeaders: CORS_HEADERS,
      });
      if (crpResponse) return crpResponse;
    }

    // Shared On-Device Local AI Model Proxy (uses server-side env.HF_BYTEX_TOKEN
    // so all CloudeX users can download LiteRT .task / .bin models without exposing
    // the shared Hugging Face token in the APK).
    if (
      request.method === 'GET' &&
      (url.pathname === '/api/ai/local-models/tree' ||
        url.pathname === '/api/ai/local-models/download')
    ) {
      const repoId = (url.searchParams.get('repo') || '').trim();
      if (!/^[a-zA-Z0-9._-]+\/[a-zA-Z0-9._-]+$/.test(repoId)) {
        return jsonResponse({ error: 'Invalid Hugging Face repo ID.' }, 400);
      }
      const hfToken = (env.HF_BYTEX_TOKEN || '').trim();
      const upstreamHeaders = {
        'User-Agent': 'CloudeX-LocalAI-Proxy/1.0',
        ...(hfToken ? { Authorization: `Bearer ${hfToken}` } : {}),
      };

      if (url.pathname === '/api/ai/local-models/tree') {
        const treeRes = await fetch(
          `https://huggingface.co/api/models/${repoId}/tree/main`,
          { headers: { ...upstreamHeaders, Accept: 'application/json' } }
        );
        const bodyText = await treeRes.text();
        return new Response(bodyText, {
          status: treeRes.status,
          headers: {
            ...CORS_HEADERS,
            'Content-Type': 'application/json',
            'Cache-Control': 'public, max-age=300',
          },
        });
      }

      const fileName = (url.searchParams.get('file') || '').trim();
      if (
        !fileName ||
        fileName.includes('..') ||
        !/^[a-zA-Z0-9._/-]+\.(litertlm|task|bin)$/i.test(fileName)
      ) {
        return jsonResponse(
          { error: 'Only .litertlm, .task, and .bin model files are allowed.' },
          400
        );
      }
      const encodedFile = fileName
        .split('/')
        .map((seg) => encodeURIComponent(seg))
        .join('/');
      const dlUrl = `https://huggingface.co/${repoId}/resolve/main/${encodedFile}?download=true`;
      const dlRes = await fetch(dlUrl, {
        headers: upstreamHeaders,
        redirect: 'follow',
      });
      if (!dlRes.ok) {
        return jsonResponse(
          {
            error: `Upstream Hugging Face returned HTTP ${dlRes.status}`,
            status: dlRes.status,
          },
          dlRes.status
        );
      }
      const outHeaders = new Headers(CORS_HEADERS);
      outHeaders.set(
        'Content-Type',
        dlRes.headers.get('Content-Type') || 'application/octet-stream'
      );
      const contentLen = dlRes.headers.get('Content-Length');
      if (contentLen) outHeaders.set('Content-Length', contentLen);
      outHeaders.set(
        'Content-Disposition',
        `attachment; filename="${fileName.split('/').pop()}"`
      );
      return new Response(dlRes.body, {
        status: 200,
        headers: outHeaders,
      });
    }

    // Advanced Multi-Source AI Web Search & Live Webpage Reader (No Wikipedia)
    // Priority #1: Tavily / Brave Search (if API keys set in Worker Secrets)
    // Priority #2 (Zero-Key, Always Active): Bing Full Web + DuckDuckGo + Google News (MY) + Deep Webpage Reader
    if (
      (request.method === 'POST' || request.method === 'GET') &&
      url.pathname === '/api/ai/web-search'
    ) {
      return handleAiWebSearch(request, url, env);
    }

    // 7-Language Cloud Dictionary & Translation Proxy (BM, EN, ZH, KO, JA, TH, AR)
    // Gives Local AI accurate translations, romanization/pinyin/romaji, and definitions with 0 MB phone storage.
    if (
      (request.method === 'POST' || request.method === 'GET') &&
      url.pathname === '/api/ai/dictionary'
    ) {
      return handleAiDictionary(request, url);
    }

    // CloudeX AI Tool Ecosystem — HF Public Library Manifest & Autonomous Web Tool Discovery
    if (request.method === 'GET' && url.pathname === '/api/ai/tools/catalog') {
      return handleAiToolsCatalog();
    }
    if (request.method === 'POST' && url.pathname === '/api/ai/tools/discover') {
      return handleAiToolsDiscover(request, env);
    }
    if (request.method === 'POST' && url.pathname === '/api/ai/image-gen') {
      return handleAiImageGen(request, env);
    }
    if (request.method === 'POST' && url.pathname === '/api/ai/web-builder/deploy') {
      return handleAiWebAppDeploy(request, env);
    }
    if (request.method === 'POST' && url.pathname === '/api/ai/apk-factory/build') {
      return handleAiApkFactoryBuild(request, env);
    }
    if (request.method === 'GET' && url.pathname === '/api/ai/apk-factory/status') {
      return handleAiApkFactoryStatus(request, url, env);
    }
    if (request.method === 'POST' && url.pathname === '/api/ai/transcribe') {
      return handleAiTranscribe(request, env);
    }
    if (request.method === 'GET' && url.pathname.startsWith('/apps/')) {
      return handleServeDeployedApp(url, env);
    }

    // Standalone Cloudearn Web App Routing (https://cloudearn.bytex.work)
    if (
      isCloudearnHost &&
      env.ASSETS &&
      (request.method === 'GET' || request.method === 'HEAD') &&
      !url.pathname.startsWith('/api/') &&
      !url.pathname.startsWith('/pc') &&
      !url.pathname.startsWith('/users/') &&
      !url.pathname.startsWith('/shares/') &&
      !url.pathname.startsWith('/friend_requests/') &&
      !url.pathname.startsWith('/ws') &&
      !url.pathname.startsWith('/call/')
    ) {
      let assetPath = '';
      if (
        url.pathname === '/' ||
        url.pathname === '/index.html' ||
        /^\/quiz\/[a-zA-Z0-9_-]+$/.test(url.pathname) ||
        /^\/course\/[a-zA-Z0-9_-]+$/.test(url.pathname)
      ) {
        assetPath = '/web-apps/cloudearn/index.html';
      } else if (url.pathname === '/favicon.ico') {
        assetPath = '/web-apps/shared/cloudearn_icon.png';
      } else if (url.pathname.startsWith('/shared/')) {
        assetPath = `/web-apps${url.pathname}`;
      } else if (url.pathname.startsWith('/web-apps/')) {
        assetPath = url.pathname;
      } else if (url.pathname.startsWith('/assets/subjects/')) {
        assetPath = `/web-apps/cloudearn${url.pathname}`;
      } else if (url.pathname.startsWith('/assets/')) {
        assetPath = url.pathname;
      } else {
        assetPath = `/web-apps/cloudearn${url.pathname}`;
      }

      const assetUrl = new URL(request.url);
      assetUrl.pathname = assetPath;
      const assetRes = await env.ASSETS.fetch(new Request(assetUrl.toString(), request));
      if (assetRes.status !== 404) {
        const headers = new Headers(assetRes.headers);
        if (assetPath.endsWith('.webmanifest')) {
          headers.set('Content-Type', 'application/manifest+json; charset=utf-8');
        } else if (assetPath.endsWith('opensearch.xml')) {
          headers.set('Content-Type', 'application/opensearchdescription+xml; charset=utf-8');
        } else if (assetPath.endsWith('/index.html')) {
          headers.set('Cache-Control', 'public, max-age=60, stale-while-revalidate=300');
        }
        return new Response(assetRes.body, {
          status: assetRes.status,
          headers,
        });
      }
    }

    if (
      request.method === 'GET' &&
      (url.pathname === '/' ||
        url.pathname === '/admin' ||
        /^\/quiz\/[a-zA-Z0-9_-]+$/.test(url.pathname))
    ) {
      const html = renderWebPortalHtml({
        origin: url.origin,
        firebaseApiKey: (env.FIREBASE_WEB_API_KEY || '').trim(),
        firebaseProjectId: (env.FIREBASE_PROJECT_ID || 'cloudex-bytex').trim(),
      });
      return new Response(html, {
        status: 200,
        headers: {
          'Content-Type': 'text/html; charset=utf-8',
          'Cache-Control': 'no-cache',
        },
      });
    }

    // Free Web Call Portal for Virtual Number (`GET /call/:number`)
    const callMatch = url.pathname.match(/^\/call\/([+0-9A-Za-z_-]+)$/);
    if (request.method === 'GET' && callMatch && env.MESSENGER_HUB) {
      const rawNumber = decodeURIComponent(callMatch[1] || '').trim();
      const digits = rawNumber.replace(/[^0-9]/g, '');
      const stub = env.MESSENGER_HUB.get(env.MESSENGER_HUB.idFromName('bytex-messenger-v1'));
      const lookupRes = await stub.fetch(
        new Request(`https://messenger-do.internal/virtual-number/lookup?number=${encodeURIComponent(digits || rawNumber)}`)
      );
      const lookup = await lookupRes.json().catch(() => ({ ok: false }));
      const target = lookup.ok ? lookup.target : null;
      const safeEscape = (s) =>
        String(s || '')
          .replace(/&/g, '&amp;')
          .replace(/</g, '&lt;')
          .replace(/>/g, '&gt;')
          .replace(/"/g, '&quot;');
      const displayTitle = target ? safeEscape(target.displayName || 'CloudeX User') : 'Virtual Number';
      const displayNum = safeEscape(target?.virtualNumber || lookup.virtualNumber || rawNumber);
      const statusText = target
        ? (target.online ? 'Available on CloudeX Internet Call' : 'Tap Call to ring their CloudeX app')
        : safeEscape(lookup.error || 'This virtual number is unavailable.');
      const deepLink = `cloudex://call?number=${encodeURIComponent(digits || rawNumber)}`;
      const html = `<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width,initial-scale=1" />
  <title>${displayTitle} (${displayNum}) | Cloudhat Call</title>
  <style>
    :root {
      color-scheme: light dark;
      --bg: #F5F7FA; --card: #FFFFFF; --surface2: #EEF2F7; --border: #D8DEE9; --text: #0F172A; --sub: #475569; --accent: #0A6CFF; --danger: #DC2626; --ok: #15803D;
    }
    @media (prefers-color-scheme: dark) {
      :root {
        --bg: #0A0B0E; --card: #14171D; --surface2: #1D222C; --border: #2A313D; --text: #F8FAFC; --sub: #94A3B8; --accent: #0A6CFF; --danger: #EF4444; --ok: #22C55E;
      }
    }
    * { box-sizing: border-box; }
    body { margin: 0; min-height: 100vh; display: grid; place-items: center; padding: 20px; background: var(--bg); color: var(--text); font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif; }
    .card { width: 100%; max-width: 440px; background: var(--card); border: 1px solid var(--border); border-radius: 20px; padding: 24px; }
    .pill { display: inline-flex; align-items: center; gap: 6px; padding: 5px 11px; border-radius: 999px; background: var(--surface2); border: 1px solid var(--border); font-size: 12px; font-weight: 700; color: var(--accent); }
    h1 { margin: 14px 0 4px; font-size: 22px; line-height: 1.2; }
    .num { font-family: ui-monospace, SFMono-Regular, Menlo, monospace; font-size: 17px; font-weight: 700; margin: 0 0 6px; }
    .sub { margin: 0 0 18px; color: var(--sub); font-size: 14px; line-height: 1.45; }
    .input { width: 100%; padding: 12px 14px; border-radius: 12px; border: 1px solid var(--border); background: var(--surface2); color: var(--text); font-size: 14px; margin-bottom: 12px; }
    .row { display: grid; grid-template-columns: 1fr 1fr; gap: 10px; margin-bottom: 10px; }
    .btn { width: 100%; min-height: 46px; padding: 12px 14px; border-radius: 12px; border: 1px solid transparent; font-size: 14px; font-weight: 700; cursor: pointer; display: inline-flex; align-items: center; justify-content: center; text-decoration: none; }
    .btn-primary { background: var(--accent); color: #FFFFFF; }
    .btn-secondary { background: var(--surface2); color: var(--text); border-color: var(--border); }
    .btn-danger { background: var(--danger); color: #FFFFFF; }
    .video-wrap { display: none; margin: 14px 0; border-radius: 14px; overflow: hidden; border: 1px solid var(--border); background: #000; position: relative; aspect-ratio: 4/3; }
    .video-wrap.active { display: block; }
    video { width: 100%; height: 100%; object-fit: cover; }
    #localVid { position: absolute; right: 10px; bottom: 10px; width: 92px; height: 124px; border-radius: 10px; border: 1px solid rgba(255,255,255,0.28); background: #111; }
    .status-bar { padding: 10px 12px; border-radius: 12px; background: var(--surface2); border: 1px solid var(--border); font-size: 13px; color: var(--text); margin-bottom: 12px; display: none; }
    .status-bar.show { display: block; }
    .note { margin: 12px 0 0; font-size: 12px; color: var(--sub); text-align: center; line-height: 1.4; }
  </style>
</head>
<body>
  <main class="card">
    <span class="pill">FREE INTERNET CALL · \$0 WEBRTC</span>
    <h1>${displayTitle}</h1>
    <p class="num">${displayNum}</p>
    <p class="sub">${statusText}</p>
    <div id="statusBar" class="status-bar"></div>
    <div id="videoWrap" class="video-wrap">
      <video id="remoteVid" autoplay playsinline></video>
      <video id="localVid" autoplay playsinline muted></video>
    </div>
    ${target ? `
      <input id="guestName" class="input" type="text" maxlength="40" placeholder="Your name (optional, e.g. Ahmad)" />
      <div class="row" id="dialActions">
        <button class="btn btn-primary" onclick="startWebCall(false)">Voice Call (\$0)</button>
        <button class="btn btn-secondary" onclick="startWebCall(true)">Video Call (\$0)</button>
      </div>
      <div class="row" id="liveActions" style="display:none">
        <button class="btn btn-secondary" id="muteBtn" onclick="toggleMute()">Mute Mic</button>
        <button class="btn btn-danger" onclick="endWebCall()">End Call</button>
      </div>
    ` : ''}
    <a class="btn btn-secondary" href="${safeEscape(deepLink)}">Open in CloudeX App</a>
    <p class="note">Connects directly over Wi-Fi/Mobile Data via WebRTC. No account or SIM carrier fee needed.</p>
  </main>
  <script>
    const TARGET_DIGITS = ${JSON.stringify(digits || rawNumber)};
    let pc = null, localStream = null, activeCallId = null, activeGuestId = null, pollTimer = null, muted = false;
    const appliedIce = new Set();
    const statusEl = document.getElementById('statusBar');
    function setStatus(msg) {
      if (!statusEl) return;
      statusEl.textContent = msg;
      statusEl.classList.add('show');
    }
    async function startWebCall(isVideo) {
      if (activeCallId) return;
      const callerName = (document.getElementById('guestName')?.value || '').trim() || 'Web Guest Caller';
      setStatus('Requesting microphone' + (isVideo ? ' & camera' : '') + '...');
      try {
        localStream = await navigator.mediaDevices.getUserMedia({ audio: true, video: isVideo });
        if (isVideo) {
          document.getElementById('videoWrap').classList.add('active');
          document.getElementById('localVid').srcObject = localStream;
        }
        pc = new RTCPeerConnection({
          iceServers: [{ urls: 'stun:stun.l.google.com:19302' }, { urls: 'stun:stun.cloudflare.com:3478' }]
        });
        for (const t of localStream.getTracks()) pc.addTrack(t, localStream);
        pc.ontrack = (e) => {
          const rv = document.getElementById('remoteVid');
          if (rv && e.streams[0]) rv.srcObject = e.streams[0];
          if (!isVideo) {
            const a = new Audio();
            a.srcObject = e.streams[0];
            a.play().catch(() => {});
          }
          setStatus('Connected over CloudeX Free WebRTC');
        };
        const offer = await pc.createOffer();
        await pc.setLocalDescription(offer);
        const startRes = await fetch('/messenger/guest-call/start', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            number: TARGET_DIGITS,
            callerName,
            callType: isVideo ? 'video' : 'audio',
            offer: { sdp: offer.sdp, type: offer.type }
          })
        });
        const startData = await startRes.json();
        if (!startData.ok) {
          setStatus(startData.error || 'Could not ring virtual number');
          cleanup();
          return;
        }
        activeCallId = startData.callId;
        activeGuestId = startData.guestId || null;
        document.getElementById('dialActions').style.display = 'none';
        document.getElementById('liveActions').style.display = 'grid';
        setStatus('Ringing ' + (startData.displayName || 'CloudeX') + '...');
        pc.onicecandidate = (ev) => {
          if (!ev.candidate || !activeCallId) return;
          fetch('/messenger/guest-call/ice', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ callId: activeCallId, guestId: activeGuestId, candidate: ev.candidate.toJSON() })
          }).catch(() => {});
        };
        pollTimer = setInterval(pollState, 1200);
      } catch (err) {
        setStatus('Call error: ' + (err && err.message ? err.message : String(err)));
        cleanup();
      }
    }
    async function pollState() {
      if (!activeCallId || !pc) return;
      const res = await fetch('/messenger/guest-call/state?callId=' + encodeURIComponent(activeCallId)).catch(() => null);
      if (!res || !res.ok) return;
      const data = await res.json().catch(() => null);
      if (!data) return;
      if (!data.active) {
        setStatus('Call ' + (data.status || 'ended'));
        cleanup();
        return;
      }
      if (data.answer && !pc.currentRemoteDescription) {
        await pc.setRemoteDescription(new RTCSessionDescription(data.answer));
        setStatus('Connected over CloudeX Free WebRTC');
      }
      for (const c of (data.calleeIce || [])) {
        const key = (c.candidate || '') + '|' + (c.sdpMid || '');
        if (appliedIce.has(key)) continue;
        appliedIce.add(key);
        await pc.addIceCandidate(new RTCIceCandidate(c)).catch(() => {});
      }
    }
    function toggleMute() {
      muted = !muted;
      if (localStream) {
        for (const t of localStream.getAudioTracks()) t.enabled = !muted;
      }
      const btn = document.getElementById('muteBtn');
      if (btn) btn.textContent = muted ? 'Unmute Mic' : 'Mute Mic';
    }
    async function endWebCall() {
      const cid = activeCallId;
      cleanup();
      setStatus('Call ended');
      if (cid) {
        await fetch('/messenger/guest-call/end', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ callId: cid, reason: 'ended' })
        }).catch(() => {});
      }
    }
    function cleanup() {
      if (pollTimer) { clearInterval(pollTimer); pollTimer = null; }
      activeCallId = null;
      activeGuestId = null;
      if (pc) { try { pc.close(); } catch (_) {} pc = null; }
      if (localStream) { for (const t of localStream.getTracks()) t.stop(); localStream = null; }
      const da = document.getElementById('dialActions');
      const la = document.getElementById('liveActions');
      if (da) da.style.display = 'grid';
      if (la) la.style.display = 'none';
      document.getElementById('videoWrap')?.classList.remove('active');
    }
  </script>
</body>
</html>`;
      return new Response(html, {
        status: target ? 200 : 404,
        headers: { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-cache' },
      });
    }

    // Smart Invite Landing Page (`GET /invite/:code`)
    const inviteMatch = url.pathname.match(/^\/invite\/([A-Za-z0-9_-]+)$/);
    if (request.method === 'GET' && inviteMatch && env.MESSENGER_HUB) {
      const code = inviteMatch[1].toUpperCase();
      const stub = env.MESSENGER_HUB.get(env.MESSENGER_HUB.idFromName('bytex-messenger-v1'));
      const infoRes = await stub.fetch(
        new Request(`https://messenger-do.internal/invites/info?code=${encodeURIComponent(code)}`)
      );
      const info = await infoRes.json().catch(() => ({ ok: false }));
      const inv = info.ok ? info.invite : null;
      const safeEscape = (s) =>
        String(s || '')
          .replace(/&/g, '&amp;')
          .replace(/</g, '&lt;')
          .replace(/>/g, '&gt;')
          .replace(/"/g, '&quot;');
      const titleText = inv
        ? safeEscape(inv.title || 'CloudeX Invitation')
        : 'Invite Unavailable';
      const subText = inv
        ? `Shared by ${safeEscape(inv.creatorName || inv.creatorId)} (${safeEscape(inv.kind)})`
        : 'This invite code may have expired or does not exist.';
      const html = `<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width,initial-scale=1" />
  <title>${titleText} | CloudeX</title>
  <style>
    :root {
      color-scheme: light dark;
      --bg: #F5F7FA; --card: #FFFFFF; --border: #D8DEE9; --text: #111827; --sub: #4B5563; --accent: #005CE6; --accent-fg: #FFFFFF;
    }
    @media (prefers-color-scheme: dark) {
      :root {
        --bg: #0D0F12; --card: #161A20; --border: #2A313D; --text: #F9FAFB; --sub: #9CA3AF; --accent: #0A6CFF; --accent-fg: #FFFFFF;
      }
    }
    body { margin: 0; min-height: 100vh; display: grid; place-items: center; padding: 24px; background: var(--bg); color: var(--text); font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif; }
    .card { width: 100%; max-width: 440px; background: var(--card); border: 1px solid var(--border); border-radius: 18px; padding: 24px; box-sizing: border-box; }
    .badge { display: inline-block; padding: 5px 10px; border-radius: 999px; background: var(--accent); color: var(--accent-fg); font-size: 12px; font-weight: 700; letter-spacing: 0.04em; }
    h1 { margin: 14px 0 6px; font-size: 22px; line-height: 1.25; }
    p { margin: 0 0 18px; color: var(--sub); font-size: 14px; line-height: 1.5; }
    .code { padding: 14px 16px; border-radius: 12px; border: 1px dashed var(--border); font-family: ui-monospace, SFMono-Regular, Menlo, monospace; font-size: 22px; font-weight: 700; letter-spacing: 0.14em; text-align: center; margin-bottom: 16px; user-select: all; }
    .btn { width: 100%; padding: 12px 16px; border-radius: 12px; border: none; background: var(--accent); color: var(--accent-fg); font-size: 15px; font-weight: 600; cursor: pointer; }
    .note { margin-top: 14px; font-size: 13px; color: var(--sub); text-align: center; }
  </style>
</head>
<body>
  <main class="card">
    <span class="badge">CLOUDEX SMART INVITE</span>
    <h1>${titleText}</h1>
    <p>${subText}</p>
    <div class="code" id="inviteCode">${safeEscape(code)}</div>
    <button class="btn" onclick="navigator.clipboard&&navigator.clipboard.writeText('${safeEscape(code)}');this.textContent='Code Copied'">Copy Invite Code</button>
    <p class="note">Open CloudeX, go to Friends &amp; Sharing, tap Invites, and enter this code to join or save.</p>
  </main>
</body>
</html>`;
      return new Response(html, {
        status: inv ? 200 : 404,
        headers: { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-cache' },
      });
    }

    if (!token) {
      return jsonResponse(
        {
          ok: false,
          error: 'HF_BYTEX_TOKEN secret is not configured on the Cloudflare Worker.',
        },
        503
      );
    }

    const caller = await verifyCallerIdentity(request, env);

    // Public Production Bot HTTP API (`/bot/<token>/<method>`)
    if (url.pathname.startsWith('/bot/') && env.MESSENGER_HUB) {
      const stub = env.MESSENGER_HUB.get(env.MESSENGER_HUB.idFromName('bytex-messenger-v1'));
      const forwardUrl = new URL(request.url);
      return stub.fetch(new Request(forwardUrl.toString(), {
        method: request.method,
        headers: request.headers,
        body: request.method === 'GET' || request.method === 'HEAD' ? undefined : request.body,
      }));
    }

    // Rich Link Preview Image Proxy (`/api/link-preview-image?url=...`)
    // Prevents 403/Referer hotlink blocks on Android CachedNetworkImage for TikTok/IG/FB/News thumbnails
    if (url.pathname === '/api/link-preview-image' && request.method === 'GET') {
      const imgUrl = (url.searchParams.get('url') || '').trim();
      let imgParsed;
      try {
        imgParsed = new URL(imgUrl);
      } catch (_) {
        return new Response('Invalid image URL', { status: 400, headers: CORS_HEADERS });
      }
      if (imgParsed.protocol !== 'http:' && imgParsed.protocol !== 'https:') {
        return new Response('Unsupported protocol', { status: 400, headers: CORS_HEADERS });
      }
      const imgHost = imgParsed.hostname.toLowerCase();
      if (
        imgHost === 'localhost' ||
        imgHost.endsWith('.local') ||
        /^127\.|^10\.|^192\.168\.|^172\.(1[6-9]|2\d|3[01])\./.test(imgHost)
      ) {
        return new Response('Blocked', { status: 403, headers: CORS_HEADERS });
      }
      try {
        const upstream = await fetch(imgParsed.toString(), {
          redirect: 'follow',
          headers: {
            'User-Agent': 'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36',
            'Accept': 'image/avif,image/webp,image/apng,image/*,*/*;q=0.8',
            'Referer': `${imgParsed.origin}/`,
          },
        });
        if (!upstream.ok) {
          return new Response('Image fetch failed', { status: upstream.status, headers: CORS_HEADERS });
        }
        const ct = upstream.headers.get('content-type') || 'image/jpeg';
        if (!ct.toLowerCase().startsWith('image/')) {
          return new Response('Not an image', { status: 415, headers: CORS_HEADERS });
        }
        return new Response(upstream.body, {
          status: 200,
          headers: {
            'Content-Type': ct,
            'Cache-Control': 'public, max-age=86400',
            ...CORS_HEADERS,
          },
        });
      } catch (_) {
        return new Response('Proxy error', { status: 502, headers: CORS_HEADERS });
      }
    }

    // Rich Link Preview Metadata Extractor (`/api/link-preview?url=...`)
    if (url.pathname === '/api/link-preview' && request.method === 'GET') {
      const rawUrl = (url.searchParams.get('url') || '').trim();
      let parsed;
      try {
        parsed = new URL(rawUrl);
      } catch (_) {
        return jsonResponse({ ok: false, error: 'Invalid URL' }, 400);
      }
      if (parsed.protocol !== 'http:' && parsed.protocol !== 'https:') {
        return jsonResponse({ ok: false, error: 'Unsupported protocol' }, 400);
      }
      const host = parsed.hostname.toLowerCase();
      if (
        host === 'localhost' ||
        host.endsWith('.local') ||
        /^127\.|^10\.|^192\.168\.|^172\.(1[6-9]|2\d|3[01])\./.test(host)
      ) {
        return jsonResponse({ ok: false, error: 'Private host blocked' }, 403);
      }

      const buildPreviewResponse = (payload) => {
        const img = String(payload.image || '').trim();
        const proxyImage = img
          ? `${url.origin}/api/link-preview-image?url=${encodeURIComponent(img)}`
          : '';
        return new Response(
          JSON.stringify({
            ok: true,
            url: payload.url || parsed.toString(),
            title: String(payload.title || '').trim(),
            description: String(payload.description || '').trim().slice(0, 220),
            image: img,
            proxyImage,
            siteName: String(payload.siteName || '').trim(),
            domain: String(payload.domain || host.replace(/^www\./, '')).trim(),
          }),
          {
            headers: {
              'Content-Type': 'application/json; charset=utf-8',
              'Cache-Control': 'public, max-age=3600',
              ...CORS_HEADERS,
            },
          }
        );
      };

      try {
        // 1. Fast, reliable oEmbed path for YouTube links
        if (/(?:youtube\.com|youtu\.be)$/i.test(host)) {
          const ytMatch =
            parsed.toString().match(/[?&]v=([a-zA-Z0-9_-]{11})/) ||
            parsed.toString().match(/youtu\.be\/([a-zA-Z0-9_-]{11})/) ||
            parsed.toString().match(/shorts\/([a-zA-Z0-9_-]{11})/);
          const vidId = ytMatch ? ytMatch[1] : '';
          let ytTitle = 'YouTube Video';
          let ytAuthor = 'YouTube';
          let ytThumb = vidId ? `https://i.ytimg.com/vi/${vidId}/hqdefault.jpg` : '';
          try {
            const oeRes = await fetch(
              `https://www.youtube.com/oembed?url=${encodeURIComponent(parsed.toString())}&format=json`
            );
            if (oeRes.ok) {
              const oe = await oeRes.json();
              if (oe.title) ytTitle = String(oe.title);
              if (oe.author_name) ytAuthor = String(oe.author_name);
              if (oe.thumbnail_url) ytThumb = String(oe.thumbnail_url);
            }
          } catch (_) {}
          return buildPreviewResponse({
            url: parsed.toString(),
            title: ytTitle,
            description: ytAuthor,
            image: ytThumb,
            siteName: 'YouTube',
            domain: 'youtube.com',
          });
        }

        // 2. TikTok (full & short vt.tiktok.com / vm.tiktok.com links) via oEmbed + tikwm fallback
        if (/(?:^|\.)tiktok\.com$/i.test(host)) {
          let ttTitle = '';
          let ttAuthor = 'TikTok';
          let ttThumb = '';
          try {
            const oeRes = await fetch(
              `https://www.tiktok.com/oembed?url=${encodeURIComponent(parsed.toString())}`,
              { headers: { 'User-Agent': 'WhatsApp/2.24.16.76 A' } }
            );
            if (oeRes.ok) {
              const oe = await oeRes.json();
              if (oe.title) ttTitle = String(oe.title);
              if (oe.author_name) ttAuthor = `@${oe.author_name} · TikTok`;
              if (oe.thumbnail_url) ttThumb = String(oe.thumbnail_url);
            }
          } catch (_) {}
          if (!ttThumb) {
            try {
              const twRes = await fetch(
                `https://www.tikwm.com/api/?url=${encodeURIComponent(parsed.toString())}`
              );
              if (twRes.ok) {
                const tw = await twRes.json();
                const d = tw?.data;
                if (d) {
                  if (!ttTitle && d.title) ttTitle = String(d.title);
                  if (d.author?.nickname) ttAuthor = `${d.author.nickname} · TikTok`;
                  ttThumb = String(d.cover || d.origin_cover || '');
                }
              }
            } catch (_) {}
          }
          if (ttTitle || ttThumb) {
            return buildPreviewResponse({
              url: parsed.toString(),
              title: ttTitle || 'TikTok Video',
              description: ttAuthor,
              image: ttThumb,
              siteName: 'TikTok',
              domain: 'tiktok.com',
            });
          }
        }

        // 3. X / Twitter status links via FxTwitter API (returns real photo/video thumbnails)
        if (/(?:^|\.)(?:x\.com|twitter\.com)$/i.test(host)) {
          const stMatch = parsed.pathname.match(/^\/([^/]+)\/status\/(\d+)/i);
          if (stMatch) {
            try {
              const fxRes = await fetch(
                `https://api.fxtwitter.com/${stMatch[1]}/status/${stMatch[2]}`,
                { headers: { 'User-Agent': 'CloudeXLinkPreview/1.0' } }
              );
              if (fxRes.ok) {
                const fx = await fxRes.json();
                const tw = fx?.tweet;
                if (tw) {
                  const mediaList = tw.media?.all || tw.media?.photos || tw.media?.videos || [];
                  const firstMedia = Array.isArray(mediaList) && mediaList.length > 0 ? mediaList[0] : null;
                  const twImg =
                    firstMedia?.thumbnail_url ||
                    firstMedia?.url ||
                    tw.author?.avatar_url ||
                    '';
                  return buildPreviewResponse({
                    url: parsed.toString(),
                    title: `${tw.author?.name || stMatch[1]} (@${tw.author?.screen_name || stMatch[1]})`,
                    description: String(tw.text || ''),
                    image: String(twImg),
                    siteName: 'X',
                    domain: 'x.com',
                  });
                }
              }
            } catch (_) {}
          }
        }

        // 4. Spotify oEmbed (album / track / playlist cover art)
        if (/open\.spotify\.com$/i.test(host)) {
          try {
            const spRes = await fetch(
              `https://open.spotify.com/oembed?url=${encodeURIComponent(parsed.toString())}`
            );
            if (spRes.ok) {
              const sp = await spRes.json();
              return buildPreviewResponse({
                url: parsed.toString(),
                title: String(sp.title || 'Spotify'),
                description: String(sp.provider_name || 'Spotify'),
                image: String(sp.thumbnail_url || ''),
                siteName: 'Spotify',
                domain: 'open.spotify.com',
              });
            }
          } catch (_) {}
        }

        // 5. General web + Instagram / Facebook / Threads / Shopee / News
        // Try WhatsApp link-preview crawler UA first (platforms explicitly serve og:image to it),
        // then fallback to standard mobile Chrome if needed.
        const fetchHtmlWithUa = async (ua) => {
          return fetch(parsed.toString(), {
            redirect: 'follow',
            headers: {
              'User-Agent': ua,
              'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,image/webp,*/*;q=0.8',
              'Accept-Language': 'en-US,en;q=0.9,ms;q=0.8',
            },
          });
        };

        let res = await fetchHtmlWithUa('WhatsApp/2.24.16.76 A');
        const contentType = (res.headers.get('content-type') || '').toLowerCase();
        const finalUrl = res.url || parsed.toString();
        const finalParsed = new URL(finalUrl);
        if (contentType.startsWith('image/')) {
          return buildPreviewResponse({
            url: finalUrl,
            title: finalParsed.pathname.split('/').pop() || finalParsed.hostname,
            description: '',
            image: finalUrl,
            siteName: finalParsed.hostname.replace(/^www\./, ''),
            domain: finalParsed.hostname.replace(/^www\./, ''),
          });
        }

        const decodeEntities = (s) =>
          String(s || '')
            .replace(/&amp;/g, '&')
            .replace(/&quot;/g, '"')
            .replace(/&#39;/g, "'")
            .replace(/&apos;/g, "'")
            .replace(/&lt;/g, '<')
            .replace(/&gt;/g, '>')
            .replace(/&#x([0-9a-f]+);/gi, (_, hex) => String.fromCodePoint(parseInt(hex, 16)))
            .replace(/&#(\d+);/g, (_, dec) => String.fromCodePoint(parseInt(dec, 10)))
            .trim();

        const extractMetaFromHtml = (rawHtml) => {
          const pickMeta = (patterns) => {
            for (const key of patterns) {
              const r1 = new RegExp(
                `<meta[^>]+(?:property|name|itemprop)=["']${key}["'][^>]+content=["']([^"']+)["']`,
                'i'
              );
              const m1 = rawHtml.match(r1);
              if (m1 && m1[1]) return decodeEntities(m1[1]);
              const r2 = new RegExp(
                `<meta[^>]+content=["']([^"']+)["'][^>]+(?:property|name|itemprop)=["']${key}["']`,
                'i'
              );
              const m2 = rawHtml.match(r2);
              if (m2 && m2[1]) return decodeEntities(m2[1]);
            }
            return '';
          };
          let t = pickMeta(['og:title', 'twitter:title']);
          if (!t) {
            const tm = rawHtml.match(/<title[^>]*>([\s\S]*?)<\/title>/i);
            if (tm && tm[1]) t = decodeEntities(tm[1].replace(/\s+/g, ' '));
          }
          const desc = pickMeta(['og:description', 'twitter:description', 'description']);
          let img = pickMeta([
            'og:image:secure_url',
            'og:image:url',
            'og:image',
            'twitter:image:src',
            'twitter:image',
            'image',
          ]);
          if (!img) {
            const linkImg = rawHtml.match(/<link[^>]+rel=["']image_src["'][^>]+href=["']([^"']+)["']/i);
            if (linkImg && linkImg[1]) img = decodeEntities(linkImg[1]);
          }
          const site = pickMeta(['og:site_name']) || finalParsed.hostname.replace(/^www\./, '');
          return { title: t, description: desc, image: img, siteName: site };
        };

        let html = (await res.text()).slice(0, 180000);
        let meta = extractMetaFromHtml(html);

        // Retry with facebookexternalhit if no image found (works great on IG/FB/news sites)
        if (!meta.image) {
          try {
            const res2 = await fetchHtmlWithUa(
              'facebookexternalhit/1.1 (+http://www.facebook.com/externalhit_uatext.php)'
            );
            if (res2.ok) {
              const html2 = (await res2.text()).slice(0, 180000);
              const meta2 = extractMetaFromHtml(html2);
              if (meta2.image) meta.image = meta2.image;
              if (!meta.title && meta2.title) meta.title = meta2.title;
              if (!meta.description && meta2.description) meta.description = meta2.description;
            }
          } catch (_) {}
        }

        let image = meta.image;
        if (image && !image.startsWith('http://') && !image.startsWith('https://')) {
          try {
            image = new URL(image, finalUrl).toString();
          } catch (_) {
            image = '';
          }
        }
        // YouTube guaranteed HD thumbnail fallback (in case of redirected URL)
        if (!image && /(?:youtube\.com|youtu\.be)/i.test(finalParsed.hostname)) {
          const ytMatch =
            finalUrl.match(/[?&]v=([a-zA-Z0-9_-]{11})/) ||
            finalUrl.match(/youtu\.be\/([a-zA-Z0-9_-]{11})/) ||
            finalUrl.match(/shorts\/([a-zA-Z0-9_-]{11})/);
          if (ytMatch && ytMatch[1]) {
            image = `https://i.ytimg.com/vi/${ytMatch[1]}/hqdefault.jpg`;
          }
        }

        return buildPreviewResponse({
          url: finalUrl,
          title: meta.title || finalParsed.hostname.replace(/^www\./, ''),
          description: meta.description,
          image,
          siteName: meta.siteName,
          domain: finalParsed.hostname.replace(/^www\./, ''),
        });
      } catch (err) {
        return jsonResponse({ ok: false, error: String(err?.message || err) }, 502);
      }
    }

    // Real-time Messenger, Media Relay, & WebRTC Signaling (`/messenger/*`)
    if (url.pathname.startsWith('/messenger/')) {
      if (url.pathname === '/messenger/guest-call/start' && request.method === 'POST') {
        const body = await request.json().catch(() => ({}));
        const rawNumber = String(body.number || '').trim();
        const stub = env.MESSENGER_HUB.get(env.MESSENGER_HUB.idFromName('bytex-messenger-v1'));
        const lookupRes = await stub.fetch(
          new Request(`https://messenger-do.internal/virtual-number/lookup?number=${encodeURIComponent(rawNumber)}`)
        );
        const lookup = await lookupRes.json().catch(() => ({ ok: false }));
        if (!lookup.ok || !lookup.target) {
          return jsonResponse({ ok: false, error: lookup.error || 'Virtual number unavailable' }, lookupRes.status || 404);
        }
        const target = lookup.target;
        const callId = `guestcall_${Date.now()}_${Math.random().toString(36).slice(2, 7)}`;
        const guestId = `guest_${Date.now()}_${Math.random().toString(36).slice(2, 6)}`;
        const guestName = String(body.callerName || 'Web Guest Caller').trim().slice(0, 48);
        const doRes = await stub.fetch(
          new Request('https://messenger-do.internal/calls/start', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({
              callId,
              callerId: guestId,
              callerName: `${guestName} (Web)`,
              calleeId: target.userId,
              calleeName: target.displayName || 'CloudeX User',
              callType: body.callType === 'video' ? 'video' : 'audio',
              offer: body.offer || null,
            }),
          })
        );
        const doData = await doRes.json().catch(() => ({ ok: false }));
        return jsonResponse({
          ok: Boolean(doData.ok),
          callId,
          guestId,
          displayName: target.displayName,
          virtualNumber: target.virtualNumber,
        }, doRes.status);
      }

      if (url.pathname === '/messenger/guest-call/ice' && request.method === 'POST') {
        const body = await request.json().catch(() => ({}));
        const callId = String(body.callId || '').trim();
        if (!callId.startsWith('guestcall_')) {
          return jsonResponse({ ok: false, error: 'Invalid guest call ID' }, 403);
        }
        const stub = env.MESSENGER_HUB.get(env.MESSENGER_HUB.idFromName('bytex-messenger-v1'));
        const stateRes = await stub.fetch(new Request(`https://messenger-do.internal/calls/state?callId=${encodeURIComponent(callId)}`));
        const stateData = await stateRes.json().catch(() => ({}));
        const callerId = stateData?.active ? 'guest' : '';
        return stub.fetch(new Request('https://messenger-do.internal/calls/ice', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ callId, fromId: body.guestId || callerId, candidate: body.candidate }),
        }));
      }

      if (url.pathname === '/messenger/guest-call/state' && request.method === 'GET') {
        const callId = (url.searchParams.get('callId') || '').trim();
        if (!callId.startsWith('guestcall_')) {
          return jsonResponse({ ok: false, error: 'Invalid guest call ID' }, 403);
        }
        const stub = env.MESSENGER_HUB.get(env.MESSENGER_HUB.idFromName('bytex-messenger-v1'));
        return stub.fetch(new Request(`https://messenger-do.internal/calls/state?callId=${encodeURIComponent(callId)}`));
      }

      if (url.pathname === '/messenger/guest-call/end' && request.method === 'POST') {
        const body = await request.json().catch(() => ({}));
        const callId = String(body.callId || '').trim();
        if (!callId.startsWith('guestcall_')) {
          return jsonResponse({ ok: false, error: 'Invalid guest call ID' }, 403);
        }
        const stub = env.MESSENGER_HUB.get(env.MESSENGER_HUB.idFromName('bytex-messenger-v1'));
        return stub.fetch(new Request('https://messenger-do.internal/calls/end', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ callId, reason: body.reason || 'ended' }),
        }));
      }
      if (url.pathname === '/messenger/media/upload' && request.method === 'POST') {
        if (!caller.authenticated) {
          return jsonResponse({ ok: false, error: 'Authentication required' }, 401);
        }
        const body = await request.json().catch(() => ({}));
        const threadId = String(body.threadId || '').trim();
        const scope = String(body.scope || (threadId.startsWith('grp_') ? threadId : `dm_${threadId}`)).trim();
        const category = String(body.category || 'documents').trim();
        const mediaId = String(body.mediaId || `med_${Date.now()}`).trim();
        const encryptedBase64 = String(body.encryptedBase64 || '').trim();
        if (!threadId || !encryptedBase64) {
          return jsonResponse({ ok: false, error: 'Missing threadId or encryptedBase64' }, 400);
        }
        const userRepoId = await resolveUserMessageDatasetRepo(env, caller.cloudexId, token, repoId);
        const target = buildScopedMediaTarget(userRepoId, scope, category, mediaId);
        const ok = await hfCommitFile(
          userRepoId,
          token,
          target.relPath,
          encryptedBase64,
          `Upload encrypted messenger media ${mediaId}`,
          true
        );
        return jsonResponse({ ok, mediaPath: target.mediaPath, repoId: userRepoId });
      }

      if (url.pathname === '/messenger/media/upload-raw' && request.method === 'POST') {
        if (!caller.authenticated) {
          return jsonResponse({ ok: false, error: 'Authentication required' }, 401);
        }
        const threadId = (url.searchParams.get('threadId') || '').trim().replace(/[^a-zA-Z0-9_-]/g, '_');
        const scope = (url.searchParams.get('scope') || threadId).trim();
        const category = (url.searchParams.get('category') || 'documents').trim();
        const mediaId = (url.searchParams.get('mediaId') || `med_${Date.now()}`).trim();
        if (!threadId) {
          return jsonResponse({ ok: false, error: 'Missing threadId query parameter' }, 400);
        }
        const rawBuf = await request.arrayBuffer();
        if (!rawBuf || rawBuf.byteLength === 0) {
          return jsonResponse({ ok: false, error: 'Empty binary body' }, 400);
        }
        const userRepoId = await resolveUserMessageDatasetRepo(env, caller.cloudexId, token, repoId);
        const target = buildScopedMediaTarget(userRepoId, scope, category, mediaId);
        const ok = await hfCommitFile(
          userRepoId,
          token,
          target.relPath,
          arrayBufferToBase64(rawBuf),
          `Upload binary messenger media ${mediaId}`,
          true
        );
        return jsonResponse({ ok, mediaPath: target.mediaPath, repoId: userRepoId });
      }

      if (url.pathname === '/messenger/media/lfs-init' && request.method === 'POST') {
        if (!caller.authenticated) {
          return jsonResponse({ ok: false, error: 'Authentication required' }, 401);
        }
        const body = await request.json().catch(() => ({}));
        const threadId = String(body.threadId || '').trim().replace(/[^a-zA-Z0-9_-]/g, '_');
        const scope = String(body.scope || threadId).trim();
        const category = String(body.category || 'documents').trim();
        const mediaId = String(body.mediaId || `med_${Date.now()}`).trim();
        const oid = String(body.oid || '').trim().toLowerCase();
        const size = Number(body.size || 0);
        if (!threadId || !/^[a-f0-9]{64}$/.test(oid) || size <= 0) {
          return jsonResponse({ ok: false, error: 'Invalid threadId, sha256 oid, or size' }, 400);
        }
        const userRepoId = await resolveUserMessageDatasetRepo(env, caller.cloudexId, token, repoId);
        const target = buildScopedMediaTarget(userRepoId, scope, category, mediaId);
        const cleanToken = (token || '').trim();
        const lfsRes = await fetch(`https://huggingface.co/datasets/${userRepoId}.git/info/lfs/objects/batch`, {
          method: 'POST',
          headers: {
            Authorization: `Bearer ${cleanToken}`,
            'Content-Type': 'application/vnd.git-lfs+json',
            Accept: 'application/vnd.git-lfs+json',
          },
          body: JSON.stringify({
            operation: 'upload',
            transfers: ['basic'],
            objects: [{ oid, size }],
            hash_algo: 'sha256',
          }),
        });
        if (!lfsRes.ok) {
          const errTxt = await lfsRes.text().catch(() => '');
          return jsonResponse({ ok: false, error: `LFS batch init failed (${lfsRes.status}): ${errTxt}` }, 502);
        }
        const batchJson = await lfsRes.json();
        const obj = Array.isArray(batchJson?.objects) ? batchJson.objects[0] : null;
        const uploadAction = obj?.actions?.upload || null;
        return jsonResponse({
          ok: true,
          repoId: userRepoId,
          mediaPath: target.mediaPath,
          uploadUrl: uploadAction?.href || null,
          uploadHeaders: uploadAction?.header || {},
        });
      }

      if (url.pathname === '/messenger/media/lfs-commit' && request.method === 'POST') {
        if (!caller.authenticated) {
          return jsonResponse({ ok: false, error: 'Authentication required' }, 401);
        }
        const body = await request.json().catch(() => ({}));
        const parsedTarget = parseMediaTarget(body.mediaPath, repoId);
        const oid = String(body.oid || '').trim().toLowerCase();
        const size = Number(body.size || 0);
        const mediaId = String(body.mediaId || 'media').trim();
        if (!parsedTarget || !/^[a-f0-9]{64}$/.test(oid) || size <= 0) {
          return jsonResponse({ ok: false, error: 'Invalid LFS commit metadata' }, 400);
        }
        const cleanToken = (token || '').trim();
        const headerLine = JSON.stringify({ key: 'header', value: { summary: `Commit LFS messenger media ${mediaId}` } });
        const fileLine = JSON.stringify({
          key: 'lfsFile',
          value: { path: parsedTarget.relPath, algo: 'sha256', oid, size },
        });
        const commitRes = await fetch(`https://huggingface.co/api/datasets/${parsedTarget.repoId}/commit/main`, {
          method: 'POST',
          headers: {
            Authorization: `Bearer ${cleanToken}`,
            'Content-Type': 'application/x-ndjson',
          },
          body: `${headerLine}\n${fileLine}\n`,
        });
        return jsonResponse({ ok: commitRes.ok, mediaPath: body.mediaPath });
      }

      if (url.pathname === '/messenger/media/download' && request.method === 'GET') {
        const parsedTarget = parseMediaTarget(url.searchParams.get('path'), repoId);
        if (!parsedTarget) {
          return jsonResponse({ ok: false, error: 'Invalid media path' }, 400);
        }
        const upstream = await hfReadStream(parsedTarget.repoId, token, parsedTarget.relPath);
        if (!upstream) {
          return jsonResponse({ ok: false, error: 'Media not found or expired' }, 404);
        }
        return new Response(upstream.body, {
          status: 200,
          headers: {
            'Content-Type': 'application/octet-stream',
            'Cache-Control': 'no-store',
            ...CORS_HEADERS,
          },
        });
      }

      if (url.pathname === '/messenger/media/delete' && request.method === 'POST') {
        if (!caller.authenticated) {
          return jsonResponse({ ok: false, error: 'Authentication required' }, 401);
        }
        const body = await request.json().catch(() => ({}));
        const parsedTarget = parseMediaTarget(body.path, repoId);
        if (!parsedTarget) {
          return jsonResponse({ ok: false, error: 'Invalid media path' }, 400);
        }
        const ok = await hfDeleteFile(
          parsedTarget.repoId,
          token,
          parsedTarget.relPath,
          `Delete messenger media ${parsedTarget.relPath}`
        );
        return jsonResponse({ ok });
      }

      if (url.pathname === '/messenger/users/search' && request.method === 'GET') {
        const q = (url.searchParams.get('q') || '').trim().toLowerCase();
        const callerId = (url.searchParams.get('userId') || caller.cloudexId || '').trim();
        if (!q) return jsonResponse({ ok: true, results: [] });

        const stub = env.MESSENGER_HUB.get(env.MESSENGER_HUB.idFromName('bytex-messenger-v1'));
        const doUrl = new URL(request.url);
        doUrl.pathname = '/users/search';
        if (callerId && !doUrl.searchParams.get('userId')) {
          doUrl.searchParams.set('userId', callerId);
        }
        let doRes = await stub.fetch(doUrl.toString()).catch(() => null);
        let doData = doRes ? await doRes.json().catch(() => ({})) : {};
        if ((doData.results || []).length === 0 && !DIRECTORY_BACKFILLED_IN_ISOLATE) {
          await maybeBackfillDirectoryFromHf(env, repoId, token);
          doRes = await stub.fetch(doUrl.toString()).catch(() => null);
          doData = doRes ? await doRes.json().catch(() => ({})) : {};
        }
        const results = (doData.results || []).filter(
          (u) => u && u.cloudexId && u.cloudexId !== callerId
        );
        return jsonResponse({ ok: true, results });
      }

      const stub = env.MESSENGER_HUB.get(env.MESSENGER_HUB.idFromName('bytex-messenger-v1'));
      const forwardUrl = new URL(request.url);
      forwardUrl.pathname = url.pathname.replace(/^\/messenger/, '') || '/';
      const fwdHeaders = new Headers(request.headers);
      if (caller.cloudexId) {
        fwdHeaders.set('X-Verified-CloudeX-Id', caller.cloudexId);
      }
      fwdHeaders.set('X-Auth-Verified', caller.authenticated ? '1' : '0');
      return stub.fetch(new Request(forwardUrl.toString(), {
        method: request.method,
        headers: fwdHeaders,
        body: request.method === 'GET' || request.method === 'HEAD' ? undefined : request.body,
      }));
    }

    // 0. Cloud Auth via BYTEX Gateway (`/auth/signup`, `/auth/signin`, `/auth/phone/*`)
    if (url.pathname === '/auth/signup' && request.method === 'POST') {
      const limited = checkEdgeRateLimit(request, 'auth_signup', 10, 10 * 60 * 1000);
      if (limited) return limited;
      const body = await request.json();
      const cloudexId = (body.cloudexId || '').trim();
      const email = (body.email || '').trim().toLowerCase();
      const username = (body.username || '').trim().toLowerCase();
      const displayName = (body.displayName || username || cloudexId).trim();
      const passwordHash = (body.passwordHash || '').trim();
      const firebaseUid = (body.firebaseUid || '').trim();
      if (!cloudexId || !email) {
        return jsonResponse({ ok: false, error: 'Missing required signup fields' }, 400);
      }
      const emailKey = btoa(email).replace(/=/g, '').replace(/\+/g, '-').replace(/\//g, '_');
      const userRecord = {
        cloudexId,
        email,
        username,
        displayName,
        passwordHash,
        firebaseUid,
        updatedAt: new Date().toISOString(),
      };
      const recordJson = JSON.stringify(userRecord, null, 2);
      await hfCommitBatch(
        repoId,
        token,
        [
          { path: `users/${cloudexId}.json`, content: recordJson },
          { path: `users/by_email/${emailKey}.json`, content: recordJson },
        ],
        `Sign up CloudeX user ${cloudexId}`
      );
      await upsertDirectoryUser(env, userRecord);
      const gatewaySessionToken = await signGatewaySession(
        { cloudexId, email, displayName },
        env
      );
      return jsonResponse({
        ok: true,
        gatewaySessionToken,
        user: { cloudexId, email, username, displayName, firebaseUid },
      });
    }

    if (url.pathname === '/auth/signin' && request.method === 'POST') {
      const limited = checkEdgeRateLimit(request, 'auth_signin', 20, 5 * 60 * 1000);
      if (limited) return limited;
      const body = await request.json();
      const email = (body.email || '').trim().toLowerCase();
      const passwordHash = (body.passwordHash || '').trim();
      const cloudexId = (body.cloudexId || '').trim();
      const emailKey = email
        ? btoa(email).replace(/=/g, '').replace(/\+/g, '-').replace(/\//g, '_')
        : '';

      let existing = null;
      if (emailKey) {
        existing = await hfReadJson(repoId, token, `users/by_email/${emailKey}.json`);
      }
      if (!existing && cloudexId) {
        existing = await hfReadJson(repoId, token, `users/${cloudexId}.json`);
      }
      if (existing) {
        if (passwordHash && existing.passwordHash && existing.passwordHash !== passwordHash) {
          return jsonResponse({ ok: false, error: 'Incorrect email or password.' }, 401);
        }
        await upsertDirectoryUser(env, existing);
        const gatewaySessionToken = await signGatewaySession(
          {
            cloudexId: existing.cloudexId,
            email: existing.email || email,
            displayName: existing.displayName || existing.cloudexId,
          },
          env
        );
        return jsonResponse({
          ok: true,
          gatewaySessionToken,
          user: {
            cloudexId: existing.cloudexId,
            email: existing.email,
            username: existing.username,
            displayName: existing.displayName,
          },
        });
      }
      return jsonResponse({ ok: false, error: 'Account not found in directory.' }, 404);
    }

    // Phone OTP Verification (`/auth/phone/send-otp` & `/auth/phone/verify-otp`)
    if (url.pathname === '/auth/phone/send-otp' && request.method === 'POST') {
      const limited = checkEdgeRateLimit(request, 'phone_send_otp', 5, 10 * 60 * 1000);
      if (limited) return limited;
      const body = await request.json();
      const phone = (body.phoneNumber || '').replace(/[^0-9+]/g, '');
      if (phone.length < 8) {
        return jsonResponse({ ok: false, error: 'Enter a valid phone number with country code (e.g. +60123456789).' }, 400);
      }
      const otpCode = String(Math.floor(100000 + Math.random() * 900000));
      const expiresAt = Date.now() + 5 * 60 * 1000;
      const phoneKey = phone.replace(/[^0-9]/g, '');
      const otpRecord = {
        phone,
        otpCode,
        attempts: 0,
        expiresAt,
        createdAt: new Date().toISOString(),
      };
      await doKvSet(env, `phone_otp::${phoneKey}`, otpRecord, 5 * 60 * 1000);
      if (token) {
        const persistOtp = hfCommitFile(
          repoId,
          token,
          `users/phone_otp/${phoneKey}.json`,
          JSON.stringify(otpRecord, null, 2),
          `Generate OTP challenge for ${phoneKey}`
        ).catch(() => {});
        if (ctx && typeof ctx.waitUntil === 'function') ctx.waitUntil(persistOtp);
      }
      if (env.TWILIO_ACCOUNT_SID && env.TWILIO_AUTH_TOKEN && env.TWILIO_FROM_NUMBER) {
        const twilioUrl = `https://api.twilio.com/2010-04-01/Accounts/${env.TWILIO_ACCOUNT_SID}/Messages.json`;
        const form = new URLSearchParams({
          To: phone,
          From: env.TWILIO_FROM_NUMBER,
          Body: `Your CloudeX verification code is ${otpCode}. Valid for 5 minutes.`,
        });
        const basicAuth = btoa(`${env.TWILIO_ACCOUNT_SID}:${env.TWILIO_AUTH_TOKEN}`);
        const smsRes = await fetch(twilioUrl, {
          method: 'POST',
          headers: {
            Authorization: `Basic ${basicAuth}`,
            'Content-Type': 'application/x-www-form-urlencoded',
          },
          body: form.toString(),
        });
        if (!smsRes.ok) {
          const smsErr = await smsRes.text().catch(() => '');
          return jsonResponse({ ok: false, error: `SMS delivery failed (${smsRes.status}): ${smsErr.slice(0, 120)}` }, 502);
        }
        return jsonResponse({
          ok: true,
          phone,
          delivery: 'sms_twilio',
          expiresInSeconds: 300,
          message: `Verification SMS sent to ${phone}`,
        });
      }
      if (env.SMS_WEBHOOK_URL) {
        const whRes = await fetch(env.SMS_WEBHOOK_URL, {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ phone, otpCode }),
        });
        if (!whRes.ok) {
          return jsonResponse({ ok: false, error: `SMS gateway error (${whRes.status})` }, 502);
        }
        return jsonResponse({
          ok: true,
          phone,
          delivery: 'sms_webhook',
          expiresInSeconds: 300,
          message: `Verification SMS sent to ${phone}`,
        });
      }
      return jsonResponse({
        ok: true,
        phone,
        otpCode,
        delivery: 'in_app_fallback',
        expiresInSeconds: 300,
        message: `Verification code generated for ${phone}`,
      });
    }

    if (url.pathname === '/auth/phone/verify-otp' && request.method === 'POST') {
      const limited = checkEdgeRateLimit(request, 'phone_verify_otp', 10, 10 * 60 * 1000);
      if (limited) return limited;
      const body = await request.json();
      const phone = (body.phoneNumber || '').replace(/[^0-9+]/g, '');
      const code = (body.otpCode || '').trim();
      const displayName = (body.displayName || '').trim();
      const username = (body.username || '').trim().toLowerCase();
      const phoneKey = phone.replace(/[^0-9]/g, '');
      if (!phoneKey || code.length !== 6) {
        return jsonResponse({ ok: false, error: 'Enter the 6-digit verification code.' }, 400);
      }
      const otpRecord = await hfReadJson(repoId, token, `users/phone_otp/${phoneKey}.json`);
      if (!otpRecord) {
        return jsonResponse({ ok: false, error: 'Invalid 6-digit verification code.' }, 401);
      }
      if (Number(otpRecord.attempts || 0) >= 5) {
        return jsonResponse({ ok: false, error: 'Maximum verification attempts exceeded. Request a new code.' }, 429);
      }
      if (otpRecord.otpCode !== code) {
        otpRecord.attempts = Number(otpRecord.attempts || 0) + 1;
        await hfCommitFile(
          repoId,
          token,
          `users/phone_otp/${phoneKey}.json`,
          JSON.stringify(otpRecord, null, 2),
          `Increment failed OTP attempts for ${phoneKey}`
        ).catch(() => {});
        return jsonResponse({ ok: false, error: 'Invalid 6-digit verification code.' }, 401);
      }
      if (otpRecord.expiresAt && Date.now() > otpRecord.expiresAt) {
        return jsonResponse({ ok: false, error: 'Verification code has expired. Request a new code.' }, 410);
      }

      let existing = await hfReadJson(repoId, token, `users/by_phone/${phoneKey}.json`);
      const suffix = phoneKey.slice(-5).padStart(5, '0');
      const cloudexId = existing?.cloudexId || `BYTEX-${suffix}`;
      const finalUsername = existing?.username || username || `user_${phoneKey.slice(-4)}`;
      const finalDisplayName = displayName || existing?.displayName || `CloudeX User (${phone})`;
      const userRecord = {
        cloudexId,
        email: phone,
        phone,
        username: finalUsername,
        displayName: finalDisplayName,
        authMethod: 'Phone Number',
        updatedAt: new Date().toISOString(),
      };
      const recordJson = JSON.stringify(userRecord, null, 2);
      await hfCommitBatch(
        repoId,
        token,
        [
          { path: `users/${cloudexId}.json`, content: recordJson },
          { path: `users/by_phone/${phoneKey}.json`, content: recordJson },
          { path: `users/phone_otp/${phoneKey}.json`, delete: true },
        ],
        `Register phone user ${cloudexId}`
      );
      await upsertDirectoryUser(env, userRecord);
      const gatewaySessionToken = await signGatewaySession(
        { cloudexId, email: phone, displayName: finalDisplayName },
        env
      );
      return jsonResponse({ ok: true, gatewaySessionToken, user: userRecord });
    }

    // Google OAuth Web Popup Relay (`/auth/google` & `/auth/google/session`)
    if (url.pathname === '/auth/google' && request.method === 'GET') {
      const sessionId = (url.searchParams.get('session') || '').trim();
      const html = `<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width,initial-scale=1" />
  <title>CloudeX â€” Google Sign-In</title>
  <style>
    body { background:#090A0E; color:#F7F8FA; font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif; display:flex; align-items:center; justify-content:center; min-height:100vh; margin:0; padding:20px; box-sizing:border-box; }
    .card { background:#12141A; border:1px solid #2B303B; border-radius:22px; padding:28px 24px; max-width:380px; width:100%; text-align:center; box-shadow:0 16px 40px rgba(0,0,0,0.45); }
    h2 { margin:0 0 8px; font-size:21px; }
    p { color:#A0A5B0; font-size:13.5px; line-height:1.5; margin:0 0 20px; }
    button { background:#78A9FF; color:#090A0E; border:none; border-radius:999px; padding:13px 22px; font-size:14.5px; font-weight:700; width:100%; cursor:pointer; }
    .status { margin-top:16px; font-size:13px; color:#78A9FF; }
  </style>
</head>
<body>
  <div class="card">
    <h2>CloudeX Google Sign-In</h2>
    <p>Tap below to sign in with your Google account for BYTEX CloudeX.</p>
    <button id="btn">Continue with Google</button>
    <div class="status" id="status"></div>
  </div>
  <script type="module">
    import { initializeApp } from "https://www.gstatic.com/firebasejs/11.0.1/firebase-app.js";
    import { getAuth, GoogleAuthProvider, signInWithPopup } from "https://www.gstatic.com/firebasejs/11.0.1/firebase-auth.js";
    const firebaseConfig = {
      apiKey: "AIzaSyA_1OiSd8B1xEHvIo19zActtqTId3daQGo",
      authDomain: "cloudex-bytex.firebaseapp.com",
      projectId: "cloudex-bytex",
      storageBucket: "cloudex-bytex.firebasestorage.app",
      messagingSenderId: "7183875842",
      appId: "1:7183875842:web:8cd0f8126b990536a74c1b"
    };
    const app = initializeApp(firebaseConfig);
    const auth = getAuth(app);
    const provider = new GoogleAuthProvider();
    const statusEl = document.getElementById("status");
    document.getElementById("btn").onclick = async () => {
      try {
        statusEl.textContent = "Opening Google account selector...";
        const result = await signInWithPopup(auth, provider);
        const user = result.user;
        const idToken = await user.getIdToken();
        statusEl.textContent = "Completing CloudeX sign-in...";
        await fetch("/auth/google/session", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            sessionId: "${sessionId}",
            email: user.email,
            displayName: user.displayName || user.email.split("@")[0],
            photoUrl: user.photoURL || "",
            uid: user.uid,
            idToken
          })
        });
        statusEl.style.color = "#22C55E";
        statusEl.textContent = "Signed in as " + user.email + "! You can now return to the CloudeX app.";
      } catch (e) {
        statusEl.style.color = "#EF4444";
        statusEl.textContent = e.message || String(e);
      }
    };
  </script>
</body>
</html>`;
      return new Response(html, {
        status: 200,
        headers: { 'Content-Type': 'text/html; charset=utf-8', ...CORS_HEADERS },
      });
    }

    if (url.pathname === '/auth/google/session' && request.method === 'POST') {
      const body = await request.json();
      const sessionId = (body.sessionId || '').trim();
      if (!sessionId) return jsonResponse({ ok: false, error: 'Missing sessionId' }, 400);
      const record = { ...body, completedAt: new Date().toISOString() };
      const recordJson = JSON.stringify(record, null, 2);
      const expiresAt = Date.now() + 10 * 60 * 1000;
      await doKvSet(env, `google_sess::${sessionId}`, record, 10 * 60 * 1000);
      MEMORY_CACHE.set(`google_sess::${sessionId}`, {
        text: recordJson,
        freshUntil: expiresAt,
        staleUntil: expiresAt,
      });
      return jsonResponse({ ok: true });
    }

    if (url.pathname === '/auth/google/session' && request.method === 'GET') {
      const sessionId = (url.searchParams.get('session') || '').trim();
      if (!sessionId) return jsonResponse({ ok: false, error: 'Missing session' }, 400);
      let data = await doKvGet(env, `google_sess::${sessionId}`);
      if (!data) {
        const memSess = MEMORY_CACHE.get(`google_sess::${sessionId}`);
        if (memSess?.text) {
          try { data = JSON.parse(memSess.text); } catch (_) {}
        }
      }
      if (!data) return jsonResponse({ ok: false, pending: true });
      return jsonResponse({ ok: true, pending: false, session: data });
    }

    // Complete GDPR / User Account Purge across Directory, PC Vault, Messenger SQLite & Sharded Learn Profile
    if (url.pathname === '/auth/account/delete' && request.method === 'POST') {
      const caller = await verifyCallerIdentity(request, env);
      if (!caller.authenticated) {
        return jsonResponse({ ok: false, error: 'Authentication required' }, 401);
      }
      const body = await request.json().catch(() => ({}));
      const targetCloudexId = (caller.cloudexId || body.cloudexId || '').trim();
      const targetEmail = (caller.email || body.email || '').trim().toLowerCase();
      const targetPhone = (body.phone || '').replace(/[^0-9]/g, '');
      const targetFbUid = (caller.firebaseUid || body.firebaseUid || '').trim();

      if (targetCloudexId && (!caller.cryptoVerified && body.cloudexId && body.cloudexId !== caller.cloudexId)) {
        return jsonResponse({ ok: false, error: 'Identity mismatch' }, 403);
      }

      const deleteOps = [];
      if (targetCloudexId) {
        deleteOps.push({ path: `users/${targetCloudexId}.json`, delete: true });
        deleteOps.push({ path: `.pc_vault/${targetCloudexId}.json`, delete: true });
      }
      if (targetFbUid) {
        deleteOps.push({ path: `.pc_vault/${targetFbUid}.json`, delete: true });
      }
      if (targetEmail && targetEmail.includes('@')) {
        const emailKey = btoa(targetEmail).replace(/=/g, '').replace(/\+/g, '-').replace(/\//g, '_');
        deleteOps.push({ path: `users/by_email/${emailKey}.json`, delete: true });
        deleteOps.push({ path: `.pc_vault/email_${emailKey}.json`, delete: true });
      }
      if (targetPhone.length >= 7) {
        deleteOps.push({ path: `users/by_phone/${targetPhone}.json`, delete: true });
        deleteOps.push({ path: `users/phone_otp/${targetPhone}.json`, delete: true });
        deleteOps.push({ path: `.pc_vault/phone_${targetPhone}.json`, delete: true });
      }

      if (deleteOps.length > 0 && token) {
        await hfCommitBatch(
          repoId,
          token,
          deleteOps,
          `Purge deleted CloudeX account ${targetCloudexId || targetFbUid}`
        ).catch(() => false);
      }

      // Purge sharded eLearning profile & mastery files
      if (targetCloudexId && token) {
        const clean = targetCloudexId.replace(/[^a-zA-Z0-9_-]/g, '_').slice(0, 80);
        let h = 2166136261;
        for (let i = 0; i < clean.length; i++) {
          h ^= clean.charCodeAt(i);
          h = Math.imul(h, 16777619);
        }
        const shard2 = ((h >>> 0) & 0xff).toString(16).padStart(2, '0');
        await hfCommitBatch(
          learnRepoId,
          token,
          [
            { path: `learn/users/profiles/${shard2}/${clean}.json`, delete: true },
            { path: `learn/users/mastery/${shard2}/${clean}.json`, delete: true },
          ],
          `Purge deleted learner profile ${targetCloudexId}`
        ).catch(() => false);
      }

      // Purge MessengerHubDO SQLite user presence, device push tokens & thread prefs
      if (targetCloudexId && env.MESSENGER_HUB) {
        try {
          const stub = env.MESSENGER_HUB.get(env.MESSENGER_HUB.idFromName('bytex-messenger-v1'));
          await stub.fetch('https://messenger-hub.internal/users/delete', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ userId: targetCloudexId }),
          });
        } catch (_) {}
      }

      return jsonResponse({
        ok: true,
        purgedCloudexId: targetCloudexId,
        deletedPaths: deleteOps.length,
      });
    }

    // 1. Register or update user profile in central directory (`users/{id}.json` + MessengerHubDO SQLite index)
    if (url.pathname === '/users/register' && request.method === 'POST') {
      const body = await request.json();
      const cloudexId = (body.cloudexId || caller.cloudexId || '').trim();
      if (!cloudexId) {
        return jsonResponse({ ok: false, error: 'Missing cloudexId' }, 400);
      }
      const userRecord = {
        cloudexId,
        username: (body.username || '').toLowerCase(),
        displayName: body.displayName || cloudexId,
        updatedAt: new Date().toISOString(),
      };
      await Promise.all([
        hfCommitFile(
          repoId,
          token,
          `users/${cloudexId}.json`,
          JSON.stringify(userRecord, null, 2),
          `Register CloudeX user ${cloudexId}`
        ),
        upsertDirectoryUser(env, userRecord),
      ]);
      return jsonResponse({ ok: true, user: userRecord });
    }

    // 2. Search users by CloudeX ID or username (O(log N) DO SQLite index, zero O(N) HF loop)
    if (url.pathname === '/users/search' && request.method === 'GET') {
      const q = (url.searchParams.get('q') || '').trim().toLowerCase();
      if (!q) return jsonResponse({ ok: true, results: [] });

      if (env.MESSENGER_HUB) {
        const stub = env.MESSENGER_HUB.get(env.MESSENGER_HUB.idFromName('bytex-messenger-v1'));
        const doUrl = new URL(request.url);
        doUrl.pathname = '/users/search';
        let doRes = await stub.fetch(doUrl.toString()).catch(() => null);
        let doData = doRes ? await doRes.json().catch(() => ({})) : {};
        if ((doData.results || []).length === 0 && !DIRECTORY_BACKFILLED_IN_ISOLATE) {
          await maybeBackfillDirectoryFromHf(env, repoId, token);
          doRes = await stub.fetch(doUrl.toString()).catch(() => null);
          doData = doRes ? await doRes.json().catch(() => ({})) : {};
        }
        return jsonResponse({ ok: true, results: doData.results || [] });
      }
      return jsonResponse({ ok: true, results: [] });
    }

    // 3. Send or update friend request
    if (url.pathname === '/friends/request' && request.method === 'POST') {
      const body = await request.json();
      const fromId = (body.fromId || caller.cloudexId || '').trim();
      const toId = (body.toId || '').trim();
      if (!fromId || !toId) {
        return jsonResponse({ ok: false, error: 'Missing fromId or toId' }, 400);
      }
      const reqPayload = {
        fromId,
        fromUsername: body.fromUsername || '',
        fromDisplayName: body.fromDisplayName || fromId,
        toId,
        status: body.status || 'pending',
        updatedAt: new Date().toISOString(),
      };
      await hfCommitFile(
        repoId,
        token,
        `friend_requests/${toId}/${fromId}.json`,
        JSON.stringify(reqPayload, null, 2),
        `Friend request ${fromId} -> ${toId}`
      );
      return jsonResponse({ ok: true, request: reqPayload });
    }

    // 4. Upload encrypted shared package (`shared_packages/{transferId}/payload.enc` + manifest)
    if (url.pathname === '/shares/upload' && request.method === 'POST') {
      const body = await request.json();
      const manifest = body.manifest;
      const encryptedBase64 = body.encryptedBase64;
      if (!manifest || !manifest.transferId || !manifest.recipientId || !encryptedBase64) {
        return jsonResponse({ ok: false, error: 'Invalid share payload' }, 400);
      }

      const transferId = manifest.transferId;
      const recipientId = manifest.recipientId;
      const packagePath = `shared_packages/${transferId}/${manifest.filename || 'payload'}.enc`;
      const manifestPath = `transfer_manifests/${recipientId}/${transferId}.json`;

      manifest.cloudPath = packagePath;
      const uploadedBoth = await hfCommitBatch(
        repoId,
        token,
        [
          { path: packagePath, content: encryptedBase64, isBase64: true },
          { path: manifestPath, content: JSON.stringify(manifest, null, 2), isBase64: false },
        ],
        `Create encrypted share ${transferId} for ${recipientId}`
      );

      return jsonResponse({
        ok: uploadedBoth,
        transferId,
        cloudPath: packagePath,
      });
    }

    // 5. List incoming shared manifests for a recipient
    if (url.pathname === '/shares/inbox' && request.method === 'GET') {
      const userId = (url.searchParams.get('userId') || caller.cloudexId || '').trim();
      if (!userId) {
        return jsonResponse({ ok: false, error: 'Missing userId' }, 400);
      }
      const items = await hfListTree(repoId, token, `transfer_manifests/${userId}`);
      const transfers = [];
      for (const item of items) {
        if (item.type === 'file' && item.path.endsWith('.json')) {
          const manifest = await hfReadJson(repoId, token, item.path);
          if (manifest && !manifest.isRevoked) {
            if (manifest.expiresAt && new Date(manifest.expiresAt).getTime() < Date.now()) {
              continue;
            }
            transfers.push(manifest);
          }
        }
      }
      return jsonResponse({ ok: true, transfers });
    }

    // 6. Download encrypted shared package (verifies recipient or sender identity)
    if (url.pathname === '/shares/download' && request.method === 'GET') {
      const transferId = (url.searchParams.get('transferId') || '').trim();
      const recipientId = (url.searchParams.get('recipientId') || caller.cloudexId || '').trim();
      if (!transferId || !recipientId) {
        return jsonResponse({ ok: false, error: 'Missing transferId or recipientId' }, 400);
      }
      const manifestPath = `transfer_manifests/${recipientId}/${transferId}.json`;
      const manifest = await hfReadJson(repoId, token, manifestPath);
      if (!manifest || manifest.isRevoked) {
        return jsonResponse({ ok: false, error: 'Transfer not found or revoked' }, 404);
      }
      if (manifest.expiresAt && new Date(manifest.expiresAt).getTime() < Date.now()) {
        return jsonResponse({ ok: false, error: 'Transfer has expired' }, 410);
      }
      const bytes = await hfReadBytes(repoId, token, manifest.cloudPath);
      if (!bytes) {
        return jsonResponse({ ok: false, error: 'Encrypted package missing' }, 404);
      }
      return new Response(bytes, {
        status: 200,
        headers: {
          'Content-Type': 'application/octet-stream',
          ...CORS_HEADERS,
        },
      });
    }

    // 7. Complete import or revoke transfer (enforces deleteAfterImport or sender revoke)
    if ((url.pathname === '/shares/complete' || url.pathname === '/shares/revoke') && request.method === 'POST') {
      const body = await request.json();
      const transferId = (body.transferId || '').trim();
      const recipientId = (body.recipientId || '').trim();
      if (!transferId || !recipientId) {
        return jsonResponse({ ok: false, error: 'Missing transferId or recipientId' }, 400);
      }
      const manifestPath = `transfer_manifests/${recipientId}/${transferId}.json`;
      const manifest = await hfReadJson(repoId, token, manifestPath);
      if (!manifest) {
        return jsonResponse({ ok: false, error: 'Manifest not found' }, 404);
      }

      const isRevoke = url.pathname === '/shares/revoke';
      const shouldDeleteBlob =
        isRevoke || manifest.expiryOption === 'deleteAfterImport';

      if (shouldDeleteBlob && manifest.cloudPath) {
        await hfDeleteFile(
          repoId,
          token,
          manifest.cloudPath,
          `${isRevoke ? 'Revoke' : 'Delete after import'} shared blob ${transferId}`
        );
      }

      manifest.isImported = !isRevoke ? true : manifest.isImported;
      manifest.isRevoked = isRevoke || shouldDeleteBlob;
      await hfCommitFile(
        repoId,
        token,
        manifestPath,
        JSON.stringify(manifest, null, 2),
        `Update manifest state for ${transferId}`
      );

      return jsonResponse({ ok: true, deletedBlob: shouldDeleteBlob });
    }

    if (
      (url.pathname.startsWith('/api/learn/duels/') ||
        url.pathname.startsWith('/api/learn/tournaments/') ||
        url.pathname.startsWith('/api/learn/play/')) &&
      env.PLAY_ARENA_HUB
    ) {
      let verifiedRole = 'student';
      if (caller.authenticated) {
        const rolesDoc = await hfReadJson(learnRepoId, token, 'learn/users/roles.json').catch(() => null);
        const uid = caller.cloudexId || '';
        const email = (caller.email || '').toLowerCase();
        if (rolesDoc?.users?.[uid]?.role) {
          verifiedRole = rolesDoc.users[uid].role;
        } else if (email === 'server.bytex@gmail.com') {
          verifiedRole = 'admin';
        }
      }
      const stub = env.PLAY_ARENA_HUB.get(env.PLAY_ARENA_HUB.idFromName('cloudex-play-arena-v1'));
      const fwdUrl = new URL(request.url);
      fwdUrl.pathname = url.pathname.replace(/^\/api\/learn/, '');
      const fwdHeaders = new Headers(request.headers);
      if (caller.cloudexId) fwdHeaders.set('X-Verified-CloudeX-Id', caller.cloudexId);
      if (caller.displayName) fwdHeaders.set('X-Verified-Name', caller.displayName);
      fwdHeaders.set('X-Verified-Role', verifiedRole);
      return stub.fetch(new Request(fwdUrl.toString(), {
        method: request.method,
        headers: fwdHeaders,
        body: request.method === 'GET' || request.method === 'HEAD' ? undefined : request.body,
      }));
    }

    const learnResponse = await handleLearnApiRequest({
      request,
      url,
      env,
      repoId: learnRepoId,
      token,
      caller,
      jsonResponse,
      corsHeaders: CORS_HEADERS,
      hfReadJson,
      hfCommitFile,
      hfCommitBatch,
      hfDeleteFile,
      hfListTree,
    });
    if (learnResponse) return learnResponse;

    const musicLyricsAiResponse = await handleMusicLyricsAiRequest({
      request,
      url,
      env,
      jsonResponse,
    });
    if (musicLyricsAiResponse) return musicLyricsAiResponse;

    if (
      env.ASSETS &&
      (url.pathname.startsWith('/assets/') || url.pathname.startsWith('/web-apps/'))
    ) {
      const dirMatch = url.pathname.match(/^\/web-apps\/(cloudearn|cloudex|cloudhat)\/?$/);
      if (dirMatch) {
        const idxUrl = new URL(request.url);
        idxUrl.pathname = `/web-apps/${dirMatch[1]}/index.html`;
        return env.ASSETS.fetch(new Request(idxUrl.toString(), request));
      }
      return env.ASSETS.fetch(request);
    }

    return jsonResponse({ ok: false, error: 'Route not found' }, 404);
  },
};

// ---------------------------------------------------------------------------
// Advanced Multi-Source AI Web Search & Live Webpage Reader
// ---------------------------------------------------------------------------

function _isSafePublicWebUrl(rawUrl) {
  try {
    const parsed = new URL(rawUrl);
    if (parsed.protocol !== 'https:' && parsed.protocol !== 'http:') return false;
    const host = parsed.hostname.toLowerCase();
    if (
      host === 'localhost' ||
      host.endsWith('.local') ||
      host.endsWith('.internal') ||
      host === '0.0.0.0' ||
      host === '::1' ||
      /^127\./.test(host) ||
      /^10\./.test(host) ||
      /^192\.168\./.test(host) ||
      /^169\.254\./.test(host) ||
      /^172\.(1[6-9]|2\d|3[01])\./.test(host)
    ) {
      return false;
    }
    return true;
  } catch {
    return false;
  }
}

function _decodeHtmlEntities(str) {
  return String(str || '')
    .replace(/&amp;/g, '&')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"')
    .replace(/&#39;|&apos;/g, "'")
    .replace(/&nbsp;/g, ' ')
    .replace(/&#(\d+);/g, (_, n) => {
      const code = Number(n);
      return Number.isFinite(code) && code > 0 && code < 0x10ffff
        ? String.fromCodePoint(code)
        : ' ';
    })
    .replace(/\s+/g, ' ')
    .trim();
}

function _stripHtmlToText(html, maxChars = 1400) {
  const cleaned = String(html || '')
    .replace(/<script[\s\S]*?<\/script>/gi, ' ')
    .replace(/<style[\s\S]*?<\/style>/gi, ' ')
    .replace(/<noscript[\s\S]*?<\/noscript>/gi, ' ')
    .replace(/<svg[\s\S]*?<\/svg>/gi, ' ')
    .replace(/<(nav|header|footer|aside|form)[\s\S]*?<\/\1>/gi, ' ')
    .replace(/<[^>]+>/g, ' ');
  const text = _decodeHtmlEntities(cleaned);
  return text.length > maxChars ? `${text.slice(0, maxChars).trim()}...` : text;
}

function _extractHtmlTitle(html) {
  const m = String(html || '').match(/<title[^>]*>([\s\S]*?)<\/title>/i);
  return m ? _decodeHtmlEntities(m[1]).slice(0, 140) : '';
}

function _safeDomain(rawUrl) {
  try {
    return new URL(rawUrl).hostname.replace(/^www\./, '');
  } catch {
    return '';
  }
}

async function _fetchWithTimeout(targetUrl, options = {}, timeoutMs = 4000) {
  const ctrl = new AbortController();
  const timer = setTimeout(() => ctrl.abort(), timeoutMs);
  try {
    return await fetch(targetUrl, { ...options, signal: ctrl.signal });
  } finally {
    clearTimeout(timer);
  }
}

async function _readWebPageExcerpt(targetUrl, maxChars = 1200) {
  if (!_isSafePublicWebUrl(targetUrl)) return null;
  try {
    const res = await _fetchWithTimeout(
      targetUrl,
      {
        headers: {
          'User-Agent':
            'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0 Mobile Safari/537.36',
          Accept: 'text/html,application/xhtml+xml,text/plain;q=0.9,*/*;q=0.5',
        },
        redirect: 'follow',
      },
      3800
    );
    if (!res.ok) return null;
    const ct = (res.headers.get('content-type') || '').toLowerCase();
    if (!ct.includes('text/html') && !ct.includes('text/plain') && !ct.includes('xml')) {
      return null;
    }
    const raw = (await res.text()).slice(0, 160000);
    const title = _extractHtmlTitle(raw) || _safeDomain(targetUrl);
    const excerpt = _stripHtmlToText(raw, maxChars);
    if (excerpt.length < 40) return null;
    return { title, url: targetUrl, domain: _safeDomain(targetUrl), excerpt };
  } catch {
    return null;
  }
}

async function _searchDuckDuckGoHtml(query, limit = 5) {
  try {
    const ddgUrl = `https://html.duckduckgo.com/html/?q=${encodeURIComponent(query)}`;
    const res = await _fetchWithTimeout(
      ddgUrl,
      {
        headers: {
          'User-Agent':
            'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0 Safari/537.36',
          Accept: 'text/html',
        },
      },
      4200
    );
    if (!res.ok) return [];
    const html = await res.text();
    const out = [];
    const blockRe =
      /<a[^>]*class="[^"]*result__a[^"]*"[^>]*href="([^"]+)"[^>]*>([\s\S]*?)<\/a>[\s\S]*?(?:<a[^>]*class="[^"]*result__snippet[^"]*"[^>]*>([\s\S]*?)<\/a>|<div[^>]*class="[^"]*result__snippet[^"]*"[^>]*>([\s\S]*?)<\/div>)?/gi;
    let match;
    while ((match = blockRe.exec(html)) !== null && out.length < limit) {
      let href = _decodeHtmlEntities(match[1]);
      if (href.startsWith('//')) href = `https:${href}`;
      try {
        const u = new URL(href);
        const uddg = u.searchParams.get('uddg');
        if (uddg) href = uddg;
      } catch {}
      if (!_isSafePublicWebUrl(href)) continue;
      const title = _stripHtmlToText(match[2], 140);
      const snippet = _stripHtmlToText(match[3] || match[4] || '', 300);
      if (!title) continue;
      out.push({
        title,
        url: href,
        domain: _safeDomain(href),
        snippet,
        sourceType: 'web',
        publishedAt: '',
      });
    }
    return out;
  } catch {
    return [];
  }
}

async function _searchGoogleNewsRss(query, lang = 'ms', limit = 4) {
  try {
    const isMs = lang === 'ms';
    const hl = isMs ? 'ms' : 'en-MY';
    const ceid = isMs ? 'MY:ms' : 'MY:en';
    const rssUrl = `https://news.google.com/rss/search?q=${encodeURIComponent(query)}&hl=${hl}&gl=MY&ceid=${encodeURIComponent(ceid)}`;
    const res = await _fetchWithTimeout(
      rssUrl,
      { headers: { 'User-Agent': 'CloudeX-AI-Search/1.0' } },
      3800
    );
    if (!res.ok) return [];
    const xml = await res.text();
    const out = [];
    const itemRe = /<item>([\s\S]*?)<\/item>/gi;
    let m;
    while ((m = itemRe.exec(xml)) !== null && out.length < limit) {
      const block = m[1];
      const titleM = block.match(/<title>([\s\S]*?)<\/title>/i);
      const linkM = block.match(/<link>([\s\S]*?)<\/link>/i);
      const pubM = block.match(/<pubDate>([\s\S]*?)<\/pubDate>/i);
      const srcM = block.match(/<source[^>]*>([\s\S]*?)<\/source>/i);
      const title = _decodeHtmlEntities(
        (titleM ? titleM[1] : '').replace(/<!\[CDATA\[|\]\]>/g, '')
      );
      const link = _decodeHtmlEntities(linkM ? linkM[1] : '');
      const pubDate = _decodeHtmlEntities(pubM ? pubM[1] : '');
      const srcName = _decodeHtmlEntities(srcM ? srcM[1] : 'Google News');
      if (!title || !_isSafePublicWebUrl(link)) continue;
      out.push({
        title,
        url: link,
        domain: srcName || _safeDomain(link),
        snippet: pubDate ? `${srcName} (${pubDate})` : srcName,
        sourceType: 'news',
        publishedAt: pubDate,
      });
    }
    return out;
  } catch {
    return [];
  }
}

function _isBlockedWikiUrl(rawUrl) {
  try {
    const host = new URL(rawUrl).hostname.toLowerCase();
    return (
      host === 'wikipedia.org' ||
      host.endsWith('.wikipedia.org') ||
      host === 'wikimedia.org' ||
      host.endsWith('.wikimedia.org') ||
      host === 'wiktionary.org' ||
      host.endsWith('.wiktionary.org')
    );
  } catch {
    return false;
  }
}

function _domainQualityScore(domain) {
  const d = String(domain || '').toLowerCase();
  if (d.endsWith('.gov.my') || d.endsWith('.gov') || d.endsWith('.edu.my') || d.endsWith('.edu')) {
    return 30;
  }
  if (
    d.includes('bernama.com') ||
    d.includes('bharian.com.my') ||
    d.includes('astroawani.com') ||
    d.includes('thestar.com.my') ||
    d.includes('nst.com.my') ||
    d.includes('malaymail.com') ||
    d.includes('hmetro.com.my') ||
    d.includes('utusan.com.my') ||
    d.includes('reuters.com') ||
    d.includes('bbc.com') ||
    d.includes('developer.') ||
    d.includes('docs.') ||
    d.includes('github.com') ||
    d.includes('stackoverflow.com') ||
    d.endsWith('.org')
  ) {
    return 18;
  }
  return 5;
}

async function _searchBingRss(query, limit = 6) {
  try {
    const bingUrl = `https://www.bing.com/search?q=${encodeURIComponent(query)}&format=rss&mkt=ms-MY&setlang=ms`;
    const res = await _fetchWithTimeout(
      bingUrl,
      {
        headers: {
          'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0 Safari/537.36',
          Accept: 'application/rss+xml, application/xml, text/xml;q=0.9',
        },
      },
      4200
    );
    if (!res.ok) return [];
    const xml = await res.text();
    const out = [];
    const itemRe = /<item>([\s\S]*?)<\/item>/gi;
    let m;
    while ((m = itemRe.exec(xml)) !== null && out.length < limit) {
      const block = m[1];
      const titleM = block.match(/<title>([\s\S]*?)<\/title>/i);
      const linkM = block.match(/<link>([\s\S]*?)<\/link>/i);
      const descM = block.match(/<description>([\s\S]*?)<\/description>/i);
      const pubM = block.match(/<pubDate>([\s\S]*?)<\/pubDate>/i);
      const title = _decodeHtmlEntities(
        (titleM ? titleM[1] : '').replace(/<!\[CDATA\[|\]\]>/g, '')
      );
      const link = _decodeHtmlEntities(
        (linkM ? linkM[1] : '').replace(/<!\[CDATA\[|\]\]>/g, '')
      );
      const snippet = _stripHtmlToText(
        (descM ? descM[1] : '').replace(/<!\[CDATA\[|\]\]>/g, ''),
        320
      );
      const pubDate = _decodeHtmlEntities(pubM ? pubM[1] : '');
      if (!title || !_isSafePublicWebUrl(link) || _isBlockedWikiUrl(link)) continue;
      out.push({
        title,
        url: link,
        domain: _safeDomain(link),
        snippet,
        sourceType: 'web',
        publishedAt: pubDate,
      });
    }
    return out;
  } catch {
    return [];
  }
}

function _extractYouTubeId(rawUrl) {
  try {
    const u = new URL(rawUrl);
    const host = u.hostname.toLowerCase().replace(/^www\./, '');
    if (host === 'youtu.be') {
      const id = u.pathname.replace(/^\/+/, '').split('/')[0];
      return /^[a-zA-Z0-9_-]{11}$/.test(id) ? id : null;
    }
    if (host === 'youtube.com' || host === 'm.youtube.com' || host === 'music.youtube.com') {
      const v = u.searchParams.get('v');
      if (v && /^[a-zA-Z0-9_-]{11}$/.test(v)) return v;
      const m = u.pathname.match(/^\/(shorts|embed|live)\/([a-zA-Z0-9_-]{11})/);
      if (m) return m[2];
    }
    return null;
  } catch {
    return null;
  }
}

async function _searchLocationNominatim(query) {
  if (!query || query.length < 3) return [];
  try {
    const cleaned = query
      .replace(/\b(lokasi|alamat|peta|map|maps|di mana|kat mana|dekat|arah|directions?|location|address|where is|find)\b/gi, ' ')
      .replace(/\s+/g, ' ')
      .trim();
    const q = cleaned.length >= 2 ? cleaned : query;
    const url = `https://nominatim.openstreetmap.org/search?format=jsonv2&limit=2&q=${encodeURIComponent(q)}`;
    const res = await _fetchWithTimeout(
      url,
      {
        headers: {
          Accept: 'application/json',
          'User-Agent': 'CloudeX-AI/1.0 (+https://cloudex.bytex.work)',
        },
      },
      3500
    );
    if (!res.ok) return [];
    const data = await res.json();
    if (!Array.isArray(data)) return [];
    const out = [];
    for (const item of data.slice(0, 2)) {
      const lat = Number(item?.lat);
      const lng = Number(item?.lon);
      if (!Number.isFinite(lat) || !Number.isFinite(lng)) continue;
      const display = String(item?.display_name || '').trim();
      const shortName = String(item?.name || '').trim() || display.split(',')[0].trim();
      if (!shortName) continue;
      out.push({
        type: 'location',
        title: shortName.slice(0, 90),
        subtitle: display.slice(0, 140),
        url: `https://www.google.com/maps/search/?api=1&query=${lat},${lng}`,
        lat,
        lng,
      });
    }
    return out;
  } catch {
    return [];
  }
}

async function _searchTavily(query, apiKey, deep = false, limit = 5, includePhotos = true) {
  if (!apiKey) return { results: [], images: [] };
  try {
    const res = await _fetchWithTimeout(
      'https://api.tavily.com/search',
      {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          api_key: apiKey,
          query,
          search_depth: deep ? 'advanced' : 'basic',
          max_results: limit,
          include_answer: false,
          include_images: includePhotos,
          exclude_domains: ['wikipedia.org', 'ms.wikipedia.org', 'en.wikipedia.org'],
        }),
      },
      5000
    );
    if (!res.ok) return { results: [], images: [] };
    const data = await res.json();
    const results = Array.isArray(data?.results) ? data.results : [];
    const out = [];
    for (const r of results) {
      const link = String(r?.url || '').trim();
      const title = String(r?.title || '').trim();
      const content = String(r?.content || '').trim();
      if (!title || !_isSafePublicWebUrl(link) || _isBlockedWikiUrl(link)) continue;
      out.push({
        title,
        url: link,
        domain: _safeDomain(link),
        snippet: content.slice(0, 320),
        pageExcerpt: deep ? content.slice(0, 950) : undefined,
        sourceType: 'ai_web',
        publishedAt: String(r?.published_date || ''),
      });
    }
    const rawImages = Array.isArray(data?.images) ? data.images : [];
    const images = [];
    for (const img of rawImages) {
      const imgUrl = typeof img === 'string' ? img.trim() : String(img?.url || '').trim();
      const caption = typeof img === 'object' ? String(img?.description || '').trim() : '';
      if (!_isSafePublicWebUrl(imgUrl) || _isBlockedWikiUrl(imgUrl)) continue;
      images.push({
        type: 'photo',
        title: caption ? caption.slice(0, 90) : query.slice(0, 70),
        subtitle: _safeDomain(imgUrl),
        url: imgUrl,
        thumbnailUrl: imgUrl,
      });
      if (images.length >= 4) break;
    }
    return { results: out, images };
  } catch {
    return { results: [], images: [] };
  }
}

async function _searchBrave(query, apiKey, limit = 5) {
  if (!apiKey) return { results: [], images: [] };
  try {
    const braveUrl = `https://api.search.brave.com/res/v1/web/search?q=${encodeURIComponent(query)}&count=${limit}&country=MY`;
    const res = await _fetchWithTimeout(
      braveUrl,
      {
        headers: {
          Accept: 'application/json',
          'X-Subscription-Token': apiKey,
        },
      },
      4500
    );
    if (!res.ok) return { results: [], images: [] };
    const data = await res.json();
    const results = Array.isArray(data?.web?.results) ? data.web.results : [];
    const out = [];
    const images = [];
    for (const r of results) {
      const link = String(r?.url || '').trim();
      const title = _decodeHtmlEntities(r?.title || '');
      const desc = _stripHtmlToText(r?.description || '', 320);
      if (!title || !_isSafePublicWebUrl(link) || _isBlockedWikiUrl(link)) continue;
      out.push({
        title,
        url: link,
        domain: _safeDomain(link),
        snippet: desc,
        sourceType: 'ai_web',
        publishedAt: String(r?.age || ''),
      });
      const thumb = String(r?.thumbnail?.src || '').trim();
      if (thumb && _isSafePublicWebUrl(thumb) && images.length < 3) {
        images.push({
          type: 'photo',
          title: title.slice(0, 90),
          subtitle: _safeDomain(link),
          url: link,
          thumbnailUrl: thumb,
        });
      }
    }
    return { results: out, images };
  } catch {
    return { results: [], images: [] };
  }
}

async function handleAiWebSearch(request, url, env = {}) {
  try {
    let query = '';
    let targetUrl = '';
    let deep = false;
    let maxResults = 5;
    let lang = 'ms';
    let includeLocation = false;
    let includePhotos = true;

    if (request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      query = String(body.query || '').trim();
      targetUrl = String(body.targetUrl || '').trim();
      deep = body.deep === true;
      maxResults = Math.min(8, Math.max(2, Number(body.maxResults) || 5));
      lang = body.lang === 'en' ? 'en' : 'ms';
      includeLocation = body.includeLocation === true;
      includePhotos = body.includePhotos !== false;
    } else {
      query = (url.searchParams.get('q') || '').trim();
      targetUrl = (url.searchParams.get('url') || '').trim();
      deep = url.searchParams.get('deep') === '1' || url.searchParams.get('deep') === 'true';
      maxResults = Math.min(8, Math.max(2, Number(url.searchParams.get('max')) || 5));
      lang = url.searchParams.get('lang') === 'en' ? 'en' : 'ms';
      includeLocation = url.searchParams.get('loc') === '1';
      includePhotos = url.searchParams.get('photos') !== '0';
    }

    if (!query && !targetUrl) {
      return jsonResponse({ ok: false, error: 'Missing query or targetUrl.' }, 400);
    }

    const sources = [];
    const media = [];
    const seenMediaUrls = new Set();

    const pushMedia = (card) => {
      if (!card || !card.url) return;
      const key = `${card.type}:${card.url}`;
      if (seenMediaUrls.has(key)) return;
      seenMediaUrls.add(key);
      media.push(card);
    };

    // 1. Direct URL Live Webpage Reader (when user pastes a link in chat)
    if (targetUrl) {
      const ytId = _extractYouTubeId(targetUrl);
      const page = await _readWebPageExcerpt(targetUrl, deep ? 2600 : 1800);
      if (page) {
        sources.push({
          index: 1,
          title: page.title,
          url: page.url,
          domain: page.domain,
          snippet: page.excerpt.slice(0, 320),
          pageExcerpt: page.excerpt,
          sourceType: 'page',
          publishedAt: '',
        });
      }
      if (ytId) {
        pushMedia({
          type: 'video',
          title: page?.title || 'Video YouTube',
          subtitle: 'YouTube',
          url: targetUrl,
          thumbnailUrl: `https://i.ytimg.com/vi/${ytId}/hqdefault.jpg`,
        });
      }
    }

    // 2. Hybrid Multi-Engine Search (ZERO Wikipedia!):
    //    Priority #1: Tavily AI Search / Brave Search (auto-active if secrets set)
    //    Priority #2 (Zero-Key, Always Active): Bing Full Web + DuckDuckGo Web + Google News Malaysia
    if (query) {
      const tavilyKey = String(env.TAVILY_API_KEY || '').trim();
      const braveKey = String(env.BRAVE_SEARCH_API_KEY || '').trim();

      const tasks = [
        tavilyKey
          ? _searchTavily(query, tavilyKey, deep, maxResults, includePhotos)
          : Promise.resolve({ results: [], images: [] }),
        braveKey ? _searchBrave(query, braveKey, maxResults) : Promise.resolve({ results: [], images: [] }),
        _searchBingRss(query, maxResults + 3),
        _searchDuckDuckGoHtml(query, maxResults + 2),
        _searchGoogleNewsRss(query, lang, 3),
        includeLocation ? _searchLocationNominatim(query) : Promise.resolve([]),
      ];

      const [tavilyRes, braveRes, bingRes, ddgRes, newsRes, locRes] = await Promise.allSettled(tasks);

      const tavilyData = tavilyRes.status === 'fulfilled' ? tavilyRes.value : { results: [], images: [] };
      const braveData = braveRes.status === 'fulfilled' ? braveRes.value : { results: [], images: [] };

      const priorityResults = [...tavilyData.results, ...braveData.results];

      const openWebResults = [
        ...(bingRes.status === 'fulfilled' ? bingRes.value : []),
        ...(ddgRes.status === 'fulfilled' ? ddgRes.value : []),
      ]
        .filter((item) => !_isBlockedWikiUrl(item.url))
        .sort((a, b) => _domainQualityScore(b.domain) - _domainQualityScore(a.domain));

      const newsResults = (newsRes.status === 'fulfilled' ? newsRes.value : []).filter(
        (item) => !_isBlockedWikiUrl(item.url)
      );

      const merged = [...priorityResults, ...openWebResults, ...newsResults];

      const seenUrls = new Set(sources.map((s) => s.url));
      const seenTitles = new Set(sources.map((s) => s.title.toLowerCase()));
      for (const item of merged) {
        if (sources.length >= maxResults) break;
        if (_isBlockedWikiUrl(item.url)) continue;
        const normUrl = item.url.replace(/\/+$/, '');
        const normTitle = item.title.toLowerCase();
        if (seenUrls.has(normUrl) || seenTitles.has(normTitle)) continue;
        seenUrls.add(normUrl);
        seenTitles.add(normTitle);
        sources.push({
          index: sources.length + 1,
          ...item,
        });
      }

      // Extract rich media cards: Location -> YouTube Videos -> Photos
      if (locRes.status === 'fulfilled' && Array.isArray(locRes.value)) {
        for (const loc of locRes.value.slice(0, 2)) {
          pushMedia(loc);
        }
      }

      let videoCount = media.filter((m) => m.type === 'video').length;
      for (const s of merged) {
        if (videoCount >= 3) break;
        const ytId = _extractYouTubeId(s.url);
        if (ytId) {
          pushMedia({
            type: 'video',
            title: s.title.slice(0, 95),
            subtitle: 'YouTube',
            url: s.url,
            thumbnailUrl: `https://i.ytimg.com/vi/${ytId}/hqdefault.jpg`,
          });
          videoCount++;
        }
      }

      if (includePhotos) {
        const allPhotos = [...(tavilyData.images || []), ...(braveData.images || [])];
        let photoCount = 0;
        for (const photo of allPhotos) {
          if (photoCount >= 3) break;
          pushMedia(photo);
          photoCount++;
        }
      }

      // 3. Deep Research Mode: fetch & read actual article bodies of top 2 web pages
      if (deep && sources.length > 0) {
        const webCandidates = sources
          .filter((s) => (s.sourceType === 'web' || s.sourceType === 'ai_web') && !s.pageExcerpt)
          .slice(0, 2);
        const deepReads = await Promise.allSettled(
          webCandidates.map((s) => _readWebPageExcerpt(s.url, 950))
        );
        for (let i = 0; i < webCandidates.length; i++) {
          const r = deepReads[i];
          if (r.status === 'fulfilled' && r.value && r.value.excerpt) {
            webCandidates[i].pageExcerpt = r.value.excerpt;
          }
        }
      }
    }

    return jsonResponse(
      {
        ok: true,
        query,
        deep,
        fetchedAt: new Date().toISOString(),
        sources,
        media,
      },
      200
    );
  } catch (e) {
    return jsonResponse(
      { ok: false, error: String(e?.message || e || 'Web search failed') },
      500
    );
  }
}

async function handleAiDictionary(request, url) {
  try {
    let text = '';
    let target = 'ms';
    if (request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      text = String(body.text || '').trim().slice(0, 400);
      target = String(body.target || 'ms').trim().toLowerCase();
    } else {
      text = (url.searchParams.get('text') || '').trim().slice(0, 400);
      target = (url.searchParams.get('target') || 'ms').trim().toLowerCase();
    }
    if (!text) {
      return jsonResponse({ ok: false, error: 'Missing text' }, 400);
    }

    const allowedTargets = {
      ms: 'ms',
      en: 'en',
      zh: 'zh-CN',
      ko: 'ko',
      ja: 'ja',
      th: 'th',
      ar: 'ar',
    };
    const tl = allowedTargets[target] || 'ms';

    // 1. Live translation + romanization/pinyin/romaji via public GTX endpoint
    const gtxUrl = `https://translate.googleapis.com/translate_a/single?client=gtx&sl=auto&tl=${encodeURIComponent(tl)}&dt=t&dt=rm&q=${encodeURIComponent(text)}`;
    const gtxRes = await _fetchWithTimeout(
      gtxUrl,
      { headers: { 'User-Agent': 'CloudeX-AI-Dictionary/1.0' } },
      4000
    );

    let translated = '';
    let romanized = '';
    if (gtxRes.ok) {
      const data = await gtxRes.json().catch(() => null);
      if (Array.isArray(data) && Array.isArray(data[0])) {
        const parts = [];
        const romParts = [];
        for (const seg of data[0]) {
          if (Array.isArray(seg)) {
            if (typeof seg[0] === 'string' && seg[0].trim()) parts.push(seg[0]);
            if (typeof seg[2] === 'string' && seg[2].trim()) romParts.push(seg[2]);
          }
        }
        translated = parts.join('').trim();
        romanized = romParts.join(' ').trim();
      }
    }

    // 2. If single English word lookup, also fetch crisp dictionary definition
    let definition = '';
    if (/^[a-zA-Z-]{2,28}$/.test(text)) {
      try {
        const defRes = await _fetchWithTimeout(
          `https://api.dictionaryapi.dev/api/v2/entries/en/${encodeURIComponent(text.toLowerCase())}`,
          {},
          2800
        );
        if (defRes.ok) {
          const defData = await defRes.json().catch(() => null);
          const firstDef =
            defData?.[0]?.meanings?.[0]?.definitions?.[0]?.definition || '';
          if (firstDef) definition = String(firstDef).trim().slice(0, 220);
        }
      } catch {}
    }

    return jsonResponse(
      {
        ok: translated.length > 0 || definition.length > 0,
        text,
        target,
        translated,
        romanized,
        definition,
      },
      200
    );
  } catch (e) {
    return jsonResponse(
      { ok: false, error: String(e?.message || e || 'Dictionary lookup failed') },
      500
    );
  }
}

const HF_PUBLIC_TOOLS_MANIFEST_URL =
  'https://huggingface.co/datasets/6002-30-90/8472916304/resolve/main/ai_tools/manifest.json';

async function _fetchHfPublicToolsManifest() {
  try {
    const res = await _fetchWithTimeout(
      HF_PUBLIC_TOOLS_MANIFEST_URL,
      { headers: { Accept: 'application/json' } },
      3500
    );
    if (!res.ok) return [];
    const data = await res.json().catch(() => null);
    const list = Array.isArray(data) ? data : Array.isArray(data?.tools) ? data.tools : [];
    return list
      .filter((t) => t && typeof t === 'object' && t.id && t.name)
      .map((t) => ({
        id: String(t.id).slice(0, 64),
        name: String(t.name).slice(0, 80),
        category: String(t.category || 'HF Public Library').slice(0, 48),
        description: String(t.description || '').slice(0, 220),
        keywords: Array.isArray(t.keywords)
          ? t.keywords.map((k) => String(k).toLowerCase()).slice(0, 12)
          : [],
        source: 'hf_remote',
        promptTemplate: t.promptTemplate ? String(t.promptTemplate).slice(0, 450) : undefined,
        referenceUrl: t.referenceUrl ? String(t.referenceUrl).slice(0, 260) : undefined,
      }));
  } catch {
    return [];
  }
}

async function handleAiToolsCatalog() {
  const hfTools = await _fetchHfPublicToolsManifest();
  return jsonResponse(
    {
      ok: true,
      source: 'huggingface_public',
      repo: '6002-30-90/8472916304',
      count: hfTools.length,
      tools: hfTools,
    },
    200
  );
}

async function handleAiToolsDiscover(request, env = {}) {
  try {
    const body = await request.json().catch(() => ({}));
    const query = String(body.query || '').trim().slice(0, 120);
    if (query.length < 2) {
      return jsonResponse({ ok: false, error: 'Query terlalu pendek.' }, 400);
    }

    const lower = query.toLowerCase();

    // 1. Check HF Public Library first
    const hfTools = await _fetchHfPublicToolsManifest();
    const hfMatch = hfTools.find(
      (t) =>
        t.name.toLowerCase().includes(lower) ||
        t.keywords.some((k) => lower.includes(k) || k.includes(lower))
    );
    if (hfMatch) {
      return jsonResponse({ ok: true, tool: hfMatch }, 200);
    }

    // 2. Discover from Live Web (Tavily / Brave / Bing) and synthesize safe declarative tool spec
    const tavilyKey = String(env.TAVILY_API_KEY || '').trim();
    const braveKey = String(env.BRAVE_SEARCH_API_KEY || '').trim();
    const searchQuery = `${query} formula OR steps OR calculator OR guide`;

    let topResult = null;
    if (tavilyKey) {
      const tRes = await _searchTavily(searchQuery, tavilyKey, false, 3, false);
      if (tRes.results.length > 0) topResult = tRes.results[0];
    }
    if (!topResult && braveKey) {
      const bRes = await _searchBrave(searchQuery, braveKey, 3);
      if (bRes.results.length > 0) topResult = bRes.results[0];
    }
    if (!topResult) {
      const bingRes = await _searchBingRss(searchQuery, 3);
      if (bingRes.length > 0) topResult = bingRes[0];
    }

    const slug = lower
      .replace(/[^a-z0-9]+/g, '_')
      .replace(/^_+|_+$/g, '')
      .slice(0, 42);
    const keywords = lower
      .split(/\s+/)
      .filter((w) => w.length >= 3)
      .slice(0, 8);
    const titleCased = query
      .split(/\s+/)
      .map((w) => (w ? w[0].toUpperCase() + w.slice(1) : ''))
      .join(' ')
      .slice(0, 64);

    const tool = {
      id: `web_${slug || Date.now()}`,
      name: titleCased,
      category: 'Web Auto-Discovered',
      description: topResult?.snippet
        ? String(topResult.snippet).slice(0, 180)
        : `Tool automatik dari carian web untuk "${titleCased}".`,
      keywords: keywords.length > 0 ? keywords : [lower],
      source: 'web_discovered',
      promptTemplate: topResult
        ? `Gunakan kaedah & fakta rujukan ini (${topResult.domain}): ${String(topResult.snippet || '').slice(0, 320)}`
        : `Laksanakan tugasan "${titleCased}" secara tepat, tersusun langkah demi langkah dalam Bahasa Melayu Malaysia.`,
      referenceUrl: topResult?.url || '',
    };

    return jsonResponse({ ok: true, tool }, 200);
  } catch (e) {
    return jsonResponse(
      { ok: false, error: String(e?.message || e || 'Tool discovery failed') },
      500
    );
  }
}

async function handleAiImageGen(request, env = {}) {
  try {
    const body = await request.json().catch(() => ({}));
    const prompt = String(body.prompt || '').trim().slice(0, 500);
    if (prompt.length < 3) {
      return jsonResponse({ ok: false, error: 'Prompt gambar terlalu pendek.' }, 400);
    }
    if (!env.AI || typeof env.AI.run !== 'function') {
      return jsonResponse({ ok: false, error: 'Cloudflare Workers AI tidak aktif.' }, 503);
    }

    // Try Flux-1 Schnell first (fast & high quality), fallback to SDXL
    try {
      const fluxRes = await env.AI.run('@cf/black-forest-labs/flux-1-schnell', {
        prompt,
        num_steps: 4,
      });
      if (fluxRes && typeof fluxRes.image === 'string' && fluxRes.image.length > 100) {
        return jsonResponse(
          { ok: true, model: 'flux-1-schnell', imageBase64: fluxRes.image },
          200
        );
      }
    } catch {}

    const sdxl = await env.AI.run('@cf/stabilityai/stable-diffusion-xl-base-1.0', {
      prompt,
    });
    if (sdxl instanceof ReadableStream || sdxl instanceof Uint8Array || sdxl instanceof ArrayBuffer) {
      const bytes = sdxl instanceof ReadableStream
        ? new Uint8Array(await new Response(sdxl).arrayBuffer())
        : new Uint8Array(sdxl);
      let binary = '';
      const chunk = 0x8000;
      for (let i = 0; i < bytes.length; i += chunk) {
        binary += String.fromCharCode(...bytes.subarray(i, i + chunk));
      }
      return jsonResponse(
        { ok: true, model: 'sdxl-base-1.0', imageBase64: btoa(binary) },
        200
      );
    }

    return jsonResponse({ ok: false, error: 'Gagal menjana gambar AI.' }, 502);
  } catch (e) {
    return jsonResponse(
      { ok: false, error: String(e?.message || e || 'Image generation failed') },
      500
    );
  }
}

async function _ensureDeployedAppsTable(db) {
  await db
    .prepare(
      'CREATE TABLE IF NOT EXISTS ai_deployed_apps (slug TEXT PRIMARY KEY, title TEXT NOT NULL, html TEXT NOT NULL, created_at TEXT NOT NULL)'
    )
    .run();
}

function _autoHealDeployedHtml(rawHtml) {
  let html = String(rawHtml || '').trim();
  if (!html) return html;

  // Wrap bare SVG into a centered responsive HTML document
  if (/^<svg[\s>]/i.test(html) && !/<html[\s>]/i.test(html)) {
    html = `<!DOCTYPE html>
<html lang="ms"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1.0">
<style>html,body{margin:0;width:100%;height:100%;background:#0b1020;display:flex;align-items:center;justify-content:center;overflow:hidden}svg{max-width:94vw;max-height:94vh;height:auto;width:auto}</style>
</head><body>${html}</body></html>`;
  } else if (!/<html[\s>]/i.test(html) && !/<!doctype/i.test(html)) {
    html = `<!DOCTYPE html>
<html lang="ms"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1.0">
<style>html,body{margin:0;padding:0;min-height:100vh;background:#0b1020;color:#f8fafc;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,sans-serif}</style>
</head><body>${html}</body></html>`;
  }

  // Fix removed Three.js r150+ UMD three.min.js URLs that return 404 and cause blank white screens
  html = html.replace(
    /https?:\/\/(?:unpkg\.com|cdn\.jsdelivr\.net\/npm|cdnjs\.cloudflare\.com\/ajax\/libs)\/three(?:@|\/)(?:0\.1[5-9]\d|0\.[2-9]\d\d|r?1[5-9]\d)[^"']*three(?:\.min)?\.js/gi,
    'https://cdnjs.cloudflare.com/ajax/libs/three.js/r128/three.min.js'
  );
  html = html.replace(
    /https?:\/\/(?:unpkg\.com|cdn\.jsdelivr\.net\/npm)\/three@(?:0\.1[5-9]\d|0\.[2-9]\d\d)[^"']*examples\/js\/controls\/OrbitControls\.js/gi,
    'https://cdn.jsdelivr.net/npm/three@0.128.0/examples/js/controls/OrbitControls.js'
  );

  // Rewrite ES module Three.js & addons imports to esm.sh (which bundles internal 'three' specifiers automatically,
  // permanently preventing "Failed to resolve module specifier 'three'" in OrbitControls.js & WebViews).
  html = html.replace(
    /from\s+['"](?:\/?\.?\/?three|https?:\/\/(?:unpkg\.com|cdn\.jsdelivr\.net\/npm)\/three@[^'"]*\/build\/three\.module(?:\.min)?\.js)['"]/gi,
    "from 'https://esm.sh/three@0.170.0'"
  );
  html = html.replace(
    /from\s+['"](?:three\/addons\/|https?:\/\/(?:unpkg\.com|cdn\.jsdelivr\.net\/npm)\/three@[^'"]*\/examples\/jsm\/)([^'"]+)['"]/gi,
    "from 'https://esm.sh/three@0.170.0/examples/jsm/$1'"
  );

  // Also inject importmap at top of <head> if any module still references bare 'three'
  const usesModuleThree = /from\s+['"]three(?:\/addons\/[^'"]*)?['"]/i.test(html);
  const hasImportMap = /type\s*=\s*['"]importmap['"]/i.test(html);
  if (usesModuleThree && !hasImportMap) {
    const importMapTag =
      '<script type="importmap">{"imports":{"three":"https://esm.sh/three@0.170.0","three/addons/":"https://esm.sh/three@0.170.0/examples/jsm/"}}</script>\n';
    html = /<head[^>]*>/i.test(html)
      ? html.replace(/<head[^>]*>/i, (m) => `${m}\n${importMapTag}`)
      : `${importMapTag}${html}`;
  }

  // Inject global THREE r128 script if code references THREE. without importing or loading three
  const usesGlobalThree = /\bTHREE\.(?:Scene|WebGLRenderer|PerspectiveCamera|BoxGeometry|Clock|Mesh)\b/.test(html);
  const loadsThreeScript = /three(?:\.min|\.module)?\.js/i.test(html);
  if (usesGlobalThree && !loadsThreeScript && !usesModuleThree) {
    const needsOrbit = /\bOrbitControls\b/.test(html);
    const threeTags =
      '<script src="https://cdnjs.cloudflare.com/ajax/libs/three.js/r128/three.min.js"></script>\n' +
      (needsOrbit
        ? '<script src="https://cdn.jsdelivr.net/npm/three@0.128.0/examples/js/controls/OrbitControls.js"></script>\n'
        : '');
    html = /<head[^>]*>/i.test(html)
      ? html.replace(/<head[^>]*>/i, (m) => `${m}\n${threeTags}`)
      : `${threeTags}${html}`;
  }

  // Ensure viewport meta exists for mobile screens
  if (!/name\s*=\s*['"]viewport['"]/i.test(html) && /<head[^>]*>/i.test(html)) {
    html = html.replace(
      /<head[^>]*>/i,
      (m) => `${m}\n<meta name="viewport" content="width=device-width,initial-scale=1.0,maximum-scale=1.0,user-scalable=no">`
    );
  }

  // Inject lightweight runtime error banner so JS errors never leave a silent white screen
  if (!html.includes('__cloudexErrOverlay')) {
    const errScript = `<script>(function(){if(window.__cloudexErrOverlay)return;window.__cloudexErrOverlay=1;function show(m){var d=document.getElementById('cx-err');if(!d){d=document.createElement('div');d.id='cx-err';d.style.cssText='position:fixed;left:12px;right:12px;bottom:12px;z-index:999999;background:rgba(127,29,29,.95);color:#fef2f2;padding:10px 12px;border-radius:10px;font:12px/1.4 monospace;border:1px solid #f87171;max-height:35vh;overflow:auto';document.body&&document.body.appendChild(d)}d.textContent='Ralat JS: '+m}window.addEventListener('error',function(e){show(e.message||'Script error')});window.addEventListener('unhandledrejection',function(e){show(String(e.reason||'Promise rejected'))});})();</script>`;
    if (/<\/head>/i.test(html)) {
      html = html.replace(/<\/head>/i, `${errScript}\n</head>`);
    } else {
      html = `${errScript}\n${html}`;
    }
  }

  return html;
}

async function handleAiWebAppDeploy(request, env = {}) {
  try {
    if (!env.CLOUD_INDEX_DB) {
      return jsonResponse({ ok: false, error: 'Database hosting tidak tersedia.' }, 503);
    }
    const body = await request.json().catch(() => ({}));
    const title = String(body.title || 'CloudeX AI Web App').trim().slice(0, 90);
    const rawHtml = String(body.html || '').trim();
    if (rawHtml.length < 30) {
      return jsonResponse({ ok: false, error: 'Kod HTML terlalu pendek.' }, 400);
    }
    if (rawHtml.length > 350000) {
      return jsonResponse({ ok: false, error: 'Saiz kod HTML melebihi had 350 KB.' }, 413);
    }
    const html = _autoHealDeployedHtml(rawHtml);

    const baseSlug = String(body.slug || title)
      .toLowerCase()
      .replace(/[^a-z0-9]+/g, '-')
      .replace(/^-+|-+$/g, '')
      .slice(0, 36);
    const suffix = Math.random().toString(36).slice(2, 7);
    const slug = `${baseSlug || 'app'}-${suffix}`;

    await _ensureDeployedAppsTable(env.CLOUD_INDEX_DB);
    await env.CLOUD_INDEX_DB.prepare(
      'INSERT OR REPLACE INTO ai_deployed_apps (slug, title, html, created_at) VALUES (?, ?, ?, ?)'
    )
      .bind(slug, title, html, new Date().toISOString())
      .run();

    const liveUrl = `https://cloudex.bytex.work/apps/${slug}`;
    return jsonResponse({ ok: true, slug, title, url: liveUrl }, 200);
  } catch (e) {
    return jsonResponse(
      { ok: false, error: String(e?.message || e || 'Deploy failed') },
      500
    );
  }
}

async function handleServeDeployedApp(url, env = {}) {
  try {
    if (!env.CLOUD_INDEX_DB) {
      return new Response('Hosting database unavailable', { status: 503 });
    }
    const slug = url.pathname.replace(/^\/apps\//, '').replace(/\/+$/, '').trim();
    if (!/^[a-z0-9-]{3,64}$/.test(slug)) {
      return new Response('Invalid app URL', { status: 400 });
    }
    await _ensureDeployedAppsTable(env.CLOUD_INDEX_DB);
    const row = await env.CLOUD_INDEX_DB.prepare(
      'SELECT title, html FROM ai_deployed_apps WHERE slug = ?'
    )
      .bind(slug)
      .first();
    if (!row || !row.html) {
      return new Response('App tidak ditemui (404)', { status: 404 });
    }
    return new Response(_autoHealDeployedHtml(String(row.html)), {
      status: 200,
      headers: {
        'Content-Type': 'text/html; charset=utf-8',
        'Cache-Control': 'public, max-age=60',
        'X-Powered-By': 'CloudeX AI Web Builder',
      },
    });
  } catch {
    return new Response('Gagal memuatkan web app', { status: 500 });
  }
}

const APK_FACTORY_REPO = 'Imran0603/cloudex-app-factory';

function _utf8ToBase64(text) {
  const bytes = new TextEncoder().encode(String(text || ''));
  let bin = '';
  for (let i = 0; i < bytes.length; i += 0x8000) {
    bin += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  }
  return btoa(bin);
}

async function _githubPutFile(repo, path, contentText, message, token) {
  const apiUrl = `https://api.github.com/repos/${repo}/contents/${path}`;
  const headers = {
    Authorization: `Bearer ${token}`,
    Accept: 'application/vnd.github+json',
    'User-Agent': 'CloudeX-APK-Factory',
    'Content-Type': 'application/json',
  };
  let existingSha;
  const check = await fetch(apiUrl, { headers });
  if (check.ok) {
    const meta = await check.json().catch(() => ({}));
    existingSha = meta.sha;
  }
  const putRes = await fetch(apiUrl, {
    method: 'PUT',
    headers,
    body: JSON.stringify({
      message,
      content: _utf8ToBase64(contentText),
      ...(existingSha ? { sha: existingSha } : {}),
    }),
  });
  if (!putRes.ok) {
    const errTxt = await putRes.text().catch(() => '');
    throw new Error(`GitHub upload ${path} gagal (${putRes.status}): ${errTxt.slice(0, 140)}`);
  }
}

async function handleAiApkFactoryBuild(request, env = {}) {
  try {
    const body = await request.json().catch(() => ({}));
    const token = String(
      env.GITHUB_APK_TOKEN || env.GH_TOKEN || body.githubToken || ''
    ).trim();
    if (!token) {
      return jsonResponse(
        {
          ok: false,
          needsToken: true,
          error:
            'GITHUB_APK_TOKEN belum ditetapkan pada Cloudflare Worker. Masukkan GitHub Personal Access Token (scope: repo, workflow) atau tetapkan secret GITHUB_APK_TOKEN.',
        },
        401
      );
    }

    const mode = String(body.mode || 'web').toLowerCase() === 'flutter' ? 'flutter' : 'web';
    const appName = String(body.appName || 'CloudeX Mini App').trim().slice(0, 60);
    const baseSlug = String(body.slug || appName)
      .toLowerCase()
      .replace(/[^a-z0-9]+/g, '-')
      .replace(/^-+|-+$/g, '')
      .slice(0, 28);
    const suffix = Math.random().toString(36).slice(2, 6);
    const slug = `${baseSlug || 'app'}-${suffix}`;
    const pkgTail = slug.replace(/[^a-z0-9]/g, '').slice(0, 20) || 'app';
    const packageId = `com.bytex.ai.${/^[a-z]/.test(pkgTail) ? pkgTail : `a${pkgTail}`}`;

    const filesToUpload = {};
    if (mode === 'flutter') {
      const rawFiles = body.files && typeof body.files === 'object' ? body.files : {};
      for (const [relPath, content] of Object.entries(rawFiles)) {
        const clean = String(relPath || '')
          .replace(/^\/+/, '')
          .replace(/\.\./g, '');
        if (!clean || typeof content !== 'string') continue;
        filesToUpload[clean] = content;
      }
      if (!filesToUpload['lib/main.dart']) {
        return jsonResponse(
          { ok: false, error: 'Projek Flutter mesti mengandungi lib/main.dart.' },
          400
        );
      }
    } else {
      const html = String(body.html || '').trim();
      if (html.length >= 20) {
        filesToUpload['index.html'] = html;
      }
    }

    for (const [relPath, content] of Object.entries(filesToUpload)) {
      await _githubPutFile(
        APK_FACTORY_REPO,
        `projects/${slug}/${relPath}`,
        content,
        `feat(apk-factory): add ${slug}/${relPath}`,
        token
      );
    }

    const workflowFile = mode === 'flutter' ? 'build_flutter_apk.yml' : 'build_web_apk.yml';
    const inputs = {
      slug,
      app_name: appName,
      package_id: packageId,
      ...(mode === 'web' && body.webUrl ? { web_url: String(body.webUrl) } : {}),
    };

    const dispatchRes = await fetch(
      `https://api.github.com/repos/${APK_FACTORY_REPO}/actions/workflows/${workflowFile}/dispatches`,
      {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${token}`,
          Accept: 'application/vnd.github+json',
          'User-Agent': 'CloudeX-APK-Factory',
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({ ref: 'main', inputs }),
      }
    );

    if (!dispatchRes.ok) {
      const errTxt = await dispatchRes.text().catch(() => '');
      return jsonResponse(
        {
          ok: false,
          error: `Gagal mencetuskan workflow (${dispatchRes.status}): ${errTxt.slice(0, 160)}`,
        },
        502
      );
    }

    return jsonResponse(
      {
        ok: true,
        slug,
        mode,
        appName,
        packageId,
        repoUrl: `https://github.com/${APK_FACTORY_REPO}/tree/main/projects/${slug}`,
        actionsUrl: `https://github.com/${APK_FACTORY_REPO}/actions/workflows/${workflowFile}`,
        expectedApkUrl: `https://github.com/${APK_FACTORY_REPO}/releases/download/apk-${slug}/${slug}.apk`,
      },
      200
    );
  } catch (e) {
    return jsonResponse(
      { ok: false, error: String(e?.message || e || 'APK Factory error') },
      500
    );
  }
}

async function handleAiApkFactoryStatus(request, url, env = {}) {
  try {
    const slug = String(url.searchParams.get('slug') || '').trim();
    const mode = String(url.searchParams.get('mode') || 'web').toLowerCase() === 'flutter'
      ? 'flutter'
      : 'web';
    if (!/^[a-z0-9-]{3,64}$/.test(slug)) {
      return jsonResponse({ ok: false, error: 'Slug tidak sah.' }, 400);
    }

    const token = String(env.GITHUB_APK_TOKEN || env.GH_TOKEN || '').trim();
    const headers = {
      Accept: 'application/vnd.github+json',
      'User-Agent': 'CloudeX-APK-Factory',
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
    };

    const workflowFile = mode === 'flutter' ? 'build_flutter_apk.yml' : 'build_web_apk.yml';
    const [runsRes, relRes] = await Promise.all([
      fetch(
        `https://api.github.com/repos/${APK_FACTORY_REPO}/actions/workflows/${workflowFile}/runs?per_page=3`,
        { headers }
      ),
      fetch(
        `https://api.github.com/repos/${APK_FACTORY_REPO}/releases/tags/apk-${slug}`,
        { headers }
      ),
    ]);

    let status = 'queued';
    let conclusion = '';
    let runUrl = `https://github.com/${APK_FACTORY_REPO}/actions/workflows/${workflowFile}`;
    if (runsRes.ok) {
      const runsData = await runsRes.json().catch(() => ({}));
      const latest = Array.isArray(runsData.workflow_runs) ? runsData.workflow_runs[0] : null;
      if (latest) {
        status = String(latest.status || 'queued');
        conclusion = String(latest.conclusion || '');
        runUrl = String(latest.html_url || runUrl);
      }
    }

    let releaseReady = false;
    let apkUrl = `https://github.com/${APK_FACTORY_REPO}/releases/download/apk-${slug}/${slug}.apk`;
    if (relRes.ok) {
      const rel = await relRes.json().catch(() => ({}));
      const assets = Array.isArray(rel.assets) ? rel.assets : [];
      const apkAsset = assets.find((a) => String(a.name || '').endsWith('.apk'));
      if (apkAsset && apkAsset.browser_download_url) {
        releaseReady = true;
        apkUrl = String(apkAsset.browser_download_url);
        status = 'completed';
        conclusion = 'success';
      }
    }

    return jsonResponse(
      { ok: true, slug, status, conclusion, releaseReady, apkUrl, runUrl },
      200
    );
  } catch (e) {
    return jsonResponse(
      { ok: false, error: String(e?.message || e || 'Status check failed') },
      500
    );
  }
}

async function handleAiTranscribe(request, env) {
  if (!env.AI) {
    return jsonResponse({ ok: false, error: 'Workers AI binding unavailable' }, 503);
  }
  try {
    const body = await request.json().catch(() => ({}));
    const audioBase64 = String(body.audioBase64 || '').trim();
    const rawLang = String(body.language || '').trim().toLowerCase();
    const validLangs = new Set(['ms', 'en', 'zh', 'ko', 'ja', 'th', 'ar']);
    const language = validLangs.has(rawLang) ? rawLang : undefined;

    if (!audioBase64 || audioBase64.length < 200) {
      return jsonResponse({ ok: false, error: 'Audio payload is empty or too short' }, 400);
    }
    if (audioBase64.length > 14 * 1024 * 1024) {
      return jsonResponse({ ok: false, error: 'Audio exceeds 10MB limit' }, 413);
    }

    // Primary: Whisper Large V3 Turbo (accepts base64 audio string + optional language, ultra-accurate 7-lang + Manglish)
    try {
      const turboInput = { audio: audioBase64 };
      if (language) turboInput.language = language;
      const turboRes = await env.AI.run('@cf/openai/whisper-large-v3-turbo', turboInput);
      const text = String(turboRes?.text || '').trim();
      if (text) {
        return jsonResponse({
          ok: true,
          text,
          language: String(turboRes?.transcription_info?.language || language || 'auto'),
          model: 'whisper-large-v3-turbo',
        }, 200);
      }
    } catch (_) {}

    // Fallback: Classic @cf/openai/whisper (accepts Uint8Array byte array)
    const binStr = atob(audioBase64);
    const bytes = new Uint8Array(binStr.length);
    for (let i = 0; i < binStr.length; i++) {
      bytes[i] = binStr.charCodeAt(i);
    }
    const classicRes = await env.AI.run('@cf/openai/whisper', { audio: [...bytes] });
    const text = String(classicRes?.text || '').trim();
    if (!text) {
      return jsonResponse({ ok: false, error: 'No speech detected in audio' }, 200);
    }
    return jsonResponse({
      ok: true,
      text,
      language: language || 'auto',
      model: 'whisper',
    }, 200);
  } catch (e) {
    return jsonResponse(
      { ok: false, error: String(e?.message || e || 'Transcription failed') },
      500
    );
  }
}







