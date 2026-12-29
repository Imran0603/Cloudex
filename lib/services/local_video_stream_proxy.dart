import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// Embedded localhost HTTP Range-caching & parallel read-ahead proxy for
/// high-resolution cloud videos.
///
/// Uses independent per-chunk files on disk (zero concurrent RandomAccessFile
/// race conditions and zero multi-hundred-MB pre-allocation freeze) and
/// verifies chunk 0 readiness before handing the localhost URL to ExoPlayer so
/// any incompatible stream falls back cleanly to direct playback.
class LocalVideoStreamProxy {
  LocalVideoStreamProxy._();
  static final LocalVideoStreamProxy instance = LocalVideoStreamProxy._();

  static const int chunkSize = 2 * 1024 * 1024; // 2 MB blocks
  static const int lookaheadChunks = 8; // 16 MB read-ahead buffer
  static const int maxParallelPrefetch = 2;
  static const int maxCachedEntries = 3;

  HttpServer? _server;
  int _port = 0;
  final Map<String, _ProxyVideoEntry> _entries = {};
  final List<String> _lruOrder = [];

  Future<void> _ensureStarted() async {
    if (_server != null) return;
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _port = _server!.port;
    _server!.listen(_handleRequest, onError: (_) {});
  }

  /// Registers a remote cloud video stream and returns a localhost playback URL,
  /// or `null` if the stream cannot be ranged/probed cleanly (caller falls back
  /// directly to ExoPlayer network playback).
  Future<String?> registerStream({
    required String cacheKey,
    required String remoteUrl,
    required Map<String, String> headers,
    int expectedSize = 0,
    String contentType = 'video/mp4',
  }) async {
    if (kIsWeb) return null;
    await _ensureStarted();

    final id = sha1.convert(cacheKey.codeUnits).toString().substring(0, 16);
    final existing = _entries[id];
    if (existing != null && !existing.disposed && existing.totalSize > 0) {
      existing.remoteUrl = remoteUrl;
      existing.headers = Map<String, String>.from(headers);
      _touchLru(id);
      _schedulePrefetch(existing, 0);
      return 'http://127.0.0.1:$_port/v/$id.mp4';
    }

    // Always probe remote Range support & authoritative size first.
    final probe = await _probeRemote(remoteUrl, headers);
    final int totalSize = probe.totalSize > 0 ? probe.totalSize : expectedSize;
    if (totalSize <= 0 || !probe.supportsRanges) return null;

    final resolvedMime =
        probe.contentType.isNotEmpty ? probe.contentType : contentType;

    final tempDir = await getTemporaryDirectory();
    final entryDir = Directory(
      '${tempDir.path}${Platform.pathSeparator}cdx_vstream${Platform.pathSeparator}$id',
    );
    if (!await entryDir.exists()) {
      await entryDir.create(recursive: true);
    }

    final entry = _ProxyVideoEntry(
      id: id,
      remoteUrl: remoteUrl,
      headers: Map<String, String>.from(headers),
      totalSize: totalSize,
      contentType: resolvedMime,
      dir: entryDir,
    );
    _entries[id] = entry;
    _touchLru(id);
    await _evictOldEntries();

    // Verify chunk 0 downloads quickly; if not, fall back immediately so video never hangs.
    try {
      await _ensureChunk(entry, 0).timeout(const Duration(seconds: 6));
    } catch (_) {
      _entries.remove(id);
      _lruOrder.remove(id);
      unawaited(entry.dispose());
      return null;
    }

    // Warm last chunk (for MP4 moov atom) + forward lookahead in background.
    final lastChunk = (totalSize - 1) ~/ chunkSize;
    if (lastChunk > 0) {
      unawaited(
          _ensureChunk(entry, lastChunk).catchError((_) => entry.chunkFile(lastChunk)));
    }
    _schedulePrefetch(entry, 1);

    return 'http://127.0.0.1:$_port/v/$id.mp4';
  }

  void _touchLru(String id) {
    _lruOrder.remove(id);
    _lruOrder.add(id);
  }

  Future<void> _evictOldEntries() async {
    while (_lruOrder.length > maxCachedEntries) {
      final oldestId = _lruOrder.removeAt(0);
      final old = _entries.remove(oldestId);
      if (old != null) {
        await old.dispose();
      }
    }
  }

  Future<({int totalSize, String contentType, bool supportsRanges})>
      _probeRemote(
    String url,
    Map<String, String> headers,
  ) async {
    final client = http.Client();
    try {
      final req = http.Request('GET', Uri.parse(url))
        ..headers.addAll({...headers, 'Range': 'bytes=0-0'});
      final resp = await client.send(req).timeout(const Duration(seconds: 8));
      int size = 0;
      bool supportsRanges = false;
      final cr = resp.headers['content-range'];
      if (resp.statusCode == 206 && cr != null && cr.contains('/')) {
        size = int.tryParse(cr.split('/').last.trim()) ?? 0;
        supportsRanges = size > 0;
      }
      final ct = resp.headers['content-type'] ?? 'video/mp4';
      try {
        await resp.stream.drain<void>();
      } catch (_) {}
      return (
        totalSize: size,
        contentType: ct,
        supportsRanges: supportsRanges,
      );
    } catch (_) {
      return (totalSize: 0, contentType: 'video/mp4', supportsRanges: false);
    } finally {
      client.close();
    }
  }

  Future<void> _handleRequest(HttpRequest request) async {
    final segments = request.uri.pathSegments;
    if (segments.length < 2 || segments[0] != 'v') {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }

    final id = segments[1].replaceAll(RegExp(r'\.[^.]+$'), '');
    final entry = _entries[id];
    if (entry == null || entry.disposed) {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }

    final total = entry.totalSize;
    int start = 0;
    int end = total - 1;
    bool isPartial = false;

    final rangeHeader = request.headers.value(HttpHeaders.rangeHeader);
    if (rangeHeader != null && rangeHeader.startsWith('bytes=')) {
      final rangeSpec = rangeHeader.substring(6).split(',').first.trim();
      final parts = rangeSpec.split('-');
      if (parts.length == 2) {
        final s = int.tryParse(parts[0].trim());
        final e = int.tryParse(parts[1].trim());
        if (s != null) {
          start = s.clamp(0, total - 1);
          end = (e != null && e >= start)
              ? e.clamp(start, total - 1)
              : (total - 1);
          isPartial = true;
        } else if (e != null && e > 0) {
          start = (total - e).clamp(0, total - 1);
          end = total - 1;
          isPartial = true;
        }
      }
    }

    final contentLength = end - start + 1;
    final res = request.response;
    res.statusCode = isPartial ? HttpStatus.partialContent : HttpStatus.ok;
    res.headers.set(HttpHeaders.contentTypeHeader, entry.contentType);
    res.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
    res.headers.set(HttpHeaders.contentLengthHeader, contentLength);
    if (isPartial) {
      res.headers.set(
        HttpHeaders.contentRangeHeader,
        'bytes $start-$end/$total',
      );
    }

    if (request.method.toUpperCase() == 'HEAD') {
      await res.close();
      return;
    }

    try {
      int pos = start;
      while (pos <= end && !entry.disposed) {
        final chunkIdx = pos ~/ chunkSize;
        final chunkStart = chunkIdx * chunkSize;
        final chunkEnd =
            ((chunkIdx + 1) * chunkSize - 1).clamp(0, total - 1);

        _schedulePrefetch(entry, chunkIdx + 1);

        final chunkFile = await _ensureChunk(entry, chunkIdx);
        if (entry.disposed) break;

        final readStart = pos - chunkStart;
        final readEnd = (end < chunkEnd ? end : chunkEnd) - chunkStart;
        final readLen = readEnd - readStart + 1;

        final raf = await chunkFile.open(mode: FileMode.read);
        try {
          await raf.setPosition(readStart);
          final data = await raf.read(readLen);
          res.add(data);
        } finally {
          await raf.close();
        }
        await res.flush();
        pos = (end < chunkEnd ? end : chunkEnd) + 1;
      }
      await res.flush();
      await res.close();
    } catch (_) {
      try {
        await res.close();
      } catch (_) {}
    }
  }

  void _schedulePrefetch(_ProxyVideoEntry entry, int fromChunk) {
    if (entry.disposed) return;
    final maxChunk = (entry.totalSize - 1) ~/ chunkSize;
    final targetEnd = (fromChunk + lookaheadChunks).clamp(0, maxChunk);
    for (int idx = fromChunk; idx <= targetEnd; idx++) {
      if (entry.downloadedChunks.contains(idx) ||
          entry.inFlightChunks.containsKey(idx)) {
        continue;
      }
      if (entry.inFlightChunks.length >= maxParallelPrefetch) {
        break;
      }
      unawaited(_ensureChunk(entry, idx).catchError((_) => entry.chunkFile(idx)));
    }
  }

  Future<File> _ensureChunk(_ProxyVideoEntry entry, int chunkIdx) {
    final file = entry.chunkFile(chunkIdx);
    if (entry.downloadedChunks.contains(chunkIdx) && file.existsSync()) {
      return Future<File>.value(file);
    }
    final existing = entry.inFlightChunks[chunkIdx];
    if (existing != null) return existing;

    final future = _fetchChunkWithRetry(entry, chunkIdx).whenComplete(() {
      entry.inFlightChunks.remove(chunkIdx);
    });
    entry.inFlightChunks[chunkIdx] = future;
    return future;
  }

  Future<File> _fetchChunkWithRetry(
      _ProxyVideoEntry entry, int chunkIdx) async {
    const maxRetries = 3;
    final start = chunkIdx * chunkSize;
    final end =
        ((chunkIdx + 1) * chunkSize - 1).clamp(start, entry.totalSize - 1);
    final expectedLen = end - start + 1;
    final targetFile = entry.chunkFile(chunkIdx);

    Object? lastErr;
    for (int attempt = 1; attempt <= maxRetries; attempt++) {
      if (entry.disposed) throw Exception('Disposed');
      final client = http.Client();
      try {
        final req = http.Request('GET', Uri.parse(entry.remoteUrl))
          ..headers.addAll({
            ...entry.headers,
            'Range': 'bytes=$start-$end',
            'Connection': 'keep-alive',
          });
        final resp =
            await client.send(req).timeout(const Duration(seconds: 20));
        if (resp.statusCode != 200 && resp.statusCode != 206) {
          try {
            await resp.stream.drain<void>();
          } catch (_) {}
          throw Exception('HTTP ${resp.statusCode}');
        }

        final builder = BytesBuilder(copy: false);
        await for (final data
            in resp.stream.timeout(const Duration(seconds: 20))) {
          if (entry.disposed) throw Exception('Disposed');
          builder.add(data);
        }
        final bytes = builder.takeBytes();
        if (bytes.length < expectedLen) {
          throw Exception('Truncated chunk (${bytes.length}/$expectedLen)');
        }
        if (entry.disposed) throw Exception('Disposed');

        final tmpFile = File('${targetFile.path}.part');
        await tmpFile.writeAsBytes(bytes.sublist(0, expectedLen), flush: true);
        await tmpFile.rename(targetFile.path);
        entry.downloadedChunks.add(chunkIdx);
        return targetFile;
      } catch (e) {
        lastErr = e;
        if (attempt < maxRetries && !entry.disposed) {
          await Future.delayed(Duration(milliseconds: 350 * attempt));
        }
      } finally {
        client.close();
      }
    }
    throw (lastErr ?? Exception('Failed to fetch chunk $chunkIdx'));
  }
}

class _ProxyVideoEntry {
  final String id;
  String remoteUrl;
  Map<String, String> headers;
  final int totalSize;
  final String contentType;
  final Directory dir;

  final Set<int> downloadedChunks = {};
  final Map<int, Future<File>> inFlightChunks = {};
  bool disposed = false;

  _ProxyVideoEntry({
    required this.id,
    required this.remoteUrl,
    required this.headers,
    required this.totalSize,
    required this.contentType,
    required this.dir,
  });

  File chunkFile(int idx) => File('${dir.path}${Platform.pathSeparator}c$idx.bin');

  Future<void> dispose() async {
    disposed = true;
    try {
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } catch (_) {}
  }
}
