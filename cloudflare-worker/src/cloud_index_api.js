/**
 * CloudeX Phase 2 Scalable Cloud File Index API (Cloudflare D1)
 *
 * Endpoints (all strictly scoped to the verified caller's user_id):
 * - GET  /api/index/status?repoId=...
 * - GET  /api/index/list?repoId=...&isVault=0&isDeleted=0&limit=100&cursorTs=...&cursorId=...
 * - POST /api/index/sync    (batch upsert files + checkpoint headSha)
 * - POST /api/index/mutate  (O(1) soft_delete / restore / permanent_delete / move / favorite)
 */

function jsonRes(data, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      'Content-Type': 'application/json; charset=utf-8',
      'Access-Control-Allow-Origin': '*',
      'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
      'Access-Control-Allow-Headers': 'Content-Type, Authorization',
    },
  });
}

async function resolveAuthenticatedUserId(request, env, verifyCallerIdentity) {
  const caller = await verifyCallerIdentity(request, env);
  if (caller && caller.cryptoVerified && (caller.firebaseUid || caller.cloudexId)) {
    return (caller.firebaseUid || caller.cloudexId).trim();
  }
  const authHeader = request.headers.get('Authorization') || '';
  const idToken = authHeader.startsWith('Bearer ') ? authHeader.slice(7).trim() : '';
  const apiKey = (env.FIREBASE_WEB_API_KEY || '').trim();
  if (idToken && apiKey) {
    try {
      const res = await fetch(
        `https://identitytoolkit.googleapis.com/v1/accounts:lookup?key=${apiKey}`,
        {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ idToken }),
        }
      );
      if (res.ok) {
        const data = await res.json().catch(() => ({}));
        const u = Array.isArray(data.users) ? data.users[0] : null;
        if (u && u.localId) return String(u.localId).trim();
      }
    } catch (_) {}
  }
  return '';
}

function makeRowId(userId, repoId, isVault, objectPath) {
  return `${userId}::${repoId}::${isVault ? 'v' : 'g'}::${objectPath}`;
}

export async function handleCloudIndexRequest(request, env, url, verifyCallerIdentity) {
  if (request.method === 'OPTIONS') {
    return jsonRes({ ok: true }, 204);
  }

  const db = env.CLOUD_INDEX_DB;
  if (!db) {
    return jsonRes({ ok: false, error: 'CLOUD_INDEX_DB binding not configured' }, 503);
  }

  // Public health probe for D1 readiness
  if (request.method === 'GET' && url.pathname === '/api/index/health') {
    try {
      const row = await db.prepare('SELECT 1 AS ok').first();
      return jsonRes({ ok: true, d1: row?.ok === 1, database: 'cloudex-file-index' });
    } catch (e) {
      return jsonRes({ ok: false, error: String(e) }, 500);
    }
  }

  const userId = await resolveAuthenticatedUserId(request, env, verifyCallerIdentity);
  if (!userId) {
    return jsonRes({ ok: false, error: 'Unauthorized: valid session token required' }, 401);
  }

  // 1. GET /api/index/status
  if (request.method === 'GET' && url.pathname === '/api/index/status') {
    const repoId = (url.searchParams.get('repoId') || '').trim();
    if (!repoId) return jsonRes({ ok: false, error: 'Missing repoId' }, 400);
    const checkpoint = await db
      .prepare('SELECT head_sha, total_files, updated_at_ms FROM cloud_sync_checkpoints WHERE user_id = ? AND repo_id = ?')
      .bind(userId, repoId)
      .first();
    const counts = await db
      .prepare(
        'SELECT COUNT(*) AS total, SUM(CASE WHEN is_deleted = 1 THEN 1 ELSE 0 END) AS trashed, SUM(CASE WHEN is_favorite = 1 THEN 1 ELSE 0 END) AS favorites FROM cloud_file_index WHERE user_id = ? AND repo_id = ?'
      )
      .bind(userId, repoId)
      .first();
    return jsonRes({
      ok: true,
      repoId,
      headSha: checkpoint?.head_sha || '',
      totalFiles: Number(counts?.total || 0),
      trashedFiles: Number(counts?.trashed || 0),
      favoriteFiles: Number(counts?.favorites || 0),
      updatedAtMs: Number(checkpoint?.updated_at_ms || 0),
    });
  }

  // 2. GET /api/index/list (Cursor-paginated <50ms query for 1M+ files)
  if (request.method === 'GET' && url.pathname === '/api/index/list') {
    const repoId = (url.searchParams.get('repoId') || '').trim();
    if (!repoId) return jsonRes({ ok: false, error: 'Missing repoId' }, 400);
    const isVault = url.searchParams.get('isVault') === '1' ? 1 : 0;
    const isDeleted = url.searchParams.get('isDeleted') === '1' ? 1 : 0;
    const folderName = url.searchParams.get('folder');
    const albumName = url.searchParams.get('album');
    const limit = Math.min(Math.max(parseInt(url.searchParams.get('limit') || '100', 10) || 100, 1), 1000);
    const cursorTs = parseInt(url.searchParams.get('cursorTs') || '', 10);
    const cursorId = (url.searchParams.get('cursorId') || '').trim();

    const where = ['user_id = ?', 'repo_id = ?', 'is_vault = ?', 'is_deleted = ?'];
    const binds = [userId, repoId, isVault, isDeleted];

    if (folderName !== null && folderName !== '') {
      where.push('folder_name = ?');
      binds.push(folderName);
    }
    if (albumName !== null && albumName !== '') {
      where.push('album_name = ?');
      binds.push(albumName);
    }
    if (!Number.isNaN(cursorTs) && cursorId) {
      where.push('(modified_at_ms < ? OR (modified_at_ms = ? AND id < ?))');
      binds.push(cursorTs, cursorTs, cursorId);
    }

    const sql = `
      SELECT id, object_path, filename, mime_type, extension, size_bytes, sha256,
             is_vault, is_deleted, is_favorite, folder_name, album_name,
             deleted_at_ms, created_at_ms, modified_at_ms
      FROM cloud_file_index
      WHERE ${where.join(' AND ')}
      ORDER BY modified_at_ms DESC, id DESC
      LIMIT ?
    `;
    binds.push(limit + 1);
    const { results } = await db.prepare(sql).bind(...binds).all();
    const rows = Array.isArray(results) ? results : [];
    const hasMore = rows.length > limit;
    const pageRows = hasMore ? rows.slice(0, limit) : rows;
    const last = pageRows.length > 0 ? pageRows[pageRows.length - 1] : null;

    return jsonRes({
      ok: true,
      items: pageRows,
      hasMore,
      nextCursorTs: hasMore && last ? last.modified_at_ms : null,
      nextCursorId: hasMore && last ? last.id : null,
    });
  }

  // 3. POST /api/index/sync (Batch upsert from HF/R2 scan + update checkpoint)
  if (request.method === 'POST' && url.pathname === '/api/index/sync') {
    const body = await request.json().catch(() => ({}));
    const repoId = String(body.repoId || '').trim();
    const headSha = String(body.headSha || '').trim();
    const items = Array.isArray(body.items) ? body.items : [];
    if (!repoId) return jsonRes({ ok: false, error: 'Missing repoId' }, 400);

    const stmt = db.prepare(`
      INSERT INTO cloud_file_index (
        id, user_id, repo_id, storage_provider, object_path, filename, mime_type,
        extension, size_bytes, sha256, is_vault, is_deleted, is_favorite,
        folder_name, album_name, deleted_at_ms, created_at_ms, modified_at_ms
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(user_id, repo_id, is_vault, object_path) DO UPDATE SET
        filename = excluded.filename,
        mime_type = excluded.mime_type,
        extension = excluded.extension,
        size_bytes = excluded.size_bytes,
        sha256 = COALESCE(excluded.sha256, cloud_file_index.sha256),
        folder_name = excluded.folder_name,
        album_name = excluded.album_name,
        modified_at_ms = MAX(cloud_file_index.modified_at_ms, excluded.modified_at_ms)
    `);

    const nowMs = Date.now();
    let upserted = 0;
    const chunkSize = 80;
    for (let i = 0; i < items.length; i += chunkSize) {
      const chunk = items.slice(i, i + chunkSize);
      const batch = [];
      for (const it of chunk) {
        const objectPath = String(it.path || it.object_path || '').trim();
        if (!objectPath) continue;
        const isVault = it.isVault ? 1 : 0;
        const isDeleted = it.isDeleted ? 1 : 0;
        const isFavorite = it.isFavorite ? 1 : 0;
        const id = makeRowId(userId, repoId, isVault === 1, objectPath);
        const createdMs = Number(it.createdAtMs || nowMs);
        const modifiedMs = Number(it.modifiedAtMs || createdMs);
        batch.push(
          stmt.bind(
            id,
            userId,
            repoId,
            String(it.storageProvider || 'huggingface'),
            objectPath,
            String(it.filename || objectPath.split('/').pop() || objectPath),
            String(it.mimeType || 'application/octet-stream'),
            String(it.extension || ''),
            Number(it.size || 0),
            it.sha256 ? String(it.sha256) : null,
            isVault,
            isDeleted,
            isFavorite,
            it.folderName ? String(it.folderName) : null,
            it.albumName ? String(it.albumName) : null,
            isDeleted ? Number(it.deletedAtMs || nowMs) : null,
            createdMs,
            modifiedMs
          )
        );
      }
      if (batch.length > 0) {
        await db.batch(batch);
        upserted += batch.length;
      }
    }

    if (headSha) {
      await db
        .prepare(`
          INSERT INTO cloud_sync_checkpoints (user_id, repo_id, head_sha, total_files, updated_at_ms)
          VALUES (?, ?, ?, ?, ?)
          ON CONFLICT(user_id, repo_id) DO UPDATE SET
            head_sha = excluded.head_sha,
            total_files = excluded.total_files,
            updated_at_ms = excluded.updated_at_ms
        `)
        .bind(userId, repoId, headSha, upserted, nowMs)
        .run();
    }

    return jsonRes({ ok: true, upserted, headSha });
  }

  // 4. POST /api/index/mutate (O(1) instant delete / restore / move / favorite)
  if (request.method === 'POST' && url.pathname === '/api/index/mutate') {
    const body = await request.json().catch(() => ({}));
    const action = String(body.action || '').trim();
    const repoId = String(body.repoId || '').trim();
    const paths = Array.isArray(body.paths) ? body.paths.map((p) => String(p).trim()).filter(Boolean) : [];
    const isVault = body.isVault ? 1 : 0;
    const nowMs = Date.now();

    if (!repoId || !action) {
      return jsonRes({ ok: false, error: 'Missing repoId or action' }, 400);
    }

    if (action === 'soft_delete') {
      const stmt = db.prepare(
        'UPDATE cloud_file_index SET is_deleted = 1, deleted_at_ms = ? WHERE user_id = ? AND repo_id = ? AND is_vault = ? AND object_path = ?'
      );
      await db.batch(paths.map((p) => stmt.bind(nowMs, userId, repoId, isVault, p)));
      return jsonRes({ ok: true, action, affected: paths.length });
    }

    if (action === 'restore') {
      const stmt = db.prepare(
        'UPDATE cloud_file_index SET is_deleted = 0, deleted_at_ms = NULL WHERE user_id = ? AND repo_id = ? AND is_vault = ? AND object_path = ?'
      );
      await db.batch(paths.map((p) => stmt.bind(userId, repoId, isVault, p)));
      return jsonRes({ ok: true, action, affected: paths.length });
    }

    if (action === 'permanent_delete') {
      const stmt = db.prepare(
        'DELETE FROM cloud_file_index WHERE user_id = ? AND repo_id = ? AND is_vault = ? AND object_path = ?'
      );
      await db.batch(paths.map((p) => stmt.bind(userId, repoId, isVault, p)));
      return jsonRes({ ok: true, action, affected: paths.length });
    }

    if (action === 'favorite') {
      const val = body.isFavorite ? 1 : 0;
      const stmt = db.prepare(
        'UPDATE cloud_file_index SET is_favorite = ? WHERE user_id = ? AND repo_id = ? AND is_vault = ? AND object_path = ?'
      );
      await db.batch(paths.map((p) => stmt.bind(val, userId, repoId, isVault, p)));
      return jsonRes({ ok: true, action, affected: paths.length });
    }

    if (action === 'move') {
      const oldPath = String(body.oldPath || '').trim();
      const newPath = String(body.newPath || '').trim();
      if (!oldPath || !newPath) {
        return jsonRes({ ok: false, error: 'Missing oldPath or newPath' }, 400);
      }
      const newId = makeRowId(userId, repoId, isVault === 1, newPath);
      const folderName = body.folderName ? String(body.folderName) : null;
      const albumName = body.albumName ? String(body.albumName) : null;
      await db
        .prepare(
          'UPDATE cloud_file_index SET id = ?, object_path = ?, folder_name = ?, album_name = ? WHERE user_id = ? AND repo_id = ? AND is_vault = ? AND object_path = ?'
        )
        .bind(newId, newPath, folderName, albumName, userId, repoId, isVault, oldPath)
        .run();
      return jsonRes({ ok: true, action, oldPath, newPath });
    }

    return jsonRes({ ok: false, error: `Unsupported action: ${action}` }, 400);
  }

  return jsonRes({ ok: false, error: 'Not found' }, 404);
}
