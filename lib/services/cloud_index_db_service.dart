import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../models/cloud_file.dart';
import 'backend_gateway_service.dart';

/// Scalable local SQLite Cloud File Index Engine (Phase 1 + Phase 2 D1-ready).
///
/// Replaces the legacy 1,500-item `SharedPreferences` JSON blob with an indexed
/// SQLite table (`cloud_files`) that supports instant cursor/offset pagination
/// (`LIMIT 100`) for 100,000+ files without Android SharedPreferences OOM.
///
/// Also stores the cloud-synced Trash & Favorites state locally so reinstalls
/// and multi-device sync merge cleanly with `.trash_index.json` and
/// `.favorites_index.json` (and future Cloudflare D1 cursor endpoints).
class CloudIndexDbService {
  CloudIndexDbService._();
  static final CloudIndexDbService instance = CloudIndexDbService._();

  static const String _dbName = 'cloudex_file_index_v2.db';
  static const int _dbVersion = 1;

  Database? _db;
  bool _useMemoryFallback = false;
  final Map<String, CloudFile> _memoryFiles = {};

  Future<Database?> _openDb() async {
    if (kIsWeb || _useMemoryFallback) return null;
    if (_db != null && _db!.isOpen) return _db;
    try {
      final dbDir = await getDatabasesPath();
      final dbPath = p.join(dbDir, _dbName);
      _db = await openDatabase(
        dbPath,
        version: _dbVersion,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS cloud_files (
              cache_key TEXT PRIMARY KEY,
              repo_id TEXT NOT NULL,
              path TEXT NOT NULL,
              is_vault INTEGER NOT NULL DEFAULT 0,
              is_deleted INTEGER NOT NULL DEFAULT 0,
              is_favorite INTEGER NOT NULL DEFAULT 0,
              folder_name TEXT,
              album_name TEXT,
              mime_type TEXT NOT NULL,
              size_bytes INTEGER NOT NULL DEFAULT 0,
              sort_ts INTEGER NOT NULL DEFAULT 0,
              payload_json TEXT NOT NULL
            )
          ''');
          await db.execute('''
            CREATE INDEX IF NOT EXISTS idx_cloud_files_gallery
            ON cloud_files (repo_id, is_vault, is_deleted, sort_ts DESC)
          ''');
          await db.execute('''
            CREATE INDEX IF NOT EXISTS idx_cloud_files_collections
            ON cloud_files (repo_id, is_vault, is_deleted, folder_name, album_name)
          ''');
        },
      );
      return _db;
    } catch (e) {
      debugPrint('[CloudIndexDb] SQLite unavailable, using memory fallback: $e');
      _useMemoryFallback = true;
      return null;
    }
  }

  static String cacheKeyFor(CloudFile f) =>
      '${f.isVault ? 'v' : 'g'}::${f.path}';

  /// Replaces the indexed snapshot for [repoId] in a single atomic SQLite
  /// transaction (fast batch writes even for 50,000+ rows).
  Future<void> saveSnapshot({
    required String repoId,
    required List<CloudFile> files,
  }) async {
    if (repoId.isEmpty) return;
    final db = await _openDb();
    if (db == null) {
      _memoryFiles.clear();
      for (final f in files) {
        _memoryFiles[cacheKeyFor(f)] = f;
      }
      return;
    }

    await db.transaction((txn) async {
      await txn.delete(
        'cloud_files',
        where: 'repo_id = ?',
        whereArgs: [repoId],
      );
      final batch = txn.batch();
      for (final f in files) {
        final ts = (f.modifiedAt.isAfter(f.createdAt)
                ? f.modifiedAt
                : f.createdAt)
            .millisecondsSinceEpoch;
        batch.insert(
          'cloud_files',
          {
            'cache_key': cacheKeyFor(f),
            'repo_id': repoId,
            'path': f.path,
            'is_vault': f.isVault ? 1 : 0,
            'is_deleted': f.isDeleted ? 1 : 0,
            'is_favorite': f.isFavorite ? 1 : 0,
            'folder_name': f.folderName,
            'album_name': f.albumName,
            'mime_type': f.mimeType,
            'size_bytes': f.size,
            'sort_ts': ts,
            'payload_json': jsonEncode(f.toJson()),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    });
  }

  /// Loads cached files for [repoId] ordered newest-first.
  Future<List<CloudFile>> loadAllForRepo(String repoId) async {
    if (repoId.isEmpty) return const [];
    final db = await _openDb();
    if (db == null) {
      return _memoryFiles.values.toList();
    }
    try {
      final rows = await db.query(
        'cloud_files',
        columns: ['payload_json'],
        where: 'repo_id = ?',
        whereArgs: [repoId],
        orderBy: 'sort_ts DESC',
      );
      final out = <CloudFile>[];
      for (final row in rows) {
        final raw = row['payload_json'] as String?;
        if (raw == null || raw.isEmpty) continue;
        try {
          out.add(CloudFile.fromJson(jsonDecode(raw) as Map<String, dynamic>));
        } catch (_) {}
      }
      return out;
    } catch (e) {
      debugPrint('[CloudIndexDb] loadAllForRepo error: $e');
      return const [];
    }
  }

  /// Paginated SQLite query (`LIMIT`/`OFFSET`) ready for 100k-1M+ file libraries.
  Future<List<CloudFile>> queryPage({
    required String repoId,
    bool isVault = false,
    bool isDeleted = false,
    String? folderName,
    String? albumName,
    int limit = 100,
    int offset = 0,
  }) async {
    if (repoId.isEmpty) return const [];
    final db = await _openDb();
    if (db == null) {
      final filtered = _memoryFiles.values.where((f) {
        if (f.isVault != isVault || f.isDeleted != isDeleted) return false;
        if (folderName != null && f.folderName != folderName) return false;
        if (albumName != null && f.albumName != albumName) return false;
        return true;
      }).toList()
        ..sort((a, b) => b.modifiedAt.compareTo(a.modifiedAt));
      if (offset >= filtered.length) return const [];
      return filtered.skip(offset).take(limit).toList();
    }

    final whereParts = <String>['repo_id = ?', 'is_vault = ?', 'is_deleted = ?'];
    final args = <Object?>[repoId, isVault ? 1 : 0, isDeleted ? 1 : 0];
    if (folderName != null) {
      whereParts.add('folder_name = ?');
      args.add(folderName);
    }
    if (albumName != null) {
      whereParts.add('album_name = ?');
      args.add(albumName);
    }
    final rows = await db.query(
      'cloud_files',
      columns: ['payload_json'],
      where: whereParts.join(' AND '),
      whereArgs: args,
      orderBy: 'sort_ts DESC',
      limit: limit,
      offset: offset,
    );
    return rows
        .map((r) => CloudFile.fromJson(
            jsonDecode(r['payload_json'] as String) as Map<String, dynamic>))
        .toList();
  }

  Future<void> clearRepo(String repoId) async {
    if (repoId.isEmpty) return;
    final db = await _openDb();
    if (db == null) {
      _memoryFiles.clear();
      return;
    }
    await db.delete('cloud_files', where: 'repo_id = ?', whereArgs: [repoId]);
  }

  /// Helper: serializes cloud-synced `.trash_index.json` payload.
  static String encodeTrashIndex(List<CloudFile> trashFiles) {
    final entries = trashFiles
        .where((f) => f.daysRemainingInTrash > 0)
        .map((f) => {
              'path': f.path,
              'isVault': f.isVault,
              'filename': f.filename,
              'mimeType': f.mimeType,
              'size': f.size,
              'downloadUrl': f.downloadUrl,
              'deletedAt': (f.deletedAt ?? DateTime.now()).toIso8601String(),
            })
        .toList();
    return const JsonEncoder.withIndent('  ').convert({
      'version': 1,
      'updatedAt': DateTime.now().toIso8601String(),
      'items': entries,
    });
  }

  /// Helper: parses cloud-synced `.trash_index.json` payload and drops expired
  /// entries older than 30 days.
  static List<CloudFile> decodeTrashIndex(String rawJson) {
    if (rawJson.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(rawJson);
      final rawList = decoded is Map && decoded['items'] is List
          ? decoded['items'] as List
          : (decoded is List ? decoded : const []);
      final out = <CloudFile>[];
      for (final item in rawList.whereType<Map>()) {
        final m = Map<String, dynamic>.from(item);
        final path = (m['path'] ?? '').toString().trim();
        if (path.isEmpty) continue;
        final isVault = m['isVault'] == true;
        final deletedAt =
            DateTime.tryParse(m['deletedAt']?.toString() ?? '') ??
                DateTime.now();
        final f = CloudFile(
          id: isVault ? 'v:$path' : path,
          filename: (m['filename'] ?? path.split('/').last).toString(),
          path: path,
          mimeType: (m['mimeType'] ?? 'application/octet-stream').toString(),
          extension: path.contains('.') ? path.split('.').last.toLowerCase() : '',
          size: (m['size'] as num?)?.toInt() ?? 0,
          downloadUrl: (m['downloadUrl'] ?? '').toString(),
          isVault: isVault,
          isDeleted: true,
          deletedAt: deletedAt,
          createdAt: deletedAt,
          modifiedAt: deletedAt,
        );
        if (f.daysRemainingInTrash > 0) {
          out.add(f);
        }
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  /// Helper: serializes cloud-synced `.favorites_index.json`.
  static String encodeFavoritesIndex(Set<String> favoriteKeys) {
    final sorted = favoriteKeys.toList()..sort();
    return const JsonEncoder.withIndent('  ').convert({
      'version': 1,
      'updatedAt': DateTime.now().toIso8601String(),
      'keys': sorted,
    });
  }

  /// Helper: parses cloud-synced `.favorites_index.json`.
  static Set<String> decodeFavoritesIndex(String rawJson) {
    if (rawJson.trim().isEmpty) return <String>{};
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is Map && decoded['keys'] is List) {
        return (decoded['keys'] as List)
            .map((e) => e.toString().trim())
            .where((s) => s.isNotEmpty)
            .toSet();
      }
    } catch (_) {}
    return <String>{};
  }

  static const String _d1BaseUrl = 'https://cloudex.bytex.work/api/index';

  /// Phase 2 Cloudflare D1: batch-upserts file metadata + headSha checkpoint
  /// into `cloudex-file-index` on Cloudflare D1 (chunked in 200-item batches).
  Future<bool> syncSnapshotToD1({
    required String repoId,
    required String headSha,
    required List<CloudFile> files,
  }) async {
    if (repoId.isEmpty || files.isEmpty) return false;
    try {
      final idToken = await BackendGatewayService.instance.ensureFreshIdToken();
      if (idToken == null || idToken.trim().isEmpty) return false;

      const chunkSize = 200;
      for (int i = 0; i < files.length; i += chunkSize) {
        final chunk = files.skip(i).take(chunkSize).map((f) {
          return {
            'path': f.path,
            'filename': f.filename,
            'mimeType': f.mimeType,
            'extension': f.extension,
            'size': f.size,
            'sha256': f.sha256,
            'isVault': f.isVault,
            'isDeleted': f.isDeleted,
            'isFavorite': f.isFavorite,
            'folderName': f.folderName,
            'albumName': f.albumName,
            'deletedAtMs': f.deletedAt?.millisecondsSinceEpoch,
            'createdAtMs': f.createdAt.millisecondsSinceEpoch,
            'modifiedAtMs': f.modifiedAt.millisecondsSinceEpoch,
          };
        }).toList();

        final isLastChunk = (i + chunkSize) >= files.length;
        final res = await http
            .post(
              Uri.parse('$_d1BaseUrl/sync'),
              headers: {
                'Authorization': 'Bearer ${idToken.trim()}',
                'Content-Type': 'application/json',
              },
              body: jsonEncode({
                'repoId': repoId,
                'headSha': isLastChunk ? headSha : '',
                'items': chunk,
              }),
            )
            .timeout(const Duration(seconds: 15));
        if (res.statusCode < 200 || res.statusCode >= 300) {
          return false;
        }
      }
      return true;
    } catch (e) {
      debugPrint('[CloudIndexDb] D1 sync skipped: $e');
      return false;
    }
  }

  /// Phase 2 Cloudflare D1: O(1) instant mutation (`soft_delete`, `restore`,
  /// `permanent_delete`, `favorite`, `move`) persisted immediately in D1.
  Future<bool> mutateD1({
    required String repoId,
    required String action,
    List<String> paths = const [],
    bool isVault = false,
    bool? isFavorite,
    String? oldPath,
    String? newPath,
    String? folderName,
    String? albumName,
  }) async {
    if (repoId.isEmpty || action.isEmpty) return false;
    try {
      final idToken = await BackendGatewayService.instance.ensureFreshIdToken();
      if (idToken == null || idToken.trim().isEmpty) return false;

      final res = await http
          .post(
            Uri.parse('$_d1BaseUrl/mutate'),
            headers: {
              'Authorization': 'Bearer ${idToken.trim()}',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'repoId': repoId,
              'action': action,
              'paths': paths,
              'isVault': isVault,
              if (isFavorite != null) 'isFavorite': isFavorite,
              if (oldPath != null) 'oldPath': oldPath,
              if (newPath != null) 'newPath': newPath,
              if (folderName != null) 'folderName': folderName,
              if (albumName != null) 'albumName': albumName,
            }),
          )
          .timeout(const Duration(seconds: 10));
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (e) {
      debugPrint('[CloudIndexDb] D1 mutate ($action) skipped: $e');
      return false;
    }
  }

  /// Phase 2 Cloudflare D1: <50ms cursor-paginated list query for 1M+ files.
  Future<({List<CloudFile> items, bool hasMore, int? nextCursorTs, String? nextCursorId})>
      fetchCursorPageFromD1({
    required String repoId,
    bool isVault = false,
    bool isDeleted = false,
    String? folderName,
    String? albumName,
    int limit = 100,
    int? cursorTs,
    String? cursorId,
  }) async {
    final idToken = await BackendGatewayService.instance.ensureFreshIdToken();
    if (idToken == null || idToken.trim().isEmpty || repoId.isEmpty) {
      return (items: const <CloudFile>[], hasMore: false, nextCursorTs: null, nextCursorId: null);
    }
    final params = <String, String>{
      'repoId': repoId,
      'isVault': isVault ? '1' : '0',
      'isDeleted': isDeleted ? '1' : '0',
      'limit': '$limit',
      if (folderName != null && folderName.isNotEmpty) 'folder': folderName,
      if (albumName != null && albumName.isNotEmpty) 'album': albumName,
      if (cursorTs != null) 'cursorTs': '$cursorTs',
      if (cursorId != null && cursorId.isNotEmpty) 'cursorId': cursorId,
    };
    final uri = Uri.parse('$_d1BaseUrl/list').replace(queryParameters: params);
    final res = await http
        .get(uri, headers: {'Authorization': 'Bearer ${idToken.trim()}'})
        .timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) {
      return (items: const <CloudFile>[], hasMore: false, nextCursorTs: null, nextCursorId: null);
    }
    final decoded = jsonDecode(res.body) as Map<String, dynamic>;
    final rawItems = (decoded['items'] as List? ?? const []).whereType<Map>();
    final items = rawItems.map((row) {
      final path = (row['object_path'] ?? '').toString();
      final vault = (row['is_vault'] as num?)?.toInt() == 1;
      final deleted = (row['is_deleted'] as num?)?.toInt() == 1;
      final fav = (row['is_favorite'] as num?)?.toInt() == 1;
      final createdMs = (row['created_at_ms'] as num?)?.toInt() ?? 0;
      final modifiedMs = (row['modified_at_ms'] as num?)?.toInt() ?? createdMs;
      final deletedMs = (row['deleted_at_ms'] as num?)?.toInt();
      final encodedPath = Uri.encodeFull(path);
      return CloudFile(
        id: vault ? 'v:$path' : path,
        filename: (row['filename'] ?? path.split('/').last).toString(),
        path: path,
        mimeType: (row['mime_type'] ?? 'application/octet-stream').toString(),
        extension: (row['extension'] ?? '').toString(),
        size: (row['size_bytes'] as num?)?.toInt() ?? 0,
        sha256: row['sha256']?.toString(),
        downloadUrl: 'https://huggingface.co/datasets/$repoId/resolve/main/$encodedPath',
        isVault: vault,
        isDeleted: deleted,
        isFavorite: fav,
        deletedAt: deletedMs != null ? DateTime.fromMillisecondsSinceEpoch(deletedMs) : null,
        createdAt: DateTime.fromMillisecondsSinceEpoch(createdMs),
        modifiedAt: DateTime.fromMillisecondsSinceEpoch(modifiedMs),
      );
    }).toList();
    return (
      items: items,
      hasMore: decoded['hasMore'] == true,
      nextCursorTs: (decoded['nextCursorTs'] as num?)?.toInt(),
      nextCursorId: decoded['nextCursorId']?.toString(),
    );
  }
}
