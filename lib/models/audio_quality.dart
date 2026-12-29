import 'package:flutter/material.dart';

enum AudioQualityType {
  highEfficiency,
  highQuality,
  lossless,
  hiResLossless,
  dolbyAtmos,
  spatialAudio,
}

class AudioQualityInfo {
  final AudioQualityType type;
  final String label;
  final String badgeText;
  final String technicalSpecs;
  final String description;
  final IconData icon;

  const AudioQualityInfo({
    required this.type,
    required this.label,
    required this.badgeText,
    required this.technicalSpecs,
    required this.description,
    required this.icon,
  });

  static AudioQualityInfo detect({
    required String filename,
    required int fileSizeBytes,
    Duration? duration,
    String? customOverride,
  }) {
    final lowerName = filename.toLowerCase();

    // Check custom override if provided
    if (customOverride != null && customOverride.isNotEmpty) {
      for (final val in AudioQualityType.values) {
        if (val.name.toLowerCase() == customOverride.toLowerCase()) {
          return _fromType(val);
        }
      }
    }

    // Check Dolby Atmos / Spatial Audio keyword tags
    if (lowerName.contains('atmos') ||
        lowerName.contains('eac3') ||
        lowerName.contains('ec-3')) {
      return _fromType(AudioQualityType.dolbyAtmos);
    }
    if (lowerName.contains('spatial') ||
        lowerName.contains('binaural') ||
        lowerName.contains('3d audio')) {
      return _fromType(AudioQualityType.spatialAudio);
    }

    // Compute approximate bitrate if duration is available
    final durationSec =
        duration != null && duration.inSeconds > 0 ? duration.inSeconds : 0;
    final int estimatedKbps = durationSec > 0
        ? ((fileSizeBytes * 8) / (durationSec * 1000)).round()
        : 0;

    final ext = lowerName.split('.').last;

    // Lossless formats: FLAC, ALAC, WAV, AIFF
    if (ext == 'flac' || ext == 'alac' || ext == 'wav' || ext == 'aiff') {
      if (estimatedKbps >= 2200 ||
          lowerName.contains('192khz') ||
          lowerName.contains('96khz') ||
          lowerName.contains('24bit') ||
          lowerName.contains('hi-res') ||
          lowerName.contains('hires') ||
          fileSizeBytes > 60 * 1024 * 1024) {
        return _fromType(AudioQualityType.hiResLossless);
      }
      return _fromType(AudioQualityType.lossless);
    }

    // High Quality vs High Efficiency for AAC / MP3 / M4A / OGG / OPUS
    if (estimatedKbps >= 220 ||
        lowerName.contains('320k') ||
        lowerName.contains('256k') ||
        ext == 'm4a' ||
        fileSizeBytes > 8 * 1024 * 1024) {
      return _fromType(AudioQualityType.highQuality);
    }

    // Default to High Efficiency (low data usage)
    return _fromType(AudioQualityType.highEfficiency);
  }

  static AudioQualityInfo _fromType(AudioQualityType type) {
    switch (type) {
      case AudioQualityType.hiResLossless:
        return const AudioQualityInfo(
          type: AudioQualityType.hiResLossless,
          label: 'Hi-Res Lossless',
          badgeText: 'Hi-Res Lossless',
          technicalSpecs: 'ALAC / FLAC up to 24-bit/192 kHz',
          description:
              'Uncompressed studio-quality audio delivering ultra-high resolution clarity up to 24-bit/192 kHz.',
          icon: Icons.hd,
        );

      case AudioQualityType.lossless:
        return const AudioQualityInfo(
          type: AudioQualityType.lossless,
          label: 'Lossless',
          badgeText: 'Lossless',
          technicalSpecs: 'ALAC / FLAC up to 24-bit/48 kHz',
          description:
              'CD and studio-grade lossless audio preserving every detail and frequency of the original recording without compression artifacts.',
          icon: Icons.graphic_eq,
        );

      case AudioQualityType.dolbyAtmos:
        return const AudioQualityInfo(
          type: AudioQualityType.dolbyAtmos,
          label: 'Dolby Atmos',
          badgeText: 'Dolby Atmos',
          technicalSpecs: 'Immersive Multichannel Audio',
          description:
              'Spatial audio places instruments and vocals around you for cinematic depth.',
          icon: Icons.surround_sound,
        );

      case AudioQualityType.spatialAudio:
        return const AudioQualityInfo(
          type: AudioQualityType.spatialAudio,
          label: 'Spatial Audio',
          badgeText: 'Spatial Audio',
          technicalSpecs: 'Binaural 3D Soundstage',
          description:
              'Immersive three-dimensional sound with balanced directional tracking.',
          icon: Icons.headphones,
        );

      case AudioQualityType.highQuality:
        return const AudioQualityInfo(
          type: AudioQualityType.highQuality,
          label: 'High Quality',
          badgeText: 'High Quality',
          technicalSpecs: 'AAC 256 kbps',
          description:
              'Apple Music’s standard advanced audio format, balancing clear sound with smaller files.',
          icon: Icons.high_quality,
        );

      case AudioQualityType.highEfficiency:
        return const AudioQualityInfo(
          type: AudioQualityType.highEfficiency,
          label: 'High Efficiency',
          badgeText: 'High Efficiency',
          technicalSpecs: 'AAC with low data usage',
          description:
              'Streaming optimized for lower data use with intelligent audio processing.',
          icon: Icons.data_saver_on,
        );
    }
  }
}
