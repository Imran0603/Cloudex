import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class GpuTranscodeOutput {
  final String outputPath;
  final int sizeBytes;
  final int width;
  final int height;
  final int durationMs;
  final String videoEncoder;
  final bool hardwareAccelerated;

  const GpuTranscodeOutput({
    required this.outputPath,
    required this.sizeBytes,
    required this.width,
    required this.height,
    required this.durationMs,
    required this.videoEncoder,
    required this.hardwareAccelerated,
  });
}

class GpuTranscodeProgress {
  final String label;
  final int progress; // 0..100
  final String state; // running | completed | error
  final String? message;

  const GpuTranscodeProgress({
    required this.label,
    required this.progress,
    required this.state,
    this.message,
  });
}

/// On-device Android GPU hardware video transcoder service (Media3 Transformer + MediaCodec).
/// Runs 100% locally on the user's phone GPU with zero Docker or external servers.
class GpuVideoTranscoderService {
  GpuVideoTranscoderService._();
  static final GpuVideoTranscoderService instance =
      GpuVideoTranscoderService._();

  static const MethodChannel _channel =
      MethodChannel('com.bytex.cloudex/gpu_transcoder');
  static const EventChannel _events =
      EventChannel('com.bytex.cloudex/gpu_transcoder_events');

  bool get isSupported => !kIsWeb && Platform.isAndroid;

  static int heightForLabel(String label) {
    switch (label.toLowerCase().trim()) {
      case '1080p':
        return 1080;
      case '720p':
        return 720;
      case '480p':
        return 480;
      case '360p':
        return 360;
      default:
        return 720;
    }
  }

  Stream<GpuTranscodeProgress> get progressStream {
    if (!isSupported) return const Stream.empty();
    return _events.receiveBroadcastStream().map((raw) {
      if (raw is Map) {
        return GpuTranscodeProgress(
          label: (raw['label'] ?? '').toString(),
          progress: (raw['progress'] as num?)?.toInt() ?? 0,
          state: (raw['state'] ?? 'running').toString(),
          message: raw['message']?.toString(),
        );
      }
      return const GpuTranscodeProgress(
        label: '',
        progress: 0,
        state: 'running',
      );
    });
  }

  Future<GpuTranscodeOutput> transcode({
    required String inputPath,
    required String resolutionLabel,
  }) async {
    if (!isSupported) {
      throw UnsupportedError(
          'On-device GPU transcoding is supported on Android devices.');
    }
    final res = await _channel.invokeMethod<dynamic>('transcode', {
      'inputPath': inputPath,
      'targetHeight': heightForLabel(resolutionLabel),
      'label': resolutionLabel,
    });
    if (res is! Map) {
      throw StateError('Unexpected empty response from GPU transcoder.');
    }
    return GpuTranscodeOutput(
      outputPath: (res['outputPath'] ?? '').toString(),
      sizeBytes: (res['sizeBytes'] as num?)?.toInt() ?? 0,
      width: (res['width'] as num?)?.toInt() ?? 0,
      height: (res['height'] as num?)?.toInt() ?? 0,
      durationMs: (res['durationMs'] as num?)?.toInt() ?? 0,
      videoEncoder: (res['videoEncoder'] ?? 'Hardware MediaCodec').toString(),
      hardwareAccelerated: res['hardwareAccelerated'] == true,
    );
  }

  Future<void> cancel() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod('cancel');
    } catch (_) {}
  }
}
