import { DurableObject } from 'cloudflare:workers';

const CORS_HEADERS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, POST, PUT, DELETE, OPTIONS',
  'Access-Control-Allow-Headers': 'Content-Type, Authorization, X-CloudeX-Id, X-FCM-Token',
};

function jsonResponse(body, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      'Content-Type': 'application/json; charset=utf-8',
      ...CORS_HEADERS,
    },
  });
}

function canonicalPair(a, b) {
  const sA = String(a || '').trim();
  const sB = String(b || '').trim();
  return sA.localeCompare(sB) <= 0 ? [sA, sB] : [sB, sA];
}

function canonicalThreadId(a, b) {
  const [minId, maxId] = canonicalPair(a, b);
  return `${minId}__${maxId}`;
}

function safeJsonParse(raw, fallback) {
  if (!raw || typeof raw !== 'string') return fallback;
  try {
    return JSON.parse(raw);
  } catch (_) {
    return fallback;
  }
}

async function deleteHfMediaPaths(env, paths) {
  const cleanPaths = (paths || []).filter((p) => typeof p === 'string' && p.trim().length > 0);
  if (cleanPaths.length === 0) return;
  const token = (env.HF_BYTEX_TOKEN || '').trim();
  const repoId = (env.HF_SHARING_REPO || '6002-30-90/3964715820').trim();
  if (!token) return;

  try {
    const header = JSON.stringify({
      key: 'header',
      value: { summary: `Auto-purge ${cleanPaths.length} expired messenger media blob(s)` },
    });
    const deletes = cleanPaths.map((path) =>
      JSON.stringify({ key: 'deletedFile', value: { path } })
    );
    const commitRes = await fetch(`https://huggingface.co/api/datasets/${repoId}/commit/main`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${token}`,
        'Content-Type': 'application/x-ndjson',
      },
      body: `${header}\n${deletes.join('\n')}\n`,
    });
    if (commitRes.ok) {
      await fetch(`https://huggingface.co/api/datasets/${repoId}/super-squash/main`, {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${token}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({ message: 'Purge deleted messenger media Git history' }),
      }).catch(() => {});
    }
  } catch (_) {}
}

export class MessengerHubDO extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    this.ctx = ctx;
    this.env = env;
    this.sql = ctx.storage.sql;
    this.ctx.blockConcurrencyWhile(async () => {
      this._initSchema();
    });
  }

  _initSchema() {
    this.sql.exec(`
      CREATE TABLE IF NOT EXISTS pc_ephemeral_kv (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL,
        expires_at INTEGER NOT NULL
      );
    `);

    this.sql.exec(`
      CREATE TABLE IF NOT EXISTS users_presence (
        user_id TEXT PRIMARY KEY,
        display_name TEXT NOT NULL DEFAULT '',
        username TEXT NOT NULL DEFAULT '',
        avatar_url TEXT NOT NULL DEFAULT '',
        online INTEGER NOT NULL DEFAULT 0,
        last_seen INTEGER NOT NULL DEFAULT 0
      );
    `);
    this.sql.exec(`
      CREATE INDEX IF NOT EXISTS idx_users_username
      ON users_presence(username);
    `);
    this.sql.exec(`
      CREATE INDEX IF NOT EXISTS idx_users_display
      ON users_presence(display_name);
    `);

    this.sql.exec(`
      CREATE TABLE IF NOT EXISTS friend_links (
        pair_key TEXT PRIMARY KEY,
        user_a TEXT NOT NULL,
        user_b TEXT NOT NULL,
        requester_id TEXT NOT NULL,
        status TEXT NOT NULL,
        updated_at INTEGER NOT NULL
      );
    `);

    this.sql.exec(`
      CREATE TABLE IF NOT EXISTS threads (
        thread_id TEXT PRIMARY KEY,
        user_a TEXT NOT NULL,
        user_b TEXT NOT NULL,
        vanish_seconds INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL
      );
    `);

    this.sql.exec(`
      CREATE TABLE IF NOT EXISTS messages (
        id TEXT PRIMARY KEY,
        thread_id TEXT NOT NULL,
        sender_id TEXT NOT NULL,
        recipient_id TEXT NOT NULL,
        msg_type TEXT NOT NULL,
        body TEXT NOT NULL DEFAULT '',
        media_json TEXT,
        reply_to_json TEXT,
        forwarded_from TEXT,
        reactions_json TEXT NOT NULL DEFAULT '{}',
        status TEXT NOT NULL DEFAULT 'sent',
        edited INTEGER NOT NULL DEFAULT 0,
        deleted_for_everyone INTEGER NOT NULL DEFAULT 0,
        hidden_for_json TEXT NOT NULL DEFAULT '[]',
        pinned INTEGER NOT NULL DEFAULT 0,
        view_once INTEGER NOT NULL DEFAULT 0,
        viewed_by_json TEXT NOT NULL DEFAULT '[]',
        expires_at INTEGER,
        created_at INTEGER NOT NULL
      );
    `);

    this.sql.exec(`
      CREATE INDEX IF NOT EXISTS idx_messages_thread_time
      ON messages(thread_id, created_at);
    `);
    this.sql.exec(`
      CREATE INDEX IF NOT EXISTS idx_messages_recipient_status
      ON messages(thread_id, recipient_id, status);
    `);
    this.sql.exec(`
      CREATE INDEX IF NOT EXISTS idx_messages_expires
      ON messages(expires_at);
    `);
    this.sql.exec(`
      CREATE INDEX IF NOT EXISTS idx_friend_links_user_a
      ON friend_links(user_a, updated_at);
    `);
    this.sql.exec(`
      CREATE INDEX IF NOT EXISTS idx_friend_links_user_b
      ON friend_links(user_b, updated_at);
    `);

    this.sql.exec(`
      CREATE TABLE IF NOT EXISTS bots (
        bot_id TEXT PRIMARY KEY,
        owner_id TEXT NOT NULL,
        name TEXT NOT NULL,
        username TEXT NOT NULL UNIQUE,
        description TEXT NOT NULL DEFAULT '',
        api_token TEXT NOT NULL UNIQUE,
        webhook_url TEXT NOT NULL DEFAULT '',
        commands_json TEXT NOT NULL DEFAULT '[]',
        enabled INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      );
    `);

    this.sql.exec(`
      CREATE TABLE IF NOT EXISTS bot_updates (
        update_id INTEGER PRIMARY KEY AUTOINCREMENT,
        bot_id TEXT NOT NULL,
        thread_id TEXT NOT NULL,
        from_id TEXT NOT NULL,
        text TEXT NOT NULL DEFAULT '',
        message_id TEXT NOT NULL DEFAULT '',
        created_at INTEGER NOT NULL
      );
    `);
    this.sql.exec(`
      CREATE INDEX IF NOT EXISTS idx_bot_updates_bot
      ON bot_updates(bot_id, update_id);
    `);

    this.sql.exec(`
      CREATE TABLE IF NOT EXISTS call_logs (
        call_id TEXT PRIMARY KEY,
        caller_id TEXT NOT NULL,
        caller_name TEXT NOT NULL DEFAULT '',
        callee_id TEXT NOT NULL,
        callee_name TEXT NOT NULL DEFAULT '',
        call_type TEXT NOT NULL DEFAULT 'audio',
        status TEXT NOT NULL DEFAULT 'ringing',
        started_at INTEGER NOT NULL,
        ended_at INTEGER,
        duration_sec INTEGER NOT NULL DEFAULT 0
      );
    `);
    this.sql.exec(`
      CREATE INDEX IF NOT EXISTS idx_call_logs_users
      ON call_logs(caller_id, callee_id, started_at);
    `);

    this.sql.exec(`
      CREATE TABLE IF NOT EXISTS active_calls (
        call_id TEXT PRIMARY KEY,
        caller_id TEXT NOT NULL,
        caller_name TEXT NOT NULL DEFAULT '',
        callee_id TEXT NOT NULL,
        callee_name TEXT NOT NULL DEFAULT '',
        call_type TEXT NOT NULL DEFAULT 'audio',
        offer_json TEXT,
        answer_json TEXT,
        caller_ice_json TEXT NOT NULL DEFAULT '[]',
        callee_ice_json TEXT NOT NULL DEFAULT '[]',
        status TEXT NOT NULL DEFAULT 'ringing',
        created_at INTEGER NOT NULL
      );
    `);

    this.sql.exec(`
      CREATE TABLE IF NOT EXISTS group_chats (
        thread_id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        created_by TEXT NOT NULL,
        avatar_color TEXT NOT NULL DEFAULT '#0A6CFF',
        vanish_seconds INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL,
        created_at INTEGER NOT NULL
      );
    `);

    this.sql.exec(`
      CREATE TABLE IF NOT EXISTS group_members (
        thread_id TEXT NOT NULL,
        user_id TEXT NOT NULL,
        role TEXT NOT NULL DEFAULT 'member',
        joined_at INTEGER NOT NULL,
        PRIMARY KEY (thread_id, user_id)
      );
    `);

    this.sql.exec(`
      CREATE TABLE IF NOT EXISTS user_thread_prefs (
        user_id TEXT NOT NULL,
        thread_id TEXT NOT NULL,
        pinned INTEGER NOT NULL DEFAULT 0,
        archived INTEGER NOT NULL DEFAULT 0,
        muted INTEGER NOT NULL DEFAULT 0,
        marked_unread INTEGER NOT NULL DEFAULT 0,
        locked INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (user_id, thread_id)
      );
    `);

    this.sql.exec(`
      CREATE TABLE IF NOT EXISTS user_msg_repos (
        user_id TEXT PRIMARY KEY,
        repo_id TEXT NOT NULL,
        created_at INTEGER NOT NULL
      );
    `);

    this.sql.exec(`
      CREATE TABLE IF NOT EXISTS linked_devices (
        device_id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL,
        device_name TEXT NOT NULL DEFAULT 'CloudeX Web',
        platform TEXT NOT NULL DEFAULT 'web',
        pair_code TEXT NOT NULL DEFAULT '',
        last_active_at INTEGER NOT NULL,
        created_at INTEGER NOT NULL
      );
    `);

    this.sql.exec(`
      CREATE TABLE IF NOT EXISTS virtual_numbers (
        user_id TEXT PRIMARY KEY,
        virtual_number TEXT NOT NULL UNIQUE,
        quiet_mode INTEGER NOT NULL DEFAULT 0,
        allow_unknown INTEGER NOT NULL DEFAULT 1,
        updated_at INTEGER NOT NULL
      );
    `);

    this.sql.exec(`
      CREATE TABLE IF NOT EXISTS user_settings (
        user_id TEXT PRIMARY KEY,
        read_receipts INTEGER NOT NULL DEFAULT 1,
        show_online INTEGER NOT NULL DEFAULT 1,
        default_vanish_seconds INTEGER NOT NULL DEFAULT 0,
        accent_theme TEXT NOT NULL DEFAULT 'cobalt',
        text_scale TEXT NOT NULL DEFAULT 'standard',
        reduced_motion INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL
      );
    `);

    this.sql.exec(`
      CREATE TABLE IF NOT EXISTS smart_invites (
        code TEXT PRIMARY KEY,
        kind TEXT NOT NULL,
        target_id TEXT NOT NULL DEFAULT '',
        creator_id TEXT NOT NULL,
        creator_name TEXT NOT NULL DEFAULT '',
        title TEXT NOT NULL DEFAULT '',
        payload_json TEXT NOT NULL DEFAULT '{}',
        expires_at INTEGER,
        uses_count INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL
      );
    `);

    this.sql.exec(`
      CREATE TABLE IF NOT EXISTS cloud_resource_grants (
        grant_id TEXT PRIMARY KEY,
        owner_id TEXT NOT NULL,
        file_id TEXT NOT NULL,
        file_name TEXT NOT NULL DEFAULT '',
        scope TEXT NOT NULL,
        target_id TEXT NOT NULL,
        permission TEXT NOT NULL DEFAULT 'view',
        expires_at INTEGER,
        revoked INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL
      );
    `);

    this.sql.exec(`
      CREATE TABLE IF NOT EXISTS device_tokens (
        user_id TEXT NOT NULL,
        fcm_token TEXT NOT NULL,
        platform TEXT NOT NULL DEFAULT 'android',
        updated_at INTEGER NOT NULL,
        PRIMARY KEY (user_id, fcm_token)
      );
    `);

    try {
      this.sql.exec(`ALTER TABLE users_presence ADD COLUMN status_text TEXT NOT NULL DEFAULT ''`);
    } catch (_) {}
    try {
      this.sql.exec(`ALTER TABLE users_presence ADD COLUMN status_updated_at INTEGER NOT NULL DEFAULT 0`);
    } catch (_) {}
    try {
      this.sql.exec(`ALTER TABLE messages ADD COLUMN silent INTEGER NOT NULL DEFAULT 0`);
    } catch (_) {}

    this.sql.exec(`
      CREATE TABLE IF NOT EXISTS starred_messages (
        user_id TEXT NOT NULL,
        message_id TEXT NOT NULL,
        thread_id TEXT NOT NULL,
        starred_at INTEGER NOT NULL,
        PRIMARY KEY (user_id, message_id)
      );
    `);
    this.sql.exec(`
      CREATE INDEX IF NOT EXISTS idx_starred_user_time
      ON starred_messages(user_id, starred_at);
    `);

    this.sql.exec(`
      CREATE TABLE IF NOT EXISTS scheduled_messages (
        id TEXT PRIMARY KEY,
        thread_id TEXT NOT NULL,
        sender_id TEXT NOT NULL,
        recipient_id TEXT NOT NULL,
        sender_name TEXT NOT NULL DEFAULT '',
        msg_type TEXT NOT NULL DEFAULT 'text',
        body TEXT NOT NULL DEFAULT '',
        media_json TEXT,
        reply_to_json TEXT,
        silent INTEGER NOT NULL DEFAULT 0,
        deliver_at INTEGER NOT NULL,
        created_at INTEGER NOT NULL
      );
    `);
    this.sql.exec(`
      CREATE INDEX IF NOT EXISTS idx_scheduled_deliver
      ON scheduled_messages(deliver_at);
    `);
    this.sql.exec(`
      CREATE INDEX IF NOT EXISTS idx_scheduled_sender
      ON scheduled_messages(sender_id, thread_id, deliver_at);
    `);
  }

  _bindFcmTokenToUser(userId, fcmToken, platform = 'android') {
    const uid = String(userId || '').trim();
    const tok = String(fcmToken || '').trim();
    if (!uid || !tok || tok.length < 20) return;
    const now = Date.now();
    // Ensure a single physical device token never remains bound to a previously signed-in account
    if (!tok.startsWith('{')) {
      this.sql.exec(
        `DELETE FROM device_tokens WHERE fcm_token = ? AND user_id != ?`,
        tok,
        uid
      );
    }
    this.sql.exec(
      `INSERT INTO device_tokens (user_id, fcm_token, platform, updated_at)
       VALUES (?, ?, ?, ?)
       ON CONFLICT(user_id, fcm_token) DO UPDATE SET
         platform = excluded.platform,
         updated_at = excluded.updated_at`,
      uid,
      tok,
      String(platform || 'android').trim() || 'android',
      now
    );
  }

  _autoCaptureFcmHeader(request, fallbackUserId = '') {
    try {
      const fcmHeader = (request.headers.get('X-FCM-Token') || '').trim();
      if (!fcmHeader || fcmHeader.startsWith('{')) return;
      const uid = (
        request.headers.get('X-Verified-CloudeX-Id') ||
        request.headers.get('X-CloudeX-Id') ||
        fallbackUserId ||
        ''
      ).trim();
      if (!uid) return;
      this._bindFcmTokenToUser(uid, fcmHeader, 'android');
    } catch (_) {}
  }

  _base64UrlEncode(input) {
    const bytes = typeof input === 'string' ? new TextEncoder().encode(input) : new Uint8Array(input);
    let bin = '';
    for (let i = 0; i < bytes.length; i++) bin += String.fromCharCode(bytes[i]);
    return btoa(bin).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
  }

  async _getFcmAccessToken() {
    const raw = String(this.env.FIREBASE_SERVICE_ACCOUNT_JSON || '').trim();
    if (!raw) return null;
    const nowSec = Math.floor(Date.now() / 1000);
    if (this._fcmCachedToken && this._fcmCachedExpiry > nowSec + 60) {
      return { accessToken: this._fcmCachedToken, projectId: this._fcmProjectId };
    }

    let sa;
    try {
      sa = JSON.parse(raw);
    } catch (_) {
      return null;
    }
    const clientEmail = String(sa.client_email || '').trim();
    const privateKeyPem = String(sa.private_key || '').trim();
    const projectId = String(sa.project_id || this.env.FIREBASE_PROJECT_ID || 'cloudex-bytex').trim();
    if (!clientEmail || !privateKeyPem) return null;

    const pemBody = privateKeyPem
      .replace(/-----BEGIN PRIVATE KEY-----/g, '')
      .replace(/-----END PRIVATE KEY-----/g, '')
      .replace(/\s+/g, '');
    const keyBin = atob(pemBody);
    const keyBytes = new Uint8Array(keyBin.length);
    for (let i = 0; i < keyBin.length; i++) keyBytes[i] = keyBin.charCodeAt(i);

    const cryptoKey = await crypto.subtle.importKey(
      'pkcs8',
      keyBytes.buffer,
      { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
      false,
      ['sign']
    );

    const headerB64 = this._base64UrlEncode(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
    const claimsB64 = this._base64UrlEncode(
      JSON.stringify({
        iss: clientEmail,
        scope: 'https://www.googleapis.com/auth/firebase.messaging',
        aud: 'https://oauth2.googleapis.com/token',
        iat: nowSec,
        exp: nowSec + 3600,
      })
    );
    const signingInput = `${headerB64}.${claimsB64}`;
    const sigBuf = await crypto.subtle.sign(
      'RSASSA-PKCS1-v1_5',
      cryptoKey,
      new TextEncoder().encode(signingInput)
    );
    const assertion = `${signingInput}.${this._base64UrlEncode(sigBuf)}`;

    const tokenRes = await fetch('https://oauth2.googleapis.com/token', {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: `grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Ajwt-bearer&assertion=${encodeURIComponent(assertion)}`,
    });
    if (!tokenRes.ok) return null;
    const tokenJson = await tokenRes.json().catch(() => null);
    if (!tokenJson?.access_token) return null;

    this._fcmCachedToken = tokenJson.access_token;
    this._fcmCachedExpiry = nowSec + Number(tokenJson.expires_in || 3600);
    this._fcmProjectId = projectId;
    return { accessToken: this._fcmCachedToken, projectId };
  }

  async _sendFcmDataPush(recipientIds, dataMap) {
    try {
      const rawIds = [...new Set((recipientIds || []).map((x) => String(x || '').trim()).filter(Boolean))];
      if (rawIds.length === 0) return;

      const strData = {};
      for (const [k, v] of Object.entries(dataMap || {})) {
        if (v !== undefined && v !== null) strData[k] = String(v);
      }

      const isCall = strData.type === 'call_incoming';
      const isTest = strData.type === 'test_push';
      const isOta = strData.type === 'ota_update';
      const isSilent = strData.silent === 'true' || strData.silent === '1';

      // Respect per-thread mute preferences for non-call notifications
      const ids = rawIds.filter((uid) => {
        if (isCall || isTest || isOta || !strData.threadId) return true;
        const prefs = this._getThreadPrefs(uid, strData.threadId);
        return !prefs.muted;
      });
      if (ids.length === 0) return;

      const tokens = [];
      for (const uid of ids) {
        const rows = this._queryAll(
          `SELECT fcm_token FROM device_tokens WHERE user_id = ? AND platform != 'web' ORDER BY updated_at DESC LIMIT 8`,
          uid
        );
        for (const r of rows) {
          if (r.fcm_token && !r.fcm_token.startsWith('{')) {
            tokens.push({ uid, token: r.fcm_token });
          }
        }
      }
      if (tokens.length === 0) return;

      const auth = await this._getFcmAccessToken();
      if (!auth?.accessToken) return;

      const fcmUrl = `https://fcm.googleapis.com/v1/projects/${encodeURIComponent(auth.projectId)}/messages:send`;

      await Promise.all(
        tokens.map(async (entry) => {
          const recipientSocketOnline = this._isSocketOnline(entry.uid);
          const messagePayload = {
            token: entry.token,
            data: strData,
            android: {
              priority: isSilent ? 'NORMAL' : 'HIGH',
              direct_boot_ok: true,
              ttl: isCall ? '90s' : '86400s',
              ...(isCall && strData.callId ? { collapse_key: `call_${strData.callId}` } : {}),
            },
          };

          // Always include Android notification block for offline/closed apps so Google Play Services
          // renders the alert in <1s even when Xiaomi HyperOS / ColorOS / OneUI blocks background services
          // after swiping CloudeX from Recents.
          if (isCall) {
            if (!recipientSocketOnline) {
              const callerTitle = strData.callerName || 'CloudeX Caller';
              const callBody =
                strData.callType === 'video'
                  ? 'Incoming CloudeX Video Call - Tap to answer'
                  : 'Incoming CloudeX Voice Call - Tap to answer';
              messagePayload.notification = { title: callerTitle, body: callBody };
              messagePayload.android.notification = {
                channel_id: 'cloudex_incoming_calls_v3',
                sound: 'default',
                default_vibrate_timings: true,
                notification_priority: 'PRIORITY_MAX',
                visibility: 'PUBLIC',
                tag: `call_${strData.callId || 'incoming'}`,
              };
            }
          } else if (isOta) {
            messagePayload.notification = {
              title: strData.title || `CloudeX Update v${strData.version || ''} Available`,
              body: strData.body || 'New CloudeX update is ready. Tap to install.',
            };
            messagePayload.android.notification = {
              channel_id: 'cloudex_ota_updates_v2',
              sound: 'default',
              default_vibrate_timings: true,
              notification_priority: 'PRIORITY_HIGH',
              visibility: 'PUBLIC',
              tag: 'cloudex_ota_latest',
            };
          } else {
            const title = strData.senderName || strData.title || 'CloudeX';
            const body = strData.body || 'New notification';
            messagePayload.notification = { title, body };
            messagePayload.android.notification = isSilent
              ? {
                  channel_id: 'cloudex_chat_silent_v1',
                  notification_priority: 'PRIORITY_DEFAULT',
                  visibility: 'PUBLIC',
                  ...(strData.threadId ? { tag: strData.threadId } : {}),
                }
              : {
                  channel_id: 'cloudex_chat_messages_v3',
                  sound: 'default',
                  default_vibrate_timings: true,
                  notification_priority: 'PRIORITY_MAX',
                  visibility: 'PUBLIC',
                  ...(strData.threadId ? { tag: strData.threadId } : {}),
                };
          }

          const res = await fetch(fcmUrl, {
            method: 'POST',
            headers: {
              Authorization: `Bearer ${auth.accessToken}`,
              'Content-Type': 'application/json',
            },
            body: JSON.stringify({ message: messagePayload }),
          }).catch(() => null);

          if (res && (res.status === 404 || res.status === 410 || res.status === 400)) {
            const errTxt = await res.text().catch(() => '');
            if (res.status !== 400 || errTxt.includes('UNREGISTERED') || errTxt.includes('not a valid FCM registration token')) {
              this.sql.exec(`DELETE FROM device_tokens WHERE fcm_token = ?`, entry.token);
            }
          }
        })
      );
    } catch (_) {}
  }

  _queryAll(sql, ...params) {
    return this.sql.exec(sql, ...params).toArray();
  }

  _queryOne(sql, ...params) {
    const rows = this.sql.exec(sql, ...params).toArray();
    return rows.length > 0 ? rows[0] : null;
  }

  _isSocketOnline(userId) {
    if (!userId) return false;
    try {
      return this.ctx.getWebSockets(String(userId)).length > 0;
    } catch (_) {
      return false;
    }
  }

  _sendToUser(userId, payload) {
    if (!userId) return;
    const text = JSON.stringify(payload);
    try {
      for (const ws of this.ctx.getWebSockets(String(userId))) {
        try {
          ws.send(text);
        } catch (_) {}
      }
    } catch (_) {}
  }

  _upsertPresence(userId, displayName, username, avatarUrl, markOnline = null) {
    const uid = String(userId || '').trim();
    if (!uid) return;
    const now = Date.now();
    const existing = this._queryOne('SELECT * FROM users_presence WHERE user_id = ?', uid);
    const nextDisplay = (displayName || '').trim() || existing?.display_name || uid;
    const nextUser = (username || '').trim().toLowerCase() || existing?.username || uid.toLowerCase();
    const nextAvatar = (avatarUrl || '').trim() || existing?.avatar_url || '';
    const nextOnline =
      markOnline === null
        ? (this._isSocketOnline(uid) ? 1 : (existing?.online || 0))
        : (markOnline ? 1 : 0);

    this.sql.exec(
      `INSERT INTO users_presence (user_id, display_name, username, avatar_url, online, last_seen)
       VALUES (?, ?, ?, ?, ?, ?)
       ON CONFLICT(user_id) DO UPDATE SET
         display_name = excluded.display_name,
         username = excluded.username,
         avatar_url = excluded.avatar_url,
         online = excluded.online,
         last_seen = excluded.last_seen`,
      uid,
      nextDisplay,
      nextUser,
      nextAvatar,
      nextOnline,
      now
    );
  }

  _getUserSettings(userId) {
    const uid = String(userId || '').trim();
    const row = uid ? this._queryOne('SELECT * FROM user_settings WHERE user_id = ?', uid) : null;
    if (!row) {
      return {
        readReceipts: true,
        showOnline: true,
        defaultVanishSeconds: 0,
        accentTheme: 'cobalt',
        textScale: 'standard',
        reducedMotion: false,
      };
    }
    return {
      readReceipts: row.read_receipts !== 0,
      showOnline: row.show_online !== 0,
      defaultVanishSeconds: Number(row.default_vanish_seconds || 0),
      accentTheme: row.accent_theme || 'cobalt',
      textScale: row.text_scale || 'standard',
      reducedMotion: Boolean(row.reduced_motion),
    };
  }

  _getThreadParticipants(threadId) {
    const tid = String(threadId || '').trim();
    if (!tid) return [];
    if (tid.startsWith('saved__')) {
      const owner = tid.slice(7).trim();
      return owner ? [owner] : [];
    }
    if (tid.startsWith('grp_')) {
      return this._queryAll(
        `SELECT user_id FROM group_members WHERE thread_id = ?`,
        tid
      ).map((r) => r.user_id);
    }
    const tr = this._queryOne(`SELECT user_a, user_b FROM threads WHERE thread_id = ?`, tid);
    if (tr) return [...new Set([tr.user_a, tr.user_b].filter(Boolean))];
    if (tid.includes('__')) {
      return [...new Set(tid.split('__').map((s) => s.trim()).filter(Boolean))];
    }
    return [];
  }

  _sendToThread(threadId, payload, excludeUserId = '') {
    const members = this._getThreadParticipants(threadId);
    for (const memberId of members) {
      if (excludeUserId && memberId === excludeUserId) continue;
      this._sendToUser(memberId, payload);
    }
  }

  _getThreadPrefs(userId, threadId) {
    const row = this._queryOne(
      `SELECT * FROM user_thread_prefs WHERE user_id = ? AND thread_id = ?`,
      userId,
      threadId
    );
    return {
      pinned: Boolean(row?.pinned),
      archived: Boolean(row?.archived),
      muted: Boolean(row?.muted),
      markedUnread: Boolean(row?.marked_unread),
      locked: Boolean(row?.locked),
    };
  }

  _getUserProfile(userId, respectPrivacy = true) {
    const uid = String(userId || '').trim();
    if (uid.startsWith('saved__')) {
      const owner = uid.slice(7).trim();
      return {
        cloudexId: uid,
        username: 'saved',
        displayName: 'Saved Messages',
        avatarUrl: '',
        online: true,
        lastSeen: Date.now(),
        statusNote: 'Personal cloud notes & saved items',
        statusUpdatedAt: Date.now(),
        ownerId: owner,
      };
    }
    const row = this._queryOne('SELECT * FROM users_presence WHERE user_id = ?', uid);
    const settings = respectPrivacy ? this._getUserSettings(uid) : { showOnline: true };
    const allowPresence = settings.showOnline !== false;
    const online = allowPresence ? this._isSocketOnline(uid) : false;
    if (!row) {
      return {
        cloudexId: uid,
        username: uid.toLowerCase(),
        displayName: uid,
        avatarUrl: '',
        online,
        lastSeen: 0,
        statusNote: '',
        statusUpdatedAt: 0,
      };
    }
    const statusUpdatedAt = Number(row.status_updated_at || 0);
    const statusFresh =
      row.status_text &&
      statusUpdatedAt > 0 &&
      Date.now() - statusUpdatedAt <= 24 * 3600 * 1000;
    return {
      cloudexId: row.user_id,
      username: row.username || uid.toLowerCase(),
      displayName: row.display_name || uid,
      avatarUrl: row.avatar_url || '',
      online,
      lastSeen: allowPresence ? (row.last_seen || 0) : 0,
      statusNote: statusFresh ? String(row.status_text) : '',
      statusUpdatedAt: statusFresh ? statusUpdatedAt : 0,
    };
  }

  _broadcastPresenceToFriends(userId, online, lastSeen) {
    const settings = this._getUserSettings(userId);
    const effectiveOnline = settings.showOnline ? Boolean(online) : false;
    const effectiveLastSeen = settings.showOnline ? lastSeen : 0;
    const links = this._queryAll(
      `SELECT user_a, user_b FROM friend_links
       WHERE status = 'accepted' AND (user_a = ? OR user_b = ?)`,
      userId,
      userId
    );
    for (const row of links) {
      const peerId = row.user_a === userId ? row.user_b : row.user_a;
      this._sendToUser(peerId, {
        type: 'presence',
        userId,
        online: effectiveOnline,
        lastSeen: effectiveLastSeen,
      });
    }
  }

  _serializeMessage(row) {
    if (!row) return null;
    const isDeleted = Boolean(row.deleted_for_everyone);
    return {
      id: row.id,
      threadId: row.thread_id,
      senderId: row.sender_id,
      recipientId: row.recipient_id,
      msgType: isDeleted ? 'text' : row.msg_type,
      body: isDeleted ? '' : (row.body || ''),
      media: isDeleted ? null : safeJsonParse(row.media_json, null),
      replyTo: isDeleted ? null : safeJsonParse(row.reply_to_json, null),
      forwardedFrom: isDeleted ? null : (row.forwarded_from || null),
      reactions: isDeleted ? {} : safeJsonParse(row.reactions_json, {}),
      status: row.status || 'sent',
      edited: Boolean(row.edited) && !isDeleted,
      deletedForEveryone: isDeleted,
      pinned: Boolean(row.pinned) && !isDeleted,
      silent: Boolean(row.silent),
      viewOnce: Boolean(row.view_once),
      viewedBy: safeJsonParse(row.viewed_by_json, []),
      expiresAt: row.expires_at ?? null,
      createdAt: row.created_at,
    };
  }

  async _purgeExpiredMessages() {
    const now = Date.now();
    // Periodic lightweight TTL cleanup for stale call rows, old bot updates & expired smart invites
    if (!this._lastAuxPruneAt || now - this._lastAuxPruneAt > 120000) {
      this._lastAuxPruneAt = now;
      try {
        this.sql.exec(`DELETE FROM active_calls WHERE created_at < ?`, now - 2 * 3600 * 1000);
        this.sql.exec(`DELETE FROM bot_updates WHERE created_at < ?`, now - 7 * 86400 * 1000);
        this.sql.exec(
          `DELETE FROM smart_invites WHERE expires_at IS NOT NULL AND expires_at > 0 AND expires_at < ?`,
          now
        );
      } catch (_) {}
    }
    const expired = this._queryAll(
      `SELECT id, thread_id, sender_id, recipient_id, media_json
       FROM messages
       WHERE expires_at IS NOT NULL AND expires_at <= ?`,
      now
    );

    if (expired.length === 0) return [];

    const mediaPaths = [];
    const threadPeers = new Map();
    for (const row of expired) {
      const media = safeJsonParse(row.media_json, null);
      if (media?.mediaPath) mediaPaths.push(media.mediaPath);
      if (!threadPeers.has(row.thread_id)) {
        threadPeers.set(row.thread_id, {
          senderId: row.sender_id,
          recipientId: row.recipient_id,
          ids: [],
        });
      }
      threadPeers.get(row.thread_id).ids.push(row.id);
    }

    this.sql.exec(
      `DELETE FROM messages WHERE expires_at IS NOT NULL AND expires_at <= ?`,
      now
    );

    for (const [threadId, info] of threadPeers.entries()) {
      const event = {
        type: 'messages_expired',
        threadId,
        expiredIds: info.ids,
      };
      if (threadId.startsWith('grp_')) {
        this._sendToThread(threadId, event);
      } else {
        this._sendToUser(info.senderId, event);
        this._sendToUser(info.recipientId, event);
      }
    }

    if (mediaPaths.length > 0) {
      this.ctx.waitUntil(deleteHfMediaPaths(this.env, mediaPaths));
    }
    return expired.map((r) => r.id);
  }

  _formatPushPreview(msgType, bodyText, mediaObj, viewOnce) {
    if (viewOnce) return 'Sent a View Once photo or video';
    const text = String(bodyText || '').trim();
    if (msgType === 'poll') {
      const q = String(mediaObj?.question || text || 'New poll').trim();
      return `Poll: ${q}`;
    }
    if (msgType === 'checklist') {
      const title = String(mediaObj?.title || text || 'Shared checklist').trim();
      return `Checklist: ${title}`;
    }
    if (msgType === 'contactCard') {
      const name = String(mediaObj?.displayName || text || 'CloudeX contact').trim();
      return `Shared contact: ${name}`;
    }
    if (msgType === 'text') {
      if (text.startsWith('[CDX_STICKER]')) return 'Sent a sticker';
      if (text.startsWith('[CDX_LIVE_PHOTO]')) return 'Sent a Live Photo';
      return text || 'New message';
    }
    if (msgType === 'voice') return 'Sent a voice message';
    if (msgType === 'videoNote') return 'Sent a video note';
    if (msgType === 'image') return text ? `Photo: ${text}` : 'Sent a photo';
    if (msgType === 'video') return text ? `Video: ${text}` : 'Sent a video';
    if (msgType === 'location') return 'Shared a location';
    if (msgType === 'file') {
      const fn = String(mediaObj?.fileName || text || 'document').trim();
      return `File: ${fn}`;
    }
    return text || `Sent a ${msgType}`;
  }

  async _deliverDueScheduledMessages() {
    const now = Date.now();
    const dueRows = this._queryAll(
      `SELECT * FROM scheduled_messages WHERE deliver_at <= ? ORDER BY deliver_at ASC LIMIT 40`,
      now
    );
    if (dueRows.length === 0) return 0;

    for (const sched of dueRows) {
      this.sql.exec(`DELETE FROM scheduled_messages WHERE id = ?`, sched.id);
      const isGroup = sched.thread_id.startsWith('grp_');
      const isSaved = sched.thread_id.startsWith('saved__');
      const thread = isGroup
        ? this._queryOne('SELECT * FROM group_chats WHERE thread_id = ?', sched.thread_id)
        : this._queryOne('SELECT * FROM threads WHERE thread_id = ?', sched.thread_id);
      if (!thread && !isSaved) continue;

      let expiresAt = null;
      const vanishSec = Number(thread?.vanish_seconds || 0);
      if (vanishSec > 0 && sched.msg_type !== 'system' && sched.msg_type !== 'callEvent') {
        expiresAt = now + vanishSec * 1000;
      }

      const msgId = `msg_${now}_${Math.random().toString(36).slice(2, 8)}`;
      const initialStatus = isSaved ? 'read' : 'sent';
      this.sql.exec(
        `INSERT INTO messages (
           id, thread_id, sender_id, recipient_id, msg_type, body, media_json,
           reply_to_json, forwarded_from, reactions_json, status, edited,
           deleted_for_everyone, hidden_for_json, pinned, silent, view_once, viewed_by_json,
           expires_at, created_at
         ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, NULL, '{}', ?, 0, 0, '[]', 0, ?, 0, '[]', ?, ?)`,
        msgId,
        sched.thread_id,
        sched.sender_id,
        sched.recipient_id,
        sched.msg_type || 'text',
        sched.body || '',
        sched.media_json || null,
        sched.reply_to_json || null,
        initialStatus,
        sched.silent ? 1 : 0,
        expiresAt,
        now
      );

      if (isGroup) {
        this.sql.exec(`UPDATE group_chats SET updated_at = ? WHERE thread_id = ?`, now, sched.thread_id);
      } else if (thread) {
        this.sql.exec(`UPDATE threads SET updated_at = ? WHERE thread_id = ?`, now, sched.thread_id);
      }

      const saved = this._queryOne('SELECT * FROM messages WHERE id = ?', msgId);
      const serialized = this._serializeMessage(saved);
      this._sendToThread(sched.thread_id, {
        type: 'message_new',
        threadId: sched.thread_id,
        message: serialized,
        scheduledId: sched.id,
      });

      if (!isSaved) {
        let pushRecipients = [];
        if (isGroup) {
          pushRecipients = this._queryAll(
            `SELECT user_id FROM group_members WHERE thread_id = ? AND user_id != ?`,
            sched.thread_id,
            sched.sender_id
          ).map((m) => m.user_id);
        } else if (sched.recipient_id && sched.recipient_id !== sched.sender_id) {
          pushRecipients = [sched.recipient_id];
        }
        if (pushRecipients.length > 0) {
          const mediaObj = safeJsonParse(sched.media_json, null);
          const preview = this._formatPushPreview(sched.msg_type || 'text', sched.body, mediaObj, false);
          this.ctx.waitUntil(
            this._sendFcmDataPush(pushRecipients, {
              type: 'chat_message',
              threadId: sched.thread_id,
              senderId: sched.sender_id,
              senderName: sched.sender_name || 'CloudeX',
              body: preview.slice(0, 180),
              silent: sched.silent ? 'true' : 'false',
            })
          );
        }
      }
    }
    return dueRows.length;
  }

  async _scheduleNextAlarm() {
    const nextExpRow = this._queryOne(
      `SELECT MIN(expires_at) AS min_exp FROM messages WHERE expires_at IS NOT NULL`
    );
    const nextSchedRow = this._queryOne(
      `SELECT MIN(deliver_at) AS min_del FROM scheduled_messages`
    );
    const candidates = [nextExpRow?.min_exp, nextSchedRow?.min_del]
      .map((v) => Number(v))
      .filter((v) => Number.isFinite(v) && v > 0);
    if (candidates.length > 0) {
      const earliest = Math.min(...candidates);
      const target = Math.max(Date.now() + 500, earliest);
      await this.ctx.storage.setAlarm(target);
    }
  }

  async alarm() {
    await this._purgeExpiredMessages();
    await this._deliverDueScheduledMessages();
    await this._scheduleNextAlarm();
  }

  _ensureSavedThread(userId) {
    const uid = String(userId || '').trim();
    const threadId = `saved__${uid}`;
    let thread = this._queryOne('SELECT * FROM threads WHERE thread_id = ?', threadId);
    if (!thread) {
      const now = Date.now();
      this.sql.exec(
        `INSERT INTO threads (thread_id, user_a, user_b, vanish_seconds, updated_at)
         VALUES (?, ?, ?, 0, ?)`,
        threadId,
        uid,
        uid,
        now
      );
      thread = {
        thread_id: threadId,
        user_a: uid,
        user_b: uid,
        vanish_seconds: 0,
        updated_at: now,
      };
    }
    return thread;
  }

  _ensureThread(user1, user2, initialVanishSeconds = 0) {
    const [userA, userB] = canonicalPair(user1, user2);
    const threadId = `${userA}__${userB}`;
    let thread = this._queryOne('SELECT * FROM threads WHERE thread_id = ?', threadId);
    if (!thread) {
      const now = Date.now();
      const vanish = Number(initialVanishSeconds || 0);
      this.sql.exec(
        `INSERT INTO threads (thread_id, user_a, user_b, vanish_seconds, updated_at)
         VALUES (?, ?, ?, ?, ?)`,
        threadId,
        userA,
        userB,
        vanish,
        now
      );
      thread = {
        thread_id: threadId,
        user_a: userA,
        user_b: userB,
        vanish_seconds: vanish,
        updated_at: now,
      };
    }
    return thread;
  }

  _isBlockedBetween(u1, u2) {
    const key = canonicalThreadId(u1, u2);
    const link = this._queryOne('SELECT status FROM friend_links WHERE pair_key = ?', key);
    return link?.status === 'blocked';
  }

  _buildBootstrap(userId) {
    const uid = String(userId).trim();
    const links = this._queryAll(
      `SELECT * FROM friend_links WHERE user_a = ? OR user_b = ? ORDER BY updated_at DESC`,
      uid,
      uid
    );

    const friends = [];
    const incomingRequests = [];
    const outgoingRequests = [];
    const blocked = [];
    const onlineUserIds = [];

    for (const link of links) {
      const peerId = link.user_a === uid ? link.user_b : link.user_a;
      const profile = this._getUserProfile(peerId);
      const base = {
        cloudexId: profile.cloudexId,
        username: profile.username,
        displayName: profile.displayName,
        avatarUrl: profile.avatarUrl,
        online: profile.online,
        lastSeen: profile.lastSeen,
        statusNote: profile.statusNote || '',
        statusUpdatedAt: profile.statusUpdatedAt || 0,
        updatedAt: new Date(link.updated_at).toISOString(),
      };

      if (link.status === 'accepted') {
        if (profile.online) onlineUserIds.push(peerId);
        friends.push({ ...base, status: 'accepted' });
      } else if (link.status === 'pending') {
        if (link.requester_id === uid) {
          outgoingRequests.push({ ...base, status: 'outgoingPending' });
        } else {
          incomingRequests.push({ ...base, status: 'incomingPending' });
        }
      } else if (link.status === 'blocked' && link.requester_id === uid) {
        blocked.push({ ...base, status: 'blocked' });
      }
    }

    const threadRows = this._queryAll(
      `SELECT * FROM threads WHERE user_a = ? OR user_b = ? ORDER BY updated_at DESC`,
      uid,
      uid
    );

    const threads = [];
    for (const tr of threadRows) {
      const isSavedThread = tr.thread_id === `saved__${uid}`;
      const peerId = isSavedThread ? `saved__${uid}` : (tr.user_a === uid ? tr.user_b : tr.user_a);
      const peer = this._getUserProfile(peerId);
      const msgRows = this._queryAll(
        `SELECT * FROM messages WHERE thread_id = ? ORDER BY created_at DESC LIMIT 40`,
        tr.thread_id
      );

      let lastVisible = null;
      let unreadCount = 0;
      for (const m of msgRows) {
        const hiddenFor = safeJsonParse(m.hidden_for_json, []);
        if (hiddenFor.includes(uid)) continue;
        if (!lastVisible) lastVisible = m;
        const viewedBy = safeJsonParse(m.viewed_by_json, []);
        if (
          !isSavedThread &&
          m.recipient_id === uid &&
          m.status !== 'read' &&
          !viewedBy.includes(uid) &&
          !m.deleted_for_everyone
        ) {
          unreadCount += 1;
        }
      }

      const prefs = this._getThreadPrefs(uid, tr.thread_id);
      threads.push({
        threadId: tr.thread_id,
        peer,
        isGroup: false,
        groupName: '',
        avatarColor: '',
        members: [],
        vanishSeconds: tr.vanish_seconds || 0,
        updatedAt: lastVisible ? lastVisible.created_at : tr.updated_at,
        unreadCount,
        pinned: prefs.pinned,
        archived: prefs.archived,
        muted: prefs.muted,
        markedUnread: prefs.markedUnread,
        locked: prefs.locked,
        lastMessage: lastVisible ? this._serializeMessage(lastVisible) : null,
      });
    }

    const groupRows = this._queryAll(
      `SELECT gc.* FROM group_chats gc
       INNER JOIN group_members gm ON gm.thread_id = gc.thread_id
       WHERE gm.user_id = ?
       ORDER BY gc.updated_at DESC`,
      uid
    );

    for (const gr of groupRows) {
      const memberRows = this._queryAll(
        `SELECT * FROM group_members WHERE thread_id = ? ORDER BY joined_at ASC`,
        gr.thread_id
      );
      const members = memberRows.map((m) => {
        const profile = this._getUserProfile(m.user_id);
        return {
          ...profile,
          role: m.role || 'member',
          joinedAt: m.joined_at || 0,
        };
      });

      const msgRows = this._queryAll(
        `SELECT * FROM messages WHERE thread_id = ? ORDER BY created_at DESC LIMIT 40`,
        gr.thread_id
      );
      let lastVisible = null;
      let unreadCount = 0;
      for (const m of msgRows) {
        const hiddenFor = safeJsonParse(m.hidden_for_json, []);
        if (hiddenFor.includes(uid)) continue;
        if (!lastVisible) lastVisible = m;
        const viewedBy = safeJsonParse(m.viewed_by_json, []);
        if (
          m.sender_id !== uid &&
          !viewedBy.includes(uid) &&
          !m.deleted_for_everyone &&
          m.msg_type !== 'system'
        ) {
          unreadCount += 1;
        }
      }

      const prefs = this._getThreadPrefs(uid, gr.thread_id);
      const fallbackPeer = {
        cloudexId: gr.thread_id,
        username: gr.thread_id,
        displayName: gr.name,
        avatarUrl: '',
        online: members.some((m) => m.cloudexId !== uid && m.online),
        lastSeen: gr.updated_at || 0,
      };
      threads.push({
        threadId: gr.thread_id,
        peer: fallbackPeer,
        isGroup: true,
        groupName: gr.name,
        avatarColor: gr.avatar_color || '#0A6CFF',
        members,
        vanishSeconds: gr.vanish_seconds || 0,
        updatedAt: lastVisible ? lastVisible.created_at : gr.updated_at,
        unreadCount,
        pinned: prefs.pinned,
        archived: prefs.archived,
        muted: prefs.muted,
        markedUnread: prefs.markedUnread,
        locked: prefs.locked,
        lastMessage: lastVisible ? this._serializeMessage(lastVisible) : null,
      });
    }

    threads.sort((a, b) => {
      if (a.pinned !== b.pinned) return a.pinned ? -1 : 1;
      return (b.updatedAt || 0) - (a.updatedAt || 0);
    });

    const callLogs = this._queryAll(
      `SELECT * FROM call_logs WHERE caller_id = ? OR callee_id = ? ORDER BY started_at DESC LIMIT 50`,
      uid,
      uid
    ).map((c) => {
      const isOutgoing = c.caller_id === uid;
      const peerId = isOutgoing ? c.callee_id : c.caller_id;
      const peer = this._getUserProfile(peerId);
      return {
        callId: c.call_id,
        callerId: c.caller_id,
        callerName: c.caller_name || peer.displayName,
        calleeId: c.callee_id,
        calleeName: c.callee_name || peer.displayName,
        peer,
        isOutgoing,
        callType: c.call_type,
        status: c.status,
        startedAt: c.started_at,
        endedAt: c.ended_at ?? null,
        durationSec: c.duration_sec || 0,
      };
    });

    const staleCutoff = Date.now() - 60000;
    this.sql.exec(`DELETE FROM active_calls WHERE created_at < ?`, staleCutoff);

    const activeRow = this._queryOne(
      `SELECT * FROM active_calls WHERE callee_id = ? AND status = 'ringing' ORDER BY created_at DESC LIMIT 1`,
      uid
    );
    let activeIncomingCall = null;
    if (activeRow) {
      activeIncomingCall = {
        callId: activeRow.call_id,
        callerId: activeRow.caller_id,
        callerName: activeRow.caller_name,
        calleeId: activeRow.callee_id,
        calleeName: activeRow.callee_name,
        callType: activeRow.call_type,
        offer: safeJsonParse(activeRow.offer_json, null),
        callerIce: safeJsonParse(activeRow.caller_ice_json, []),
        createdAt: activeRow.created_at,
      };
    }

    const settings = this._getUserSettings(uid);
    const activeInvites = this._queryAll(
      `SELECT * FROM smart_invites WHERE creator_id = ? ORDER BY created_at DESC LIMIT 30`,
      uid
    ).map((inv) => ({
      code: inv.code,
      kind: inv.kind,
      targetId: inv.target_id,
      creatorId: inv.creator_id,
      creatorName: inv.creator_name,
      title: inv.title,
      payload: safeJsonParse(inv.payload_json, {}),
      expiresAt: inv.expires_at ?? null,
      usesCount: inv.uses_count || 0,
      createdAt: inv.created_at,
    }));

    const selfProfile = this._getUserProfile(uid, false);
    const starredMessageIds = this._queryAll(
      `SELECT message_id FROM starred_messages WHERE user_id = ? ORDER BY starred_at DESC LIMIT 400`,
      uid
    ).map((r) => r.message_id);
    const scheduledCount =
      this._queryOne(`SELECT COUNT(*) AS cnt FROM scheduled_messages WHERE sender_id = ?`, uid)?.cnt ?? 0;

    return {
      ok: true,
      friends,
      requests: { incoming: incomingRequests, outgoing: outgoingRequests, blocked },
      threads,
      callLogs,
      onlineUserIds,
      activeIncomingCall,
      settings,
      invites: activeInvites,
      selfStatus: {
        statusNote: selfProfile.statusNote || '',
        statusUpdatedAt: selfProfile.statusUpdatedAt || 0,
      },
      starredMessageIds,
      scheduledCount,
    };
  }

  async fetch(request) {
    if (request.method === 'OPTIONS') {
      return new Response(null, { status: 204, headers: CORS_HEADERS });
    }

    const url = new URL(request.url);
    const path = url.pathname;
    this._autoCaptureFcmHeader(request, url.searchParams.get('userId') || '');

    // 0. Globally strongly-consistent ephemeral KV for PC pairing, Google OAuth, Phone OTP & remote PC revoke
    if (path === '/kv/set' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const key = String(body.key || '').trim();
      const ttlMs = Math.max(1000, Math.min(Number(body.ttlMs || 600000), 14 * 24 * 3600 * 1000));
      if (!key) return jsonResponse({ ok: false, error: 'Missing key' }, 400);
      const valStr = typeof body.value === 'string' ? body.value : JSON.stringify(body.value ?? {});
      const expiresAt = Date.now() + ttlMs;
      this.sql.exec(
        'INSERT OR REPLACE INTO pc_ephemeral_kv (key, value, expires_at) VALUES (?, ?, ?)',
        key,
        valStr,
        expiresAt
      );
      return jsonResponse({ ok: true, key, expiresAt });
    }

    if (path === '/kv/get' && request.method === 'GET') {
      const key = (url.searchParams.get('key') || '').trim();
      if (!key) return jsonResponse({ ok: false, error: 'Missing key' }, 400);
      const rows = this.sql.exec(
        'SELECT value, expires_at FROM pc_ephemeral_kv WHERE key = ?',
        key
      ).toArray();
      if (!rows.length) return jsonResponse({ ok: true, found: false });
      const row = rows[0];
      if (Number(row.expires_at) < Date.now()) {
        this.sql.exec('DELETE FROM pc_ephemeral_kv WHERE key = ?', key);
        return jsonResponse({ ok: true, found: false, expired: true });
      }
      let parsed = row.value;
      try { parsed = JSON.parse(row.value); } catch (_) {}
      return jsonResponse({ ok: true, found: true, value: parsed });
    }

    if (path === '/kv/delete' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const key = String(body.key || '').trim();
      if (key) {
        this.sql.exec('DELETE FROM pc_ephemeral_kv WHERE key = ?', key);
      }
      return jsonResponse({ ok: true });
    }

    // 1. Hibernation WebSocket upgrade
    if (path === '/ws' && request.method === 'GET') {
      if ((request.headers.get('Upgrade') || '').toLowerCase() !== 'websocket') {
        return jsonResponse({ ok: false, error: 'Expected WebSocket upgrade' }, 426);
      }
      const userId = (url.searchParams.get('userId') || '').trim();
      const displayName = (url.searchParams.get('displayName') || '').trim();
      const username = (url.searchParams.get('username') || '').trim();
      if (!userId) {
        return jsonResponse({ ok: false, error: 'Missing userId' }, 400);
      }

      const pair = new WebSocketPair();
      const [client, server] = Object.values(pair);
      this.ctx.acceptWebSocket(server, [userId]);
      server.serializeAttachment({ userId, displayName, username, connectedAt: Date.now() });
      this._upsertPresence(userId, displayName, username, '', true);
      this._broadcastPresenceToFriends(userId, true, Date.now());

      return new Response(null, { status: 101, webSocket: client });
    }

    await this._purgeExpiredMessages();
    await this._deliverDueScheduledMessages();

    if (path === '/broadcast-ota' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const version = String(body.version || '').trim();
      const versionCode = String(body.versionCode || '').trim();
      const title = String(body.title || `CloudeX Update v${version} Available`).trim();
      const notifBody = String(body.body || `CloudeX v${version} is ready. Tap to install.`).trim();
      const releaseNotes = String(body.releaseNotes || '').trim();
      const userIds = this._queryAll(
        `SELECT DISTINCT user_id FROM device_tokens WHERE platform != 'web'`
      ).map((r) => r.user_id);
      if (userIds.length > 0) {
        this.ctx.waitUntil(
          this._sendFcmDataPush(userIds, {
            type: 'ota_update',
            open_ota_update: 'true',
            version,
            versionCode,
            title,
            body: notifBody,
            releaseNotes,
          })
        );
      }
      return jsonResponse({ ok: true, notifiedUsers: userIds.length });
    }

    if (path === '/test-push' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const userId = String(
        body.userId ||
          request.headers.get('X-Verified-CloudeX-Id') ||
          request.headers.get('X-CloudeX-Id') ||
          ''
      ).trim();
      const fcmToken = String(body.fcmToken || request.headers.get('X-FCM-Token') || '').trim();
      const delayMs = Math.min(8000, Math.max(0, Number(body.delayMs ?? 5000)));
      if (!userId) {
        return jsonResponse({ ok: false, error: 'Sign in required to test push notifications.' }, 400);
      }
      if (fcmToken) {
        this._bindFcmTokenToUser(userId, fcmToken, 'android');
      }
      const tokenRow = this._queryOne(
        `SELECT fcm_token FROM device_tokens WHERE user_id = ? AND platform != 'web' ORDER BY updated_at DESC LIMIT 1`,
        userId
      );
      if (!tokenRow?.fcm_token) {
        return jsonResponse(
          { ok: false, error: 'No Android FCM push token registered on this device yet.' },
          404
        );
      }
      this._ensureSavedThread(userId);
      this.ctx.waitUntil(
        (async () => {
          if (delayMs > 0) {
            await new Promise((resolve) => setTimeout(resolve, delayMs));
          }
          await this._sendFcmDataPush([userId], {
            type: 'test_push',
            threadId: `saved__${userId}`,
            senderId: userId,
            senderName: 'CloudeX Push Verified',
            body: 'Closed-app push notification delivered immediately via High-Priority FCM.',
          });
        })()
      );
      return jsonResponse({ ok: true, delayMs });
    }

    if (path === '/status/update' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const userId = String(body.userId || '').trim();
      if (!userId) return jsonResponse({ ok: false, error: 'Missing userId' }, 400);
      const statusText = String(body.statusNote ?? body.statusText ?? '')
        .replace(/\s+/g, ' ')
        .trim()
        .slice(0, 60);
      const now = Date.now();
      this._upsertPresence(userId, body.displayName || '', body.username || '');
      this.sql.exec(
        `UPDATE users_presence SET status_text = ?, status_updated_at = ? WHERE user_id = ?`,
        statusText,
        statusText ? now : 0,
        userId
      );
      const links = this._queryAll(
        `SELECT user_a, user_b FROM friend_links WHERE status = 'accepted' AND (user_a = ? OR user_b = ?)`,
        userId,
        userId
      );
      for (const link of links) {
        const peerId = link.user_a === userId ? link.user_b : link.user_a;
        this._sendToUser(peerId, {
          type: 'status_updated',
          userId,
          statusNote: statusText,
          statusUpdatedAt: statusText ? now : 0,
        });
      }
      return jsonResponse({
        ok: true,
        statusNote: statusText,
        statusUpdatedAt: statusText ? now : 0,
      });
    }

    // 2. Bootstrap state
    if (path === '/bootstrap' && request.method === 'GET') {
      const userId = (url.searchParams.get('userId') || '').trim();
      if (!userId) return jsonResponse({ ok: false, error: 'Missing userId' }, 400);
      const displayName = (url.searchParams.get('displayName') || '').trim();
      const username = (url.searchParams.get('username') || '').trim();
      this._upsertPresence(userId, displayName, username, '');
      return jsonResponse(this._buildBootstrap(userId));
    }

    // 2.5 Health & directory upsert (million-user O(log N) SQLite directory)
    if (path === '/health' && request.method === 'GET') {
      const usersCount = this._queryOne(`SELECT COUNT(*) AS cnt FROM users_presence`)?.cnt ?? 0;
      const threadsCount = this._queryOne(`SELECT COUNT(*) AS cnt FROM threads`)?.cnt ?? 0;
      const groupsCount = this._queryOne(`SELECT COUNT(*) AS cnt FROM group_chats`)?.cnt ?? 0;
      const messagesCount = this._queryOne(`SELECT COUNT(*) AS cnt FROM messages`)?.cnt ?? 0;
      let activeSockets = 0;
      try {
        activeSockets = this.ctx.getWebSockets().length;
      } catch (_) {}
      return jsonResponse({
        ok: true,
        indexedUsers: usersCount,
        threads: threadsCount,
        groups: groupsCount,
        messages: messagesCount,
        activeWebSockets: activeSockets,
      });
    }

    if (path === '/users/upsert' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const batch = Array.isArray(body.users) ? body.users : [body];
      let upserted = 0;
      for (const item of batch) {
        const uid = String(item?.userId || item?.cloudexId || '').trim();
        if (!uid) continue;
        this._upsertPresence(
          uid,
          String(item.displayName || '').trim(),
          String(item.username || '').trim().toLowerCase(),
          String(item.avatarUrl || '').trim(),
          null
        );
        upserted += 1;
      }
      return jsonResponse({ ok: true, upserted });
    }

    if (path === '/users/delete' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const uid = String(body.userId || body.cloudexId || '').trim();
      if (!uid) return jsonResponse({ ok: false, error: 'Missing userId' }, 400);
      try {
        this.sql.exec(`DELETE FROM users_presence WHERE user_id = ?`, uid);
        this.sql.exec(`DELETE FROM device_tokens WHERE user_id = ?`, uid);
        this.sql.exec(`DELETE FROM user_settings WHERE user_id = ?`, uid);
        this.sql.exec(`DELETE FROM user_thread_prefs WHERE user_id = ?`, uid);
        this.sql.exec(`DELETE FROM group_members WHERE user_id = ?`, uid);
        this.sql.exec(
          `DELETE FROM friend_links WHERE user_a = ? OR user_b = ?`,
          uid,
          uid
        );
      } catch (_) {}
      return jsonResponse({ ok: true, deletedUserId: uid });
    }

    // 3. Search users in DO SQLite (prefix-ranked O(log N) directory search)
    if (path === '/users/search' && request.method === 'GET') {
      const q = (url.searchParams.get('q') || '').trim().toLowerCase();
      const callerId = (url.searchParams.get('userId') || '').trim();
      if (!q) return jsonResponse({ ok: true, results: [] });
      const prefix = `${q}%`;
      const like = `%${q}%`;
      const rows = this._queryAll(
        `SELECT *,
           CASE
             WHEN LOWER(user_id) = ? OR LOWER(username) = ? THEN 0
             WHEN LOWER(username) LIKE ? OR LOWER(user_id) LIKE ? THEN 1
             WHEN LOWER(display_name) LIKE ? THEN 2
             ELSE 3
           END AS match_rank
         FROM users_presence
         WHERE user_id != ?
           AND (LOWER(user_id) LIKE ? OR LOWER(username) LIKE ? OR LOWER(display_name) LIKE ?)
         ORDER BY match_rank ASC, online DESC, last_seen DESC
         LIMIT 50`,
        q,
        q,
        prefix,
        prefix,
        prefix,
        callerId,
        like,
        like,
        like
      );
      return jsonResponse({
        ok: true,
        results: rows.map((r) => ({
          cloudexId: r.user_id,
          username: r.username,
          displayName: r.display_name,
          avatarUrl: r.avatar_url || '',
          online: this._isSocketOnline(r.user_id),
          lastSeen: r.last_seen || 0,
        })),
      });
    }

    // 4. Friend actions
    if (path === '/friends/action' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const userId = String(body.userId || '').trim();
      const targetId = String(body.targetId || '').trim();
      const action = String(body.action || '').trim();
      if (!userId || !targetId || !action) {
        return jsonResponse({ ok: false, error: 'Missing userId, targetId, or action' }, 400);
      }

      this._upsertPresence(userId, body.callerDisplayName, body.callerUsername, '');
      if (body.targetDisplayName || body.targetUsername) {
        this._upsertPresence(targetId, body.targetDisplayName, body.targetUsername, '');
      } else {
        this._upsertPresence(targetId, '', '', '');
      }

      const [userA, userB] = canonicalPair(userId, targetId);
      const pairKey = `${userA}__${userB}`;
      const now = Date.now();
      const existing = this._queryOne('SELECT * FROM friend_links WHERE pair_key = ?', pairKey);

      if (action === 'request') {
        if (existing?.status === 'blocked') {
          return jsonResponse({ ok: false, error: 'Cannot add blocked user' }, 403);
        }
        this.sql.exec(
          `INSERT INTO friend_links (pair_key, user_a, user_b, requester_id, status, updated_at)
           VALUES (?, ?, ?, ?, 'pending', ?)
           ON CONFLICT(pair_key) DO UPDATE SET
             requester_id = CASE WHEN status = 'accepted' THEN requester_id ELSE excluded.requester_id END,
             status = CASE WHEN status = 'accepted' THEN 'accepted' ELSE 'pending' END,
             updated_at = excluded.updated_at`,
          pairKey,
          userA,
          userB,
          userId,
          now
        );
      } else if (action === 'accept') {
        this.sql.exec(
          `INSERT INTO friend_links (pair_key, user_a, user_b, requester_id, status, updated_at)
           VALUES (?, ?, ?, ?, 'accepted', ?)
           ON CONFLICT(pair_key) DO UPDATE SET
             status = 'accepted',
             updated_at = excluded.updated_at`,
          pairKey,
          userA,
          userB,
          targetId,
          now
        );
        this._ensureThread(userId, targetId);
      } else if (action === 'decline' || action === 'cancel' || action === 'remove' || action === 'unblock') {
        this.sql.exec(`DELETE FROM friend_links WHERE pair_key = ?`, pairKey);
      } else if (action === 'block') {
        this.sql.exec(
          `INSERT INTO friend_links (pair_key, user_a, user_b, requester_id, status, updated_at)
           VALUES (?, ?, ?, ?, 'blocked', ?)
           ON CONFLICT(pair_key) DO UPDATE SET
             requester_id = excluded.requester_id,
             status = 'blocked',
             updated_at = excluded.updated_at`,
          pairKey,
          userA,
          userB,
          userId,
          now
        );
      }

      this._sendToUser(userId, { type: 'friends_updated', peerId: targetId, action });
      this._sendToUser(targetId, { type: 'friends_updated', peerId: userId, action });
      if (action === 'request' && existing?.status !== 'accepted') {
        const actorProf = this._getUserProfile(userId, false);
        this.ctx.waitUntil(
          this._sendFcmDataPush([targetId], {
            type: 'friend_request',
            senderId: userId,
            senderName: actorProf.displayName || 'CloudeX Friend Request',
            body: `${actorProf.displayName || userId} sent you a friend request on CloudeX Chat.`,
          })
        );
      } else if (action === 'accept') {
        const actorProf = this._getUserProfile(userId, false);
        const acceptedThread = this._ensureThread(userId, targetId);
        this.ctx.waitUntil(
          this._sendFcmDataPush([targetId], {
            type: 'friend_accepted',
            threadId: acceptedThread.thread_id,
            senderId: userId,
            senderName: actorProf.displayName || 'CloudeX Chat',
            body: `${actorProf.displayName || userId} accepted your friend request. Tap to chat.`,
          })
        );
      }
      return jsonResponse({ ok: true, bootstrap: this._buildBootstrap(userId) });
    }

    // 5. Fetch thread messages
    if (path === '/threads/messages' && request.method === 'GET') {
      const threadId = (url.searchParams.get('threadId') || '').trim();
      const userId = (url.searchParams.get('userId') || '').trim();
      const limit = Math.min(200, Math.max(10, Number(url.searchParams.get('limit') || 120)));
      if (!threadId || !userId) {
        return jsonResponse({ ok: false, error: 'Missing threadId or userId' }, 400);
      }

      if (threadId === `saved__${userId}`) {
        this._ensureSavedThread(userId);
      }
      const isGroup = threadId.startsWith('grp_');
      const thread = isGroup
        ? this._queryOne('SELECT * FROM group_chats WHERE thread_id = ?', threadId)
        : this._queryOne('SELECT * FROM threads WHERE thread_id = ?', threadId);
      const rows = this._queryAll(
        `SELECT * FROM (
           SELECT * FROM messages WHERE thread_id = ? ORDER BY created_at DESC LIMIT ?
         ) sub ORDER BY created_at ASC`,
        threadId,
        limit
      );

      const messages = [];
      for (const row of rows) {
        const hiddenFor = safeJsonParse(row.hidden_for_json, []);
        if (hiddenFor.includes(userId)) continue;
        messages.push(this._serializeMessage(row));
      }
      const starredMessageIds = this._queryAll(
        `SELECT message_id FROM starred_messages WHERE user_id = ? AND thread_id = ?`,
        userId,
        threadId
      ).map((r) => r.message_id);

      return jsonResponse({
        ok: true,
        threadId,
        isGroup,
        vanishSeconds: thread?.vanish_seconds ?? 0,
        starredMessageIds,
        messages,
      });
    }

    // 6. Send message
    if (path === '/messages/send' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const senderId = String(body.senderId || '').trim();
      const requestedThreadId = String(body.threadId || '').trim();
      const recipientId = String(body.recipientId || '').trim();
      if (!senderId || (!recipientId && !requestedThreadId)) {
        return jsonResponse({ ok: false, error: 'Missing senderId or recipientId' }, 400);
      }

      const isSaved =
        requestedThreadId === `saved__${senderId}` ||
        recipientId === `saved__${senderId}` ||
        recipientId === senderId;
      const isGroup =
        !isSaved && (requestedThreadId.startsWith('grp_') || recipientId.startsWith('grp_'));
      const groupId = requestedThreadId.startsWith('grp_') ? requestedThreadId : recipientId;
      let thread;
      let targetRecipientId = recipientId;

      if (isSaved) {
        thread = this._ensureSavedThread(senderId);
        targetRecipientId = senderId;
      } else if (isGroup) {
        thread = this._queryOne('SELECT * FROM group_chats WHERE thread_id = ?', groupId);
        if (!thread) {
          return jsonResponse({ ok: false, error: 'Group thread not found' }, 404);
        }
        const member = this._queryOne(
          'SELECT * FROM group_members WHERE thread_id = ? AND user_id = ?',
          groupId,
          senderId
        );
        if (!member) {
          return jsonResponse({ ok: false, error: 'Not a member of this group' }, 403);
        }
        targetRecipientId = groupId;
      } else {
        if (this._isBlockedBetween(senderId, recipientId)) {
          return jsonResponse({ ok: false, error: 'Messaging blocked between users' }, 403);
        }
        const senderSettings = this._getUserSettings(senderId);
        thread = this._ensureThread(senderId, recipientId, senderSettings.defaultVanishSeconds);
      }

      this._upsertPresence(senderId, body.senderName, body.senderUsername, '');
      const now = Date.now();
      const msgId = String(body.id || body.clientMessageId || `msg_${now}_${Math.random().toString(36).slice(2, 8)}`);
      const existingMsg = this._queryOne('SELECT * FROM messages WHERE id = ?', msgId);
      if (existingMsg) {
        return jsonResponse({
          ok: true,
          deduplicated: true,
          message: this._serializeMessage(existingMsg),
        });
      }
      const msgType = String(body.msgType || 'text');
      const viewOnce = body.viewOnce ? 1 : 0;
      const silent = body.silent ? 1 : 0;
      const initialStatus = isSaved ? 'read' : 'sent';

      let expiresAt = null;
      if (!isSaved && thread.vanish_seconds > 0 && msgType !== 'system' && msgType !== 'callEvent') {
        expiresAt = now + Number(thread.vanish_seconds) * 1000;
      }

      this.sql.exec(
        `INSERT INTO messages (
           id, thread_id, sender_id, recipient_id, msg_type, body, media_json,
           reply_to_json, forwarded_from, reactions_json, status, edited,
           deleted_for_everyone, hidden_for_json, pinned, silent, view_once, viewed_by_json,
           expires_at, created_at
         ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, '{}', ?, 0, 0, '[]', 0, ?, ?, '[]', ?, ?)`,
        msgId,
        thread.thread_id,
        senderId,
        targetRecipientId,
        msgType,
        String(body.body || ''),
        body.media ? JSON.stringify(body.media) : null,
        body.replyTo ? JSON.stringify(body.replyTo) : null,
        body.forwardedFrom ? String(body.forwardedFrom) : null,
        initialStatus,
        silent,
        viewOnce,
        expiresAt,
        now
      );

      if (isGroup) {
        this.sql.exec(`UPDATE group_chats SET updated_at = ? WHERE thread_id = ?`, now, thread.thread_id);
      } else {
        this.sql.exec(`UPDATE threads SET updated_at = ? WHERE thread_id = ?`, now, thread.thread_id);
      }

      const saved = this._queryOne('SELECT * FROM messages WHERE id = ?', msgId);
      const serialized = this._serializeMessage(saved);
      if (expiresAt) {
        await this._scheduleNextAlarm();
      }

      const event = {
        type: 'message_new',
        threadId: thread.thread_id,
        message: serialized,
      };
      this._sendToThread(thread.thread_id, event);

      // Fire immediate high-priority FCM push so closed apps wake up in < 1 second
      let pushRecipients = [];
      if (isGroup) {
        const members = this._queryAll(
          `SELECT user_id FROM group_members WHERE thread_id = ? AND user_id != ?`,
          thread.thread_id,
          senderId
        );
        pushRecipients = members.map((m) => m.user_id);
      } else if (!isSaved && targetRecipientId && targetRecipientId !== senderId) {
        pushRecipients = [targetRecipientId];
      }
      if (pushRecipients.length > 0 && msgType !== 'system') {
        const senderProf = this._getUserProfile(senderId, false);
        const senderDisplay = String(body.senderName || senderProf.displayName || 'CloudeX');
        const pushTitle = isGroup ? `${senderDisplay} · ${thread.name}` : senderDisplay;
        const bodyPreview = this._formatPushPreview(
          msgType,
          body.body,
          body.media,
          Boolean(body.viewOnce)
        );
        this.ctx.waitUntil(
          this._sendFcmDataPush(pushRecipients, {
            type: 'chat_message',
            threadId: thread.thread_id,
            senderId,
            senderName: pushTitle,
            senderAvatarUrl: String(senderProf.avatarUrl || ''),
            body: bodyPreview.slice(0, 180),
            silent: silent ? 'true' : 'false',
          })
        );
      }
      // If recipient is a registered production Bot, record update & dispatch command/webhook reply
      if (!isGroup && targetRecipientId && targetRecipientId.startsWith('BOT-')) {
        this.ctx.waitUntil(
          this._handleIncomingBotMessage(
            targetRecipientId,
            thread.thread_id,
            senderId,
            String(body.body || ''),
            msgId
          )
        );
      }
      return jsonResponse({ ok: true, message: serialized });
    }

    if (path === '/device-token/status' && request.method === 'GET') {
      const userId = String(url.searchParams.get('userId') || '').trim();
      const total = this._queryOne(`SELECT COUNT(*) AS cnt FROM device_tokens`)?.cnt ?? 0;
      const userCount = userId
        ? (this._queryOne(`SELECT COUNT(*) AS cnt FROM device_tokens WHERE user_id = ? AND platform != 'web'`, userId)?.cnt ?? 0)
        : 0;
      return jsonResponse({
        ok: true,
        fcmConfigured: Boolean(String(this.env.FIREBASE_SERVICE_ACCOUNT_JSON || '').trim()),
        totalTokens: total,
        userAndroidTokens: userCount,
      });
    }

    if (path === '/device-token' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const userId = String(body.userId || '').trim();
      const fcmToken = String(body.fcmToken || '').trim();
      const platform = String(body.platform || 'android').trim();
      if (!userId || !fcmToken) {
        return jsonResponse({ ok: false, error: 'userId and fcmToken required' }, 400);
      }
      this._bindFcmTokenToUser(userId, fcmToken, platform);
      return jsonResponse({ ok: true });
    }

    // 7. Edit message
    if (path === '/messages/edit' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const messageId = String(body.messageId || '').trim();
      const userId = String(body.userId || '').trim();
      const newText = String(body.body || '').trim();
      const row = this._queryOne('SELECT * FROM messages WHERE id = ?', messageId);
      if (!row || row.sender_id !== userId || row.deleted_for_everyone) {
        return jsonResponse({ ok: false, error: 'Cannot edit message' }, 403);
      }

      this.sql.exec(`UPDATE messages SET body = ?, edited = 1 WHERE id = ?`, newText, messageId);
      const updated = this._serializeMessage(
        this._queryOne('SELECT * FROM messages WHERE id = ?', messageId)
      );
      const event = { type: 'message_updated', threadId: row.thread_id, message: updated };
      this._sendToThread(row.thread_id, event);
      return jsonResponse({ ok: true, message: updated });
    }

    // 8. Toggle reaction
    if (path === '/messages/react' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const messageId = String(body.messageId || '').trim();
      const userId = String(body.userId || '').trim();
      const emoji = String(body.emoji || '').trim();
      const row = this._queryOne('SELECT * FROM messages WHERE id = ?', messageId);
      if (!row || !userId || !emoji || row.deleted_for_everyone) {
        return jsonResponse({ ok: false, error: 'Message not found' }, 404);
      }

      const reactions = safeJsonParse(row.reactions_json, {});
      const list = Array.isArray(reactions[emoji]) ? [...reactions[emoji]] : [];
      const existingIdx = list.indexOf(userId);
      const addedReaction = existingIdx === -1;
      if (!addedReaction) {
        list.splice(existingIdx, 1);
      } else {
        list.push(userId);
      }
      if (list.length === 0) {
        delete reactions[emoji];
      } else {
        reactions[emoji] = list;
      }

      this.sql.exec(
        `UPDATE messages SET reactions_json = ? WHERE id = ?`,
        JSON.stringify(reactions),
        messageId
      );
      const updated = this._serializeMessage(
        this._queryOne('SELECT * FROM messages WHERE id = ?', messageId)
      );
      const event = { type: 'message_updated', threadId: row.thread_id, message: updated };
      this._sendToThread(row.thread_id, event);
      if (addedReaction && row.sender_id && row.sender_id !== userId) {
        const actorProf = this._getUserProfile(userId, false);
        const snippet = String(row.body || row.msg_type || 'your message').slice(0, 80);
        this.ctx.waitUntil(
          this._sendFcmDataPush([row.sender_id], {
            type: 'chat_reaction',
            threadId: row.thread_id,
            senderId: userId,
            senderName: actorProf.displayName || 'CloudeX',
            body: `Reacted ${emoji} to "${snippet}"`,
          })
        );
      }
      return jsonResponse({ ok: true, message: updated });
    }

    // 8b. Interactive Live Poll Voting
    if (path === '/messages/poll-vote' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const messageId = String(body.messageId || '').trim();
      const userId = String(body.userId || '').trim();
      const rawOptionIds = Array.isArray(body.optionIds)
        ? body.optionIds
        : body.optionId
          ? [body.optionId]
          : [];
      const selectedIds = new Set(rawOptionIds.map((x) => String(x || '').trim()).filter(Boolean));
      const row = this._queryOne('SELECT * FROM messages WHERE id = ?', messageId);
      if (!row || !userId || row.deleted_for_everyone || row.msg_type !== 'poll') {
        return jsonResponse({ ok: false, error: 'Poll message not found' }, 404);
      }
      const poll = safeJsonParse(row.media_json, null);
      if (!poll || !Array.isArray(poll.options)) {
        return jsonResponse({ ok: false, error: 'Malformed poll payload' }, 400);
      }
      if (poll.closed) {
        return jsonResponse({ ok: false, error: 'Poll is closed' }, 409);
      }
      const allowMultiple = Boolean(poll.allowMultiple);
      let chosenAssigned = false;
      const nextOptions = poll.options.map((opt) => {
        const optId = String(opt.id || '').trim();
        const prevVoters = Array.isArray(opt.voterIds)
          ? opt.voterIds.map((v) => String(v || '').trim()).filter(Boolean)
          : [];
        const withoutMe = prevVoters.filter((v) => v !== userId);
        let includeMe = selectedIds.has(optId);
        if (!allowMultiple && includeMe) {
          if (chosenAssigned) {
            includeMe = false;
          } else {
            chosenAssigned = true;
          }
        }
        return {
          ...opt,
          id: optId,
          voterIds: includeMe ? [...withoutMe, userId] : withoutMe,
        };
      });
      const nextPoll = { ...poll, options: nextOptions };
      this.sql.exec(
        `UPDATE messages SET media_json = ? WHERE id = ?`,
        JSON.stringify(nextPoll),
        messageId
      );
      const updated = this._serializeMessage(
        this._queryOne('SELECT * FROM messages WHERE id = ?', messageId)
      );
      this._sendToThread(row.thread_id, {
        type: 'message_updated',
        threadId: row.thread_id,
        message: updated,
      });
      return jsonResponse({ ok: true, message: updated });
    }

    // 8c. Interactive Collaborative Checklist Toggle
    if (path === '/messages/checklist-toggle' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const messageId = String(body.messageId || '').trim();
      const userId = String(body.userId || '').trim();
      const userName = String(body.userName || userId).trim();
      const itemId = String(body.itemId || '').trim();
      const row = this._queryOne('SELECT * FROM messages WHERE id = ?', messageId);
      if (!row || !userId || !itemId || row.deleted_for_everyone || row.msg_type !== 'checklist') {
        return jsonResponse({ ok: false, error: 'Checklist message not found' }, 404);
      }
      const checklist = safeJsonParse(row.media_json, null);
      if (!checklist || !Array.isArray(checklist.items)) {
        return jsonResponse({ ok: false, error: 'Malformed checklist payload' }, 400);
      }
      const now = Date.now();
      const nextItems = checklist.items.map((item) => {
        if (String(item.id || '') !== itemId) return item;
        const nextDone = body.done !== undefined ? Boolean(body.done) : !Boolean(item.done);
        return {
          ...item,
          done: nextDone,
          checkedBy: nextDone ? userName : '',
          checkedAt: nextDone ? now : 0,
        };
      });
      const nextChecklist = { ...checklist, items: nextItems };
      this.sql.exec(
        `UPDATE messages SET media_json = ? WHERE id = ?`,
        JSON.stringify(nextChecklist),
        messageId
      );
      const updated = this._serializeMessage(
        this._queryOne('SELECT * FROM messages WHERE id = ?', messageId)
      );
      this._sendToThread(row.thread_id, {
        type: 'message_updated',
        threadId: row.thread_id,
        message: updated,
      });
      return jsonResponse({ ok: true, message: updated });
    }

    // 8d. Star / Unstar Important Messages (per-user private bookmark)
    if (path === '/messages/star' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const userId = String(body.userId || '').trim();
      const messageId = String(body.messageId || '').trim();
      if (!userId || !messageId) {
        return jsonResponse({ ok: false, error: 'Missing userId or messageId' }, 400);
      }
      const row = this._queryOne('SELECT id, thread_id FROM messages WHERE id = ?', messageId);
      if (!row) return jsonResponse({ ok: false, error: 'Message not found' }, 404);
      const existing = this._queryOne(
        'SELECT * FROM starred_messages WHERE user_id = ? AND message_id = ?',
        userId,
        messageId
      );
      const shouldStar = body.starred !== undefined ? Boolean(body.starred) : !existing;
      if (shouldStar) {
        this.sql.exec(
          `INSERT INTO starred_messages (user_id, message_id, thread_id, starred_at)
           VALUES (?, ?, ?, ?)
           ON CONFLICT(user_id, message_id) DO UPDATE SET starred_at = excluded.starred_at`,
          userId,
          messageId,
          row.thread_id,
          Date.now()
        );
      } else {
        this.sql.exec(
          `DELETE FROM starred_messages WHERE user_id = ? AND message_id = ?`,
          userId,
          messageId
        );
      }
      return jsonResponse({ ok: true, messageId, threadId: row.thread_id, starred: shouldStar });
    }

    if (path === '/messages/starred' && request.method === 'GET') {
      const userId = (url.searchParams.get('userId') || '').trim();
      if (!userId) return jsonResponse({ ok: false, error: 'Missing userId' }, 400);
      const rows = this._queryAll(
        `SELECT s.starred_at, m.*
         FROM starred_messages s
         INNER JOIN messages m ON m.id = s.message_id
         WHERE s.user_id = ? AND m.deleted_for_everyone = 0
         ORDER BY s.starred_at DESC
         LIMIT 120`,
        userId
      );
      const items = rows.map((r) => {
        const sender = this._getUserProfile(r.sender_id, false);
        return {
          starredAt: r.starred_at,
          threadId: r.thread_id,
          senderName: sender.displayName,
          message: this._serializeMessage(r),
        };
      });
      return jsonResponse({ ok: true, items });
    }

    // 8e. Scheduled Messages Queue (delivered automatically via Durable Object alarm)
    if (path === '/messages/schedule' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const senderId = String(body.senderId || '').trim();
      const requestedThreadId = String(body.threadId || '').trim();
      const recipientId = String(body.recipientId || '').trim();
      const deliverAt = Number(body.deliverAt || 0);
      if (!senderId || (!recipientId && !requestedThreadId) || !Number.isFinite(deliverAt)) {
        return jsonResponse({ ok: false, error: 'Missing senderId, recipientId, or deliverAt' }, 400);
      }
      const now = Date.now();
      if (deliverAt < now + 5000) {
        return jsonResponse({ ok: false, error: 'Scheduled time must be at least 5 seconds in the future' }, 400);
      }

      const isSaved =
        requestedThreadId === `saved__${senderId}` ||
        recipientId === `saved__${senderId}` ||
        recipientId === senderId;
      const isGroup =
        !isSaved && (requestedThreadId.startsWith('grp_') || recipientId.startsWith('grp_'));
      const groupId = requestedThreadId.startsWith('grp_') ? requestedThreadId : recipientId;
      let threadId;
      let targetRecipientId = recipientId;

      if (isSaved) {
        threadId = this._ensureSavedThread(senderId).thread_id;
        targetRecipientId = senderId;
      } else if (isGroup) {
        const grp = this._queryOne('SELECT * FROM group_chats WHERE thread_id = ?', groupId);
        if (!grp) return jsonResponse({ ok: false, error: 'Group thread not found' }, 404);
        threadId = grp.thread_id;
        targetRecipientId = groupId;
      } else {
        const senderSettings = this._getUserSettings(senderId);
        threadId = this._ensureThread(senderId, recipientId, senderSettings.defaultVanishSeconds).thread_id;
      }

      const schedId = `sched_${now}_${Math.random().toString(36).slice(2, 8)}`;
      const senderProf = this._getUserProfile(senderId, false);
      const senderName = String(body.senderName || senderProf.displayName || senderId).trim();
      this.sql.exec(
        `INSERT INTO scheduled_messages (
           id, thread_id, sender_id, recipient_id, sender_name,
           msg_type, body, media_json, reply_to_json, silent, deliver_at, created_at
         ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
        schedId,
        threadId,
        senderId,
        targetRecipientId,
        senderName,
        String(body.msgType || 'text'),
        String(body.body || ''),
        body.media ? JSON.stringify(body.media) : null,
        body.replyTo ? JSON.stringify(body.replyTo) : null,
        body.silent ? 1 : 0,
        deliverAt,
        now
      );
      await this._scheduleNextAlarm();
      return jsonResponse({
        ok: true,
        scheduled: {
          id: schedId,
          threadId,
          senderId,
          recipientId: targetRecipientId,
          msgType: String(body.msgType || 'text'),
          body: String(body.body || ''),
          silent: Boolean(body.silent),
          deliverAt,
          createdAt: now,
        },
      });
    }

    if (path === '/messages/scheduled' && request.method === 'GET') {
      const userId = (url.searchParams.get('userId') || '').trim();
      const threadId = (url.searchParams.get('threadId') || '').trim();
      if (!userId) return jsonResponse({ ok: false, error: 'Missing userId' }, 400);
      const rows = threadId
        ? this._queryAll(
            `SELECT * FROM scheduled_messages WHERE sender_id = ? AND thread_id = ? ORDER BY deliver_at ASC`,
            userId,
            threadId
          )
        : this._queryAll(
            `SELECT * FROM scheduled_messages WHERE sender_id = ? ORDER BY deliver_at ASC`,
            userId
          );
      return jsonResponse({
        ok: true,
        scheduled: rows.map((r) => ({
          id: r.id,
          threadId: r.thread_id,
          senderId: r.sender_id,
          recipientId: r.recipient_id,
          msgType: r.msg_type,
          body: r.body,
          silent: Boolean(r.silent),
          deliverAt: r.deliver_at,
          createdAt: r.created_at,
        })),
      });
    }

    if (path === '/messages/scheduled/cancel' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const userId = String(body.userId || '').trim();
      const scheduledId = String(body.scheduledId || body.id || '').trim();
      if (!userId || !scheduledId) {
        return jsonResponse({ ok: false, error: 'Missing userId or scheduledId' }, 400);
      }
      this.sql.exec(
        `DELETE FROM scheduled_messages WHERE id = ? AND sender_id = ?`,
        scheduledId,
        userId
      );
      return jsonResponse({ ok: true, scheduledId });
    }

    // 9. Pin/unpin message
    if (path === '/messages/pin' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const messageId = String(body.messageId || '').trim();
      const row = this._queryOne('SELECT * FROM messages WHERE id = ?', messageId);
      if (!row || row.deleted_for_everyone) {
        return jsonResponse({ ok: false, error: 'Message not found' }, 404);
      }
      const nextPinned = row.pinned ? 0 : 1;
      this.sql.exec(`UPDATE messages SET pinned = ? WHERE id = ?`, nextPinned, messageId);
      const updated = this._serializeMessage(
        this._queryOne('SELECT * FROM messages WHERE id = ?', messageId)
      );
      const event = { type: 'message_updated', threadId: row.thread_id, message: updated };
      this._sendToThread(row.thread_id, event);
      return jsonResponse({ ok: true, message: updated });
    }

    // 10. Delete message (for me / for everyone)
    if (path === '/messages/delete' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const messageId = String(body.messageId || '').trim();
      const userId = String(body.userId || '').trim();
      const mode = String(body.mode || 'me');
      const row = this._queryOne('SELECT * FROM messages WHERE id = ?', messageId);
      if (!row || !userId) {
        return jsonResponse({ ok: false, error: 'Message not found' }, 404);
      }

      let deletedMediaPath = null;
      if (mode === 'everyone') {
        if (row.sender_id !== userId) {
          return jsonResponse({ ok: false, error: 'Only sender can delete for everyone' }, 403);
        }
        const media = safeJsonParse(row.media_json, null);
        deletedMediaPath = media?.mediaPath || null;
        // Hard-delete silently so neither user sees a "Message was deleted" tombstone.
        this.sql.exec(`DELETE FROM messages WHERE id = ?`, messageId);
        if (deletedMediaPath) {
          this.ctx.waitUntil(deleteHfMediaPaths(this.env, [deletedMediaPath]));
        }
        const event = {
          type: 'message_deleted',
          threadId: row.thread_id,
          messageId,
          mode: 'everyone',
        };
        this._sendToThread(row.thread_id, event);
      } else {
        const hiddenFor = safeJsonParse(row.hidden_for_json, []);
        if (!hiddenFor.includes(userId)) {
          hiddenFor.push(userId);
          this.sql.exec(
            `UPDATE messages SET hidden_for_json = ? WHERE id = ?`,
            JSON.stringify(hiddenFor),
            messageId
          );
        }
        this._sendToUser(userId, {
          type: 'message_deleted',
          threadId: row.thread_id,
          messageId,
          mode: 'me',
        });
      }

      return jsonResponse({ ok: true, deletedMediaPath });
    }

    // 11. Mark messages read / trigger view-once & vanish-after-read expiry
    if (path === '/messages/read' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const threadId = String(body.threadId || '').trim();
      const userId = String(body.userId || '').trim();
      const viewedMessageId = body.viewedMessageId ? String(body.viewedMessageId).trim() : null;
      if (!threadId || !userId) {
        return jsonResponse({ ok: false, error: 'Missing threadId or userId' }, 400);
      }

      this.sql.exec(
        `INSERT INTO user_thread_prefs (user_id, thread_id, marked_unread)
         VALUES (?, ?, 0)
         ON CONFLICT(user_id, thread_id) DO UPDATE SET marked_unread = 0`,
        userId,
        threadId
      );

      const now = Date.now();
      const isGroup = threadId.startsWith('grp_');
      const thread = isGroup
        ? this._queryOne('SELECT * FROM group_chats WHERE thread_id = ?', threadId)
        : this._queryOne('SELECT * FROM threads WHERE thread_id = ?', threadId);
      const readerSettings = this._getUserSettings(userId);
      const sendReceipts = readerSettings.readReceipts !== false;
      const updatedRows = [];

      if (isGroup) {
        const recent = this._queryAll(
          `SELECT * FROM messages WHERE thread_id = ? AND sender_id != ? ORDER BY created_at DESC LIMIT 80`,
          threadId,
          userId
        );
        for (const m of recent) {
          const viewedBy = safeJsonParse(m.viewed_by_json, []);
          if (!viewedBy.includes(userId)) {
            viewedBy.push(userId);
            let expiresAt = m.expires_at;
            if (
              thread?.vanish_seconds === -1 &&
              !expiresAt &&
              !m.view_once &&
              m.msg_type !== 'system' &&
              m.msg_type !== 'callEvent'
            ) {
              expiresAt = now + 10000;
            }
            this.sql.exec(
              `UPDATE messages SET viewed_by_json = ?, expires_at = ? WHERE id = ?`,
              JSON.stringify(viewedBy),
              expiresAt,
              m.id
            );
            updatedRows.push({ id: m.id, expiresAt, viewedBy });
          }
        }
      } else {
        const unread = this._queryAll(
          `SELECT * FROM messages WHERE thread_id = ? AND recipient_id = ? AND status != 'read'`,
          threadId,
          userId
        );
        for (const m of unread) {
          const viewedBy = safeJsonParse(m.viewed_by_json, []);
          if (!viewedBy.includes(userId)) viewedBy.push(userId);
          let expiresAt = m.expires_at;
          if (
            thread?.vanish_seconds === -1 &&
            !expiresAt &&
            !m.view_once &&
            m.msg_type !== 'system' &&
            m.msg_type !== 'callEvent'
          ) {
            expiresAt = now + 10000;
          }
          const nextStatus = sendReceipts ? 'read' : (m.status || 'sent');
          this.sql.exec(
            `UPDATE messages SET status = ?, viewed_by_json = ?, expires_at = ? WHERE id = ?`,
            nextStatus,
            JSON.stringify(viewedBy),
            expiresAt,
            m.id
          );
          updatedRows.push({ id: m.id, expiresAt, viewedBy });
        }
      }

      if (viewedMessageId) {
        const vm = this._queryOne('SELECT * FROM messages WHERE id = ?', viewedMessageId);
        if (vm) {
          const viewedBy = safeJsonParse(vm.viewed_by_json, []);
          if (!viewedBy.includes(userId)) viewedBy.push(userId);
          const nextExp = vm.view_once && vm.sender_id !== userId ? now + 2500 : vm.expires_at;
          this.sql.exec(
            `UPDATE messages SET viewed_by_json = ?, expires_at = ?, status = 'read' WHERE id = ?`,
            JSON.stringify(viewedBy),
            nextExp,
            viewedMessageId
          );
          updatedRows.push({ id: viewedMessageId, expiresAt: nextExp, viewedBy });
        }
      }

      if (thread) {
        await this._scheduleNextAlarm();
        if ((sendReceipts || viewedMessageId) && updatedRows.length > 0) {
          const event = {
            type: 'messages_read',
            threadId,
            readerId: userId,
            readAt: now,
            updatedRows,
          };
          this._sendToThread(threadId, event);
        }
      }
      return jsonResponse({ ok: true, updatedCount: updatedRows.length });
    }

    // 12. Temporary / Vanish chat timer
    if (path === '/threads/vanish' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const threadId = String(body.threadId || '').trim();
      const userId = String(body.userId || '').trim();
      const userName = String(body.userName || userId).trim();
      const vanishSeconds = Number(body.vanishSeconds ?? 0);
      if (!threadId || !userId) {
        return jsonResponse({ ok: false, error: 'Missing threadId or userId' }, 400);
      }

      const isGroup = threadId.startsWith('grp_');
      const now = Date.now();
      let thread;
      let targetRecipientId;
      if (isGroup) {
        thread = this._queryOne('SELECT * FROM group_chats WHERE thread_id = ?', threadId);
        if (!thread) {
          return jsonResponse({ ok: false, error: 'Group thread not found' }, 404);
        }
        this.sql.exec(
          `UPDATE group_chats SET vanish_seconds = ?, updated_at = ? WHERE thread_id = ?`,
          vanishSeconds,
          now,
          threadId
        );
        targetRecipientId = threadId;
      } else {
        const [a, b] = threadId.split('__');
        thread = this._ensureThread(a, b);
        this.sql.exec(
          `UPDATE threads SET vanish_seconds = ?, updated_at = ? WHERE thread_id = ?`,
          vanishSeconds,
          now,
          thread.thread_id
        );
        targetRecipientId = thread.user_a === userId ? thread.user_b : thread.user_a;
      }

      let label = 'off';
      if (vanishSeconds === -1) label = 'disappear after reading';
      else if (vanishSeconds === 60) label = '1 minute';
      else if (vanishSeconds === 3600) label = '1 hour';
      else if (vanishSeconds === 86400) label = '24 hours';
      else if (vanishSeconds === 604800) label = '7 days';

      const sysMsgId = `sys_${now}_${Math.random().toString(36).slice(2, 6)}`;
      const sysBody =
        vanishSeconds === 0
          ? `${userName} turned off disappearing messages.`
          : `${userName} set disappearing messages to ${label}.`;

      this.sql.exec(
        `INSERT INTO messages (
           id, thread_id, sender_id, recipient_id, msg_type, body, status, created_at
         ) VALUES (?, ?, ?, ?, 'system', ?, 'read', ?)`,
        sysMsgId,
        thread.thread_id,
        userId,
        targetRecipientId,
        sysBody,
        now
      );
      const serializedSys = this._serializeMessage(
        this._queryOne('SELECT * FROM messages WHERE id = ?', sysMsgId)
      );

      const tEvt = { type: 'thread_updated', threadId: thread.thread_id, vanishSeconds };
      const mEvt = { type: 'message_new', threadId: thread.thread_id, message: serializedSys };
      this._sendToThread(thread.thread_id, tEvt);
      this._sendToThread(thread.thread_id, mEvt);

      return jsonResponse({ ok: true, vanishSeconds, systemMessage: serializedSys });
    }

    // 13. Clear thread for current user
    if (path === '/threads/clear' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const threadId = String(body.threadId || '').trim();
      const userId = String(body.userId || '').trim();
      if (!threadId || !userId) {
        return jsonResponse({ ok: false, error: 'Missing threadId or userId' }, 400);
      }

      const rows = this._queryAll(
        `SELECT id, hidden_for_json FROM messages WHERE thread_id = ?`,
        threadId
      );
      for (const r of rows) {
        const hiddenFor = safeJsonParse(r.hidden_for_json, []);
        if (!hiddenFor.includes(userId)) {
          hiddenFor.push(userId);
          this.sql.exec(
            `UPDATE messages SET hidden_for_json = ? WHERE id = ?`,
            JSON.stringify(hiddenFor),
            r.id
          );
        }
      }
      return jsonResponse({ ok: true, clearedCount: rows.length });
    }

    // 14. Typing indicator
    if (path === '/typing' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const threadId = String(body.threadId || '').trim();
      const senderId = String(body.userId || '').trim();
      const peerId = String(body.peerId || '').trim();
      const evt = {
        type: 'typing',
        threadId,
        userId: senderId,
        isTyping: Boolean(body.isTyping),
      };
      if (threadId.startsWith('grp_')) {
        this._sendToThread(threadId, evt, senderId);
      } else if (peerId) {
        this._sendToUser(peerId, evt);
      }
      return jsonResponse({ ok: true });
    }

    // 15. WebRTC Call Signaling
    if (path === '/calls/start' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const callId = String(body.callId || `call_${Date.now()}`).trim();
      const callerId = String(body.callerId || '').trim();
      const callerName = String(body.callerName || callerId).trim();
      const calleeId = String(body.calleeId || '').trim();
      const calleeName = String(body.calleeName || calleeId).trim();
      const callType = body.callType === 'video' ? 'video' : 'audio';
      const now = Date.now();
      if (!callerId || !calleeId) {
        return jsonResponse({ ok: false, error: 'Missing callerId or calleeId' }, 400);
      }

      const offerJson = body.offer ? JSON.stringify(body.offer) : null;
      this.sql.exec(
        `INSERT OR REPLACE INTO active_calls (
           call_id, caller_id, caller_name, callee_id, callee_name,
           call_type, offer_json, answer_json, caller_ice_json, callee_ice_json,
           status, created_at
         ) VALUES (?, ?, ?, ?, ?, ?, ?, NULL, '[]', '[]', 'ringing', ?)`,
        callId,
        callerId,
        callerName,
        calleeId,
        calleeName,
        callType,
        offerJson,
        now
      );

      this.sql.exec(
        `INSERT OR REPLACE INTO call_logs (
           call_id, caller_id, caller_name, callee_id, callee_name,
           call_type, status, started_at, ended_at, duration_sec
         ) VALUES (?, ?, ?, ?, ?, ?, 'ringing', ?, NULL, 0)`,
        callId,
        callerId,
        callerName,
        calleeId,
        calleeName,
        callType,
        now
      );

      this._sendToUser(calleeId, {
        type: 'call_incoming',
        call: {
          callId,
          callerId,
          callerName,
          calleeId,
          calleeName,
          callType,
          offer: body.offer || null,
          callerIce: [],
          createdAt: now,
        },
      });
      this.ctx.waitUntil(
        this._sendFcmDataPush([calleeId], {
          type: 'call_incoming',
          callId,
          callerId,
          callerName,
          callType,
        })
      );
      return jsonResponse({ ok: true, callId });
    }

    if (path === '/calls/answer' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const callId = String(body.callId || '').trim();
      const call = this._queryOne('SELECT * FROM active_calls WHERE call_id = ?', callId);
      if (!call) return jsonResponse({ ok: false, error: 'Call not active' }, 404);
      const now = Date.now();

      this.sql.exec(
        `UPDATE active_calls SET answer_json = ?, status = 'connected' WHERE call_id = ?`,
        body.answer ? JSON.stringify(body.answer) : null,
        callId
      );
      this.sql.exec(
        `UPDATE call_logs SET status = 'connected', started_at = ? WHERE call_id = ?`,
        now,
        callId
      );

      this._sendToUser(call.caller_id, {
        type: 'call_answered',
        callId,
        answer: body.answer || null,
        calleeIce: safeJsonParse(call.callee_ice_json, []),
      });
      return jsonResponse({
        ok: true,
        callerIce: safeJsonParse(call.caller_ice_json, []),
      });
    }

    if (path === '/calls/ice' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const callId = String(body.callId || '').trim();
      const fromId = String(body.fromId || '').trim();
      const candidate = body.candidate;
      const call = this._queryOne('SELECT * FROM active_calls WHERE call_id = ?', callId);
      if (!call || !candidate) return jsonResponse({ ok: true });

      const isCaller = call.caller_id === fromId;
      const peerId = isCaller ? call.callee_id : call.caller_id;
      const col = isCaller ? 'caller_ice_json' : 'callee_ice_json';
      const arr = safeJsonParse(call[col], []);
      arr.push(candidate);
      this.sql.exec(`UPDATE active_calls SET ${col} = ? WHERE call_id = ?`, JSON.stringify(arr), callId);

      this._sendToUser(peerId, {
        type: 'call_ice',
        callId,
        fromId,
        candidate,
      });
      return jsonResponse({ ok: true });
    }

    if (path === '/calls/state' && request.method === 'GET') {
      const callId = (url.searchParams.get('callId') || '').trim();
      const call = this._queryOne('SELECT * FROM active_calls WHERE call_id = ?', callId);
      if (!call) {
        const log = this._queryOne('SELECT * FROM call_logs WHERE call_id = ?', callId);
        return jsonResponse({
          ok: true,
          active: false,
          status: log?.status || 'ended',
          durationSec: log?.duration_sec || 0,
        });
      }
      return jsonResponse({
        ok: true,
        active: true,
        status: call.status,
        offer: safeJsonParse(call.offer_json, null),
        answer: safeJsonParse(call.answer_json, null),
        callerIce: safeJsonParse(call.caller_ice_json, []),
        calleeIce: safeJsonParse(call.callee_ice_json, []),
      });
    }

    if (path === '/calls/end' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const callId = String(body.callId || '').trim();
      const reason = String(body.reason || 'ended').trim();
      const durationSec = Math.max(0, Number(body.durationSec || 0));
      const now = Date.now();

      const active = this._queryOne('SELECT * FROM active_calls WHERE call_id = ?', callId);
      const log = this._queryOne('SELECT * FROM call_logs WHERE call_id = ?', callId);
      const ref = active || log;
      if (!ref) return jsonResponse({ ok: true });

      this.sql.exec(
        `UPDATE call_logs SET status = ?, ended_at = ?, duration_sec = ? WHERE call_id = ?`,
        reason,
        now,
        durationSec,
        callId
      );
      this.sql.exec(`DELETE FROM active_calls WHERE call_id = ?`, callId);

      const isGuestCaller = String(ref.caller_id || '').startsWith('guest_');
      let serializedMsg = null;
      let thread = null;

      if (!isGuestCaller) {
        thread = this._ensureThread(ref.caller_id, ref.callee_id);
        const callMsgId = `callevt_${callId}`;
        const existingEvt = this._queryOne('SELECT id FROM messages WHERE id = ?', callMsgId);

        if (!existingEvt) {
          const summaryPayload = JSON.stringify({
            callId,
            callType: ref.call_type || 'audio',
            status: reason,
            durationSec,
          });
          this.sql.exec(
            `INSERT INTO messages (
               id, thread_id, sender_id, recipient_id, msg_type, body, status, created_at
             ) VALUES (?, ?, ?, ?, 'callEvent', ?, 'read', ?)`,
            callMsgId,
            thread.thread_id,
            ref.caller_id,
            ref.callee_id,
            summaryPayload,
            now
          );
          this.sql.exec(`UPDATE threads SET updated_at = ? WHERE thread_id = ?`, now, thread.thread_id);
          serializedMsg = this._serializeMessage(
            this._queryOne('SELECT * FROM messages WHERE id = ?', callMsgId)
          );
        }
      }

      const endEvt = { type: 'call_ended', callId, reason, durationSec };
      this._sendToUser(ref.caller_id, endEvt);
      this._sendToUser(ref.callee_id, endEvt);

      if (serializedMsg && thread) {
        const mEvt = { type: 'message_new', threadId: thread.thread_id, message: serializedMsg };
        this._sendToUser(ref.caller_id, mEvt);
        this._sendToUser(ref.callee_id, mEvt);
      }

      return jsonResponse({ ok: true, callEventMessage: serializedMsg });
    }

    if (path === '/calls/active' && request.method === 'GET') {
      const userId = (url.searchParams.get('userId') || '').trim();
      const row = this._queryOne(
        `SELECT * FROM active_calls WHERE callee_id = ? AND status = 'ringing' ORDER BY created_at DESC LIMIT 1`,
        userId
      );
      return jsonResponse({
        ok: true,
        call: row
          ? {
              callId: row.call_id,
              callerId: row.caller_id,
              callerName: row.caller_name,
              calleeId: row.callee_id,
              calleeName: row.callee_name,
              callType: row.call_type,
              offer: safeJsonParse(row.offer_json, null),
              callerIce: safeJsonParse(row.caller_ice_json, []),
              createdAt: row.created_at,
            }
          : null,
      });
    }

    // 16. Group Chats (general Friends Sharing groups)
    if (path === '/groups/create' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const creatorId = String(body.creatorId || '').trim();
      const creatorName = String(body.creatorName || creatorId).trim();
      const name = String(body.name || '').trim();
      const rawMembers = Array.isArray(body.memberIds) ? body.memberIds : [];
      const avatarColor = String(body.avatarColor || '#0A6CFF').trim();
      if (!creatorId || !name) {
        return jsonResponse({ ok: false, error: 'Missing creatorId or group name' }, 400);
      }

      const now = Date.now();
      const threadId = `grp_${now}_${Math.random().toString(36).slice(2, 8)}`;
      const creatorSettings = this._getUserSettings(creatorId);
      const initialVanish = Number(body.vanishSeconds ?? creatorSettings.defaultVanishSeconds ?? 0);

      this.sql.exec(
        `INSERT INTO group_chats (thread_id, name, created_by, avatar_color, vanish_seconds, updated_at, created_at)
         VALUES (?, ?, ?, ?, ?, ?, ?)`,
        threadId,
        name,
        creatorId,
        avatarColor,
        initialVanish,
        now,
        now
      );

      const uniqueMembers = Array.from(
        new Set([creatorId, ...rawMembers.map((m) => String(m || '').trim()).filter(Boolean)])
      );
      for (const uid of uniqueMembers) {
        const role = uid === creatorId ? 'admin' : 'member';
        this.sql.exec(
          `INSERT OR IGNORE INTO group_members (thread_id, user_id, role, joined_at)
           VALUES (?, ?, ?, ?)`,
          threadId,
          uid,
          role,
          now
        );
      }

      const sysMsgId = `sys_${now}_${Math.random().toString(36).slice(2, 6)}`;
      this.sql.exec(
        `INSERT INTO messages (
           id, thread_id, sender_id, recipient_id, msg_type, body, status, viewed_by_json, created_at
         ) VALUES (?, ?, ?, ?, 'system', ?, 'read', ?, ?)`,
        sysMsgId,
        threadId,
        creatorId,
        threadId,
        `${creatorName} created group "${name}".`,
        JSON.stringify(uniqueMembers),
        now
      );

      for (const uid of uniqueMembers) {
        this._sendToUser(uid, { type: 'bootstrap_refresh', threadId });
      }
      const invitedPeers = uniqueMembers.filter((uid) => uid !== creatorId);
      if (invitedPeers.length > 0) {
        this.ctx.waitUntil(
          this._sendFcmDataPush(invitedPeers, {
            type: 'group_added',
            threadId,
            senderId: creatorId,
            senderName: name,
            body: `${creatorName} added you to group "${name}".`,
          })
        );
      }
      return jsonResponse({
        ok: true,
        threadId,
        bootstrap: this._buildBootstrap(creatorId),
      });
    }

    if (path === '/groups/update' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const threadId = String(body.threadId || '').trim();
      const userId = String(body.userId || '').trim();
      const userName = String(body.userName || userId).trim();
      const action = String(body.action || '').trim();
      const targetUserId = String(body.targetUserId || '').trim();
      const newName = String(body.name || '').trim();
      const group = this._queryOne('SELECT * FROM group_chats WHERE thread_id = ?', threadId);
      if (!group || !userId || !action) {
        return jsonResponse({ ok: false, error: 'Group not found or invalid request' }, 404);
      }

      const actor = this._queryOne(
        'SELECT * FROM group_members WHERE thread_id = ? AND user_id = ?',
        threadId,
        userId
      );
      if (!actor) {
        return jsonResponse({ ok: false, error: 'Not a group member' }, 403);
      }

      const now = Date.now();
      let sysBody = '';
      let extraNotifyId = '';

      if (action === 'rename' && newName) {
        this.sql.exec(
          `UPDATE group_chats SET name = ?, updated_at = ? WHERE thread_id = ?`,
          newName,
          now,
          threadId
        );
        sysBody = `${userName} renamed the group to "${newName}".`;
      } else if (action === 'add_member' && targetUserId) {
        this.sql.exec(
          `INSERT OR IGNORE INTO group_members (thread_id, user_id, role, joined_at)
           VALUES (?, ?, 'member', ?)`,
          threadId,
          targetUserId,
          now
        );
        this.sql.exec(`UPDATE group_chats SET updated_at = ? WHERE thread_id = ?`, now, threadId);
        const addedProfile = this._getUserProfile(targetUserId);
        sysBody = `${userName} added ${addedProfile.displayName} to the group.`;
        if (targetUserId !== userId) {
          this.ctx.waitUntil(
            this._sendFcmDataPush([targetUserId], {
              type: 'group_added',
              threadId,
              senderId: userId,
              senderName: group.name,
              body: `${userName} added you to group "${group.name}".`,
            })
          );
        }
      } else if (action === 'remove_member' && targetUserId) {
        if (actor.role !== 'admin' && targetUserId !== userId) {
          return jsonResponse({ ok: false, error: 'Only group admins can remove members' }, 403);
        }
        const removedProfile = this._getUserProfile(targetUserId);
        this.sql.exec(
          `DELETE FROM group_members WHERE thread_id = ? AND user_id = ?`,
          threadId,
          targetUserId
        );
        this.sql.exec(`UPDATE group_chats SET updated_at = ? WHERE thread_id = ?`, now, threadId);
        sysBody = `${userName} removed ${removedProfile.displayName}.`;
        extraNotifyId = targetUserId;
      } else if (action === 'set_admin' && targetUserId) {
        if (actor.role !== 'admin') {
          return jsonResponse({ ok: false, error: 'Only admins can update roles' }, 403);
        }
        const nextRole = body.isAdmin === false ? 'member' : 'admin';
        this.sql.exec(
          `UPDATE group_members SET role = ? WHERE thread_id = ? AND user_id = ?`,
          nextRole,
          threadId,
          targetUserId
        );
        const targetProfile = this._getUserProfile(targetUserId);
        sysBody = `${targetProfile.displayName} is now a ${nextRole}.`;
      } else if (action === 'leave') {
        this.sql.exec(
          `DELETE FROM group_members WHERE thread_id = ? AND user_id = ?`,
          threadId,
          userId
        );
        const remaining = this._queryAll(
          `SELECT * FROM group_members WHERE thread_id = ? ORDER BY joined_at ASC`,
          threadId
        );
        if (remaining.length > 0 && !remaining.some((m) => m.role === 'admin')) {
          this.sql.exec(
            `UPDATE group_members SET role = 'admin' WHERE thread_id = ? AND user_id = ?`,
            threadId,
            remaining[0].user_id
          );
        }
        sysBody = `${userName} left the group.`;
        extraNotifyId = userId;
      }

      if (sysBody) {
        const sysMsgId = `sys_${now}_${Math.random().toString(36).slice(2, 6)}`;
        this.sql.exec(
          `INSERT INTO messages (
             id, thread_id, sender_id, recipient_id, msg_type, body, status, viewed_by_json, created_at
           ) VALUES (?, ?, ?, ?, 'system', ?, 'read', ?, ?)`,
          sysMsgId,
          threadId,
          userId,
          threadId,
          sysBody,
          JSON.stringify(this._getThreadParticipants(threadId)),
          now
        );
        const sysMsg = this._serializeMessage(
          this._queryOne('SELECT * FROM messages WHERE id = ?', sysMsgId)
        );
        this._sendToThread(threadId, { type: 'message_new', threadId, message: sysMsg });
      }

      this._sendToThread(threadId, { type: 'bootstrap_refresh', threadId });
      if (extraNotifyId) {
        this._sendToUser(extraNotifyId, { type: 'bootstrap_refresh', threadId });
      }
      return jsonResponse({ ok: true, bootstrap: this._buildBootstrap(userId) });
    }

    // 17. Per-user conversation organization preferences
    if (path === '/threads/prefs' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const userId = String(body.userId || '').trim();
      const threadId = String(body.threadId || '').trim();
      if (!userId || !threadId) {
        return jsonResponse({ ok: false, error: 'Missing userId or threadId' }, 400);
      }

      const current = this._getThreadPrefs(userId, threadId);
      const next = {
        pinned: body.pinned === undefined ? current.pinned : Boolean(body.pinned),
        archived: body.archived === undefined ? current.archived : Boolean(body.archived),
        muted: body.muted === undefined ? current.muted : Boolean(body.muted),
        markedUnread:
          body.markedUnread === undefined ? current.markedUnread : Boolean(body.markedUnread),
        locked: body.locked === undefined ? current.locked : Boolean(body.locked),
      };

      this.sql.exec(
        `INSERT INTO user_thread_prefs (user_id, thread_id, pinned, archived, muted, marked_unread, locked)
         VALUES (?, ?, ?, ?, ?, ?, ?)
         ON CONFLICT(user_id, thread_id) DO UPDATE SET
           pinned = excluded.pinned,
           archived = excluded.archived,
           muted = excluded.muted,
           marked_unread = excluded.marked_unread,
           locked = excluded.locked`,
        userId,
        threadId,
        next.pinned ? 1 : 0,
        next.archived ? 1 : 0,
        next.muted ? 1 : 0,
        next.markedUnread ? 1 : 0,
        next.locked ? 1 : 0
      );

      this._sendToUser(userId, { type: 'bootstrap_refresh', threadId });
      return jsonResponse({ ok: true, prefs: next });
    }

    // 18. User Privacy, Security & Personalization settings
    if (path === '/settings/update' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const userId = String(body.userId || '').trim();
      if (!userId) {
        return jsonResponse({ ok: false, error: 'Missing userId' }, 400);
      }
      const prev = this._getUserSettings(userId);
      const next = {
        readReceipts:
          body.readReceipts === undefined ? prev.readReceipts : Boolean(body.readReceipts),
        showOnline: body.showOnline === undefined ? prev.showOnline : Boolean(body.showOnline),
        defaultVanishSeconds:
          body.defaultVanishSeconds === undefined
            ? prev.defaultVanishSeconds
            : Number(body.defaultVanishSeconds || 0),
        accentTheme:
          typeof body.accentTheme === 'string' && body.accentTheme.trim()
            ? body.accentTheme.trim()
            : prev.accentTheme,
        textScale:
          typeof body.textScale === 'string' && body.textScale.trim()
            ? body.textScale.trim()
            : prev.textScale,
        reducedMotion:
          body.reducedMotion === undefined ? prev.reducedMotion : Boolean(body.reducedMotion),
      };

      this.sql.exec(
        `INSERT INTO user_settings (
           user_id, read_receipts, show_online, default_vanish_seconds,
           accent_theme, text_scale, reduced_motion, updated_at
         ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
         ON CONFLICT(user_id) DO UPDATE SET
           read_receipts = excluded.read_receipts,
           show_online = excluded.show_online,
           default_vanish_seconds = excluded.default_vanish_seconds,
           accent_theme = excluded.accent_theme,
           text_scale = excluded.text_scale,
           reduced_motion = excluded.reduced_motion,
           updated_at = excluded.updated_at`,
        userId,
        next.readReceipts ? 1 : 0,
        next.showOnline ? 1 : 0,
        next.defaultVanishSeconds,
        next.accentTheme,
        next.textScale,
        next.reducedMotion ? 1 : 0,
        Date.now()
      );

      this._broadcastPresenceToFriends(userId, this._isSocketOnline(userId), Date.now());
      return jsonResponse({ ok: true, settings: next });
    }

    // 19. CloudeX Smart Invitations & Shared File Links
    if (path === '/invites/create' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const creatorId = String(body.creatorId || '').trim();
      const creatorName = String(body.creatorName || creatorId).trim();
      const kind = String(body.kind || 'friend').trim();
      const targetId = String(body.targetId || creatorId).trim();
      const title = String(body.title || '').trim();
      const payload = body.payload && typeof body.payload === 'object' ? body.payload : {};
      const hours = Number(body.expiresInHours ?? 168);
      if (!creatorId || !['friend', 'group', 'cloud_file', 'study_group'].includes(kind)) {
        return jsonResponse({ ok: false, error: 'Invalid invite parameters' }, 400);
      }

      const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
      let code = 'CX';
      for (let i = 0; i < 6; i += 1) {
        code += alphabet[Math.floor(Math.random() * alphabet.length)];
      }
      const now = Date.now();
      const expiresAt = hours > 0 ? now + hours * 3600 * 1000 : null;

      this.sql.exec(
        `INSERT INTO smart_invites (
           code, kind, target_id, creator_id, creator_name, title, payload_json,
           expires_at, uses_count, created_at
         ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, 0, ?)`,
        code,
        kind,
        targetId,
        creatorId,
        creatorName,
        title || (kind === 'friend' ? `Connect with ${creatorName}` : title),
        JSON.stringify(payload),
        expiresAt,
        now
      );

      const invite = {
        code,
        kind,
        targetId,
        creatorId,
        creatorName,
        title: title || `Connect with ${creatorName}`,
        payload,
        expiresAt,
        usesCount: 0,
        createdAt: now,
      };
      return jsonResponse({
        ok: true,
        invite,
        url: `https://cloudex.bytex.work/invite/${code}`,
      });
    }

    if (path === '/invites/info' && request.method === 'GET') {
      const code = (url.searchParams.get('code') || '').trim().toUpperCase();
      if (!code) {
        return jsonResponse({ ok: false, error: 'Missing code' }, 400);
      }
      const row = this._queryOne('SELECT * FROM smart_invites WHERE code = ?', code);
      if (!row) {
        return jsonResponse({ ok: false, error: 'Invite not found' }, 404);
      }
      if (row.expires_at && row.expires_at < Date.now()) {
        return jsonResponse({ ok: false, error: 'Invite expired' }, 410);
      }
      return jsonResponse({
        ok: true,
        invite: {
          code: row.code,
          kind: row.kind,
          targetId: row.target_id,
          creatorId: row.creator_id,
          creatorName: row.creator_name,
          title: row.title,
          payload: safeJsonParse(row.payload_json, {}),
          expiresAt: row.expires_at ?? null,
          usesCount: row.uses_count || 0,
          createdAt: row.created_at,
        },
      });
    }

    if (path === '/invites/redeem' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const rawInput = String(body.code || '').trim();
      const match = rawInput.match(/([A-Za-z0-9]{4,16})$/);
      const code = (match ? match[1] : rawInput).toUpperCase();
      const userId = String(body.userId || '').trim();
      const displayName = String(body.displayName || userId).trim();
      const username = String(body.username || userId).trim();
      if (!code || !userId) {
        return jsonResponse({ ok: false, error: 'Missing invite code or userId' }, 400);
      }

      const row = this._queryOne('SELECT * FROM smart_invites WHERE code = ?', code);
      if (!row) {
        return jsonResponse({ ok: false, error: 'Invite code not found' }, 404);
      }
      const now = Date.now();
      if (row.expires_at && row.expires_at < now) {
        return jsonResponse({ ok: false, error: 'This invite link has expired' }, 410);
      }

      this._upsertPresence(userId, displayName, username, '');
      let threadId = '';

      if (row.kind === 'friend') {
        const targetId = row.creator_id;
        if (targetId && targetId !== userId) {
          const [uA, uB] = canonicalPair(userId, targetId);
          const pairKey = `${uA}__${uB}`;
          this.sql.exec(
            `INSERT INTO friend_links (pair_key, user_a, user_b, status, requester_id, updated_at)
             VALUES (?, ?, ?, 'accepted', ?, ?)
             ON CONFLICT(pair_key) DO UPDATE SET status = 'accepted', updated_at = excluded.updated_at`,
            pairKey,
            uA,
            uB,
            userId,
            now
          );
          const thread = this._ensureThread(userId, targetId);
          threadId = thread.thread_id;
          this._sendToUser(targetId, { type: 'bootstrap_refresh', threadId });
        }
      } else if (row.kind === 'group') {
        threadId = row.target_id;
        const group = this._queryOne('SELECT * FROM group_chats WHERE thread_id = ?', threadId);
        if (!group) {
          return jsonResponse({ ok: false, error: 'Target group no longer exists' }, 404);
        }
        const existingMember = this._queryOne(
          'SELECT * FROM group_members WHERE thread_id = ? AND user_id = ?',
          threadId,
          userId
        );
        if (!existingMember) {
          this.sql.exec(
            `INSERT INTO group_members (thread_id, user_id, role, joined_at)
             VALUES (?, ?, 'member', ?)`,
            threadId,
            userId,
            now
          );
          this.sql.exec(`UPDATE group_chats SET updated_at = ? WHERE thread_id = ?`, now, threadId);
          const sysMsgId = `sys_${now}_${Math.random().toString(36).slice(2, 6)}`;
          this.sql.exec(
            `INSERT INTO messages (
               id, thread_id, sender_id, recipient_id, msg_type, body, status, viewed_by_json, created_at
             ) VALUES (?, ?, ?, ?, 'system', ?, 'read', ?, ?)`,
            sysMsgId,
            threadId,
            userId,
            threadId,
            `${displayName} joined via invite link.`,
            JSON.stringify(this._getThreadParticipants(threadId)),
            now
          );
          const sysMsg = this._serializeMessage(
            this._queryOne('SELECT * FROM messages WHERE id = ?', sysMsgId)
          );
          this._sendToThread(threadId, { type: 'message_new', threadId, message: sysMsg });
        }
        this._sendToThread(threadId, { type: 'bootstrap_refresh', threadId });
      }

      this.sql.exec(
        `UPDATE smart_invites SET uses_count = COALESCE(uses_count, 0) + 1 WHERE code = ?`,
        code
      );
      return jsonResponse({
        ok: true,
        kind: row.kind,
        threadId,
        invite: {
          code: row.code,
          kind: row.kind,
          targetId: row.target_id,
          creatorId: row.creator_id,
          creatorName: row.creator_name,
          title: row.title,
          payload: safeJsonParse(row.payload_json, {}),
          expiresAt: row.expires_at ?? null,
          usesCount: (row.uses_count || 0) + 1,
          createdAt: row.created_at,
        },
        bootstrap: this._buildBootstrap(userId),
      });
    }

    // 19b. Permission-Controlled Cloud Resource Grants (for Cloud iMessage & Learn Study Groups)
    if (path === '/grants/create' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const verifiedId = (request.headers.get('X-Verified-CloudeX-Id') || '').trim();
      const ownerId = verifiedId || String(body.ownerId || '').trim();
      const fileId = String(body.fileId || '').trim();
      const fileName = String(body.fileName || '').trim().slice(0, 160);
      const scope = String(body.scope || 'thread').trim();
      const targetId = String(body.targetId || '').trim();
      const permission = String(body.permission || 'view').trim();
      const hours = Number(body.expiresInHours ?? 168);
      if (
        !ownerId ||
        !fileId ||
        !targetId ||
        !['thread', 'study_group', 'user'].includes(scope) ||
        !['view', 'download'].includes(permission)
      ) {
        return jsonResponse({ ok: false, error: 'Invalid resource grant parameters' }, 400);
      }
      const now = Date.now();
      const grantId = `gr_${now.toString(36)}_${Math.random().toString(36).slice(2, 8)}`;
      const expiresAt = hours > 0 ? now + hours * 3600 * 1000 : null;
      this.sql.exec(
        `INSERT INTO cloud_resource_grants (
           grant_id, owner_id, file_id, file_name, scope, target_id,
           permission, expires_at, revoked, created_at
         ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, 0, ?)`,
        grantId,
        ownerId,
        fileId,
        fileName,
        scope,
        targetId,
        permission,
        expiresAt,
        now
      );
      return jsonResponse({
        ok: true,
        grant: {
          grantId,
          ownerId,
          fileId,
          fileName,
          scope,
          targetId,
          permission,
          expiresAt,
          revoked: false,
          createdAt: now,
        },
      });
    }

    if (path === '/grants/verify' && request.method === 'GET') {
      const grantId = (url.searchParams.get('grantId') || '').trim();
      if (!grantId) return jsonResponse({ ok: false, error: 'Missing grantId' }, 400);
      const row = this._queryOne(
        'SELECT * FROM cloud_resource_grants WHERE grant_id = ?',
        grantId
      );
      if (!row || row.revoked) {
        return jsonResponse({ ok: false, error: 'Resource grant revoked or not found' }, 404);
      }
      if (row.expires_at && row.expires_at < Date.now()) {
        return jsonResponse({ ok: false, error: 'Resource grant expired' }, 410);
      }
      return jsonResponse({
        ok: true,
        grant: {
          grantId: row.grant_id,
          ownerId: row.owner_id,
          fileId: row.file_id,
          fileName: row.file_name,
          scope: row.scope,
          targetId: row.target_id,
          permission: row.permission,
          expiresAt: row.expires_at ?? null,
          revoked: Boolean(row.revoked),
          createdAt: row.created_at,
        },
      });
    }

    if (path === '/grants/revoke' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const verifiedId = (request.headers.get('X-Verified-CloudeX-Id') || '').trim();
      const callerId = verifiedId || String(body.ownerId || '').trim();
      const grantId = String(body.grantId || '').trim();
      if (!callerId || !grantId) {
        return jsonResponse({ ok: false, error: 'Missing grantId or ownerId' }, 400);
      }
      const row = this._queryOne(
        'SELECT * FROM cloud_resource_grants WHERE grant_id = ?',
        grantId
      );
      if (!row) return jsonResponse({ ok: false, error: 'Grant not found' }, 404);
      if (row.owner_id !== callerId) {
        return jsonResponse({ ok: false, error: 'Only the resource owner can revoke this grant' }, 403);
      }
      this.sql.exec(
        'UPDATE cloud_resource_grants SET revoked = 1 WHERE grant_id = ?',
        grantId
      );
      return jsonResponse({ ok: true, grantId, revoked: true });
    }

    // 20. Global search across all threads the user belongs to
    if (path === '/messages/search' && request.method === 'GET') {
      const userId = (url.searchParams.get('userId') || '').trim();
      const q = (url.searchParams.get('q') || '').trim().toLowerCase();
      if (!userId || !q) {
        return jsonResponse({ ok: true, hits: [] });
      }
      const allowedThreadIds = new Set();
      for (const tr of this._queryAll(
        `SELECT thread_id FROM threads WHERE user_a = ? OR user_b = ?`,
        userId,
        userId
      )) {
        allowedThreadIds.add(tr.thread_id);
      }
      for (const gm of this._queryAll(
        `SELECT thread_id FROM group_members WHERE user_id = ?`,
        userId
      )) {
        allowedThreadIds.add(gm.thread_id);
      }
      if (allowedThreadIds.size === 0) {
        return jsonResponse({ ok: true, hits: [] });
      }

      const like = `%${q}%`;
      const rows = this._queryAll(
        `SELECT * FROM messages
         WHERE deleted_for_everyone = 0
           AND msg_type != 'system'
           AND (LOWER(body) LIKE ? OR LOWER(COALESCE(media_json, '')) LIKE ?)
         ORDER BY created_at DESC
         LIMIT 120`,
        like,
        like
      );
      const hits = [];
      for (const r of rows) {
        if (!allowedThreadIds.has(r.thread_id)) continue;
        const hiddenFor = safeJsonParse(r.hidden_for_json, []);
        if (hiddenFor.includes(userId)) continue;
        const sender = this._getUserProfile(r.sender_id);
        hits.push({
          threadId: r.thread_id,
          senderName: sender.displayName,
          message: this._serializeMessage(r),
        });
        if (hits.length >= 40) break;
      }
      return jsonResponse({ ok: true, hits });
    }

    // 21. Per-user Messenger Hugging Face dataset mapping
    if (path === '/repo/get' && request.method === 'GET') {
      const userId = (url.searchParams.get('userId') || '').trim();
      if (!userId) return jsonResponse({ ok: false, error: 'Missing userId' }, 400);
      const row = this._queryOne('SELECT * FROM user_msg_repos WHERE user_id = ?', userId);
      return jsonResponse({ ok: true, repoId: row?.repo_id || '' });
    }

    if (path === '/repo/set' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const userId = String(body.userId || '').trim();
      const repoId = String(body.repoId || '').trim();
      if (!userId || !repoId) return jsonResponse({ ok: false, error: 'Missing userId or repoId' }, 400);
      const now = Date.now();
      this.sql.exec(
        `INSERT INTO user_msg_repos (user_id, repo_id, created_at)
         VALUES (?, ?, ?)
         ON CONFLICT(user_id) DO UPDATE SET repo_id = excluded.repo_id`,
        userId,
        repoId,
        now
      );
      return jsonResponse({ ok: true, userId, repoId });
    }

    // 22. Linked Devices (QR / 8-char code pairing)
    if (path === '/devices/list' && request.method === 'GET') {
      const userId = (url.searchParams.get('userId') || '').trim();
      if (!userId) return jsonResponse({ ok: false, error: 'Missing userId' }, 400);
      const rows = this._queryAll(
        `SELECT * FROM linked_devices WHERE user_id = ? ORDER BY last_active_at DESC`,
        userId
      );
      return jsonResponse({ ok: true, devices: rows });
    }

    if (path === '/devices/pair' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const userId = String(body.userId || '').trim();
      const deviceName = String(body.deviceName || 'CloudeX Web Portal').trim();
      const platform = String(body.platform || 'web').trim();
      const pairCode = String(body.pairCode || '').trim().toUpperCase();
      if (!userId || !pairCode) {
        return jsonResponse({ ok: false, error: 'Missing userId or pairCode' }, 400);
      }
      const now = Date.now();
      const deviceId = String(body.deviceId || `dev_${now}_${Math.random().toString(36).slice(2, 6)}`);
      this.sql.exec(
        `INSERT INTO linked_devices (device_id, user_id, device_name, platform, pair_code, last_active_at, created_at)
         VALUES (?, ?, ?, ?, ?, ?, ?)
         ON CONFLICT(device_id) DO UPDATE SET
           device_name = excluded.device_name,
           last_active_at = excluded.last_active_at`,
        deviceId,
        userId,
        deviceName,
        platform,
        pairCode,
        now,
        now
      );
      const devices = this._queryAll(
        `SELECT * FROM linked_devices WHERE user_id = ? ORDER BY last_active_at DESC`,
        userId
      );
      this._sendToUser(userId, { type: 'devices_updated', devices });
      return jsonResponse({ ok: true, deviceId, devices });
    }

    if (path === '/devices/revoke' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const userId = String(body.userId || '').trim();
      const deviceId = String(body.deviceId || '').trim();
      if (!userId || !deviceId) {
        return jsonResponse({ ok: false, error: 'Missing userId or deviceId' }, 400);
      }
      this.sql.exec(
        `DELETE FROM linked_devices WHERE user_id = ? AND device_id = ?`,
        userId,
        deviceId
      );
      const devices = this._queryAll(
        `SELECT * FROM linked_devices WHERE user_id = ? ORDER BY last_active_at DESC`,
        userId
      );
      this._sendToUser(userId, { type: 'devices_updated', devices });
      return jsonResponse({ ok: true, devices });
    }

    // 23. Virtual Number Allocation & Alias Settings
    const generateVirtualNumber = (seed) => {
      let h = 2166136261;
      for (let i = 0; i < seed.length; i++) {
        h ^= seed.charCodeAt(i);
        h = Math.imul(h, 16777619);
      }
      const n1 = String(Math.abs(h) % 9000 + 1000);
      const n2 = String(Math.abs(h >> 7) % 9000 + 1000);
      return `+60 11-${n1} ${n2}`;
    };

    if (path === '/virtual-number/get' && request.method === 'GET') {
      const userId = (url.searchParams.get('userId') || '').trim();
      if (!userId) return jsonResponse({ ok: false, error: 'Missing userId' }, 400);
      let row = this._queryOne('SELECT * FROM virtual_numbers WHERE user_id = ?', userId);
      if (!row) {
        const vnum = generateVirtualNumber(`${userId}_${Date.now()}`);
        const now = Date.now();
        this.sql.exec(
          `INSERT INTO virtual_numbers (user_id, virtual_number, quiet_mode, allow_unknown, updated_at)
           VALUES (?, ?, 0, 1, ?)`,
          userId,
          vnum,
          now
        );
        row = this._queryOne('SELECT * FROM virtual_numbers WHERE user_id = ?', userId);
      }
      return jsonResponse({ ok: true, virtualNumber: row });
    }

    if (path === '/virtual-number/rotate' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const userId = String(body.userId || '').trim();
      if (!userId) return jsonResponse({ ok: false, error: 'Missing userId' }, 400);
      const vnum = generateVirtualNumber(`${userId}_${Date.now()}_${Math.random()}`);
      const now = Date.now();
      this.sql.exec(
        `INSERT INTO virtual_numbers (user_id, virtual_number, quiet_mode, allow_unknown, updated_at)
         VALUES (?, ?, 0, 1, ?)
         ON CONFLICT(user_id) DO UPDATE SET virtual_number = excluded.virtual_number, updated_at = excluded.updated_at`,
        userId,
        vnum,
        now
      );
      const row = this._queryOne('SELECT * FROM virtual_numbers WHERE user_id = ?', userId);
      return jsonResponse({ ok: true, virtualNumber: row });
    }

    if (path === '/virtual-number/settings' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const userId = String(body.userId || '').trim();
      if (!userId) return jsonResponse({ ok: false, error: 'Missing userId' }, 400);
      const existing = this._queryOne('SELECT * FROM virtual_numbers WHERE user_id = ?', userId);
      const vnum = existing?.virtual_number || generateVirtualNumber(userId);
      const quiet = body.quietMode !== undefined ? (body.quietMode ? 1 : 0) : (existing?.quiet_mode || 0);
      const allow = body.allowUnknown !== undefined ? (body.allowUnknown ? 1 : 0) : (existing?.allow_unknown ?? 1);
      const now = Date.now();
      this.sql.exec(
        `INSERT INTO virtual_numbers (user_id, virtual_number, quiet_mode, allow_unknown, updated_at)
         VALUES (?, ?, ?, ?, ?)
         ON CONFLICT(user_id) DO UPDATE SET quiet_mode = excluded.quiet_mode, allow_unknown = excluded.allow_unknown, updated_at = excluded.updated_at`,
        userId,
        vnum,
        quiet,
        allow,
        now
      );
      const row = this._queryOne('SELECT * FROM virtual_numbers WHERE user_id = ?', userId);
      return jsonResponse({ ok: true, virtualNumber: row });
    }

    if (path === '/virtual-number/lookup' && request.method === 'GET') {
      const rawNum = (url.searchParams.get('number') || url.searchParams.get('vnum') || '').trim();
      const targetDigits = rawNum.replace(/[^0-9]/g, '');
      if (targetDigits.length < 6) {
        return jsonResponse({ ok: false, error: 'Invalid virtual number' }, 400);
      }
      const rows = this._queryAll('SELECT * FROM virtual_numbers');
      const matched = rows.find((r) => {
        const d = String(r.virtual_number || '').replace(/[^0-9]/g, '');
        return d === targetDigits || d.endsWith(targetDigits) || targetDigits.endsWith(d);
      });
      if (!matched) {
        return jsonResponse({ ok: false, error: 'Virtual number not found' }, 404);
      }
      const profile = this._queryOne('SELECT * FROM users_presence WHERE user_id = ?', matched.user_id);
      const allowUnknown = Number(matched.allow_unknown ?? 1) !== 0;
      const quietMode = Number(matched.quiet_mode ?? 0) === 1;
      const digits = String(matched.virtual_number || '').replace(/[^0-9]/g, '');
      if (!allowUnknown) {
        return jsonResponse({
          ok: false,
          blocked: true,
          virtualNumber: matched.virtual_number,
          digits,
          error: 'Virtual number calls are currently disabled by the owner.',
        }, 403);
      }
      return jsonResponse({
        ok: true,
        target: {
          userId: matched.user_id,
          displayName: profile?.display_name || 'CloudeX User',
          username: profile?.username || '',
          avatarUrl: profile?.avatar_url || '',
          online: Number(profile?.online || 0) === 1,
          virtualNumber: matched.virtual_number,
          digits,
          quietMode,
          allowUnknown,
        },
      });
    }

    // =========================================================================
    // PRODUCTION BOT PLATFORM & PUBLIC BOT HTTP API (`/bots/*`, `/bot/<token>/*`)
    // =========================================================================
    if (path === '/bots/list' && request.method === 'GET') {
      const ownerId = (url.searchParams.get('ownerId') || '').trim();
      if (!ownerId) return jsonResponse({ ok: false, error: 'Missing ownerId' }, 400);
      const rows = this._queryAll(
        `SELECT * FROM bots WHERE owner_id = ? ORDER BY created_at DESC`,
        ownerId
      );
      return jsonResponse({
        ok: true,
        bots: rows.map((r) => this._serializeBot(r)),
      });
    }

    if (path === '/bots/create' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const ownerId = String(body.ownerId || '').trim();
      const name = String(body.name || 'CloudeX Bot').trim() || 'CloudeX Bot';
      const rawUser = String(body.username || name)
        .trim()
        .toLowerCase()
        .replace(/^@+/, '')
        .replace(/[^a-z0-9_]/g, '_')
        .replace(/_+/g, '_')
        .replace(/^_|_$/g, '');
      let username = rawUser || 'cloudex_bot';
      if (!username.endsWith('bot')) username = `${username}_bot`;
      const description = String(body.description || 'Custom CloudeX Bot powered by Bot API.').trim();
      const webhookUrl = String(body.webhookUrl || '').trim();
      if (!ownerId) return jsonResponse({ ok: false, error: 'Missing ownerId' }, 400);

      // Ensure unique username
      const existing = this._queryOne('SELECT bot_id FROM bots WHERE username = ?', username);
      if (existing) {
        username = `${username.replace(/_bot$/, '')}_${Math.floor(100 + Math.random() * 899)}_bot`;
      }

      const numId = Math.floor(100000 + Math.random() * 899999);
      const botId = String(body.botId || `BOT-${numId}`).trim();
      const apiToken = this._generateBotToken(botId);
      const now = Date.now();
      const defaultCommands = Array.isArray(body.commands) && body.commands.length > 0
        ? body.commands
        : [
            {
              command: '/start',
              description: 'Start interacting with this bot',
              replyText: `Halo! Saya ${name} (@${username}). Taip /help untuk lihat arahan tersedia.`,
            },
            {
              command: '/help',
              description: 'List available commands',
              replyText: 'Arahan tersedia:\n/start - Mula\n/help - Bantuan\n/status - Status bot',
            },
            {
              command: '/status',
              description: 'Check live server status',
              replyText: `Bot ${name} aktif di CloudeX Bot API (Cloudflare Edge).`,
            },
          ];

      this.sql.exec(
        `INSERT OR REPLACE INTO bots
         (bot_id, owner_id, name, username, description, api_token, webhook_url, commands_json, enabled, created_at, updated_at)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, 1, ?, ?)`,
        botId,
        ownerId,
        name,
        username,
        description,
        apiToken,
        webhookUrl,
        JSON.stringify(defaultCommands),
        now,
        now
      );
      this._upsertPresence(botId, `${name} [BOT]`, username, '', true);
      const saved = this._queryOne('SELECT * FROM bots WHERE bot_id = ?', botId);
      return jsonResponse({ ok: true, bot: this._serializeBot(saved) });
    }

    if (path === '/bots/update' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const botId = String(body.botId || '').trim();
      const ownerId = String(body.ownerId || '').trim();
      const row = this._queryOne('SELECT * FROM bots WHERE bot_id = ?', botId);
      if (!row) return jsonResponse({ ok: false, error: 'Bot not found' }, 404);
      if (ownerId && row.owner_id !== ownerId) {
        return jsonResponse({ ok: false, error: 'Forbidden' }, 403);
      }
      const nextName = body.name != null ? String(body.name).trim() || row.name : row.name;
      const nextDesc = body.description != null ? String(body.description).trim() : row.description;
      const nextWebhook = body.webhookUrl != null ? String(body.webhookUrl).trim() : row.webhook_url;
      const nextCmds = Array.isArray(body.commands) ? JSON.stringify(body.commands) : row.commands_json;
      const nextEnabled = body.enabled != null ? (body.enabled ? 1 : 0) : row.enabled;
      const now = Date.now();
      this.sql.exec(
        `UPDATE bots SET name = ?, description = ?, webhook_url = ?, commands_json = ?, enabled = ?, updated_at = ?
         WHERE bot_id = ?`,
        nextName,
        nextDesc,
        nextWebhook,
        nextCmds,
        nextEnabled,
        now,
        botId
      );
      this._upsertPresence(botId, `${nextName} [BOT]`, row.username, '', nextEnabled === 1);
      const saved = this._queryOne('SELECT * FROM bots WHERE bot_id = ?', botId);
      return jsonResponse({ ok: true, bot: this._serializeBot(saved) });
    }

    if (path === '/bots/revoke-token' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const botId = String(body.botId || '').trim();
      const ownerId = String(body.ownerId || '').trim();
      const row = this._queryOne('SELECT * FROM bots WHERE bot_id = ?', botId);
      if (!row) return jsonResponse({ ok: false, error: 'Bot not found' }, 404);
      if (ownerId && row.owner_id !== ownerId) {
        return jsonResponse({ ok: false, error: 'Forbidden' }, 403);
      }
      const newToken = this._generateBotToken(botId);
      this.sql.exec(
        `UPDATE bots SET api_token = ?, updated_at = ? WHERE bot_id = ?`,
        newToken,
        Date.now(),
        botId
      );
      const saved = this._queryOne('SELECT * FROM bots WHERE bot_id = ?', botId);
      return jsonResponse({ ok: true, bot: this._serializeBot(saved) });
    }

    if (path === '/bots/delete' && request.method === 'POST') {
      const body = await request.json().catch(() => ({}));
      const botId = String(body.botId || '').trim();
      const ownerId = String(body.ownerId || '').trim();
      const row = this._queryOne('SELECT * FROM bots WHERE bot_id = ?', botId);
      if (!row) return jsonResponse({ ok: true, deleted: false });
      if (ownerId && row.owner_id !== ownerId) {
        return jsonResponse({ ok: false, error: 'Forbidden' }, 403);
      }
      this.sql.exec('DELETE FROM bots WHERE bot_id = ?', botId);
      this.sql.exec('DELETE FROM bot_updates WHERE bot_id = ?', botId);
      this.sql.exec('DELETE FROM users_presence WHERE user_id = ?', botId);
      return jsonResponse({ ok: true, deleted: true });
    }

    // Public Telegram-style Bot HTTP API: /bot/<token>/<method>
    const botApiMatch = path.match(/^\/bot\/([^/]+)\/([A-Za-z0-9_]+)$/);
    if (botApiMatch) {
      const token = decodeURIComponent(botApiMatch[1]);
      const method = botApiMatch[2];
      const bot = this._queryOne('SELECT * FROM bots WHERE api_token = ?', token);
      if (!bot) {
        return jsonResponse({ ok: false, error_code: 401, description: 'Unauthorized: invalid bot token' }, 401);
      }
      const reqBody = request.method === 'POST' ? await request.json().catch(() => ({})) : {};

      if (method === 'getMe') {
        return jsonResponse({
          ok: true,
          result: {
            id: bot.bot_id,
            is_bot: true,
            name: bot.name,
            username: bot.username,
            description: bot.description,
            enabled: bot.enabled === 1,
            webhook_url: bot.webhook_url,
            commands: safeJsonParse(bot.commands_json, []),
          },
        });
      }

      if (method === 'sendMessage') {
        const chatId = String(reqBody.chat_id || reqBody.chatId || url.searchParams.get('chat_id') || '').trim();
        const text = String(reqBody.text || url.searchParams.get('text') || '').trim();
        if (!chatId || !text) {
          return jsonResponse({ ok: false, error_code: 400, description: 'Bad Request: chat_id and text are required' }, 400);
        }
        const sent = await this._sendBotMessageToChat(bot, chatId, text);
        return jsonResponse({ ok: true, result: sent });
      }

      if (method === 'getUpdates') {
        const offset = Number(reqBody.offset ?? url.searchParams.get('offset') ?? 0) || 0;
        const limit = Math.min(100, Math.max(1, Number(reqBody.limit ?? url.searchParams.get('limit') ?? 50) || 50));
        if (offset > 0) {
          this.sql.exec('DELETE FROM bot_updates WHERE bot_id = ? AND update_id < ?', bot.bot_id, offset);
        }
        const updates = this._queryAll(
          `SELECT * FROM bot_updates WHERE bot_id = ? AND update_id >= ? ORDER BY update_id ASC LIMIT ?`,
          bot.bot_id,
          offset,
          limit
        );
        return jsonResponse({
          ok: true,
          result: updates.map((u) => ({
            update_id: u.update_id,
            message: {
              message_id: u.message_id,
              from: { id: u.from_id },
              chat: { id: u.from_id, thread_id: u.thread_id },
              date: Math.floor((u.created_at || Date.now()) / 1000),
              text: u.text,
            },
          })),
        });
      }

      if (method === 'setWebhook') {
        const webhookUrl = String(reqBody.url || url.searchParams.get('url') || '').trim();
        if (webhookUrl && !webhookUrl.startsWith('https://') && !webhookUrl.startsWith('http://')) {
          return jsonResponse({ ok: false, error_code: 400, description: 'Webhook URL must start with https:// or http://' }, 400);
        }
        this.sql.exec(
          'UPDATE bots SET webhook_url = ?, updated_at = ? WHERE bot_id = ?',
          webhookUrl,
          Date.now(),
          bot.bot_id
        );
        return jsonResponse({ ok: true, result: true, description: webhookUrl ? 'Webhook was set' : 'Webhook was deleted' });
      }

      if (method === 'deleteWebhook') {
        this.sql.exec('UPDATE bots SET webhook_url = ?, updated_at = ? WHERE bot_id = ?', '', Date.now(), bot.bot_id);
        return jsonResponse({ ok: true, result: true, description: 'Webhook was deleted' });
      }

      if (method === 'getWebhookInfo') {
        const pending = this._queryOne('SELECT COUNT(*) AS cnt FROM bot_updates WHERE bot_id = ?', bot.bot_id);
        return jsonResponse({
          ok: true,
          result: {
            url: bot.webhook_url || '',
            pending_update_count: Number(pending?.cnt || 0),
          },
        });
      }

      return jsonResponse({ ok: false, error_code: 404, description: `Unknown Bot API method: ${method}` }, 404);
    }

    return jsonResponse({ ok: false, error: 'Messenger route not found' }, 404);
  }

  _generateBotToken(botId) {
    const bytes = new Uint8Array(24);
    crypto.getRandomValues(bytes);
    const hex = Array.from(bytes, (b) => b.toString(16).padStart(2, '0')).join('');
    return `cdxbot_${String(botId).replace(/^BOT-/, '')}_${hex}`;
  }

  _serializeBot(row) {
    return {
      botId: row.bot_id,
      ownerId: row.owner_id,
      name: row.name,
      username: row.username,
      description: row.description || '',
      apiToken: row.api_token,
      webhookUrl: row.webhook_url || '',
      commands: safeJsonParse(row.commands_json, []),
      enabled: row.enabled === 1,
      createdAtMs: row.created_at || Date.now(),
    };
  }

  async _sendBotMessageToChat(bot, chatId, text) {
    const now = Date.now();
    const isGroup = chatId.startsWith('grp_');
    const threadId = isGroup ? chatId : canonicalThreadId(bot.bot_id, chatId);
    if (!isGroup) {
      const [userA, userB] = canonicalPair(bot.bot_id, chatId);
      this.sql.exec(
        `INSERT OR IGNORE INTO threads (thread_id, user_a, user_b, vanish_seconds, updated_at)
         VALUES (?, ?, ?, 0, ?)`,
        threadId,
        userA,
        userB,
        now
      );
      this.sql.exec('UPDATE threads SET updated_at = ? WHERE thread_id = ?', now, threadId);
    } else {
      this.sql.exec('UPDATE group_chats SET updated_at = ? WHERE thread_id = ?', now, threadId);
    }

    const msgId = `botmsg_${now}_${Math.floor(Math.random() * 9999)}`;
    this.sql.exec(
      `INSERT INTO messages (
        id, thread_id, sender_id, recipient_id, msg_type, body,
        media_json, reply_to_json, forwarded_from, reactions_json,
        status, edited, deleted_for_everyone, hidden_for_json,
        pinned, view_once, viewed_by_json, expires_at, created_at
      ) VALUES (?, ?, ?, ?, 'text', ?, NULL, NULL, NULL, '{}', 'sent', 0, 0, '[]', 0, 0, '[]', NULL, ?)`,
      msgId,
      threadId,
      bot.bot_id,
      chatId,
      text,
      now
    );

    const saved = this._queryOne('SELECT * FROM messages WHERE id = ?', msgId);
    const serialized = this._serializeMessage(saved);
    const event = {
      type: 'message_new',
      threadId,
      message: serialized,
    };
    this._sendToThread(threadId, event);
    if (!isGroup) {
      this._sendToUser(chatId, event);
      await this._sendFcmDataPush([chatId], {
        type: 'chat_message',
        threadId,
        senderId: bot.bot_id,
        senderName: `${bot.name} [BOT]`,
        body: text.slice(0, 180),
      }).catch(() => {});
    }
    return serialized;
  }

  async _handleIncomingBotMessage(botId, threadId, senderId, text, msgId) {
    const bot = this._queryOne('SELECT * FROM bots WHERE bot_id = ?', botId);
    if (!bot || bot.enabled !== 1) return;

    const now = Date.now();
    this.sql.exec(
      `INSERT INTO bot_updates (bot_id, thread_id, from_id, text, message_id, created_at)
       VALUES (?, ?, ?, ?, ?, ?)`,
      bot.bot_id,
      threadId,
      senderId,
      text,
      msgId,
      now
    );

    const trimmed = String(text || '').trim();
    const lower = trimmed.toLowerCase();
    const commands = safeJsonParse(bot.commands_json, []);
    for (const rule of commands) {
      const cmd = String(rule.command || '').trim().toLowerCase();
      if (cmd && (lower === cmd || lower.startsWith(`${cmd} `))) {
        if (rule.replyText) {
          await this._sendBotMessageToChat(bot, senderId, String(rule.replyText));
        }
        return;
      }
    }

    if (bot.webhook_url && (bot.webhook_url.startsWith('https://') || bot.webhook_url.startsWith('http://'))) {
      try {
        const res = await fetch(bot.webhook_url, {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            'X-CloudeX-Bot-Token': bot.api_token,
          },
          body: JSON.stringify({
            bot_id: bot.bot_id,
            bot_username: bot.username,
            message: {
              message_id: msgId,
              from: { id: senderId },
              chat: { id: senderId, thread_id: threadId },
              text: trimmed,
              date: Math.floor(now / 1000),
            },
          }),
        });
        if (res.ok) {
          const data = await res.json().catch(() => null);
          const reply = data && (data.reply || data.text);
          if (reply && String(reply).trim()) {
            await this._sendBotMessageToChat(bot, senderId, String(reply).trim());
          }
        }
      } catch (_) {}
    }
  }

  async webSocketMessage(ws, message) {
    const att = ws.deserializeAttachment() || {};
    const userId = att.userId;
    if (!userId || typeof message !== 'string') return;
    const data = safeJsonParse(message, null);
    if (!data || !data.type) return;

    if (data.type === 'ping') {
      try {
        ws.send(JSON.stringify({ type: 'pong', ts: Date.now() }));
      } catch (_) {}
      return;
    }

    if (data.type === 'presence_state') {
      const isOnline = Boolean(data.online);
      const now = Date.now();
      this.sql.exec(
        `UPDATE users_presence SET online = ?, last_seen = ? WHERE user_id = ?`,
        isOnline ? 1 : 0,
        now,
        userId
      );
      this._broadcastPresenceToFriends(userId, isOnline, now);
      return;
    }

    if (data.type === 'typing' && (data.peerId || data.threadId)) {
      const tid = String(data.threadId || canonicalThreadId(userId, String(data.peerId)));
      const evt = {
        type: 'typing',
        threadId: tid,
        userId,
        isTyping: Boolean(data.isTyping),
      };
      if (tid.startsWith('grp_')) {
        this._sendToThread(tid, evt, userId);
      } else {
        this._sendToUser(String(data.peerId), evt);
      }
      return;
    }

    if (data.type === 'call_ice' && data.callId && data.toId && data.candidate) {
      const call = this._queryOne('SELECT * FROM active_calls WHERE call_id = ?', String(data.callId));
      if (call) {
        const isCaller = call.caller_id === userId;
        const col = isCaller ? 'caller_ice_json' : 'callee_ice_json';
        const arr = safeJsonParse(call[col], []);
        arr.push(data.candidate);
        this.sql.exec(`UPDATE active_calls SET ${col} = ? WHERE call_id = ?`, JSON.stringify(arr), call.call_id);
      }
      this._sendToUser(String(data.toId), {
        type: 'call_ice',
        callId: data.callId,
        fromId: userId,
        candidate: data.candidate,
      });
      return;
    }

    if (data.type === 'call_renegotiate' && data.callId && data.toId && data.sdp) {
      this._sendToUser(String(data.toId), {
        type: 'call_renegotiate',
        callId: data.callId,
        fromId: userId,
        sdp: data.sdp,
      });
    }
  }

  async webSocketClose(ws) {
    const att = ws.deserializeAttachment() || {};
    const userId = att.userId;
    if (!userId) return;
    const remaining = this.ctx.getWebSockets(userId).filter((s) => s !== ws);
    if (remaining.length === 0) {
      const now = Date.now();
      this.sql.exec(
        `UPDATE users_presence SET online = 0, last_seen = ? WHERE user_id = ?`,
        now,
        userId
      );
      this._broadcastPresenceToFriends(userId, false, now);
    }
  }

  async webSocketError(ws) {
    await this.webSocketClose(ws);
  }
}
