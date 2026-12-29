import 'package:flutter/foundation.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

/// Service to resolve YouTube web URLs into direct playable MP4 video streams
class YoutubeStreamService {
  static final Map<String, String> _resolvedCache = {};

  /// Check if a URL is a YouTube video link
  static bool isYoutubeUrl(String url) {
    if (url.isEmpty) return false;
    final lower = url.toLowerCase().trim();
    return lower.contains('youtube.com/watch') ||
        lower.contains('youtu.be/') ||
        lower.contains('youtube.com/shorts/') ||
        lower.contains('m.youtube.com/watch');
  }

  /// Resolve YouTube URL to direct MP4 video stream URL
  static Future<String> resolveStreamUrl(String url) async {
    if (!isYoutubeUrl(url)) return url;

    final trimmed = url.trim();
    if (_resolvedCache.containsKey(trimmed)) {
      return _resolvedCache[trimmed]!;
    }

    YoutubeExplode? yt;
    try {
      yt = YoutubeExplode();
      final videoId = VideoId(trimmed);
      final manifest = await yt.videos.streamsClient.getManifest(videoId);

      final muxedMp4 = manifest.muxed
          .where((s) => s.container.name == 'mp4')
          .toList()
        ..sort((a, b) => b.bitrate.compareTo(a.bitrate));
      final videoOnlyMp4 = manifest.videoOnly
          .where((s) => s.container.name == 'mp4')
          .toList();

      String directUrl = '';

      // Priority 1: Muxed MP4 (contains both video + audio track)
      if (muxedMp4.isNotEmpty) {
        final preferred = muxedMp4.where((s) =>
            s.qualityLabel.contains('720') ||
            s.qualityLabel.contains('480') ||
            s.qualityLabel.contains('360'));
        directUrl = (preferred.isNotEmpty ? preferred.first : muxedMp4.first)
            .url
            .toString();
      } else {
        // Fallback only when no muxed MP4 exists: H.264 (avc1) video-only MP4
        final avc1VideoOnly = videoOnlyMp4
            .where((s) => s.videoCodec.toLowerCase().contains('avc1'))
            .toList();
        if (avc1VideoOnly.isNotEmpty) {
          final p720 = avc1VideoOnly
              .where((s) =>
                  s.videoQuality.name.contains('720') ||
                  s.videoQualityLabel.contains('720'))
              .toList();
          final p480 = avc1VideoOnly
              .where((s) =>
                  s.videoQuality.name.contains('480') ||
                  s.videoQualityLabel.contains('480'))
              .toList();
          final p360 = avc1VideoOnly
              .where((s) =>
                  s.videoQuality.name.contains('360') ||
                  s.videoQualityLabel.contains('360'))
              .toList();
          if (p720.isNotEmpty) {
            directUrl = p720.first.url.toString();
          } else if (p480.isNotEmpty) {
            directUrl = p480.first.url.toString();
          } else if (p360.isNotEmpty) {
            directUrl = p360.first.url.toString();
          } else {
            directUrl = avc1VideoOnly.first.url.toString();
          }
        } else if (videoOnlyMp4.isNotEmpty) {
          directUrl = videoOnlyMp4.first.url.toString();
        }
      }

      if (directUrl.isNotEmpty) {
        _resolvedCache[trimmed] = directUrl;
        debugPrint(
            'YoutubeStreamService: Successfully resolved direct stream for YouTube video');
        return directUrl;
      }
    } catch (e) {
      debugPrint('YoutubeStreamService error resolving stream for $url: $e');
    } finally {
      yt?.close();
    }

    return url;
  }
}
