import 'dart:convert';
import 'package:flutter/material.dart';

/// Single video clip segment with start and end times in milliseconds
class VideoSegment {
  final int startMs;
  final int endMs;

  const VideoSegment({required this.startMs, required this.endMs});

  int get durationMs => (endMs - startMs).clamp(0, 99999999);

  Map<String, dynamic> toJson() => {
        'startMs': startMs,
        'endMs': endMs,
      };

  factory VideoSegment.fromJson(Map<String, dynamic> json) => VideoSegment(
        startMs: (json['startMs'] as num?)?.toInt() ?? 0,
        endMs: (json['endMs'] as num?)?.toInt() ?? 0,
      );

  @override
  String toString() => '[$startMs ms - $endMs ms]';
}

/// Model representing custom song profile and metadata in Bytex Music Studio.
class SongProfile {
  final String fileId;
  final String title;
  final String artist;
  final String album;
  final String genre;
  final String year;
  final String? coverPath; // Local file path of custom album cover
  final String? coverUrl; // Remote URL if available
  final String? videoPath; // Local file path of custom music video / Canvas
  final String? videoUrl; // Remote video URL if available
  final int?
      videoStartMs; // Primary/legacy start time for trimmed video segment (ms)
  final int?
      videoEndMs; // Primary/legacy end time for trimmed video segment (ms)
  final List<VideoSegment>?
      videoSegments; // Multi-segment trimmed list (cantum banyak-banyak)
  final String? audioQualityOverride; // Optional manual audio quality override
  final Color primaryColor;
  final Color secondaryColor;
  final DateTime updatedAt;

  const SongProfile({
    required this.fileId,
    required this.title,
    this.artist = 'Unknown Artist',
    this.album = 'Unknown Album',
    this.genre = '',
    this.year = '',
    this.coverPath,
    this.coverUrl,
    this.videoPath,
    this.videoUrl,
    this.videoStartMs,
    this.videoEndMs,
    this.videoSegments,
    this.audioQualityOverride,
    this.primaryColor =
        const Color(0xFFA855F7), // Apple Music-inspired purple default
    this.secondaryColor = const Color(0xFF3B82F6), // Blue default
    required this.updatedAt,
  });

  bool get hasCover =>
      (coverPath != null && coverPath!.isNotEmpty) ||
      (coverUrl != null && coverUrl!.isNotEmpty);
  bool get hasVideo =>
      (videoPath != null && videoPath!.isNotEmpty) ||
      (videoUrl != null && videoUrl!.isNotEmpty);

  /// Returns active video segments. If multiple segments exist, returns them.
  /// If only single start/end was defined, returns a single-item segment list.
  List<VideoSegment> get effectiveVideoSegments {
    if (videoSegments != null && videoSegments!.isNotEmpty) {
      return videoSegments!;
    }
    if (videoStartMs != null &&
        videoEndMs != null &&
        videoEndMs! > videoStartMs!) {
      return [VideoSegment(startMs: videoStartMs!, endMs: videoEndMs!)];
    }
    return const [];
  }

  SongProfile copyWith({
    String? fileId,
    String? title,
    String? artist,
    String? album,
    String? genre,
    String? year,
    String? coverPath,
    String? coverUrl,
    String? videoPath,
    String? videoUrl,
    int? videoStartMs,
    int? videoEndMs,
    List<VideoSegment>? videoSegments,
    String? audioQualityOverride,
    Color? primaryColor,
    Color? secondaryColor,
    DateTime? updatedAt,
  }) {
    return SongProfile(
      fileId: fileId ?? this.fileId,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      genre: genre ?? this.genre,
      year: year ?? this.year,
      coverPath: coverPath ?? this.coverPath,
      coverUrl: coverUrl ?? this.coverUrl,
      videoPath: videoPath ?? this.videoPath,
      videoUrl: videoUrl ?? this.videoUrl,
      videoStartMs: videoStartMs ?? this.videoStartMs,
      videoEndMs: videoEndMs ?? this.videoEndMs,
      videoSegments: videoSegments ?? this.videoSegments,
      audioQualityOverride: audioQualityOverride ?? this.audioQualityOverride,
      primaryColor: primaryColor ?? this.primaryColor,
      secondaryColor: secondaryColor ?? this.secondaryColor,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'fileId': fileId,
      'title': title,
      'artist': artist,
      'album': album,
      'genre': genre,
      'year': year,
      'coverPath': coverPath,
      'coverUrl': coverUrl,
      'videoPath': videoPath,
      'videoUrl': videoUrl,
      'videoStartMs': videoStartMs,
      'videoEndMs': videoEndMs,
      'videoSegments': videoSegments?.map((s) => s.toJson()).toList(),
      'audioQualityOverride': audioQualityOverride,
      'primaryColor': primaryColor.toARGB32(),
      'secondaryColor': secondaryColor.toARGB32(),
      'updatedAt': updatedAt.toIso8601String(),
    };
  }

  factory SongProfile.fromJson(Map<String, dynamic> json) {
    List<VideoSegment>? parsedSegments;
    if (json['videoSegments'] is List) {
      parsedSegments = (json['videoSegments'] as List)
          .whereType<Map<String, dynamic>>()
          .map((m) => VideoSegment.fromJson(m))
          .toList();
    }

    return SongProfile(
      fileId: json['fileId'] as String? ?? '',
      title: json['title'] as String? ?? 'Untitled track',
      artist: json['artist'] as String? ?? 'Unknown Artist',
      album: json['album'] as String? ?? 'Unknown Album',
      genre: json['genre'] as String? ?? '',
      year: json['year'] as String? ?? '',
      coverPath: json['coverPath'] as String?,
      coverUrl: json['coverUrl'] as String?,
      videoPath: json['videoPath'] as String?,
      videoUrl: json['videoUrl'] as String?,
      videoStartMs: json['videoStartMs'] as int?,
      videoEndMs: json['videoEndMs'] as int?,
      videoSegments: parsedSegments,
      audioQualityOverride: json['audioQualityOverride'] as String?,
      primaryColor: json['primaryColor'] != null
          ? Color(json['primaryColor'] as int)
          : const Color(0xFFA855F7),
      secondaryColor: json['secondaryColor'] != null
          ? Color(json['secondaryColor'] as int)
          : const Color(0xFF3B82F6),
      updatedAt: json['updatedAt'] != null
          ? DateTime.tryParse(json['updatedAt'] as String) ?? DateTime.now()
          : DateTime.now(),
    );
  }

  String serialize() => jsonEncode(toJson());

  static SongProfile? deserialize(String raw) {
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return SongProfile.fromJson(decoded);
    } catch (_) {
      return null;
    }
  }
}
