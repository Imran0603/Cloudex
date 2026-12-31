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

class AiWebSearchResult {
  final String query;
  final bool deep;
  final DateTime fetchedAt;
  final List<AiWebSource> sources;

  const AiWebSearchResult({
    required this.query,
    required this.deep,
    required this.fetchedAt,
    required this.sources,
  });

  /// Formats web search results into a compact, token-budgeted context block
  /// optimized for both small on-device Local AI models and large Cloud LLMs.
  String buildContextForAi({required bool compact}) {
    if (sources.isEmpty) return '';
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

    final text = buf.toString().trim();
    return text.length > maxTotalChars
        ? '${text.substring(0, maxTotalChars)}...'
        : text;
  }
}

/// Advanced Multi-Source Live Web Search & Webpage Reader client for CloudeX AI.
/// Calls `POST https://cloudex.bytex.work/api/ai/web-search` (DuckDuckGo +
/// Google News MY + Wikipedia MS/EN + Deep Webpage Reader) with smart intent
/// detection, query optimization, 10-minute cache, and silent offline fallback.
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

  /// Smartly decides whether [prompt] benefits from live internet search
  /// when the user is in `Web: Auto` mode.
  static bool shouldAutoSearch(String prompt) {
    final trimmed = prompt.trim();
    if (trimmed.length < 4) return false;
    if (extractFirstUrl(trimmed) != null) return true;

    final lower = trimmed.toLowerCase();

    // Skip pure greetings or short chit-chat
    if (RegExp(
      r'^(hai|hi|hello|helo|assalamualaikum|salam|ok|oke|terima kasih|thanks|tq|apa khabar)\b[!\s?.,]*$',
    ).hasMatch(lower)) {
      return false;
    }

    // Explicit web search / live info / factual / news / price / weather triggers
    return RegExp(
      r'\b(cari|search|google|internet|web|online|berita|news|terkini|terbaru|latest|today|hari ini|sekarang|semasa|cuaca|weather|harga|price|tukaran|kurs|usd|myr|rm|saham|crypto|bitcoin|siapa|who is|apa itu|what is|bila|when|di mana|where|spesifikasi|spec|specs|review|banding|compare|resepi|recipe|jadual|skor|score|keputusan|result|result bola|bola sepak|fakta|sejarah|2025|2026|2027|versi terbaru|release)\b',
    ).hasMatch(lower);
  }

  /// Strips conversational Malay/English filler so search engines return
  /// high-precision results. Returns empty string if no real topic was given.
  static String optimizeQuery(String rawPrompt) {
    var q = rawPrompt.replaceAll(_urlRegex, ' ').trim();
    q = q.replaceFirst(
      RegExp(
        r'^(tolong\s+|boleh\s+|sila\s+)?(cari(?:kan)?|search|google|semak|check|tengok|carikan info)\s+(di\s+(internet|web|google)\s+)?(info\s+terkini\s+)?(tentang|pasal|mengenai|about|for)?\s*[:\-]*\s*',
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

    final cacheKey =
        '${deep ? "D" : "S"}|${targetUrl ?? ""}|${cleanQuery.toLowerCase()}';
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
            }),
          )
          .timeout(Duration(seconds: deep ? 9 : 6));

      if (res.statusCode != 200) return null;
      final decoded = jsonDecode(res.body);
      if (decoded is! Map || decoded['ok'] != true) return null;
      final rawSources = decoded['sources'];
      if (rawSources is! List || rawSources.isEmpty) return null;

      final sources = rawSources
          .whereType<Map>()
          .map((m) => AiWebSource.fromJson(Map<String, dynamic>.from(m)))
          .where((s) => s.title.isNotEmpty && s.url.isNotEmpty)
          .toList(growable: false);
      if (sources.isEmpty) return null;

      final result = AiWebSearchResult(
        query: cleanQuery.isNotEmpty ? cleanQuery : (targetUrl ?? ''),
        deep: deep,
        fetchedAt: DateTime.now(),
        sources: sources,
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
