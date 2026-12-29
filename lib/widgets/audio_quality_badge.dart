import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../models/audio_quality.dart';
import '../models/cloud_file.dart';
import '../models/song_profile.dart';

class AudioQualityBadge extends StatelessWidget {
  final AudioQualityInfo qualityInfo;
  final bool compact;
  final ValueChanged<String?>? onOverrideSelected;

  AudioQualityBadge({
    super.key,
    AudioQualityInfo? qualityInfo,
    CloudFile? file,
    SongProfile? profile,
    this.compact = false,
    this.onOverrideSelected,
  }) : qualityInfo = qualityInfo ??
            AudioQualityInfo.detect(
              filename: file?.filename ?? 'song.mp3',
              fileSizeBytes: file?.size ?? 0,
              duration: file?.duration != null
                  ? Duration(seconds: file!.duration!)
                  : null,
              customOverride: profile?.audioQualityOverride,
            );

  void _showQualityModal(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
        decoration: BoxDecoration(
          color: const Color(0xFF16151D),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(bottom: 20),
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white.withValues(alpha: 0.20)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(qualityInfo.icon, size: 16, color: Colors.white),
                  const SizedBox(width: 6),
                  Text(
                    qualityInfo.badgeText,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                      letterSpacing: -0.2,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              qualityInfo.technicalSpecs,
              style: const TextStyle(
                color: Color(0xFFC084FC),
                fontWeight: FontWeight.w600,
                fontSize: 15,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              qualityInfo.description,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 13,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              child: CupertinoButton(
                color: const Color(0xFFA855F7),
                borderRadius: BorderRadius.circular(14),
                child: const Text('Close',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                onPressed: () => Navigator.pop(ctx),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => _showQualityModal(context),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 7 : 9,
          vertical: compact ? 2 : 3,
        ),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              qualityInfo.icon,
              size: compact ? 11 : 12,
              color: Colors.white70,
            ),
            const SizedBox(width: 4),
            Text(
              qualityInfo.badgeText,
              style: TextStyle(
                color: Colors.white,
                fontSize: compact ? 9.5 : 10.5,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.1,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
