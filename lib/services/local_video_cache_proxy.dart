import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'hf_service.dart';

class _ProxyEntry {
  final String key;
  final String originalUrl;
  final String hfToken;
  String resolvedUrl;
  int contentLength;
  String contentType;
  DateTime resolvedAt;
  int lastBlock = 0;
  DateTime lastActivePlaybackAt = DateTime.now();
  bool prefetchActive = false;
  bool cancelPrefetch = false;
  final Set<int> scheduled = <int>{};
  final Set<int> doneBlocks = <int>{};

  _ProxyEntry({
    required this.key,
    required this.originalUrl,
    required this.hfToken,
    required this.resolvedUrl,
    this.contentLength = -1,
    this.contentType = 'video/mp4',
    required this.resolvedAt,
  });
}

/// Lightweight local loopback progressive block-cache HTTP proxy for ExoPlayer.
///
/// - Caches watched/buffered 256 KB blocks on disk (`cdx_vid_proxy/<key>/blk_<n>.bin`).
/// - Skipping back or replaying watched segments serves directly from local disk in 0ms
///   with ZERO re-buffering and ZERO extra mobile data.
/// - Cleanly strips Hugging Face `Authorization` headers when hitting signed CDN / XetHub hosts.
class LocalVideoCacheProxy {
  LocalVideoCacheProxy._();
  static final LocalVideoCacheProxy instance = LocalVideoCacheProxy._();

  static const int _blockSize = 1024 * 1024; // 1 MB blocks reduce HTTP RTT stalls on 4G
  static const int _maxCacheBytes = 2048 * 1024 * 1024; // 2 GB temp cache cap
  static const int _prefetchSpanBlocks = 2; // 2 MB lookahead
  static const int _prefetchWorkers = 1;

  HttpServer? _server;
  int _port = 0;
  Directory? _cacheRoot;
  final Map<String, _ProxyEntry> _entries = {};
  final http.Client _http = http.Client();
  Future<void>? _startFuture;

  Future<void> _ensureStarted() async {
    if (_server != null && _port > 0) return;
    _startFuture ??= () async {
      final tmp = await getTemporaryDirectory();
      _cacheRoot = Directory('${tmp.path}/cdx_vid_proxy');
      // Clear any leftover temp cache from a previous terminated session
      if (await _cacheRoot!.exists()) {
        try {
          await _cacheRoot!.delete(recursive: true);
        } catch (_) {}
      }
      await _cacheRoot!.create(recursive: true);
      _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      _port = _server!.port;
      _server!.listen(_handleRequest, onError: (_) {});
      unawaited(_pruneCacheIfNeeded());
    }();
    await _startFuture;
  }

  /// Registers [originalUrl] and returns a localhost loopback URL for ExoPlayer.
  Future<String> proxyUrlFor({
    required String originalUrl,
    required String hfToken,
    int knownSize = -1,
  }) async {
    if (kIsWeb || originalUrl.isEmpty || originalUrl.startsWith('file://')) {
      return originalUrl;
    }
    try {
      await _ensureStarted();
      final key = sha256.convert(utf8.encode(originalUrl)).toString().substring(0, 24);
      final existing = _entries[key];
      final now = DateTime.now();
      if (existing == null ||
          now.difference(existing.resolvedAt).inMinutes >= 20) {
        final resolved = await HfService.getDirectMediaUrl(
          originalUrl,
          token: hfToken,
        );
        existing?.cancelPrefetch = true;
        _entries[key] = _ProxyEntry(
          key: key,
          originalUrl: originalUrl,
          hfToken: hfToken,
          resolvedUrl: resolved,
          contentLength: knownSize > 0
              ? knownSize
              : (existing?.contentLength ?? -1),
          contentType: existing?.contentType ?? 'video/mp4',
          resolvedAt: now,
        );
      }
      // Only the video being watched is fully cached in the background.
      for (final other in _entries.values) {
        if (other.key != key) other.cancelPrefetch = true;
      }
      final active = _entries[key]!;
      if (knownSize > 0 && active.contentLength <= 0) {
        active.contentLength = knownSize;
      }
      unawaited(_startPrefetch(active));
      return 'http://127.0.0.1:$_port/stream/$key.mp4';
    } catch (e) {
      debugPrint('[LocalVideoCacheProxy] fallback to direct URL: $e');
      return HfService.getDirectMediaUrl(originalUrl, token: hfToken);
    }
  }

  Map<String, String> _headersFor(String url, String hfToken) {
    final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    final isHfMain = host == 'huggingface.co' || host.endsWith('.huggingface.co');
    if (isHfMain && !host.contains('cdn-lfs') && hfToken.isNotEmpty) {
      return {'Authorization': 'Bearer ${hfToken.trim()}'};
    }
    return const <String, String>{};
  }

  Future<File> _blockFile(String key, int blockIndex) async {
    final dir = Directory('${_cacheRoot!.path}/$key');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return File('${dir.path}/b_$blockIndex.bin');
  }

  Future<void> _ensureContentLength(_ProxyEntry entry) async {
    if (entry.contentLength > 0) return;
    try {
      final req = http.Request('GET', Uri.parse(entry.resolvedUrl));
      req.headers.addAll(_headersFor(entry.resolvedUrl, entry.hfToken));
      req.headers['Range'] = 'bytes=0-0';
      final res = await _http.send(req).timeout(const Duration(seconds: 10));
      final cr = res.headers['content-range'] ?? '';
      final m = RegExp(r'/(\d+)$').firstMatch(cr);
      if (m != null) {
        entry.contentLength = int.tryParse(m.group(1)!) ?? -1;
      } else if (res.contentLength != null && res.contentLength! > 1) {
        entry.contentLength = res.contentLength!;
      }
      final ct = res.headers['content-type'];
      if (ct != null && ct.isNotEmpty) entry.contentType = ct;
      await res.stream.drain<void>();
    } catch (_) {}
  }

  /// Stops background full-video caching cleanly.
  void pausePrefetch() {
    for (final e in _entries.values) {
      e.cancelPrefetch = true;
    }
  }

  /// Auto-deletes temporary cached blocks for a specific video after closing it.
  Future<void> clearCacheForUrl(String originalUrl) async {
    if (originalUrl.isEmpty) return;
    final key =
        sha256.convert(utf8.encode(originalUrl)).toString().substring(0, 24);
    final entry = _entries.remove(key);
    entry?.cancelPrefetch = true;
    final root = _cacheRoot;
    if (root == null) return;
    try {
      final dir = Directory('${root.path}/$key');
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } catch (_) {}
  }

  /// Auto-deletes all temporary video cache blocks when exiting the video viewer.
  Future<void> clearAllCache() async {
    for (final e in _entries.values) {
      e.cancelPrefetch = true;
    }
    _entries.clear();
    final root = _cacheRoot;
    if (root == null) return;
    try {
      if (await root.exists()) {
        await for (final ent in root.list(followLinks: false)) {
          try {
            await ent.delete(recursive: true);
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  Future<void> _writeBlockAtomic(File file, List<int> bytes) async {
    final tmp = File('${file.path}.part');
    await tmp.writeAsBytes(bytes, flush: false);
    await tmp.rename(file.path);
  }

  Future<bool> _blockOnDisk(_ProxyEntry entry, int idx) async {
    if (entry.doneBlocks.contains(idx)) return true;
    final f = await _blockFile(entry.key, idx);
    if (await f.exists() && await f.length() > 0) {
      entry.doneBlocks.add(idx);
      return true;
    }
    return false;
  }

  /// Downloads the WHOLE video to the temp cache in the background (3 parallel
  /// 2 MB range requests), starting at the player's current position and
  /// wrapping around, so skipping/rewinding anywhere is instant.
  Future<void> _startPrefetch(_ProxyEntry entry) async {
    if (entry.prefetchActive) {
      entry.cancelPrefetch = false;
      return;
    }
    entry.prefetchActive = true;
    entry.cancelPrefetch = false;
    try {
      await _ensureContentLength(entry);
      final total = entry.contentLength;
      if (total <= 0) return;
      final blocks = (total + _blockSize - 1) ~/ _blockSize;
      var failures = 0;

      Future<void> worker() async {
        // Let ExoPlayer grab initial metadata + first playback buffer uncontested
        await Future.delayed(const Duration(milliseconds: 2500));
        while (!entry.cancelPrefetch && failures < 10) {
          // Yield bandwidth whenever ExoPlayer actively read/sought in the last 1.8s
          final idleMs = DateTime.now()
              .difference(entry.lastActivePlaybackAt)
              .inMilliseconds;
          if (idleMs < 1800) {
            await Future.delayed(Duration(milliseconds: 1800 - idleMs));
            continue;
          }
          int? first;
          for (var i = 0; i < blocks; i++) {
            final b = (entry.lastBlock + i) % blocks;
            if (entry.scheduled.contains(b)) continue;
            if (await _blockOnDisk(entry, b)) continue;
            first = b;
            break;
          }
          if (first == null) break;
          var count = 0;
          while (count < _prefetchSpanBlocks &&
              first + count < blocks &&
              !entry.scheduled.contains(first + count) &&
              !await _blockOnDisk(entry, first + count)) {
            count++;
          }
          if (count == 0) continue;
          for (var k = 0; k < count; k++) {
            entry.scheduled.add(first + k);
          }
          var ok = false;
          try {
            final start = first * _blockSize;
            final end = ((first + count) * _blockSize - 1).clamp(0, total - 1);
            final req = http.Request('GET', Uri.parse(entry.resolvedUrl));
            req.headers.addAll(_headersFor(entry.resolvedUrl, entry.hfToken));
            req.headers['Range'] = 'bytes=$start-$end';
            final res = await _http.send(req).timeout(const Duration(seconds: 20));
            if (res.statusCode == 206 ||
                (res.statusCode == 200 && start == 0)) {
              final bytes = await res.stream
                  .toBytes()
                  .timeout(const Duration(seconds: 60));
              for (var k = 0; k < count; k++) {
                final from = k * _blockSize;
                if (from >= bytes.length) break;
                final to = (from + _blockSize).clamp(0, bytes.length);
                final f = await _blockFile(entry.key, first + k);
                await _writeBlockAtomic(f, bytes.sublist(from, to));
                entry.doneBlocks.add(first + k);
              }
              ok = true;
            } else {
              await res.stream.drain<void>();
            }
          } catch (_) {}
          for (var k = 0; k < count; k++) {
            entry.scheduled.remove(first + k);
          }
          if (!ok) {
            failures++;
            try {
              HfService.invalidateDirectUrl(entry.originalUrl,
                  token: entry.hfToken);
              entry.resolvedUrl = await HfService.getDirectMediaUrl(
                entry.originalUrl,
                token: entry.hfToken,
              );
              entry.resolvedAt = DateTime.now();
            } catch (_) {}
            await Future.delayed(const Duration(milliseconds: 800));
          }
        }
      }

      await Future.wait(List.generate(_prefetchWorkers, (_) => worker()));
    } catch (e) {
      debugPrint('[LocalVideoCacheProxy] prefetch stopped: $e');
    } finally {
      entry.prefetchActive = false;
    }
  }

  Future<Uint8List?> _fetchBlock(_ProxyEntry entry, int blockIndex) async {
    entry.lastBlock = blockIndex;
    entry.lastActivePlaybackAt = DateTime.now();
    final file = await _blockFile(entry.key, blockIndex);

    // Wait briefly (max 300ms) if the gentle background prefetcher is almost done
    // with this exact block; never stall active playback for 5 seconds on slow lines.
    for (var w = 0; w < 6 && entry.scheduled.contains(blockIndex); w++) {
      await Future.delayed(const Duration(milliseconds: 50));
    }

    if (await file.exists()) {
      try {
        final bytes = await file.readAsBytes();
        if (bytes.isNotEmpty) return bytes;
      } catch (_) {}
    }

    final blockStart = blockIndex * _blockSize;
    int blockEnd = blockStart + _blockSize - 1;
    if (entry.contentLength > 0 && blockEnd >= entry.contentLength) {
      blockEnd = entry.contentLength - 1;
    }
    if (entry.contentLength > 0 && blockStart >= entry.contentLength) {
      return Uint8List(0);
    }

    for (int attempt = 0; attempt < 2; attempt++) {
      try {
        final req = http.Request('GET', Uri.parse(entry.resolvedUrl));
        req.headers.addAll(_headersFor(entry.resolvedUrl, entry.hfToken));
        req.headers['Range'] = 'bytes=$blockStart-$blockEnd';
        final res = await _http.send(req).timeout(const Duration(seconds: 15));
        if (res.statusCode == 206 || res.statusCode == 200) {
          if (entry.contentLength <= 0) {
            final cr = res.headers['content-range'] ?? '';
            final m = RegExp(r'/(\d+)$').firstMatch(cr);
            if (m != null) {
              entry.contentLength = int.tryParse(m.group(1)!) ?? -1;
            }
          }
          final bytes = await res.stream.toBytes();
          if (bytes.isNotEmpty) {
            try {
              await _writeBlockAtomic(file, bytes);
              entry.doneBlocks.add(blockIndex);
            } catch (_) {}
            return bytes;
          }
        } else {
          await res.stream.drain<void>();
        }
      } catch (_) {}
      // Refresh signed redirect URL once on failure
      if (attempt == 0) {
        try {
          HfService.invalidateDirectUrl(entry.originalUrl, token: entry.hfToken);
          entry.resolvedUrl = await HfService.getDirectMediaUrl(
            entry.originalUrl,
            token: entry.hfToken,
          );
          entry.resolvedAt = DateTime.now();
        } catch (_) {}
      }
    }
    return null;
  }

  Future<void> _handleRequest(HttpRequest request) async {
    try {
      final segs = request.uri.pathSegments;
      if (segs.length < 2 || segs[0] != 'stream') {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }
      final key = segs[1].replaceAll('.mp4', '');
      final entry = _entries[key];
      if (entry == null) {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }

      await _ensureContentLength(entry);
      final total = entry.contentLength;
      if (total <= 0) {
        request.response.statusCode = HttpStatus.badGateway;
        await request.response.close();
        return;
      }

      int start = 0;
      int end = total - 1;
      bool isPartial = false;

      final rangeHeader = request.headers.value(HttpHeaders.rangeHeader);
      if (rangeHeader != null && rangeHeader.startsWith('bytes=')) {
        isPartial = true;
        final parts = rangeHeader.substring(6).split('-');
        start = int.tryParse(parts[0].trim()) ?? 0;
        if (parts.length > 1 && parts[1].trim().isNotEmpty) {
          end = int.tryParse(parts[1].trim()) ?? (total - 1);
        }
        start = start.clamp(0, total - 1);
        end = end.clamp(start, total - 1);
      }

      final length = end - start + 1;
      request.response.statusCode =
          isPartial ? HttpStatus.partialContent : HttpStatus.ok;
      request.response.headers.set(HttpHeaders.contentTypeHeader, entry.contentType);
      request.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      request.response.headers.set(HttpHeaders.contentLengthHeader, length);
      if (isPartial) {
        request.response.headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes $start-$end/$total',
        );
      }

      if (request.method == 'HEAD') {
        await request.response.close();
        return;
      }

      int cursor = start;
      int blocksSent = 0;
      while (cursor <= end) {
        final blockIdx = cursor ~/ _blockSize;
        final blockBytes = await _fetchBlock(entry, blockIdx);
        if (blockBytes == null || blockBytes.isEmpty) break;
        final offsetInBlock = cursor - (blockIdx * _blockSize);
        if (offsetInBlock >= blockBytes.length) break;
        final remaining = end - cursor + 1;
        final take = remaining < (blockBytes.length - offsetInBlock)
            ? remaining
            : (blockBytes.length - offsetInBlock);
        request.response.add(
          Uint8List.sublistView(blockBytes, offsetInBlock, offsetInBlock + take),
        );
        // Flush immediately on first block and periodically so ExoPlayer never waits
        if (blocksSent == 0 || blocksSent % 2 == 0) {
          await request.response.flush();
        }
        blocksSent++;
        cursor += take;
      }
      await request.response.close();
    } catch (_) {
      try {
        await request.response.close();
      } catch (_) {}
    }
  }

  Future<void> _pruneCacheIfNeeded() async {
    try {
      if (_cacheRoot == null || !await _cacheRoot!.exists()) return;
      final files = <({File file, int size, DateTime modified})>[];
      int total = 0;
      await for (final ent in _cacheRoot!.list(recursive: true, followLinks: false)) {
        if (ent is File) {
          final st = await ent.stat();
          total += st.size;
          files.add((file: ent, size: st.size, modified: st.modified));
        }
      }
      if (total <= _maxCacheBytes) return;
      files.sort((a, b) => a.modified.compareTo(b.modified));
      final activeKeys = _entries.values
          .where((e) => e.prefetchActive)
          .map((e) => e.key)
          .toSet();
      for (final f in files) {
        if (total <= (_maxCacheBytes * 0.75)) break;
        if (activeKeys.any((k) => f.file.path.contains(k))) continue;
        try {
          await f.file.delete();
          total -= f.size;
        } catch (_) {}
      }
    } catch (_) {}
  }
}
