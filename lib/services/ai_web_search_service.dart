import 'dart:convert';
import 'package:http/http.dart' as http;
import 'backend_gateway_service.dart';

enum AiWebSearchMode {
  /// Automatically searches the web when the prompt asks for live info,
  /// news, facts, prices, weather, or contains a URL.
  auto,

  /// Always performs multi-source search AND reads full article text of the
  /// top web pages (Perplexity-style Deep Research).
  deepResearch,

  /// Strictly offline — zero network calls.
  offline,
}

class AiWebSource {
  final int index;
  final String title;
  final String url;
  final String domain;
  final String snippet;
  final String? pageExcerpt;
  final String sourceType; // web | news | wiki | page
  final String publishedAt;

  const AiWebSource({
    required this.index,
    required this.title,
    required this.url,
    required this.domain,
    required this.snippet,
    this.pageExcerpt,
    this.sourceType = 'web',
    this.publishedAt = '',
  });

  String get badgeLabel {
    switch (sourceType) {
      case 'news':
        return 'Berita';
      case 'ai_web':
        return 'AI Web';
      case 'page':
        return 'Pautan';
      default:
        return 'Web';
    }
  }

  Map<String, dynamic> toJson() => {
        'index': index,
        'title': title,
        'url': url,
        'domain': domain,
        'snippet': snippet,
        if (pageExcerpt != null && pageExcerpt!.isNotEmpty)
          'pageExcerpt': pageExcerpt,
        'sourceType': sourceType,
        if (publishedAt.isNotEmpty) 'publishedAt': publishedAt,
      };

  factory AiWebSource.fromJson(Map<String, dynamic> j) => AiWebSource(
        index: (j['index'] as num?)?.toInt() ?? 1,
        title: (j['title'] ?? '').toString(),
        url: (j['url'] ?? '').toString(),
        domain: (j['domain'] ?? '').toString(),
        snippet: (j['snippet'] ?? '').toString(),
        pageExcerpt: j['pageExcerpt']?.toString(),
        sourceType: (j['sourceType'] ?? 'web').toString(),
        publishedAt: (j['publishedAt'] ?? '').toString(),
      );
}

class AiRichMediaCard {
  /// photo | video | music | location | file | link
  final String type;
  final String title;
  final String subtitle;
  final String url;
  final String? thumbnailUrl;
  final String? fileId;
  final double? lat;
  final double? lng;

  const AiRichMediaCard({
    required this.type,
    required this.title,
    this.subtitle = '',
    this.url = '',
    this.thumbnailUrl,
    this.fileId,
    this.lat,
    this.lng,
  });

  Map<String, dynamic> toJson() => {
        'type': type,
        'title': title,
        if (subtitle.isNotEmpty) 'subtitle': subtitle,
        if (url.isNotEmpty) 'url': url,
        if (thumbnailUrl != null && thumbnailUrl!.isNotEmpty)
          'thumbnailUrl': thumbnailUrl,
        if (fileId != null && fileId!.isNotEmpty) 'fileId': fileId,
        if (lat != null) 'lat': lat,
        if (lng != null) 'lng': lng,
      };

  factory AiRichMediaCard.fromJson(Map<String, dynamic> j) => AiRichMediaCard(
        type: (j['type'] ?? 'link').toString(),
        title: (j['title'] ?? '').toString(),
        subtitle: (j['subtitle'] ?? '').toString(),
        url: (j['url'] ?? '').toString(),
        thumbnailUrl: j['thumbnailUrl']?.toString(),
        fileId: j['fileId']?.toString(),
        lat: (j['lat'] as num?)?.toDouble(),
        lng: (j['lng'] as num?)?.toDouble(),
      );
}

class AiWebSearchResult {
  final String query;
  final bool deep;
  final DateTime fetchedAt;
  final List<AiWebSource> sources;
  final List<AiRichMediaCard> media;

  const AiWebSearchResult({
    required this.query,
    required this.deep,
    required this.fetchedAt,
    required this.sources,
    this.media = const [],
  });

  /// Formats web search results into a compact, token-budgeted context block
  /// optimized for both small on-device Local AI models and large Cloud LLMs.
  String buildContextForAi({required bool compact}) {
    if (sources.isEmpty && media.isEmpty) return '';
    final maxSources = compact ? 3 : 5;
    final maxSnippetChars = compact ? 180 : 320;
    final maxExcerptChars = compact ? 360 : 900;
    final maxTotalChars = compact ? 1450 : 4200;

    final buf = StringBuffer();
    buf.writeln(
      'Hasil Carian Internet Terkini (${deep ? "Deep Research" : "Live Web"}, ${fetchedAt.toLocal().toString().substring(0, 16)}):',
    );
    buf.writeln(
      'Gunakan fakta daripada sumber di bawah untuk menjawab secara tepat dalam bahasa pengguna dan rujuk nombor sumber seperti [1], [2] jika sesuai:',
    );

    for (final s in sources.take(maxSources)) {
      final body = (s.pageExcerpt != null && s.pageExcerpt!.trim().isNotEmpty)
          ? s.pageExcerpt!.trim()
          : s.snippet.trim();
      final cap = (s.pageExcerpt != null && s.pageExcerpt!.trim().isNotEmpty)
          ? maxExcerptChars
          : maxSnippetChars;
      final clipped =
          body.length > cap ? '${body.substring(0, cap).trim()}...' : body;
      buf.writeln(
        '[${s.index}] (${s.badgeLabel} · ${s.domain}) ${s.title}: $clipped',
      );
      if (buf.length >= maxTotalChars) break;
    }

    if (media.isNotEmpty && buf.length < maxTotalChars - 120) {
      final locs = media.where((m) => m.type == 'location').take(2);
      for (final loc in locs) {
        buf.writeln(
          'Lokasi Peta: ${loc.title} (${loc.subtitle}) · Koordinat: ${loc.lat?.toStringAsFixed(5)}, ${loc.lng?.toStringAsFixed(5)}',
        );
      }
      final vids = media.where((m) => m.type == 'video').take(2);
      for (final v in vids) {
        buf.writeln('Video YouTube Dilampirkan: ${v.title}');
      }
    }

    final text = buf.toString().trim();
    return text.length > maxTotalChars
        ? '${text.substring(0, maxTotalChars)}...'
        : text;
  }
}

/// Advanced Multi-Source Live Web Search & Webpage Reader client for CloudeX AI.
/// Calls `POST https://cloudex.bytex.work/api/ai/web-search` (Tavily + Brave +
/// Bing + DuckDuckGo + Google News MY + OpenStreetMap Nominatim + Deep Webpage Reader)
/// with smart intent detection, query optimization, 10-minute cache, and silent offline fallback.
class AiWebSearchService {
  AiWebSearchService._();
  static final AiWebSearchService instance = AiWebSearchService._();

  static final RegExp _urlRegex = RegExp(
    r'https?:\/\/[^\s<>()"\x27]+',
    caseSensitive: false,
  );

  final Map<String, AiWebSearchResult> _cache = {};

  /// Extracts the first public URL in [prompt], if any.
  static String? extractFirstUrl(String prompt) {
    final m = _urlRegex.firstMatch(prompt);
    if (m == null) return null;
    var u = m.group(0)!.trim();
    while (u.isNotEmpty && '.,!?;:)'.contains(u[u.length - 1])) {
      u = u.substring(0, u.length - 1);
    }
    return u;
  }

  /// Detects if the user is asking for a map/location/address.
  static bool shouldSearchLocation(String prompt) {
    final lower = prompt.toLowerCase();
    return RegExp(
      r'\b(lokasi|location|alamat|address|peta|map|maps|di mana|kat mana|where is|arah|direction|directions|dekat|berdekatan|nearby|koordinat|gps)\b',
    ).hasMatch(lower);
  }

  /// Detects if the user explicitly wants photos/images (still enabled by default on Tavily).
  static bool shouldSearchPhotos(String prompt) {
    final lower = prompt.toLowerCase();
    return RegExp(
      r'\b(gambar|foto|photo|photos|image|images|pic|picture|tunjuk|rupa|design|wallpaper|video|youtube|mv|trailer)\b',
    ).hasMatch(lower);
  }

  /// Smartly decides whether [prompt] benefits from live internet search
  /// when the user is in `Web: Auto` mode.
  static bool shouldAutoSearch(String prompt) {
    final trimmed = prompt.trim();
    if (trimmed.length < 4) return false;
    if (extractFirstUrl(trimmed) != null) return true;

    final lower = trimmed.toLowerCase();

    // Skip greetings, chit-chat, and short confirmations
    if (RegExp(
      r'^(hai|hi|hello|helo|assalamualaikum|salam|ok|oke|ya|ye|terima kasih|thanks|tq|apa khabar)\b[!\s?.,]*$',
    ).hasMatch(lower)) {
      return false;
    }

    // NEVER spam web search for questions about the AI itself, its skills,
    // the user's own device/GPS location, or creative/coding/file tasks!
    if (RegExp(
      r'\b(skill|skills|kemampuan|boleh\s+buat\s+apa|what\s+can\s+you\s+do|test\s+your|my\s+location|lokasi\s+(?:aku|saya|semasa)|akses\s+location|can\s+you\s+(?:see|access)|kau\s+boleh|buat\s+(?:web|app|game|3d|2d|video|pdf|word|poll|graf|carta|logo|kod|apk)|bina\s+(?:web|app|game|3d|2d|video|apk)|tulis\s+kod|coding|debug|baca\s+pdf|read\s+this\s+pdf)\b',
    ).hasMatch(lower)) {
      return false;
    }

    // Trigger on genuine live external-world / explicit internet search queries
    return RegExp(
      r'\b(cari\s+(?:di\s+)?(?:internet|web|google)|cari\s+(?:maklumat|info|pasal|tentang|mengenai|lagu|link|pautan|berita|fakta|lirik|filem|movie|biodata|sejarah|review|spesifikasi|spec)|carikan\s+\w+|search\s+(?:the\s+)?(?:web|online|google|for|about)|look\s+up\s+\w+|find\s+(?:info|link|details|lyrics|song)|google\s+\w+|berita\s+(?:terkini|hari\s+ini|malaysia|semasa)|latest\s+news|breaking\s+news|cuaca|weather|harga\s+\w+|price\s+of|tukaran\s+mata\s+wang|kurs\s+|usd\s+to\s+myr|myr\s+to\s+|saham|crypto|bitcoin|btc|eth|skor\s+bola|keputusan\s+bola|match\s+score|siapa\s+(?:perdana\s+menteri|presiden|ceo|pemenang)|who\s+is\s+(?:the\s+)?(?:pm|president|ceo)|versi\s+terbaru|latest\s+release|youtube\s+video|trailer\s+\w+)\b',
    ).hasMatch(lower);
  }

  /// Strips conversational Malay/English filler so search engines return
  /// high-precision results. Returns empty string if no real topic was given.
  static String optimizeQuery(String rawPrompt) {
    var q = rawPrompt.replaceAll(_urlRegex, ' ').trim();
    q = q.replaceFirst(
      RegExp(
        r'^(?:cuba\s+(?:kau\s+|awak\s+)?|tolong\s+|boleh\s+|sila\s+)?(cari(?:kan)?|tunjuk(?:kan)?|bagi|search|google|semak|check|tengok)\s+(?:di\s+(?:internet|web|google)\s+)?(?:maklumat\s+|info\s+(?:terkini\s+)?|link\s+|pautan\s+)?(?:tentang|pasal|mengenai|about|for)?\s*[:\-]*\s*',
        caseSensitive: false,
      ),
      '',
    );
    q = q.replaceAll(RegExp(r'^[:\-\s?!.,]+|[:\-\s?!.,]+$'), '').trim();
    q = q.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (q.length < 3) return '';
    if (q.length > 140) q = q.substring(0, 140).trim();
    return q;
  }

  /// Executes multi-source search or live webpage reading via CloudeX Worker.
  /// Returns `null` silently if offline or unreachable so Local AI never breaks.
  Future<AiWebSearchResult?> search({
    required String prompt,
    bool deep = false,
    int maxResults = 5,
  }) async {
    final targetUrl = extractFirstUrl(prompt);
    final cleanQuery = optimizeQuery(prompt);
    if (cleanQuery.isEmpty && targetUrl == null) return null;

    final includeLocation = shouldSearchLocation(prompt);
    const includePhotos = true;

    final cacheKey =
        '${deep ? "D" : "S"}|${includeLocation ? "L" : ""}|${targetUrl ?? ""}|${cleanQuery.toLowerCase()}';
    final cached = _cache[cacheKey];
    if (cached != null &&
        DateTime.now().difference(cached.fetchedAt) <
            const Duration(minutes: 10)) {
      return cached;
    }

    try {
      final baseUrl = BackendGatewayService.instance.cloudflareWorkerUrl
          .replaceAll(RegExp(r'/+$'), '');
      final uri = Uri.parse('$baseUrl/api/ai/web-search');
      final res = await http
          .post(
            uri,
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'query': cleanQuery,
              if (targetUrl != null) 'targetUrl': targetUrl,
              'deep': deep,
              'maxResults': maxResults,
              'lang': 'ms',
              'includeLocation': includeLocation,
              'includePhotos': includePhotos,
            }),
          )
          .timeout(Duration(seconds: deep ? 9 : 6));

      if (res.statusCode != 200) return null;
      final decoded = jsonDecode(res.body);
      if (decoded is! Map || decoded['ok'] != true) return null;

      final rawSources = decoded['sources'];
      final sources = rawSources is List
          ? rawSources
              .whereType<Map>()
              .map((m) => AiWebSource.fromJson(Map<String, dynamic>.from(m)))
              .where((s) => s.title.isNotEmpty && s.url.isNotEmpty)
              .toList(growable: false)
          : const <AiWebSource>[];

      final rawMedia = decoded['media'];
      final media = rawMedia is List
          ? rawMedia
              .whereType<Map>()
              .map((m) => AiRichMediaCard.fromJson(Map<String, dynamic>.from(m)))
              .where((c) => c.title.isNotEmpty)
              .toList(growable: false)
          : const <AiRichMediaCard>[];

      if (sources.isEmpty && media.isEmpty) return null;

      final result = AiWebSearchResult(
        query: cleanQuery.isNotEmpty ? cleanQuery : (targetUrl ?? ''),
        deep: deep,
        fetchedAt: DateTime.now(),
        sources: sources,
        media: media,
      );
      if (_cache.length >= 25) {
        _cache.remove(_cache.keys.first);
      }
      _cache[cacheKey] = result;
      return result;
    } catch (_) {
      // Offline or transient network error — degrade gracefully
      return null;
    }
  }
}
