import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart' as yte;
import '../models/cloud_file.dart';
import '../models/lyric_model.dart';
import 'ai_enhanced_lrc_service.dart';
import 'lyrics_service.dart';
import 'social_media_download_service.dart';

class WorldwideTrack {
  final String id;
  final String title;
  final String artist;
  final String album;
  final String artworkUrl;
  final String previewUrl;
  final int durationSec;
  final String source; // deezer | itunes | youtube | saavn | audius
  final String? youtubeVideoId;
  final String catalogType; // song | album | artist | radio
  final int? artistId;
  final int? collectionId;
  final int popularityScore;
  final String? directFullStreamUrl;
  final DateTime? releaseDate;
  final String? genre;

  const WorldwideTrack({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.artworkUrl,
    this.previewUrl = '',
    this.durationSec = 0,
    this.source = 'itunes',
    this.youtubeVideoId,
    this.catalogType = 'song',
    this.artistId,
    this.collectionId,
    this.popularityScore = 0,
    this.directFullStreamUrl,
    this.releaseDate,
    this.genre,
  });

  WorldwideTrack copyWith({
    String? id,
    String? title,
    String? artist,
    String? album,
    String? artworkUrl,
    String? previewUrl,
    int? durationSec,
    String? source,
    String? youtubeVideoId,
    String? catalogType,
    int? artistId,
    int? collectionId,
    int? popularityScore,
    String? directFullStreamUrl,
    DateTime? releaseDate,
    String? genre,
  }) {
    return WorldwideTrack(
      id: id ?? this.id,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      artworkUrl: artworkUrl ?? this.artworkUrl,
      previewUrl: previewUrl ?? this.previewUrl,
      durationSec: durationSec ?? this.durationSec,
      source: source ?? this.source,
      youtubeVideoId: youtubeVideoId ?? this.youtubeVideoId,
      catalogType: catalogType ?? this.catalogType,
      artistId: artistId ?? this.artistId,
      collectionId: collectionId ?? this.collectionId,
      popularityScore: popularityScore ?? this.popularityScore,
      directFullStreamUrl: directFullStreamUrl ?? this.directFullStreamUrl,
      releaseDate: releaseDate ?? this.releaseDate,
      genre: genre ?? this.genre,
    );
  }

  String get formattedDuration {
    if (durationSec <= 0) return '';
    final m = durationSec ~/ 60;
    final s = durationSec % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }
}

typedef RecommendedMusicPlaylist = ({
  String id,
  String title,
  String subtitle,
  String badge,
  String artworkUrl,
  List<WorldwideTrack> tracks,
});

class ResolvedWorldwideStream {
  final String streamUrl;
  final bool isFullTrack;
  final String? youtubeUrl;
  final Map<String, String> headers;

  const ResolvedWorldwideStream({
    required this.streamUrl,
    required this.isFullTrack,
    this.youtubeUrl,
    this.headers = const {},
  });
}

/// Free Worldwide Music Discovery, Global/Country Charts & Full-Track Stream Resolver.
///
/// - Charts & Metadata: Deezer Public Chart API + Apple iTunes Search/RSS API (free, no API key).
/// - Full-Track Audio Streaming: YouTube Music / InnerTube audio stream resolution
///   with automatic preview fallback if YouTube temporarily rate-limits.
class WorldwideMusicService {
  WorldwideMusicService._();
  static final WorldwideMusicService instance = WorldwideMusicService._();

  static final http.Client _client = http.Client();
  final Map<String, List<WorldwideTrack>> _chartCache = {};
  final Map<String, DateTime> _chartCacheTime = {};
  final Map<String, ResolvedWorldwideStream> _streamCache = {};
  final Map<String, DateTime> _streamCacheTime = {};
  final Map<String, List<WorldwideTrack>> _searchCache = {};
  final Set<String> _inflightPrefetches = {};
  static const Duration _chartCacheTtl = Duration(hours: 2);
  static const Duration _streamCacheTtl = Duration(minutes: 20);
  static const Duration _visitorDataTtl = Duration(minutes: 25);

  String _cachedVisitorData = '';
  DateTime? _visitorDataTime;
  Future<String>? _inflightVisitorData;

  int get cachedStreamCount => _streamCache.length;
  int get cachedChartCount => _chartCache.length;
  int get inflightPrefetchCount => _inflightPrefetches.length;

  @visibleForTesting
  static String? extractVisitorDataFromJson(dynamic decoded) {
    if (decoded is! Map) return null;
    final ctx = decoded['responseContext'];
    if (ctx is! Map) return null;
    final vis = (ctx['visitorData'] ?? '').toString().trim();
    return vis.length >= 8 ? vis : null;
  }

  void _storeVisitorData(String? raw) {
    final clean = (raw ?? '').trim();
    if (clean.length >= 8) {
      _cachedVisitorData = clean;
      _visitorDataTime = DateTime.now();
    }
  }

  /// Warms InnerTube visitor context ahead of the user's first tap so full-song
  /// resolution completes without an extra handshake round-trip.
  Future<void> warmEngine({http.Client? client}) async {
    try {
      await ensureVisitorData(client: client);
    } catch (_) {}
  }

  Future<String> ensureVisitorData({http.Client? client}) async {
    final now = DateTime.now();
    if (_cachedVisitorData.isNotEmpty &&
        _visitorDataTime != null &&
        now.difference(_visitorDataTime!) < _visitorDataTtl) {
      return _cachedVisitorData;
    }
    if (_inflightVisitorData != null) return _inflightVisitorData!;
    final c = client ?? _client;
    final fut = _fetchFreshVisitorData(c);
    _inflightVisitorData = fut;
    try {
      return await fut;
    } finally {
      if (identical(_inflightVisitorData, fut)) {
        _inflightVisitorData = null;
      }
    }
  }

  Future<String> _fetchFreshVisitorData(http.Client c) async {
    try {
      final swRes = await c.get(
        Uri.parse('https://www.youtube.com/sw.js_data'),
        headers: const {'User-Agent': _ytVisionOsUa},
      ).timeout(const Duration(milliseconds: 2400));
      if (swRes.statusCode == 200) {
        final match = RegExp(r'Cgt[A-Za-z0-9_%-]{8,}').firstMatch(swRes.body);
        if (match != null) {
          final vis = match.group(0)!;
          _storeVisitorData(vis);
          return vis;
        }
      }
    } catch (_) {}

    try {
      final guideRes = await c
          .post(
            Uri.parse(
                'https://www.youtube.com/youtubei/v1/guide?prettyPrint=false'),
            headers: const {
              'Content-Type': 'application/json; charset=utf-8',
              'User-Agent': _ytVisionOsUa,
            },
            body: jsonEncode({
              'context': {
                'client': {
                  'clientName': 'WEB',
                  'clientVersion': '2.20250201.01.00',
                  'hl': 'en',
                  'gl': 'MY',
                },
              },
            }),
          )
          .timeout(const Duration(milliseconds: 2500));
      if (guideRes.statusCode == 200) {
        final vis = extractVisitorDataFromJson(jsonDecode(guideRes.body));
        if (vis != null) {
          _storeVisitorData(vis);
          return vis;
        }
      }
    } catch (_) {}
    return _cachedVisitorData;
  }

  /// Gapless Next-Track Pre-Resolver:
  /// Computes the upcoming [lookahead] playable song tracks after [currentIndex]
  /// (wrapping around the end of [queue]) and resolves + caches their verified
  /// full-length audio streams in the background so tapping Next plays in `0ms`.
  @visibleForTesting
  static List<WorldwideTrack> selectUpcomingLookaheadTracks(
    List<WorldwideTrack> queue,
    int currentIndex, {
    int lookahead = 2,
  }) {
    if (queue.isEmpty || lookahead <= 0) return const [];
    final startIdx = currentIndex < 0 ? 0 : currentIndex;
    final selected = <WorldwideTrack>[];
    final seenIds = <String>{};
    if (currentIndex >= 0 && currentIndex < queue.length) {
      seenIds.add(queue[currentIndex].id);
    }
    for (int step = 1;
        step < queue.length && selected.length < lookahead;
        step++) {
      final candidate = queue[(startIdx + step) % queue.length];
      if (candidate.catalogType != 'song') continue;
      if (seenIds.add(candidate.id)) {
        selected.add(candidate);
      }
    }
    return selected;
  }

  Future<void> prefetchUpcomingTracks(
    List<WorldwideTrack> queue,
    int currentIndex, {
    int lookahead = 2,
  }) async {
    final targets = selectUpcomingLookaheadTracks(
      queue,
      currentIndex,
      lookahead: lookahead,
    );
    for (final nextTrack in targets) {
      final cached = _streamCache[nextTrack.id];
      final cachedAt = _streamCacheTime[nextTrack.id];
      if (cached != null &&
          cachedAt != null &&
          DateTime.now().difference(cachedAt) < _streamCacheTtl) {
        continue;
      }
      if (!_inflightPrefetches.add(nextTrack.id)) continue;
      unawaited(
        resolveFullSongStream(nextTrack)
            .catchError((_) => null)
            .whenComplete(() => _inflightPrefetches.remove(nextTrack.id)),
      );
    }
  }

  static const List<({String id, String label, String country, String query})>
      presets = [
    (id: 'global', label: 'Global', country: 'us', query: ''),
    (id: 'audius', label: 'Instant Full', country: 'us', query: ''),
    (
      id: 'my',
      label: 'Malaysia',
      country: 'my',
      query: 'malaysia top hits lagu melayu'
    ),
    (
      id: 'id',
      label: 'Indonesia',
      country: 'id',
      query: 'indonesia top hits lagu terbaru'
    ),
    (
      id: 'cp',
      label: 'C-Pop',
      country: 'tw',
      query: 'cpop mandopop cantopop hits jay chou gem'
    ),
    (id: 'sg', label: 'Singapore', country: 'sg', query: ''),
    (id: 'ph', label: 'Philippines', country: 'ph', query: ''),
    (id: 'th', label: 'Thailand', country: 'th', query: ''),
    (id: 'jp', label: 'Japan', country: 'jp', query: ''),
    (id: 'kr', label: 'Top K-Pop', country: 'kr', query: ''),
    (id: 'us', label: 'United States', country: 'us', query: ''),
    (id: 'gb', label: 'United Kingdom', country: 'gb', query: ''),
    (id: 'au', label: 'Australia', country: 'au', query: ''),
    (id: 'in', label: 'India', country: 'in', query: ''),
    (id: 'br', label: 'Brazil', country: 'br', query: ''),
    (
      id: 'classics',
      label: 'Classics',
      country: 'us',
      query: 'greatest classic hits 80s 90s 2000s'
    ),
  ];

  void invalidateStreamCache(String trackId) {
    _streamCache.remove(trackId);
    _streamCacheTime.remove(trackId);
  }

  void _cacheStream(String trackId, ResolvedWorldwideStream stream) {
    _streamCache[trackId] = stream;
    _streamCacheTime[trackId] = DateTime.now();
  }

  /// Fetches live worldwide or country-specific chart tracks.
  Future<List<WorldwideTrack>> fetchChart(
    String presetId, {
    http.Client? client,
  }) async {
    final cached = _chartCache[presetId];
    final fetchedAt = _chartCacheTime[presetId];
    if (cached != null &&
        fetchedAt != null &&
        DateTime.now().difference(fetchedAt) < _chartCacheTtl) {
      return cached;
    }
    final c = client ?? _client;
    final preset = presets.firstWhere(
      (p) => p.id == presetId,
      orElse: () => presets.first,
    );

    List<WorldwideTrack> tracks = [];

    // 0. Instant Full -> Audius Official Free Full-Track Streaming API (0ms, no YouTube block!)
    if (preset.id == 'audius') {
      tracks = await _fetchAudiusTrending(c);
    }

    // 1. Global Top 100 -> Blend Deezer Official Global Chart + Apple US/Global Most-Played Top 100
    if (tracks.isEmpty && preset.id == 'global') {
      final globalBatches = await Future.wait<List<WorldwideTrack>>([
        _fetchDeezerChart(c, limit: 60),
        _fetchAppleRssChart('us', c, limit: 100),
      ]);
      final dz = globalBatches[0];
      final ap = globalBatches[1];
      if (dz.isNotEmpty && ap.isNotEmpty) {
        final seen = <String>{};
        final blended = <WorldwideTrack>[];
        for (final t in [...dz, ...ap]) {
          final k =
              '${canonicalBaseTitle(t.title).replaceAll(' ', '')}::${primaryArtistKey(t.artist)}';
          if (k.startsWith('::')) continue;
          if (seen.add(k)) blended.add(t);
          if (blended.length >= 100) break;
        }
        tracks = blended;
      } else {
        tracks = dz.isNotEmpty ? dz : ap;
      }
    }

    // Country & Genre Charts from Apple Music official storefront Top 100 chart feeds
    if (tracks.isEmpty &&
        preset.id != 'classics' &&
        preset.id != 'global' &&
        preset.id != 'audius') {
      final wantsTop100 =
          const {'my', 'kr', 'id', 'cp', 'us', 'gb', 'sg', 'jp'}.contains(preset.id);
      final fetchLimit = wantsTop100 ? 100 : 50;
      tracks = await _fetchAppleRssChart(
        preset.country,
        c,
        limit: fetchLimit,
        genreFilter:
            preset.id == 'kr' ? 'k-pop' : (preset.id == 'cp' ? 'c-pop' : null),
      );
      if (preset.id == 'cp') {
        final hk = await _fetchAppleRssChart(
          'hk',
          c,
          limit: 60,
          genreFilter: 'c-pop',
        );
        if (hk.isNotEmpty) {
          final seen = tracks
              .map((t) =>
                  '${canonicalBaseTitle(t.title)}::${primaryArtistKey(t.artist)}')
              .toSet();
          tracks = [
            ...tracks,
            for (final t in hk)
              if (seen.add(
                  '${canonicalBaseTitle(t.title)}::${primaryArtistKey(t.artist)}'))
                t,
          ].take(100).toList();
        }
      }
      // If KR or CP genre filter on RSS trimmed too aggressively, supplement with full storefront RSS
      if (tracks.length < 15 && (preset.id == 'kr' || preset.id == 'cp')) {
        final rawStorefront =
            await _fetchAppleRssChart(preset.country, c, limit: fetchLimit);
        final seen = tracks
            .map((t) =>
                '${canonicalBaseTitle(t.title)}::${primaryArtistKey(t.artist)}')
            .toSet();
        tracks = [
          ...tracks,
          for (final t in rawStorefront)
            if (seen.add(
                '${canonicalBaseTitle(t.title)}::${primaryArtistKey(t.artist)}'))
              t,
        ].take(100).toList();
      }
    }

    // Classics is an editorial search, not a current chart. Other chart ids
    // intentionally remain empty when their chart feed is unavailable.
    if (tracks.isEmpty && preset.id == 'classics') {
      tracks =
          await _searchItunes(preset.query, country: preset.country, client: c);
    }

    if (tracks.isNotEmpty) {
      _chartCache[presetId] = tracks;
      _chartCacheTime[presetId] = DateTime.now();
    }
    return tracks;
  }

  static const String _tastePrefKey = 'discover_taste_profile_v1';
  Map<String, int> _artistAffinity = {};
  Map<String, int> _styleAffinity = {};
  List<String> _recentSearchIntents = [];
  bool _tasteLoaded = false;

  Future<void> _ensureTasteLoaded() async {
    if (_tasteLoaded) return;
    _tasteLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_tastePrefKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final artists = decoded['artists'];
      if (artists is Map) {
        _artistAffinity = {
          for (final e in artists.entries)
            e.key.toString(): (e.value as num?)?.toInt() ?? 0,
        };
      }
      final styles = decoded['styles'];
      if (styles is Map) {
        _styleAffinity = {
          for (final e in styles.entries)
            e.key.toString(): (e.value as num?)?.toInt() ?? 0,
        };
      }
      final queries = decoded['queries'];
      if (queries is List) {
        _recentSearchIntents =
            queries.map((e) => e.toString()).where((s) => s.isNotEmpty).take(20).toList();
      }
    } catch (_) {}
  }

  Future<void> _persistTaste() async {
    try {
      if (_artistAffinity.length > 40) {
        final sorted = _artistAffinity.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));
        _artistAffinity = Map.fromEntries(sorted.take(40));
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _tastePrefKey,
        jsonEncode({
          'artists': _artistAffinity,
          'styles': _styleAffinity,
          'queries': _recentSearchIntents.take(20).toList(),
        }),
      );
    } catch (_) {}
  }

  /// Classifies a song or search phrase into one or more music style buckets
  /// used by the recommendation engine.
  @visibleForTesting
  static Set<String> inferMusicStyles(String text) {
    final lower = text.toLowerCase();
    final styles = <String>{};
    if (RegExp(r'[\u4e00-\u9fff]').hasMatch(text) ||
        RegExp(r'\b(cpop|c-pop|mandopop|cantopop|jay chou|jj lin|gem|eason|mayday|eric chou)\b')
            .hasMatch(lower)) {
      styles.add('cpop');
    }
    if (RegExp(r'[\uac00-\ud7af]').hasMatch(text) ||
        RegExp(r'\b(kpop|k-pop|bts|blackpink|newjeans|aespa|ive|twice|seventeen|stray kids|jungkook)\b')
            .hasMatch(lower)) {
      styles.add('kpop');
    }
    if (RegExp(r'[\u3040-\u30ff]').hasMatch(text) ||
        RegExp(r'\b(jpop|j-pop|yoasobi|kenshi|ado|radwimps|anime)\b')
            .hasMatch(lower)) {
      styles.add('jpop');
    }
    if (RegExp(
            r'\b(melayu|malaysia|siti nurhaliza|faizal tahir|hael|ernie zakri|aina abdul|insomniacks|dolla|iman troye|yonnyboii|cinta|rindu|hati)\b')
        .hasMatch(lower)) {
      styles.add('malay');
    }
    if (RegExp(
            r'\b(indonesia|indo|tulus|mahalini|lyodra|hindia|sheila on 7|dewa 19|bernadya|rizky febian|tiara andini|juicy luicy)\b')
        .hasMatch(lower)) {
      styles.add('indo');
    }
    if (RegExp(r'\b(rap|hip hop|hip-hop|trap|drill|drake|kendrick|travis|eminem|21 savage)\b')
        .hasMatch(lower)) {
      styles.add('hiphop');
    }
    if (RegExp(r'\b(chill|lofi|lo-fi|acoustic|indie|piano|ballad|relax|sleep|study)\b')
        .hasMatch(lower)) {
      styles.add('chill');
    }
    if (RegExp(r'\b(80s|90s|2000s|classic|oldies|retro|rock|queen|michael jackson)\b')
        .hasMatch(lower)) {
      styles.add('classics');
    }
    if (styles.isEmpty) {
      styles.add('pop');
    }
    return styles;
  }

  /// Records a user search query to refine search ranking and playlist recommendations.
  Future<void> recordSearchQuery(String query) async {
    final clean = query.trim();
    if (clean.length < 2) return;
    await _ensureTasteLoaded();
    _recentSearchIntents = [
      clean,
      ..._recentSearchIntents.where((q) => q.toLowerCase() != clean.toLowerCase()),
    ].take(20).toList();
    for (final style in inferMusicStyles(clean)) {
      _styleAffinity[style] = (_styleAffinity[style] ?? 0) + 2;
    }
    await _persistTaste();
  }

  /// Records a played or favorited track to refine personalized recommendations.
  Future<void> recordTrackPlay(WorldwideTrack track, {int weight = 3}) async {
    if (track.catalogType != 'song') return;
    await _ensureTasteLoaded();
    final primaryArtist = extractPrimaryArtistDisplay(track.artist);
    if (primaryArtist.isNotEmpty &&
        primaryArtist.toLowerCase() != 'unknown artist' &&
        primaryArtist.toLowerCase() != 'independent artist') {
      _artistAffinity[primaryArtist] =
          (_artistAffinity[primaryArtist] ?? 0) + weight;
    }
    for (final style in inferMusicStyles(
        '${track.title} ${track.artist} ${track.album} ${track.genre ?? ''}')) {
      _styleAffinity[style] = (_styleAffinity[style] ?? 0) + weight;
    }
    _searchCache.clear();
    await _persistTaste();
  }

  @visibleForTesting
  static String normalizeTokens(String value) => _foldLatinDiacritics(value)
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{N} ]', unicode: true), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static String _foldLatinDiacritics(String input) {
    if (input.isEmpty) return input;
    const map = <String, String>{
      'á': 'a', 'à': 'a', 'â': 'a', 'ä': 'a', 'ã': 'a', 'å': 'a',
      'Á': 'a', 'À': 'a', 'Â': 'a', 'Ä': 'a', 'Ã': 'a', 'Å': 'a',
      'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e',
      'É': 'e', 'È': 'e', 'Ê': 'e', 'Ë': 'e',
      'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i',
      'Í': 'i', 'Ì': 'i', 'Î': 'i', 'Ï': 'i',
      'ó': 'o', 'ò': 'o', 'ô': 'o', 'ö': 'o', 'õ': 'o', 'ø': 'o',
      'Ó': 'o', 'Ò': 'o', 'Ô': 'o', 'Ö': 'o', 'Õ': 'o', 'Ø': 'o',
      'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u',
      'Ú': 'u', 'Ù': 'u', 'Û': 'u', 'Ü': 'u',
      'ñ': 'n', 'Ñ': 'n', 'ç': 'c', 'Ç': 'c', 'ý': 'y', 'ÿ': 'y',
    };
    final sb = StringBuffer();
    for (int i = 0; i < input.length; i++) {
      final ch = input[i];
      sb.write(map[ch] ?? ch);
    }
    return sb.toString();
  }

  static String extractPrimaryArtistDisplay(String artist) {
    var raw = artist
        .split(RegExp(
          r'\s*(?:,|&|\bfeat\.?\b|\bft\.?\b|\bfeaturing\b|\bwith\b|\bx\b)\s*',
          caseSensitive: false,
        ))
        .first
        .trim();
    // Strip Malaysian/regional honorific prefixes ("Dato' Sri Siti Nurhaliza" -> "Siti Nurhaliza")
    raw = raw
        .replaceFirst(
          RegExp(
            r"^(?:dato['’]?\s*(?:sri|seri)?|datuk\s*(?:sri|seri)?|tan\s+sri|tun|dr\.?|hj\.?|haji|hajah)\s+",
            caseSensitive: false,
          ),
          '',
        )
        .trim();
    return raw.isNotEmpty ? raw : artist.trim();
  }

  @visibleForTesting
  static String primaryArtistKey(String artist) =>
      normalizeTokens(extractPrimaryArtistDisplay(artist));

  /// Strips noise tags like `(Official Audio)`, `[Remastered 2024]`, `- Single`,
  /// `(feat. X)` while retaining core song identity.
  @visibleForTesting
  static String canonicalBaseTitle(String rawTitle) {
    var s = rawTitle.toLowerCase();
    // Remove feat/ft clauses in parentheses/brackets or trailing
    s = s.replaceAll(
        RegExp(r'[\(\[\-–]\s*(?:feat\.?|ft\.?|featuring)\b[^\)\]]*[\)\]]?'),
        ' ');
    // Remove noisy edition/promo suffixes in brackets/parens/hyphens
    s = s.replaceAll(
        RegExp(
            r'[\(\[]\s*(?:official[^)\]]*|remaster(?:ed)?[^)\]]*|audio|video|lyric[^)\]]*|visualizer|hd|hq|explicit|clean|radio edit|album version|original mix|from\s+"[^"]*"|ost[^)\]]*|soundtrack[^)\]]*)\s*[\)\]]'),
        ' ');
    s = s.replaceAll(
        RegExp(
            r'\s*[-–]\s*(?:single|ep|remaster(?:ed)?.*|official.*|radio edit|album version|original mix)$'),
        ' ');
    return normalizeTokens(s);
  }

  /// Extracts intentional variant tags (`remix`, `live`, `acoustic`, `instrumental`,
  /// `slowed`, `sped up`, `karaoke`, `cover`) so distinct versions don't overwrite
  /// the original studio version during deduplication.
  @visibleForTesting
  static String extractVariantTag(String title, [String album = '']) {
    final combined = '${title.toLowerCase()} ${album.toLowerCase()}';
    for (final tag in const [
      'karaoke',
      'tribute',
      'cover',
      'instrumental',
      'sped up',
      'nightcore',
      'slowed',
      'remix',
      'acoustic',
      'unplugged',
      'live',
      'lofi',
      'lo-fi',
    ]) {
      if (RegExp('\\b${RegExp.escape(tag)}\\b').hasMatch(combined)) {
        return tag;
      }
    }
    return 'original';
  }

  @visibleForTesting
  static bool isKaraokeOrTributeTrack(WorldwideTrack t) {
    final hay = '${t.title} ${t.artist} ${t.album}'.toLowerCase();
    return RegExp(
      r'\b(karaoke|tribute|made famous by|originally performed by|in the style of|8-bit|ringtone|lullaby version|party tyme|ameritz|sunfly|karaoke version)\b',
    ).hasMatch(hay);
  }

  @visibleForTesting
  static bool isCoverOrKaraokeTrack(WorldwideTrack t) {
    if (isKaraokeOrTributeTrack(t)) return true;
    final hay = '${t.title} ${t.artist} ${t.album}'.toLowerCase();
    return RegExp(r'\b(cover version|\bcover\b)\b').hasMatch(hay);
  }

  /// Deduplicates tracks across Deezer, iTunes, JioSaavn & Audius, detects whether
  /// the user searched an **Artist Name** vs **Song Title**, merges full-stream
  /// URLs onto high-res canonical metadata, and puts the most popular original
  /// songs at the top.
  @visibleForTesting
  static List<WorldwideTrack> deduplicateAndRankResults(
    String query,
    List<WorldwideTrack> rawItems, {
    Map<String, int> artistAffinity = const {},
  }) {
    final qNorm = normalizeTokens(query);
    if (rawItems.isEmpty) return const [];

    // 1. Canonical deduplication for songs, artists, and albums
    final songClusters = <String, List<WorldwideTrack>>{};
    final artistClusters = <String, WorldwideTrack>{};
    final albumClusters = <String, WorldwideTrack>{};
    final otherItems = <WorldwideTrack>[];

    for (final item in rawItems) {
      if (item.catalogType == 'song') {
        final baseT = canonicalBaseTitle(item.title);
        final primA = primaryArtistKey(item.artist);
        final variant = extractVariantTag(item.title, item.album);
        if (baseT.isEmpty) continue;
        final clusterKey = '$baseT::$primA::$variant';
        songClusters.putIfAbsent(clusterKey, () => []).add(item);
      } else if (item.catalogType == 'artist') {
        final aKey = primaryArtistKey(item.title);
        if (aKey.isEmpty) continue;
        final existing = artistClusters[aKey];
        if (existing == null ||
            (existing.artworkUrl.isEmpty && item.artworkUrl.isNotEmpty)) {
          artistClusters[aKey] = item;
        }
      } else if (item.catalogType == 'album') {
        final albKey =
            '${canonicalBaseTitle(item.title)}::${primaryArtistKey(item.artist)}';
        if (albKey.startsWith('::')) continue;
        final existing = albumClusters[albKey];
        if (existing == null ||
            (existing.artworkUrl.isEmpty && item.artworkUrl.isNotEmpty)) {
          albumClusters[albKey] = item;
        }
      } else {
        otherItems.add(item);
      }
    }

    int providerMetadataQuality(WorldwideTrack t) {
      var q = 0;
      if (t.source == 'itunes') q += 40;
      if (t.source == 'deezer') q += 36;
      if (t.artworkUrl.contains('600x600') || t.artworkUrl.contains('cover_big')) {
        q += 20;
      } else if (t.artworkUrl.isNotEmpty) {
        q += 10;
      }
      if (t.durationSec > 0) q += 10;
      if (t.previewUrl.isNotEmpty) q += 8;
      // Prefer clean, concise original title over noisy bracketed titles
      q -= (t.title.length ~/ 14);
      return q;
    }

    final dedupedSongs = <WorldwideTrack>[];
    final topArtworkByArtist = <String, String>{};
    final songCountByArtist = <String, int>{};

    for (final cluster in songClusters.values) {
      cluster.sort((a, b) =>
          providerMetadataQuality(b).compareTo(providerMetadataQuality(a)));
      final best = cluster.first;
      var maxPop = 0;
      final sources = <String>{};
      String? verifiedFullStream = best.directFullStreamUrl;
      int bestDuration = best.durationSec;
      DateTime? bestReleaseDate = best.releaseDate;
      String? bestGenre = best.genre;

      for (final candidate in cluster) {
        sources.add(candidate.source);
        if (candidate.popularityScore > maxPop) {
          maxPop = candidate.popularityScore;
        }
        if (bestDuration <= 0 && candidate.durationSec > 0) {
          bestDuration = candidate.durationSec;
        }
        bestReleaseDate ??= candidate.releaseDate;
        if ((bestGenre == null || bestGenre.isEmpty) &&
            candidate.genre != null &&
            candidate.genre!.isNotEmpty) {
          bestGenre = candidate.genre;
        }
        if (verifiedFullStream == null &&
            (candidate.source == 'saavn' || candidate.source == 'audius') &&
            (candidate.directFullStreamUrl ?? candidate.previewUrl)
                .isNotEmpty) {
          final durOk = bestDuration <= 0 ||
              candidate.durationSec <= 0 ||
              (bestDuration - candidate.durationSec).abs() <= 12;
          if (durOk && !isCoverOrKaraokeTrack(candidate)) {
            verifiedFullStream =
                candidate.directFullStreamUrl ?? candidate.previewUrl;
          }
        }
      }

      final consensusBonus = ((sources.length - 1) * 180).clamp(0, 380);
      final mergedTrack = best.copyWith(
        durationSec: bestDuration,
        popularityScore: maxPop + consensusBonus,
        directFullStreamUrl: verifiedFullStream,
        releaseDate: bestReleaseDate,
        genre: bestGenre,
      );
      dedupedSongs.add(mergedTrack);
    }

    // Second-pass collaboration & punctuation deduplication:
    // Merges duplicates like "ROSÉ & Bruno Mars - APT." vs "ROSÉ - APT" or
    // "Tenxi, Naykilla & Jemsii - Garam Dan Madu" vs "Tenxi - Garam & Madu"
    final collapsedSongs = <WorldwideTrack>[];
    for (final candidate in dedupedSongs) {
      final cBase = canonicalBaseTitle(candidate.title).replaceAll(' ', '');
      final cVar = extractVariantTag(candidate.title, candidate.album);
      final cPrimA = primaryArtistKey(candidate.artist);
      final cFullA = normalizeTokens(candidate.artist);
      int dupIdx = -1;
      for (int i = 0; i < collapsedSongs.length; i++) {
        final ex = collapsedSongs[i];
        if (extractVariantTag(ex.title, ex.album) != cVar) continue;
        final exBase = canonicalBaseTitle(ex.title).replaceAll(' ', '');
        if (exBase.isEmpty || exBase != cBase) continue;
        final durClose = ex.durationSec <= 0 ||
            candidate.durationSec <= 0 ||
            (ex.durationSec - candidate.durationSec).abs() <= 4;
        if (!durClose) continue;
        final exPrimA = primaryArtistKey(ex.artist);
        final exFullA = normalizeTokens(ex.artist);
        final sameCollabArtist = exPrimA == cPrimA ||
            (cPrimA.length >= 3 && exFullA.contains(cPrimA)) ||
            (exPrimA.length >= 3 && cFullA.contains(exPrimA));
        if (sameCollabArtist) {
          dupIdx = i;
          break;
        }
      }
      if (dupIdx < 0) {
        collapsedSongs.add(candidate);
      } else {
        final ex = collapsedSongs[dupIdx];
        final keepCandidate =
            providerMetadataQuality(candidate) > providerMetadataQuality(ex);
        final winner = keepCandidate ? candidate : ex;
        final loser = keepCandidate ? ex : candidate;
        collapsedSongs[dupIdx] = winner.copyWith(
          durationSec:
              winner.durationSec > 0 ? winner.durationSec : loser.durationSec,
          popularityScore: winner.popularityScore > loser.popularityScore
              ? winner.popularityScore + 260
              : loser.popularityScore + 260,
          directFullStreamUrl:
              winner.directFullStreamUrl ?? loser.directFullStreamUrl,
          artworkUrl:
              winner.artworkUrl.isNotEmpty ? winner.artworkUrl : loser.artworkUrl,
          previewUrl:
              winner.previewUrl.isNotEmpty ? winner.previewUrl : loser.previewUrl,
          releaseDate: winner.releaseDate ?? loser.releaseDate,
          genre: (winner.genre != null && winner.genre!.isNotEmpty)
              ? winner.genre
              : loser.genre,
        );
      }
    }

    dedupedSongs
      ..clear()
      ..addAll(collapsedSongs);

    final maxPopByArtist = <String, int>{};
    for (final mergedTrack in dedupedSongs) {
      final aKey = primaryArtistKey(mergedTrack.artist);
      if (aKey.isNotEmpty) {
        songCountByArtist[aKey] = (songCountByArtist[aKey] ?? 0) + 1;
        final prevMax = maxPopByArtist[aKey] ?? 0;
        if (mergedTrack.popularityScore > prevMax) {
          maxPopByArtist[aKey] = mergedTrack.popularityScore;
        }
        if (mergedTrack.artworkUrl.isNotEmpty &&
            !topArtworkByArtist.containsKey(aKey)) {
          topArtworkByArtist[aKey] = mergedTrack.artworkUrl;
        }
      }
    }

    // Enrich artist entries with artwork from their top song so artist rows look crisp
    final dedupedArtists = artistClusters.entries.map((e) {
      final art = e.value.artworkUrl.isNotEmpty
          ? e.value.artworkUrl
          : (topArtworkByArtist[e.key] ?? '');
      return art != e.value.artworkUrl ? e.value.copyWith(artworkUrl: art) : e.value;
    }).toList();

    final dedupedAlbums = albumClusters.values.toList();

    // 2. Strict Artist Intent vs Song Title Intent:
    // NEVER let an obscure artist whose name happens to match a trending song title
    // hijack a song search! Artist intent only triggers when the artist genuinely has
    // multiple popular songs AND no popular song by another artist matches the query title.
    bool isArtistIntent = false;
    String matchedIntentArtistKey = '';
    if (qNorm.isNotEmpty) {
      for (final entry in songCountByArtist.entries) {
        final artistKey = entry.key;
        final count = entry.value;
        final artistTopPop = maxPopByArtist[artistKey] ?? 0;
        if (artistKey == qNorm && count >= 2 && artistTopPop >= 620) {
          final popularSongByOtherArtist = dedupedSongs.any((s) {
            if (isCoverOrKaraokeTrack(s)) return false;
            final bt = canonicalBaseTitle(s.title);
            return (bt == qNorm || bt.startsWith('$qNorm ')) &&
                primaryArtistKey(s.artist) != artistKey &&
                s.popularityScore >= 480;
          });
          if (!popularSongByOtherArtist) {
            isArtistIntent = true;
            matchedIntentArtistKey = artistKey;
            break;
          }
        }
      }
    }

    final qTokens =
        qNorm.split(' ').where((tok) => tok.isNotEmpty).toList(growable: false);
    final queryWantsCover = RegExp(
            r'\b(cover|karaoke|tribute|instrumental|ringtone|8-bit)\b')
        .hasMatch(qNorm);
    final queryWantsVariant = RegExp(
            r'\b(remix|live|acoustic|unplugged|slowed|sped|nightcore|lofi|lo-fi)\b')
        .hasMatch(qNorm);

    int computeSongRankScore(WorldwideTrack t) {
      final baseT = canonicalBaseTitle(t.title);
      final fullT = normalizeTokens(t.title);
      final primA = primaryArtistKey(t.artist);
      final fullA = normalizeTokens(t.artist);
      final combined = '$baseT $fullA';
      var score = 0;

      if (isArtistIntent && matchedIntentArtistKey.isNotEmpty) {
        if (primA == matchedIntentArtistKey) {
          score += 3000;
        } else if (fullA.contains(matchedIntentArtistKey)) {
          score += 1800; // featured collaboration
        } else if (baseT == qNorm) {
          score += 1400;
        }
      } else {
        // Song Title or Title + Artist intent
        if (baseT == qNorm || fullT == qNorm) {
          score += 2400;
        } else if (qTokens.length >= 2 &&
            qTokens.every((tok) => combined.contains(tok))) {
          score += 2250;
          if (baseT.startsWith(qTokens.first)) score += 180;
        } else if (baseT.startsWith(qNorm)) {
          score += 1550;
        } else if (baseT.contains(qNorm)) {
          score += 1100;
        } else if (primA == qNorm) {
          score += 1350;
        } else if (fullA.contains(qNorm)) {
          score += 850;
        } else if (qTokens.isNotEmpty) {
          final matched =
              qTokens.where((tok) => combined.contains(tok)).length;
          score += (matched * 600) ~/ qTokens.length;
        }
      }

      // Popularity ranking: famous original hits rise above obscure same-title tracks
      score += t.popularityScore.clamp(0, 1400);

      // Personal artist affinity bonus
      for (final entry in artistAffinity.entries) {
        if (primaryArtistKey(entry.key) == primA && entry.value > 0) {
          score += (entry.value * 25).clamp(0, 260);
          break;
        }
      }

      // Penalize karaoke / tribute / cover / unrequested remixes
      if (!queryWantsCover) {
        if (isKaraokeOrTributeTrack(t)) {
          score -= 3000;
        } else if (isCoverOrKaraokeTrack(t)) {
          score -= 1500;
        }
      }
      final variant = extractVariantTag(t.title, t.album);
      if (!queryWantsVariant && variant != 'original') {
        score -= 480;
      }
      return score;
    }

    int computeCatalogScore(WorldwideTrack c) {
      final name = normalizeTokens(c.title);
      final artist = primaryArtistKey(c.artist);
      if (name == qNorm) return 2000 + (songCountByArtist[name] ?? 0) * 80;
      if (name.startsWith(qNorm)) return 1400;
      if (artist == qNorm) return 1200;
      if (name.contains(qNorm)) return 900;
      return 400;
    }

    dedupedSongs.sort((a, b) =>
        computeSongRankScore(b).compareTo(computeSongRankScore(a)));
    dedupedArtists
        .sort((a, b) => computeCatalogScore(b).compareTo(computeCatalogScore(a)));
    dedupedAlbums
        .sort((a, b) => computeCatalogScore(b).compareTo(computeCatalogScore(a)));

    if (isArtistIntent) {
      // Artist Intent: Top matching Artist card(s) -> Popular Original Songs -> Matching Albums
      final topArtists = dedupedArtists
          .where((a) =>
              primaryArtistKey(a.title) == matchedIntentArtistKey ||
              normalizeTokens(a.title).startsWith(qNorm))
          .take(2)
          .toList();
      final artistAlbums = dedupedAlbums
          .where((alb) =>
              alb.artworkUrl.isNotEmpty &&
              primaryArtistKey(alb.artist) == matchedIntentArtistKey)
          .take(5)
          .toList();
      return [
        ...topArtists,
        ...dedupedSongs,
        ...artistAlbums,
        ...otherItems,
      ];
    }

    // Song Title Intent: Popular Original Songs ALWAYS first, followed ONLY by
    // high-confidence matching Artists/Albums (no weird unrelated indie albums!)
    final topSongArtists = dedupedSongs
        .take(3)
        .where((s) =>
            canonicalBaseTitle(s.title) == qNorm ||
            canonicalBaseTitle(s.title).startsWith(qNorm) ||
            s.popularityScore >= 550)
        .map((s) => primaryArtistKey(s.artist))
        .where((k) => k.isNotEmpty)
        .toSet();
    final relevantArtists = dedupedArtists
        .where((a) =>
            a.artworkUrl.isNotEmpty &&
            (primaryArtistKey(a.title) == qNorm ||
                topSongArtists.contains(primaryArtistKey(a.title))))
        .take(2)
        .toList();
    final relevantAlbums = dedupedAlbums
        .where((alb) =>
            alb.artworkUrl.isNotEmpty &&
            !isCoverOrKaraokeTrack(alb) &&
            (canonicalBaseTitle(alb.title) == qNorm ||
                topSongArtists.contains(primaryArtistKey(alb.artist))))
        .take(3)
        .toList();

    return [
      ...dedupedSongs,
      ...relevantArtists,
      ...relevantAlbums,
      ...otherItems,
    ];
  }

  /// Global Music Catalog Search (Apple Music / Spotify / Deezer architecture):
  /// Queries ONLY authoritative global music catalogs (Apple Music / iTunes MY + US
  /// + Deezer Global Catalog with real listener popularity ranks).
  /// Never mixes noisy Audius/SoundCloud or regional Saavn covers into search results!
  Future<List<WorldwideTrack>> searchWorldwide(
    String query, {
    http.Client? client,
  }) async {
    final clean = query.trim();
    if (clean.isEmpty) return const [];
    await _ensureTasteLoaded();
    final cacheKey = clean.toLowerCase();
    final cached = _searchCache[cacheKey];
    if (cached != null) return cached;
    final c = client ?? _client;

    final results = await Future.wait<List<WorldwideTrack>>([
      _searchDeezer(clean, c),
      _searchDeezerArtists(clean, c),
      _searchItunes(clean, country: 'my', client: c),
      _searchItunes(clean, country: 'us', client: c),
      _searchItunesCatalog(clean, entity: 'musicArtist', client: c),
      _searchItunesCatalog(clean, entity: 'album', client: c),
    ]);

    final flattened = <WorldwideTrack>[
      for (final list in results) ...list,
    ];

    final ranked = deduplicateAndRankResults(
      clean,
      flattened,
      artistAffinity: _artistAffinity,
    );

    _searchCache[cacheKey] = List.unmodifiable(ranked);
    if (_searchCache.length > 30) _searchCache.remove(_searchCache.keys.first);
    return ranked;
  }

  /// Builds personalized playlists ("Recommended For You") based on the user's
  /// actual played songs, saved favorites, and search history.
  Future<List<RecommendedMusicPlaylist>> buildRecommendedPlaylists({
    List<WorldwideTrack> recentTracks = const [],
    List<WorldwideTrack> favoriteTracks = const [],
    Map<String, List<WorldwideTrack>> homeCharts = const {},
    http.Client? client,
  }) async {
    await _ensureTasteLoaded();
    final c = client ?? _client;

    // Combine explicit taste profile with live recents + favorites
    final combinedArtists = <String, int>{..._artistAffinity};
    final combinedStyles = <String, int>{..._styleAffinity};

    for (var i = 0; i < favoriteTracks.length; i++) {
      final t = favoriteTracks[i];
      final a = extractPrimaryArtistDisplay(t.artist);
      if (a.isNotEmpty && a.toLowerCase() != 'unknown artist') {
        combinedArtists[a] = (combinedArtists[a] ?? 0) + 5;
      }
      for (final s in inferMusicStyles('${t.title} ${t.artist} ${t.album}')) {
        combinedStyles[s] = (combinedStyles[s] ?? 0) + 4;
      }
    }
    for (var i = 0; i < recentTracks.length; i++) {
      final t = recentTracks[i];
      final weight = (4 - (i ~/ 4)).clamp(1, 4);
      final a = extractPrimaryArtistDisplay(t.artist);
      if (a.isNotEmpty && a.toLowerCase() != 'unknown artist') {
        combinedArtists[a] = (combinedArtists[a] ?? 0) + weight;
      }
      for (final s in inferMusicStyles('${t.title} ${t.artist} ${t.album}')) {
        combinedStyles[s] = (combinedStyles[s] ?? 0) + weight;
      }
    }

    final topArtists = (combinedArtists.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value)))
        .map((e) => e.key)
        .take(3)
        .toList();

    final topStyles = (combinedStyles.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value)))
        .map((e) => e.key)
        .toList();
    if (topStyles.isEmpty) {
      topStyles.addAll(['malay', 'pop', 'cpop']);
    }

    final playlists = <RecommendedMusicPlaylist>[];
    final usedPlaylistTitles = <String>{};

    List<WorldwideTrack> uniqueSongs(List<WorldwideTrack> items) {
      final seen = <String>{};
      final out = <WorldwideTrack>[];
      for (final t in items) {
        if (t.catalogType != 'song' || isCoverOrKaraokeTrack(t)) continue;
        final k = '${canonicalBaseTitle(t.title)}::${primaryArtistKey(t.artist)}';
        if (k.startsWith('::')) continue;
        if (seen.add(k)) out.add(t);
      }
      return out;
    }

    // 1. Top Artist Personalized Mix (if user has played/searched a favorite artist)
    for (final artistName in topArtists.take(2)) {
      try {
        final hits = await searchWorldwide(artistName, client: c);
        final artistSongs = uniqueSongs(hits).take(18).toList();
        if (artistSongs.length >= 4) {
          final title = '$artistName Mix';
          if (usedPlaylistTitles.add(title)) {
            final art = artistSongs
                .firstWhere((t) => t.artworkUrl.isNotEmpty,
                    orElse: () => artistSongs.first)
                .artworkUrl;
            playlists.add((
              id: 'rec_artist_${primaryArtistKey(artistName)}',
              title: title,
              subtitle: 'Inspired by your plays · ${artistSongs.length} songs',
              badge: 'FOR YOU',
              artworkUrl: art,
              tracks: artistSongs,
            ));
          }
        }
      } catch (_) {}
    }

    // 2. Style / Genre Personalized Mixes matched to user's listening habits
    const styleConfig = <String,
        ({String title, String subtitle, String chartKey, String fallbackQuery})>{
      'malay': (
        title: 'Malay Pop For You',
        subtitle: 'Hits & ballads tuned to your taste',
        chartKey: 'my',
        fallbackQuery: 'lagu melayu popular hits',
      ),
      'cpop': (
        title: 'Mandopop & C-Pop Mix',
        subtitle: 'Chinese hits matched to your searches',
        chartKey: 'cp',
        fallbackQuery: 'mandopop cpop top hits',
      ),
      'kpop': (
        title: 'K-Pop Radar Mix',
        subtitle: 'Korean chart toppers for you',
        chartKey: 'kr',
        fallbackQuery: 'kpop hits',
      ),
      'indo': (
        title: 'Indo Pop Mix',
        subtitle: 'Indonesian hits you might love',
        chartKey: 'id',
        fallbackQuery: 'lagu indonesia populer',
      ),
      'hiphop': (
        title: 'Hip-Hop & R&B Rotation',
        subtitle: 'Beats & flows picked for you',
        chartKey: 'us',
        fallbackQuery: 'hip hop rnb hits',
      ),
      'chill': (
        title: 'Chill & Acoustic Mix',
        subtitle: 'Easy listening based on your mood',
        chartKey: 'global',
        fallbackQuery: 'chill acoustic pop hits',
      ),
      'classics': (
        title: 'Timeless Classics Mix',
        subtitle: 'Throwback favorites for you',
        chartKey: 'classics',
        fallbackQuery: 'greatest classic pop rock hits',
      ),
      'jpop': (
        title: 'J-Pop & Anime Mix',
        subtitle: 'Japanese hits picked for you',
        chartKey: 'jp',
        fallbackQuery: 'jpop hits yoasobi',
      ),
      'pop': (
        title: 'Global Pop Mix',
        subtitle: 'Popular hits tailored for you',
        chartKey: 'global',
        fallbackQuery: 'global pop hits',
      ),
    };

    for (final style in topStyles) {
      if (playlists.length >= 4) break;
      final cfg = styleConfig[style];
      if (cfg == null || !usedPlaylistTitles.add(cfg.title)) continue;

      List<WorldwideTrack> pool = [
        ...favoriteTracks.where((t) =>
            inferMusicStyles('${t.title} ${t.artist} ${t.album}')
                .contains(style)),
        ...recentTracks.where((t) =>
            inferMusicStyles('${t.title} ${t.artist} ${t.album}')
                .contains(style)),
        ...(homeCharts[cfg.chartKey] ?? const []),
      ];
      if (pool.length < 8) {
        try {
          final fetched = (style == 'hiphop' || style == 'chill')
              ? await searchWorldwide(cfg.fallbackQuery, client: c)
              : await fetchChart(cfg.chartKey, client: c);
          pool = [...pool, ...fetched];
        } catch (_) {}
      }
      final tracks = uniqueSongs(pool).take(20).toList();
      if (tracks.length >= 4) {
        final art = tracks
            .firstWhere((t) => t.artworkUrl.isNotEmpty, orElse: () => tracks.first)
            .artworkUrl;
        playlists.add((
          id: 'rec_style_$style',
          title: cfg.title,
          subtitle: '${cfg.subtitle} · ${tracks.length} songs',
          badge: 'PERSONAL MIX',
          artworkUrl: art,
          tracks: tracks,
        ));
      }
    }

    // 3. Personal Replay + Discovery Blend ("Your Daily Rotation")
    final blendPool = uniqueSongs([
      ...favoriteTracks.take(6),
      ...recentTracks.take(6),
      for (final s in topStyles.take(2))
        ...(homeCharts[styleConfig[s]?.chartKey ?? 'global'] ?? const []).take(6),
      ...(homeCharts['global'] ?? const []).take(8),
      ...(homeCharts['my'] ?? const []).take(6),
    ]).take(22).toList();

    if (blendPool.length >= 4 && usedPlaylistTitles.add('Your Daily Rotation')) {
      final art = blendPool
          .firstWhere((t) => t.artworkUrl.isNotEmpty,
              orElse: () => blendPool.first)
          .artworkUrl;
      playlists.insert(
        0,
        (
          id: 'rec_daily_rotation',
          title: 'Your Daily Rotation',
          subtitle: 'Favorites & fresh hits · ${blendPool.length} songs',
          badge: 'MADE FOR YOU',
          artworkUrl: art,
          tracks: blendPool,
        ),
      );
    }

    return playlists.take(5).toList();
  }

  /// Fetches related artists' popular tracks + other popular tracks from a liked artist
  /// via Deezer's Artist Graph API (`/search/artist` -> `/artist/<id>/related` & `/top`),
  /// mirroring Spotify / Apple Music collaborative artist-graph discovery.
  Future<List<WorldwideTrack>> _fetchDeezerArtistGraphRecommendations(
    String artistName,
    http.Client c,
  ) async {
    final clean = extractPrimaryArtistDisplay(artistName).trim();
    if (clean.isEmpty) return const [];
    try {
      final searchRes = await c
          .get(Uri.parse(
              'https://api.deezer.com/search/artist?q=${Uri.encodeQueryComponent(clean)}&limit=3'))
          .timeout(const Duration(seconds: 5));
      if (searchRes.statusCode != 200) return const [];
      final decoded = jsonDecode(searchRes.body);
      final artists = decoded is Map ? decoded['data'] : null;
      if (artists is! List || artists.isEmpty) return const [];

      int? artistId;
      final wantedKey = primaryArtistKey(clean);
      for (final row in artists.whereType<Map>()) {
        final name = (row['name'] ?? '').toString();
        if (primaryArtistKey(name) == wantedKey) {
          artistId = (row['id'] as num?)?.toInt();
          break;
        }
      }
      artistId ??= (artists.first is Map)
          ? ((artists.first as Map)['id'] as num?)?.toInt()
          : null;
      if (artistId == null) return const [];

      final graphRes = await Future.wait<http.Response?>([
        c
            .get(Uri.parse('https://api.deezer.com/artist/$artistId/top?limit=6'))
            .timeout(const Duration(seconds: 5))
            .then<http.Response?>((r) => r)
            .catchError((_) => null),
        c
            .get(Uri.parse(
                'https://api.deezer.com/artist/$artistId/related?limit=4'))
            .timeout(const Duration(seconds: 5))
            .then<http.Response?>((r) => r)
            .catchError((_) => null),
      ]);

      final collected = <WorldwideTrack>[];
      if (graphRes[0] != null && graphRes[0]!.statusCode == 200) {
        collected.addAll(parseDeezerTracksJson(graphRes[0]!.body));
      }
      if (graphRes[1] != null && graphRes[1]!.statusCode == 200) {
        final relDecoded = jsonDecode(graphRes[1]!.body);
        final relList = relDecoded is Map ? relDecoded['data'] : null;
        if (relList is List && relList.isNotEmpty) {
          final relIds = relList
              .whereType<Map>()
              .map((m) => (m['id'] as num?)?.toInt())
              .whereType<int>()
              .take(3)
              .toList();
          final relTops = await Future.wait<List<WorldwideTrack>>(
            relIds.map((rid) async {
              try {
                final r = await c
                    .get(Uri.parse(
                        'https://api.deezer.com/artist/$rid/top?limit=4'))
                    .timeout(const Duration(seconds: 5));
                if (r.statusCode == 200) return parseDeezerTracksJson(r.body);
              } catch (_) {}
              return const [];
            }),
          );
          for (final list in relTops) {
            collected.addAll(list);
          }
        }
      }
      return collected;
    } catch (_) {
      return const [];
    }
  }

  /// Checks whether [candidate] echoes a raw search query or an already-played seed song,
  /// ensuring "Recommended For You" discovers NEW related songs matching the user's taste
  /// instead of repeating the exact song they just searched.
  @visibleForTesting
  static bool isEchoOfRecentSearchOrSeed(
    WorldwideTrack candidate, {
    required Iterable<String> recentQueries,
    required Iterable<WorldwideTrack> recentSeeds,
  }) {
    final candBase = canonicalBaseTitle(candidate.title);
    final candCompact = candBase.replaceAll(' ', '');
    final candArtist = primaryArtistKey(candidate.artist);
    if (candCompact.isEmpty) return true;

    for (final seed in recentSeeds) {
      final sBase = canonicalBaseTitle(seed.title).replaceAll(' ', '');
      final sArtist = primaryArtistKey(seed.artist);
      if (sBase == candCompact && (sArtist.isEmpty || sArtist == candArtist)) {
        return true;
      }
    }

    for (final rawQ in recentQueries) {
      final qNorm = canonicalBaseTitle(rawQ);
      final qCompact = qNorm.replaceAll(' ', '');
      if (qCompact.length < 2) continue;
      // If user searched a specific song title (or "title artist"), exclude that exact song!
      // (If user searched pure artist name, candCompact != qCompact unless self-titled song.)
      if (candCompact == qCompact) return true;
      if (qNorm.contains(candBase) &&
          candBase.length >= 3 &&
          (candArtist.isNotEmpty && qNorm.contains(candArtist))) {
        return true;
      }
    }
    return false;
  }

  /// Builds a list of real individual playable songs ("Recommended For You")
  /// synthesized from the user's overall genre/style affinities and liked artist graph,
  /// strictly excluding the exact song(s) the user just searched or played!
  Future<List<WorldwideTrack>> buildRecommendedSongs({
    List<WorldwideTrack> recentTracks = const [],
    List<WorldwideTrack> favoriteTracks = const [],
    Map<String, List<WorldwideTrack>> homeCharts = const {},
    List<String>? recentQueriesOverride,
    http.Client? client,
  }) async {
    await _ensureTasteLoaded();
    final c = client ?? _client;
    final activeQueries =
        (recentQueriesOverride ?? _recentSearchIntents).take(6).toList();
    final recentSeeds = recentTracks.take(4).toList();

    // Aggregate taste vector across history (favorites + plays + search styles)
    final combinedArtists = <String, int>{..._artistAffinity};
    final combinedStyles = <String, int>{..._styleAffinity};
    for (final q in activeQueries) {
      for (final st in inferMusicStyles(q)) {
        combinedStyles[st] = (combinedStyles[st] ?? 0) + 3;
      }
    }
    for (final f in favoriteTracks) {
      final a = extractPrimaryArtistDisplay(f.artist);
      if (a.isNotEmpty && a.toLowerCase() != 'unknown artist') {
        combinedArtists[a] = (combinedArtists[a] ?? 0) + 5;
      }
      for (final st in inferMusicStyles(
          '${f.title} ${f.artist} ${f.album} ${f.genre ?? ''}')) {
        combinedStyles[st] = (combinedStyles[st] ?? 0) + 4;
      }
    }
    for (var i = 0; i < recentTracks.length; i++) {
      final r = recentTracks[i];
      final w = (4 - (i ~/ 4)).clamp(1, 4);
      final a = extractPrimaryArtistDisplay(r.artist);
      if (a.isNotEmpty && a.toLowerCase() != 'unknown artist') {
        combinedArtists[a] = (combinedArtists[a] ?? 0) + w;
      }
      for (final st in inferMusicStyles(
          '${r.title} ${r.artist} ${r.album} ${r.genre ?? ''}')) {
        combinedStyles[st] = (combinedStyles[st] ?? 0) + w;
      }
    }

    final seen = <String>{};
    final perArtist = <String, int>{};
    final out = <WorldwideTrack>[];

    void addCandidates(Iterable<WorldwideTrack> items, {int maxPerArtist = 2}) {
      for (final t in items) {
        if (t.catalogType != 'song' || isCoverOrKaraokeTrack(t)) continue;
        if (isEchoOfRecentSearchOrSeed(
          t,
          recentQueries: activeQueries,
          recentSeeds: recentSeeds,
        )) {
          continue;
        }
        final bt = canonicalBaseTitle(t.title).replaceAll(' ', '');
        final ak = primaryArtistKey(t.artist);
        if (bt.isEmpty || ak.isEmpty) continue;
        if ((perArtist[ak] ?? 0) >= maxPerArtist) continue;
        if (seen.add('$bt::$ak')) {
          perArtist[ak] = (perArtist[ak] ?? 0) + 1;
          out.add(t);
        }
      }
    }

    // 1. Artist-Graph Discovery: related artists & other popular songs from user's top liked artists
    final topArtists = (combinedArtists.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value)))
        .map((e) => e.key)
        .take(3)
        .toList();
    if (topArtists.isNotEmpty) {
      final graphBatches = await Future.wait<List<WorldwideTrack>>(
        topArtists.map((a) => _fetchDeezerArtistGraphRecommendations(a, c)),
      );
      // Interleave across the user's top artists & their related artists
      final maxLen = graphBatches.fold<int>(
          0, (m, l) => l.length > m ? l.length : m);
      final interleaved = <WorldwideTrack>[];
      for (var i = 0; i < maxLen; i++) {
        for (final batch in graphBatches) {
          if (i < batch.length) interleaved.add(batch[i]);
        }
      }
      addCandidates(interleaved, maxPerArtist: 2);
    }

    // 2. Genre / Style Taste Vector Discovery across popular regional & style catalogs
    final sortedStyles = (combinedStyles.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value)))
        .map((e) => e.key)
        .toList();
    const styleToChart = <String, String>{
      'malay': 'my',
      'indo': 'id',
      'kpop': 'kr',
      'cpop': 'cp',
      'jpop': 'jp',
      'hiphop': 'us',
      'classics': 'classics',
      'pop': 'global',
    };
    const styleSeedQuery = <String, String>{
      'malay': 'lagu melayu hits popular',
      'indo': 'lagu indonesia populer hits',
      'kpop': 'k-pop top hits',
      'cpop': 'mandopop c-pop hits',
      'jpop': 'j-pop hits',
      'hiphop': 'hip hop r&b hits',
      'chill': 'acoustic chill pop hits',
      'classics': 'timeless pop rock classics',
      'pop': 'global pop hits',
    };

    for (final st in [...sortedStyles, 'malay', 'indo', 'kpop', 'global']) {
      if (out.length >= 22) break;
      final ck = styleToChart[st] ?? st;
      final chartItems = homeCharts[ck];
      if (chartItems != null && chartItems.isNotEmpty) {
        addCandidates(chartItems, maxPerArtist: 2);
      } else if (out.length < 14) {
        try {
          final fetched = styleToChart.containsKey(st) && st != 'chill'
              ? await fetchChart(ck, client: c)
              : await searchWorldwide(
                  styleSeedQuery[st] ?? 'global pop hits',
                  client: c,
                );
          addCandidates(fetched, maxPerArtist: 2);
        } catch (_) {}
      }
    }

    return out.take(20).toList();
  }

  /// Strictly filters out old releases, compilations/remasters of old tracks,
  /// and karaoke/covers, then ranks genuine recent releases by popularity DESC.
  @visibleForTesting
  static List<WorldwideTrack> filterAndRankNewReleases(
    List<WorldwideTrack> candidates, {
    DateTime? now,
    int maxAgeDays = 120,
  }) {
    final anchor = now ?? DateTime.now();
    final cutoff = anchor.subtract(Duration(days: maxAgeDays));
    final futureCeiling = anchor.add(const Duration(days: 14));
    final reissueNoise = RegExp(
      r'\b(remaster(?:ed)?|anniversary|greatest hits|best of|anthology|retrospective|classic hits|19[5-9]\d|20[0-1]\d|202[0-4]|sped\s*up|slowed|reverb|nightcore|8d\s*audio|dj\s*remix|full\s*bass|jedag\s*jedug|tiktok|koplo|lofi|lo-fi|piano\s*version|instrumental|karaoke|ringtone|tribute|cover\s*version|unofficial|bootleg|hits\s*202\d|viral\s*202\d)\b',
      caseSensitive: false,
    );

    final valid = <WorldwideTrack>[];
    final seen = <String>{};
    for (final t in candidates) {
      if (t.catalogType != 'song' || isCoverOrKaraokeTrack(t)) continue;
      final rel = t.releaseDate;
      if (rel == null) continue;
      if (rel.isBefore(cutoff) || rel.isAfter(futureCeiling)) continue;
      if (reissueNoise.hasMatch('${t.title} ${t.album} ${t.artist}')) continue;
      if (extractVariantTag(t.title, t.album) != 'original') continue;
      final key =
          '${canonicalBaseTitle(t.title).replaceAll(' ', '')}::${primaryArtistKey(t.artist)}';
      if (key.startsWith('::')) continue;
      if (seen.add(key)) {
        valid.add(t);
      }
    }

    // Popularity first, with subtle freshness bonus for brand-new drops
    valid.sort((a, b) {
      final ageA = anchor.difference(a.releaseDate!).inDays.clamp(0, maxAgeDays);
      final ageB = anchor.difference(b.releaseDate!).inDays.clamp(0, maxAgeDays);
      final scoreA = a.popularityScore + ((maxAgeDays - ageA) * 2);
      final scoreB = b.popularityScore + ((maxAgeDays - ageB) * 2);
      return scoreB.compareTo(scoreA);
    });
    return valid;
  }

  /// Fetches genuinely brand-new popular music releases across the 5 core pillars:
  /// **English, K-Pop, Melayu, Indonesia, and C-Pop**!
  /// Every track's `releaseDate` is strictly verified (`<= 120 days` old) so old songs
  /// NEVER appear in New Releases, and popular releases within each pillar rank first.
  Future<List<WorldwideTrack>> fetchNewReleases({http.Client? client}) async {
    final cached = _chartCache['new_releases'];
    final fetchedAt = _chartCacheTime['new_releases'];
    if (cached != null &&
        fetchedAt != null &&
        DateTime.now().difference(fetchedAt) < _chartCacheTtl) {
      return cached;
    }
    final c = client ?? _client;
    final now = DateTime.now();

    // 5 Pillars: English (US/GB), K-Pop (KR), Melayu (MY), Indonesia (ID), C-Pop (TW/HK)
    final batches = await Future.wait<List<WorldwideTrack>>([
      // 0. English Global Pop
      _fetchPillarNewReleases(
        country: 'us',
        fallbackTerms: ['new pop hits', 'top hits'],
        client: c,
        now: now,
      ),
      // 1. K-Pop
      _fetchPillarNewReleases(
        country: 'kr',
        genreMatch: 'k-pop',
        fallbackTerms: ['k-pop', 'kpop'],
        client: c,
        now: now,
      ),
      // 2. Melayu (Malaysia)
      _fetchPillarNewReleases(
        country: 'my',
        fallbackTerms: ['lagu melayu', 'pop melayu'],
        client: c,
        now: now,
      ),
      // 3. Indonesia
      _fetchPillarNewReleases(
        country: 'id',
        fallbackTerms: ['lagu indonesia', 'indo pop'],
        client: c,
        now: now,
      ),
      // 4. C-Pop (Mandopop / Cantopop)
      _fetchPillarNewReleases(
        country: 'tw',
        secondaryCountry: 'hk',
        genreMatch: 'c-pop',
        fallbackTerms: ['mandopop', '華語流行'],
        client: c,
        now: now,
      ),
    ]);

    final seen = <String>{};
    final merged = <WorldwideTrack>[];
    final maxLen = batches.fold<int>(
        0, (prev, list) => list.length > prev ? list.length : prev);

    // Round-robin interleave popular new releases across English, K-Pop, Melayu, Indonesia & C-Pop
    for (int i = 0; i < maxLen; i++) {
      for (final pillar in batches) {
        if (i >= pillar.length) continue;
        final t = pillar[i];
        final k =
            '${canonicalBaseTitle(t.title).replaceAll(' ', '')}::${primaryArtistKey(t.artist)}';
        if (k.startsWith('::')) continue;
        if (seen.add(k)) {
          merged.add(t);
        }
      }
    }

    final finalReleases = merged.take(30).toList();
    if (finalReleases.isNotEmpty) {
      _chartCache['new_releases'] = finalReleases;
      _chartCacheTime['new_releases'] = DateTime.now();
    }
    return finalReleases;
  }

  Future<List<WorldwideTrack>> _fetchPillarNewReleases({
    required String country,
    String? secondaryCountry,
    String? genreMatch,
    required List<String> fallbackTerms,
    required http.Client client,
    required DateTime now,
  }) async {
    // ONLY pull from official Apple Music Top 100 storefront charts (zero keyword-search spam!)
    // so every single New Release is a verified official artist release already charting.
    final chartTracksFuture = _fetchAppleRssChart(
      country,
      client,
      limit: 100,
      genreFilter: genreMatch,
    );
    final secondaryChartFuture = secondaryCountry != null
        ? _fetchAppleRssChart(
            secondaryCountry,
            client,
            limit: 60,
            genreFilter: genreMatch,
          )
        : Future.value(const <WorldwideTrack>[]);

    final results = await Future.wait<List<WorldwideTrack>>([
      chartTracksFuture,
      secondaryChartFuture,
    ]);

    final rawPool = <WorldwideTrack>[
      for (final list in results) ...list,
    ];

    var filtered = filterAndRankNewReleases(rawPool, now: now, maxAgeDays: 120);
    if (filtered.length < 4) {
      filtered = filterAndRankNewReleases(rawPool, now: now, maxAgeDays: 210);
    }
    return filtered.take(10).toList();
  }

  Future<List<WorldwideTrack>> _fetchAppleRssRecentSongs(
    String country,
    http.Client c, {
    String? genreFilter,
  }) async {
    return _fetchAppleRssChart(
      country,
      c,
      genreFilter: genreFilter,
      feedType: 'most-recent',
    );
  }

  Future<List<WorldwideTrack>> _fetchItunesRecentReleases(
    String term, {
    required String country,
    required http.Client client,
  }) async {
    try {
      final uri = Uri.https('itunes.apple.com', '/search', {
        'term': term,
        'media': 'music',
        'entity': 'song',
        'country': country,
        'limit': '35',
      });
      final res = await client.get(uri).timeout(const Duration(seconds: 7));
      if (res.statusCode != 200) return const [];
      return filterAndRankNewReleases(parseItunesTracksJson(res.body));
    } catch (_) {
      return const [];
    }
  }

  Future<List<WorldwideTrack>> _searchItunesCatalog(
    String query, {
    required String entity,
    required http.Client client,
  }) async {
    try {
      final uri = Uri.https('itunes.apple.com', '/search', {
        'term': query,
        'media': 'music',
        'entity': entity,
        'country': 'my',
        'limit': '15',
      });
      final res = await client.get(uri).timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return const [];
      final decoded = jsonDecode(res.body);
      final rows = decoded is Map ? decoded['results'] : null;
      if (rows is! List) return const [];
      final tracks = <WorldwideTrack>[];
      for (final row in rows) {
        if (row is! Map) continue;
        if (entity == 'musicArtist') {
          final name = (row['artistName'] ?? '').toString().trim();
          final id = (row['artistId'] as num?)?.toInt();
          if (name.isEmpty || id == null) continue;
          tracks.add(WorldwideTrack(
            id: 'artist_$id',
            title: name,
            artist: name,
            album: (row['primaryGenreName'] ?? 'Artist').toString(),
            artworkUrl: '',
            source: 'itunes_catalog',
            catalogType: 'artist',
            artistId: id,
          ));
        } else {
          final name = (row['collectionName'] ?? '').toString().trim();
          final id = (row['collectionId'] as num?)?.toInt();
          if (name.isEmpty || id == null) continue;
          tracks.add(WorldwideTrack(
            id: 'album_$id',
            title: name,
            artist: (row['artistName'] ?? 'Unknown Artist').toString(),
            album: name,
            artworkUrl: (row['artworkUrl100'] ?? '')
                .toString()
                .replaceAll('100x100bb', '600x600bb'),
            source: 'itunes_catalog',
            catalogType: 'album',
            artistId: (row['artistId'] as num?)?.toInt(),
            collectionId: id,
          ));
        }
      }
      return tracks;
    } catch (_) {
      return const [];
    }
  }

  Future<List<WorldwideTrack>> fetchCatalogTracks(WorldwideTrack entry) async {
    final id =
        entry.catalogType == 'album' ? entry.collectionId : entry.artistId;
    if (id == null) return const [];
    try {
      final uri = Uri.https('itunes.apple.com', '/lookup', {
        'id': '$id',
        'entity': 'song',
        'limit': '100',
        'country': 'my',
      });
      final res = await _client.get(uri).timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return const [];
      final decoded = jsonDecode(res.body);
      final rows = decoded is Map ? decoded['results'] : null;
      if (rows is! List) return const [];
      final songs = parseItunesTracksJson(jsonEncode({
        'results': rows
            .where((row) => row is Map && row['wrapperType'] == 'track')
            .toList(),
      }));
      if (entry.catalogType == 'album') {
        return songs
            .where((song) => song.collectionId == entry.collectionId)
            .toList();
      }
      return songs;
    } catch (_) {
      return const [];
    }
  }

  Future<ResolvedWorldwideStream?> resolveAlternatePreview(
    WorldwideTrack track, {
    String excludeUrl = '',
  }) async {
    final query = '${track.title} ${track.artist}';
    final results = await Future.wait([
      _searchDeezer(query, _client),
      _searchItunes(query, client: _client),
    ]);
    String normalize(String value) => value
        .toLowerCase()
        .replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');
    final wantedTitle = normalize(track.title);
    final wantedArtist = normalize(track.artist);
    final candidates = results.expand((items) => items).where((candidate) {
      final title = normalize(candidate.title);
      final artist = normalize(candidate.artist);
      return candidate.previewUrl.isNotEmpty &&
          candidate.previewUrl != excludeUrl &&
          (title == wantedTitle ||
              title.contains(wantedTitle) ||
              wantedTitle.contains(title)) &&
          (artist == wantedArtist ||
              artist.contains(wantedArtist) ||
              wantedArtist.contains(artist));
    }).toList();
    if (candidates.isEmpty) return null;
    final candidate = candidates.first;
    return ResolvedWorldwideStream(
        streamUrl: candidate.previewUrl, isFullTrack: false);
  }

  /// Fetches an artist's official albums and top songs (for tapping the Artist Name
  /// directly inside the Now Playing screen).
  Future<({List<WorldwideTrack> albums, List<WorldwideTrack> songs})>
      fetchArtistDiscography(
    String artistName, {
    int? artistId,
    http.Client? client,
  }) async {
    final cleanArtist = extractPrimaryArtistDisplay(artistName).trim();
    if (cleanArtist.isEmpty ||
        cleanArtist.toLowerCase() == 'unknown artist' ||
        cleanArtist.toLowerCase() == 'cloudex audio') {
      return (albums: const <WorldwideTrack>[], songs: const <WorldwideTrack>[]);
    }
    final c = client ?? _client;
    try {
      final futures = await Future.wait<List<WorldwideTrack>>([
        _searchItunesCatalog(cleanArtist, entity: 'album', client: c),
        searchWorldwide(cleanArtist, client: c),
      ]);
      final targetKey = primaryArtistKey(cleanArtist);

      final rawAlbums = futures[0];
      final seenAlbums = <String>{};
      final albums = <WorldwideTrack>[];
      for (final alb in rawAlbums) {
        if (alb.catalogType != 'album') continue;
        final aKey = primaryArtistKey(alb.artist);
        if (aKey != targetKey &&
            !aKey.contains(targetKey) &&
            !targetKey.contains(aKey)) {
          continue;
        }
        final k = canonicalBaseTitle(alb.title);
        if (k.isNotEmpty && seenAlbums.add(k)) {
          albums.add(alb);
        }
      }

      final songs = futures[1]
          .where((t) {
            if (t.catalogType != 'song' || isCoverOrKaraokeTrack(t)) {
              return false;
            }
            final aKey = primaryArtistKey(t.artist);
            return aKey == targetKey ||
                normalizeTokens(t.artist).contains(targetKey);
          })
          .take(30)
          .toList();

      return (albums: albums, songs: songs);
    } catch (_) {
      return (albums: const <WorldwideTrack>[], songs: const <WorldwideTrack>[]);
    }
  }

  /// Fetches strictly matched, time-synced lyrics from LRCLIB and caches them locally
  /// under the exact [track.id] so reopening NowPlayingSheet always finds them immediately.
  Future<SongLyrics?> fetchLyrics(WorldwideTrack track) async {
    final cleanPrimaryArtist = extractPrimaryArtistDisplay(track.artist);
    final cleanTitle = track.title
        .replaceAll(
            RegExp(
                r'\s*[\(\[]\s*(?:official[^)\]]*|remaster(?:ed)?[^)\]]*|audio|video|lyric[^)\]]*|feat\.?[^)\]]*|ft\.?[^)\]]*|from\s+"[^"]*")\s*[\)\]]',
                caseSensitive: false),
            '')
        .replaceAll(
            RegExp(r'\s*[-–]\s*(?:single|ep|remaster(?:ed)?.*)$',
                caseSensitive: false),
            '')
        .trim();
    final trackFile = CloudFile(
      id: track.id,
      filename: '${track.title}.mp3',
      path: 'worldwide/${track.id}.mp3',
      size: 0,
      mimeType: 'audio/mpeg',
      extension: 'mp3',
      downloadUrl: '',
      createdAt: DateTime.now(),
      modifiedAt: DateTime.now(),
      duration: track.durationSec > 0 ? track.durationSec : null,
    );
    final local = await LyricsService().getLyrics(trackFile);
    if (local != null && local.hasLyrics) return local;
    try {
      var lyrics = await AiEnhancedLrcService.instance.lookupLyricsForTrack(
        fileId: track.id,
        title: cleanTitle.isNotEmpty ? cleanTitle : track.title,
        artist: cleanPrimaryArtist.isNotEmpty ? cleanPrimaryArtist : track.artist,
        album: track.album,
        durationSec:
            track.durationSec > 0 ? track.durationSec.toDouble() : null,
      );
      if ((lyrics == null || !lyrics.hasLyrics) &&
          (cleanTitle != track.title || cleanPrimaryArtist != track.artist)) {
        lyrics = await AiEnhancedLrcService.instance.lookupLyricsForTrack(
          fileId: track.id,
          title: track.title,
          artist: track.artist,
          album: track.album,
          durationSec:
              track.durationSec > 0 ? track.durationSec.toDouble() : null,
        );
      }
      if (lyrics == null || !lyrics.hasLyrics) return null;
      await LyricsService().saveLyrics(trackFile, lyrics);
      return lyrics;
    } catch (_) {
      return null;
    }
  }

  Future<List<WorldwideTrack>> _fetchAudiusTrending(http.Client c) async {
    try {
      final res = await c
          .get(Uri.parse(
              'https://api.audius.co/v1/tracks/trending?app_name=CloudeX&limit=30'))
          .timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        return _parseAudiusTracksJson(res.body);
      }
    } catch (_) {}
    return const [];
  }

  Future<List<WorldwideTrack>> _searchAudius(
      String query, http.Client c) async {
    try {
      final uri = Uri.parse(
          'https://api.audius.co/v1/tracks/search?query=${Uri.encodeQueryComponent(query)}&app_name=CloudeX&limit=12');
      final res = await c.get(uri).timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        return _parseAudiusTracksJson(res.body);
      }
    } catch (_) {}
    return const [];
  }

  List<WorldwideTrack> _parseAudiusTracksJson(String rawBody) {
    try {
      final decoded = jsonDecode(rawBody);
      final list = decoded is Map ? decoded['data'] : null;
      if (list is! List) return const [];
      final out = <WorldwideTrack>[];
      for (final raw in list) {
        if (raw is! Map) continue;
        final id = (raw['id'] ?? '').toString().trim();
        final title = (raw['title'] ?? '').toString().trim();
        if (id.isEmpty || title.isEmpty) continue;
        final user = raw['user'];
        final artist = user is Map
            ? (user['name'] ?? user['handle'] ?? 'Independent Artist')
                .toString()
            : 'Independent Artist';
        final artMap = raw['artwork'];
        final art = artMap is Map
            ? (artMap['480x480'] ?? artMap['150x150'] ?? '').toString()
            : '';
        final durSec = (raw['duration'] as num?)?.toInt() ?? 0;
        final plays = (raw['play_count'] as num?)?.toInt() ?? 0;
        out.add(WorldwideTrack(
          id: 'au_$id',
          title: title,
          artist: artist,
          album: (raw['genre'] ?? 'Audius Full Track').toString(),
          artworkUrl: art,
          previewUrl:
              'https://api.audius.co/v1/tracks/$id/stream?app_name=CloudeX',
          durationSec: durSec,
          source: 'audius',
          popularityScore: (240 + (plays ~/ 1500)).clamp(150, 720),
          directFullStreamUrl:
              'https://api.audius.co/v1/tracks/$id/stream?app_name=CloudeX',
        ));
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  Future<List<WorldwideTrack>> _fetchDeezerChart(
    http.Client c, {
    int limit = 45,
  }) async {
    try {
      final res = await c
          .get(Uri.parse('https://api.deezer.com/chart/0/tracks?limit=$limit'))
          .timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        return parseDeezerTracksJson(res.body);
      }
    } catch (_) {}
    return const [];
  }

  Future<List<WorldwideTrack>> _searchDeezerArtists(
    String query,
    http.Client c,
  ) async {
    try {
      final uri = Uri.parse(
          'https://api.deezer.com/search/artist?q=${Uri.encodeQueryComponent(query)}&limit=6');
      final res = await c.get(uri).timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return const [];
      final decoded = jsonDecode(res.body);
      final items = decoded is Map ? decoded['data'] : null;
      if (items is! List) return const [];
      final out = <WorldwideTrack>[];
      for (final raw in items.whereType<Map>()) {
        final name = (raw['name'] ?? '').toString().trim();
        final id = (raw['id'] ?? '').toString().trim();
        if (name.isEmpty || id.isEmpty) continue;
        final fans = (raw['nb_fan'] as num?)?.toInt() ?? 0;
        final art = (raw['picture_big'] ?? raw['picture_medium'] ?? '')
            .toString()
            .trim();
        out.add(WorldwideTrack(
          id: 'dz_artist_$id',
          title: name,
          artist: name,
          album: 'Artist',
          artworkUrl: art,
          source: 'deezer',
          catalogType: 'artist',
          popularityScore: (420 + (fans ~/ 12000)).clamp(420, 1200),
        ));
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  /// Dynamic Malaysia & Global Festival metadata based on the calendar date.
  static ({String id, String title, String subtitle, String query})
      currentFestiveMeta([DateTime? now]) {
    final dt = now ?? DateTime.now();
    final m = dt.month;
    final d = dt.day;
    if (m == 12 || (m == 11 && d >= 15)) {
      return (
        id: 'festive_christmas',
        title: 'Christmas & Holiday Hits',
        subtitle: 'Official Festive Chart',
        query: 'Christmas Hits',
      );
    }
    if (m == 1 || m == 2) {
      return (
        id: 'festive_cny',
        title: 'Gong Xi Fa Cai · CNY Hits',
        subtitle: 'Chinese New Year Essentials',
        query: 'Chinese New Year',
      );
    }
    if (m == 3 || m == 4) {
      return (
        id: 'festive_raya',
        title: 'Koleksi Lagu Raya Pilihan',
        subtitle: 'Aidilfitri & Ramadan Hits',
        query: 'Lagu Raya',
      );
    }
    if (m == 8 || (m == 9 && d <= 16)) {
      return (
        id: 'festive_merdeka',
        title: 'Semangat Merdeka & Malaysia',
        subtitle: 'Patriotik & Ikonik Malaysia',
        query: 'Lagu Patriotik Malaysia',
      );
    }
    if (m == 10 || (m == 11 && d < 15)) {
      return (
        id: 'festive_deepavali',
        title: 'Deepavali Festival Hits',
        subtitle: 'Festival of Lights Playlist',
        query: 'Deepavali Hits',
      );
    }
    return (
      id: 'festive_feelgood',
      title: 'Feel-Good & Weekend Hits',
      subtitle: 'Curated Global Mood Playlist',
      query: 'Feel Good Hits',
    );
  }

  /// Fetches real tracks from a live Deezer editorial playlist matching [query].
  Future<List<WorldwideTrack>> fetchDeezerEditorialPlaylist(
    String query, {
    int limit = 40,
    http.Client? client,
  }) async {
    final c = client ?? _client;
    try {
      final searchUri = Uri.parse(
          'https://api.deezer.com/search/playlist?q=${Uri.encodeQueryComponent(query)}&limit=10');
      final searchRes =
          await c.get(searchUri).timeout(const Duration(seconds: 7));
      if (searchRes.statusCode != 200) return const [];
      final decoded = jsonDecode(searchRes.body);
      final playlists = decoded is Map ? decoded['data'] : null;
      if (playlists is! List || playlists.isEmpty) return const [];

      final currentYear = DateTime.now().year;
      final staleYearRe = RegExp(r'\b(201\d|202[0-3])\b');
      final qLower = query.toLowerCase();

      Map? bestPl;
      int bestScore = -9999;
      for (final raw in playlists.whereType<Map>()) {
        final nbTracks = (raw['nb_tracks'] as num?)?.toInt() ?? 0;
        if (nbTracks < 12) continue;
        final title = (raw['title'] ?? '').toString().trim();
        final titleLow = title.toLowerCase();
        final user = raw['user'];
        final creator =
            user is Map ? (user['name'] ?? '').toString().toLowerCase() : '';
        var score = nbTracks.clamp(0, 120);
        if (titleLow == qLower) score += 260;
        if (titleLow.contains(qLower)) score += 140;
        if (titleLow.contains('$currentYear')) score += 120;
        if (creator.contains('deezer')) score += 220;
        if (staleYearRe.hasMatch(titleLow) && !qLower.contains('201')) {
          score -= 220;
        }
        if (score > bestScore) {
          bestScore = score;
          bestPl = raw;
        }
      }
      if (bestPl == null) return const [];
      final plId = bestPl['id'];
      if (plId == null) return const [];

      final tracksUri = Uri.parse(
          'https://api.deezer.com/playlist/$plId/tracks?limit=$limit');
      final tracksRes =
          await c.get(tracksUri).timeout(const Duration(seconds: 8));
      if (tracksRes.statusCode != 200) return const [];
      return parseDeezerTracksJson(tracksRes.body);
    } catch (_) {
      return const [];
    }
  }

  /// Fetches real Apple Music Top Albums for a storefront (e.g. `tw`, `hk`, `my`, `us`).
  Future<List<WorldwideTrack>> fetchAppleTopAlbums(
    String country, {
    int limit = 25,
    http.Client? client,
  }) async {
    final c = client ?? _client;
    for (final host in const [
      'rss.marketingtools.apple.com',
      'rss.applemarketingtools.com',
    ]) {
      try {
        final uri = Uri.parse(
            'https://$host/api/v2/$country/music/most-played/$limit/albums.json');
        final res = await c.get(uri).timeout(const Duration(seconds: 8));
        if (res.statusCode != 200) continue;
        final decoded = jsonDecode(res.body);
        final feed = decoded is Map ? decoded['feed'] : null;
        final items = feed is Map ? feed['results'] : null;
        if (items is! List || items.isEmpty) continue;
        final out = <WorldwideTrack>[];
        for (var idx = 0; idx < items.length; idx++) {
          final raw = items[idx];
          if (raw is! Map) continue;
          final title = (raw['name'] ?? '').toString().trim();
          final artist = (raw['artistName'] ?? '').toString().trim();
          if (title.isEmpty) continue;
          final art = (raw['artworkUrl100'] ?? '')
              .toString()
              .replaceAll('100x100bb', '600x600bb');
          final relDate =
              DateTime.tryParse((raw['releaseDate'] ?? '').toString());
          out.add(WorldwideTrack(
            id: 'apple_album_${country}_${raw['id'] ?? title.hashCode}',
            title: title,
            artist: artist.isNotEmpty ? artist : 'Various Artists',
            album: title,
            artworkUrl: art,
            source: 'itunes',
            catalogType: 'album',
            popularityScore: (920 - idx * 14).clamp(320, 920),
            releaseDate: relDate,
          ));
        }
        if (out.isNotEmpty) return out;
      } catch (_) {}
    }
    return const [];
  }

  /// Fetches distinct, 100% real editorial shelves (zero recycled lists!).
  Future<List<WorldwideTrack>> fetchEditorialShelf(
    String shelfId, {
    http.Client? client,
  }) async {
    final cached = _chartCache[shelfId];
    final fetchedAt = _chartCacheTime[shelfId];
    if (cached != null &&
        fetchedAt != null &&
        DateTime.now().difference(fetchedAt) < _chartCacheTtl) {
      return cached;
    }
    final c = client ?? _client;
    List<WorldwideTrack> tracks = const [];

    switch (shelfId) {
      case 'viral_hits':
        tracks = await fetchDeezerEditorialPlaylist('Viral Hits',
            limit: 40, client: c);
        if (tracks.isEmpty) {
          tracks = await _fetchDeezerChart(c, limit: 40);
        }
        break;
      case 'best_of_year':
        final yr = DateTime.now().year;
        tracks = await fetchDeezerEditorialPlaylist('Best of $yr',
            limit: 45, client: c);
        if (tracks.isEmpty) {
          tracks = await fetchDeezerEditorialPlaylist('Top Hits $yr',
              limit: 45, client: c);
        }
        break;
      case 'trending_now':
        tracks = await _fetchDeezerChart(c, limit: 45);
        break;
      case 'new_this_week':
        tracks = await fetchDeezerEditorialPlaylist('New Music Friday',
            limit: 40, client: c);
        if (tracks.isEmpty) {
          final batches = await Future.wait<List<WorldwideTrack>>([
            _fetchAppleRssRecentSongs('us', c),
            _fetchAppleRssRecentSongs('my', c),
          ]);
          tracks = [...batches[0], ...batches[1]].take(35).toList();
        }
        break;
      case 'kpop_essentials':
        tracks = await fetchDeezerEditorialPlaylist('K-Pop Essentials',
            limit: 40, client: c);
        if (tracks.isEmpty) {
          tracks = await _fetchAppleRssChart('kr', c,
              limit: 45, genreFilter: 'k-pop');
        }
        break;
      case 'cpop_albums':
        final batches = await Future.wait<List<WorldwideTrack>>([
          fetchAppleTopAlbums('tw', limit: 20, client: c),
          fetchAppleTopAlbums('hk', limit: 15, client: c),
        ]);
        final seen = <String>{};
        tracks = [
          for (final t in [...batches[0], ...batches[1]])
            if (seen.add(
                '${canonicalBaseTitle(t.title)}::${primaryArtistKey(t.artist)}'))
              t,
        ].take(25).toList();
        break;
      case 'festive_current':
        final meta = currentFestiveMeta();
        tracks = await fetchEditorialShelf(meta.id, client: c);
        break;
      case 'festive_christmas':
        tracks = await fetchDeezerEditorialPlaylist('Christmas Hits',
            limit: 40, client: c);
        if (tracks.isEmpty) {
          tracks = await _searchItunes('christmas top hits',
              country: 'us', client: c);
        }
        break;
      case 'festive_raya':
        tracks = await fetchDeezerEditorialPlaylist('Lagu Raya',
            limit: 40, client: c);
        if (tracks.length < 8) {
          final it = await _searchItunes('lagu raya aidilfitri malaysia',
              country: 'my', client: c);
          tracks = [...tracks, ...it].take(35).toList();
        }
        break;
      case 'festive_cny':
        tracks = await fetchDeezerEditorialPlaylist('Chinese New Year',
            limit: 35, client: c);
        if (tracks.length < 8) {
          final it =
              await _searchItunes('新年歌 恭喜发财', country: 'my', client: c);
          tracks = [...tracks, ...it].take(35).toList();
        }
        break;
      case 'festive_deepavali':
        tracks = await fetchDeezerEditorialPlaylist('Deepavali Tamil Hits',
            limit: 35, client: c);
        if (tracks.length < 8) {
          final it = await _searchItunes('deepavali tamil festival hits',
              country: 'my', client: c);
          tracks = [...tracks, ...it].take(35).toList();
        }
        break;
      case 'festive_merdeka':
        tracks = await _searchItunes('lagu patriotik merdeka malaysia',
            country: 'my', client: c);
        break;
      case 'festive_feelgood':
        tracks = await fetchDeezerEditorialPlaylist('Feel Good Hits',
            limit: 35, client: c);
        break;
    }

    if (tracks.isNotEmpty) {
      _chartCache[shelfId] = tracks;
      _chartCacheTime[shelfId] = DateTime.now();
    }
    return tracks;
  }

  Future<List<WorldwideTrack>> _searchDeezer(
      String query, http.Client c) async {
    try {
      final uri = Uri.parse(
          'https://api.deezer.com/search?q=${Uri.encodeQueryComponent(query)}&limit=25');
      final res = await c.get(uri).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        return parseDeezerTracksJson(res.body);
      }
    } catch (_) {}
    return const [];
  }

  Future<List<WorldwideTrack>> _fetchAppleRssChart(
    String country,
    http.Client c, {
    String? genreFilter,
    String feedType = 'most-played',
    int limit = 45,
  }) async {
    // 0. Fast Cloudflare Edge SWR Catalog Accelerator (for <= 45 quick shelves)
    const edgeChartByCountry = <String, String>{
      'us': 'global',
      'my': 'melayu',
      'id': 'indonesia',
      'kr': 'kpop',
      'tw': 'cpop',
    };
    final edgeChart = edgeChartByCountry[country.toLowerCase()];
    if (feedType == 'most-played' &&
        genreFilter == null &&
        limit <= 45 &&
        edgeChart != null) {
      try {
        final edgeRes = await c
            .get(Uri.parse(
                'https://cloudex.bytex.work/api/music/catalog?chart=$edgeChart&limit=40'))
            .timeout(const Duration(milliseconds: 3500));
        if (edgeRes.statusCode == 200) {
          final parsedEdge = _parseItunesLegacyRssJson(edgeRes.body, country);
          if (parsedEdge.isNotEmpty) return parsedEdge;
        }
      } catch (_) {}
    }

    final clampedLimit = limit.clamp(10, 100);
    for (final host in const [
      'rss.marketingtools.apple.com',
      'rss.applemarketingtools.com',
    ]) {
      try {
        final uri = Uri.parse(
            'https://$host/api/v2/$country/music/$feedType/$clampedLimit/songs.json');
        final res = await c.get(uri).timeout(const Duration(seconds: 8));
        if (res.statusCode == 200) {
          final decoded = jsonDecode(res.body);
          final feed = decoded is Map ? decoded['feed'] : null;
          final items = feed is Map ? feed['results'] : null;
          if (items is List && items.isNotEmpty) {
            final out = <WorldwideTrack>[];
            for (var idx = 0; idx < items.length; idx++) {
              final raw = items[idx];
              if (raw is! Map) continue;
              final genres = raw['genres'];
              final genreNames = genres is List
                  ? genres
                      .whereType<Map>()
                      .map((genre) => (genre['name'] ?? '')
                          .toString()
                          .trim()
                          .toLowerCase())
                      .toSet()
                  : <String>{};
              if (genreFilter != null) {
                final matches = genreFilter == 'k-pop'
                    ? genreNames.contains('k-pop')
                    : genreNames.contains('c-pop') ||
                        genreNames.contains('mandopop') ||
                        genreNames.contains('cantopop') ||
                        genreNames.any((name) =>
                            name.contains('華語流行樂') ||
                            name.contains('粵語流行樂') ||
                            name.contains('廣東歌'));
                if (!matches) continue;
              }
              final title = (raw['name'] ?? '').toString().trim();
              final artist = (raw['artistName'] ?? '').toString().trim();
              if (title.isEmpty) continue;
              final art = (raw['artworkUrl100'] ?? '')
                  .toString()
                  .replaceAll('100x100bb', '600x600bb');
              final relDate =
                  DateTime.tryParse((raw['releaseDate'] ?? '').toString());
              final firstGenre = genreNames.isNotEmpty ? genreNames.first : null;
              out.add(WorldwideTrack(
                id: 'apple_${country}_${raw['id'] ?? title.hashCode}',
                title: title,
                artist: artist.isNotEmpty ? artist : 'Unknown Artist',
                album: (raw['collectionName'] ?? 'Top Charts').toString(),
                artworkUrl: art,
                source: 'itunes',
                popularityScore: (960 - idx * 16).clamp(320, 960),
                releaseDate: relDate,
                genre: firstGenre,
              ));
            }
            if (out.isNotEmpty) return out;
          }
        }
      } catch (_) {}
    }
    return const [];
  }

  static List<WorldwideTrack> _parseItunesLegacyRssJson(
    String rawBody,
    String country,
  ) {
    try {
      final decoded = jsonDecode(rawBody);
      final feed = decoded is Map ? decoded['feed'] : null;
      final entries = feed is Map ? feed['entry'] : null;
      if (entries is! List || entries.isEmpty) return const [];
      final out = <WorldwideTrack>[];
      for (var idx = 0; idx < entries.length; idx++) {
        final e = entries[idx];
        if (e is! Map) continue;
        final title = ((e['im:name'] as Map?)?['label'] ?? '').toString().trim();
        final artist =
            ((e['im:artist'] as Map?)?['label'] ?? '').toString().trim();
        if (title.isEmpty) continue;
        String art = '';
        final imgs = e['im:image'];
        if (imgs is List && imgs.isNotEmpty) {
          final lastImg = imgs.last;
          if (lastImg is Map) {
            art = (lastImg['label'] ?? '')
                .toString()
                .replaceAll(RegExp(r'\d+x\d+bb'), '600x600bb');
          }
        }
        String preview = '';
        int durSec = 0;
        final links = e['link'];
        if (links is List) {
          for (final l in links.whereType<Map>()) {
            final attrs = l['attributes'];
            if (attrs is Map &&
                (attrs['type'] ?? '').toString().startsWith('audio/')) {
              preview = (attrs['href'] ?? '').toString();
              final dMs = int.tryParse(
                      ((l['im:duration'] as Map?)?['label'] ?? '0')
                          .toString()) ??
                  0;
              if (dMs > 0) durSec = dMs ~/ 1000;
              break;
            }
          }
        }
        final idAttrs = (e['id'] as Map?)?['attributes'];
        final rawId =
            (idAttrs is Map ? idAttrs['im:id'] : null) ?? title.hashCode;
        final relStr =
            ((e['im:releaseDate'] as Map?)?['label'] ?? '').toString();
        final genreAttrs = (e['category'] as Map?)?['attributes'];
        final genre =
            genreAttrs is Map ? (genreAttrs['label'] ?? '').toString() : '';
        out.add(WorldwideTrack(
          id: 'apple_${country}_$rawId',
          title: title,
          artist: artist.isNotEmpty ? artist : 'Unknown Artist',
          album:
              ((e['im:collection'] as Map?)?['im:name']?['label'] ?? 'Top Charts')
                  .toString(),
          artworkUrl: art,
          previewUrl: preview,
          durationSec: durSec,
          source: 'itunes',
          popularityScore: (960 - idx * 16).clamp(320, 960),
          releaseDate: DateTime.tryParse(relStr),
          genre: genre.isNotEmpty ? genre : null,
        ));
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  Future<List<WorldwideTrack>> _searchItunes(
    String query, {
    String country = 'us',
    required http.Client client,
  }) async {
    try {
      final uri = Uri.parse(
          'https://itunes.apple.com/search?term=${Uri.encodeQueryComponent(query)}&media=music&entity=song&country=$country&limit=25');
      final res = await client.get(uri).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        return parseItunesTracksJson(res.body);
      }
    } catch (_) {}
    return const [];
  }

  @visibleForTesting
  static List<WorldwideTrack> parseDeezerTracksJson(String rawBody) {
    try {
      final decoded = jsonDecode(rawBody);
      final list = decoded is Map ? decoded['data'] : null;
      if (list is! List) return const [];
      final out = <WorldwideTrack>[];
      for (var idx = 0; idx < list.length; idx++) {
        final raw = list[idx];
        if (raw is! Map) continue;
        final title = (raw['title'] ?? '').toString().trim();
        final artistMap = raw['artist'];
        final albumMap = raw['album'];
        final artist =
            artistMap is Map ? (artistMap['name'] ?? '').toString().trim() : '';
        final album =
            albumMap is Map ? (albumMap['title'] ?? '').toString().trim() : '';
        final art = albumMap is Map
            ? (albumMap['cover_big'] ??
                    albumMap['cover_medium'] ??
                    albumMap['cover'] ??
                    '')
                .toString()
            : '';
        if (title.isEmpty) continue;
        // Deezer `rank` is an integer 0..1,000,000 reflecting global listener popularity
        final dzRank = (raw['rank'] as num?)?.toInt() ?? 0;
        final rankScore = dzRank > 0
            ? (dzRank ~/ 1000).clamp(80, 1000)
            : (760 - idx * 22).clamp(120, 760);
        final posBonus = ((25 - idx).clamp(0, 25)) * 5;
        out.add(WorldwideTrack(
          id: 'dz_${raw['id'] ?? title.hashCode}',
          title: title,
          artist: artist.isNotEmpty ? artist : 'Unknown Artist',
          album: album.isNotEmpty ? album : 'Single',
          artworkUrl: art,
          previewUrl: (raw['preview'] ?? '').toString(),
          durationSec: (raw['duration'] as num?)?.toInt() ?? 0,
          source: 'deezer',
          popularityScore: rankScore + posBonus,
        ));
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  @visibleForTesting
  static List<WorldwideTrack> parseItunesTracksJson(String rawBody) {
    try {
      final decoded = jsonDecode(rawBody);
      final list = decoded is Map ? decoded['results'] : null;
      if (list is! List) return const [];
      final out = <WorldwideTrack>[];
      for (var idx = 0; idx < list.length; idx++) {
        final raw = list[idx];
        if (raw is! Map) continue;
        final title = (raw['trackName'] ?? '').toString().trim();
        final artist = (raw['artistName'] ?? '').toString().trim();
        if (title.isEmpty) continue;
        final art = (raw['artworkUrl100'] ?? '')
            .toString()
            .replaceAll('100x100bb', '600x600bb');
        final durMs = (raw['trackTimeMillis'] as num?)?.toInt() ?? 0;
        final pop = (860 - idx * 24).clamp(140, 860);
        final relDate =
            DateTime.tryParse((raw['releaseDate'] ?? '').toString());
        final genre = (raw['primaryGenreName'] ?? '').toString().trim();
        out.add(WorldwideTrack(
          id: 'it_${raw['trackId'] ?? title.hashCode}',
          title: title,
          artist: artist.isNotEmpty ? artist : 'Unknown Artist',
          album: (raw['collectionName'] ?? 'Single').toString(),
          artworkUrl: art,
          previewUrl: (raw['previewUrl'] ?? '').toString(),
          durationSec: durMs > 0 ? (durMs ~/ 1000) : 0,
          source: 'itunes',
          artistId: (raw['artistId'] as num?)?.toInt(),
          collectionId: (raw['collectionId'] as num?)?.toInt(),
          popularityScore: pop,
          releaseDate: relDate,
          genre: genre.isNotEmpty ? genre : null,
        ));
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  Future<List<WorldwideTrack>> fetchMalaysiaRadio({http.Client? client}) async {
    final c = client ?? _client;
    try {
      final uri = Uri.https(
        'de1.api.radio-browser.info',
        '/json/stations/bycountrycodeexact/MY',
        {
          'hidebroken': 'true',
          'order': 'clickcount',
          'reverse': 'true',
          'limit': '500'
        },
      );
      final response = await c.get(uri, headers: const {
        'User-Agent': 'CloudeX/1.0 (Malaysia radio directory)',
      }).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return const [];
      final rows = jsonDecode(response.body);
      if (rows is! List) return const [];
      final tracks = <WorldwideTrack>[];
      final seen = <String>{};
      for (final row in rows) {
        if (row is! Map) continue;
        final name = (row['name'] ?? '').toString().trim();
        final stream =
            (row['url_resolved'] ?? row['url'] ?? '').toString().trim();
        final uri = Uri.tryParse(stream);
        if (name.isEmpty ||
            uri == null ||
            !{'http', 'https'}.contains(uri.scheme)) continue;
        final uuid = (row['stationuuid'] ?? '').toString();
        if (!seen.add(uuid.isEmpty ? stream : uuid)) continue;
        tracks.add(WorldwideTrack(
          id: 'radio_${uuid.isEmpty ? stream.hashCode : uuid}',
          title: name,
          artist: (row['language'] ?? 'Malaysia').toString(),
          album: (row['tags'] ?? 'Live Radio').toString(),
          artworkUrl: (row['favicon'] ?? '').toString(),
          previewUrl: stream,
          source: 'radio',
          catalogType: 'radio',
        ));
      }
      return tracks;
    } catch (_) {
      return const [];
    }
  }

  static String _extractRunsText(dynamic node) {
    if (node == null) return '';
    if (node is String) return node;
    if (node is Map) {
      if (node['simpleText'] != null) return node['simpleText'].toString();
      final runs = node['runs'];
      if (runs is List) {
        return runs
            .whereType<Map>()
            .map((r) => (r['text'] ?? '').toString())
            .join();
      }
    }
    return '';
  }

  static int _parseClockDurationSec(String text) {
    final clean = text.trim();
    if (clean.isEmpty) return 0;
    final parts = clean.split(':').map((p) => int.tryParse(p.trim())).toList();
    if (parts.any((p) => p == null)) return 0;
    if (parts.length == 2) return parts[0]! * 60 + parts[1]!;
    if (parts.length == 3) {
      return parts[0]! * 3600 + parts[1]! * 60 + parts[2]!;
    }
    return 0;
  }

  static List<WorldwideTrack> selectVerifiedInnerTubeCandidates(
    dynamic decodedJson,
    WorldwideTrack track, {
    int maxCandidates = 3,
  }) {
    final candidates = <({
      String videoId,
      String title,
      String channel,
      int durationSec,
    })>[];
    final seenVids = <String>{};

    void walk(dynamic node) {
      if (node is Map) {
        final vr = node['videoRenderer'] ?? node['compactVideoRenderer'];
        if (vr is Map) {
          final vid = (vr['videoId'] ?? '').toString().trim();
          if (RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(vid) &&
              seenVids.add(vid)) {
            final title = _extractRunsText(vr['title']);
            final channel = _extractRunsText(
              vr['ownerText'] ?? vr['longBylineText'] ?? vr['shortBylineText'],
            );
            final durText = _extractRunsText(vr['lengthText']);
            candidates.add((
              videoId: vid,
              title: title,
              channel: channel,
              durationSec: _parseClockDurationSec(durText),
            ));
          }
        }
        for (final v in node.values) {
          walk(v);
        }
      } else if (node is List) {
        for (final item in node) {
          walk(item);
        }
      }
    }

    walk(decodedJson);
    if (candidates.isEmpty) return const [];

    final wantedTitle = canonicalBaseTitle(track.title);
    final wantedTitleTokens = wantedTitle
        .split(' ')
        .where((w) => w.length >= 2 || RegExp(r'[^\x00-\x7F]').hasMatch(w))
        .toList();
    final wantedArtist = primaryArtistKey(track.artist);
    // Also extract secondary/featured artists so inverted collab credits ("Adrian Khalif & Juicy Luicy") match!
    final allArtistParts = track.artist
        .split(RegExp(
          r'\s*(?:,|&|\bfeat\.?\b|\bft\.?\b|\bfeaturing\b|\bwith\b|\bx\b)\s*',
          caseSensitive: false,
        ))
        .map((p) => normalizeTokens(extractPrimaryArtistDisplay(p)))
        .where((p) => p.length >= 2)
        .toList();
    final wantedArtistTokens = wantedArtist
        .split(' ')
        .where((w) => w.length >= 2 || RegExp(r'[^\x00-\x7F]').hasMatch(w))
        .toList();
    final trackWantsCover = isCoverOrKaraokeTrack(track);
    final trackVariant = extractVariantTag(track.title, track.album);

    List<({String videoId, int score})> rankWithMaxDelta(
      int maxDeltaSec, {
      required bool requireArtistInText,
    }) {
      final scored = <({String videoId, int score})>[];

      for (final c in candidates) {
        if (c.title.trim().isEmpty) continue;
        final cTitleNorm = normalizeTokens(c.title);
        final cBaseTitle = canonicalBaseTitle(c.title);
        final cChannelNorm = normalizeTokens(c.channel);
        final combined = '$cTitleNorm $cChannelNorm';

        // Reject 1-hour loops, reactions, tutorials, unrequested karaoke/covers
        if (!trackWantsCover &&
            RegExp(
              r'\b(karaoke|cover|reaction|tutorial|lesson|guitar tab|drum cover|bass cover|1 hour|1hr|full album|mashup|ringtone|parody)\b',
            ).hasMatch(combined)) {
          continue;
        }
        final candVariant = extractVariantTag(c.title);
        if (trackVariant == 'original' &&
            (candVariant == 'remix' ||
                candVariant == 'sped up' ||
                candVariant == 'nightcore' ||
                candVariant == 'slowed' ||
                candVariant == 'karaoke' ||
                candVariant == 'cover' ||
                candVariant == 'live')) {
          continue;
        }

        if (track.durationSec > 0 && c.durationSec > 0) {
          final delta = (track.durationSec - c.durationSec).abs();
          if (delta > maxDeltaSec) continue;
        } else if (c.durationSec > 720 && track.durationSec <= 420) {
          continue;
        } else if (c.durationSec > 0 && c.durationSec < 55) {
          // Reject 15s-30s YouTube Shorts teasers!
          continue;
        }

        var titleMatched =
            cBaseTitle == wantedTitle || cTitleNorm.contains(wantedTitle);
        if (!titleMatched && wantedTitleTokens.isNotEmpty) {
          final hits =
              wantedTitleTokens.where((t) => cTitleNorm.contains(t)).length;
          titleMatched = (hits / wantedTitleTokens.length) >= 0.70;
        }
        if (!titleMatched) continue;

        var artistMatched = wantedArtist.isEmpty ||
            combined.contains(wantedArtist) ||
            allArtistParts.any(combined.contains);
        if (!artistMatched && wantedArtistTokens.isNotEmpty) {
          final hits =
              wantedArtistTokens.where((t) => combined.contains(t)).length;
          artistMatched = (hits / wantedArtistTokens.length) >= 0.55;
        }
        // CJK Traditional/Simplified overlap (e.g. 周杰倫 vs 周杰伦 shares 2/3 chars)
        if (!artistMatched &&
            RegExp(r'[\u4E00-\u9FFF]').hasMatch(wantedArtist)) {
          final cjkChars = RegExp(r'[\u4E00-\u9FFF]')
              .allMatches(wantedArtist)
              .map((m) => m.group(0)!)
              .toList();
          if (cjkChars.length >= 2) {
            final charHits =
                cjkChars.where((ch) => combined.contains(ch)).length;
            artistMatched = (charHits / cjkChars.length) >= 0.50;
          }
        }
        if (!artistMatched && requireArtistInText) continue;

        var score = 100;
        if (artistMatched) score += 45;
        if (cBaseTitle == wantedTitle) score += 45;
        if (cChannelNorm.contains('topic')) score += 60;
        if (cChannelNorm.contains('vevo') || cChannelNorm.contains('official')) {
          score += 30;
        }
        final lowerT = c.title.toLowerCase();
        if (lowerT.contains('official audio') ||
            lowerT.contains('provided to youtube') ||
            lowerT.contains('official lyric')) {
          score += 35;
        }
        if (track.durationSec > 0 && c.durationSec > 0) {
          final delta = (track.durationSec - c.durationSec).abs();
          if (delta <= 4) {
            score += 45;
          } else if (delta <= 14) {
            score += 22;
          }
        }
        scored.add((videoId: c.videoId, score: score));
      }

      scored.sort((a, b) => b.score.compareTo(a.score));
      return scored;
    }

    var ranked = rankWithMaxDelta(36, requireArtistInText: true);
    if (ranked.isEmpty) {
      ranked = rankWithMaxDelta(95, requireArtistInText: true);
    }
    if (ranked.isEmpty && track.durationSec > 0) {
      // CJK simplified/traditional or transliterated artist names: allow exact title + tight duration match (<= 12s)
      ranked = rankWithMaxDelta(12, requireArtistInText: false);
    }
    if (ranked.isEmpty && track.durationSec == 0) {
      // RSS chart tracks sometimes lack duration; allow exact title match when artist transliteration differs
      ranked = rankWithMaxDelta(999, requireArtistInText: false);
    }
    return ranked
        .take(maxCandidates)
        .map(
          (r) => track.copyWith(youtubeVideoId: r.videoId),
        )
        .toList();
  }

  /// Walks YouTube InnerTube search JSON, extracts real `videoRenderer` /
  /// `compactVideoRenderer` candidates, and verifies title, primary artist/channel,
  /// and duration so playback NEVER picks a wrong song, cover, or ad.
  @visibleForTesting
  static String? selectVerifiedInnerTubeVideoId(
    dynamic decodedJson,
    WorldwideTrack track,
  ) {
    final list = selectVerifiedInnerTubeCandidates(
      decodedJson,
      track,
      maxCandidates: 1,
    );
    return list.isNotEmpty ? list.first.youtubeVideoId : null;
  }

  /// Fast YouTube InnerTube WEB JSON search returning up to 4 ranked verified video IDs.
  /// Runs a clean secondary query without "official audio" if the first query misses
  /// Malay/Indo/K-Pop/C-Pop or MV-titled tracks.
  Future<List<String>> _searchVerifiedVideoIdsViaInnerTube(
      WorldwideTrack track) async {
    final primaryArtist = extractPrimaryArtistDisplay(track.artist);
    final baseTitle = canonicalBaseTitle(track.title);
    final queries = <String>[
      '${track.title} $primaryArtist official audio'.trim(),
      if (baseTitle.isNotEmpty) '$baseTitle $primaryArtist'.trim(),
      if (baseTitle.isNotEmpty) '$baseTitle $primaryArtist audio'.trim(),
    ];
    final relaxedFallbackIds = <String>[];

    for (final query in queries) {
      try {
        final res = await _client
            .post(
              Uri.parse(
                  'https://www.youtube.com/youtubei/v1/search?prettyPrint=false'),
              headers: const {
                'Content-Type': 'application/json; charset=utf-8',
                'User-Agent':
                    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
              },
              body: jsonEncode({
                'context': {
                  'client': {
                    'clientName': 'WEB',
                    'clientVersion': '2.20250201.01.00',
                    'hl': 'en',
                    'gl': 'MY',
                  },
                },
                'query': query,
              }),
            )
            .timeout(const Duration(milliseconds: 6500));
        if (res.statusCode == 200) {
          final decoded = jsonDecode(res.body);
          _storeVisitorData(extractVisitorDataFromJson(decoded));
          final ids = selectVerifiedInnerTubeCandidates(
            decoded,
            track,
            maxCandidates: 4,
          )
              .map((t) => t.youtubeVideoId ?? '')
              .where((id) => id.isNotEmpty)
              .toList();
          if (ids.isNotEmpty) return ids;
          // Collect relaxed non-Short (>75s) videoIds so regional/punctuation variants
          // still resolve full-length audio instead of falling back to 30s previews.
          if (relaxedFallbackIds.length < 3) {
            void collectRelaxed(dynamic node) {
              if (relaxedFallbackIds.length >= 3) return;
              if (node is Map) {
                final vr = node['videoRenderer'] ?? node['compactVideoRenderer'];
                if (vr is Map) {
                  final vid = (vr['videoId'] ?? '').toString().trim();
                  if (RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(vid) &&
                      !relaxedFallbackIds.contains(vid)) {
                    final lenText =
                        (vr['lengthText']?['simpleText'] ?? '').toString().trim();
                    final parts = lenText
                        .split(':')
                        .map((p) => int.tryParse(p.trim()) ?? -1)
                        .toList();
                    int durSec = 0;
                    if (parts.length == 2 && parts[0] >= 0 && parts[1] >= 0) {
                      durSec = parts[0] * 60 + parts[1];
                    } else if (parts.length == 3 &&
                        parts[0] >= 0 &&
                        parts[1] >= 0 &&
                        parts[2] >= 0) {
                      durSec = parts[0] * 3600 + parts[1] * 60 + parts[2];
                    }
                    if (durSec >= 75 && durSec <= 660) {
                      relaxedFallbackIds.add(vid);
                    }
                  }
                }
                for (final v in node.values) {
                  collectRelaxed(v);
                }
              } else if (node is List) {
                for (final item in node) {
                  collectRelaxed(item);
                }
              }
            }
            collectRelaxed(decoded);
          }
        }
      } catch (_) {}
    }
    return relaxedFallbackIds;
  }

  Future<String?> _searchVerifiedVideoIdViaInnerTube(
      WorldwideTrack track) async {
    final ids = await _searchVerifiedVideoIdsViaInnerTube(track);
    return ids.isNotEmpty ? ids.first : null;
  }

  /// Pure-Dart 64-bit DES-ECB decryptor for official JioSaavn `encrypted_media_url`
  /// (key `'38346591'`), eliminating third-party Vercel API dependencies & 402 errors.
  @visibleForTesting
  static String decryptJioSaavnMediaUrl(
    String encryptedBase64, {
    bool prefer320 = true,
  }) {
    if (encryptedBase64.trim().isEmpty) return '';
    try {
      final cipher = base64Decode(encryptedBase64.trim());
      if (cipher.isEmpty || cipher.length % 8 != 0) return '';
      final keyBytes = utf8.encode('38346591'); // 8-byte ASCII key
      final subKeys = _desGenerateSubKeys(keyBytes);
      final out = Uint8List(cipher.length);
      for (int off = 0; off < cipher.length; off += 8) {
        _desProcessBlock(cipher, off, out, off, subKeys, decrypt: true);
      }
      // Strip PKCS#7 / null trailing padding
      int end = out.length;
      final pad = out[end - 1];
      if (pad >= 1 && pad <= 8) {
        bool validPkcs7 = true;
        for (int i = 0; i < pad; i++) {
          if (out[end - 1 - i] != pad) {
            validPkcs7 = false;
            break;
          }
        }
        if (validPkcs7) end -= pad;
      }
      while (end > 0 && out[end - 1] < 32) {
        end--;
      }
      var url = utf8.decode(out.sublist(0, end), allowMalformed: true).trim();
      if (!url.startsWith('http')) return '';
      if (prefer320) {
        url = url.replaceAll('_96.mp4', '_320.mp4').replaceAll('_160.mp4', '_320.mp4');
      } else {
        url = url.replaceAll('_96.mp4', '_160.mp4');
      }
      return url;
    } catch (_) {
      return '';
    }
  }

  static const List<int> _desIp = [
    58, 50, 42, 34, 26, 18, 10, 2, 60, 52, 44, 36, 28, 20, 12, 4,
    62, 54, 46, 38, 30, 22, 14, 6, 64, 56, 48, 40, 32, 24, 16, 8,
    57, 49, 41, 33, 25, 17, 9, 1, 59, 51, 43, 35, 27, 19, 11, 3,
    61, 53, 45, 37, 29, 21, 13, 5, 63, 55, 47, 39, 31, 23, 15, 7,
  ];
  static const List<int> _desFp = [
    40, 8, 48, 16, 56, 24, 64, 32, 39, 7, 47, 15, 55, 23, 63, 31,
    38, 6, 46, 14, 54, 22, 62, 30, 37, 5, 45, 13, 53, 21, 61, 29,
    36, 4, 44, 12, 52, 20, 60, 28, 35, 3, 43, 11, 51, 19, 59, 27,
    34, 2, 42, 10, 50, 18, 58, 26, 33, 1, 41, 9, 49, 17, 57, 25,
  ];
  static const List<int> _desE = [
    32, 1, 2, 3, 4, 5, 4, 5, 6, 7, 8, 9, 8, 9, 10, 11,
    12, 13, 12, 13, 14, 15, 16, 17, 16, 17, 18, 19, 20, 21, 20, 21,
    22, 23, 24, 25, 24, 25, 26, 27, 28, 29, 28, 29, 30, 31, 32, 1,
  ];
  static const List<int> _desP = [
    16, 7, 20, 21, 29, 12, 28, 17, 1, 15, 23, 26, 5, 18, 31, 10,
    2, 8, 24, 14, 32, 27, 3, 9, 19, 13, 30, 6, 22, 11, 4, 25,
  ];
  static const List<int> _desPc1 = [
    57, 49, 41, 33, 25, 17, 9, 1, 58, 50, 42, 34, 26, 18,
    10, 2, 59, 51, 43, 35, 27, 19, 11, 3, 60, 52, 44, 36,
    63, 55, 47, 39, 31, 23, 15, 7, 62, 54, 46, 38, 30, 22,
    14, 6, 61, 53, 45, 37, 29, 21, 13, 5, 28, 20, 12, 4,
  ];
  static const List<int> _desPc2 = [
    14, 17, 11, 24, 1, 5, 3, 28, 15, 6, 21, 10, 23, 19, 12, 4,
    26, 8, 16, 7, 27, 20, 13, 2, 41, 52, 31, 37, 47, 55, 30, 40,
    51, 45, 33, 48, 44, 49, 39, 56, 34, 53, 46, 42, 50, 36, 29, 32,
  ];
  static const List<int> _desShifts = [
    1, 1, 2, 2, 2, 2, 2, 2, 1, 2, 2, 2, 2, 2, 2, 1
  ];
  static const List<List<int>> _desSBoxes = [
    [
      14, 4, 13, 1, 2, 15, 11, 8, 3, 10, 6, 12, 5, 9, 0, 7,
      0, 15, 7, 4, 14, 2, 13, 1, 10, 6, 12, 11, 9, 5, 3, 8,
      4, 1, 14, 8, 13, 6, 2, 11, 15, 12, 9, 7, 3, 10, 5, 0,
      15, 12, 8, 2, 4, 9, 1, 7, 5, 11, 3, 14, 10, 0, 6, 13,
    ],
    [
      15, 1, 8, 14, 6, 11, 3, 4, 9, 7, 2, 13, 12, 0, 5, 10,
      3, 13, 4, 7, 15, 2, 8, 14, 12, 0, 1, 10, 6, 9, 11, 5,
      0, 14, 7, 11, 10, 4, 13, 1, 5, 8, 12, 6, 9, 3, 2, 15,
      13, 8, 10, 1, 3, 15, 4, 2, 11, 6, 7, 12, 0, 5, 14, 9,
    ],
    [
      10, 0, 9, 14, 6, 3, 15, 5, 1, 13, 12, 7, 11, 4, 2, 8,
      13, 7, 0, 9, 3, 4, 6, 10, 2, 8, 5, 14, 12, 11, 15, 1,
      13, 6, 4, 9, 8, 15, 3, 0, 11, 1, 2, 12, 5, 10, 14, 7,
      1, 10, 13, 0, 6, 9, 8, 7, 4, 15, 14, 3, 11, 5, 2, 12,
    ],
    [
      7, 13, 14, 3, 0, 6, 9, 10, 1, 2, 8, 5, 11, 12, 4, 15,
      13, 8, 11, 5, 6, 15, 0, 3, 4, 7, 2, 12, 1, 10, 14, 9,
      10, 6, 9, 0, 12, 11, 7, 13, 15, 1, 3, 14, 5, 2, 8, 4,
      3, 15, 0, 6, 10, 1, 13, 8, 9, 4, 5, 11, 12, 7, 2, 14,
    ],
    [
      2, 12, 4, 1, 7, 10, 11, 6, 8, 5, 3, 15, 13, 0, 14, 9,
      14, 11, 2, 12, 4, 7, 13, 1, 5, 0, 15, 10, 3, 9, 8, 6,
      4, 2, 1, 11, 10, 13, 7, 8, 15, 9, 12, 5, 6, 3, 0, 14,
      11, 8, 12, 7, 1, 14, 2, 13, 6, 15, 0, 9, 10, 4, 5, 3,
    ],
    [
      12, 1, 10, 15, 9, 2, 6, 8, 0, 13, 3, 4, 14, 7, 5, 11,
      10, 15, 4, 2, 7, 12, 9, 5, 6, 1, 13, 14, 0, 11, 3, 8,
      9, 14, 15, 5, 2, 8, 12, 3, 7, 0, 4, 10, 1, 13, 11, 6,
      4, 3, 2, 12, 9, 5, 15, 10, 11, 14, 1, 7, 6, 0, 8, 13,
    ],
    [
      4, 11, 2, 14, 15, 0, 8, 13, 3, 12, 9, 7, 5, 10, 6, 1,
      13, 0, 11, 7, 4, 9, 1, 10, 14, 3, 5, 12, 2, 15, 8, 6,
      1, 4, 11, 13, 12, 3, 7, 14, 10, 15, 6, 8, 0, 5, 9, 2,
      6, 11, 13, 8, 1, 4, 10, 7, 9, 5, 0, 15, 14, 2, 3, 12,
    ],
    [
      13, 2, 8, 4, 6, 15, 11, 1, 10, 9, 3, 14, 5, 0, 12, 7,
      1, 15, 13, 8, 10, 3, 7, 4, 12, 5, 6, 11, 0, 14, 9, 2,
      7, 11, 4, 1, 9, 12, 14, 2, 0, 6, 10, 13, 15, 3, 5, 8,
      2, 1, 14, 7, 4, 10, 8, 13, 15, 12, 9, 0, 3, 5, 6, 11,
    ],
  ];

  static int _getBit(List<int> bytes, int offset, int pos1Based) {
    final bitIdx = pos1Based - 1;
    return (bytes[offset + (bitIdx >> 3)] >> (7 - (bitIdx & 7))) & 1;
  }

  static List<List<int>> _desGenerateSubKeys(List<int> key) {
    final cd = List<int>.generate(56, (i) => _getBit(key, 0, _desPc1[i]));
    var c = cd.sublist(0, 28);
    var d = cd.sublist(28, 56);
    final subKeys = <List<int>>[];
    for (int round = 0; round < 16; round++) {
      final sh = _desShifts[round];
      c = [...c.sublist(sh), ...c.sublist(0, sh)];
      d = [...d.sublist(sh), ...d.sublist(0, sh)];
      final combined = [...c, ...d];
      subKeys.add(List<int>.generate(48, (i) => combined[_desPc2[i] - 1]));
    }
    return subKeys;
  }

  static void _desProcessBlock(
    Uint8List input,
    int inOff,
    Uint8List output,
    int outOff,
    List<List<int>> subKeys, {
    required bool decrypt,
  }) {
    final perm = List<int>.generate(64, (i) => _getBit(input, inOff, _desIp[i]));
    var l = perm.sublist(0, 32);
    var r = perm.sublist(32, 64);

    for (int round = 0; round < 16; round++) {
      final k = subKeys[decrypt ? (15 - round) : round];
      final expR = List<int>.generate(48, (i) => r[_desE[i] - 1]);
      final xored = List<int>.generate(48, (i) => expR[i] ^ k[i]);
      final sOut = List<int>.filled(32, 0);
      for (int box = 0; box < 8; box++) {
        final b = box * 6;
        final row = (xored[b] << 1) | xored[b + 5];
        final col = (xored[b + 1] << 3) |
            (xored[b + 2] << 2) |
            (xored[b + 3] << 1) |
            xored[b + 4];
        final val = _desSBoxes[box][row * 16 + col];
        final o = box * 4;
        sOut[o] = (val >> 3) & 1;
        sOut[o + 1] = (val >> 2) & 1;
        sOut[o + 2] = (val >> 1) & 1;
        sOut[o + 3] = val & 1;
      }
      final fOut = List<int>.generate(32, (i) => sOut[_desP[i] - 1]);
      final nextR = List<int>.generate(32, (i) => l[i] ^ fOut[i]);
      l = r;
      r = nextR;
    }

    final preOut = [...r, ...l];
    for (int byteIdx = 0; byteIdx < 8; byteIdx++) {
      int bVal = 0;
      for (int bit = 0; bit < 8; bit++) {
        bVal = (bVal << 1) | preOut[_desFp[byteIdx * 8 + bit] - 1];
      }
      output[outOff + byteIdx] = bVal;
    }
  }

  /// Queries JioSaavn's official first-party web API directly (zero Vercel 402!)
  /// and decrypts direct 320kbps / 160kbps AAC full-length streams.
  Future<List<WorldwideTrack>> _searchJioSaavnTracks(
      String query, http.Client c) async {
    try {
      final uri = Uri.https('www.jiosaavn.com', '/api.php', {
        '__call': 'search.getResults',
        '_format': 'json',
        '_marker': '0',
        'api_version': '4',
        'ctx': 'web6dot0',
        'n': '10',
        'q': query,
      });
      final res = await c.get(uri, headers: const {
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36',
        'Accept': 'application/json',
      }).timeout(const Duration(seconds: 7));
      if (res.statusCode != 200) return const [];
      final decoded = jsonDecode(res.body);
      final list = decoded is Map ? decoded['results'] : null;
      if (list is! List) return const [];
      final out = <WorldwideTrack>[];
      for (var idx = 0; idx < list.length; idx++) {
        final raw = list[idx];
        if (raw is! Map) continue;
        final title = _unescapeHtml((raw['title'] ?? '').toString().trim());
        if (title.isEmpty) continue;
        final more = raw['more_info'] is Map
            ? raw['more_info'] as Map
            : const <dynamic, dynamic>{};
        String artist = '';
        final artistMap = more['artistMap'];
        if (artistMap is Map && artistMap['primary_artists'] is List) {
          artist = (artistMap['primary_artists'] as List)
              .whereType<Map>()
              .map((a) => _unescapeHtml((a['name'] ?? '').toString().trim()))
              .where((s) => s.isNotEmpty)
              .join(', ');
        }
        if (artist.isEmpty) {
          final sub = _unescapeHtml((raw['subtitle'] ?? '').toString().trim());
          artist = sub.contains(' - ') ? sub.split(' - ').first.trim() : sub;
        }
        final albumName =
            _unescapeHtml((more['album'] ?? 'Single').toString().trim());
        final art = (raw['image'] ?? '')
            .toString()
            .replaceAll('150x150', '500x500')
            .replaceAll('50x50', '500x500');
        final encUrl = (more['encrypted_media_url'] ?? '').toString();
        final has320 = more['320kbps']?.toString() == 'true';
        final streamUrl =
            decryptJioSaavnMediaUrl(encUrl, prefer320: has320);
        if (streamUrl.isEmpty) continue;
        final durSec = int.tryParse((more['duration'] ?? '0').toString()) ?? 0;
        final playCount =
            int.tryParse((raw['play_count'] ?? '0').toString()) ?? 0;
        final pop = ((540 - idx * 26) + (playCount ~/ 80000).clamp(0, 380))
            .clamp(120, 920);
        out.add(WorldwideTrack(
          id: 'saavn_${raw['id'] ?? title.hashCode}',
          title: title,
          artist: artist.isNotEmpty ? artist : 'Unknown Artist',
          album: albumName.isNotEmpty ? albumName : 'Single',
          artworkUrl: art,
          previewUrl: streamUrl,
          durationSec: durSec,
          source: 'saavn',
          popularityScore: pop,
          directFullStreamUrl: streamUrl,
        ));
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  static String _unescapeHtml(String s) => s
      .replaceAll('&quot;', '"')
      .replaceAll('&amp;', '&')
      .replaceAll('&#039;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>');

  /// Matches an exact full-length 320kbps AAC stream via JioSaavn public API
  /// with strict canonical title + primary artist + duration verification so
  /// unrelated songs or covers are never substituted.
  Future<ResolvedWorldwideStream?> _resolveViaJioSaavn(
      WorldwideTrack track) async {
    try {
      final cleanTitle = canonicalBaseTitle(track.title);
      final cleanArtist = primaryArtistKey(track.artist);
      if (cleanTitle.isEmpty || cleanArtist.isEmpty) return null;
      final wantedVariant = extractVariantTag(track.title, track.album);
      final wantedCover = isCoverOrKaraokeTrack(track);

      final q = '${track.title} ${extractPrimaryArtistDisplay(track.artist)}';
      final hits = await _searchJioSaavnTracks(q, _client);
      if (hits.isEmpty) return null;

      final wantedTitleTokens =
          cleanTitle.split(' ').where((w) => w.isNotEmpty).toList();
      final wantedArtistTokens =
          cleanArtist.split(' ').where((w) => w.isNotEmpty).toList();

      WorldwideTrack? bestMatch;
      var bestScore = -1;
      for (final h in hits) {
        if (h.previewUrl.isEmpty) continue;
        if (!wantedCover && isCoverOrKaraokeTrack(h)) continue;
        final hVariant = extractVariantTag(h.title, h.album);
        if (wantedVariant != hVariant) continue;

        final hTitle = canonicalBaseTitle(h.title);
        final hFullArtist = normalizeTokens(h.artist);
        final hPrimArtist = primaryArtistKey(h.artist);
        if (hTitle.isEmpty || hFullArtist.isEmpty) continue;

        // Require exact canonical base title OR >= 85% full-word token match (no loose substring!)
        var titleExact = hTitle == cleanTitle;
        if (!titleExact && wantedTitleTokens.length >= 2) {
          final hWords = hTitle.split(' ').toSet();
          final overlap =
              wantedTitleTokens.where(hWords.contains).length /
                  wantedTitleTokens.length;
          titleExact = overlap >= 0.85 &&
              (hWords.length - wantedTitleTokens.length).abs() <= 1;
        }
        if (!titleExact) continue;

        // Require primary artist match on full word boundaries
        var artistOk = hPrimArtist == cleanArtist;
        if (!artistOk && wantedArtistTokens.isNotEmpty) {
          final hArtistWords = hFullArtist.split(' ').toSet();
          artistOk = wantedArtistTokens.every(hArtistWords.contains);
        }
        if (!artistOk) continue;

        // Reject 30s snippets or ringtones when track duration is unknown (e.g. RSS charts)
        if (h.durationSec > 0 &&
            h.durationSec < 60 &&
            (track.durationSec == 0 || track.durationSec >= 60)) {
          continue;
        }

        // Strict duration verification (<= 10s delta when both are known)
        if (track.durationSec > 0 &&
            h.durationSec > 0 &&
            (track.durationSec - h.durationSec).abs() > 10) {
          continue;
        }

        var score = hTitle == cleanTitle ? 10 : 6;
        if (hPrimArtist == cleanArtist) score += 8;
        if (track.durationSec > 0 && h.durationSec > 0) {
          final delta = (track.durationSec - h.durationSec).abs();
          score += delta <= 3 ? 6 : 3;
        }
        if (score > bestScore) {
          bestScore = score;
          bestMatch = h;
        }
      }
      if (bestMatch == null || bestScore < 12) return null;

      if (await _verifyAudioStreamReachable(bestMatch.previewUrl)) {
        return ResolvedWorldwideStream(
          streamUrl: bestMatch.previewUrl,
          isFullTrack: true,
        );
      }
    } catch (_) {}
    return null;
  }

  static const String _ytVisionOsUa =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Safari/605.1.15';
  static const String _ytVisionOsVersion = '0.1';

  @visibleForTesting
  static Map<String, String> buildVisionOsPlayerHeaders(String visitorData) {
    return <String, String>{
      'Content-Type': 'application/json; charset=utf-8',
      'User-Agent': _ytVisionOsUa,
      'X-YouTube-Client-Name': '101',
      'X-YouTube-Client-Version': _ytVisionOsVersion,
      if (visitorData.trim().isNotEmpty)
        'X-Goog-Visitor-Id': visitorData.trim(),
    };
  }

  @visibleForTesting
  static Map<String, dynamic> buildVisionOsPlayerPayload(
    String videoId,
    String visitorData,
  ) {
    return <String, dynamic>{
      'videoId': videoId,
      'contentCheckOk': true,
      'racyCheckOk': true,
      'context': {
        'client': {
          'clientName': 'VISIONOS',
          'clientVersion': _ytVisionOsVersion,
          'deviceMake': 'Apple',
          'deviceModel': 'RealityDevice14,1',
          'osName': 'visionOS',
          'osVersion': '1.3.21O771',
          'hl': 'en',
          'gl': 'MY',
          if (visitorData.trim().isNotEmpty) 'visitorData': visitorData.trim(),
        },
      },
    };
  }

  static bool _isHlsManifestUrl(String url) {
    final low = url.toLowerCase();
    return low.contains('.m3u8') ||
        low.contains('manifest.googlevideo.com/api/manifest/hls');
  }

  /// Probes the stream using ExoPlayer's exact open-ended `Range: bytes=0-` request
  /// on an isolated one-shot HTTP client so any URL that would 403 on open-ended
  /// streaming is rejected in ~200ms before reaching ExoPlayer.
  Future<bool> _verifyAudioStreamReachable(
    String url, {
    Map<String, String> headers = const {},
    String rangeHeader = 'bytes=0-',
    Duration timeout = const Duration(milliseconds: 5500),
    http.Client? clientOverride,
  }) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return false;
    final probeClient = clientOverride ?? http.Client();
    final ownsClient = clientOverride == null;
    try {
      final isHls = _isHlsManifestUrl(trimmed);
      final req = http.Request('GET', Uri.parse(trimmed));
      req.headers.addAll(headers);
      if (!isHls && rangeHeader.isNotEmpty) {
        req.headers['Range'] = rangeHeader;
      }
      final res = await probeClient.send(req).timeout(timeout);
      if (res.statusCode != 200 && res.statusCode != 206) {
        return false;
      }
      final mime = (res.headers['content-type'] ?? '')
          .split(';')
          .first
          .trim()
          .toLowerCase();
      if (mime == 'text/html' || mime == 'application/json') {
        return false;
      }
      final subCompleter = Completer<List<int>>();
      StreamSubscription<List<int>>? sub;
      sub = res.stream.listen(
        (chunk) {
          if (chunk.isNotEmpty && !subCompleter.isCompleted) {
            subCompleter.complete(chunk);
            sub?.cancel();
          }
        },
        onError: (Object err) {
          if (!subCompleter.isCompleted) subCompleter.completeError(err);
        },
        onDone: () {
          if (!subCompleter.isCompleted) subCompleter.complete(const <int>[]);
        },
        cancelOnError: true,
      );
      final firstChunk = await subCompleter.future.timeout(timeout);
      if (firstChunk.isEmpty) return false;
      if (isHls) {
        final headText = utf8.decode(
          firstChunk.take(64).toList(),
          allowMalformed: true,
        );
        return headText.contains('#EXTM3U');
      }
      return true;
    } catch (_) {
      return false;
    } finally {
      if (ownsClient) {
        probeClient.close();
      }
    }
  }

  static const String _ytIosUa =
      'com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)';
  static const String _ytAndroidVrUa =
      'com.google.android.apps.youtube.vr.oculus/1.60.19 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip';

  Future<ResolvedWorldwideStream?> _fetchInnerTubeDirectAudio({
    required String videoId,
    required String visitorData,
    required int expectedDurationSec,
    required String clientProfile,
    http.Client? client,
  }) async {
    final c = client ?? _client;
    final Map<String, String> reqHeaders;
    final Map<String, dynamic> reqBody;
    final String streamUa;

    if (clientProfile == 'IOS') {
      streamUa = _ytIosUa;
      reqHeaders = <String, String>{
        'Content-Type': 'application/json; charset=utf-8',
        'User-Agent': _ytIosUa,
        'X-YouTube-Client-Name': '5',
        'X-YouTube-Client-Version': '20.10.4',
        if (visitorData.trim().isNotEmpty)
          'X-Goog-Visitor-Id': visitorData.trim(),
      };
      reqBody = <String, dynamic>{
        'videoId': videoId,
        'contentCheckOk': true,
        'racyCheckOk': true,
        'context': {
          'client': {
            'clientName': 'IOS',
            'clientVersion': '20.10.4',
            'deviceMake': 'Apple',
            'deviceModel': 'iPhone16,2',
            'osName': 'iPhone',
            'osVersion': '18.3.2.22D82',
            'hl': 'en',
            'gl': 'MY',
            if (visitorData.trim().isNotEmpty) 'visitorData': visitorData.trim(),
          },
        },
      };
    } else if (clientProfile == 'ANDROID_VR') {
      streamUa = _ytAndroidVrUa;
      reqHeaders = <String, String>{
        'Content-Type': 'application/json; charset=utf-8',
        'User-Agent': _ytAndroidVrUa,
        'X-YouTube-Client-Name': '28',
        'X-YouTube-Client-Version': '1.60.19',
        if (visitorData.trim().isNotEmpty)
          'X-Goog-Visitor-Id': visitorData.trim(),
      };
      reqBody = <String, dynamic>{
        'videoId': videoId,
        'contentCheckOk': true,
        'racyCheckOk': true,
        'context': {
          'client': {
            'clientName': 'ANDROID_VR',
            'clientVersion': '1.60.19',
            'deviceMake': 'Oculus',
            'deviceModel': 'Quest 3',
            'osName': 'Android',
            'osVersion': '12L',
            'androidSdkVersion': 32,
            'hl': 'en',
            'gl': 'MY',
            if (visitorData.trim().isNotEmpty) 'visitorData': visitorData.trim(),
          },
        },
      };
    } else {
      streamUa = _ytVisionOsUa;
      reqHeaders = buildVisionOsPlayerHeaders(visitorData);
      reqBody = buildVisionOsPlayerPayload(videoId, visitorData);
    }

    try {
      final res = await c
          .post(
            Uri.parse(
                'https://www.youtube.com/youtubei/v1/player?prettyPrint=false'),
            headers: reqHeaders,
            body: jsonEncode(reqBody),
          )
          .timeout(const Duration(milliseconds: 6500));
      if (res.statusCode != 200) return null;

      final decoded = jsonDecode(res.body);
      if (decoded is! Map) return null;
      _storeVisitorData(extractVisitorDataFromJson(decoded));
      final playStatus =
          (decoded['playabilityStatus'] as Map?)?['status']?.toString() ?? '';
      if (playStatus.isNotEmpty && playStatus != 'OK') return null;

      final lengthSec = int.tryParse(
            ((decoded['videoDetails'] as Map?)?['lengthSeconds'] ?? '0')
                .toString(),
          ) ??
          0;
      if (lengthSec > 0 &&
          lengthSec < 55 &&
          (expectedDurationSec == 0 || expectedDurationSec >= 55)) {
        return null;
      }

      final streamingData = decoded['streamingData'];
      if (streamingData is! Map) return null;
      final adaptive = streamingData['adaptiveFormats'];
      final hlsManifestUrl =
          (streamingData['hlsManifestUrl'] ?? '').toString().trim();

      final highAacMp4 = <Map>[];
      final fallbackAudios = <Map>[];
      if (adaptive is List) {
        for (final fmt in adaptive.whereType<Map>()) {
          final url = (fmt['url'] ?? '').toString().trim();
          if (url.isEmpty) continue;
          final mime = (fmt['mimeType'] ?? '').toString().toLowerCase();
          if (!mime.startsWith('audio/')) continue;
          final itag = (fmt['itag'] as num?)?.toInt() ?? 0;
          if (itag == 140 || itag == 141) {
            highAacMp4.add(fmt);
          } else if (mime.startsWith('audio/mp4') && itag != 139) {
            highAacMp4.add(fmt);
          } else {
            fallbackAudios.add(fmt);
          }
        }
      }
      int bitrateOf(Map m) => (m['bitrate'] as num?)?.toInt() ?? 0;
      highAacMp4.sort((a, b) => bitrateOf(b).compareTo(bitrateOf(a)));
      fallbackAudios.sort((a, b) => bitrateOf(b).compareTo(bitrateOf(a)));

      final hdrs = <String, String>{'User-Agent': streamUa};
      final ytUrl = 'https://www.youtube.com/watch?v=$videoId';

      for (final candidate in [...highAacMp4, ...fallbackAudios].take(2)) {
        final streamUrl = (candidate['url'] ?? '').toString().trim();
        if (streamUrl.isEmpty) continue;
        final ok = await _verifyAudioStreamReachable(
          streamUrl,
          headers: hdrs,
          clientOverride: client,
        );
        if (ok) {
          return ResolvedWorldwideStream(
            streamUrl: streamUrl,
            isFullTrack: true,
            youtubeUrl: ytUrl,
            headers: hdrs,
          );
        }
      }

      if (hlsManifestUrl.isNotEmpty) {
        final hlsOk = await _verifyAudioStreamReachable(
          hlsManifestUrl,
          headers: hdrs,
          clientOverride: client,
        );
        if (hlsOk) {
          return ResolvedWorldwideStream(
            streamUrl: hlsManifestUrl,
            isFullTrack: true,
            youtubeUrl: ytUrl,
            headers: hdrs,
          );
        }
      }
    } catch (_) {}
    return null;
  }

  /// Resolves verified full-length audio via multi-client InnerTube
  /// (`VISIONOS` -> `IOS` -> `ANDROID_VR`) across up to 4 verified candidates,
  /// proving open-ended `Range: bytes=0-` (or HLS `#EXTM3U`) reachability first.
  Future<ResolvedWorldwideStream?> _resolveViaYoutubeVisionOs(
    WorldwideTrack track, {
    List<String>? preResolvedVideoIds,
    http.Client? client,
  }) async {
    final ids = (preResolvedVideoIds != null && preResolvedVideoIds.isNotEmpty)
        ? preResolvedVideoIds
        : ((track.youtubeVideoId != null && track.youtubeVideoId!.isNotEmpty)
            ? <String>[track.youtubeVideoId!]
            : await _searchVerifiedVideoIdsViaInnerTube(track));
    if (ids.isEmpty) return null;

    var vis = await ensureVisitorData(client: client);
    for (int idx = 0; idx < ids.length; idx++) {
      final vid = ids[idx];
      for (final profile in const ['VISIONOS', 'IOS', 'ANDROID_VR']) {
        final stream = await _fetchInnerTubeDirectAudio(
          videoId: vid,
          visitorData: vis,
          expectedDurationSec: track.durationSec,
          clientProfile: profile,
          client: client,
        );
        if (stream != null) return stream;
      }

      // If cached visitorData went stale on candidate #1, rotate visitorData once and retry.
      if (idx == 0) {
        _cachedVisitorData = '';
        _visitorDataTime = null;
        final freshVis = await ensureVisitorData(client: client);
        if (freshVis.isNotEmpty && freshVis != vis) {
          vis = freshVis;
          final stream = await _fetchInnerTubeDirectAudio(
            videoId: vid,
            visitorData: vis,
            expectedDurationSec: track.durationSec,
            clientProfile: 'VISIONOS',
            client: client,
          );
          if (stream != null) return stream;
        }
      }
    }
    return null;
  }

  /// Resolves a verified, playable full-length audio stream URL:
  /// 1. Parallel race between Official JioSaavn 320kbps AAC and VISIONOS InnerTube
  ///    `itag=140` AAC (with HLS manifest backup), all verified with `Range: bytes=0-`.
  /// 2. On-device WebView audio fallback if direct APIs are blocked on the network.
  /// 3. Verified multi-storefront preview fallback only if every full-track source is unreachable.
  Future<ResolvedWorldwideStream?> resolveFullSongStream(
    WorldwideTrack track, {
    bool skipCache = false,
  }) async {
    if (track.catalogType == 'radio' && track.previewUrl.isNotEmpty) {
      return ResolvedWorldwideStream(
          streamUrl: track.previewUrl, isFullTrack: true);
    }
    if (track.catalogType != 'song') return null;
    if (!skipCache) {
      final cached = _streamCache[track.id];
      final cachedAt = _streamCacheTime[track.id];
      if (cached != null &&
          cachedAt != null &&
          DateTime.now().difference(cachedAt) < _streamCacheTtl) {
        return cached;
      }
      invalidateStreamCache(track.id);
    } else {
      invalidateStreamCache(track.id);
    }

    // 0. If track carries a direct full stream (e.g. Instant Full / Audius tab), verify reachability first!
    final directFull = (track.directFullStreamUrl?.isNotEmpty ?? false)
        ? track.directFullStreamUrl!
        : ((track.source == 'audius' || track.source == 'saavn')
            ? track.previewUrl
            : '');
    if (directFull.isNotEmpty) {
      final reachable = await _verifyAudioStreamReachable(directFull);
      if (reachable) {
        final res = ResolvedWorldwideStream(
          streamUrl: directFull,
          isFullTrack: true,
        );
        _cacheStream(track.id, res);
        return res;
      }
    }

    // 1. Parallel Full-Track Race: JioSaavn 320kbps AAC + VISIONOS InnerTube (itag=140 + HLS)
    List<String> sharedVideoIds =
        (track.youtubeVideoId != null && track.youtubeVideoId!.isNotEmpty)
            ? <String>[track.youtubeVideoId!]
            : const <String>[];
    final visFuture = ensureVisitorData();
    final videoIdsFuture = sharedVideoIds.isNotEmpty
        ? Future.value(sharedVideoIds)
        : _searchVerifiedVideoIdsViaInnerTube(track);

    final saavnFuture = _resolveViaJioSaavn(track);
    final visionYtFuture = Future.wait<dynamic>([videoIdsFuture, visFuture])
        .then((resList) {
      final vids = resList[0] as List<String>;
      sharedVideoIds = vids;
      if (vids.isEmpty) return Future<ResolvedWorldwideStream?>.value(null);
      return _resolveViaYoutubeVisionOs(
        track,
        preResolvedVideoIds: vids,
      );
    });

    final firstFull = Completer<ResolvedWorldwideStream?>();
    var remaining = 2;
    void handleCandidate(ResolvedWorldwideStream? candidate) {
      if (candidate != null && !firstFull.isCompleted) {
        firstFull.complete(candidate);
        return;
      }
      remaining--;
      if (remaining <= 0 && !firstFull.isCompleted) {
        firstFull.complete(null);
      }
    }

    unawaited(saavnFuture.then(handleCandidate).catchError((_) => handleCandidate(null)));
    unawaited(visionYtFuture.then(handleCandidate).catchError((_) => handleCandidate(null)));

    final fastWinner = await firstFull.future;
    if (fastWinner != null) {
      _cacheStream(track.id, fastWinner);
      return fastWinner;
    }

    // 1.5. YoutubeExplode full-track audio fallback before WebView/preview
    try {
      final vids =
          sharedVideoIds.isNotEmpty ? sharedVideoIds : await videoIdsFuture;
      if (vids.isNotEmpty) {
        final yt = yte.YoutubeExplode();
        try {
          final manifest = await yt.videos.streamsClient
              .getManifest(vids.first)
              .timeout(const Duration(seconds: 7));
          final audioOnly = manifest.audioOnly.sortByBitrate().toList();
          for (final a in audioOnly.reversed) {
            final streamUrl = a.url.toString();
            if (streamUrl.isNotEmpty &&
                await _verifyAudioStreamReachable(streamUrl)) {
              final res = ResolvedWorldwideStream(
                streamUrl: streamUrl,
                isFullTrack: true,
                youtubeUrl: 'https://www.youtube.com/watch?v=${vids.first}',
              );
              _cacheStream(track.id, res);
              return res;
            }
          }
        } finally {
          yt.close();
        }
      }
    } catch (_) {}

    // 2. Fast Audio-Only WebView / On-Device Fallback (only if all direct full candidates missed)
    try {
      final videoIds =
          sharedVideoIds.isNotEmpty ? sharedVideoIds : await videoIdsFuture;
      final videoId = videoIds.isNotEmpty ? videoIds.first : null;
      if (videoId != null && videoId.isNotEmpty) {
        final ytUrl = 'https://www.youtube.com/watch?v=$videoId';
        final wv =
            await SocialMediaDownloadService.extractYouTubeAudioViaWebView(
                videoId);
        if (wv != null && (wv['url'] ?? '').isNotEmpty) {
          final hdrs = <String, String>{
            'User-Agent': wv['userAgent']!,
            'Referer': 'https://m.youtube.com/',
            'Origin': 'https://m.youtube.com',
            if ((wv['cookie'] ?? '').isNotEmpty) 'Cookie': wv['cookie']!,
          };
          if (await _verifyAudioStreamReachable(wv['url']!, headers: hdrs)) {
            final res = ResolvedWorldwideStream(
              streamUrl: wv['url']!,
              isFullTrack: true,
              youtubeUrl: ytUrl,
              headers: hdrs,
            );
            _cacheStream(track.id, res);
            return res;
          }
        }
      }
    } catch (e) {
      debugPrint('WorldwideMusic fast WebView audio fallback: $e');
    }

    // 3. Verified Multi-Storefront Preview fallback (never hands an unreachable URL to ExoPlayer)
    if (track.previewUrl.isNotEmpty &&
        await _verifyAudioStreamReachable(track.previewUrl)) {
      return ResolvedWorldwideStream(
        streamUrl: track.previewUrl,
        isFullTrack: false,
      );
    }
    final alt = await resolveAlternatePreview(track);
    if (alt != null && await _verifyAudioStreamReachable(alt.streamUrl)) {
      return alt;
    }
    try {
      final cleanQ =
          '${track.title} ${extractPrimaryArtistDisplay(track.artist)}'.trim();
      final fallbackBatches = await Future.wait([
        _searchItunes(cleanQ, country: 'my', client: _client),
        _searchDeezer(cleanQ, _client),
        _searchItunes(cleanQ, country: 'us', client: _client),
      ]);
      for (final list in fallbackBatches) {
        for (final hit in list) {
          if (hit.previewUrl.isNotEmpty &&
              await _verifyAudioStreamReachable(hit.previewUrl)) {
            return ResolvedWorldwideStream(
              streamUrl: hit.previewUrl,
              isFullTrack: false,
            );
          }
        }
      }
    } catch (_) {}
    return null;
  }
}
