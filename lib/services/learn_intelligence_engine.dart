import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/quiz_learning_model.dart';
import 'cloudex_ai_hub.dart';

/// Transparent, multi-stage mastery progression (never marks a topic mastered
/// merely because the student opened a screen).
enum LearnMasteryStage {
  unseen,
  viewed,
  attempted,
  practiced,
  mastered,
}

/// Configurable spaced-review intervals (in days).
/// Intentionally configurable rather than claiming a single fixed schedule is
/// universally optimal for every learner and subject.
class SpacedReviewScheduleConfig {
  final List<int> intervalDays;
  final double masteryAccuracyThreshold;

  const SpacedReviewScheduleConfig({
    this.intervalDays = const [1, 3, 7, 14, 30],
    this.masteryAccuracyThreshold = 80.0,
  });

  DateTime computeNextReview({
    required DateTime from,
    required int consecutiveCorrectCount,
  }) {
    if (intervalDays.isEmpty) return from.add(const Duration(days: 1));
    final idx = consecutiveCorrectCount.clamp(0, intervalDays.length - 1);
    return from.add(Duration(days: intervalDays[idx]));
  }
}

/// Rich Mistake Notebook entry recording attempts, concept weakness, hints,
/// student answer vs correct answer, and spaced-review scheduling.
class MistakeNotebookEntry {
  final String questionId;
  final String courseId;
  final String chapterId;
  final String? subtopicTag;
  final String? conceptTested;
  final String questionPrompt;
  final String lastStudentAnswer;
  final String correctAnswerSummary;
  final String explanation;
  final int wrongAttempts;
  final int correctAttempts;
  final int consecutiveCorrect;
  final int hintUsageCount;
  final DateTime lastAttemptAt;
  final DateTime nextRecommendedReviewAt;

  const MistakeNotebookEntry({
    required this.questionId,
    required this.courseId,
    required this.chapterId,
    this.subtopicTag,
    this.conceptTested,
    required this.questionPrompt,
    required this.lastStudentAnswer,
    required this.correctAnswerSummary,
    required this.explanation,
    this.wrongAttempts = 1,
    this.correctAttempts = 0,
    this.consecutiveCorrect = 0,
    this.hintUsageCount = 0,
    required this.lastAttemptAt,
    required this.nextRecommendedReviewAt,
  });

  bool get isMastered => consecutiveCorrect >= 2;
  bool isDueForReview([DateTime? now]) =>
      !isMastered && !(now ?? DateTime.now()).isBefore(nextRecommendedReviewAt);

  MistakeNotebookEntry copyWith({
    String? lastStudentAnswer,
    int? wrongAttempts,
    int? correctAttempts,
    int? consecutiveCorrect,
    int? hintUsageCount,
    DateTime? lastAttemptAt,
    DateTime? nextRecommendedReviewAt,
  }) {
    return MistakeNotebookEntry(
      questionId: questionId,
      courseId: courseId,
      chapterId: chapterId,
      subtopicTag: subtopicTag,
      conceptTested: conceptTested,
      questionPrompt: questionPrompt,
      lastStudentAnswer: lastStudentAnswer ?? this.lastStudentAnswer,
      correctAnswerSummary: correctAnswerSummary,
      explanation: explanation,
      wrongAttempts: wrongAttempts ?? this.wrongAttempts,
      correctAttempts: correctAttempts ?? this.correctAttempts,
      consecutiveCorrect: consecutiveCorrect ?? this.consecutiveCorrect,
      hintUsageCount: hintUsageCount ?? this.hintUsageCount,
      lastAttemptAt: lastAttemptAt ?? this.lastAttemptAt,
      nextRecommendedReviewAt:
          nextRecommendedReviewAt ?? this.nextRecommendedReviewAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'questionId': questionId,
        'courseId': courseId,
        'chapterId': chapterId,
        if (subtopicTag != null) 'subtopicTag': subtopicTag,
        if (conceptTested != null) 'conceptTested': conceptTested,
        'questionPrompt': questionPrompt,
        'lastStudentAnswer': lastStudentAnswer,
        'correctAnswerSummary': correctAnswerSummary,
        'explanation': explanation,
        'wrongAttempts': wrongAttempts,
        'correctAttempts': correctAttempts,
        'consecutiveCorrect': consecutiveCorrect,
        'hintUsageCount': hintUsageCount,
        'lastAttemptAt': lastAttemptAt.toIso8601String(),
        'nextRecommendedReviewAt': nextRecommendedReviewAt.toIso8601String(),
      };

  factory MistakeNotebookEntry.fromJson(Map<String, dynamic> j) =>
      MistakeNotebookEntry(
        questionId: (j['questionId'] ?? '').toString(),
        courseId: (j['courseId'] ?? '').toString(),
        chapterId: (j['chapterId'] ?? '').toString(),
        subtopicTag: j['subtopicTag']?.toString(),
        conceptTested: j['conceptTested']?.toString(),
        questionPrompt: (j['questionPrompt'] ?? '').toString(),
        lastStudentAnswer: (j['lastStudentAnswer'] ?? '').toString(),
        correctAnswerSummary: (j['correctAnswerSummary'] ?? '').toString(),
        explanation: (j['explanation'] ?? '').toString(),
        wrongAttempts: (j['wrongAttempts'] as num?)?.toInt() ?? 1,
        correctAttempts: (j['correctAttempts'] as num?)?.toInt() ?? 0,
        consecutiveCorrect: (j['consecutiveCorrect'] as num?)?.toInt() ?? 0,
        hintUsageCount: (j['hintUsageCount'] as num?)?.toInt() ?? 0,
        lastAttemptAt: DateTime.tryParse((j['lastAttemptAt'] ?? '').toString()) ??
            DateTime.now(),
        nextRecommendedReviewAt: DateTime.tryParse(
                (j['nextRecommendedReviewAt'] ?? '').toString()) ??
            DateTime.now(),
      );
}

class SubtopicMasterySummary {
  final String subtopicKey;
  final bool notesViewed;
  final int questionsAttempted;
  final int questionsCorrect;
  final int unresolvedMistakes;
  final LearnMasteryStage stage;

  const SubtopicMasterySummary({
    required this.subtopicKey,
    required this.notesViewed,
    required this.questionsAttempted,
    required this.questionsCorrect,
    required this.unresolvedMistakes,
    required this.stage,
  });

  double get accuracyPercent =>
      questionsAttempted == 0 ? 0.0 : (questionsCorrect / questionsAttempted) * 100.0;
}

/// Persistent Learning Intelligence Engine managing Mistake Notebook,
/// Spaced Review scheduling, and transparent Mastery calculation.
class LearnIntelligenceEngine extends ChangeNotifier {
  LearnIntelligenceEngine._();
  static final LearnIntelligenceEngine instance = LearnIntelligenceEngine._();

  static const _prefsKey = 'cloudex_learn_intelligence_v1';

  SpacedReviewScheduleConfig config = const SpacedReviewScheduleConfig();
  final Map<String, MistakeNotebookEntry> _mistakes = {};
  final Set<String> _viewedSubtopics = {};
  final Map<String, int> _subtopicAttempts = {};
  final Map<String, int> _subtopicCorrect = {};
  bool _loaded = false;

  List<MistakeNotebookEntry> get allMistakes =>
      _mistakes.values.toList()
        ..sort((a, b) => b.lastAttemptAt.compareTo(a.lastAttemptAt));

  List<MistakeNotebookEntry> get unresolvedMistakes =>
      allMistakes.where((m) => !m.isMastered).toList();

  List<MistakeNotebookEntry> dueForReview([DateTime? now]) =>
      allMistakes.where((m) => m.isDueForReview(now)).toList();

  Map<String, int> get weakConceptCounts {
    final counts = <String, int>{};
    for (final m in unresolvedMistakes) {
      final key = (m.conceptTested?.trim().isNotEmpty == true)
          ? m.conceptTested!.trim()
          : (m.subtopicTag?.trim().isNotEmpty == true
              ? 'Subtopic ${m.subtopicTag}'
              : 'General');
      counts[key] = (counts[key] ?? 0) + m.wrongAttempts;
    }
    return counts;
  }

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        final mList = decoded['mistakes'] as List? ?? const [];
        for (final item in mList.whereType<Map<String, dynamic>>()) {
          final entry = MistakeNotebookEntry.fromJson(item);
          if (entry.questionId.isNotEmpty) {
            _mistakes[entry.questionId] = entry;
          }
        }
        final viewed = decoded['viewedSubtopics'] as List? ?? const [];
        _viewedSubtopics.addAll(viewed.map((e) => e.toString()));
        final att = decoded['subtopicAttempts'] as Map? ?? const {};
        att.forEach((k, v) => _subtopicAttempts[k.toString()] = (v as num).toInt());
        final cor = decoded['subtopicCorrect'] as Map? ?? const {};
        cor.forEach((k, v) => _subtopicCorrect[k.toString()] = (v as num).toInt());
      }
    } catch (e) {
      debugPrint('LearnIntelligenceEngine load warning: $e');
    }
    notifyListeners();
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefsKey,
        jsonEncode({
          'mistakes': _mistakes.values.map((e) => e.toJson()).toList(),
          'viewedSubtopics': _viewedSubtopics.toList(),
          'subtopicAttempts': _subtopicAttempts,
          'subtopicCorrect': _subtopicCorrect,
        }),
      );
    } catch (e) {
      debugPrint('LearnIntelligenceEngine persist warning: $e');
    }
    notifyListeners();
  }

  Future<void> markSubtopicViewed(String subtopicKey) async {
    if (subtopicKey.trim().isEmpty) return;
    _viewedSubtopics.add(subtopicKey.trim());
    await _persist();
  }

  /// Records a student's answer attempt for transparent mastery & spaced review.
  Future<void> recordQuestionOutcome({
    required QuizQuestion question,
    required String courseId,
    required String chapterId,
    required bool isCorrect,
    required String studentAnswer,
    bool usedHint = false,
    DateTime? now,
  }) async {
    final ts = now ?? DateTime.now();
    final subKey = '${chapterId}::${question.subtopicTag ?? 'general'}';
    _subtopicAttempts[subKey] = (_subtopicAttempts[subKey] ?? 0) + 1;
    if (isCorrect) {
      _subtopicCorrect[subKey] = (_subtopicCorrect[subKey] ?? 0) + 1;
    }

    final existing = _mistakes[question.id];
    if (!isCorrect) {
      final correctSummary = question.options.isNotEmpty &&
              question.correctOptionIndex >= 0 &&
              question.correctOptionIndex < question.options.length
          ? question.options[question.correctOptionIndex]
          : question.sampleAnswer;

      _mistakes[question.id] = existing == null
          ? MistakeNotebookEntry(
              questionId: question.id,
              courseId: courseId,
              chapterId: chapterId,
              subtopicTag: question.subtopicTag,
              conceptTested: question.conceptTested,
              questionPrompt: question.question,
              lastStudentAnswer: studentAnswer,
              correctAnswerSummary: correctSummary,
              explanation: question.explanation,
              wrongAttempts: 1,
              correctAttempts: 0,
              consecutiveCorrect: 0,
              hintUsageCount: usedHint ? 1 : 0,
              lastAttemptAt: ts,
              nextRecommendedReviewAt: config.computeNextReview(
                from: ts,
                consecutiveCorrectCount: 0,
              ),
            )
          : existing.copyWith(
              lastStudentAnswer: studentAnswer,
              wrongAttempts: existing.wrongAttempts + 1,
              consecutiveCorrect: 0,
              hintUsageCount: existing.hintUsageCount + (usedHint ? 1 : 0),
              lastAttemptAt: ts,
              nextRecommendedReviewAt: config.computeNextReview(
                from: ts,
                consecutiveCorrectCount: 0,
              ),
            );
    } else if (existing != null) {
      final nextStreak = usedHint ? existing.consecutiveCorrect : existing.consecutiveCorrect + 1;
      _mistakes[question.id] = existing.copyWith(
        lastStudentAnswer: studentAnswer,
        correctAttempts: existing.correctAttempts + 1,
        consecutiveCorrect: nextStreak,
        hintUsageCount: existing.hintUsageCount + (usedHint ? 1 : 0),
        lastAttemptAt: ts,
        nextRecommendedReviewAt: config.computeNextReview(
          from: ts,
          consecutiveCorrectCount: nextStreak,
        ),
      );
    }

    await _persist();
  }

  /// Computes transparent mastery stage for a subtopic based strictly on
  /// recorded activity (never inflated by simply opening a lesson).
  SubtopicMasterySummary evaluateSubtopicMastery({
    required String chapterId,
    required String subtopicTag,
  }) {
    final key = '$chapterId::$subtopicTag';
    final viewed = _viewedSubtopics.contains(key);
    final attempts = _subtopicAttempts[key] ?? 0;
    final correct = _subtopicCorrect[key] ?? 0;
    final unresolved = unresolvedMistakes
        .where((m) => m.chapterId == chapterId && m.subtopicTag == subtopicTag)
        .length;
    final acc = attempts == 0 ? 0.0 : (correct / attempts) * 100.0;

    final LearnMasteryStage stage;
    if (attempts >= 4 &&
        acc >= config.masteryAccuracyThreshold &&
        unresolved == 0) {
      stage = LearnMasteryStage.mastered;
    } else if (attempts >= 2 && acc >= 60.0) {
      stage = LearnMasteryStage.practiced;
    } else if (attempts > 0) {
      stage = LearnMasteryStage.attempted;
    } else if (viewed) {
      stage = LearnMasteryStage.viewed;
    } else {
      stage = LearnMasteryStage.unseen;
    }

    return SubtopicMasterySummary(
      subtopicKey: key,
      notesViewed: viewed,
      questionsAttempted: attempts,
      questionsCorrect: correct,
      unresolvedMistakes: unresolved,
      stage: stage,
    );
  }

  @visibleForTesting
  void resetForTesting() {
    _mistakes.clear();
    _viewedSubtopics.clear();
    _subtopicAttempts.clear();
    _subtopicCorrect.clear();
  }
}

/// BTX Validation Engine 2.0: Pedagogical quality, anti-duplicate, source
/// fidelity, math verification status, and chapter examination coverage auditor.
class BtxQualityFinding {
  final String severity; // 'error' | 'warning' | 'info'
  final String code;
  final String message;

  const BtxQualityFinding({
    required this.severity,
    required this.code,
    required this.message,
  });
}

class BtxQualityAuditReport {
  final List<BtxQualityFinding> findings;
  final int totalQuestions;
  final int duplicateQuestionCount;
  final int needsReviewCount;
  final int chapterTestCount;
  final int taggedContentOriginBlocks;
  final int totalNoteBlocks;

  const BtxQualityAuditReport({
    required this.findings,
    required this.totalQuestions,
    required this.duplicateQuestionCount,
    required this.needsReviewCount,
    required this.chapterTestCount,
    required this.taggedContentOriginBlocks,
    required this.totalNoteBlocks,
  });

  bool get hasErrors => findings.any((f) => f.severity == 'error');
}

class BtxQualityAuditor {
  BtxQualityAuditor._();

  static BtxQualityAuditReport auditCourse(LearningTopic course) {
    final findings = <BtxQualityFinding>[];
    final seenStems = <String>{};
    int totalQ = 0;
    int dupCount = 0;
    int needsReview = 0;
    int chapterTests = 0;
    int taggedOrigin = 0;
    int totalBlocks = 0;

    for (final ch in course.chapters) {
      totalBlocks += ch.noteBlocks.length;
      for (final b in ch.noteBlocks) {
        if (b.contentOrigin != null && b.contentOrigin!.trim().isNotEmpty) {
          taggedOrigin++;
        }
      }

      final hasChapterTest = ch.assessments
          .any((a) => a.kind == LearnAssessmentKind.chapterTest);
      if (hasChapterTest) {
        chapterTests++;
      } else {
        findings.add(BtxQualityFinding(
          severity: 'warning',
          code: 'MISSING_CHAPTER_TEST',
          message:
              'Chapter ${ch.number} (${ch.title}) has no dedicated chapterTest assessment.',
        ));
      }

      for (final quiz in ch.assessments) {
        for (final q in quiz.questions) {
          totalQ++;
          final normStem = q.question
              .toLowerCase()
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim();
          if (normStem.isNotEmpty && !seenStems.add(normStem)) {
            dupCount++;
            findings.add(BtxQualityFinding(
              severity: 'warning',
              code: 'DUPLICATE_QUESTION',
              message: 'Duplicate question detected (${q.id}) in ${quiz.id}.',
            ));
          }

          if (!q.isSubjective &&
              q.options.isNotEmpty &&
              (q.effectiveCanonicalTypeId == 'multiple_choice' ||
                  q.effectiveCanonicalTypeId == 'true_false') &&
              (q.correctOptionIndex < 0 ||
                  q.correctOptionIndex >= q.options.length)) {
            findings.add(BtxQualityFinding(
              severity: 'error',
              code: 'INVALID_CORRECT_OPTION_INDEX',
              message:
                  'Question ${q.id} has invalid correctOptionIndex=${q.correctOptionIndex} for ${q.options.length} options.',
            ));
          }

          if (q.verificationStatus == 'needs_review') {
            needsReview++;
            findings.add(BtxQualityFinding(
              severity: 'info',
              code: 'NEEDS_REVIEW',
              message:
                  'Question ${q.id} is flagged needs_review (unclear source or diagram value).',
            ));
          }
        }
      }
    }

    return BtxQualityAuditReport(
      findings: findings,
      totalQuestions: totalQ,
      duplicateQuestionCount: dupCount,
      needsReviewCount: needsReview,
      chapterTestCount: chapterTests,
      taggedContentOriginBlocks: taggedOrigin,
      totalNoteBlocks: totalBlocks,
    );
  }
}

/// Shared CloudeX Learn AI Teacher Assistant.
/// Consumes ONLY the centralized [CloudexAiHub.instance.core] SDK — zero
/// duplicate provider integrations or local API key handling.
class LearnAiTeacherService {
  LearnAiTeacherService._();

  static Future<String> explainConcept({
    required String courseTitle,
    required String chapterTitle,
    required String subtopicOrConcept,
    required String sourceContext,
    required String studentQuestion,
    String langCode = 'en',
  }) async {
    await CloudexAiHub.instance.ensureInitialized();
    final langInstruction = langCode == 'ms'
        ? 'Reply in natural Bahasa Melayu Malaysia (DBP standard, keep technical English terms cleanly).'
        : 'Reply in clear, student-friendly English.';

    final res = await CloudexAiHub.instance.core.generateText(
      productId: 'cloudearn',
      taskId: 'ai_teacher_explain',
      systemPrompt:
          'You are the CloudeX Learn AI Teacher Assistant. '
          'Strictly separate [Source Content] (from the course material provided) from [Teacher Explanation] (your supplementary analogy or step-by-step scaffolding). '
          'Never invent lecturer exam promises. Wrap mathematical formulas in \$...\$ or \$\$...\$\$. $langInstruction',
      prompt:
          'Course: $courseTitle\nChapter: $chapterTitle\nTopic: $subtopicOrConcept\n\n'
          'Course Material Excerpt:\n$sourceContext\n\n'
          'Student Question:\n$studentQuestion',
      temperature: 0.3,
      maxOutputTokens: 1200,
    );
    return res.text;
  }

  static Future<String> explainMistake({
    required MistakeNotebookEntry mistake,
    String langCode = 'en',
  }) async {
    await CloudexAiHub.instance.ensureInitialized();
    final langInstruction = langCode == 'ms'
        ? 'Reply in natural Bahasa Melayu Malaysia (DBP standard).'
        : 'Reply in clear, encouraging English.';

    final res = await CloudexAiHub.instance.core.generateText(
      productId: 'cloudearn',
      taskId: 'ai_teacher_mistake_review',
      systemPrompt:
          'You are the CloudeX Learn AI Teacher Assistant diagnosing a student mistake. '
          'Explain: (1) why the student answer was wrong, (2) the exact misconception, (3) step-by-step correct reasoning, and (4) one quick check trick. $langInstruction',
      prompt:
          'Question: ${mistake.questionPrompt}\n'
          'Student Answer: ${mistake.lastStudentAnswer}\n'
          'Correct Answer: ${mistake.correctAnswerSummary}\n'
          'Reference Explanation: ${mistake.explanation}',
      temperature: 0.25,
      maxOutputTokens: 900,
    );
    return res.text;
  }
}
