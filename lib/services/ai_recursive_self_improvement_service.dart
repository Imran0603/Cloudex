import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'cloudex_ai_hub.dart';

/// A distilled behavioral / quality rule learned autonomously by the
/// Recursive Self-Improvement (RSI) engine from user interactions & feedback.
class AiRsiRule {
  final String id;
  final String category; // tone | language | accuracy | formatting | tool_use
  final String rule;
  final double confidence; // 0.0 - 1.0
  final int hits;
  final DateTime updatedAt;

  const AiRsiRule({
    required this.id,
    required this.category,
    required this.rule,
    this.confidence = 0.72,
    this.hits = 1,
    required this.updatedAt,
  });

  AiRsiRule copyWith({
    double? confidence,
    int? hits,
    DateTime? updatedAt,
  }) =>
      AiRsiRule(
        id: id,
        category: category,
        rule: rule,
        confidence: (confidence ?? this.confidence).clamp(0.1, 1.0),
        hits: hits ?? this.hits,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'category': category,
        'rule': rule,
        'confidence': confidence,
        'hits': hits,
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory AiRsiRule.fromJson(Map<String, dynamic> j) => AiRsiRule(
        id: (j['id'] ?? '').toString(),
        category: (j['category'] ?? 'accuracy').toString(),
        rule: (j['rule'] ?? '').toString(),
        confidence: ((j['confidence'] as num?)?.toDouble() ?? 0.72).clamp(0.1, 1.0),
        hits: (j['hits'] as num?)?.toInt() ?? 1,
        updatedAt: DateTime.tryParse((j['updatedAt'] ?? '').toString()) ??
            DateTime.now(),
      );
}

/// Objective rubric score produced by the RSI Self-Critique evaluator.
class AiRsiEvaluation {
  final int overallScore; // 0 - 100
  final int languageScore;
  final int groundingScore;
  final int clarityScore;
  final List<String> issues;
  final bool needsRefinement;

  const AiRsiEvaluation({
    required this.overallScore,
    required this.languageScore,
    required this.groundingScore,
    required this.clarityScore,
    required this.issues,
    required this.needsRefinement,
  });
}

/// Advanced Recursive Self-Improvement (RSI) Engine for CloudeX AI.
///
/// Works with BOTH Cloud AI and On-Device Local AI:
/// 1. Evaluates every reply across 3 rubrics (Malaysian Malay fidelity,
///    context grounding, clarity/anti-loop).
/// 2. Triggers bounded self-critique & recursive refinement when quality falls
///    below threshold, logging measurable score gains.
/// 3. Distills high-confidence `AiRsiRule`s from user feedback (thumbs up/down,
///    corrections, and `AiSharedBrain` training pairs) and injects top rules
///    into future system prompts.
/// 4. Mirrors evolved rules into `AiSharedBrain` so they auto-sync via `.pc_vault`.
class AiRecursiveSelfImprovementService {
  AiRecursiveSelfImprovementService._();
  static final AiRecursiveSelfImprovementService instance =
      AiRecursiveSelfImprovementService._();

  static const String _prefsKey = 'cloudex_ai_rsi_state_v1';

  bool _loaded = false;
  bool _enabled = true;
  int _generation = 1;
  int _totalEvaluations = 0;
  int _totalSelfCorrections = 0;
  double _avgQualityScore = 82.0;
  final List<AiRsiRule> _rules = [];

  bool get isEnabled => _enabled;
  int get generation => _generation;
  int get totalEvaluations => _totalEvaluations;
  int get totalSelfCorrections => _totalSelfCorrections;
  double get avgQualityScore => _avgQualityScore;
  List<AiRsiRule> get rules => List.unmodifiable(_rules);

  static final RegExp _indonesianLeakRegex = RegExp(
    r'\b(bisa|membutuhkan|berbicara|nggak|enggak|gimana|kenapa kamu|silakan anda|terima kasih telah|bagaimana saya bisa membantu anda)\b',
    caseSensitive: false,
  );

  static final RegExp _refusalRegex = RegExp(
    r'(tidak boleh baca pdf|cannot read pdf|i cannot access|sebagai model bahasa|as an ai language model)',
    caseSensitive: false,
  );

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          _enabled = decoded['enabled'] != false;
          _generation = (decoded['generation'] as num?)?.toInt() ?? 1;
          _totalEvaluations =
              (decoded['totalEvaluations'] as num?)?.toInt() ?? 0;
          _totalSelfCorrections =
              (decoded['totalSelfCorrections'] as num?)?.toInt() ?? 0;
          _avgQualityScore =
              (decoded['avgQualityScore'] as num?)?.toDouble() ?? 82.0;
          final rawRules = decoded['rules'];
          if (rawRules is List) {
            _rules
              ..clear()
              ..addAll(
                rawRules
                    .whereType<Map>()
                    .map((m) => AiRsiRule.fromJson(Map<String, dynamic>.from(m)))
                    .where((r) => r.rule.trim().isNotEmpty),
              );
          }
        }
      }
      if (_rules.isEmpty) {
        _seedDefaultRules();
      }
    } catch (_) {
      if (_rules.isEmpty) _seedDefaultRules();
    }
  }

  void _seedDefaultRules() {
    final now = DateTime.now();
    _rules.addAll([
      AiRsiRule(
        id: 'rsi_ms_natural',
        category: 'language',
        rule:
            'Gunakan Bahasa Melayu Malaysia semula jadi (boleh, tak, nak, macam mana) dan elak Bahasa Indonesia (bisa, Anda, gimana).',
        confidence: 0.94,
        hits: 5,
        updatedAt: now,
      ),
      AiRsiRule(
        id: 'rsi_grounding',
        category: 'accuracy',
        rule:
            'Jawab terus berdasarkan data web, fail, atau tool yang diberi tanpa mereka-reka fakta.',
        confidence: 0.91,
        hits: 4,
        updatedAt: now,
      ),
      AiRsiRule(
        id: 'rsi_concise',
        category: 'formatting',
        rule:
            'Susun jawapan dengan ringkas, kemas, dan terus kepada isi utama tanpa mukadimah panjang.',
        confidence: 0.86,
        hits: 3,
        updatedAt: now,
      ),
    ]);
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefsKey,
        jsonEncode({
          'enabled': _enabled,
          'generation': _generation,
          'totalEvaluations': _totalEvaluations,
          'totalSelfCorrections': _totalSelfCorrections,
          'avgQualityScore': _avgQualityScore,
          'rules': _rules.map((r) => r.toJson()).toList(),
        }),
      );
    } catch (_) {}
  }

  Future<void> setEnabled(bool value) async {
    await ensureLoaded();
    _enabled = value;
    await _save();
  }

  /// Evaluates a candidate reply objectively across language, grounding & clarity.
  AiRsiEvaluation evaluateReply({
    required String userPrompt,
    required String reply,
    required bool hasGroundedContext,
    required bool isMalayPrompt,
  }) {
    final trimmed = reply.trim();
    final issues = <String>[];
    int langScore = 100;
    int groundScore = 100;
    int clarityScore = 100;

    if (trimmed.isEmpty || trimmed.length < 4) {
      clarityScore -= 65;
      issues.add('Jawapan terlalu pendek atau kosong.');
    }

    if (isMalayPrompt && _indonesianLeakRegex.hasMatch(trimmed)) {
      langScore -= 32;
      issues.add('Terdapat perkataan Bahasa Indonesia; tukar ke BM Malaysia.');
    }

    if (hasGroundedContext && _refusalRegex.hasMatch(trimmed)) {
      groundScore -= 45;
      issues.add('AI menolak walaupun konteks fail/web/tool sudah dibekalkan.');
    }

    // Detect repetition loops (3+ identical lines)
    final lines = trimmed
        .split('\n')
        .map((l) => l.trim().toLowerCase())
        .where((l) => l.length > 12)
        .toList();
    if (lines.length >= 4) {
      final uniqueCount = lines.toSet().length;
      if (uniqueCount < lines.length * 0.65) {
        clarityScore -= 40;
        issues.add('Jawapan berulang-ulang; ringkaskan tanpa pengulangan.');
      }
    }

    // Detect raw leaked control tags
    if (trimmed.contains('[[CX_ACTION:') || trimmed.contains('<|im_start|>')) {
      clarityScore -= 25;
      issues.add('Terdapat tag dalaman yang bocor dalam jawapan.');
    }

    final overall =
        ((langScore * 0.35) + (groundScore * 0.35) + (clarityScore * 0.30))
            .round()
            .clamp(0, 100);

    return AiRsiEvaluation(
      overallScore: overall,
      languageScore: langScore.clamp(0, 100),
      groundingScore: groundScore.clamp(0, 100),
      clarityScore: clarityScore.clamp(0, 100),
      issues: issues,
      needsRefinement: overall < 74 || issues.isNotEmpty,
    );
  }

  /// Builds a concise self-critique prompt for a bounded recursive refinement pass.
  String buildCritiquePrompt({
    required String userPrompt,
    required String draftReply,
    required AiRsiEvaluation eval,
  }) {
    final issueList = eval.issues.map((i) => '- $i').join('\n');
    return 'Semak dan baiki jawapan draf ini supaya lebih tepat, natural dalam Bahasa Melayu Malaysia (atau bahasa pengguna), dan terus menjawab soalan tanpa mengulang.\n'
        'Isu dikesan (Skor ${eval.overallScore}/100):\n$issueList\n\n'
        'Soalan asal: $userPrompt\n\n'
        'Draf jawapan:\n$draftReply\n\n'
        'Berikan HANYA jawapan akhir yang sudah dibaiki:';
  }

  /// Records telemetry for a completed turn (and self-correction gain if refined).
  Future<void> recordEvaluation({
    required AiRsiEvaluation eval,
    bool wasRefined = false,
    int? refinedScore,
  }) async {
    await ensureLoaded();
    _totalEvaluations++;
    final effectiveScore = (refinedScore ?? eval.overallScore).toDouble();
    _avgQualityScore =
        ((_avgQualityScore * 0.85) + (effectiveScore * 0.15)).clamp(0, 100);
    if (wasRefined) {
      _totalSelfCorrections++;
      if (_totalSelfCorrections % 3 == 0) {
        _generation++;
      }
    }
    await _save();
  }

  /// Distills a new improvement rule from user thumbs-down or manual correction.
  Future<AiRsiRule?> learnFromCorrection({
    required String userPrompt,
    required String badReply,
    required String idealReply,
  }) async {
    await ensureLoaded();
    final ideal = idealReply.trim();
    if (ideal.isEmpty) return null;

    String category = 'accuracy';
    String distilled;
    if (_indonesianLeakRegex.hasMatch(badReply) &&
        !_indonesianLeakRegex.hasMatch(ideal)) {
      category = 'language';
      distilled =
          'Gunakan gaya Bahasa Melayu Malaysia seperti "${ideal.length > 60 ? '${ideal.substring(0, 60)}...' : ideal}" dan elak istilah Indonesia.';
    } else if (ideal.length < badReply.length * 0.55) {
      category = 'formatting';
      distilled =
          'Untuk soalan seperti "${userPrompt.length > 48 ? '${userPrompt.substring(0, 48)}...' : userPrompt}", jawab lebih ringkas dan terus kepada maksud.';
    } else {
      distilled =
          'Bila pengguna tanya "${userPrompt.length > 48 ? '${userPrompt.substring(0, 48)}...' : userPrompt}", utamakan jawapan tepat seperti: "${ideal.length > 70 ? '${ideal.substring(0, 70)}...' : ideal}".';
    }

    final rule = await upsertRule(
      category: category,
      ruleText: distilled,
      confidenceBoost: 0.12,
    );
    _generation++;
    await _save();

    // Mirror to AiSharedBrain so it backs up into encrypted .pc_vault automatically
    try {
      await CloudexAiHub.instance.addSharedMemory(
        topic: 'RSI Gen $_generation',
        content: distilled,
        pinned: true,
      );
    } catch (_) {}

    return rule;
  }

  /// Reinforces or weakens active rules based on thumbs up/down feedback.
  Future<void> recordUserFeedback({required bool positive}) async {
    await ensureLoaded();
    final delta = positive ? 0.03 : -0.04;
    for (int i = 0; i < _rules.length; i++) {
      _rules[i] = _rules[i].copyWith(
        confidence: _rules[i].confidence + delta,
        hits: positive ? _rules[i].hits + 1 : _rules[i].hits,
        updatedAt: DateTime.now(),
      );
    }
    if (positive) {
      _avgQualityScore = (_avgQualityScore * 0.92 + 96 * 0.08).clamp(0, 100);
    } else {
      _avgQualityScore = (_avgQualityScore * 0.92 + 55 * 0.08).clamp(0, 100);
    }
    await _save();
  }

  /// Runs a full self-audit over `AiSharedBrain` training examples to evolve rules.
  Future<int> runEvolutionCycle() async {
    await ensureLoaded();
    int evolved = 0;
    try {
      final hub = CloudexAiHub.instance;
      await hub.ensureInitialized();
      final examples = hub.core.sharedBrain.trainingExamples;
      final profile = hub.core.sharedBrain.behaviorProfile;

      if (profile.preferredLanguageLabel.toLowerCase().contains('melayu')) {
        await upsertRule(
          category: 'language',
          ruleText:
              'Pengguna utamakan Bahasa Melayu Malaysia yang santai & jelas.',
          confidenceBoost: 0.08,
        );
        evolved++;
      }
      if (profile.preferredStyleLabel.toLowerCase().contains('ringkas') ||
          profile.preferredStyleLabel.toLowerCase().contains('concise')) {
        await upsertRule(
          category: 'formatting',
          ruleText:
              'Pengguna gemar jawapan pendek, padat, dan berstruktur bullet/jadual.',
          confidenceBoost: 0.08,
        );
        evolved++;
      }
      for (final ex in examples.take(4)) {
        if (ex.source == 'correction' && ex.idealResponse.trim().isNotEmpty) {
          final snippet = ex.idealResponse.trim();
          await upsertRule(
            category: 'accuracy',
            ruleText:
                'Ikut gaya pembetulan pengguna untuk "${ex.prompt.length > 36 ? '${ex.prompt.substring(0, 36)}...' : ex.prompt}": "${snippet.length > 54 ? '${snippet.substring(0, 54)}...' : snippet}".',
            confidenceBoost: 0.06,
          );
          evolved++;
        }
      }
      // Prune very low-confidence rules (keep at most 18 best rules)
      _rules.sort((a, b) => b.confidence.compareTo(a.confidence));
      if (_rules.length > 18) {
        _rules.removeRange(18, _rules.length);
      }
      _generation++;
      await _save();
    } catch (_) {}
    return evolved;
  }

  Future<AiRsiRule> upsertRule({
    required String category,
    required String ruleText,
    double confidenceBoost = 0.06,
  }) async {
    final clean = ruleText.trim();
    final idx = _rules.indexWhere(
      (r) => r.rule.toLowerCase() == clean.toLowerCase(),
    );
    final now = DateTime.now();
    if (idx >= 0) {
      final updated = _rules[idx].copyWith(
        confidence: _rules[idx].confidence + confidenceBoost,
        hits: _rules[idx].hits + 1,
        updatedAt: now,
      );
      _rules[idx] = updated;
      return updated;
    }
    final created = AiRsiRule(
      id: 'rsi_${now.microsecondsSinceEpoch}',
      category: category,
      rule: clean,
      confidence: 0.78,
      hits: 1,
      updatedAt: now,
    );
    _rules.insert(0, created);
    if (_rules.length > 18) {
      _rules.sort((a, b) => b.confidence.compareTo(a.confidence));
      _rules.removeLast();
    }
    await _save();
    return created;
  }

  Future<void> deleteRule(String id) async {
    await ensureLoaded();
    _rules.removeWhere((r) => r.id == id);
    await _save();
  }

  /// Builds a compact, high-signal block of top evolved rules to inject into
  /// system prompts (sized safely for both Local AI & Cloud AI).
  String buildSystemPromptAddendum({required bool compact}) {
    if (!_enabled || _rules.isEmpty) return '';
    final top = [..._rules]
      ..sort((a, b) => b.confidence.compareTo(a.confidence));
    final takeCount = compact ? 3 : 6;
    final lines = top
        .where((r) => r.confidence >= 0.6)
        .take(takeCount)
        .map((r) => '- ${r.rule}')
        .join('\n');
    if (lines.isEmpty) return '';
    return 'Prinsip Evolusi AI (RSI Gen $_generation):\n$lines';
  }
}
