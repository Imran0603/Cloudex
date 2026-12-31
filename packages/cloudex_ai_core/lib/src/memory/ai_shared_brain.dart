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

/// A user-taught `(prompt -> idealResponse)` training pair used for:
/// 1. Instant Few-Shot Learning (injected when similar prompts appear).
/// 2. Official `.jsonl` dataset export for real Cloud GPU LoRA fine-tuning
///    (Google Colab / Unsloth / Hugging Face AutoTrain).
class AiTrainingExample {
  final String id;
  final String prompt;
  final String idealResponse;
  final String source; // correction | thumbs_up | manual
  final DateTime createdAt;

  const AiTrainingExample({
    required this.id,
    required this.prompt,
    required this.idealResponse,
    this.source = 'correction',
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'prompt': prompt,
        'idealResponse': idealResponse,
        'source': source,
        'createdAt': createdAt.toIso8601String(),
      };

  factory AiTrainingExample.fromJson(Map<String, dynamic> j) =>
      AiTrainingExample(
        id: (j['id'] ?? '').toString(),
        prompt: (j['prompt'] ?? '').toString(),
        idealResponse: (j['idealResponse'] ?? '').toString(),
        source: (j['source'] ?? 'correction').toString(),
        createdAt: DateTime.tryParse((j['createdAt'] ?? '').toString()) ??
            DateTime.now(),
      );
}

/// Adaptive Learning Profile that continuously learns from the user's
/// conversations, in-app behavior, and 👍/👎 feedback with zero extra API tokens.
class AiUserBehaviorProfile {
  bool enabled;
  int totalInteractions;
  int malayCasualCount;
  int malayFormalCount;
  int englishCount;
  int shortPromptCount;
  int longPromptCount;
  int prefersConciseVotes;
  int prefersDetailedVotes;
  int positiveFeedbackCount;
  int negativeFeedbackCount;
  int autoLearnedFactsCount;
  final Map<String, int> topicAffinities;
  final Map<String, int> productActivity;
  final Map<String, int> modelFeedbackScores;
  DateTime? lastLearnedAt;

  AiUserBehaviorProfile({
    this.enabled = true,
    this.totalInteractions = 0,
    this.malayCasualCount = 0,
    this.malayFormalCount = 0,
    this.englishCount = 0,
    this.shortPromptCount = 0,
    this.longPromptCount = 0,
    this.prefersConciseVotes = 0,
    this.prefersDetailedVotes = 0,
    this.positiveFeedbackCount = 0,
    this.negativeFeedbackCount = 0,
    this.autoLearnedFactsCount = 0,
    Map<String, int>? topicAffinities,
    Map<String, int>? productActivity,
    Map<String, int>? modelFeedbackScores,
    this.lastLearnedAt,
  })  : topicAffinities = topicAffinities ?? <String, int>{},
        productActivity = productActivity ?? <String, int>{},
        modelFeedbackScores = modelFeedbackScores ?? <String, int>{};

  String get preferredLanguageLabel {
    final total = malayCasualCount + malayFormalCount + englishCount;
    if (total == 0) return 'Belum dikesan (Auto)';
    if (malayCasualCount >= malayFormalCount &&
        malayCasualCount >= englishCount) {
      return 'Bahasa Melayu Santai';
    }
    if (malayFormalCount >= englishCount) {
      return 'Bahasa Melayu Kemas';
    }
    return 'English';
  }

  String get preferredStyleLabel {
    if (prefersConciseVotes > prefersDetailedVotes + 1) {
      return 'Ringkas & Terus ke Maksud';
    }
    if (prefersDetailedVotes > prefersConciseVotes + 1) {
      return 'Terperinci & Mendalam';
    }
    if (shortPromptCount > longPromptCount * 2 && totalInteractions >= 4) {
      return 'Ringkas & Pantas';
    }
    return 'Seimbang';
  }

  List<String> get topTopics {
    final entries = topicAffinities.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return entries.take(4).map((e) => e.key).toList(growable: false);
  }

  double modelScoreAdjustment(String providerId, String modelId) {
    if (!enabled) return 0.0;
    final key = '${providerId.trim()}::${modelId.trim()}';
    final raw = modelFeedbackScores[key] ?? 0;
    return (raw * 2.5).clamp(-35.0, 35.0);
  }

  void recordFeedback({
    required String providerId,
    required String modelId,
    required bool isPositive,
  }) {
    if (!enabled) return;
    final cleanProv = providerId.replaceAll(' (cached)', '').trim();
    final key = '$cleanProv::${modelId.trim()}';
    final prev = modelFeedbackScores[key] ?? 0;
    final next = (prev + (isPositive ? 3 : -4)).clamp(-15, 15);
    modelFeedbackScores[key] = next;
    if (isPositive) {
      positiveFeedbackCount++;
    } else {
      negativeFeedbackCount++;
    }
    lastLearnedAt = DateTime.now();
  }

  String buildPersonaHint() {
    if (!enabled || totalInteractions < 2) return '';
    final parts = <String>[];
    final langTotal = malayCasualCount + malayFormalCount + englishCount;
    if (langTotal >= 2) {
      if (malayCasualCount >= malayFormalCount &&
          malayCasualCount >= englishCount) {
        parts.add(
            'Reply in natural Malaysian Malay (BM Malaysia santai: guna "boleh, tak, nak, macam mana", JANGAN guna Bahasa Indonesia seperti "bisa, Anda, membutuhkan, nggak")');
      } else if (malayFormalCount >= englishCount) {
        parts.add(
            'Reply in natural Malaysian Malay (Bahasa Melayu Malaysia: guna "boleh, tidak, awak, perlukan", BUKAN Bahasa Indonesia seperti "bisa, Anda, membutuhkan")');
      } else {
        parts.add('User prefers English');
      }
    }
    if (prefersConciseVotes > prefersDetailedVotes + 1 ||
        (shortPromptCount > longPromptCount * 2 && totalInteractions >= 4)) {
      parts.add('keep replies concise & direct');
    } else if (prefersDetailedVotes > prefersConciseVotes + 1) {
      parts.add('provide detailed explanations');
    }
    final topics = topTopics;
    if (topics.isNotEmpty) {
      parts.add('frequent topics: ${topics.take(3).join(", ")}');
    }
    if (parts.isEmpty) return '';
    return 'Adaptive User Profile: ${parts.join("; ")}.';
  }

  void reset() {
    totalInteractions = 0;
    malayCasualCount = 0;
    malayFormalCount = 0;
    englishCount = 0;
    shortPromptCount = 0;
    longPromptCount = 0;
    prefersConciseVotes = 0;
    prefersDetailedVotes = 0;
    positiveFeedbackCount = 0;
    negativeFeedbackCount = 0;
    autoLearnedFactsCount = 0;
    topicAffinities.clear();
    productActivity.clear();
    modelFeedbackScores.clear();
    lastLearnedAt = null;
  }

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'totalInteractions': totalInteractions,
        'malayCasualCount': malayCasualCount,
        'malayFormalCount': malayFormalCount,
        'englishCount': englishCount,
        'shortPromptCount': shortPromptCount,
        'longPromptCount': longPromptCount,
        'prefersConciseVotes': prefersConciseVotes,
        'prefersDetailedVotes': prefersDetailedVotes,
        'positiveFeedbackCount': positiveFeedbackCount,
        'negativeFeedbackCount': negativeFeedbackCount,
        'autoLearnedFactsCount': autoLearnedFactsCount,
        'topicAffinities': topicAffinities,
        'productActivity': productActivity,
        'modelFeedbackScores': modelFeedbackScores,
        if (lastLearnedAt != null)
          'lastLearnedAt': lastLearnedAt!.toIso8601String(),
      };

  void loadFromJson(Map<String, dynamic> j) {
    enabled = j['enabled'] != false;
    totalInteractions = (j['totalInteractions'] as num?)?.toInt() ?? 0;
    malayCasualCount = (j['malayCasualCount'] as num?)?.toInt() ?? 0;
    malayFormalCount = (j['malayFormalCount'] as num?)?.toInt() ?? 0;
    englishCount = (j['englishCount'] as num?)?.toInt() ?? 0;
    shortPromptCount = (j['shortPromptCount'] as num?)?.toInt() ?? 0;
    longPromptCount = (j['longPromptCount'] as num?)?.toInt() ?? 0;
    prefersConciseVotes = (j['prefersConciseVotes'] as num?)?.toInt() ?? 0;
    prefersDetailedVotes = (j['prefersDetailedVotes'] as num?)?.toInt() ?? 0;
    positiveFeedbackCount = (j['positiveFeedbackCount'] as num?)?.toInt() ?? 0;
    negativeFeedbackCount = (j['negativeFeedbackCount'] as num?)?.toInt() ?? 0;
    autoLearnedFactsCount = (j['autoLearnedFactsCount'] as num?)?.toInt() ?? 0;
    topicAffinities.clear();
    if (j['topicAffinities'] is Map) {
      (j['topicAffinities'] as Map).forEach((k, v) {
        if (v is num) topicAffinities[k.toString()] = v.toInt();
      });
    }
    productActivity.clear();
    if (j['productActivity'] is Map) {
      (j['productActivity'] as Map).forEach((k, v) {
        if (v is num) productActivity[k.toString()] = v.toInt();
      });
    }
    modelFeedbackScores.clear();
    if (j['modelFeedbackScores'] is Map) {
      (j['modelFeedbackScores'] as Map).forEach((k, v) {
        if (v is num) modelFeedbackScores[k.toString()] = v.toInt();
      });
    }
    lastLearnedAt = DateTime.tryParse((j['lastLearnedAt'] ?? '').toString());
  }
}

/// Unified Shared AI Brain:
/// 1. Single shared memory store across all AI providers (Cloud API keys & On-Device Local AI).
/// 2. Adaptive Learning Engine (learns user language, tone, topics, personal facts, and 👍/👎 model preferences).
/// 3. Cross-provider response cache to reuse identical answers at 0 tokens & 0ms latency.
class AiSharedBrain {
  static const int maxMemoryEntries = 100;
  static const int maxCacheEntries = 120;
  static const int maxTrainingExamples = 150;

  final List<AiMemoryEntry> _memories = [];
  final List<AiTrainingExample> _trainingExamples = [];
  final Map<String, AiCachedAnswer> _cache = {};
  final AiUserBehaviorProfile behaviorProfile = AiUserBehaviorProfile();
  int _totalCacheHits = 0;
  int _totalTokensSaved = 0;

  List<AiMemoryEntry> get memories => List.unmodifiable(_memories);
  List<AiTrainingExample> get trainingExamples =>
      List.unmodifiable(_trainingExamples);
  int get cacheEntryCount => _cache.values.where((e) => !e.isExpired).length;
  int get totalCacheHits => _totalCacheHits;
  int get totalTokensSaved => _totalTokensSaved;

  /// Records a user-taught `(prompt -> idealResponse)` training pair for
  /// Instant Few-Shot Learning and `.jsonl` fine-tuning export.
  AiTrainingExample addTrainingExample({
    required String prompt,
    required String idealResponse,
    String source = 'correction',
  }) {
    final cleanPrompt = prompt.trim();
    final cleanResp = idealResponse.trim();
    final now = DateTime.now();

    final existingIdx = _trainingExamples.indexWhere(
      (e) => e.prompt.toLowerCase() == cleanPrompt.toLowerCase(),
    );
    final entry = AiTrainingExample(
      id: existingIdx >= 0
          ? _trainingExamples[existingIdx].id
          : 'trn_${now.microsecondsSinceEpoch}',
      prompt: cleanPrompt,
      idealResponse: cleanResp,
      source: source,
      createdAt: now,
    );

    if (existingIdx >= 0) {
      _trainingExamples[existingIdx] = entry;
    } else {
      _trainingExamples.insert(0, entry);
      if (_trainingExamples.length > maxTrainingExamples) {
        _trainingExamples.removeLast();
      }
    }
    // Clear cached answers so the newly taught correction takes effect immediately
    if (source == 'correction') {
      _cache.clear();
    }
    behaviorProfile.lastLearnedAt = now;
    return entry;
  }

  void deleteTrainingExample(String id) {
    _trainingExamples.removeWhere((e) => e.id == id);
  }

  void clearTrainingExamples() {
    _trainingExamples.clear();
  }

  /// Exports all user-taught training pairs as standard ChatML `.jsonl`
  /// ready for Google Colab / Unsloth / Hugging Face AutoTrain LoRA fine-tuning.
  String exportTrainingDatasetJsonl({
    String systemPrompt =
        'Anda ialah CloudeX AI. Jawab dalam Bahasa Melayu Malaysia yang natural, tepat dan ringkas (atau English jika user guna English).',
  }) {
    final buf = StringBuffer();
    for (final ex in _trainingExamples) {
      if (ex.prompt.trim().isEmpty || ex.idealResponse.trim().isEmpty) continue;
      final row = {
        'messages': [
          {'role': 'system', 'content': systemPrompt},
          {'role': 'user', 'content': ex.prompt.trim()},
          {'role': 'assistant', 'content': ex.idealResponse.trim()},
        ],
        'metadata': {
          'source': ex.source,
          'createdAt': ex.createdAt.toIso8601String(),
        },
      };
      buf.writeln(jsonEncode(row));
    }
    return buf.toString();
  }

  /// Observes a user interaction (zero extra API tokens) to continuously adapt
  /// language style, reply length, topic affinity, and extract clear personal facts.
  bool observeInteraction({
    required String prompt,
    required String productId,
    required AiTaskType taskType,
  }) {
    if (!behaviorProfile.enabled) return false;
    final clean = prompt.trim();
    if (clean.length < 3) return false;

    // Extract only the current user message if a multi-turn wrapper was added
    final markerIdx = clean.lastIndexOf('Current message:\n');
    final userText = markerIdx >= 0
        ? clean.substring(markerIdx + 'Current message:\n'.length).trim()
        : clean;
    if (userText.isEmpty) return false;

    final lower = userText.toLowerCase();
    behaviorProfile.totalInteractions++;
    behaviorProfile.productActivity[productId] =
        (behaviorProfile.productActivity[productId] ?? 0) + 1;

    if (userText.length <= 65) {
      behaviorProfile.shortPromptCount++;
    } else if (userText.length >= 180) {
      behaviorProfile.longPromptCount++;
    }

    // 1. Detect language & tone preference
    final casualBmHits = RegExp(
      r'\b(aku|kau|ko|tak|xde|xleh|nak|nk|je|jer|la|lah|kat|kt|mcm|yg|dgn|buat|bagi|tlg|tolong|kenapa|knp)\b',
    ).allMatches(lower).length;
    final formalBmHits = RegExp(
      r'\b(saya|anda|tidak|boleh|bagaimana|apakah|mengapa|terima|kasih|sila|untuk|dengan|adalah)\b',
    ).allMatches(lower).length;
    final enHits = RegExp(
      r'\b(the|what|how|please|explain|create|write|help|with|this|that|can|you|my|for)\b',
    ).allMatches(lower).length;

    if (casualBmHits > 0 && casualBmHits >= formalBmHits) {
      behaviorProfile.malayCasualCount++;
    } else if (formalBmHits > 0 && formalBmHits >= enHits) {
      behaviorProfile.malayFormalCount++;
    } else if (enHits > 0) {
      behaviorProfile.englishCount++;
    }

    // 2. Detect explicit reply-style preferences
    if (RegExp(
      r'(jawapan pendek|jawab pendek|ringkas je|pendek je|ringkas dan padat|keep it short|be concise|too long)',
    ).hasMatch(lower)) {
      behaviorProfile.prefersConciseVotes += 2;
      remember(
        topic: 'Gaya Jawapan',
        content: 'User lebih suka jawapan yang ringkas, pendek dan terus ke maksud.',
        sourceProduct: 'adaptive_learn',
        tags: const ['style', 'concise'],
      );
      behaviorProfile.autoLearnedFactsCount++;
    } else if (RegExp(
      r'(jawapan panjang|terperinci|jelaskan detail|explain in detail|step by step|langkah demi langkah)',
    ).hasMatch(lower)) {
      behaviorProfile.prefersDetailedVotes += 2;
    }

    // 3. Track topic affinities
    void bumpTopic(String name) {
      behaviorProfile.topicAffinities[name] =
          (behaviorProfile.topicAffinities[name] ?? 0) + 1;
    }

    if (taskType == AiTaskType.codeAnalysis ||
        RegExp(r'\b(code|coding|flutter|dart|python|javascript|kotlin|sql|html|css|bug|debug|api|github)\b')
            .hasMatch(lower)) {
      bumpTopic('Coding & Dev');
    } else if (productId.contains('task') ||
        taskType == AiTaskType.generateStructuredData ||
        RegExp(r'\b(task|tugasan|jadual|schedule|deadline|projek|project|plan)\b')
            .hasMatch(lower)) {
      bumpTopic('Task & Produktiviti');
    } else if (productId.contains('learn') ||
        taskType == AiTaskType.generateQuiz ||
        RegExp(r'\b(belajar|study|exam|kuiz|quiz|nota|sejarah|sains|matematik|math)\b')
            .hasMatch(lower)) {
      bumpTopic('Belajar & Ilmu');
    } else if (RegExp(r'\b(translate|terjemah|bahasa|english|melayu|grammar)\b')
        .hasMatch(lower)) {
      bumpTopic('Bahasa & Terjemahan');
    } else {
      bumpTopic('Sembang Harian');
    }

    // 4. Zero-token personal fact extraction (name, role/work, tools/stack)
    final factPatterns = <({RegExp re, String topic, String prefix})>[
      (
        re: RegExp(
          r'(?:nama (?:aku|saya)|panggil (?:aku|saya)|my name is|call me)\s+([a-zA-Z0-9 _.-]{2,32})',
          caseSensitive: false,
        ),
        topic: 'Profil User',
        prefix: 'Nama user: ',
      ),
      (
        re: RegExp(
          r'(?:aku kerja|saya kerja|i work as|my job is)\s+([^.!?\n]{3,60})',
          caseSensitive: false,
        ),
        topic: 'Kerjaya',
        prefix: 'Kerja user: ',
      ),
      (
        re: RegExp(
          r'(?:aku belajar|saya belajar|i am studying|i study)\s+([^.!?\n]{3,60})',
          caseSensitive: false,
        ),
        topic: 'Pengajian',
        prefix: 'User sedang belajar: ',
      ),
      (
        re: RegExp(
          r'(?:aku guna|saya guna|aku pakai|i use)\s+((?:flutter|dart|python|kotlin|react|next\.?js|android|iphone|xiaomi|redmi|poco|samsung|mac|windows|linux|cloudflare|firebase|hugging\s*face)[^.!?\n]{0,40})',
          caseSensitive: false,
        ),
        topic: 'Peranti & Teknologi',
        prefix: 'User guna: ',
      ),
    ];

    for (final p in factPatterns) {
      final m = p.re.firstMatch(userText);
      final captured = m?.group(1)?.trim();
      if (captured != null && captured.length >= 2) {
        final fact = '${p.prefix}$captured';
        final alreadyExists = _memories.any(
          (e) => e.content.toLowerCase() == fact.toLowerCase(),
        );
        if (!alreadyExists) {
          remember(
            topic: p.topic,
            content: fact,
            sourceProduct: 'adaptive_learn',
            tags: const ['auto-learned'],
          );
          behaviorProfile.autoLearnedFactsCount++;
        }
      }
    }

    behaviorProfile.lastLearnedAt = DateTime.now();
    return true;
  }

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

  void resetAdaptiveLearning() {
    behaviorProfile.reset();
    _memories.removeWhere((m) => m.sourceProduct == 'adaptive_learn');
  }

  /// If the user explicitly taught a correction for this exact prompt, returns
  /// it immediately (0ms, 0 tokens, zero chance of small-model hallucination).
  AiResponse? lookupExactTaughtCorrection(AiRequest request) {
    if (!behaviorProfile.enabled || _trainingExamples.isEmpty) return null;
    if (request.bypassCache) return null;
    if (request.attachments.isNotEmpty) return null;
    if ((request.localImagePath ?? '').trim().isNotEmpty) return null;
    final norm =
        request.prompt.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
    if (norm.isEmpty) return null;
    for (final ex in _trainingExamples) {
      if (ex.source != 'correction' && ex.source != 'manual') continue;
      final exNorm =
          ex.prompt.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
      if (exNorm == norm && ex.idealResponse.trim().isNotEmpty) {
        return AiResponse(
          requestId: request.requestId,
          productId: request.productId,
          taskId: request.taskId,
          providerId: 'shared_brain (taught)',
          modelId: 'user-taught',
          text: ex.idealResponse.trim(),
          inputTokens: 0,
          outputTokens: 0,
          estimatedCostUsd: 0.0,
          latencyMs: 0,
          routingReason: 'Matched user-taught correction directly (0 tokens)',
        );
      }
    }
    return null;
  }

  /// Builds a compact, token-budgeted shared memory + adaptive persona +
  /// strictly-relevant few-shot taught-example block for [prompt].
  ///
  /// When [isLocalCompact] is true (on-device Local AI), keeps the block short
  /// (`<= 220` chars) and ONLY injects a Few-Shot example if there is real
  /// keyword overlap so small models NEVER echo unrelated previous answers.
  String buildRelevantContext(
    String prompt, {
    int maxItems = 5,
    int maxChars = 640,
    bool isLocalCompact = false,
  }) {
    final effectiveMaxChars = isLocalCompact ? 220 : maxChars;
    final effectiveMaxItems = isLocalCompact ? 2 : maxItems;
    final personaHint = isLocalCompact ? '' : behaviorProfile.buildPersonaHint();
    if (_memories.isEmpty && _trainingExamples.isEmpty && personaHint.isEmpty) {
      return '';
    }

    final words = prompt
        .toLowerCase()
        .split(RegExp(r'[^a-z0-9]+'))
        .where((w) => w.length >= 3)
        .toSet();

    final scored = <({AiMemoryEntry entry, int score})>[];
    for (final m in _memories) {
      int score = m.pinned ? 100 : 0;
      final hay = '${m.topic} ${m.content} ${m.tags.join(' ')}'.toLowerCase();
      int matchedWords = 0;
      for (final w in words) {
        if (hay.contains(w)) {
          score += 12;
          matchedWords++;
        }
      }
      if (!isLocalCompact && m.sourceProduct == 'adaptive_learn' && matchedWords > 0) {
        score += 15;
      }
      if (score > 0) {
        scored.add((entry: m, score: score));
      }
    }

    scored.sort((a, b) {
      final cmp = b.score.compareTo(a.score);
      if (cmp != 0) return cmp;
      return b.entry.updatedAt.compareTo(a.entry.updatedAt);
    });

    final buf = StringBuffer();
    if (personaHint.isNotEmpty && personaHint.length <= effectiveMaxChars) {
      buf.writeln(personaHint);
    }
    int count = 0;
    if (scored.isNotEmpty) {
      final memBudget = isLocalCompact ? effectiveMaxChars : effectiveMaxChars - 180;
      buf.writeln('Shared User Memory:');
      for (final item in scored) {
        if (count >= effectiveMaxItems) break;
        final line = '- [${item.entry.topic}] ${item.entry.content}\n';
        if (buf.length + line.length > memBudget) break;
        buf.write(line);
        count++;
      }
    }

    // Inject user-taught Few-Shot examples ONLY when there is real keyword overlap
    // (never inject unrelated Q->A pairs that could make small local models echo old answers)
    if (behaviorProfile.enabled && _trainingExamples.isNotEmpty && words.isNotEmpty) {
      final minMatches = words.length >= 2 ? 2 : 1;
      final scoredEx = <({AiTrainingExample ex, int score})>[];
      for (final ex in _trainingExamples) {
        final exWords = ex.prompt
            .toLowerCase()
            .split(RegExp(r'[^a-z0-9]+'))
            .where((w) => w.length >= 3)
            .toSet();
        int matched = 0;
        for (final w in words) {
          if (exWords.contains(w)) matched++;
        }
        final isExact = ex.prompt.trim().toLowerCase() == prompt.trim().toLowerCase();
        if (!isExact && matched < minMatches) continue;
        final s = (isExact ? 100 : 0) +
            matched * 20 +
            (ex.source == 'correction' ? 10 : 0);
        scoredEx.add((ex: ex, score: s));
      }
      scoredEx.sort((a, b) {
        final cmp = b.score.compareTo(a.score);
        if (cmp != 0) return cmp;
        return b.ex.createdAt.compareTo(a.ex.createdAt);
      });

      final topEx = scoredEx.take(isLocalCompact ? 1 : 2).toList();
      if (topEx.isNotEmpty && buf.length < effectiveMaxChars - 60) {
        buf.writeln('Reference Example:');
        for (final item in topEx) {
          final p = item.ex.prompt.length > 70
              ? '${item.ex.prompt.substring(0, 70)}...'
              : item.ex.prompt;
          final r = item.ex.idealResponse.length > 110
              ? '${item.ex.idealResponse.substring(0, 110)}...'
              : item.ex.idealResponse;
          final line = 'Q: $p -> A: $r\n';
          if (buf.length + line.length > effectiveMaxChars) break;
          buf.write(line);
        }
      }
    }

    return buf.toString().trim();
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
    if (request.bypassCache) return null;
    if (request.attachments.isNotEmpty) return null;
    if ((request.localImagePath ?? '').trim().isNotEmpty) return null;
    if (request.conversationHistory.isNotEmpty) return null;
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
    if (request.bypassCache) return;
    if (request.attachments.isNotEmpty) return;
    if ((request.localImagePath ?? '').trim().isNotEmpty) return;
    if (request.conversationHistory.isNotEmpty) return;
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

  /// Compact sync payload (memories + training examples + adaptive learning profile,
  /// excluding heavy cache) encrypted inside the user's bound `.pc_vault`.
  Map<String, dynamic> toPortableSyncMap() => {
        'memories': _memories.map((m) => m.toJson()).toList(growable: false),
        'trainingExamples':
            _trainingExamples.map((e) => e.toJson()).toList(growable: false),
        'behaviorProfile': behaviorProfile.toJson(),
      };

  void mergeFromPortableSyncMap(Map<String, dynamic> map) {
    final rawMems = map['memories'];
    if (rawMems is List) {
      for (final item in rawMems) {
        final entry = item is Map<String, dynamic>
            ? AiMemoryEntry.fromJson(item)
            : (item is Map
                ? AiMemoryEntry.fromJson(Map<String, dynamic>.from(item))
                : null);
        if (entry != null && entry.content.trim().isNotEmpty) {
          final exists = _memories.any(
            (m) => m.content.toLowerCase() == entry.content.toLowerCase(),
          );
          if (!exists) {
            _memories.add(entry);
          }
        }
      }
      if (_memories.length > maxMemoryEntries) {
        _memories.removeRange(maxMemoryEntries, _memories.length);
      }
    }
    final rawExamples = map['trainingExamples'];
    if (rawExamples is List) {
      for (final item in rawExamples) {
        final ex = item is Map<String, dynamic>
            ? AiTrainingExample.fromJson(item)
            : (item is Map
                ? AiTrainingExample.fromJson(Map<String, dynamic>.from(item))
                : null);
        if (ex != null &&
            ex.prompt.trim().isNotEmpty &&
            ex.idealResponse.trim().isNotEmpty) {
          final exists = _trainingExamples.any(
            (e) => e.prompt.toLowerCase() == ex.prompt.toLowerCase(),
          );
          if (!exists) {
            _trainingExamples.add(ex);
          }
        }
      }
      if (_trainingExamples.length > maxTrainingExamples) {
        _trainingExamples.removeRange(
            maxTrainingExamples, _trainingExamples.length);
      }
    }
    final rawProfile = map['behaviorProfile'];
    if (rawProfile is Map) {
      final parsed = Map<String, dynamic>.from(rawProfile);
      final incomingInteractions =
          (parsed['totalInteractions'] as num?)?.toInt() ?? 0;
      if (incomingInteractions >= behaviorProfile.totalInteractions) {
        behaviorProfile.loadFromJson(parsed);
      }
    }
  }

  Map<String, dynamic> toJsonMap() {
    _cache.removeWhere((_, v) => v.isExpired);
    return {
      'memories': _memories.map((m) => m.toJson()).toList(growable: false),
      'trainingExamples':
          _trainingExamples.map((e) => e.toJson()).toList(growable: false),
      'cache': _cache.values.map((c) => c.toJson()).toList(growable: false),
      'behaviorProfile': behaviorProfile.toJson(),
      'totalCacheHits': _totalCacheHits,
      'totalTokensSaved': _totalTokensSaved,
    };
  }

  void loadFromJsonMap(Map<String, dynamic> map) {
    _memories.clear();
    _trainingExamples.clear();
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
    final rawExamples = map['trainingExamples'];
    if (rawExamples is List) {
      for (final item in rawExamples) {
        if (item is Map<String, dynamic>) {
          _trainingExamples.add(AiTrainingExample.fromJson(item));
        } else if (item is Map) {
          _trainingExamples
              .add(AiTrainingExample.fromJson(Map<String, dynamic>.from(item)));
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
    final rawProfile = map['behaviorProfile'];
    if (rawProfile is Map) {
      behaviorProfile.loadFromJson(Map<String, dynamic>.from(rawProfile));
    }
    _totalCacheHits = (map['totalCacheHits'] as num?)?.toInt() ?? 0;
    _totalTokensSaved = (map['totalTokensSaved'] as num?)?.toInt() ?? 0;
  }
}
