import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_video_thumbnail_plus/flutter_video_thumbnail_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';
import 'hf_service.dart';
import 'local_video_cache_proxy.dart';
import 'media_cache_service.dart';

class ExtractedVideoInfo {
  final int durationMs;
  final int width;
  final int height;
  final double aspectRatio;
  final String? thumbnailPath;

  const ExtractedVideoInfo({
    required this.durationMs,
    required this.width,
    required this.height,
    required this.aspectRatio,
    this.thumbnailPath,
  });
}

/// Video Metadata & Real Thumbnail Generator
/// Extracts actual non-black video frame thumbnails and precise playback durations (`durationMs`).
class VideoMetadataService {
  static final VideoMetadataService _instance =
      VideoMetadataService._internal();
  factory VideoMetadataService() => _instance;
  VideoMetadataService._internal();

  final Map<String, String> _thumbnailCache = {};
  final Map<String, int> _durationMsCache = {};
  final Map<String, Future<String?>> _inFlightThumbnails = {};
  final Map<String, Future<int?>> _inFlightDurations = {};

  Future<void> _durationQueue = Future<void>.value();
  Future<void> _thumbQueue = Future<void>.value();
  bool _diskIndexWarmed = false;

  /// Pre-indexes all previously extracted thumbnails on disk into memory so
  /// VideoThumbnailWidget renders them synchronously on Frame 1 at app open.
  Future<void> warmDiskCacheIndex() async {
    if (_diskIndexWarmed || kIsWeb) return;
    _diskIndexWarmed = true;
    try {
      final supportDir = await getApplicationSupportDirectory();
      final dir = Directory('${supportDir.path}/bytex_video_thumbs');
      if (!await dir.exists()) return;
      await for (final ent in dir.list(followLinks: false)) {
        if (ent is File && ent.path.endsWith('.jpg')) {
          final name = ent.uri.pathSegments.last;
          final key = name.substring(0, name.length - 4);
          if (key.isNotEmpty) {
            _thumbnailCache[key] = ent.path;
          }
        }
      }
    } catch (_) {}
  }

  /// Synchronous 0ms lookup for already-indexed video thumbnails.
  String? getCachedThumbnailSync({
    required String videoUrl,
    String? mediaId,
    int revision = 1,
  }) {
    if (videoUrl.isEmpty) return null;
    final key = _stableKey(videoUrl: videoUrl, mediaId: mediaId, revision: revision);
    return _thumbnailCache[key];
  }

  String _stableKey({
    required String videoUrl,
    String? mediaId,
    int revision = 1,
  }) {
    if (mediaId != null && mediaId.isNotEmpty) {
      final safe = mediaId.replaceAll(RegExp(r'[^A-Za-z0-9_\-]'), '_');
      return '${safe}_r$revision';
    }
    // Deterministic SHA-256 hash (Dart String.hashCode changes every app launch!)
    final digest = sha256.convert(utf8.encode(videoUrl)).toString().substring(0, 20);
    return '${digest}_r$revision';
  }

  Future<File> _persistentThumbFile(String key) async {
    final supportDir = await getApplicationSupportDirectory();
    final dir = Directory('${supportDir.path}/bytex_video_thumbs');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return File('${dir.path}/$key.jpg');
  }

  /// Validates an extracted thumbnail image and returns a brightness/contrast score.
  /// Returns `-1` if the image is invalid/corrupted; scores `< 12.0` indicate a nearly black frame.
  @visibleForTesting
  static Future<double> evaluateFrameScore(Uint8List bytes) async {
    if (bytes.length < 128) return -1;
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final img = frame.image;
      final w = img.width;
      final h = img.height;
      if (w <= 0 || h <= 0) {
        img.dispose();
        codec.dispose();
        return -1;
      }
      final byteData = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      img.dispose();
      codec.dispose();
      if (byteData == null || byteData.lengthInBytes < 4) return -1;

      final data = byteData.buffer.asUint8List();
      final totalPixels = data.lengthInBytes ~/ 4;
      final step = totalPixels > 400 ? totalPixels ~/ 400 : 1;
      double sumLuma = 0;
      double minLuma = 255;
      double maxLuma = 0;
      int samples = 0;

      for (int p = 0; p < totalPixels; p += step) {
        final idx = p * 4;
        final r = data[idx];
        final g = data[idx + 1];
        final b = data[idx + 2];
        final luma = 0.299 * r + 0.587 * g + 0.114 * b;
        sumLuma += luma;
        if (luma < minLuma) minLuma = luma;
        if (luma > maxLuma) maxLuma = luma;
        samples++;
      }
      if (samples == 0) return -1;
      final mean = sumLuma / samples;
      final range = maxLuma - minLuma;
      // Combine mean brightness and contrast spread so pure black/flat frames score very low
      return mean * 0.6 + range * 0.4;
    } catch (_) {
      return -1;
    }
  }

  /// Candidate timestamps (ms) avoiding out-of-bounds seeks on short videos and black opening frames.
  @visibleForTesting
  static List<int> candidateTimestampsMs({int? durationMs, int? preferredTimeMs}) {
    if (preferredTimeMs != null && preferredTimeMs >= 0) {
      return [preferredTimeMs];
    }
    if (durationMs != null && durationMs > 0) {
      final raw = <int>[
        if (durationMs > 2000) 1000,
        (durationMs * 0.25).round(),
        (durationMs * 0.50).round(),
        if (durationMs > 300) 200,
        0,
      ];
      return raw
          .map((t) => t.clamp(0, durationMs > 100 ? durationMs - 50 : 0))
          .toSet()
          .toList();
    }
    return const [1500, 3500, 6000, 500, 0];
  }

  /// Extracts real non-black thumbnail file path for a remote or local video.
  Future<String?> getThumbnailPath({
    required String videoUrl,
    String token = '',
    int? timeMs,
    String? mediaId,
    int revision = 1,
    int? knownDurationMs,
  }) async {
    if (videoUrl.isEmpty) return null;
    final key = _stableKey(videoUrl: videoUrl, mediaId: mediaId, revision: revision);

    final cachedPath = _thumbnailCache[key];
    if (cachedPath != null && await File(cachedPath).exists()) {
      return cachedPath;
    }

    // Check persistent disk cache BEFORE any network or frame extraction!
    try {
      final diskFile = await _persistentThumbFile(key);
      if (await diskFile.exists() && await diskFile.length() > 128) {
        _thumbnailCache[key] = diskFile.path;
        return diskFile.path;
      }
    } catch (_) {}

    if (_inFlightThumbnails.containsKey(key)) {
      return _inFlightThumbnails[key];
    }

    // Serialize thumbnail extraction so opening Albums / Private Vault with
    // dozens of videos never exhausts Android RAM or hardware video decoders.
    final completer = Completer<String?>();
    _inFlightThumbnails[key] = completer.future;
    _thumbQueue = _thumbQueue.catchError((_) {}).then((_) async {
      try {
        final result = await _extractThumbnailInternal(
          key: key,
          videoSource: videoUrl,
          isLocalFile: false,
          token: token,
          timeMs: timeMs,
          knownDurationMs: knownDurationMs,
        );
        if (!completer.isCompleted) completer.complete(result);
      } catch (_) {
        if (!completer.isCompleted) completer.complete(null);
      } finally {
        _inFlightThumbnails.remove(key);
      }
    });
    return completer.future;
  }

  Future<String?> _extractThumbnailInternal({
    required String key,
    required String videoSource,
    required bool isLocalFile,
    String token = '',
    int? timeMs,
    int? knownDurationMs,
  }) async {
    try {
      final tempDir = await getTemporaryDirectory();
      final thumbDir = Directory('${tempDir.path}/bytex_video_thumbs/$key');
      if (!await thumbDir.exists()) {
        await thumbDir.create(recursive: true);
      }

      final cachedVideo = isLocalFile
          ? File(videoSource)
          : await MediaCacheService().getCachedFile(videoSource);
      final bool useLocalCache = cachedVideo != null && await cachedVideo.exists();

      final resolvedSource = useLocalCache
          ? cachedVideo.path
          : await HfService.getDirectMediaUrl(videoSource, token: token);
      final resolvedHost = Uri.tryParse(resolvedSource)?.host.toLowerCase() ?? '';
      final isHfMainHost = resolvedHost == 'huggingface.co' ||
          (resolvedHost.endsWith('.huggingface.co') &&
              !resolvedHost.contains('cdn-lfs'));
      // NEVER send HF Authorization header to signed CDN / XetHub / S3 hosts
      // (xethub.hf.co, cdn-lfs-*.hf.co, amazonaws.com, cloudfront.net) or they return 400/403!
      final headers = !useLocalCache && token.isNotEmpty && isHfMainHost
          ? {'Authorization': 'Bearer ${token.trim()}'}
          : const <String, String>{};

      final candidates = candidateTimestampsMs(
        durationMs: knownDurationMs,
        preferredTimeMs: timeMs,
      );

      Future<String?> tryExtractFromSource(
        String source,
        Map<String, String> reqHeaders,
      ) async {
        String? bestPath;
        double bestScore = -1;
        for (final ts in candidates) {
          try {
            final thumbPath = await FlutterVideoThumbnailPlus.thumbnailFile(
              video: source,
              thumbnailPath: thumbDir.path,
              imageFormat: ImageFormat.jpeg,
              maxHeight: 420,
              maxWidth: 420,
              quality: 85,
              timeMs: ts,
              headers: reqHeaders,
            );
            if (thumbPath == null) continue;
            final f = File(thumbPath);
            if (!await f.exists()) continue;
            final bytes = await f.readAsBytes();
            final score = await evaluateFrameScore(bytes);
            if (score > bestScore) {
              bestScore = score;
              bestPath = thumbPath;
            }
            if (score >= 16.0) break;
          } catch (e) {
            debugPrint('Thumbnail attempt at ${ts}ms failed: $e');
          }
        }
        // Reject completely black frames (score < 4.5) so they are never permanently cached
        if (bestScore < 4.5) return null;
        return bestPath;
      }

      String? bestPath = await tryExtractFromSource(resolvedSource, headers);
      // If direct remote HTTPS fails (e.g. Android MediaMetadataRetriever TLS/redirect
      // or moov-at-end hiccup), retry through LocalVideoCacheProxy (clean localhost HTTP range).
      if (bestPath == null && !useLocalCache && !kIsWeb) {
        try {
          final proxyUrl = await LocalVideoCacheProxy.instance.proxyUrlFor(
            originalUrl: videoSource,
            hfToken: token,
          );
          if (proxyUrl.startsWith('http://127.0.0.1:')) {
            bestPath = await tryExtractFromSource(proxyUrl, const {});
          }
        } catch (_) {}
      }
      // Do NOT download entire multi-hundred-MB cloud videos just to build a
      // grid thumbnail (prevents OOM force-closes & huge mobile data spikes).

      if (bestPath != null && await File(bestPath).exists()) {
        // Save permanently to ApplicationSupportDirectory so future launches load in <5ms
        try {
          final diskFile = await _persistentThumbFile(key);
          await File(bestPath).copy(diskFile.path);
          _thumbnailCache[key] = diskFile.path;
          return diskFile.path;
        } catch (_) {
          _thumbnailCache[key] = bestPath;
          return bestPath;
        }
      }
    } catch (e) {
      debugPrint('Error generating video thumbnail for $videoSource: $e');
    }
    return null;
  }

  /// Background pre-warmer: proactively populates disk-cached thumbnails for
  /// the newest videos so Gallery & Library render instantaneously on open.
  Future<void> prewarmMissingThumbnails(
    List<({String url, String? mediaId, int revision, int? durationMs})> videos, {
    required String token,
    int limit = 16,
  }) async {
    if (kIsWeb || videos.isEmpty) return;
    await warmDiskCacheIndex();
    int count = 0;
    for (final v in videos) {
      if (count >= limit) break;
      if (v.url.isEmpty) continue;
      final existing = getCachedThumbnailSync(
        videoUrl: v.url,
        mediaId: v.mediaId,
        revision: v.revision,
      );
      if (existing != null) continue;
      count++;
      try {
        await getThumbnailPath(
          videoUrl: v.url,
          token: token,
          mediaId: v.mediaId,
          revision: v.revision,
          knownDurationMs: v.durationMs,
        );
      } catch (_) {}
    }
  }

  /// Extracts local video metadata (`durationMs`, dimensions, aspect ratio) and a validated non-black thumbnail.
  Future<ExtractedVideoInfo?> extractLocalVideoInfo(
    File localFile, {
    String? mediaId,
    int revision = 1,
  }) async {
    if (!await localFile.exists()) return null;
    VideoPlayerController? controller;
    int durationMs = 0;
    int width = 0;
    int height = 0;

    try {
      controller = VideoPlayerController.file(localFile);
      await controller.initialize().timeout(const Duration(seconds: 12));
      durationMs = controller.value.duration.inMilliseconds;
      width = controller.value.size.width.round();
      height = controller.value.size.height.round();
    } catch (e) {
      debugPrint('Local video metadata extraction failed: $e');
    } finally {
      try {
        await controller?.dispose();
      } catch (_) {}
    }

    final aspectRatio =
        (width > 0 && height > 0) ? (width / height) : 0.0;
    final key = _stableKey(
      videoUrl: localFile.path,
      mediaId: mediaId,
      revision: revision,
    );
    final thumbPath = await _extractThumbnailInternal(
      key: key,
      videoSource: localFile.path,
      isLocalFile: true,
      knownDurationMs: durationMs > 0 ? durationMs : null,
    );

    if (durationMs > 0) {
      _durationMsCache[key] = durationMs;
    }

    return ExtractedVideoInfo(
      durationMs: durationMs,
      width: width,
      height: height,
      aspectRatio: aspectRatio,
      thumbnailPath: thumbPath,
    );
  }

  /// Gets precise duration in milliseconds (`durationMs`), queued sequentially to avoid MediaCodec exhaustion.
  Future<int?> getRealDurationMs({
    required String videoUrl,
    String token = '',
    String? mediaId,
    int revision = 1,
  }) async {
    if (videoUrl.isEmpty) return null;
    final key = _stableKey(videoUrl: videoUrl, mediaId: mediaId, revision: revision);

    if (_durationMsCache.containsKey(key)) {
      return _durationMsCache[key];
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final savedDur = prefs.getInt('bytex_video_dur_$key');
      if (savedDur != null && savedDur > 0) {
        _durationMsCache[key] = savedDur;
        return savedDur;
      }
    } catch (_) {}

    if (_inFlightDurations.containsKey(key)) {
      return _inFlightDurations[key];
    }

    final completer = Completer<int?>();
    _inFlightDurations[key] = completer.future;

    _durationQueue = _durationQueue.then((_) async {
      VideoPlayerController? controller;
      try {
        final cached = await MediaCacheService().getCachedFile(videoUrl);
        if (cached != null && await cached.exists()) {
          controller = VideoPlayerController.file(cached);
        } else {
          final directUrl =
              await HfService.getDirectMediaUrl(videoUrl, token: token);
          final headers = token.isNotEmpty &&
                  !directUrl.contains('amazonaws.com') &&
                  !directUrl.contains('cloudfront.net')
              ? {'Authorization': 'Bearer ${token.trim()}'}
              : null;

          controller = VideoPlayerController.networkUrl(
            Uri.parse(directUrl),
            httpHeaders: headers ?? {},
          );
        }
        await controller.initialize().timeout(const Duration(seconds: 12));
        final durMs = controller.value.duration.inMilliseconds;
        if (durMs > 0) {
          _durationMsCache[key] = durMs;
          try {
            final prefs = await SharedPreferences.getInstance();
            await prefs.setInt('bytex_video_dur_$key', durMs);
          } catch (_) {}
          completer.complete(durMs);
          return;
        }
        completer.complete(null);
      } catch (e) {
        debugPrint('Error getting video durationMs: $e');
        if (!completer.isCompleted) completer.complete(null);
      } finally {
        _inFlightDurations.remove(key);
        try {
          await controller?.dispose();
        } catch (_) {}
      }
    });

    return completer.future;
  }

  /// Backward-compatible helper returning duration in seconds.
  Future<int?> getRealDurationSeconds({
    required String videoUrl,
    String token = '',
    String? mediaId,
    int revision = 1,
  }) async {
    final ms = await getRealDurationMs(
      videoUrl: videoUrl,
      token: token,
      mediaId: mediaId,
      revision: revision,
    );
    if (ms == null || ms <= 0) return null;
    return (ms / 1000).round().clamp(1, 864000);
  }

  /// Invalidates cached thumbnail & duration for a specific media item (e.g. after video content replacement).
  Future<void> invalidateMediaCache({
    required String videoUrl,
    String? mediaId,
    int revision = 1,
  }) async {
    final key = _stableKey(videoUrl: videoUrl, mediaId: mediaId, revision: revision);
    _thumbnailCache.remove(key);
    _durationMsCache.remove(key);
    try {
      final tempDir = await getTemporaryDirectory();
      final thumbDir = Directory('${tempDir.path}/bytex_video_thumbs/$key');
      if (await thumbDir.exists()) {
        await thumbDir.delete(recursive: true);
      }
    } catch (_) {}
  }

  /// Clears in-memory and on-disk video thumbnail/duration caches (used on storage reset).
  Future<void> clearCache() async {
    _thumbnailCache.clear();
    _durationMsCache.clear();
    _inFlightThumbnails.clear();
    _inFlightDurations.clear();
    try {
      final tempDir = await getTemporaryDirectory();
      final thumbDir = Directory('${tempDir.path}/bytex_video_thumbs');
      if (await thumbDir.exists()) {
        await thumbDir.delete(recursive: true);
      }
    } catch (e) {
      debugPrint('Error clearing video metadata cache: $e');
    }
  }
}
