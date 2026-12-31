import 'dart:convert';
import 'package:crypto/crypto.dart';
import '../models/ai_models.dart';

/// A shared fact, preference, or knowledge note stored inside the unified
/// CloudeX Shared AI Brain so EVERY AI provider (Cloud API keys & On-Device
/// Local AI) shares the same memory without repeating context.
class AiMemoryEntry {
  final String id;
  final String topic;
  final String content;
  final String sourceProduct;
  final List<String> tags;
  final bool pinned;
  final DateTime updatedAt;

  const AiMemoryEntry({
    required this.id,
    required this.topic,
    required this.content,
    this.sourceProduct = 'user',
    this.tags = const [],
    this.pinned = false,
    required this.updatedAt,
  });

  AiMemoryEntry copyWith({
    String? topic,
    String? content,
    List<String>? tags,
    bool? pinned,
    DateTime? updatedAt,
  }) =>
      AiMemoryEntry(
        id: id,
        topic: topic ?? this.topic,
        content: content ?? this.content,
        sourceProduct: sourceProduct,
        tags: tags ?? this.tags,
        pinned: pinned ?? this.pinned,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'topic': topic,
        'content': content,
        'sourceProduct': sourceProduct,
        'tags': tags,
        'pinned': pinned,
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory AiMemoryEntry.fromJson(Map<String, dynamic> j) => AiMemoryEntry(
        id: (j['id'] ?? '').toString(),
        topic: (j['topic'] ?? 'General').toString(),
        content: (j['content'] ?? '').toString(),
        sourceProduct: (j['sourceProduct'] ?? 'user').toString(),
        tags: ((j['tags'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList(),
        pinned: j['pinned'] == true,
        updatedAt: DateTime.tryParse((j['updatedAt'] ?? '').toString()) ??
            DateTime.now(),
      );
}

/// Cross-provider cached AI answer to eliminate duplicate API calls and save tokens.
class AiCachedAnswer {
  final String cacheKey;
  final String providerId;
  final String modelId;
  final String text;
  final Map<String, dynamic>? structuredData;
  final int savedInputTokens;
  final int savedOutputTokens;
  final int hitCount;
  final DateTime createdAt;
  final DateTime expiresAt;

  const AiCachedAnswer({
    required this.cacheKey,
    required this.providerId,
    required this.modelId,
    required this.text,
    this.structuredData,
    required this.savedInputTokens,
    required this.savedOutputTokens,
    this.hitCount = 0,
    required this.createdAt,
    required this.expiresAt,
  });

  bool get isExpired => DateTime.now().isAfter(expiresAt);

  AiCachedAnswer withHit() => AiCachedAnswer(
        cacheKey: cacheKey,
        providerId: providerId,
        modelId: modelId,
        text: text,
        structuredData: structuredData,
        savedInputTokens: savedInputTokens,
        savedOutputTokens: savedOutputTokens,
        hitCount: hitCount + 1,
        createdAt: createdAt,
        expiresAt: expiresAt,
      );

  Map<String, dynamic> toJson() => {
        'cacheKey': cacheKey,
        'providerId': providerId,
        'modelId': modelId,
        'text': text,
        if (structuredData != null) 'structuredData': structuredData,
        'savedInputTokens': savedInputTokens,
        'savedOutputTokens': savedOutputTokens,
        'hitCount': hitCount,
        'createdAt': createdAt.toIso8601String(),
        'expiresAt': expiresAt.toIso8601String(),
      };

  factory AiCachedAnswer.fromJson(Map<String, dynamic> j) => AiCachedAnswer(
        cacheKey: (j['cacheKey'] ?? '').toString(),
        providerId: (j['providerId'] ?? 'cache').toString(),
        modelId: (j['modelId'] ?? 'cached').toString(),
        text: (j['text'] ?? '').toString(),
        structuredData: j['structuredData'] is Map
            ? Map<String, dynamic>.from(j['structuredData'] as Map)
            : null,
        savedInputTokens: (j['savedInputTokens'] as num?)?.toInt() ?? 0,
        savedOutputTokens: (j['savedOutputTokens'] as num?)?.toInt() ?? 0,
        hitCount: (j['hitCount'] as num?)?.toInt() ?? 0,
        createdAt: DateTime.tryParse((j['createdAt'] ?? '').toString()) ??
            DateTime.now(),
        expiresAt: DateTime.tryParse((j['expiresAt'] ?? '').toString()) ??
            DateTime.now(),
      );
}

/// Unified Shared AI Brain:
/// 1. Single shared memory store across all AI providers (Cloud API keys & On-Device Local AI).
/// 2. Cross-provider response cache to reuse identical answers at 0 tokens & 0ms latency.
class AiSharedBrain {
  static const int maxMemoryEntries = 100;
  static const int maxCacheEntries = 120;

  final List<AiMemoryEntry> _memories = [];
  final Map<String, AiCachedAnswer> _cache = {};
  int _totalCacheHits = 0;
  int _totalTokensSaved = 0;

  List<AiMemoryEntry> get memories => List.unmodifiable(_memories);
  int get cacheEntryCount => _cache.values.where((e) => !e.isExpired).length;
  int get totalCacheHits => _totalCacheHits;
  int get totalTokensSaved => _totalTokensSaved;

  AiMemoryEntry remember({
    required String topic,
    required String content,
    String sourceProduct = 'user',
    List<String> tags = const [],
    bool pinned = false,
  }) {
    final cleanContent = content.trim();
    final cleanTopic = topic.trim().isEmpty ? 'General' : topic.trim();
    final now = DateTime.now();

    // Deduplicate identical content
    final existingIdx = _memories.indexWhere(
      (m) => m.content.toLowerCase() == cleanContent.toLowerCase(),
    );
    if (existingIdx >= 0) {
      final updated = _memories[existingIdx].copyWith(
        topic: cleanTopic,
        pinned: pinned || _memories[existingIdx].pinned,
        updatedAt: now,
      );
      _memories[existingIdx] = updated;
      return updated;
    }

    final entry = AiMemoryEntry(
      id: 'mem_${now.microsecondsSinceEpoch}',
      topic: cleanTopic,
      content: cleanContent,
      sourceProduct: sourceProduct,
      tags: tags,
      pinned: pinned,
      updatedAt: now,
    );
    _memories.insert(0, entry);
    if (_memories.length > maxMemoryEntries) {
      final unpinnedIdx = _memories.lastIndexWhere((m) => !m.pinned);
      if (unpinnedIdx >= 0) {
        _memories.removeAt(unpinnedIdx);
      }
    }
    return entry;
  }

  void togglePin(String memoryId) {
    final idx = _memories.indexWhere((m) => m.id == memoryId);
    if (idx >= 0) {
      _memories[idx] = _memories[idx].copyWith(
        pinned: !_memories[idx].pinned,
        updatedAt: DateTime.now(),
      );
    }
  }

  void deleteMemory(String memoryId) {
    _memories.removeWhere((m) => m.id == memoryId);
  }

  void clearMemories() {
    _memories.clear();
  }

  void clearCache() {
    _cache.clear();
  }

  /// Builds a compact, token-budgeted shared memory block relevant to [prompt].
  /// Always includes pinned memories + top keyword-matched memories.
  String buildRelevantContext(
    String prompt, {
    int maxItems = 5,
    int maxChars = 480,
  }) {
    if (_memories.isEmpty) return '';

    final words = prompt
        .toLowerCase()
        .split(RegExp(r'[^a-z0-9]+'))
        .where((w) => w.length >= 3)
        .toSet();

    final scored = <({AiMemoryEntry entry, int score})>[];
    for (final m in _memories) {
      int score = m.pinned ? 100 : 0;
      final hay = '${m.topic} ${m.content} ${m.tags.join(' ')}'.toLowerCase();
      for (final w in words) {
        if (hay.contains(w)) score += 12;
      }
      if (score > 0) {
        scored.add((entry: m, score: score));
      }
    }
    if (scored.isEmpty) return '';

    scored.sort((a, b) {
      final cmp = b.score.compareTo(a.score);
      if (cmp != 0) return cmp;
      return b.entry.updatedAt.compareTo(a.entry.updatedAt);
    });

    final buf = StringBuffer('Shared User Memory (reuse without re-asking):\n');
    int count = 0;
    for (final item in scored) {
      if (count >= maxItems) break;
      final line = '- [${item.entry.topic}] ${item.entry.content}\n';
      if (buf.length + line.length > maxChars) break;
      buf.write(line);
      count++;
    }
    return count == 0 ? '' : buf.toString().trim();
  }

  String _fingerprint(AiRequest req, String? effectiveSystemPrompt) {
    final normPrompt =
        req.prompt.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
    final normSys = (effectiveSystemPrompt ?? '')
        .trim()
        .replaceAll(RegExp(r'\s+'), ' ')
        .toLowerCase();
    final raw =
        '${req.taskType.name}|${req.requireStructuredOutput}|$normSys|$normPrompt';
    return sha256.convert(utf8.encode(raw)).toString();
  }

  /// Looks up a valid cached answer across all providers for [request].
  AiResponse? lookupCache(
    AiRequest request, {
    String? effectiveSystemPrompt,
  }) {
    if (request.attachments.isNotEmpty) return null;
    if (request.temperature > 0.85) return null;
    final key = _fingerprint(request, effectiveSystemPrompt);
    final entry = _cache[key];
    if (entry == null) return null;
    if (entry.isExpired) {
      _cache.remove(key);
      return null;
    }

    final updated = entry.withHit();
    _cache[key] = updated;
    _totalCacheHits++;
    _totalTokensSaved += entry.savedInputTokens + entry.savedOutputTokens;

    return AiResponse(
      requestId: request.requestId,
      productId: request.productId,
      taskId: request.taskId,
      providerId: '${entry.providerId} (cached)',
      modelId: entry.modelId,
      text: entry.text,
      structuredData: entry.structuredData,
      inputTokens: 0,
      outputTokens: 0,
      estimatedCostUsd: 0.0,
      latencyMs: 0,
      routingReason:
          'Shared AI Brain Cache Hit (reused ${entry.modelId}, 0 tokens used)',
    );
  }

  /// Stores a successful AI response in the shared cross-provider cache.
  void storeCache(
    AiRequest request,
    AiResponse response, {
    String? effectiveSystemPrompt,
    Duration ttl = const Duration(hours: 24),
  }) {
    if (request.attachments.isNotEmpty) return;
    if (request.temperature > 0.85) return;
    if (response.text.trim().isEmpty) return;

    final key = _fingerprint(request, effectiveSystemPrompt);
    final now = DateTime.now();
    _cache[key] = AiCachedAnswer(
      cacheKey: key,
      providerId: response.providerId,
      modelId: response.modelId,
      text: response.text,
      structuredData: response.structuredData,
      savedInputTokens: response.inputTokens,
      savedOutputTokens: response.outputTokens,
      createdAt: now,
      expiresAt: now.add(ttl),
    );

    // Prune expired or oldest entries
    if (_cache.length > maxCacheEntries) {
      _cache.removeWhere((_, v) => v.isExpired);
      while (_cache.length > maxCacheEntries) {
        final oldestKey = _cache.entries
            .reduce((a, b) =>
                a.value.createdAt.isBefore(b.value.createdAt) ? a : b)
            .key;
        _cache.remove(oldestKey);
      }
    }
  }

  Map<String, dynamic> toJsonMap() {
    _cache.removeWhere((_, v) => v.isExpired);
    return {
      'memories': _memories.map((m) => m.toJson()).toList(growable: false),
      'cache': _cache.values.map((c) => c.toJson()).toList(growable: false),
      'totalCacheHits': _totalCacheHits,
      'totalTokensSaved': _totalTokensSaved,
    };
  }

  void loadFromJsonMap(Map<String, dynamic> map) {
    _memories.clear();
    _cache.clear();
    final rawMems = map['memories'];
    if (rawMems is List) {
      for (final item in rawMems) {
        if (item is Map<String, dynamic>) {
          _memories.add(AiMemoryEntry.fromJson(item));
        } else if (item is Map) {
          _memories.add(AiMemoryEntry.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }
    final rawCache = map['cache'];
    if (rawCache is List) {
      for (final item in rawCache) {
        final parsed = item is Map<String, dynamic>
            ? AiCachedAnswer.fromJson(item)
            : (item is Map
                ? AiCachedAnswer.fromJson(Map<String, dynamic>.from(item))
                : null);
        if (parsed != null && !parsed.isExpired && parsed.cacheKey.isNotEmpty) {
          _cache[parsed.cacheKey] = parsed;
        }
      }
    }
    _totalCacheHits = (map['totalCacheHits'] as num?)?.toInt() ?? 0;
    _totalTokensSaved = (map['totalTokensSaved'] as num?)?.toInt() ?? 0;
  }
}
