import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data' show BytesBuilder, Uint8List;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import 'backend_gateway_service.dart';
import 'background_upload_service.dart';
import 'android_background_download_service.dart';
import 'cloud_state.dart';
import 'sabr_youtube_downloader.dart';
import 'telegram_session_service.dart';

enum SocialMediaPlatform {
  youtube,
  tiktok,
  x,
  facebook,
  instagram,
  telegram,
  googleDrive,
  web,
  unknown,
}

enum SocialMediaItemKind { video, audio, image, file }

class SocialMediaItem {
  final String id;
  final String label;
  final SocialMediaItemKind kind;
  final String ext;
  final String mimeType;
  final int width;
  final int height;
  final int filesizeBytes;
  final String? directUrl;
  final String? proxyUrl;
  final String? refererUrl;
  final String? cookieHeader;
  final String? companionAudioUrl;
  final String? customUserAgent;
  final bool needsServerMerge;
  final StreamInfo? ytStreamInfo;
  final Map<String, dynamic>? sabrContext;

  const SocialMediaItem({
    required this.id,
    required this.label,
    required this.kind,
    required this.ext,
    required this.mimeType,
    this.width = 0,
    this.height = 0,
    this.filesizeBytes = 0,
    this.directUrl,
    this.proxyUrl,
    this.refererUrl,
    this.cookieHeader,
    this.companionAudioUrl,
    this.customUserAgent,
    this.needsServerMerge = false,
    this.ytStreamInfo,
    this.sabrContext,
  });

  String get formattedSize {
    if (filesizeBytes <= 0) return '';
    if (filesizeBytes < 1024 * 1024) {
      return '${(filesizeBytes / 1024).toStringAsFixed(0)} KB';
    }
    return '${(filesizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

class SocialMediaResolvedPackage {
  final SocialMediaPlatform platform;
  final String source;
  final String title;
  final String author;
  final String thumbnailUrl;
  final String pageUrl;
  final int durationSec;
  final List<SocialMediaItem> items;
  final String resumeKey;

  const SocialMediaResolvedPackage({
    required this.platform,
    required this.source,
    required this.title,
    required this.author,
    required this.thumbnailUrl,
    this.pageUrl = '',
    required this.durationSec,
    required this.items,
    this.resumeKey = '',
  });

  SocialMediaResolvedPackage copyWith({String? resumeKey}) =>
      SocialMediaResolvedPackage(
        platform: platform,
        source: source,
        title: title,
        author: author,
        thumbnailUrl: thumbnailUrl,
        pageUrl: pageUrl,
        durationSec: durationSec,
        items: items,
        resumeKey: resumeKey ?? this.resumeKey,
      );
}

/// Hybrid Social Media Downloader & Cloud Importer for YouTube, TikTok & X (Twitter).
///
/// Combines Option 2 (self-hosted yt-dlp + FFmpeg backend / Cloudflare Worker gateway)
/// with automatic Option 1 on-device client resolvers so downloads work seamlessly
/// even before deploying a custom yt-dlp server.
class SocialMediaDownloadService {
  SocialMediaDownloadService._();

  static const String _prefBackendUrlKey = 'cdx_social_ytdlp_url';
  static const String _prefBackendSecretKey = 'cdx_social_ytdlp_secret';
  static const String _browserUa =
      'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

  static final RegExp _urlRegex = RegExp(
    r'https?://[^\s<>"{}|\\^`\[\]]+',
    caseSensitive: false,
  );

  static String? extractUrl(String raw) {
    final m = _urlRegex.firstMatch(raw.trim());
    if (m == null) return null;
    return m.group(0)?.replaceAll(RegExp(r'[),.;!?]+$'), '');
  }

  static List<String> extractUrls(String raw) {
    final seen = <String>{};
    final out = <String>[];
    for (final m in _urlRegex.allMatches(raw)) {
      final clean = m.group(0)?.replaceAll(RegExp(r'[),.;!?]+$'), '').trim();
      if (clean != null && clean.isNotEmpty && seen.add(clean)) {
        out.add(clean);
      }
    }
    return out;
  }

  static SocialMediaPlatform detectPlatform(String url) {
    final low = url.toLowerCase();
    if (low.contains('youtube.com/') ||
        low.contains('youtu.be/') ||
        low.contains('music.youtube.com/')) {
      return SocialMediaPlatform.youtube;
    }
    if (low.contains('tiktok.com/')) {
      return SocialMediaPlatform.tiktok;
    }
    if (low.contains('x.com/') ||
        low.contains('twitter.com/') ||
        low.contains('t.co/')) {
      return SocialMediaPlatform.x;
    }
    if (low.contains('facebook.com/') ||
        low.contains('fb.watch/') ||
        low.contains('fb.com/')) {
      return SocialMediaPlatform.facebook;
    }
    if (low.contains('instagram.com/') || low.contains('instagr.am/')) {
      return SocialMediaPlatform.instagram;
    }
    if (low.contains('t.me/') ||
        low.contains('telegram.me/') ||
        low.contains('telegram.dog/')) {
      return SocialMediaPlatform.telegram;
    }
    if (low.contains('drive.google.com/') ||
        low.contains('drive.usercontent.google.com/') ||
        low.contains('docs.google.com/document/') ||
        low.contains('docs.google.com/spreadsheets/') ||
        low.contains('docs.google.com/presentation/')) {
      return SocialMediaPlatform.googleDrive;
    }
    if (low.startsWith('http://') || low.startsWith('https://')) {
      return SocialMediaPlatform.web;
    }
    return SocialMediaPlatform.unknown;
  }

  static bool isSupportedSocialUrl(String raw) {
    final extracted = extractUrl(raw);
    if (extracted == null) return false;
    return detectPlatform(extracted) != SocialMediaPlatform.unknown;
  }

  /// Returns the playlist ID for a YouTube playlist or mix URL.
  static String? extractYouTubePlaylistId(String raw) {
    final url = extractUrl(raw) ?? raw.trim();
    final uri = Uri.tryParse(url);
    if (uri == null ||
        ![
          'youtube.com',
          'www.youtube.com',
          'm.youtube.com',
          'music.youtube.com'
        ].contains(uri.host.toLowerCase())) {
      return null;
    }
    final id = uri.queryParameters['list']?.trim();
    if (id == null || !PlaylistId.validatePlaylistId(id)) return null;
    return id;
  }

  /// Resolves playlist entries on-device so importing a playlist does not need
  /// the optional yt-dlp server. The cap keeps generated Mix playlists from
  /// creating an unbounded number of background download jobs.
  static Future<List<String>> resolveYouTubePlaylistVideoUrls(
    String url, {
    int maxVideos = 50,
  }) async {
    final playlistId = extractYouTubePlaylistId(url);
    if (playlistId == null) {
      throw Exception('This is not a supported YouTube playlist link.');
    }
    final yt = YoutubeExplode();
    try {
      final videoIds = <String>[];
      await for (final video in yt.playlists
          .getVideos(PlaylistId(playlistId))
          .take(maxVideos.clamp(1, 100))) {
        if (video.id.value.isNotEmpty && !video.id.value.startsWith('RD')) {
          videoIds.add(video.id.value);
        }
      }
      // YouTube's generated Radio/Mix playlists are rejected by the regular
      // playlist endpoint. The public watch page still exposes its current
      // seed and the playlist panel, so use that read-only page as a fallback.
      if (videoIds.isEmpty && playlistId.startsWith('RD')) {
        final seedMatch =
            RegExp(r'^RD([A-Za-z0-9_-]{11})$').firstMatch(playlistId);
        final seedId = seedMatch?.group(1);
        if (seedId != null) {
          final response = await http.get(
            Uri.https('www.youtube.com', '/watch', {
              'v': seedId,
              'list': playlistId,
            }),
            headers: {
              'User-Agent':
                  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
            },
          ).timeout(const Duration(seconds: 18));
          if (response.statusCode == 200) {
            final panelVideoId = RegExp(
              r'playlistPanelVideoRenderer[\s\S]{0,4096}?"videoId"\s*:\s*"([A-Za-z0-9_-]{11})"',
            );
            for (final match in panelVideoId.allMatches(response.body)) {
              final id = match.group(1)!;
              if (!videoIds.contains(id)) videoIds.add(id);
              if (videoIds.length >= maxVideos.clamp(1, 100)) break;
            }
            if (!videoIds.contains(seedId)) videoIds.insert(0, seedId);
          }
        }
      }
      if (videoIds.isEmpty) {
        throw Exception(
          'YouTube returned no playable videos for this playlist. It may be unavailable or restricted.',
        );
      }
      return videoIds
          .map((id) => 'https://www.youtube.com/watch?v=$id')
          .toList(growable: false);
    } finally {
      yt.close();
    }
  }

  static String platformDisplayName(SocialMediaPlatform p) {
    switch (p) {
      case SocialMediaPlatform.youtube:
        return 'YouTube';
      case SocialMediaPlatform.tiktok:
        return 'TikTok';
      case SocialMediaPlatform.x:
        return 'X (Twitter)';
      case SocialMediaPlatform.facebook:
        return 'Facebook';
      case SocialMediaPlatform.instagram:
        return 'Instagram';
      case SocialMediaPlatform.telegram:
        return 'Telegram';
      case SocialMediaPlatform.googleDrive:
        return 'Google Drive';
      case SocialMediaPlatform.web:
      case SocialMediaPlatform.unknown:
        return 'Web Link';
    }
  }

  static Future<String> getCustomBackendUrl() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getString(_prefBackendUrlKey) ?? '').trim();
  }

  static Future<String> getCustomBackendSecret() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getString(_prefBackendSecretKey) ?? '').trim();
  }

  static Future<void> setCustomBackendConfig({
    required String url,
    String secret = '',
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _prefBackendUrlKey, url.trim().replaceAll(RegExp(r'/+$'), ''));
    await prefs.setString(_prefBackendSecretKey, secret.trim());
  }

  static String sanitizeFilename(String name,
      {String fallback = 'cloudex_media'}) {
    final cleaned = name
        .replaceAll(RegExp(r'[\\/:*?"<>|\r\n#%&?+;=]+'), '_')
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'^[\s._-]+|[\s._-]+$'), '')
        .trim();
    if (cleaned.isEmpty) return fallback;
    return cleaned.length > 68 ? cleaned.substring(0, 68).trim() : cleaned;
  }

  /// Resolves a YouTube, TikTok, or X link using Option 2 backend first,
  /// then falling back seamlessly to Option 1 client-side parsers.
  static Future<SocialMediaResolvedPackage> resolve(
    String rawInput, {
    http.Client? httpClient,
  }) async {
    final url = extractUrl(rawInput);
    if (url == null) {
      throw Exception('Please paste a valid HTTP or HTTPS link.');
    }

    final platform = detectPlatform(url);
    final client = httpClient ?? http.Client();
    final ownsClient = httpClient == null;

    try {
      // 1. Try Option 2: User's configured yt-dlp + FFmpeg Docker Space directly
      final customBackend = await getCustomBackendUrl();
      final customSecret = await getCustomBackendSecret();
      if (customBackend.isNotEmpty) {
        final directPkg = await _tryOption2YtdlpResolve(
          client: client,
          endpointBase: customBackend,
          url: url,
          secret: customSecret,
        );
        if (directPkg != null && directPkg.items.isNotEmpty) {
          return directPkg;
        }
      }

      SocialMediaResolvedPackage? youtubeWorkerPackage;

      // 2. Try the configured Cloudflare/yt-dlp worker before anonymous
      // InnerTube. Some GoogleVideo responses require PO tokens and fail after
      // metadata resolution; returning early here used to skip the working
      // server fallback entirely.
      if (!kIsWeb && platform == SocialMediaPlatform.youtube) {
        youtubeWorkerPackage = await _tryWorkerResolve(
          client: client,
          url: url,
          customBackend: customBackend,
        );
        if (youtubeWorkerPackage?.items.isNotEmpty == true &&
            youtubeWorkerPackage?.source == 'ytdlp_server') {
          return youtubeWorkerPackage!;
        }
        try {
          return await _resolveYouTubeOnDevice(url);
        } catch (error) {
          debugPrint(
              '[SocialDownloader] Direct YouTube resolve failed; trying worker fallback: $error');
        }
      }

      if (platform == SocialMediaPlatform.telegram) {
        return await _resolveTelegramOnDevice(client, url);
      }

      // 3. For generic Web / FB / IG links on native devices, resolve on-device FIRST
      //    using the user's real IP + browser headers so IP-locked video tokens don't 404.
      if (!kIsWeb &&
          (platform == SocialMediaPlatform.web ||
              platform == SocialMediaPlatform.facebook ||
              platform == SocialMediaPlatform.instagram)) {
        final onDeviceWeb = await _resolveWebOrOpenGraphOnDevice(
          client,
          url,
          platform,
        );
        if (onDeviceWeb != null && onDeviceWeb.items.isNotEmpty) {
          return onDeviceWeb;
        }
      }

      // 4. Try Option 2 Gateway: Cloudflare Worker (/api/social/resolve)
      //    (proxies env.SOCIAL_YTDLP_ENDPOINT if set, or uses edge X/TikTok/Web resolvers)
      final workerPkg = youtubeWorkerPackage ??
          await _tryWorkerResolve(
            client: client,
            url: url,
            customBackend: customBackend,
          );
      if (workerPkg != null && workerPkg.items.isNotEmpty) {
        if (platform != SocialMediaPlatform.youtube ||
            workerPkg.source == 'ytdlp_server') {
          return workerPkg;
        }
      }

      // 5. Option 1 On-Device Client-Side Resolvers
      if (platform == SocialMediaPlatform.youtube) {
        return await _resolveYouTubeOnDevice(url);
      } else if (platform == SocialMediaPlatform.x) {
        final xPkg = await _resolveXOnDevice(client, url);
        if (xPkg != null && xPkg.items.isNotEmpty) return xPkg;
      } else if (platform == SocialMediaPlatform.tiktok) {
        final ttPkg = await _resolveTikTokOnDevice(client, url);
        if (ttPkg != null && ttPkg.items.isNotEmpty) return ttPkg;
      } else {
        final webPkg =
            await _resolveWebOrOpenGraphOnDevice(client, url, platform);
        if (webPkg != null && webPkg.items.isNotEmpty) return webPkg;
      }

      throw Exception(
        'Could not extract media from this ${platformDisplayName(platform)} link. '
        'If the post is private/protected or restricted, configure your yt-dlp Space URL in Import Settings.',
      );
    } finally {
      if (ownsClient) client.close();
    }
  }

  /// Resolves public Telegram channel posts (`https://t.me/<channel>/<msgId>`).
  /// Private Telegram links (`t.me/c/...` or `t.me/+...`) cannot be fetched
  /// anonymously by HTTP and return a clear Share-to-CloudeX instruction.
  static Future<SocialMediaResolvedPackage> _resolveTelegramOnDevice(
    http.Client client,
    String rawUrl,
  ) async {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null) {
      throw Exception('Invalid Telegram link.');
    }
    final segs = uri.pathSegments.where((s) => s.trim().isNotEmpty).toList();
    if (segs.isEmpty) {
      throw Exception('Paste a Telegram post link (e.g. https://t.me/channel/123).');
    }

    // Detect private channel / group / invite links
    if (segs.first.toLowerCase() == 'c' ||
        segs.first.startsWith('+') ||
        segs.first.toLowerCase() == 'joinchat') {
      throw Exception(
        'Private Telegram links cannot be downloaded by URL because Telegram blocks unauthenticated access. '
        'In Telegram, tap Share on the video/photo and choose CloudeX to upload directly.',
      );
    }

    // Normalize https://t.me/s/<channel>/<id> -> https://t.me/<channel>/<id>
    String channel = segs[0];
    String msgId = segs.length >= 2 ? segs[1] : '';
    if (channel.toLowerCase() == 's' && segs.length >= 3) {
      channel = segs[1];
      msgId = segs[2];
    }
    if (msgId.isEmpty || !RegExp(r'^\d+$').hasMatch(msgId)) {
      throw Exception(
        'Paste a specific public Telegram post link (e.g. https://t.me/$channel/123).',
      );
    }

    final embedUrl = 'https://t.me/$channel/$msgId?embed=1&mode=tme';
    final res = await client.get(
      Uri.parse(embedUrl),
      headers: const {
        'User-Agent': _browserUa,
        'Accept': 'text/html,application/xhtml+xml,*/*;q=0.8',
      },
    ).timeout(const Duration(seconds: 15));

    if (res.statusCode != 200) {
      throw Exception('Could not load Telegram post (HTTP ${res.statusCode}).');
    }

    final body = res.body;
    if (body.contains('tgme_widget_message_error') ||
        body.contains('Post not found')) {
      throw Exception(
        'Telegram post not found or this channel is private. For private channels, share the file directly from Telegram to CloudeX.',
      );
    }

    String decodeHtml(String s) => s
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    final ownerMatch = RegExp(
      r'tgme_widget_message_owner_name[^>]*>([\s\S]*?)</span>',
      caseSensitive: false,
    ).firstMatch(body);
    final author = ownerMatch != null ? decodeHtml(ownerMatch.group(1)!) : '@$channel';

    final textMatch = RegExp(
      r'tgme_widget_message_text[^>]*>([\s\S]*?)</div>',
      caseSensitive: false,
    ).firstMatch(body);
    final rawCaption = textMatch != null ? decodeHtml(textMatch.group(1)!) : '';
    final title = rawCaption.isNotEmpty
        ? (rawCaption.length > 68 ? rawCaption.substring(0, 68).trim() : rawCaption)
        : '${channel}_$msgId';

    final items = <SocialMediaItem>[];
    final seenUrls = <String>{};

    // 1. Extract all <video src="..."> or <source src="...">
    final vidRegex = RegExp(
      r'<(?:video|source)[^>]+src="([^"]+)"',
      caseSensitive: false,
    );
    int vidIdx = 1;
    for (final m in vidRegex.allMatches(body)) {
      final vUrl = decodeHtml(m.group(1) ?? '');
      if (vUrl.startsWith('http') && seenUrls.add(vUrl)) {
        items.add(SocialMediaItem(
          id: 'tg_vid_${msgId}_$vidIdx',
          label: vidIdx == 1 ? 'Telegram Video (MP4)' : 'Telegram Video $vidIdx (MP4)',
          kind: SocialMediaItemKind.video,
          ext: 'mp4',
          mimeType: 'video/mp4',
          directUrl: vUrl,
          refererUrl: embedUrl,
        ));
        vidIdx++;
      }
    }

    // 2. Extract all photos from tgme_widget_message_photo_wrap background-image:url('...')
    final photoRegex = RegExp(
      r"tgme_widget_message_photo_wrap[^>]*style=[^>]*background-image:url\('([^']+)'\)",
      caseSensitive: false,
    );
    int imgIdx = 1;
    String thumbUrl = '';
    for (final m in photoRegex.allMatches(body)) {
      final pUrl = decodeHtml(m.group(1) ?? '');
      if (pUrl.startsWith('http') && seenUrls.add(pUrl)) {
        if (thumbUrl.isEmpty) thumbUrl = pUrl;
        items.add(SocialMediaItem(
          id: 'tg_img_${msgId}_$imgIdx',
          label: imgIdx == 1 ? 'Telegram Photo (JPG)' : 'Telegram Photo $imgIdx (JPG)',
          kind: SocialMediaItemKind.image,
          ext: 'jpg',
          mimeType: 'image/jpeg',
          directUrl: pUrl,
          refererUrl: embedUrl,
        ));
        imgIdx++;
      }
    }

    // Video poster thumbnail fallback
    if (thumbUrl.isEmpty) {
      final posterMatch = RegExp(
        r"tgme_widget_message_video_thumb[^>]*style=[^>]*background-image:url\('([^']+)'\)",
        caseSensitive: false,
      ).firstMatch(body);
      if (posterMatch != null) {
        thumbUrl = decodeHtml(posterMatch.group(1) ?? '');
      }
    }

    if (items.isEmpty) {
      throw Exception(
        'No downloadable video or photo found in this Telegram post (large Telegram files >20MB may be hidden from web embed — share directly from Telegram to CloudeX instead).',
      );
    }

    return SocialMediaResolvedPackage(
      platform: SocialMediaPlatform.telegram,
      source: 'telegram_embed',
      title: title,
      author: author,
      thumbnailUrl: thumbUrl,
      pageUrl: rawUrl,
      durationSec: 0,
      items: items,
    );
  }

  static Future<SocialMediaResolvedPackage?> _tryOption2YtdlpResolve({
    required http.Client client,
    required String endpointBase,
    required String url,
    String secret = '',
  }) async {
    try {
      final res = await client
          .post(
            Uri.parse('$endpointBase/resolve'),
            headers: {
              'Content-Type': 'application/json',
              if (secret.isNotEmpty) 'X-Cloudex-Secret': secret,
            },
            body: jsonEncode({'url': url}),
          )
          .timeout(const Duration(seconds: 32));
      if (res.statusCode != 200) return null;
      final jsonMap = jsonDecode(res.body) as Map<String, dynamic>;
      return _parseBackendResolveJson(jsonMap, rewriteBase: endpointBase);
    } catch (e) {
      debugPrint('[SocialDownloader] yt-dlp direct resolve skipped: $e');
      return null;
    }
  }

  static Future<SocialMediaResolvedPackage?> _tryWorkerResolve({
    required http.Client client,
    required String url,
    String customBackend = '',
  }) async {
    try {
      final res = await client
          .post(
            Uri.parse(
                '${BackendGatewayService.defaultWorkerUrl}/api/social/resolve'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'url': url,
              if (customBackend.isNotEmpty) 'backendUrl': customBackend,
            }),
          )
          .timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) return null;
      final jsonMap = jsonDecode(res.body) as Map<String, dynamic>;
      return _parseBackendResolveJson(jsonMap);
    } catch (e) {
      debugPrint('[SocialDownloader] Worker resolve skipped: $e');
      return null;
    }
  }

  static SocialMediaResolvedPackage? _parseBackendResolveJson(
    Map<String, dynamic> map, {
    String? rewriteBase,
  }) {
    if (map['ok'] != true || map['items'] is! List) return null;
    final platformStr = (map['platform'] ?? '').toString().toLowerCase();
    final platform = platformStr == 'youtube'
        ? SocialMediaPlatform.youtube
        : platformStr == 'tiktok'
            ? SocialMediaPlatform.tiktok
            : platformStr == 'x'
                ? SocialMediaPlatform.x
                : platformStr == 'facebook'
                    ? SocialMediaPlatform.facebook
                    : platformStr == 'instagram'
                        ? SocialMediaPlatform.instagram
                        : platformStr == 'web'
                            ? SocialMediaPlatform.web
                            : SocialMediaPlatform.unknown;

    final items = <SocialMediaItem>[];
    for (final raw in (map['items'] as List)) {
      if (raw is! Map) continue;
      final kindStr = (raw['kind'] ?? 'video').toString().toLowerCase();
      final kind = kindStr == 'audio'
          ? SocialMediaItemKind.audio
          : kindStr == 'image'
              ? SocialMediaItemKind.image
              : SocialMediaItemKind.video;

      String? directUrl = raw['directUrl']?.toString();
      final srvPath = raw['serverDownloadPath']?.toString();
      if ((directUrl == null || directUrl.isEmpty) &&
          srvPath != null &&
          srvPath.isNotEmpty &&
          rewriteBase != null) {
        directUrl = '$rewriteBase$srvPath';
      }
      if (directUrl == null || directUrl.isEmpty) continue;

      final sourceStr = (map['source'] ?? 'ytdlp_server').toString();
      final pageUrl = (map['pageUrl'] ?? '').toString();
      final refererUrl = (raw['refererUrl'] ?? pageUrl).toString();
      var proxyUrl = (raw['proxyUrl'] ?? '').toString();
      if (proxyUrl.isEmpty && sourceStr.contains('edge')) {
        proxyUrl = _buildEdgeProxyUrl(directUrl, refererUrl);
      }

      items.add(
        SocialMediaItem(
          id: (raw['id'] ?? '${items.length}').toString(),
          label: (raw['label'] ?? 'Media').toString(),
          kind: kind,
          ext: (raw['ext'] ?? 'mp4').toString(),
          mimeType: (raw['mimeType'] ?? 'video/mp4').toString(),
          width: (raw['width'] as num?)?.toInt() ?? 0,
          height: (raw['height'] as num?)?.toInt() ?? 0,
          filesizeBytes: (raw['filesizeBytes'] as num?)?.toInt() ?? 0,
          directUrl: directUrl,
          proxyUrl: proxyUrl.isNotEmpty ? proxyUrl : null,
          refererUrl: refererUrl.isNotEmpty ? refererUrl : null,
          needsServerMerge: raw['needsServerMerge'] == true,
        ),
      );
    }

    if (items.isEmpty) return null;
    return SocialMediaResolvedPackage(
      platform: platform,
      source: (map['source'] ?? 'ytdlp_server').toString(),
      title: sanitizeFilename((map['title'] ?? 'CloudeX Media').toString()),
      author: (map['author'] ?? '').toString(),
      thumbnailUrl: (map['thumbnailUrl'] ?? '').toString(),
      pageUrl: (map['pageUrl'] ?? '').toString(),
      durationSec: (map['durationSec'] as num?)?.toInt() ?? 0,
      items: items,
    );
  }

  static String _buildEdgeProxyUrl(String mediaUrl, String refererUrl) {
    final encodedMedia = Uri.encodeComponent(mediaUrl);
    final encodedRef = Uri.encodeComponent(refererUrl);
    return '${BackendGatewayService.defaultWorkerUrl}/api/social/proxy?url=$encodedMedia'
        '${refererUrl.isNotEmpty ? '&ref=$encodedRef' : ''}';
  }

  static const String _ytIosUa =
      'com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)';
  static const String _ytAndroidUa =
      'com.google.android.youtube/20.10.38 (Linux; U; Android 14) gzip';
  static const String _ytAndroidVrUa =
      'com.google.android.apps.youtube.vr.oculus/1.60.19 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip';

  static const MethodChannel _muxChannel =
      MethodChannel('com.bytex.cloudex/audio_player');
  static const MethodChannel _ytWebViewChannel =
      MethodChannel('com.bytex.cloudex/youtube_webview');

  /// Extracts a real BotGuard / PO-Token signed audio stream via the hidden
  /// Android WebView session when anonymous InnerTube streams return 403.
  static Future<Map<String, String>?> extractYouTubeAudioViaWebView(
    String rawUrlOrId,
  ) async {
    if (kIsWeb || !Platform.isAndroid) return null;
    try {
      final videoId = _extractYouTubeVideoIdString(rawUrlOrId);
      final raw = await _ytWebViewChannel.invokeMapMethod<String, dynamic>(
        'resolveStream',
        {'videoId': videoId, 'audioOnly': true},
      ).timeout(const Duration(seconds: 7));
      if (raw == null) return null;
      final audioUrl = (raw['audioUrl'] ?? '').toString().trim();
      if (audioUrl.isEmpty) return null;
      return <String, String>{
        'url': audioUrl,
        'mime': (raw['audioMime'] ?? '').toString(),
        'userAgent': (raw['userAgent'] ?? _browserUa).toString(),
        'cookie': (raw['cookie'] ?? '').toString(),
        'title': (raw['title'] ?? '').toString(),
      };
    } catch (e) {
      debugPrint('[SocialDownloader] WebView audio extract skipped: $e');
      return null;
    }
  }

  /// Resolves a complete [SocialMediaResolvedPackage] via the hidden Android
  /// WebView Chromium engine so BotGuard PO-Tokens (`&pot=`) and cookies are
  /// included automatically on restricted/music YouTube links.
  static Future<SocialMediaResolvedPackage?> _resolveYouTubeViaAndroidWebView(
    String rawUrlOrId,
  ) async {
    if (kIsWeb || !Platform.isAndroid) return null;
    try {
      final videoId = _extractYouTubeVideoIdString(rawUrlOrId);
      final resList = await Future.wait<dynamic>([
        _ytWebViewChannel
            .invokeMapMethod<String, dynamic>(
                'resolveStream', {'videoId': videoId})
            .timeout(const Duration(seconds: 16))
            .catchError((_) => null),
        http
            .get(Uri.parse(
                'https://www.youtube.com/oembed?url=https://www.youtube.com/watch?v=$videoId&format=json'))
            .timeout(const Duration(seconds: 6))
            .then<http.Response?>((r) => r)
            .catchError((_) => null),
      ]);
      final raw = resList[0] as Map<String, dynamic>?;
      if (raw == null) return null;

      final sabrUrl = (raw['sabrUrl'] ?? '').toString().trim();
      final sabrPostBase64 = (raw['sabrPostBase64'] ?? '').toString().trim();
      final sabrDurSec = (raw['sabrDurationSec'] as num?)?.toInt() ?? 0;
      final sabrFormatsJson = (raw['sabrFormatsJson'] ?? '').toString().trim();
      final videoUrl = (raw['videoUrl'] ?? '').toString().trim();
      final audioUrl = (raw['audioUrl'] ?? '').toString().trim();
      if (sabrUrl.isEmpty && videoUrl.isEmpty && audioUrl.isEmpty) return null;

      final ua = (raw['userAgent'] ?? _browserUa).toString();
      final cookie = (raw['cookie'] ?? '').toString();
      final videoMime =
          (raw['videoMime'] ?? 'video/mp4').toString().toLowerCase();
      final audioMime =
          (raw['audioMime'] ?? 'audio/mp4').toString().toLowerCase();

      String title = (raw['title'] ?? '').toString().trim();
      String author = 'YouTube';
      final oeResp = resList[1] as http.Response?;
      if (oeResp != null && oeResp.statusCode == 200) {
        try {
          final m = jsonDecode(oeResp.body);
          if (m is Map) {
            if (title.isEmpty) title = m['title']?.toString() ?? '';
            author = m['author_name']?.toString() ?? author;
          }
        } catch (_) {}
      }

      final items = <SocialMediaItem>[];
      if (sabrUrl.isNotEmpty && sabrPostBase64.isNotEmpty) {
        List<Map<String, dynamic>> fmts = [];
        if (sabrFormatsJson.isNotEmpty) {
          try {
            final parsed = jsonDecode(sabrFormatsJson);
            if (parsed is List) {
              fmts = parsed.whereType<Map<String, dynamic>>().toList();
            }
          } catch (_) {}
        }
        final aFmt = fmts.cast<Map<String, dynamic>?>().firstWhere(
              (f) => (f?['itag'] as num?)?.toInt() == 140,
              orElse: () => fmts.cast<Map<String, dynamic>?>().firstWhere(
                    (f) => (f?['mime']?.toString().toLowerCase() ?? '')
                        .startsWith('audio/mp4'),
                    orElse: () => null,
                  ),
            );
        final aItag = (aFmt?['itag'] as num?)?.toInt() ?? 140;
        final aLmt = int.tryParse(aFmt?['lmt']?.toString() ?? '') ?? 0;
        final aLen = (aFmt?['len'] as num?)?.toInt() ?? 0;

        final h264Videos = fmts.where((f) {
          final mime = (f['mime']?.toString().toLowerCase() ?? '');
          final itag = (f['itag'] as num?)?.toInt() ?? 0;
          return (mime.startsWith('video/mp4') && mime.contains('avc1')) ||
              const {134, 135, 136, 137, 298, 299}.contains(itag);
        }).toList()
          ..sort((a, b) => ((b['h'] as num?)?.toInt() ?? 0)
              .compareTo((a['h'] as num?)?.toInt() ?? 0));

        // Prefer <= 720p/1080p reasonable sizes first or preserve descending quality
        final seenQ = <String>{};
        for (final vf in h264Videos) {
          final vItag = (vf['itag'] as num?)?.toInt() ?? 0;
          if (vItag <= 0) continue;
          final h = (vf['h'] as num?)?.toInt() ?? 0;
          final w = (vf['w'] as num?)?.toInt() ?? 0;
          final q = (vf['q']?.toString() ?? '').isNotEmpty
              ? vf['q'].toString()
              : '${h}p';
          if (!seenQ.add(q)) continue;
          final vLmt = int.tryParse(vf['lmt']?.toString() ?? '') ?? 0;
          final vLen = (vf['len'] as num?)?.toInt() ?? 0;
          items.add(
            SocialMediaItem(
              id: 'yt_sabr_$vItag',
              label: 'Video $q MP4',
              kind: SocialMediaItemKind.video,
              ext: 'mp4',
              mimeType: 'video/mp4',
              width: w,
              height: h,
              filesizeBytes: vLen + aLen,
              directUrl: sabrUrl,
              customUserAgent: ua,
              cookieHeader: cookie.isNotEmpty ? cookie : null,
              refererUrl: 'https://m.youtube.com/',
              sabrContext: {
                'sabrUrl': sabrUrl,
                'sabrPostBase64': sabrPostBase64,
                'videoId': videoId,
                'durationSec': sabrDurSec,
                'videoItag': vItag,
                'videoLmt': vLmt,
                'videoBytes': vLen,
                'audioItag': aItag,
                'audioLmt': aLmt,
                'audioBytes': aLen,
                'userAgent': ua,
                'cookie': cookie,
              },
            ),
          );
          if (items.length >= 4) break;
        }
        if (items.isEmpty) {
          items.add(
            SocialMediaItem(
              id: 'yt_sabr_135',
              label: 'Video HD MP4',
              kind: SocialMediaItemKind.video,
              ext: 'mp4',
              mimeType: 'video/mp4',
              directUrl: sabrUrl,
              customUserAgent: ua,
              cookieHeader: cookie.isNotEmpty ? cookie : null,
              refererUrl: 'https://m.youtube.com/',
              sabrContext: {
                'sabrUrl': sabrUrl,
                'sabrPostBase64': sabrPostBase64,
                'videoId': videoId,
                'durationSec': sabrDurSec,
                'videoItag': 135,
                'videoLmt': 0,
                'videoBytes': 0,
                'audioItag': aItag,
                'audioLmt': aLmt,
                'audioBytes': aLen,
                'userAgent': ua,
                'cookie': cookie,
              },
            ),
          );
        }
        items.add(
          SocialMediaItem(
            id: 'yt_sabr_aud_$aItag',
            label: 'Audio (M4A)',
            kind: SocialMediaItemKind.audio,
            ext: 'm4a',
            mimeType: 'audio/mp4',
            filesizeBytes: aLen,
            directUrl: sabrUrl,
            customUserAgent: ua,
            cookieHeader: cookie.isNotEmpty ? cookie : null,
            refererUrl: 'https://m.youtube.com/',
            sabrContext: {
              'sabrUrl': sabrUrl,
              'sabrPostBase64': sabrPostBase64,
              'videoId': videoId,
              'durationSec': sabrDurSec,
              'videoItag': 0,
              'videoLmt': 0,
              'videoBytes': 0,
              'audioItag': aItag,
              'audioLmt': aLmt,
              'audioBytes': aLen,
              'userAgent': ua,
              'cookie': cookie,
            },
          ),
        );
      }

      final vIsMp4 = videoMime.contains('mp4');
      final aIsMp4 = audioMime.contains('mp4');
      if (items.isEmpty && videoUrl.isNotEmpty) {
        final vClen = int.tryParse(
                Uri.tryParse(videoUrl)?.queryParameters['clen'] ?? '') ??
            0;
        final aClen = audioUrl.isNotEmpty
            ? (int.tryParse(
                    Uri.tryParse(audioUrl)?.queryParameters['clen'] ?? '') ??
                0)
            : 0;
        items.add(
          SocialMediaItem(
            id: 'yt_wv_vid',
            label: vIsMp4 ? 'Video HD MP4' : 'Video HD WebM',
            kind: SocialMediaItemKind.video,
            ext: vIsMp4 ? 'mp4' : 'webm',
            mimeType: vIsMp4 ? 'video/mp4' : 'video/webm',
            filesizeBytes: vClen + aClen,
            directUrl: videoUrl,
            companionAudioUrl: audioUrl.isNotEmpty ? audioUrl : null,
            customUserAgent: ua,
            cookieHeader: cookie.isNotEmpty ? cookie : null,
            refererUrl: 'https://m.youtube.com/',
          ),
        );
      }
      if (audioUrl.isNotEmpty &&
          !items.any((it) => it.kind == SocialMediaItemKind.audio)) {
        final aClen = int.tryParse(
                Uri.tryParse(audioUrl)?.queryParameters['clen'] ?? '') ??
            0;
        items.add(
          SocialMediaItem(
            id: 'yt_wv_aud',
            label: aIsMp4 ? 'Audio (M4A)' : 'Audio (Opus WebM)',
            kind: SocialMediaItemKind.audio,
            ext: aIsMp4 ? 'm4a' : 'webm',
            mimeType: aIsMp4 ? 'audio/mp4' : 'audio/webm',
            filesizeBytes: aClen,
            directUrl: audioUrl,
            customUserAgent: ua,
            cookieHeader: cookie.isNotEmpty ? cookie : null,
            refererUrl: 'https://m.youtube.com/',
          ),
        );
      }

      final thumb = 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg';
      items.add(
        SocialMediaItem(
          id: 'yt_thumb',
          label: 'Thumbnail Cover JPG',
          kind: SocialMediaItemKind.image,
          ext: 'jpg',
          mimeType: 'image/jpeg',
          directUrl: thumb,
        ),
      );

      return SocialMediaResolvedPackage(
        platform: SocialMediaPlatform.youtube,
        source: 'on_device_youtube_webview',
        title: sanitizeFilename(title, fallback: 'YouTube_$videoId'),
        author: author,
        thumbnailUrl: thumb,
        pageUrl: 'https://www.youtube.com/watch?v=$videoId',
        durationSec: 0,
        items: items,
      );
    } catch (e) {
      debugPrint('[SocialDownloader] WebView resolve failed: $e');
      return null;
    }
  }

  static Future<void> _ensureMp4FtypInit(
    http.Client client,
    File targetFile,
    String videoId,
    int itag,
  ) async {
    if (!await targetFile.exists() || await targetFile.length() < 16) return;
    final raf = await targetFile.open(mode: FileMode.read);
    final head = raf.readSync(12);
    await raf.close();
    if (head.length >= 8 &&
        head[4] == 0x66 &&
        head[5] == 0x74 &&
        head[6] == 0x79 &&
        head[7] == 0x70) {
      return;
    }
    final initBytes =
        await _fetchMp4InitHeaderFromInnerTube(client, videoId, itag);
    if (initBytes != null && initBytes.isNotEmpty) {
      final rest = await targetFile.readAsBytes();
      final bb = BytesBuilder(copy: false)
        ..add(initBytes)
        ..add(rest);
      await targetFile.writeAsBytes(bb.toBytes(), flush: true);
    }
  }

  static Future<Uint8List?> _fetchMp4InitHeaderFromInnerTube(
    http.Client client,
    String videoId,
    int itag,
  ) async {
    if (videoId.isEmpty || itag <= 0) return null;
    try {
      final res = await client
          .post(
            Uri.parse(
                'https://www.youtube.com/youtubei/v1/player?prettyPrint=false'),
            headers: const {
              'Content-Type': 'application/json',
              'User-Agent': _ytIosUa,
            },
            body: jsonEncode({
              'videoId': videoId,
              'contentCheckOk': true,
              'racyCheckOk': true,
              'context': {
                'client': {
                  'clientName': 'IOS',
                  'clientVersion': '20.10.4',
                  'deviceMake': 'Apple',
                  'deviceModel': 'iPhone16,2',
                  'osName': 'iOS',
                  'osVersion': '18.3.2.22D82',
                  'hl': 'en',
                  'gl': 'US',
                },
              },
            }),
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      final data = jsonDecode(res.body);
      if (data is! Map<String, dynamic>) return null;
      final streaming = data['streamingData'] as Map<String, dynamic>?;
      if (streaming == null) return null;
      final all = <dynamic>[
        ...(streaming['formats'] as List<dynamic>? ?? const []),
        ...(streaming['adaptiveFormats'] as List<dynamic>? ?? const []),
      ];
      for (final f in all) {
        if (f is! Map) continue;
        if ((f['itag'] as num?)?.toInt() != itag) continue;
        final u = (f['url'] ?? '').toString();
        if (u.isEmpty) continue;
        final initRange = f['initRange'] as Map?;
        final endByte =
            int.tryParse(initRange?['end']?.toString() ?? '') ?? 4095;
        final req = http.Request('GET', Uri.parse(u));
        req.headers['User-Agent'] = _ytIosUa;
        req.headers['Range'] = 'bytes=0-$endByte';
        final resp = await client.send(req).timeout(const Duration(seconds: 8));
        if (resp.statusCode == 200 || resp.statusCode == 206) {
          final bytes = await resp.stream.toBytes();
          if (bytes.length >= 12) return bytes;
        }
      }
    } catch (_) {}
    return null;
  }

  /// Checks whether a googlevideo stream actually serves bytes beyond the 1 MB
  /// anonymous GVS quota wall (returns true if 200/206 at offset 1,048,576).
  static Future<bool> isYouTubeStreamPast1Mb(
    String streamUrl, {
    String userAgent = _ytIosUa,
    Map<String, String>? extraHeaders,
  }) async {
    try {
      final clen = int.tryParse(
              Uri.tryParse(streamUrl)?.queryParameters['clen'] ?? '') ??
          0;
      final testStart =
          clen > 5500000 ? 5300000 : (clen > 1052672 ? 1048576 : 0);
      final testEnd =
          clen > 0 ? (testStart + 2047).clamp(testStart, clen - 1) : 2047;
      final req = http.Request('GET', Uri.parse(streamUrl));
      req.headers['User-Agent'] = userAgent;
      req.headers['Range'] = 'bytes=$testStart-$testEnd';
      if (extraHeaders != null) req.headers.addAll(extraHeaders);
      final resp =
          await http.Client().send(req).timeout(const Duration(seconds: 7));
      try {
        await resp.stream.drain<void>();
      } catch (_) {}
      return resp.statusCode == 200 || resp.statusCode == 206;
    } catch (_) {
      return false;
    }
  }

  /// Direct on-device YouTube InnerTube resolver (used by Music Discover & Link Import).
  static Future<SocialMediaResolvedPackage> resolveYouTubeOnDeviceDirect(
    String url,
  ) =>
      _resolveYouTubeOnDevice(url);

  static String _extractYouTubeVideoIdString(String url) {
    final trimmed = url.trim();
    final direct = RegExp(
      r'(?:v=|youtu\.be/|youtube\.com/(?:shorts|embed|live|v)/)([A-Za-z0-9_-]{11})',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (direct != null) return direct.group(1)!;
    return VideoId(trimmed).value;
  }

  static const String _ytVisionOsUa =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Safari/605.1.15';
  static String _cachedYtVisitorData = '';
  static DateTime? _ytVisitorDataAt;

  static Future<String> _ensureYouTubeVisitorData() async {
    final now = DateTime.now();
    if (_cachedYtVisitorData.isNotEmpty &&
        _ytVisitorDataAt != null &&
        now.difference(_ytVisitorDataAt!) < const Duration(minutes: 25)) {
      return _cachedYtVisitorData;
    }
    try {
      final res = await http.get(
        Uri.parse('https://www.youtube.com/sw.js_data'),
        headers: const {'User-Agent': _ytVisionOsUa},
      ).timeout(const Duration(milliseconds: 2500));
      if (res.statusCode == 200) {
        final m = RegExp(r'Cgt[A-Za-z0-9_%-]{8,}').firstMatch(res.body);
        if (m != null) {
          _cachedYtVisitorData = m.group(0)!;
          _ytVisitorDataAt = now;
          return _cachedYtVisitorData;
        }
      }
    } catch (_) {}
    return _cachedYtVisitorData;
  }

  /// Fast, rate-limit-resistant YouTube InnerTube multi-client JSON resolver
  /// (tries VISIONOS -> ANDROID_VR -> IOS -> ANDROID -> TV_EMBED -> WEB_EMBED).
  static Future<SocialMediaResolvedPackage?> _resolveYouTubeViaInnerTube(
      String url) async {
    final videoId = _extractYouTubeVideoIdString(url);
    final vis = await _ensureYouTubeVisitorData();
    final profiles = <Map<String, dynamic>>[
      {
        'source': 'on_device_youtube_innertube_visionos',
        'ua': _ytVisionOsUa,
        'clientId': '101',
        'clientVersion': '0.1',
        if (vis.isNotEmpty) 'visitorData': vis,
        'client': {
          'clientName': 'VISIONOS',
          'clientVersion': '0.1',
          'deviceMake': 'Apple',
          'deviceModel': 'RealityDevice14,1',
          'osName': 'visionOS',
          'osVersion': '1.3.21O771',
          'hl': 'en',
          'gl': 'MY',
          if (vis.isNotEmpty) 'visitorData': vis,
        },
      },
      {
        'source': 'on_device_youtube_innertube_vr',
        'ua': _ytAndroidVrUa,
        'clientId': '28',
        'clientVersion': '1.60.19',
        'client': {
          'clientName': 'ANDROID_VR',
          'clientVersion': '1.60.19',
          'deviceMake': 'Oculus',
          'deviceModel': 'Quest 3',
          'osName': 'Android',
          'osVersion': '12L',
          'androidSdkVersion': 32,
          'hl': 'en',
          'gl': 'US',
        },
      },
      {
        'source': 'on_device_youtube_innertube_ios',
        'ua': _ytIosUa,
        'clientId': '5',
        'clientVersion': '20.10.4',
        'client': {
          'clientName': 'IOS',
          'clientVersion': '20.10.4',
          'deviceMake': 'Apple',
          'deviceModel': 'iPhone16,2',
          'osName': 'iPhone',
          'osVersion': '18.3.2.22D82',
          'hl': 'en',
          'gl': 'US',
        },
      },
      {
        'source': 'on_device_youtube_innertube_android',
        'ua': _ytAndroidUa,
        'clientId': '3',
        'clientVersion': '20.10.38',
        'client': {
          'clientName': 'ANDROID',
          'clientVersion': '20.10.38',
          'osName': 'Android',
          'osVersion': '14',
          'androidSdkVersion': 34,
          'hl': 'en',
          'gl': 'US',
        },
      },
      {
        'source': 'on_device_youtube_innertube_tv_embed',
        'ua': 'Mozilla/5.0 (ChromiumStylePlatform) Cobalt/Version',
        'clientId': '85',
        'clientVersion': '2.0',
        'thirdParty': {'embedUrl': 'https://www.youtube.com/'},
        'client': {
          'clientName': 'TVHTML5_SIMPLY_EMBEDDED_PLAYER',
          'clientVersion': '2.0',
          'hl': 'en',
          'gl': 'US',
        },
      },
      {
        'source': 'on_device_youtube_innertube_web_embed',
        'ua':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
        'clientId': '56',
        'clientVersion': '1.20250115.01.00',
        'thirdParty': {'embedUrl': 'https://www.google.com/'},
        'client': {
          'clientName': 'WEB_EMBEDDED_PLAYER',
          'clientVersion': '1.20250115.01.00',
          'hl': 'en',
          'gl': 'US',
        },
      },
    ];

    for (final prof in profiles) {
      try {
        final ua = prof['ua'] as String;
        final res = await http
            .post(
              Uri.parse(
                  'https://www.youtube.com/youtubei/v1/player?prettyPrint=false'),
              headers: {
                'Content-Type': 'application/json',
                'User-Agent': ua,
                'X-YouTube-Client-Name': prof['clientId'] as String,
                'X-YouTube-Client-Version': prof['clientVersion'] as String,
                if (prof['visitorData'] != null)
                  'X-Goog-Visitor-Id': prof['visitorData'] as String,
              },
              body: jsonEncode({
                'videoId': videoId,
                'contentCheckOk': true,
                'racyCheckOk': true,
                'context': {
                  'client': prof['client'],
                  if (prof['thirdParty'] != null)
                    'thirdParty': prof['thirdParty'],
                },
              }),
            )
            .timeout(const Duration(seconds: 12));

        if (res.statusCode != 200) continue;
        final data = jsonDecode(res.body);
        if (data is! Map<String, dynamic>) continue;
        final playStatus =
            (data['playabilityStatus'] as Map?)?['status']?.toString() ?? '';
        if (playStatus != 'OK') continue;

        final details =
            data['videoDetails'] as Map<String, dynamic>? ?? const {};
        final streaming =
            data['streamingData'] as Map<String, dynamic>? ?? const {};
        final muxedFormats =
            (streaming['formats'] as List<dynamic>? ?? const [])
                .whereType<Map<String, dynamic>>()
                .where((f) => (f['url']?.toString() ?? '').isNotEmpty)
                .toList();
        final adaptiveFormats =
            (streaming['adaptiveFormats'] as List<dynamic>? ?? const [])
                .whereType<Map<String, dynamic>>()
                .where((f) => (f['url']?.toString() ?? '').isNotEmpty)
                .toList();

        final m4aAudios = adaptiveFormats
            .where((f) => (f['mimeType']?.toString() ?? '')
                .toLowerCase()
                .startsWith('audio/mp4'))
            .toList()
          ..sort((a, b) => ((b['bitrate'] as num?)?.toInt() ?? 0)
              .compareTo((a['bitrate'] as num?)?.toInt() ?? 0));
        final bestM4a = m4aAudios.isNotEmpty ? m4aAudios.first : null;
        final bestM4aUrl = bestM4a?['url']?.toString();
        final bestM4aSize =
            int.tryParse(bestM4a?['contentLength']?.toString() ?? '') ?? 0;

        final items = <SocialMediaItem>[];
        final seenLabels = <String>{};

        final canMuxAdaptive = !kIsWeb &&
            Platform.isAndroid &&
            bestM4aUrl != null &&
            bestM4aUrl.isNotEmpty;

        if (canMuxAdaptive) {
          final mp4Videos = adaptiveFormats.where((f) {
            final mime = (f['mimeType']?.toString() ?? '').toLowerCase();
            return mime.startsWith('video/mp4') && mime.contains('avc1');
          }).toList()
            ..sort((a, b) => ((b['height'] as num?)?.toInt() ?? 0)
                .compareTo((a['height'] as num?)?.toInt() ?? 0));

          for (final f in mp4Videos) {
            final h = (f['height'] as num?)?.toInt() ?? 0;
            final w = (f['width'] as num?)?.toInt() ?? 0;
            final qLabel = f['qualityLabel']?.toString() ?? '${h}p';
            if (qLabel.isEmpty || !seenLabels.add(qLabel)) continue;
            final vSize =
                int.tryParse(f['contentLength']?.toString() ?? '') ?? 0;
            items.add(
              SocialMediaItem(
                id: 'yt_it_${f['itag']}',
                label: 'Video $qLabel MP4',
                kind: SocialMediaItemKind.video,
                ext: 'mp4',
                mimeType: 'video/mp4',
                width: w,
                height: h,
                filesizeBytes: vSize + bestM4aSize,
                directUrl: f['url'].toString(),
                companionAudioUrl: bestM4aUrl,
                customUserAgent: ua,
              ),
            );
            if (items.length >= 4) break;
          }
        }

        for (final f in muxedFormats) {
          final mime = (f['mimeType']?.toString() ?? '').toLowerCase();
          if (!mime.startsWith('video/mp4')) continue;
          final qLabel = f['qualityLabel']?.toString() ?? '360p';
          if (!seenLabels.add(qLabel)) continue;
          items.add(
            SocialMediaItem(
              id: 'yt_it_mux_${f['itag']}',
              label: 'Video $qLabel MP4',
              kind: SocialMediaItemKind.video,
              ext: 'mp4',
              mimeType: 'video/mp4',
              width: (f['width'] as num?)?.toInt() ?? 0,
              height: (f['height'] as num?)?.toInt() ?? 0,
              filesizeBytes:
                  int.tryParse(f['contentLength']?.toString() ?? '') ?? 0,
              directUrl: f['url'].toString(),
              customUserAgent: ua,
            ),
          );
        }

        if (bestM4a != null && bestM4aUrl != null) {
          items.add(
            SocialMediaItem(
              id: 'yt_it_aud_${bestM4a['itag']}',
              label: 'Audio (M4A)',
              kind: SocialMediaItemKind.audio,
              ext: 'm4a',
              mimeType: 'audio/mp4',
              filesizeBytes: bestM4aSize,
              directUrl: bestM4aUrl,
              customUserAgent: ua,
            ),
          );
        }

        final thumb = 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg';
        items.add(
          SocialMediaItem(
            id: 'yt_thumb',
            label: 'Thumbnail Cover JPG',
            kind: SocialMediaItemKind.image,
            ext: 'jpg',
            mimeType: 'image/jpeg',
            directUrl: thumb,
          ),
        );

        if (items.length <= 1) continue;

        return SocialMediaResolvedPackage(
          platform: SocialMediaPlatform.youtube,
          source: prof['source'] as String,
          title: sanitizeFilename(
            details['title']?.toString() ?? '',
            fallback: 'YouTube_$videoId',
          ),
          author: details['author']?.toString() ?? 'YouTube',
          thumbnailUrl: thumb,
          pageUrl: url,
          durationSec:
              int.tryParse(details['lengthSeconds']?.toString() ?? '') ?? 0,
          items: items,
        );
      } catch (e) {
        debugPrint(
            '[SocialDownloader] InnerTube ${prof['source']} skipped: $e');
      }
    }
    return null;
  }

  static Future<SocialMediaResolvedPackage> _resolveYouTubeOnDevice(
      String url) async {
    final innerTubePkg = await _resolveYouTubeViaInnerTube(url);
    if (innerTubePkg != null) {
      // Non-VR InnerTube streams on BotGuard-protected videos often pass 0..1 MB
      // and then fail with HTTP 403. Upgrade automatically to WebView PO-Token when blocked.
      if (!kIsWeb &&
          Platform.isAndroid &&
          innerTubePkg.source != 'on_device_youtube_innertube_visionos' &&
          innerTubePkg.source != 'on_device_youtube_innertube_vr') {
        final primaryMedia = innerTubePkg.items.firstWhere(
          (i) =>
              i.kind != SocialMediaItemKind.image &&
              (i.directUrl?.isNotEmpty ?? false),
          orElse: () => innerTubePkg.items.first,
        );
        if (primaryMedia.directUrl != null &&
            primaryMedia.directUrl!.contains('googlevideo.com')) {
          final pass1Mb = await isYouTubeStreamPast1Mb(
            primaryMedia.directUrl!,
            userAgent: primaryMedia.customUserAgent ?? _ytIosUa,
          );
          if (!pass1Mb) {
            final wvPkg = await _resolveYouTubeViaAndroidWebView(url);
            if (wvPkg != null && wvPkg.items.length > 1) return wvPkg;
          }
        }
      }
      return innerTubePkg;
    }

    final webViewFallback = await _resolveYouTubeViaAndroidWebView(url);
    if (webViewFallback != null && webViewFallback.items.length > 1) {
      return webViewFallback;
    }

    final yt = YoutubeExplode();
    try {
      final videoId = VideoId(url);
      // Fetch title/author via rate-limit-free oEmbed instead of yt.videos.get()
      // which scrapes HTML watch?v=...&bpctr=9999999999 and triggers HTTP 429.
      String oembedTitle = 'YouTube_${videoId.value}';
      String oembedAuthor = 'YouTube';
      try {
        final oe = await http
            .get(Uri.parse(
                'https://www.youtube.com/oembed?url=https://www.youtube.com/watch?v=${videoId.value}&format=json'))
            .timeout(const Duration(seconds: 6));
        if (oe.statusCode == 200) {
          final m = jsonDecode(oe.body);
          if (m is Map) {
            oembedTitle = m['title']?.toString() ?? oembedTitle;
            oembedAuthor = m['author_name']?.toString() ?? oembedAuthor;
          }
        }
      } catch (_) {}

      final manifest = await yt.videos.streamsClient.getManifest(
        videoId,
        ytClients: [
          YoutubeApiClient.androidVr,
          YoutubeApiClient.tv,
          YoutubeApiClient.ios,
        ],
      );

      final items = <SocialMediaItem>[];

      // Muxed MP4 streams (video + audio together, playable standalone on phone/cloud)
      final muxedMp4 = manifest.muxed
          .where((s) => s.container.name.toLowerCase() == 'mp4')
          .toList()
        ..sort((a, b) => b.bitrate.compareTo(a.bitrate));

      final seenLabels = <String>{};
      for (final s in muxedMp4) {
        final qLabel = s.qualityLabel;
        if (!seenLabels.add(qLabel)) continue;
        items.add(
          SocialMediaItem(
            id: 'yt_mux_${s.tag}',
            label: 'Video $qLabel MP4',
            kind: SocialMediaItemKind.video,
            ext: 'mp4',
            mimeType: 'video/mp4',
            width: s.videoResolution.width,
            height: s.videoResolution.height,
            filesizeBytes: s.size.totalBytes,
            directUrl: s.url.toString(),
            ytStreamInfo: s,
          ),
        );
      }

      // Highest Audio-only stream
      final audioStreams = manifest.audioOnly.toList()
        ..sort((a, b) => b.bitrate.compareTo(a.bitrate));
      if (audioStreams.isNotEmpty) {
        final m4aAudio = audioStreams
            .where((a) =>
                a.container.name.toLowerCase() == 'mp4' ||
                a.container.name.toLowerCase() == 'm4a')
            .toList();
        final bestAudio =
            m4aAudio.isNotEmpty ? m4aAudio.first : audioStreams.first;
        final ext = bestAudio.container.name.toLowerCase() == 'mp4'
            ? 'm4a'
            : bestAudio.container.name.toLowerCase();
        items.add(
          SocialMediaItem(
            id: 'yt_aud_${bestAudio.tag}',
            label: 'Audio (${ext.toUpperCase()})',
            kind: SocialMediaItemKind.audio,
            ext: ext,
            mimeType: ext == 'm4a' ? 'audio/mp4' : 'audio/webm',
            filesizeBytes: bestAudio.size.totalBytes,
            directUrl: bestAudio.url.toString(),
            ytStreamInfo: bestAudio,
          ),
        );
      }

      final thumb = 'https://i.ytimg.com/vi/${videoId.value}/hqdefault.jpg';
      items.add(
        SocialMediaItem(
          id: 'yt_thumb',
          label: 'Thumbnail Cover JPG',
          kind: SocialMediaItemKind.image,
          ext: 'jpg',
          mimeType: 'image/jpeg',
          directUrl: thumb,
        ),
      );

      if (items.isEmpty) {
        throw Exception('No downloadable YouTube streams were returned.');
      }

      return SocialMediaResolvedPackage(
        platform: SocialMediaPlatform.youtube,
        source: 'on_device_youtube_explode',
        title:
            sanitizeFilename(oembedTitle, fallback: 'YouTube_${videoId.value}'),
        author: oembedAuthor,
        thumbnailUrl: thumb,
        pageUrl: url,
        durationSec: 0,
        items: items,
      );
    } finally {
      yt.close();
    }
  }

  static Future<SocialMediaResolvedPackage?> _resolveXOnDevice(
    http.Client client,
    String rawUrl,
  ) async {
    var targetUrl = rawUrl;
    if (rawUrl.toLowerCase().contains('t.co/')) {
      try {
        final req = http.Request('GET', Uri.parse(rawUrl))
          ..followRedirects = true;
        final streamed =
            await client.send(req).timeout(const Duration(seconds: 10));
        await streamed.stream.drain<void>();
        if (streamed.request?.url != null) {
          targetUrl = streamed.request!.url.toString();
        }
      } catch (_) {}
    }

    final match = RegExp(
      r'(?:x\.com|twitter\.com)/([A-Za-z0-9_]+)/status/(\d+)',
      caseSensitive: false,
    ).firstMatch(targetUrl);
    if (match == null) return null;

    final user = match.group(1)!;
    final statusId = match.group(2)!;

    for (final host in const ['api.fxtwitter.com', 'api.vxtwitter.com']) {
      try {
        final uri = host == 'api.fxtwitter.com'
            ? Uri.parse('https://api.fxtwitter.com/$user/status/$statusId')
            : Uri.parse('https://api.vxtwitter.com/$user/status/$statusId');
        final res = await client.get(uri, headers: const {
          'User-Agent': 'CloudeX/1.0'
        }).timeout(const Duration(seconds: 14));
        if (res.statusCode != 200) continue;

        final jsonMap = jsonDecode(res.body);
        if (jsonMap is! Map<String, dynamic>) continue;

        if (host == 'api.fxtwitter.com') {
          final parsed = _parseFxTwitterJson(jsonMap, user, statusId);
          if (parsed != null) return parsed;
        } else {
          final parsed = _parseVxTwitterJson(jsonMap, user, statusId);
          if (parsed != null) return parsed;
        }
      } catch (_) {}
    }
    return null;
  }

  static SocialMediaResolvedPackage? _parseFxTwitterJson(
    Map<String, dynamic> data,
    String user,
    String statusId,
  ) {
    final tweet = data['tweet'];
    if (tweet is! Map) return null;
    final media = tweet['media'];
    if (media is! Map) return null;

    final items = <SocialMediaItem>[];
    final videos = media['videos'] is List ? media['videos'] as List : const [];
    final photos = media['photos'] is List ? media['photos'] as List : const [];

    for (int i = 0; i < videos.length; i++) {
      final v = videos[i];
      if (v is! Map || v['url'] == null) continue;
      final h = (v['height'] as num?)?.toInt() ?? 0;
      items.add(
        SocialMediaItem(
          id: 'x_vid_$i',
          label: videos.length > 1
              ? 'Video ${i + 1} (${h > 0 ? '${h}p' : 'HD'} MP4)'
              : 'Video (${h > 0 ? '${h}p' : 'HD'} MP4)',
          kind: SocialMediaItemKind.video,
          ext: 'mp4',
          mimeType: 'video/mp4',
          width: (v['width'] as num?)?.toInt() ?? 0,
          height: h,
          directUrl: v['url'].toString(),
        ),
      );
    }

    for (int i = 0; i < photos.length; i++) {
      final p = photos[i];
      if (p is! Map || p['url'] == null) continue;
      items.add(
        SocialMediaItem(
          id: 'x_img_$i',
          label: photos.length > 1 ? 'Photo ${i + 1} HD' : 'Photo HD',
          kind: SocialMediaItemKind.image,
          ext: 'jpg',
          mimeType: 'image/jpeg',
          width: (p['width'] as num?)?.toInt() ?? 0,
          height: (p['height'] as num?)?.toInt() ?? 0,
          directUrl: p['url'].toString(),
        ),
      );
    }

    if (items.isEmpty) return null;
    final authorMap =
        tweet['author'] is Map ? tweet['author'] as Map : const {};
    final author =
        (authorMap['name'] ?? authorMap['screen_name'] ?? user).toString();
    final rawText = (tweet['text'] ?? '')
        .toString()
        .replaceAll(RegExp(r'https?://\S+'), '')
        .trim();
    final title = sanitizeFilename(
      rawText.isNotEmpty ? rawText : 'X_${author}_$statusId',
      fallback: 'X_$statusId',
    );
    final thumb = (videos.isNotEmpty && videos.first is Map)
        ? (videos.first['thumbnail_url'] ?? '').toString()
        : (photos.isNotEmpty && photos.first is Map)
            ? (photos.first['url'] ?? '').toString()
            : '';

    return SocialMediaResolvedPackage(
      platform: SocialMediaPlatform.x,
      source: 'on_device_fxtwitter',
      title: title,
      author: author,
      thumbnailUrl: thumb,
      durationSec: (videos.isNotEmpty && videos.first is Map)
          ? ((videos.first['duration'] as num?)?.round() ?? 0)
          : 0,
      items: items,
    );
  }

  static SocialMediaResolvedPackage? _parseVxTwitterJson(
    Map<String, dynamic> data,
    String user,
    String statusId,
  ) {
    final mediaExtended = data['media_extended'];
    if (mediaExtended is! List || mediaExtended.isEmpty) return null;

    final items = <SocialMediaItem>[];
    for (int i = 0; i < mediaExtended.length; i++) {
      final m = mediaExtended[i];
      if (m is! Map || m['url'] == null) continue;
      final type = (m['type'] ?? '').toString().toLowerCase();
      final isVid = type == 'video' || type == 'gif';
      items.add(
        SocialMediaItem(
          id: 'vx_$i',
          label: isVid ? 'Video ${i + 1} MP4' : 'Photo ${i + 1} JPG',
          kind: isVid ? SocialMediaItemKind.video : SocialMediaItemKind.image,
          ext: isVid ? 'mp4' : 'jpg',
          mimeType: isVid ? 'video/mp4' : 'image/jpeg',
          directUrl: m['url'].toString(),
        ),
      );
    }

    if (items.isEmpty) return null;
    final rawText = (data['text'] ?? '')
        .toString()
        .replaceAll(RegExp(r'https?://\S+'), '')
        .trim();
    return SocialMediaResolvedPackage(
      platform: SocialMediaPlatform.x,
      source: 'on_device_vxtwitter',
      title: sanitizeFilename(
        rawText.isNotEmpty ? rawText : 'X_${user}_$statusId',
        fallback: 'X_$statusId',
      ),
      author: (data['user_name'] ?? user).toString(),
      thumbnailUrl: (mediaExtended.first is Map)
          ? (mediaExtended.first['thumbnail_url'] ??
                  mediaExtended.first['url'] ??
                  '')
              .toString()
          : '',
      durationSec: 0,
      items: items,
    );
  }

  static Future<SocialMediaResolvedPackage?> _resolveTikTokOnDevice(
    http.Client client,
    String rawUrl,
  ) async {
    final apiUri = Uri.parse(
      'https://www.tikwm.com/api/?url=${Uri.encodeComponent(rawUrl)}&hd=1',
    );
    final res = await client.get(apiUri, headers: const {
      'User-Agent': 'CloudeX/1.0'
    }).timeout(const Duration(seconds: 16));
    if (res.statusCode != 200) return null;

    final decoded = jsonDecode(res.body);
    if (decoded is! Map<String, dynamic> ||
        decoded['code'] != 0 ||
        decoded['data'] is! Map) {
      return null;
    }
    final d = decoded['data'] as Map<String, dynamic>;
    final items = <SocialMediaItem>[];

    final images = d['images'] is List ? d['images'] as List : const [];
    if (images.isNotEmpty) {
      for (int i = 0; i < images.length; i++) {
        final imgUrl = images[i]?.toString() ?? '';
        if (imgUrl.isEmpty) continue;
        items.add(
          SocialMediaItem(
            id: 'tt_img_$i',
            label: 'Photo ${i + 1}',
            kind: SocialMediaItemKind.image,
            ext: 'jpg',
            mimeType: 'image/jpeg',
            directUrl: imgUrl,
          ),
        );
      }
    } else {
      if ((d['hdplay']?.toString() ?? '').isNotEmpty) {
        items.add(
          SocialMediaItem(
            id: 'tt_hd',
            label: 'Video HD (No Watermark)',
            kind: SocialMediaItemKind.video,
            ext: 'mp4',
            mimeType: 'video/mp4',
            height: 1080,
            filesizeBytes: (d['hd_size'] as num?)?.toInt() ?? 0,
            directUrl: d['hdplay'].toString(),
          ),
        );
      }
      if ((d['play']?.toString() ?? '').isNotEmpty) {
        items.add(
          SocialMediaItem(
            id: 'tt_sd',
            label: 'Video SD (No Watermark)',
            kind: SocialMediaItemKind.video,
            ext: 'mp4',
            mimeType: 'video/mp4',
            height: 720,
            filesizeBytes: (d['size'] as num?)?.toInt() ?? 0,
            directUrl: d['play'].toString(),
          ),
        );
      }
    }

    if ((d['music']?.toString() ?? '').isNotEmpty) {
      items.add(
        SocialMediaItem(
          id: 'tt_audio',
          label: 'Original Audio MP3',
          kind: SocialMediaItemKind.audio,
          ext: 'mp3',
          mimeType: 'audio/mpeg',
          directUrl: d['music'].toString(),
        ),
      );
    }

    if (items.isEmpty) return null;
    final authorMap = d['author'] is Map ? d['author'] as Map : const {};
    final author =
        (authorMap['nickname'] ?? authorMap['unique_id'] ?? '').toString();
    final title = sanitizeFilename(
      (d['title'] ?? 'TikTok_${d['id'] ?? 'video'}').toString(),
      fallback: 'TikTok_${d['id'] ?? 'media'}',
    );

    return SocialMediaResolvedPackage(
      platform: SocialMediaPlatform.tiktok,
      source: 'on_device_tikwm',
      title: title,
      author: author,
      thumbnailUrl: (d['cover'] ?? d['origin_cover'] ?? '').toString(),
      durationSec: (d['duration'] as num?)?.toInt() ?? 0,
      items: items,
    );
  }

  /// Downloads each chosen [SocialMediaItem] to a temporary file and immediately
  /// uploads it into the user's CloudeX Cloud via [CloudState.uploadFile].
  /// Cleans up temporary files automatically so phone storage stays clean.
  @visibleForTesting
  static String? extractYouTubeVideoIdForTest(
          SocialMediaResolvedPackage package) =>
      _extractYouTubeVideoId(package)?.value;

  @visibleForTesting
  static Future<bool> downloadChunkedRangeForTest({
    required http.Client client,
    required String url,
    required File outputFile,
    String userAgent = _ytAndroidVrUa,
    int expectedTotalBytes = 0,
    int chunkSize = 4 * 1024 * 1024,
    void Function(int downloaded, int total)? onBytes,
  }) =>
      _downloadChunkedRange(
        client: client,
        url: url,
        outputFile: outputFile,
        userAgent: userAgent,
        expectedTotalBytes: expectedTotalBytes,
        chunkSize: chunkSize,
        onBytes: onBytes,
      );

  static VideoId? _extractYouTubeVideoId(SocialMediaResolvedPackage package) {
    final fromPage = VideoId.parseVideoId(package.pageUrl);
    if (fromPage != null && fromPage.isNotEmpty) return VideoId(fromPage);
    final thumbMatch = RegExp(
      r'ytimg\.com/vi(?:_webp)?/([A-Za-z0-9_-]{11})',
    ).firstMatch(package.thumbnailUrl);
    if (thumbMatch != null) return VideoId(thumbMatch.group(1)!);
    final titleMatch = RegExp(
      r'^YouTube_([A-Za-z0-9_-]{11})$',
    ).firstMatch(package.title);
    if (titleMatch != null) return VideoId(titleMatch.group(1)!);
    return null;
  }

  /// Downloads a YouTube googlevideo.com stream using HTTP `Range: bytes=...`
  /// headers (or `&range=start-end` fallback) with exact byte-offset resume and
  /// `clen` completeness verification so transient 4G drops or anti-burst limits
  /// never corrupt or abort downloads.
  static Future<bool> _downloadChunkedRange({
    required http.Client client,
    required String url,
    required File outputFile,
    required String userAgent,
    Map<String, String>? extraHeaders,
    bool preferHttpRangeHeader = true,
    int expectedTotalBytes = 0,
    int chunkSize = 2 * 1024 * 1024, // 2 MB reliable chunks
    int maxParallelWorkers = 1,
    void Function(int downloaded, int total)? onBytes,
  }) async {
    const maxChunkRetries = 5;
    final parsedUri = Uri.parse(url);
    final urlClen = int.tryParse(parsedUri.queryParameters['clen'] ?? '') ?? 0;
    int totalBytes = urlClen > 0 ? urlClen : expectedTotalBytes;

    // Strip any stale `range` query parameter so our range header/query is authoritative.
    final cleanParams = Map<String, String>.from(parsedUri.queryParameters)
      ..remove('range');
    final cleanBaseUrl = parsedUri
        .replace(queryParameters: cleanParams.isEmpty ? null : cleanParams)
        .toString();
    final sep = cleanBaseUrl.contains('?') ? '&' : '?';

    final resumeFile = File('${outputFile.path}.resume.json');
    final resourceQuery = <String, String>{};
    for (final key in const ['id', 'itag', 'clen', 'mime', 'source']) {
      final value = parsedUri.queryParameters[key];
      if (value != null) resourceQuery[key] = value;
    }
    final resourceKey = parsedUri
        .replace(
          queryParameters: resourceQuery.isEmpty ? null : resourceQuery,
        )
        .toString();
    var resumeOffset = 0;
    try {
      final saved = await resumeFile.exists()
          ? jsonDecode(await resumeFile.readAsString())
          : null;
      final savedTotal =
          saved is Map ? (saved['totalBytes'] as num?)?.toInt() ?? 0 : 0;
      final matches = saved is Map &&
          saved['resource'] == resourceKey &&
          (savedTotal == 0 || totalBytes == 0 || savedTotal == totalBytes) &&
          await outputFile.exists();
      if (matches) {
        resumeOffset = await outputFile.length();
        if (totalBytes > 0 && resumeOffset > totalBytes) resumeOffset = 0;
      }
      if (!matches || resumeOffset == 0) {
        if (await outputFile.exists()) await outputFile.delete();
        await resumeFile.writeAsString(jsonEncode({
          'resource': resourceKey,
          'totalBytes': totalBytes,
        }));
      }
    } catch (_) {
      if (await outputFile.exists()) await outputFile.delete();
      resumeOffset = 0;
      await resumeFile.writeAsString(jsonEncode({
        'resource': resourceKey,
        'totalBytes': totalBytes,
      }));
    }
    if (totalBytes > 0 && resumeOffset == totalBytes) {
      if (await resumeFile.exists()) await resumeFile.delete();
      return true;
    }

    // Parallel 2-worker path when size is known > 1 chunk
    if (totalBytes > chunkSize && maxParallelWorkers > 1) {
      final chunks = <({int start, int end})>[];
      for (int s = 0; s < totalBytes; s += chunkSize) {
        chunks
            .add((start: s, end: (s + chunkSize - 1).clamp(s, totalBytes - 1)));
      }
      final raf = await outputFile.open(mode: FileMode.write);
      try {
        raf.truncateSync(totalBytes);
        var nextIdx = 0;
        var totalDownloaded = 0;
        Object? fatalError;
        var useHeaderMode = preferHttpRangeHeader;

        Future<void> worker() async {
          while (fatalError == null) {
            final idx = nextIdx++;
            if (idx >= chunks.length) break;
            final ch = chunks[idx];
            final expectedLen = ch.end - ch.start + 1;
            var done = false;
            Object? lastErr;
            for (int attempt = 1; attempt <= maxChunkRetries; attempt++) {
              if (fatalError != null) return;
              var attemptBytes = 0;
              final builder = BytesBuilder(copy: false);
              try {
                final targetUrl = useHeaderMode
                    ? cleanBaseUrl
                    : '$cleanBaseUrl${sep}range=${ch.start}-${ch.end}';
                final req = http.Request('GET', Uri.parse(targetUrl));
                req.headers['User-Agent'] = userAgent;
                req.headers['Accept'] = '*/*';
                if (useHeaderMode) {
                  req.headers['Range'] = 'bytes=${ch.start}-${ch.end}';
                }
                if (extraHeaders != null) {
                  req.headers.addAll(extraHeaders);
                }
                final resp =
                    await client.send(req).timeout(const Duration(seconds: 30));
                if (resp.statusCode != 200 && resp.statusCode != 206) {
                  try {
                    await resp.stream.drain<void>();
                  } catch (_) {}
                  // Auto-toggle once between HTTP Range header and ?range= query param
                  if (attempt == 1 &&
                      (resp.statusCode == 400 || resp.statusCode == 403)) {
                    useHeaderMode = !useHeaderMode;
                    continue;
                  }
                  final err =
                      Exception('Download failed (HTTP ${resp.statusCode})');
                  if (resp.statusCode == 403 ||
                      resp.statusCode == 404 ||
                      resp.statusCode == 410) {
                    fatalError = err;
                    return;
                  }
                  lastErr = err;
                  await Future.delayed(Duration(milliseconds: 400 * attempt));
                  continue;
                }
                await for (final data
                    in resp.stream.timeout(const Duration(seconds: 30))) {
                  if (fatalError != null) return;
                  builder.add(data);
                  attemptBytes += data.length;
                  totalDownloaded += data.length;
                  onBytes?.call(
                      totalDownloaded.clamp(0, totalBytes), totalBytes);
                }
                final bytes = builder.takeBytes();
                if (bytes.length < expectedLen) {
                  totalDownloaded -= attemptBytes;
                  lastErr = Exception(
                      'Incomplete chunk (${bytes.length}/$expectedLen bytes)');
                  await Future.delayed(Duration(milliseconds: 400 * attempt));
                  continue;
                }
                raf.setPositionSync(ch.start);
                raf.writeFromSync(bytes, 0, expectedLen);
                done = true;
                break;
              } catch (e) {
                totalDownloaded -= attemptBytes;
                lastErr = e;
                final msg = e.toString();
                if (msg.contains('HTTP 403') ||
                    msg.contains('HTTP 404') ||
                    msg.contains('HTTP 410')) {
                  fatalError = e;
                  return;
                }
                await Future.delayed(Duration(milliseconds: 400 * attempt));
              }
            }
            if (!done && fatalError == null) {
              fatalError = lastErr ?? Exception('Chunk download interrupted');
              return;
            }
          }
        }

        final workerCount = chunks.length < maxParallelWorkers
            ? chunks.length
            : maxParallelWorkers;
        await Future.wait(List.generate(workerCount, (_) => worker()));
        if (fatalError != null) throw fatalError!;
        raf.flushSync();
        await raf.close();
        return true;
      } catch (_) {
        try {
          await raf.close();
        } catch (_) {}
        rethrow;
      }
    }

    int offset = resumeOffset;
    var useHeaderMode = preferHttpRangeHeader;
    final raf = await outputFile.open(
      mode: offset > 0 ? FileMode.append : FileMode.write,
    );
    try {
      while (true) {
        final end = totalBytes > 0
            ? (offset + chunkSize - 1).clamp(offset, totalBytes - 1)
            : (offset + chunkSize - 1);

        int chunkReceived = 0;
        Object? lastChunkError;
        bool chunkSucceeded = false;

        for (int attempt = 1; attempt <= maxChunkRetries; attempt++) {
          final attemptStartOffset = offset;
          chunkReceived = 0;
          // Roll back any partial bytes from a dropped attempt cleanly.
          raf.setPositionSync(attemptStartOffset);
          raf.truncateSync(attemptStartOffset);

          try {
            final chunkUrl = useHeaderMode
                ? cleanBaseUrl
                : '$cleanBaseUrl${sep}range=$offset-$end';
            final req = http.Request('GET', Uri.parse(chunkUrl));
            req.headers['User-Agent'] = userAgent;
            req.headers['Accept'] = '*/*';
            req.headers['Connection'] = 'keep-alive';
            if (useHeaderMode) {
              req.headers['Range'] = 'bytes=$offset-$end';
            }
            if (extraHeaders != null) {
              req.headers.addAll(extraHeaders);
            }
            final resp =
                await client.send(req).timeout(const Duration(seconds: 45));

            final responseRange = resp.headers['content-range'];
            final returnedStart = responseRange == null
                ? null
                : int.tryParse(
                    RegExp(r'^bytes\s+(\d+)-')
                            .firstMatch(responseRange)
                            ?.group(1) ??
                        '',
                  );
            final ignoredRange = resp.statusCode == 200 &&
                offset > 0 &&
                (resp.contentLength == null ||
                    (totalBytes > 0 && resp.contentLength == totalBytes));
            if (ignoredRange ||
                (resp.statusCode == 206 &&
                    returnedStart != null &&
                    returnedStart != offset)) {
              try {
                await resp.stream.drain<void>();
              } catch (_) {}
              if (ignoredRange) {
                // Restart cleanly when the origin ignores Range rather than append a full body.
                raf.truncateSync(0);
                offset = 0;
                useHeaderMode = !useHeaderMode;
                continue;
              }
              throw Exception(
                  'The stream resumed at an unexpected byte offset.');
            }

            if (resp.statusCode != 200 && resp.statusCode != 206) {
              try {
                await resp.stream.drain<void>();
              } catch (_) {}
              if (attempt == 1 &&
                  (resp.statusCode == 400 || resp.statusCode == 403)) {
                useHeaderMode = !useHeaderMode;
                continue;
              }
              final err =
                  Exception('Download failed (HTTP ${resp.statusCode})');
              if (resp.statusCode == 403 ||
                  resp.statusCode == 404 ||
                  resp.statusCode == 410) {
                throw err;
              }
              lastChunkError = err;
              if (attempt < maxChunkRetries) {
                await Future.delayed(Duration(milliseconds: 600 * attempt));
                continue;
              }
              throw err;
            }

            final cr = resp.headers['content-range'];
            if (cr != null && cr.contains('/')) {
              final parsed = int.tryParse(cr.split('/').last.trim());
              if (parsed != null && parsed > 0) {
                totalBytes = parsed;
              }
            }

            await for (final data
                in resp.stream.timeout(const Duration(seconds: 45))) {
              raf.writeFromSync(data);
              chunkReceived += data.length;
              offset += data.length;
              onBytes?.call(offset, totalBytes);
            }
            chunkSucceeded = true;
            lastChunkError = null;
            break;
          } catch (e) {
            offset = attemptStartOffset;
            lastChunkError = e;
            final msg = e.toString();
            final isExpiredAuth = msg.contains('HTTP 403') ||
                msg.contains('HTTP 404') ||
                msg.contains('HTTP 410');
            if (isExpiredAuth || attempt >= maxChunkRetries) {
              rethrow;
            }
            await Future.delayed(Duration(milliseconds: 600 * attempt));
          }
        }

        if (!chunkSucceeded) {
          throw (lastChunkError ?? Exception('Chunk download interrupted'));
        }
        if (chunkReceived == 0) break;
        if (totalBytes > 0 && offset >= totalBytes) break;
        if (totalBytes <= 0 && chunkReceived < chunkSize) break;
      }

      raf.flushSync();
      await raf.close();
      if (offset <= 0 || (totalBytes > 0 && offset < totalBytes)) {
        throw Exception(
          'YouTube stream interrupted ($offset/${totalBytes > 0 ? totalBytes : '?'} bytes)',
        );
      }
      if (await resumeFile.exists()) await resumeFile.delete();
      return true;
    } catch (_) {
      try {
        await raf.close();
      } catch (_) {}
      rethrow;
    }
  }

  static Future<void> _downloadStreamInfoWithResume({
    required http.Client client,
    required YoutubeExplode yt,
    required StreamInfo streamInfo,
    required File outputFile,
    String userAgent = _ytAndroidVrUa,
    void Function(int downloaded, int total)? onBytes,
  }) async {
    final total = streamInfo.size.totalBytes;
    try {
      await _downloadChunkedRange(
        client: client,
        url: streamInfo.url.toString(),
        outputFile: outputFile,
        userAgent: userAgent,
        expectedTotalBytes: total,
        onBytes: onBytes,
      );
      return;
    } catch (rangeErr) {
      // A resumed partial must never be replaced by a stream from byte zero.
      if (await outputFile.exists() && await outputFile.length() > 0) {
        rethrow;
      }
      debugPrint(
        '[SocialDownloader] Range stream fallback to streamsClient.get: $rangeErr',
      );
    }

    final stream = yt.videos.streamsClient.get(streamInfo);
    final sink = outputFile.openWrite();
    int downloaded = 0;
    try {
      await for (final chunk in stream.timeout(const Duration(seconds: 45))) {
        sink.add(chunk);
        downloaded += chunk.length;
        onBytes?.call(downloaded, total);
      }
      await sink.flush();
      await sink.close();
      if (downloaded <= 0 || (total > 0 && downloaded < total)) {
        throw Exception(
          'YouTube stream interrupted ($downloaded/$total bytes)',
        );
      }
    } catch (_) {
      try {
        await sink.close();
      } catch (_) {}
      rethrow;
    }
  }

  static String _sourceOriginForPackage(SocialMediaResolvedPackage package) {
    switch (package.platform) {
      case SocialMediaPlatform.youtube:
        return 'YouTube Link';
      case SocialMediaPlatform.tiktok:
        return 'TikTok Link';
      case SocialMediaPlatform.x:
        return 'X (Twitter) Link';
      case SocialMediaPlatform.facebook:
        return 'Facebook Link';
      case SocialMediaPlatform.instagram:
        return 'Instagram Link';
      case SocialMediaPlatform.telegram:
        return 'Telegram Link';
      case SocialMediaPlatform.googleDrive:
        return 'Google Drive Link';
      case SocialMediaPlatform.web:
      case SocialMediaPlatform.unknown:
        final host = Uri.tryParse(package.pageUrl)?.host ?? '';
        if (host.isNotEmpty) {
          final cleanHost = host.replaceFirst(RegExp(r'^www\.'), '');
          return 'Web ($cleanHost)';
        }
        return 'Web Link';
    }
  }

  static Future<int> downloadAndUploadToCloud({
    required CloudState cloudState,
    required SocialMediaResolvedPackage package,
    required List<SocialMediaItem> items,
    String? targetFolder,
    bool isVault = false,
    void Function(double progress, String statusText)? onProgress,
  }) async {
    if (kIsWeb) {
      throw Exception(
        'Direct download-to-cloud streaming requires mobile/desktop local staging.',
      );
    }
    if (items.isEmpty) return 0;

    final key = package.resumeKey.isNotEmpty
        ? package.resumeKey.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_')
        : sha256
            .convert(utf8.encode('${package.pageUrl}|${package.title}'))
            .toString()
            .substring(0, 24);
    final supportDir = await getApplicationSupportDirectory();
    final stageDir = Directory(
      '${supportDir.path}${Platform.pathSeparator}cdx_social_jobs${Platform.pathSeparator}$key',
    );
    await stageDir.create(recursive: true);

    final secret = await getCustomBackendSecret();
    final customBackend = await getCustomBackendUrl();

    int uploadedCount = 0;
    try {
      for (int i = 0; i < items.length; i++) {
        final item = items[i];
        final suffix = items.length > 1 ? '_${i + 1}' : '';
        final fileName = '${package.title}$suffix.${item.ext}';
        final localFile = File(
          '${stageDir.path}${Platform.pathSeparator}$fileName',
        );

        final baseStep = i / items.length;
        final stepSpan = 1.0 / items.length;

        onProgress?.call(
          baseStep + stepSpan * 0.05,
          'Downloading ${i + 1}/${items.length}: $fileName',
        );

        if (item.sabrContext != null) {
          final ctx = item.sabrContext!;
          final sabrClient = http.Client();
          try {
            final isVideo = item.kind == SocialMediaItemKind.video;
            final audioStageFile =
                isVideo ? File('${localFile.path}.aud.m4a') : localFile;
            final sabrRes = await SabrYouTubeDownloader.downloadSabrStreams(
              client: sabrClient,
              sabrUrl: (ctx['sabrUrl'] ?? '').toString(),
              sabrPostBase64: (ctx['sabrPostBase64'] ?? '').toString(),
              videoId: (ctx['videoId'] ?? '').toString(),
              durationSec: (ctx['durationSec'] as num?)?.toInt() ?? 0,
              videoItag:
                  isVideo ? ((ctx['videoItag'] as num?)?.toInt() ?? 135) : 0,
              videoLmt: isVideo ? ((ctx['videoLmt'] as num?)?.toInt() ?? 0) : 0,
              audioItag: (ctx['audioItag'] as num?)?.toInt() ?? 140,
              audioLmt: (ctx['audioLmt'] as num?)?.toInt() ?? 0,
              expectedVideoBytes:
                  isVideo ? ((ctx['videoBytes'] as num?)?.toInt() ?? 0) : 0,
              expectedAudioBytes: (ctx['audioBytes'] as num?)?.toInt() ?? 0,
              userAgent: (ctx['userAgent'] ?? _browserUa).toString(),
              cookie: (ctx['cookie'] ?? '').toString(),
              outputVideoFile: isVideo ? localFile : null,
              outputAudioFile: audioStageFile,
              onProgress: (downloaded, total) {
                if (total > 0) {
                  final frac = (downloaded / total).clamp(0.0, 1.0);
                  onProgress?.call(
                    baseStep + stepSpan * (0.05 + frac * 0.50),
                    'Downloading ${i + 1}/${items.length} (${(frac * 100).round()}%)...',
                  );
                }
              },
            );

            if (isVideo) {
              if (sabrRes.videoBytes <= 0 || !await localFile.exists()) {
                throw Exception('SABR download produced empty video file');
              }
              final vidId = (ctx['videoId'] ?? '').toString();
              await _ensureMp4FtypInit(
                  sabrClient, localFile, vidId, sabrRes.videoItag);
              if (sabrRes.audioBytes > 0 && await audioStageFile.exists()) {
                await _ensureMp4FtypInit(
                    sabrClient, audioStageFile, vidId, sabrRes.audioItag);
                onProgress?.call(
                  baseStep + stepSpan * 0.58,
                  'Merging HD audio track...',
                );
                final muxedFile = File('${localFile.path}.muxed.mp4');
                final muxedOk = !kIsWeb && Platform.isAndroid
                    ? await _muxChannel.invokeMethod<bool>(
                        'muxVideoAndAudio',
                        {
                          'videoPath': localFile.path,
                          'audioPath': audioStageFile.path,
                          'outputPath': muxedFile.path,
                        },
                      )
                    : false;
                if (muxedOk == true &&
                    await muxedFile.exists() &&
                    await muxedFile.length() > 0) {
                  await localFile.delete();
                  await muxedFile.rename(localFile.path);
                }
                try {
                  if (await audioStageFile.exists())
                    await audioStageFile.delete();
                } catch (_) {}
              }
            } else {
              if (sabrRes.audioBytes <= 0 || !await localFile.exists()) {
                throw Exception('SABR download produced empty audio file');
              }
              await _ensureMp4FtypInit(
                sabrClient,
                localFile,
                (ctx['videoId'] ?? '').toString(),
                sabrRes.audioItag,
              );
            }
          } finally {
            sabrClient.close();
          }
        } else if (item.ytStreamInfo != null) {
          final yt = YoutubeExplode();
          final httpClient = http.Client();
          try {
            try {
              await _downloadStreamInfoWithResume(
                client: httpClient,
                yt: yt,
                streamInfo: item.ytStreamInfo!,
                outputFile: localFile,
                onBytes: (downloaded, total) {
                  if (total > 0) {
                    final frac = (downloaded / total).clamp(0.0, 1.0);
                    onProgress?.call(
                      baseStep + stepSpan * (0.05 + frac * 0.50),
                      'Downloading ${i + 1}/${items.length} (${(frac * 100).round()}%)...',
                    );
                  }
                },
              );
            } catch (streamErr) {
              final vidId = _extractYouTubeVideoId(package);
              if (vidId == null) rethrow;
              onProgress?.call(
                baseStep + stepSpan * 0.08,
                'Refreshing YouTube stream…',
              );
              final freshManifest = await yt.videos.streamsClient.getManifest(
                vidId,
                ytClients: [
                  YoutubeApiClient.androidVr,
                  YoutubeApiClient.tv,
                  YoutubeApiClient.ios,
                ],
              ).timeout(const Duration(seconds: 18));
              final muxedFallback = freshManifest.muxed.isNotEmpty
                  ? freshManifest.muxed.withHighestBitrate()
                  : null;
              final freshStream = item.kind == SocialMediaItemKind.audio
                  ? (freshManifest.audioOnly.isNotEmpty
                      ? freshManifest.audioOnly.withHighestBitrate()
                      : null)
                  : (muxedFallback ??
                      (freshManifest.videoOnly.isNotEmpty
                          ? freshManifest.videoOnly.withHighestBitrate()
                          : null));
              if (freshStream == null) rethrow;
              await _downloadStreamInfoWithResume(
                client: httpClient,
                yt: yt,
                streamInfo: freshStream,
                outputFile: localFile,
                onBytes: (downloaded, total) {
                  if (total > 0) {
                    final frac = (downloaded / total).clamp(0.0, 1.0);
                    onProgress?.call(
                      baseStep + stepSpan * (0.05 + frac * 0.50),
                      'Downloading ${i + 1}/${items.length} (${(frac * 100).round()}%)...',
                    );
                  }
                },
              );
            }
          } finally {
            httpClient.close();
            yt.close();
          }
        } else {
          final dlUrl = item.directUrl;
          if (dlUrl == null || dlUrl.isEmpty) {
            throw Exception('Missing download URL for ${item.label}');
          }
          bool downloadedSilentVideoOnly =
              item.kind == SocialMediaItemKind.video &&
                  ((item.companionAudioUrl?.isNotEmpty ?? false) ||
                      (item.id.startsWith('yt_it_') &&
                          !item.id.startsWith('yt_it_mux_')));
          StreamManifest? fallbackManifest;
          SocialMediaResolvedPackage? webViewPkg;
          final ytExtraHeaders = <String, String>{
            if (item.refererUrl != null && item.refererUrl!.isNotEmpty) ...{
              'Referer': item.refererUrl!,
              'Origin': 'https://m.youtube.com',
            },
            if (item.cookieHeader != null && item.cookieHeader!.isNotEmpty)
              'Cookie': item.cookieHeader!,
          };
          final client = http.Client();
          // Start companion audio downloading in parallel ONLY for non-PO-token VR/WebView URLs
          Future<bool>? earlyAudio;
          final earlyCompanion = item.companionAudioUrl;
          if (downloadedSilentVideoOnly &&
              earlyCompanion != null &&
              earlyCompanion.isNotEmpty &&
              !kIsWeb &&
              Platform.isAndroid &&
              (item.id.startsWith('yt_wv_') ||
                  package.source == 'on_device_youtube_innertube_vr')) {
            earlyAudio = _downloadChunkedRange(
              client: client,
              url: earlyCompanion,
              outputFile: File('${localFile.path}.aud.m4a'),
              userAgent: item.customUserAgent ?? _ytIosUa,
              extraHeaders: ytExtraHeaders.isEmpty ? null : ytExtraHeaders,
            ).catchError((_) => false);
          }
          try {
            final isGoogleVideo = dlUrl.contains('googlevideo.com');
            if (isGoogleVideo) {
              try {
                await _downloadChunkedRange(
                  client: client,
                  url: dlUrl,
                  outputFile: localFile,
                  userAgent: item.customUserAgent ?? _ytAndroidVrUa,
                  extraHeaders: ytExtraHeaders.isEmpty ? null : ytExtraHeaders,
                  expectedTotalBytes:
                      downloadedSilentVideoOnly ? 0 : item.filesizeBytes,
                  onBytes: (downloaded, total) {
                    if (total > 0) {
                      final frac = (downloaded / total).clamp(0.0, 1.0);
                      onProgress?.call(
                        baseStep + stepSpan * (0.05 + frac * 0.50),
                        'Downloading ${i + 1}/${items.length} (${(frac * 100).round()}%)...',
                      );
                    }
                  },
                );
              } catch (firstErr) {
                final vidId = _extractYouTubeVideoId(package);
                if (vidId == null) rethrow;
                onProgress?.call(
                  baseStep + stepSpan * 0.08,
                  'Fetching verified YouTube stream…',
                );

                // 1. Android WebView PO-Token self-healing fallback FIRST
                var recoveredViaWebView = false;
                if (!kIsWeb && Platform.isAndroid) {
                  webViewPkg ??=
                      await _resolveYouTubeViaAndroidWebView(vidId.value);
                  if (webViewPkg != null) {
                    final wvMatch = webViewPkg.items.firstWhere(
                      (c) =>
                          c.kind == item.kind &&
                          ((c.sabrContext != null) ||
                              (c.directUrl?.isNotEmpty ?? false)),
                      orElse: () => webViewPkg!.items.first,
                    );
                    if (wvMatch.kind == item.kind &&
                        wvMatch.sabrContext != null) {
                      final ctx = wvMatch.sabrContext!;
                      final isVid = item.kind == SocialMediaItemKind.video;
                      final audStage =
                          isVid ? File('${localFile.path}.aud.m4a') : localFile;
                      final sabrRes =
                          await SabrYouTubeDownloader.downloadSabrStreams(
                        client: client,
                        sabrUrl: (ctx['sabrUrl'] ?? '').toString(),
                        sabrPostBase64:
                            (ctx['sabrPostBase64'] ?? '').toString(),
                        videoId: (ctx['videoId'] ?? '').toString(),
                        durationSec: (ctx['durationSec'] as num?)?.toInt() ?? 0,
                        videoItag: isVid
                            ? ((ctx['videoItag'] as num?)?.toInt() ?? 135)
                            : 0,
                        videoLmt: isVid
                            ? ((ctx['videoLmt'] as num?)?.toInt() ?? 0)
                            : 0,
                        audioItag: (ctx['audioItag'] as num?)?.toInt() ?? 140,
                        audioLmt: (ctx['audioLmt'] as num?)?.toInt() ?? 0,
                        expectedVideoBytes: isVid
                            ? ((ctx['videoBytes'] as num?)?.toInt() ?? 0)
                            : 0,
                        expectedAudioBytes:
                            (ctx['audioBytes'] as num?)?.toInt() ?? 0,
                        userAgent: (ctx['userAgent'] ?? _browserUa).toString(),
                        cookie: (ctx['cookie'] ?? '').toString(),
                        outputVideoFile: isVid ? localFile : null,
                        outputAudioFile: audStage,
                        onProgress: (downloaded, total) {
                          if (total > 0) {
                            final frac = (downloaded / total).clamp(0.0, 1.0);
                            onProgress?.call(
                              baseStep + stepSpan * (0.05 + frac * 0.50),
                              'Downloading ${i + 1}/${items.length} (${(frac * 100).round()}%)...',
                            );
                          }
                        },
                      );
                      final vidStr = (ctx['videoId'] ?? '').toString();
                      if (isVid && sabrRes.videoBytes > 0) {
                        await _ensureMp4FtypInit(
                            client, localFile, vidStr, sabrRes.videoItag);
                      }
                      if (sabrRes.audioBytes > 0 && await audStage.exists()) {
                        await _ensureMp4FtypInit(
                            client, audStage, vidStr, sabrRes.audioItag);
                      }
                      downloadedSilentVideoOnly = isVid &&
                          sabrRes.audioBytes > 0 &&
                          await audStage.exists();
                      recoveredViaWebView = await localFile.exists() &&
                          await localFile.length() > 0;
                    } else if (wvMatch.kind == item.kind &&
                        (wvMatch.directUrl?.isNotEmpty ?? false)) {
                      final wvHeaders = <String, String>{
                        'Referer': 'https://m.youtube.com/',
                        'Origin': 'https://m.youtube.com',
                        if (wvMatch.cookieHeader != null &&
                            wvMatch.cookieHeader!.isNotEmpty)
                          'Cookie': wvMatch.cookieHeader!,
                      };
                      downloadedSilentVideoOnly =
                          item.kind == SocialMediaItemKind.video &&
                              (wvMatch.companionAudioUrl?.isNotEmpty ?? false);
                      await _downloadChunkedRange(
                        client: client,
                        url: wvMatch.directUrl!,
                        outputFile: localFile,
                        userAgent: wvMatch.customUserAgent ?? _browserUa,
                        extraHeaders: wvHeaders,
                        onBytes: (downloaded, total) {
                          if (total > 0) {
                            final frac = (downloaded / total).clamp(0.0, 1.0);
                            onProgress?.call(
                              baseStep + stepSpan * (0.05 + frac * 0.50),
                              'Downloading ${i + 1}/${items.length} (${(frac * 100).round()}%)...',
                            );
                          }
                        },
                      );
                      recoveredViaWebView = await localFile.exists() &&
                          await localFile.length() > 0;
                    }
                  }
                }

                // 2. Fallback to YoutubeExplode only if WebView did not recover
                if (!recoveredViaWebView) {
                  final yt = YoutubeExplode();
                  try {
                    final manifest = await yt.videos.streamsClient.getManifest(
                      vidId,
                      ytClients: [
                        YoutubeApiClient.androidVr,
                        YoutubeApiClient.tv,
                        YoutubeApiClient.ios,
                      ],
                    ).timeout(const Duration(seconds: 9));
                    fallbackManifest = manifest;
                    final muxedFallback = manifest.muxed.isNotEmpty
                        ? manifest.muxed.withHighestBitrate()
                        : null;
                    final StreamInfo? fallbackStream =
                        item.kind == SocialMediaItemKind.audio
                            ? (manifest.audioOnly.isNotEmpty
                                ? manifest.audioOnly.withHighestBitrate()
                                : null)
                            : (muxedFallback ??
                                (manifest.videoOnly.isNotEmpty
                                    ? manifest.videoOnly.withHighestBitrate()
                                    : null));
                    if (fallbackStream == null) rethrow;
                    downloadedSilentVideoOnly =
                        item.kind == SocialMediaItemKind.video &&
                            muxedFallback == null;
                    await _downloadStreamInfoWithResume(
                      client: client,
                      yt: yt,
                      streamInfo: fallbackStream,
                      outputFile: localFile,
                      onBytes: (downloaded, total) {
                        if (total > 0) {
                          final frac = (downloaded / total).clamp(0.0, 1.0);
                          onProgress?.call(
                            baseStep + stepSpan * (0.05 + frac * 0.50),
                            'Downloading ${i + 1}/${items.length} (${(frac * 100).round()}%)...',
                          );
                        }
                      },
                    );
                  } finally {
                    yt.close();
                  }
                }
              }
            } else {
              final effectiveReferer = (item.refererUrl?.isNotEmpty ?? false)
                  ? item.refererUrl!
                  : package.pageUrl;
              final attemptUrls = <String>[
                dlUrl,
                if ((item.proxyUrl ?? '').isNotEmpty && item.proxyUrl != dlUrl)
                  item.proxyUrl!
                else if (!dlUrl
                        .startsWith(BackendGatewayService.defaultWorkerUrl) &&
                    (customBackend.isEmpty || !dlUrl.startsWith(customBackend)))
                  _buildEdgeProxyUrl(dlUrl, effectiveReferer),
              ];

              http.StreamedResponse? goodStream;
              int lastStatus = 0;
              String lastError = '';
              var downloadedBySystemManager = false;
              final usesPrivateProxy = customBackend.isNotEmpty &&
                  dlUrl.startsWith(customBackend) &&
                  secret.isNotEmpty;
              if (Platform.isAndroid &&
                  (item.cookieHeader?.isNotEmpty ?? false) == false &&
                  !usesPrivateProxy) {
                final managerHeaders = <String, String>{
                  'User-Agent': item.customUserAgent ?? _browserUa,
                  'Accept': '*/*',
                  if (effectiveReferer.isNotEmpty) 'Referer': effectiveReferer,
                  if (effectiveReferer.isNotEmpty &&
                      Uri.tryParse(effectiveReferer)?.origin.isNotEmpty == true)
                    'Origin': Uri.parse(effectiveReferer).origin,
                };
                downloadedBySystemManager =
                    await AndroidBackgroundDownloadService.download(
                  url: dlUrl,
                  outputFile: localFile,
                  fileName: fileName,
                  headers: managerHeaders,
                  onProgress: (progress, downloaded, total) {
                    onProgress?.call(
                      baseStep + stepSpan * (0.05 + progress * 0.50),
                      'Downloading ${i + 1}/${items.length} (${(progress * 100).round()}%)...',
                    );
                  },
                );
              }

              if (!downloadedBySystemManager) {
                for (final candidateUrl in attemptUrls) {
                  try {
                    final req = http.Request('GET', Uri.parse(candidateUrl));
                    req.headers['User-Agent'] =
                        item.customUserAgent ?? _browserUa;
                    req.headers['Accept'] = '*/*';
                    req.headers['Accept-Language'] = 'en-US,en;q=0.9';
                    if (effectiveReferer.isNotEmpty) {
                      req.headers['Referer'] = effectiveReferer;
                      final refOrigin = Uri.tryParse(effectiveReferer)?.origin;
                      if (refOrigin != null && refOrigin.isNotEmpty) {
                        req.headers['Origin'] = refOrigin;
                      }
                    }
                    if ((item.cookieHeader ?? '').isNotEmpty &&
                        candidateUrl == dlUrl) {
                      req.headers['Cookie'] = item.cookieHeader!;
                    }
                    if (customBackend.isNotEmpty &&
                        candidateUrl.startsWith(customBackend) &&
                        secret.isNotEmpty) {
                      req.headers['X-Cloudex-Secret'] = secret;
                    }
                    final streamed = await client
                        .send(req)
                        .timeout(const Duration(minutes: 4));
                    final respCt =
                        (streamed.headers['content-type'] ?? '').toLowerCase();
                    if (streamed.statusCode >= 200 &&
                        streamed.statusCode < 300 &&
                        !(item.kind == SocialMediaItemKind.video &&
                            respCt.contains('text/html'))) {
                      goodStream = streamed;
                      break;
                    }
                    lastStatus = streamed.statusCode;
                    if (item.kind == SocialMediaItemKind.video &&
                        respCt.contains('text/html')) {
                      lastError =
                          'Link returned a webpage instead of video stream';
                    }
                    try {
                      await streamed.stream.drain<void>();
                    } catch (_) {}
                  } catch (e) {
                    lastError = e.toString().replaceFirst('Exception: ', '');
                  }
                }

                if (goodStream == null) {
                  if (lastStatus > 0) {
                    throw Exception('Download failed (HTTP $lastStatus)');
                  }
                  throw Exception(
                    lastError.isNotEmpty
                        ? lastError
                        : 'Download failed for ${item.label}',
                  );
                }

                final total = goodStream.contentLength ?? item.filesizeBytes;
                int downloaded = 0;
                final sink = localFile.openWrite();
                try {
                  await for (final chunk in goodStream.stream
                      .timeout(const Duration(seconds: 60))) {
                    sink.add(chunk);
                    downloaded += chunk.length;
                    if (total > 0) {
                      final frac = (downloaded / total).clamp(0.0, 1.0);
                      onProgress?.call(
                        baseStep + stepSpan * (0.05 + frac * 0.50),
                        'Downloading ${i + 1}/${items.length} (${(frac * 100).round()}%)...',
                      );
                    }
                  }
                  await sink.flush();
                  await sink.close();
                  if (total > 0 && downloaded < total) {
                    throw Exception(
                      'Download interrupted ($downloaded/$total bytes)',
                    );
                  }
                } catch (_) {
                  try {
                    await sink.close();
                  } catch (_) {}
                  rethrow;
                }
              }
            }

            // Adaptive YouTube video streams have NO audio track; guarantee audio via native muxing or muxed MP4 fallback.
            if (downloadedSilentVideoOnly) {
              bool audioMerged = false;
              final audioFile = File('${localFile.path}.aud.m4a');
              final muxedFile = File('${localFile.path}.muxed.mp4');

              if (!kIsWeb && Platform.isAndroid) {
                try {
                  onProgress?.call(
                    baseStep + stepSpan * 0.56,
                    'Merging HD audio track...',
                  );
                  var audioReady = false;
                  final wvAudioUrl = webViewPkg?.items
                      .where((c) =>
                          c.kind == SocialMediaItemKind.audio &&
                          (c.directUrl?.isNotEmpty ?? false))
                      .map((c) => c.directUrl!)
                      .firstOrNull;
                  final companionUrl = wvAudioUrl ?? item.companionAudioUrl;
                  if (companionUrl != null && companionUrl.isNotEmpty) {
                    try {
                      audioReady = (earlyAudio != null && wvAudioUrl == null)
                          ? await earlyAudio
                          : await _downloadChunkedRange(
                              client: client,
                              url: companionUrl,
                              outputFile: audioFile,
                              userAgent: wvAudioUrl != null
                                  ? (webViewPkg!.items.first.customUserAgent ??
                                      _browserUa)
                                  : (item.customUserAgent ?? _ytIosUa),
                              extraHeaders: ytExtraHeaders.isEmpty
                                  ? null
                                  : ytExtraHeaders,
                            );
                    } catch (e) {
                      debugPrint(
                          '[SocialDownloader] Companion audio range download failed: $e');
                    }
                  }

                  // If primary companion audio URL expired/failed, try Android WebView audio FIRST, then YoutubeExplode.
                  if (!audioReady ||
                      !await audioFile.exists() ||
                      await audioFile.length() == 0) {
                    final vidId = _extractYouTubeVideoId(package);
                    if (vidId != null &&
                        !kIsWeb &&
                        Platform.isAndroid &&
                        webViewPkg == null) {
                      try {
                        webViewPkg =
                            await _resolveYouTubeViaAndroidWebView(vidId.value);
                        final freshWvAudio = webViewPkg?.items
                            .where((c) =>
                                c.kind == SocialMediaItemKind.audio &&
                                (c.directUrl?.isNotEmpty ?? false))
                            .firstOrNull;
                        if (freshWvAudio != null) {
                          final wvHdr = <String, String>{
                            'Referer': 'https://m.youtube.com/',
                            'Origin': 'https://m.youtube.com',
                            if (freshWvAudio.cookieHeader != null &&
                                freshWvAudio.cookieHeader!.isNotEmpty)
                              'Cookie': freshWvAudio.cookieHeader!,
                          };
                          audioReady = await _downloadChunkedRange(
                            client: client,
                            url: freshWvAudio.directUrl!,
                            outputFile: audioFile,
                            userAgent:
                                freshWvAudio.customUserAgent ?? _browserUa,
                            extraHeaders: wvHdr,
                          );
                        }
                      } catch (e) {
                        debugPrint(
                            '[SocialDownloader] WebView companion audio fallback failed: $e');
                      }
                    }
                  }

                  if (!audioReady ||
                      !await audioFile.exists() ||
                      await audioFile.length() == 0) {
                    final vidId = _extractYouTubeVideoId(package);
                    if (vidId != null) {
                      final yt = YoutubeExplode();
                      try {
                        final manifest = fallbackManifest ??
                            await yt.videos.streamsClient.getManifest(
                              vidId,
                              ytClients: [
                                YoutubeApiClient.androidVr,
                                YoutubeApiClient.tv,
                                YoutubeApiClient.ios,
                              ],
                            ).timeout(const Duration(seconds: 18));
                        fallbackManifest = manifest;
                        final audioCandidates = manifest.audioOnly.toList()
                          ..sort((a, b) => b.bitrate.compareTo(a.bitrate));
                        final m4aList = audioCandidates.where((a) {
                          final c = a.container.name.toLowerCase();
                          return c == 'mp4' || c == 'm4a';
                        }).toList();
                        if (m4aList.isNotEmpty) {
                          await _downloadStreamInfoWithResume(
                            client: client,
                            yt: yt,
                            streamInfo: m4aList.first,
                            outputFile: audioFile,
                          );
                          audioReady = await audioFile.exists() &&
                              await audioFile.length() > 0;
                        }
                      } catch (e) {
                        debugPrint(
                            '[SocialDownloader] Fresh audio fallback failed: $e');
                      } finally {
                        yt.close();
                      }
                    }
                  }

                  if (audioReady &&
                      await audioFile.exists() &&
                      await audioFile.length() > 0) {
                    final ok = await _muxChannel.invokeMethod<bool>(
                      'muxVideoAndAudio',
                      {
                        'videoPath': localFile.path,
                        'audioPath': audioFile.path,
                        'outputPath': muxedFile.path,
                      },
                    );
                    if (ok == true &&
                        await muxedFile.exists() &&
                        await muxedFile.length() > 0) {
                      await localFile.delete();
                      await muxedFile.rename(localFile.path);
                      audioMerged = true;
                    }
                  }
                } catch (e) {
                  debugPrint(
                      '[SocialDownloader] Companion audio mux failed: $e');
                } finally {
                  if (await audioFile.exists()) await audioFile.delete();
                  if (await muxedFile.exists()) await muxedFile.delete();
                }
              }

              // Never upload silent video-only MP4 if muxing wasn't possible; fall back to a muxed (video+audio) stream.
              if (!audioMerged) {
                onProgress?.call(
                  baseStep + stepSpan * 0.56,
                  'Downloading stream with audio...',
                );
                var recoveredWithAudio = false;
                final muxItems = package.items.where((candidate) =>
                    candidate.kind == SocialMediaItemKind.video &&
                    candidate.id != item.id &&
                    (candidate.companionAudioUrl == null ||
                        candidate.companionAudioUrl!.isEmpty) &&
                    candidate.id.startsWith('yt_it_mux_') &&
                    (candidate.directUrl?.isNotEmpty ?? false));
                if (muxItems.isNotEmpty) {
                  try {
                    final muxCandidate = muxItems.first;
                    await _downloadChunkedRange(
                      client: client,
                      url: muxCandidate.directUrl!,
                      outputFile: localFile,
                      userAgent: muxCandidate.customUserAgent ?? _ytIosUa,
                    );
                    if (await localFile.exists() &&
                        await localFile.length() > 0) {
                      recoveredWithAudio = true;
                    }
                  } catch (e) {
                    debugPrint(
                        '[SocialDownloader] Package muxed fallback failed: $e');
                  }
                }

                if (!recoveredWithAudio) {
                  final vidId = _extractYouTubeVideoId(package);
                  if (vidId != null) {
                    final yt = YoutubeExplode();
                    try {
                      final manifest = fallbackManifest ??
                          await yt.videos.streamsClient.getManifest(
                            vidId,
                            ytClients: [
                              YoutubeApiClient.androidVr,
                              YoutubeApiClient.tv,
                              YoutubeApiClient.ios,
                            ],
                          ).timeout(const Duration(seconds: 18));
                      if (manifest.muxed.isNotEmpty) {
                        final bestMuxed = manifest.muxed.withHighestBitrate();
                        await _downloadStreamInfoWithResume(
                          client: client,
                          yt: yt,
                          streamInfo: bestMuxed,
                          outputFile: localFile,
                        );
                        recoveredWithAudio = await localFile.exists() &&
                            await localFile.length() > 0;
                      }
                    } finally {
                      yt.close();
                    }
                  }
                }

                if (!recoveredWithAudio) {
                  throw Exception(
                    'Could not merge YouTube audio track for $fileName',
                  );
                }
              }
            }
          } finally {
            client.close();
          }
        }

        if (!await localFile.exists() || await localFile.length() == 0) {
          throw Exception('Downloaded file was empty for $fileName');
        }

        onProgress?.call(
          baseStep + stepSpan * 0.56,
          'Uploading ${i + 1}/${items.length} to CloudeX Cloud...',
        );

        await cloudState.uploadFile(
          file: localFile,
          filename: fileName,
          folder: targetFolder,
          isVault: isVault,
          sourceOrigin: _sourceOriginForPackage(package),
          suppressSystemNotification: true,
          onProgress: (upProg, _) {
            final scaled = (baseStep + stepSpan * (0.56 + upProg * 0.43))
                .clamp(0.56, 0.99);
            onProgress?.call(
              scaled,
              'Uploading ${i + 1}/${items.length} (${(upProg * 100).round()}%)...',
            );
          },
        );
        uploadedCount++;
        onProgress?.call(
          ((i + 1) / items.length).clamp(0.0, 0.995),
          'Finalizing $uploadedCount/${items.length}...',
        );
      }
      final completed = uploadedCount == items.length;
      if (completed) {
        try {
          if (await stageDir.exists()) await stageDir.delete(recursive: true);
        } catch (_) {}
      }
      return uploadedCount;
    } finally {
      // Retain staged bytes after failure so a resumed queue task can continue.
    }
  }

  static String? _extractCookiePairs(String? rawSetCookie) {
    if (rawSetCookie == null || rawSetCookie.trim().isEmpty) return null;
    final parts = rawSetCookie
        .split(RegExp(r',(?=\s*[A-Za-z0-9_.\-]+=)'))
        .map((c) => c.split(';').first.trim())
        .where((c) => c.contains('='))
        .toList();
    return parts.isEmpty ? null : parts.join('; ');
  }

  static String? _resolveHtmlUrl(String raw, String baseUrl) {
    final cleaned = raw
        .replaceAll(r'\/', '/')
        .replaceAll(r'\u002f', '/')
        .replaceAll(r'\u002F', '/')
        .replaceAll(r'\u0026', '&')
        .replaceAll(r'\u003d', '=')
        .replaceAll('&amp;', '&')
        .trim();
    if (cleaned.isEmpty ||
        cleaned.startsWith('blob:') ||
        cleaned.startsWith('data:') ||
        cleaned.startsWith('javascript:')) {
      return null;
    }
    try {
      final base = Uri.parse(baseUrl);
      final resolved = base.resolve(cleaned);
      if (resolved.scheme != 'http' && resolved.scheme != 'https') return null;
      return resolved.toString();
    } catch (_) {
      return null;
    }
  }

  static Future<({String finalUrl, String mimeType, int contentLength})?>
      _verifyMediaCandidate(
    http.Client client,
    String candidateUrl,
    String refererUrl,
    String? cookieHeader,
  ) async {
    final headers = <String, String>{
      'User-Agent': _browserUa,
      'Accept': '*/*',
      if (refererUrl.isNotEmpty) 'Referer': refererUrl,
      if (cookieHeader != null && cookieHeader.isNotEmpty)
        'Cookie': cookieHeader,
    };
    try {
      final headReq = http.Request('HEAD', Uri.parse(candidateUrl))
        ..headers.addAll(headers)
        ..followRedirects = true;
      final headStream = await client
          .send(headReq)
          .timeout(const Duration(milliseconds: 4500));
      final headStatus = headStream.statusCode;
      final headCt = (headStream.headers['content-type'] ?? '').toLowerCase();
      final headLen = headStream.contentLength ?? 0;
      final headFinalUrl = headStream.request?.url.toString() ?? candidateUrl;
      await headStream.stream.drain<void>();
      if (headStatus >= 200 &&
          headStatus < 300 &&
          !headCt.contains('text/html') &&
          !headCt.contains('application/xhtml') &&
          !headCt.contains('text/plain')) {
        return (
          finalUrl: headFinalUrl,
          mimeType: headCt.split(';').first.trim().isEmpty
              ? 'video/mp4'
              : headCt.split(';').first.trim(),
          contentLength: headLen,
        );
      }
      if (headStatus == 405 || headStatus == 403 || headStatus == 400) {
        final getReq = http.Request('GET', Uri.parse(candidateUrl))
          ..headers.addAll({...headers, 'Range': 'bytes=0-1'})
          ..followRedirects = true;
        final getStream = await client
            .send(getReq)
            .timeout(const Duration(milliseconds: 4500));
        final getStatus = getStream.statusCode;
        final getCt = (getStream.headers['content-type'] ?? '').toLowerCase();
        final getLen = getStream.contentLength ?? 0;
        final getFinalUrl = getStream.request?.url.toString() ?? candidateUrl;
        await getStream.stream.drain<void>();
        if (getStatus >= 200 &&
            getStatus < 300 &&
            !getCt.contains('text/html') &&
            !getCt.contains('application/xhtml') &&
            !getCt.contains('text/plain')) {
          return (
            finalUrl: getFinalUrl,
            mimeType: getCt.split(';').first.trim().isEmpty
                ? 'video/mp4'
                : getCt.split(';').first.trim(),
            contentLength: getLen,
          );
        }
      }
    } catch (_) {}
    return null;
  }

  static Future<SocialMediaResolvedPackage?> _resolveWebOrOpenGraphOnDevice(
    http.Client client,
    String url,
    SocialMediaPlatform platform,
  ) async {
    try {
      final req = http.Request('GET', Uri.parse(url))
        ..headers.addAll({
          'User-Agent': _browserUa,
          'Accept':
              'text/html,application/xhtml+xml,application/xml;q=0.9,video/mp4,*/*;q=0.8',
          'Accept-Language': 'en-US,en;q=0.9',
          'Referer': url,
        })
        ..followRedirects = true;
      final streamed =
          await client.send(req).timeout(const Duration(seconds: 10));
      if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
        try {
          await streamed.stream.drain<void>();
        } catch (_) {}
        return null;
      }

      final ct = (streamed.headers['content-type'] ?? '').toLowerCase();
      final finalUrl = streamed.request?.url.toString() ?? url;
      final cookieStr = _extractCookiePairs(streamed.headers['set-cookie']);
      final uriSeg = Uri.tryParse(finalUrl)?.pathSegments.lastOrNull ?? '';

      if (ct.startsWith('video/') ||
          ct.startsWith('audio/') ||
          ct.startsWith('image/') ||
          ct.contains('application/pdf') ||
          ct.contains('application/zip') ||
          ct.contains('application/octet-stream')) {
        final totalBytes = streamed.contentLength ?? 0;
        try {
          await streamed.stream.drain<void>();
        } catch (_) {}
        final ext = _extFromMimeOrUrl(ct, finalUrl);
        final kind = ct.startsWith('image/')
            ? SocialMediaItemKind.image
            : ct.startsWith('audio/')
                ? SocialMediaItemKind.audio
                : ct.startsWith('video/')
                    ? SocialMediaItemKind.video
                    : SocialMediaItemKind.file;
        final title = sanitizeFilename(
          uriSeg.isNotEmpty
              ? uriSeg.replaceAll(
                  RegExp(r'\.[a-z0-9]+$', caseSensitive: false), '')
              : 'CloudeX_Link',
        );
        return SocialMediaResolvedPackage(
          platform: platform,
          source: 'on_device_direct',
          title: title,
          author: Uri.tryParse(finalUrl)?.host ?? '',
          thumbnailUrl: kind == SocialMediaItemKind.image ? finalUrl : '',
          pageUrl: finalUrl,
          durationSec: 0,
          items: [
            SocialMediaItem(
              id: 'direct_0',
              label: 'Direct ${ext.toUpperCase()}',
              kind: kind,
              ext: ext,
              mimeType: ct.split(';').first.trim(),
              filesizeBytes: totalBytes,
              directUrl: finalUrl,
              proxyUrl: _buildEdgeProxyUrl(finalUrl, finalUrl),
              refererUrl: finalUrl,
              cookieHeader: cookieStr,
            ),
          ],
        );
      }

      if (ct.contains('text/html') || ct.contains('application/xhtml')) {
        final htmlBytes = <int>[];
        await for (final chunk in streamed.stream) {
          htmlBytes.addAll(chunk);
          if (htmlBytes.length >= 650000) break;
        }
        final html = utf8.decode(htmlBytes, allowMalformed: true);
        String meta(String prop) {
          final m1 = RegExp(
                  '<meta[^>]+(?:property|name)=["\']$prop["\'][^>]+content=["\']([^"\']+)["\']',
                  caseSensitive: false)
              .firstMatch(html);
          final m2 = RegExp(
                  '<meta[^>]+content=["\']([^"\']+)["\'][^>]+(?:property|name)=["\']$prop["\']',
                  caseSensitive: false)
              .firstMatch(html);
          return (m1?.group(1) ?? m2?.group(1) ?? '')
              .replaceAll('&amp;', '&')
              .trim();
        }

        final seen = <String>{};
        final candidateUrls = <String>[];
        void addCandidate(String raw) {
          final u = _resolveHtmlUrl(raw, finalUrl);
          if (u == null || !seen.add(u)) return;
          final low = u.toLowerCase();
          if (low.contains('favicon') ||
              low.endsWith('.css') ||
              low.endsWith('.js') ||
              low.endsWith('.svg') ||
              low.contains('doubleclick') ||
              low.contains('googlesyndication')) {
            return;
          }
          candidateUrls.add(u);
        }

        // 1. <video>/<source> tags (src, data-src, data-video, data-mp4)
        for (final m in RegExp(
          r'''<(?:video|source|a)\b[^>]*\b(?:src|data-src|data-video|data-video-url|data-mp4|href)=["']([^"']+)["'][^>]*>''',
          caseSensitive: false,
        ).allMatches(html)) {
          final v = m.group(1) ?? '';
          final low = v.toLowerCase();
          if (low.contains('.mp4') ||
              low.contains('.webm') ||
              low.contains('.m4v') ||
              low.contains('.m3u8') ||
              low.contains('.mp3') ||
              low.contains('.m4a') ||
              low.contains('/video') ||
              low.contains('mime=video')) {
            addCandidate(v);
          }
        }

        // 2. JSON-LD & inline script video/HLS/audio fields + direct media links
        final unescaped = html
            .replaceAll(r'\/', '/')
            .replaceAll(r'\u002f', '/')
            .replaceAll(r'\u002F', '/')
            .replaceAll(r'\u0026', '&')
            .replaceAll(r'\u003d', '=')
            .replaceAll('&amp;', '&');
        for (final m in RegExp(
          r'''"(?:contentUrl|video_url|videoUrl|mp4Url|mp4_url|hd_src|sd_src|downloadUrl|streamUrl|hlsUrl|hls_url|file|src|url)"\s*:\s*"(https?:\/\/[^"]+)"''',
          caseSensitive: false,
        ).allMatches(unescaped)) {
          final v = m.group(1) ?? '';
          final low = v.toLowerCase();
          if (low.contains('.mp4') ||
              low.contains('.webm') ||
              low.contains('.m4v') ||
              low.contains('.m3u8') ||
              low.contains('.mp3') ||
              low.contains('.m4a') ||
              low.contains('video') ||
              low.contains('stream') ||
              low.contains('media')) {
            addCandidate(v);
          }
        }
        for (final m in RegExp(
          r'''https?://[^\s"'<>\\)]+?\.(?:mp4|webm|m4v|m3u8)(?:\?[^\s"'<>\\)]*)?''',
          caseSensitive: false,
        ).allMatches(unescaped)) {
          addCandidate(m.group(0) ?? '');
        }

        // 3. OpenGraph / Twitter meta tags after direct video tags
        for (final prop in const [
          'og:video:secure_url',
          'og:video:url',
          'og:video',
          'twitter:player:stream',
        ]) {
          final val = meta(prop);
          if (val.isNotEmpty) addCandidate(val);
        }

        // Rank candidates: prioritize direct HD MP4 over HLS/preview/thumb/ads
        int scoreCandidate(String u) {
          final low = u.toLowerCase();
          int s = 0;
          if (low.contains('.mp4')) s += 40;
          if (low.contains('.m3u8')) s += 20;
          if (low.contains('1080') || low.contains('hd')) s += 25;
          if (low.contains('720')) s += 15;
          if (low.contains('preview') ||
              low.contains('thumb') ||
              low.contains('teaser') ||
              low.contains('trailer') ||
              low.contains('sprite') ||
              low.contains('banner')) {
            s -= 40;
          }
          return s;
        }

        candidateUrls.sort((a, b) => scoreCandidate(b).compareTo(scoreCandidate(a)));

        final items = <SocialMediaItem>[];
        final topCandidates = candidateUrls.take(8).toList();
        if (topCandidates.isNotEmpty) {
          final checks = await Future.wait(
            topCandidates.map(
              (u) => _verifyMediaCandidate(client, u, finalUrl, cookieStr),
            ),
          );
          for (int i = 0; i < checks.length; i++) {
            final v = checks[i];
            if (v == null) continue;
            final ext = _extFromMimeOrUrl(v.mimeType, v.finalUrl);
            items.add(
              SocialMediaItem(
                id: 'web_vid_$i',
                label: items.isEmpty
                    ? 'Video HD (${ext.toUpperCase()})'
                    : 'Video ${items.length + 1} (${ext.toUpperCase()})',
                kind: SocialMediaItemKind.video,
                ext: ext,
                mimeType:
                    v.mimeType.startsWith('video/') ? v.mimeType : 'video/mp4',
                filesizeBytes: v.contentLength,
                directUrl: v.finalUrl,
                proxyUrl: _buildEdgeProxyUrl(v.finalUrl, finalUrl),
                refererUrl: finalUrl,
                cookieHeader: cookieStr,
              ),
            );
          }

          // Fallback: if strict HEAD/Range verification was blocked by origin anti-HEAD rules
          // but we found clear direct .mp4/.webm/.m4v URLs, still surface top 2 with Referer+Cookie!
          if (items.isEmpty) {
            final directFallback = topCandidates
                .where((u) {
                  final low = u.toLowerCase();
                  return low.contains('.mp4') ||
                      low.contains('.webm') ||
                      low.contains('.m4v');
                })
                .take(2)
                .toList();
            for (int i = 0; i < directFallback.length; i++) {
              final u = directFallback[i];
              final ext = _extFromMimeOrUrl('video/mp4', u);
              items.add(
                SocialMediaItem(
                  id: 'web_direct_$i',
                  label: 'Video (${ext.toUpperCase()})',
                  kind: SocialMediaItemKind.video,
                  ext: ext,
                  mimeType: 'video/mp4',
                  filesizeBytes: 0,
                  directUrl: u,
                  proxyUrl: _buildEdgeProxyUrl(u, finalUrl),
                  refererUrl: finalUrl,
                  cookieHeader: cookieStr,
                ),
              );
            }
          }
        }

        final ogImageRaw = meta('og:image:secure_url').isNotEmpty
            ? meta('og:image:secure_url')
            : meta('og:image');
        final ogImage = _resolveHtmlUrl(ogImageRaw, finalUrl) ?? '';
        final titleMatch =
            RegExp(r'<title[^>]*>([\s\S]*?)</title>', caseSensitive: false)
                .firstMatch(html);
        final rawTitleTag =
            titleMatch?.group(1)?.replaceAll(RegExp(r'\s+'), ' ').trim() ?? '';
        final ogTitle = meta('og:title').isNotEmpty
            ? meta('og:title')
            : (meta('twitter:title').isNotEmpty
                ? meta('twitter:title')
                : rawTitleTag);

        if (ogImage.isNotEmpty) {
          items.add(
            SocialMediaItem(
              id: 'og_img',
              label: 'Cover / Photo (JPG)',
              kind: SocialMediaItemKind.image,
              ext: 'jpg',
              mimeType: 'image/jpeg',
              directUrl: ogImage,
              proxyUrl: _buildEdgeProxyUrl(ogImage, finalUrl),
              refererUrl: finalUrl,
              cookieHeader: cookieStr,
            ),
          );
        }
        if (items.isNotEmpty) {
          return SocialMediaResolvedPackage(
            platform: platform,
            source: 'on_device_web',
            title: sanitizeFilename(
              ogTitle.isNotEmpty
                  ? ogTitle
                  : '${platformDisplayName(platform)}_Media',
            ),
            author: Uri.tryParse(finalUrl)?.host ?? '',
            thumbnailUrl: ogImage,
            pageUrl: finalUrl,
            durationSec: 0,
            items: items,
          );
        }
      }
    } catch (_) {}
    return null;
  }

  static String _extFromMimeOrUrl(String ct, String url) {
    if (ct.contains('video/mp4')) return 'mp4';
    if (ct.contains('video/webm')) return 'webm';
    if (ct.contains('audio/mpeg')) return 'mp3';
    if (ct.contains('audio/mp4') || ct.contains('audio/aac')) return 'm4a';
    if (ct.contains('image/png')) return 'png';
    if (ct.contains('image/webp')) return 'webp';
    if (ct.contains('image/gif')) return 'gif';
    if (ct.contains('image/jpeg') || ct.contains('image/jpg')) return 'jpg';
    if (ct.contains('application/pdf')) return 'pdf';
    if (ct.contains('application/zip')) return 'zip';
    final pathOnly = url.split('?').first;
    final m = RegExp(r'\.([a-z0-9]{2,5})$', caseSensitive: false)
        .firstMatch(pathOnly);
    return m != null ? m.group(1)!.toLowerCase() : 'mp4';
  }
}

enum SocialQueueStatus {
  queued,
  paused,
  resolving,
  downloading,
  uploading,
  completed,
  failed,
  cancelled,
}

class SocialQueueTask {
  final String id;
  final String url;
  final SocialMediaPlatform platform;
  final String? targetFolder;
  final bool isVault;
  final DateTime createdAt;
  final String batchId;

  String title;
  SocialQueueStatus status;
  double progress;
  String statusText;
  String? errorText;
  int savedCount;
  bool isPriority;

  final CloudState cloudState;
  final SocialMediaResolvedPackage? preResolvedPackage;
  final List<SocialMediaItem>? preSelectedItems;

  SocialQueueTask({
    required this.id,
    required this.url,
    required this.platform,
    required this.cloudState,
    this.targetFolder,
    this.isVault = false,
    required this.createdAt,
    this.batchId = '',
    this.title = '',
    this.status = SocialQueueStatus.queued,
    this.progress = 0.0,
    this.statusText = 'Waiting in background queue...',
    this.errorText,
    this.savedCount = 0,
    this.isPriority = false,
    this.preResolvedPackage,
    this.preSelectedItems,
  });

  bool get isActive =>
      status == SocialQueueStatus.queued ||
      status == SocialQueueStatus.paused ||
      status == SocialQueueStatus.resolving ||
      status == SocialQueueStatus.downloading ||
      status == SocialQueueStatus.uploading;

  Map<String, dynamic> toJson() => {
        'id': id,
        'url': url,
        'platform': platform.name,
        'targetFolder': targetFolder,
        'isVault': isVault,
        'createdAt': createdAt.toIso8601String(),
        'batchId': batchId,
        'title': title,
        'status': status.name,
        'progress': progress,
        'statusText': statusText,
        'errorText': errorText,
        'savedCount': savedCount,
      };

  static SocialQueueTask? fromJson(
    Map<String, dynamic> json,
    CloudState cloudState,
  ) {
    final url = (json['url'] ?? '').toString().trim();
    if (url.isEmpty) return null;
    final platName = (json['platform'] ?? '').toString();
    final plat = SocialMediaPlatform.values.firstWhere(
      (p) => p.name == platName,
      orElse: () => SocialMediaDownloadService.detectPlatform(url),
    );
    final stName = (json['status'] ?? '').toString();
    var st = SocialQueueStatus.values.firstWhere(
      (s) => s.name == stName,
      orElse: () => SocialQueueStatus.queued,
    );
    final created = DateTime.tryParse((json['createdAt'] ?? '').toString()) ??
        DateTime.now();
    // Auto-resume interrupted active tasks on reopen
    String statusTxt = (json['statusText'] ?? '').toString();
    if (st == SocialQueueStatus.resolving ||
        st == SocialQueueStatus.downloading ||
        st == SocialQueueStatus.uploading ||
        st == SocialQueueStatus.queued) {
      st = SocialQueueStatus.queued;
      statusTxt = 'Resuming background download...';
    }
    return SocialQueueTask(
      id: (json['id'] ?? 'sq_${created.millisecondsSinceEpoch}').toString(),
      url: url,
      platform: plat,
      cloudState: cloudState,
      targetFolder: json['targetFolder'] as String?,
      isVault: json['isVault'] == true,
      createdAt: created,
      batchId: (json['batchId'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      status: st,
      progress: (json['progress'] as num?)?.toDouble().clamp(0.0, 1.0) ?? 0.0,
      statusText: statusTxt,
      errorText: json['errorText'] as String?,
      savedCount: (json['savedCount'] as num?)?.toInt() ?? 0,
    );
  }
}

typedef SocialResolveFn = Future<SocialMediaResolvedPackage> Function(
    String url);
typedef SocialDownloadFn = Future<int> Function({
  required CloudState cloudState,
  required SocialMediaResolvedPackage package,
  required List<SocialMediaItem> items,
  String? targetFolder,
  bool isVault,
  void Function(double progress, String statusText)? onProgress,
});

/// Non-blocking Background Batch Queue for YouTube, FB, IG, X, TikTok & Web links.
/// Users can paste or share multiple links back-to-back while downloads upload in parallel.
class SocialBackgroundQueueService extends ChangeNotifier {
  SocialBackgroundQueueService({
    SocialResolveFn? resolver,
    SocialDownloadFn? downloader,
    this.maxConcurrent = 2,
  })  : _resolver = resolver ?? SocialMediaDownloadService.resolve,
        _downloader =
            downloader ?? SocialMediaDownloadService.downloadAndUploadToCloud;

  static final SocialBackgroundQueueService instance =
      SocialBackgroundQueueService();

  final SocialResolveFn _resolver;
  final SocialDownloadFn _downloader;
  final int maxConcurrent;

  static const String _prefsQueueKey = 'cdx_social_bg_queue_v1';

  final List<SocialQueueTask> _tasks = [];
  int _runningCount = 0;
  int _seq = 0;
  bool _restored = false;
  DateTime _lastPersistAt = DateTime.fromMillisecondsSinceEpoch(0);

  List<SocialQueueTask> get tasks => List.unmodifiable(_tasks);
  int get activeCount => _tasks.where((t) => t.isActive).length;
  int get completedCount =>
      _tasks.where((t) => t.status == SocialQueueStatus.completed).length;
  int get failedCount =>
      _tasks.where((t) => t.status == SocialQueueStatus.failed).length;
  bool get hasAnyTasks => _tasks.isNotEmpty;

  /// Restores persisted downloads across app restarts and resumes incomplete ones.
  Future<void> restoreQueue(CloudState cloudState) async {
    if (_restored) return;
    _restored = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsQueueKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw) as List<dynamic>;
      final cutoff = DateTime.now().subtract(const Duration(hours: 24));
      for (final item in decoded) {
        if (item is! Map) continue;
        final task = SocialQueueTask.fromJson(
          Map<String, dynamic>.from(item),
          cloudState,
        );
        if (task == null) continue;
        if (task.status == SocialQueueStatus.cancelled) continue;
        if (!task.isActive && task.createdAt.isBefore(cutoff)) continue;
        if (_tasks.any((t) => t.id == task.id)) continue;
        _tasks.add(task);
      }
      if (_tasks.isNotEmpty) {
        notifyListeners();
        _pump();
      }
    } catch (_) {}
  }

  Future<void> _persistQueue({bool immediate = false}) async {
    final now = DateTime.now();
    if (!immediate && now.difference(_lastPersistAt).inMilliseconds < 500) {
      return;
    }
    _lastPersistAt = now;
    try {
      final prefs = await SharedPreferences.getInstance();
      final activeTasks = _tasks.where((t) => t.isActive).toList();
      final finishedTasks = _tasks
          .where((t) => !t.isActive && t.status != SocialQueueStatus.cancelled)
          .take(100)
          .toList();
      final list =
          [...activeTasks, ...finishedTasks].map((t) => t.toJson()).toList();
      await prefs.setString(_prefsQueueKey, jsonEncode(list));
    } catch (_) {}
  }

  double get overallProgress {
    final active = _tasks.where((t) => t.isActive).toList();
    if (active.isEmpty) {
      final finishedBatches =
          _tasks.where((t) => t.batchId.isNotEmpty).toList();
      if (finishedBatches.isEmpty) return 0.0;
    }
    final batchId = active.isNotEmpty
        ? active.first.batchId
        : _tasks.firstWhere((t) => t.batchId.isNotEmpty).batchId;
    final batch = batchId.isEmpty
        ? active
        : _tasks
            .where((t) =>
                t.batchId == batchId && t.status != SocialQueueStatus.cancelled)
            .toList();
    if (batch.isEmpty) return 0.0;
    final completedWeight = batch.fold<double>(0.0, (sum, task) {
      final progress = task.status == SocialQueueStatus.completed
          ? 1.0
          : task.progress.clamp(0.0, 1.0);
      return sum + progress.toDouble();
    });
    return (completedWeight / batch.length).clamp(0.0, 1.0);
  }

  int enqueueUrls(
    List<String> urls, {
    required CloudState cloudState,
    String? targetFolder,
    bool isVault = false,
  }) {
    int added = 0;
    final batchId =
        'batch_${DateTime.now().millisecondsSinceEpoch}_${_seq + 1}';
    for (final raw in urls) {
      final clean = SocialMediaDownloadService.extractUrl(raw) ?? raw.trim();
      if (clean.isEmpty) continue;
      final plat = SocialMediaDownloadService.detectPlatform(clean);
      if (plat == SocialMediaPlatform.unknown) continue;
      _seq++;
      _tasks.insert(
        0,
        SocialQueueTask(
          id: 'sq_${DateTime.now().millisecondsSinceEpoch}_$_seq',
          url: clean,
          platform: plat,
          cloudState: cloudState,
          targetFolder: targetFolder,
          isVault: isVault,
          createdAt: DateTime.now(),
          batchId: batchId,
          title: '${SocialMediaDownloadService.platformDisplayName(plat)} Link',
        ),
      );
      added++;
    }
    if (added > 0) {
      notifyListeners();
      unawaited(_persistQueue(immediate: true));
      _pump();
    }
    return added;
  }

  void enqueueResolvedItems({
    required String url,
    required SocialMediaResolvedPackage package,
    required List<SocialMediaItem> items,
    required CloudState cloudState,
    String? targetFolder,
    bool isVault = false,
  }) {
    if (items.isEmpty) return;
    _seq++;
    _tasks.insert(
      0,
      SocialQueueTask(
        id: 'sq_${DateTime.now().millisecondsSinceEpoch}_$_seq',
        url: url,
        platform: package.platform,
        cloudState: cloudState,
        targetFolder: targetFolder,
        isVault: isVault,
        createdAt: DateTime.now(),
        batchId: 'batch_${DateTime.now().millisecondsSinceEpoch}_${_seq}',
        title: package.title,
        preResolvedPackage: package,
        preSelectedItems: List.unmodifiable(items),
      ),
    );
    notifyListeners();
    unawaited(_persistQueue(immediate: true));
    _pump();
  }

  void cancelTask(String id) {
    final idx = _tasks.indexWhere((t) => t.id == id);
    if (idx < 0) return;
    final t = _tasks[idx];
    if (t.status != SocialQueueStatus.completed &&
        t.status != SocialQueueStatus.cancelled) {
      t.status = SocialQueueStatus.cancelled;
      t.isPriority = false;
      t.statusText = 'Cancelled';
      notifyListeners();
      unawaited(_persistQueue(immediate: true));
      _pump();
    }
  }

  void pauseTask(String id) {
    final idx = _tasks.indexWhere((t) => t.id == id);
    if (idx < 0) return;
    final t = _tasks[idx];
    if (t.status == SocialQueueStatus.queued ||
        t.status == SocialQueueStatus.resolving ||
        t.status == SocialQueueStatus.downloading) {
      t.status = SocialQueueStatus.paused;
      t.statusText = 'Paused';
      notifyListeners();
      unawaited(_persistQueue(immediate: true));
    }
  }

  void resumeTask(String id) {
    final idx = _tasks.indexWhere((t) => t.id == id);
    if (idx < 0) return;
    final t = _tasks[idx];
    if (t.status == SocialQueueStatus.paused) {
      t.status = SocialQueueStatus.queued;
      t.statusText = 'Resuming download...';
      notifyListeners();
      unawaited(_persistQueue(immediate: true));
      _pump();
    }
  }

  /// Moves [id] to the front of the download queue and marks it highest priority.
  void prioritizeTask(String id) {
    final idx = _tasks.indexWhere((t) => t.id == id);
    if (idx < 0) return;
    final t = _tasks.removeAt(idx);
    t.isPriority = true;
    if (t.status == SocialQueueStatus.paused ||
        t.status == SocialQueueStatus.failed) {
      t.status = SocialQueueStatus.queued;
      t.errorText = null;
    }
    if (t.status == SocialQueueStatus.queued) {
      t.statusText = 'Priority · Next up';
    }
    _tasks.insert(0, t);
    notifyListeners();
    unawaited(_persistQueue(immediate: true));
    _pump();
  }

  void retryTask(String id) {
    final idx = _tasks.indexWhere((t) => t.id == id);
    if (idx < 0) return;
    final t = _tasks[idx];
    if (t.status == SocialQueueStatus.failed ||
        t.status == SocialQueueStatus.cancelled) {
      t.status = SocialQueueStatus.queued;
      t.progress = 0.0;
      t.errorText = null;
      t.statusText = 'Retrying in background...';
      notifyListeners();
      unawaited(_persistQueue(immediate: true));
      _pump();
    }
  }

  void clearFinished() {
    _tasks.removeWhere((t) => !t.isActive);
    notifyListeners();
    unawaited(_persistQueue(immediate: true));
  }

  void _pump() {
    while (_runningCount < maxConcurrent) {
      final candidates =
          _tasks.where((t) => t.status == SocialQueueStatus.queued).toList();
      if (candidates.isEmpty) break;
      final priorityCandidates = candidates.where((t) => t.isPriority).toList();
      final next = priorityCandidates.isNotEmpty
          ? priorityCandidates.first
          : candidates.last; // Priority first, otherwise FIFO
      _runningCount++;
      next.status = SocialQueueStatus.resolving;
      next.statusText =
          'Resolving ${SocialMediaDownloadService.platformDisplayName(next.platform)}...';
      notifyListeners();
      // Start Android Foreground Service immediately BEFORE resolving so closing
      // the app during link resolution never kills the download isolate.
      unawaited(BackgroundUploadService.startUpload(
        next.title.isNotEmpty
            ? next.title
            : '${SocialMediaDownloadService.platformDisplayName(next.platform)} Link',
        transferId: next.id,
      ));
      unawaited(_runTask(next));
    }
  }

  List<SocialMediaItem> _pickDefaultItems(SocialMediaResolvedPackage pkg) {
    final videos =
        pkg.items.where((i) => i.kind == SocialMediaItemKind.video).toList();
    if (videos.isNotEmpty) {
      if (pkg.platform == SocialMediaPlatform.youtube) {
        int tier(SocialMediaItem item) {
          final hasSeparateAudio = item.companionAudioUrl?.isNotEmpty ?? false;
          final hasKnownHeight = item.height > 0;
          final withinMobileBudget = !hasKnownHeight || item.height <= 360;
          if (!hasSeparateAudio && withinMobileBudget) return 0;
          if (hasSeparateAudio && withinMobileBudget) return 1;
          if (!hasSeparateAudio) return 2;
          return 3;
        }

        videos.sort((a, b) {
          final tierOrder = tier(a).compareTo(tier(b));
          if (tierOrder != 0) return tierOrder;
          return b.height.compareTo(a.height);
        });
      }
      return [videos.first];
    }
    final images =
        pkg.items.where((i) => i.kind == SocialMediaItemKind.image).toList();
    if (images.isNotEmpty) return images;
    return pkg.items.isNotEmpty ? [pkg.items.first] : const [];
  }

  Future<void> _runTask(SocialQueueTask task) async {
    try {
      if (task.preResolvedPackage == null &&
          TelegramSessionService.isPrivateTelegramUrl(task.url)) {
        final tg = TelegramSessionService.instance;
        await tg.ensureLoaded();
        if (!tg.isConnected) {
          throw Exception(
            'Sila log masuk akaun Telegram dahulu sebelum muat turun pautan private.',
          );
        }
        task.status = SocialQueueStatus.downloading;
        task.progress = 0.12;
        task.statusText = 'Fetching private Telegram media...';
        notifyListeners();
        unawaited(BackgroundUploadService.updateProgress(
          task.title.isNotEmpty ? task.title : 'Telegram Private',
          overallProgress,
          task.statusText,
          transferId: task.id,
        ));

        final autoRes = await tg.autoDownloadPrivateLink(task.url);
        if (task.status == SocialQueueStatus.cancelled ||
            task.status == SocialQueueStatus.paused) {
          return;
        }
        final media = autoRes.media;
        if (media == null) {
          throw Exception(
            autoRes.error ??
                'Gagal muat turun media Telegram private secara automatik.',
          );
        }

        task.title = media.filename;
        task.status = SocialQueueStatus.uploading;
        task.progress = 0.55;
        task.statusText = 'Uploading ${media.filename} to Cloud...';
        notifyListeners();
        try {
          await task.cloudState.uploadFile(
            file: media.file,
            filename: media.filename,
            isVault: task.isVault,
            folder: task.targetFolder,
            sourceOrigin: 'Telegram Private',
            suppressSystemNotification: true,
            onProgress: (p, statusMsg) {
              if (task.status == SocialQueueStatus.cancelled ||
                  task.status == SocialQueueStatus.paused) {
                return;
              }
              task.progress = (0.55 + p.clamp(0.0, 1.0) * 0.44).clamp(0.55, 0.99);
              task.statusText = statusMsg;
              notifyListeners();
              unawaited(BackgroundUploadService.updateProgress(
                media.filename,
                overallProgress,
                statusMsg,
                transferId: task.id,
              ));
            },
          );
        } finally {
          try {
            if (await media.file.exists()) {
              await media.file.delete();
            }
          } catch (_) {}
        }

        task.savedCount = 1;
        task.progress = 1.0;
        task.status = SocialQueueStatus.completed;
        task.statusText = 'Saved 1 item to Cloud';
        notifyListeners();
        return;
      }

      SocialMediaResolvedPackage pkg;
      List<SocialMediaItem> chosen;
      if (task.preResolvedPackage != null &&
          (task.preSelectedItems?.isNotEmpty ?? false)) {
        pkg = task.preResolvedPackage!.copyWith(resumeKey: task.id);
        chosen = task.preSelectedItems!;
      } else {
        pkg = (await _resolver(task.url)).copyWith(resumeKey: task.id);
        if (task.status == SocialQueueStatus.cancelled) return;
        task.title = pkg.title;
        chosen = _pickDefaultItems(pkg);
      }

      if (chosen.isEmpty) {
        throw Exception('No downloadable media found for this link.');
      }

      task.status = SocialQueueStatus.downloading;
      task.progress = task.progress.clamp(0.05, 1.0).toDouble();
      task.statusText = 'Downloading ${pkg.title}...';
      notifyListeners();

      int saved = 0;
      const maxAttempts = 2;
      for (int attempt = 1; attempt <= maxAttempts; attempt++) {
        try {
          saved = await _downloader(
            cloudState: task.cloudState,
            package: pkg,
            items: chosen,
            targetFolder: task.targetFolder,
            isVault: task.isVault,
            onProgress: (p, statusMsg) {
              if (task.status == SocialQueueStatus.cancelled ||
                  task.status == SocialQueueStatus.paused) {
                return;
              }
              task.progress =
                  math.max(task.progress, p.clamp(0.0, 0.995)).toDouble();
              task.status = statusMsg.toLowerCase().contains('uploading')
                  ? SocialQueueStatus.uploading
                  : SocialQueueStatus.downloading;
              task.statusText = statusMsg;
              notifyListeners();
              unawaited(BackgroundUploadService.updateProgress(
                pkg.title,
                overallProgress,
                statusMsg,
                transferId: task.id,
              ));
              unawaited(_persistQueue());
            },
          );
          break;
        } catch (err) {
          if (attempt >= maxAttempts ||
              task.status == SocialQueueStatus.cancelled ||
              task.status == SocialQueueStatus.paused) {
            rethrow;
          }
          task.statusText = 'Connection dropped · Retrying...';
          notifyListeners();
          await Future.delayed(const Duration(seconds: 2));
          if (task.status == SocialQueueStatus.cancelled ||
              task.status == SocialQueueStatus.paused) {
            return;
          }
          // Refresh signed stream URLs on retry if possible
          if (task.preResolvedPackage == null) {
            try {
              final refreshed = await _resolver(task.url);
              final refreshedItems = _pickDefaultItems(refreshed);
              if (refreshedItems.isNotEmpty) {
                pkg = refreshed;
                chosen = refreshedItems;
              }
            } catch (_) {}
          }
        }
      }

      if (task.status == SocialQueueStatus.cancelled ||
          task.status == SocialQueueStatus.paused) {
        return;
      }

      task.savedCount = saved;
      task.progress = 1.0;
      task.status = SocialQueueStatus.completed;
      task.statusText = 'Saved $saved item${saved == 1 ? '' : 's'} to Cloud';
      notifyListeners();
    } catch (e) {
      if (task.status == SocialQueueStatus.cancelled ||
          task.status == SocialQueueStatus.paused) {
        return;
      }
      task.status = SocialQueueStatus.failed;
      task.errorText = e.toString().replaceFirst('Exception: ', '');
      task.statusText = 'Failed: ${task.errorText}';
    } finally {
      _runningCount = (_runningCount - 1).clamp(0, maxConcurrent);
      unawaited(BackgroundUploadService.completeUpload(
        task.title.isNotEmpty ? task.title : task.url,
        isSuccess: task.status == SocialQueueStatus.completed,
        error: task.errorText,
        transferId: task.id,
        showNotification: activeCount == 0 &&
            (task.status == SocialQueueStatus.completed ||
                task.status == SocialQueueStatus.failed),
        customTitle: task.status == SocialQueueStatus.completed
            ? 'Saved to CloudeX Cloud'
            : 'Download Interrupted',
      ));
      notifyListeners();
      unawaited(_persistQueue(immediate: true));
      _pump();
    }
  }
}
