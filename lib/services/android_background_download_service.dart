import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Delegates plain Android stream downloads to DownloadManager. Android owns
/// the request, so it can continue while Flutter's activity is closed; once
/// the app resumes, the completed bytes are copied into the normal staging file.
class AndroidBackgroundDownloadService {
  AndroidBackgroundDownloadService._();

  static const MethodChannel _channel =
      MethodChannel('com.bytex.cloudex/audio_player');

  static Future<bool> download({
    required String url,
    required File outputFile,
    required String fileName,
    Map<String, String> headers = const {},
    void Function(double progress, int received, int total)? onProgress,
  }) async {
    if (!Platform.isAndroid || url.isEmpty) return false;
    final transferKey =
        sha256.convert(utf8.encode(outputFile.absolute.path)).toString();
    try {
      final deadline = DateTime.now().add(const Duration(hours: 8));
      while (DateTime.now().isBefore(deadline)) {
        final Map<dynamic, dynamic>? state = await _channel.invokeMapMethod(
          'downloadWithSystemManager',
          {
            'transferKey': transferKey,
            'url': url,
            'fileName': fileName,
            'headers': headers,
          },
        );
        if (state == null) return false;
        final status = state['status']?.toString() ?? 'failed';
        final received = (state['received'] as num?)?.toInt() ?? 0;
        final total = (state['total'] as num?)?.toInt() ?? 0;
        if (total > 0) {
          onProgress?.call((received / total).clamp(0.0, 1.0), received, total);
        }
        if (status == 'complete') {
          final mime = (state['mimeType'] ?? '').toString().toLowerCase();
          if (mime.contains('text/html')) {
            await _forget(transferKey);
            return false;
          }
          final sourcePath = state['path']?.toString() ?? '';
          final source = File(sourcePath);
          if (!await source.exists() || await source.length() == 0) {
            await _forget(transferKey);
            return false;
          }
          await outputFile.parent.create(recursive: true);
          final sink = outputFile.openWrite(mode: FileMode.write);
          try {
            await for (final chunk in source.openRead()) {
              sink.add(chunk);
            }
            await sink.flush();
          } finally {
            await sink.close();
          }
          await _forget(transferKey);
          onProgress?.call(1, await outputFile.length(),
              total > 0 ? total : await outputFile.length());
          return true;
        }
        if (status == 'failed') {
          await _forget(transferKey);
          return false;
        }
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    } on PlatformException catch (error) {
      debugPrint('Android background download unavailable: ${error.code}');
    } catch (_) {}
    return false;
  }

  static Future<void> _forget(String transferKey) async {
    try {
      await _channel.invokeMethod('forgetSystemDownload', {
        'transferKey': transferKey,
      });
    } catch (_) {}
  }
}
