import 'dart:async';
import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/cloud_state.dart';
import '../services/gpu_video_transcoder_service.dart';
import '../services/ota_notification_service.dart';
import '../services/system_notice_service.dart';
import '../theme/app_tokens.dart';

/// Post-video-upload sheet offering On-Device GPU Hardware multi-resolution transcoding
/// (1080p / 720p / 480p / 360p) via Android Media3 + MediaCodec GPU (zero Docker).
class FfmpegResolutionSheet extends StatefulWidget {
  final List<String> uploadedVideoNames;
  final Map<String, String> localPathsByFilename;

  const FfmpegResolutionSheet({
    super.key,
    required this.uploadedVideoNames,
    this.localPathsByFilename = const {},
  });

  static bool isVideoFilename(String name) {
    final ext = name.split('.').last.toLowerCase();
    return const {'mp4', 'mov', 'mkv', 'webm', 'avi', '3gp', 'm4v'}
        .contains(ext);
  }

  static Future<void> promptAfterVideoUpload(
    BuildContext context, {
    required List<String> filenames,
    Map<String, String> localPathsByFilename = const {},
  }) async {
    final videos = filenames.where(isVideoFilename).toList();
    if (videos.isEmpty || !context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      builder: (_) => FfmpegResolutionSheet(
        uploadedVideoNames: videos,
        localPathsByFilename: localPathsByFilename,
      ),
    );
  }

  @override
  State<FfmpegResolutionSheet> createState() => _FfmpegResolutionSheetState();
}

class _FfmpegResolutionSheetState extends State<FfmpegResolutionSheet> {
  final Set<String> _selected = <String>{'720p', '480p', '360p'};
  bool _processing = false;
  bool _cancelled = false;
  String _statusLine = '';
  double _overallProgress = 0.0;
  String? _error;
  StreamSubscription<GpuTranscodeProgress>? _progressSub;

  @override
  void dispose() {
    _progressSub?.cancel();
    super.dispose();
  }

  String _variantFilename(String originalName, String res) {
    final dot = originalName.lastIndexOf('.');
    final base = dot > 0 ? originalName.substring(0, dot) : originalName;
    return '${base}_$res.mp4';
  }

  Future<void> _startOnDeviceGpuTranscode() async {
    if (_selected.isEmpty) return;
    final gpu = GpuVideoTranscoderService.instance;
    if (!gpu.isSupported) {
      setState(() {
        _error = 'Pemprosesan GPU peranti hanya disokong pada peranti Android.';
      });
      return;
    }

    final cloudState = Provider.of<CloudState>(context, listen: false);
    final resList = ['1080p', '720p', '480p', '360p']
        .where(_selected.contains)
        .toList();
    final totalSteps = widget.uploadedVideoNames.length * resList.length;
    int completedSteps = 0;

    setState(() {
      _processing = true;
      _cancelled = false;
      _error = null;
      _overallProgress = 0.0;
      _statusLine = 'Memulakan enjin GPU peranti...';
    });

    _progressSub?.cancel();
    _progressSub = gpu.progressStream.listen((evt) {
      if (!mounted || !_processing) return;
      final stepFrac = (evt.progress.clamp(0, 100) / 100.0) * 0.85;
      setState(() {
        _overallProgress =
            ((completedSteps + stepFrac) / totalSteps).clamp(0.0, 1.0);
        if (evt.state == 'running') {
          _statusLine = 'GPU Transcoding ${evt.label} · ${evt.progress}%';
        }
      });
    });

    int uploadedCount = 0;
    try {
      for (final name in widget.uploadedVideoNames) {
        if (_cancelled) break;
        final localPath = widget.localPathsByFilename[name];
        if (localPath == null || !File(localPath).existsSync()) {
          throw StateError(
              'Fail sumber tempatan untuk "$name" tidak ditemui pada peranti.');
        }

        for (final res in resList) {
          if (_cancelled) break;
          setState(() {
            _statusLine = 'Memproses $res pada GPU peranti...';
          });
          final out = await gpu.transcode(
            inputPath: localPath,
            resolutionLabel: res,
          );
          if (_cancelled) {
            try {
              File(out.outputPath).deleteSync();
            } catch (_) {}
            break;
          }

          final variantName = _variantFilename(name, res);
          if (mounted) {
            setState(() {
              _statusLine = 'Memuat naik $variantName ke Cloud...';
              _overallProgress =
                  ((completedSteps + 0.90) / totalSteps).clamp(0.0, 1.0);
            });
          }

          final outFile = File(out.outputPath);
          try {
            await cloudState.uploadFile(file: outFile, filename: variantName);
            uploadedCount++;
          } finally {
            try {
              if (outFile.existsSync()) outFile.deleteSync();
            } catch (_) {}
          }

          completedSteps++;
          if (mounted) {
            setState(() {
              _overallProgress = (completedSteps / totalSteps).clamp(0.0, 1.0);
            });
          }
        }
      }

      if (!mounted) return;
      await _progressSub?.cancel();
      Navigator.pop(context);
      if (!_cancelled && uploadedCount > 0) {
        SystemNoticeService.instance.show(
          'GPU selesai ($uploadedCount versi ${resList.join(', ')}) dimuat naik.',
          type: SystemNoticeType.success,
        );
        OtaNotificationService.showCloudNotification(
          title: 'GPU Video Optimization Complete',
          body: '$uploadedCount multi-resolution video(s) saved to CloudeX.',
        );
      }
    } catch (e) {
      if (!mounted) return;
      await _progressSub?.cancel();
      if (_cancelled) {
        Navigator.pop(context);
        return;
      }
      setState(() {
        _processing = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _cancelTranscode() async {
    _cancelled = true;
    await GpuVideoTranscoderService.instance.cancel();
    if (mounted) {
      Navigator.pop(context);
      SystemNoticeService.instance.show(
        'GPU transcoding dibatalkan.',
        type: SystemNoticeType.info,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final accent = palette.primaryAccent;
    final count = widget.uploadedVideoNames.length;
    final titleText = count == 1
        ? widget.uploadedVideoNames.first
        : '$count videos uploaded';

    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
        decoration: BoxDecoration(
          color: palette.primarySurface,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: palette.border),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: palette.mutedText.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    CupertinoIcons.bolt_fill,
                    color: accent,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Optimize Video (Device GPU)',
                        style: TextStyle(
                          color: palette.primaryText,
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        titleText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.mutedText,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: const Color(0xFF10B981).withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(999),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    CupertinoIcons.checkmark_shield_fill,
                    color: Color(0xFF10B981),
                    size: 13,
                  ),
                  SizedBox(width: 5),
                  Text(
                    'Hardware GPU MediaCodec · Tanpa Docker',
                    style: TextStyle(
                      color: Color(0xFF10B981),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Jana pelbagai resolusi terus menggunakan GPU telefon anda supaya video lancar dimainkan walaupun talian perlahan.',
              style: TextStyle(
                color: palette.secondaryText,
                fontSize: 13.5,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final r in const ['1080p', '720p', '480p', '360p'])
                  ChoiceChip(
                    label: Text(r),
                    selected: _selected.contains(r),
                    selectedColor: accent.withValues(alpha: 0.18),
                    labelStyle: TextStyle(
                      color: _selected.contains(r)
                          ? accent
                          : palette.primaryText,
                      fontWeight: FontWeight.w600,
                    ),
                    side: BorderSide(
                      color: _selected.contains(r) ? accent : palette.border,
                    ),
                    onSelected: _processing
                        ? null
                        : (val) {
                            setState(() {
                              if (val) {
                                _selected.add(r);
                              } else if (_selected.length > 1) {
                                _selected.remove(r);
                              }
                            });
                          },
                  ),
              ],
            ),
            if (_processing) ...[
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: _overallProgress > 0 ? _overallProgress : null,
                  minHeight: 6,
                  backgroundColor: palette.border,
                  valueColor: AlwaysStoppedAnimation<Color>(accent),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _statusLine,
                style: TextStyle(
                  color: palette.secondaryText,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppSemanticColors.error.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  _error!,
                  style: const TextStyle(
                    color: AppSemanticColors.error,
                    fontSize: 12.5,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _processing
                        ? _cancelTranscode
                        : () => Navigator.pop(context),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: palette.secondaryText,
                      side: BorderSide(color: palette.border),
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: Text(_processing ? 'Cancel' : 'Keep Original'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: ElevatedButton(
                    onPressed:
                        _processing ? null : _startOnDeviceGpuTranscode,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: _processing
                        ? Text(
                            '${(_overallProgress * 100).round()}% GPU...',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          )
                        : Text('Convert on GPU (${_selected.length} res)'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
