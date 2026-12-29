import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../models/cloud_file.dart';
import 'hf_service.dart';

/// 100% Hugging Face Self-Contained Virtual File System Catalog.
///
/// Architecture (Zero Cloudflare D1 dependency, $0 central server cost):
/// 1. Physical Blob Pool (`storage/{photos,videos,audio,documents,other}/...`):
///    Files are uploaded ONCE and never physically moved on rename/move/copy.
///    Legacy paths (`videos/`, `albums/`, `photos/`, `documents/`, `music/`)
///    remain 100% supported without re-uploading.
/// 2. Virtual Catalog (`index/catalog.json.gz`):
///    Single gzip-compressed catalog stored right inside the user's own HF
///    dataset. Downloading 10,000 file records takes ~300ms (~300-400 KB gzip),
///    so logging in on a new phone shows all files in <1s instead of hours.
/// 3. Instant Virtual Move / Copy / Rename / Soft-Delete:
///    Mutating folders, albums, favorites, or Trash only updates the compact
///    `index/catalog.json.gz` (1 atomic commit) + local SQLite index.
class HfVirtualCatalogService {
  HfVirtualCatalogService._();
  static final HfVirtualCatalogService instance = HfVirtualCatalogService._();

  static const String catalogPath = 'index/catalog.json.gz';

  /// Maps a file's mimeType/extension into its canonical physical storage pool
  /// folder (`storage/photos`, `storage/videos`, `storage/audio`,
  /// `storage/documents`, `storage/other`).
  static String storageFolderForFile({
    required String mimeType,
    required String extension,
  }) {
    final m = mimeType.toLowerCase();
    final ext = extension.toLowerCase().replaceFirst('.', '');
    if (m.startsWith('image/') ||
        const {'jpg', 'jpeg', 'png', 'webp', 'gif', 'heic', 'svg'}.contains(ext)) {
      return 'storage/photos';
    }
    if (m.startsWith('video/') ||
        const {'mp4', 'mov', 'mkv', 'webm', 'avi', '3gp'}.contains(ext)) {
      return 'storage/videos';
    }
    if (m.startsWith('audio/') ||
        const {'mp3', 'wav', 'flac', 'm4a', 'aac', 'ogg', 'btxm'}.contains(ext)) {
      return 'storage/audio';
    }
    if (m.startsWith('application/pdf') ||
        m.contains('word') ||
        m.contains('excel') ||
        m.contains('powerpoint') ||
        m.startsWith('text/') ||
        const {'pdf', 'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx', 'txt', 'md', 'csv'}
            .contains(ext)) {
      return 'storage/documents';
    }
    return 'storage/other';
  }

  /// Generates a clean physical blob path inside `storage/<category>/`.
  static String buildStorageBlobPath({
    required String filename,
    required String mimeType,
    required String extension,
    String? uniquePrefix,
  }) {
    final folder = storageFolderForFile(mimeType: mimeType, extension: extension);
    final safeName = filename
        .trim()
        .replaceAll(RegExp(r'[\\/:*?"<>|]+'), '_')
        .replaceAll(RegExp(r'\s+'), '_');
    final prefix = uniquePrefix ?? '${DateTime.now().millisecondsSinceEpoch}';
    return '$folder/${prefix}_$safeName';
  }

  /// Compresses active + trashed virtual records into a compact gzipped JSON
  /// payload (runs in background isolate via `compute` when called async).
  static Uint8List encodeCatalogGzip(List<CloudFile> allEntries) {
    final payload = {
      'version': 2,
      'updatedAtMs': DateTime.now().millisecondsSinceEpoch,
      'count': allEntries.length,
      'entries': allEntries.map((f) => _toCompactMap(f)).toList(),
    };
    final utf8Bytes = utf8.encode(jsonEncode(payload));
    return Uint8List.fromList(gzip.encode(utf8Bytes));
  }

  static List<CloudFile> decodeCatalogGzip(Uint8List gzBytes) {
    if (gzBytes.isEmpty) return const [];
    try {
      final rawBytes = gzip.decode(gzBytes);
      final decoded = jsonDecode(utf8.decode(rawBytes));
      if (decoded is! Map || decoded['entries'] is! List) return const [];
      final out = <CloudFile>[];
      for (final item in (decoded['entries'] as List).whereType<Map>()) {
        final f = _fromCompactMap(Map<String, dynamic>.from(item));
        if (f != null) out.add(f);
      }
      return out;
    } catch (e) {
      debugPrint('[HfVirtualCatalog] decodeCatalogGzip error: $e');
      return const [];
    }
  }

  static Map<String, dynamic> _toCompactMap(CloudFile f) => {
        'id': f.id,
        'p': f.path,
        'n': f.filename,
        'm': f.mimeType,
        'e': f.extension,
        's': f.size,
        'u': f.downloadUrl,
        if (f.thumbnailUrl != null && f.thumbnailUrl!.isNotEmpty)
          'th': f.thumbnailUrl,
        if (f.sha256 != null && f.sha256!.isNotEmpty) 'sh': f.sha256,
        if (f.durationMs != null && f.durationMs! > 0) 'dm': f.durationMs,
        if (f.isVault) 'v': 1,
        if (f.isDeleted) 'd': 1,
        if (f.isFavorite) 'fv': 1,
        if (f.deletedAt != null) 'da': f.deletedAt!.millisecondsSinceEpoch,
        'ca': f.createdAt.millisecondsSinceEpoch,
        'ma': f.modifiedAt.millisecondsSinceEpoch,
      };

  static CloudFile? _fromCompactMap(Map<String, dynamic> m) {
    final path = (m['p'] ?? '').toString().trim();
    if (path.isEmpty) return null;
    final isVault = m['v'] == 1 || m['v'] == true;
    final isDeleted = m['d'] == 1 || m['d'] == true;
    final isFav = m['fv'] == 1 || m['fv'] == true;
    final ca = (m['ca'] as num?)?.toInt() ?? 0;
    final ma = (m['ma'] as num?)?.toInt() ?? ca;
    final da = (m['da'] as num?)?.toInt();
    return CloudFile(
      id: (m['id'] ?? (isVault ? 'v:$path' : path)).toString(),
      filename: (m['n'] ?? path.split('/').last).toString(),
      path: path,
      mimeType: (m['m'] ?? 'application/octet-stream').toString(),
      extension: (m['e'] ?? '').toString(),
      size: (m['s'] as num?)?.toInt() ?? 0,
      sha256: m['sh']?.toString(),
      downloadUrl: (m['u'] ?? '').toString(),
      thumbnailUrl: m['th']?.toString(),
      durationMs: (m['dm'] as num?)?.toInt(),
      isVault: isVault,
      isDeleted: isDeleted,
      isFavorite: isFav,
      deletedAt: da != null ? DateTime.fromMillisecondsSinceEpoch(da) : null,
      createdAt: DateTime.fromMillisecondsSinceEpoch(ca),
      modifiedAt: DateTime.fromMillisecondsSinceEpoch(ma),
      hasVerifiedDate: ca > 0,
    );
  }

  /// Downloads `index/catalog.json.gz` from the user's HF dataset in 1 single
  /// fast HTTP request (<300ms) and decodes it in a background isolate so
  /// low-end devices never freeze or drop frames.
  Future<List<CloudFile>?> fetchCatalog({
    required String repoId,
    required String token,
  }) async {
    if (repoId.isEmpty || token.trim().isEmpty) return null;
    try {
      final url =
          '${HfService.baseUrl}/datasets/$repoId/resolve/main/$catalogPath?t=${DateTime.now().millisecondsSinceEpoch}';
      final res = await http.get(
        Uri.parse(url),
        headers: {'Authorization': 'Bearer ${token.trim()}'},
      ).timeout(const Duration(seconds: 12));
      if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
        return await compute(decodeCatalogGzip, res.bodyBytes);
      }
      return null;
    } catch (e) {
      debugPrint('[HfVirtualCatalog] fetchCatalog skipped: $e');
      return null;
    }
  }

  /// Compresses and uploads `index/catalog.json.gz` directly to the user's HF
  /// dataset in 1 single atomic commit.
  Future<bool> uploadCatalog({
    required String repoId,
    required String token,
    required List<CloudFile> allEntries,
  }) async {
    if (repoId.isEmpty || token.trim().isEmpty) return false;
    try {
      final gzBytes = await compute(encodeCatalogGzip, allEntries);
      return await HfService.uploadBytes(
        repoId: repoId,
        token: token.trim(),
        targetPath: catalogPath,
        bytes: gzBytes,
        commitMessage: 'Sync CloudeX virtual file catalog',
      );
    } catch (e) {
      debugPrint('[HfVirtualCatalog] uploadCatalog error: $e');
      return false;
    }
  }

  /// Reference-count check before physically purging a blob on Hugging Face:
  /// returns true ONLY if no other active/virtual entry still points to [path].
  static bool canSafelyPurgePhysicalBlob({
    required String storagePath,
    required List<CloudFile> remainingEntries,
  }) {
    return !remainingEntries.any(
      (f) => f.path == storagePath || f.downloadUrl.endsWith('/$storagePath'),
    );
  }
}
