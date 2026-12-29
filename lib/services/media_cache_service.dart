import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:crypto/crypto.dart';
import 'dart:convert';
import 'hf_service.dart';

/// Intelligent Media Cache Service with Automatic LRU (Least Recently Used) Eviction
/// Keeps video playback 100% smooth while protecting phone storage from becoming full.
class MediaCacheService {
  static final MediaCacheService _instance = MediaCacheService._internal();
  factory MediaCacheService() => _instance;
  MediaCacheService._internal();

  /// Maximum cache limit (1.0 GB max). Once exceeded, oldest media files are purged automatically.
  static const int maxCacheSizeBytes = 1024 * 1024 * 1024; // 1 GB
  static const int targetPruneSizeBytes =
      700 * 1024 * 1024; // 700 MB after prune

  final Map<String, Completer<File?>> _activeDownloads = {};

  /// Get cache directory in the system temporary directory
  Future<Directory> get _cacheDir async {
    final tempDir = await getTemporaryDirectory();
    final dir = Directory('${tempDir.path}/bytex_media_cache');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Generate unique deterministic cache filename
  String _cacheFileName(String urlOrPath) {
    final hash = md5.convert(utf8.encode(urlOrPath)).toString();
    final ext = urlOrPath.contains('.')
        ? urlOrPath.split('.').last.split('?').first
        : 'bin';
    return 'media_$hash.$ext';
  }

  /// Check if file is already cached and update its last modified timestamp
  Future<File?> getCachedFile(String urlOrPath, {int? expectedSize}) async {
    try {
      final dir = await _cacheDir;
      final file = File('${dir.path}/${_cacheFileName(urlOrPath)}');
      if (await file.exists()) {
        final length = await file.length();
        if (length > 0) {
          if (expectedSize == null ||
              expectedSize <= 0 ||
              length == expectedSize) {
            // Touch file to mark as recently used (LRU)
            try {
              await file.setLastModified(DateTime.now());
            } catch (_) {}
            return file;
          }
        }
      }
    } catch (e) {
      debugPrint('Error checking media cache: $e');
    }
    return null;
  }

  /// Progressively downloads media into local cache with automatic size management
  Future<File?> getOrDownloadMedia({
    required String downloadUrl,
    required String token,
    int? expectedSize,
    void Function(double progress)? onProgress,
  }) async {
    // 1. Check if already cached
    final cached = await getCachedFile(downloadUrl, expectedSize: expectedSize);
    if (cached != null) {
      onProgress?.call(1.0);
      return cached;
    }

    final key = downloadUrl;
    if (_activeDownloads.containsKey(key)) {
      return _activeDownloads[key]!.future;
    }

    final completer = Completer<File?>();
    _activeDownloads[key] = completer;

    try {
      // Enforce cache cap before downloading new media
      await _enforceCacheLimit();

      final directUrl =
          await HfService.getDirectMediaUrl(downloadUrl, token: token);
      final dir = await _cacheDir;
      final targetFile = File('${dir.path}/${_cacheFileName(downloadUrl)}');
      final tempFile = File('${targetFile.path}.part');

      final request = http.Request('GET', Uri.parse(directUrl));
      if (token.isNotEmpty &&
          !directUrl.contains('amazonaws.com') &&
          !directUrl.contains('cloudfront.net')) {
        request.headers['Authorization'] = 'Bearer ${token.trim()}';
      }

      final response = await http.Client().send(request);

      if (response.statusCode == 200 || response.statusCode == 206) {
        final totalBytes = response.contentLength ?? expectedSize ?? 0;
        int receivedBytes = 0;

        final sink = tempFile.openWrite();

        await response.stream.listen(
          (chunk) {
            sink.add(chunk);
            receivedBytes += chunk.length;
            if (totalBytes > 0 && onProgress != null) {
              onProgress(receivedBytes / totalBytes);
            }
          },
          cancelOnError: true,
        ).asFuture();

        await sink.flush();
        await sink.close();

        if (await tempFile.exists() && await tempFile.length() > 0) {
          if (await targetFile.exists()) {
            await targetFile.delete();
          }
          await tempFile.rename(targetFile.path);
          completer.complete(targetFile);
          _activeDownloads.remove(key);
          return targetFile;
        }
      }

      completer.complete(null);
    } catch (e) {
      debugPrint('MediaCache download failed: $e');
      completer.complete(null);
    } finally {
      _activeDownloads.remove(key);
    }

    return null;
  }

  /// LRU Eviction: Automatically deletes the oldest unused cache files when limit is reached
  Future<void> _enforceCacheLimit() async {
    try {
      final dir = await _cacheDir;
      final files = await dir
          .list()
          .where((e) => e is File && !e.path.endsWith('.part'))
          .cast<File>()
          .toList();

      int totalSize = 0;
      final List<MapEntry<File, DateTime>> fileEntries = [];

      for (final f in files) {
        final stat = await f.stat();
        totalSize += stat.size;
        fileEntries.add(MapEntry(f, stat.modified));
      }

      if (totalSize > maxCacheSizeBytes) {
        // Sort oldest first (Least Recently Used)
        fileEntries.sort((a, b) => a.value.compareTo(b.value));

        for (final entry in fileEntries) {
          try {
            final stat = await entry.key.stat();
            await entry.key.delete();
            totalSize -= stat.size;
            debugPrint('LRU Cache purged: ${entry.key.path}');
            if (totalSize <= targetPruneSizeBytes) break;
          } catch (_) {}
        }
      }
    } catch (e) {
      debugPrint('Error enforcing cache limit: $e');
    }
  }

  /// Calculate total media cache size in bytes
  Future<int> getTotalCacheSizeBytes() async {
    try {
      final dir = await _cacheDir;
      if (!await dir.exists()) return 0;
      final files =
          await dir.list().where((e) => e is File).cast<File>().toList();
      int total = 0;
      for (final f in files) {
        total += await f.length();
      }
      return total;
    } catch (_) {
      return 0;
    }
  }

  /// Get formatted cache size string (e.g. "124.5 MB")
  Future<String> getFormattedCacheSize() async {
    final bytes = await getTotalCacheSizeBytes();
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  /// Clears media cache to immediately free phone storage
  Future<void> clearCache() async {
    try {
      final dir = await _cacheDir;
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } catch (e) {
      debugPrint('Error clearing media cache: $e');
    }
  }
}
