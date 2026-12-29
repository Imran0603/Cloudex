import 'dart:math' as math;
import '../models/quiz_learning_model.dart';
import 'learn_intelligence_engine.dart';

/// Canonical definition of each progressive round in the CloudeX Five-Round
/// Learning System (`R1 -> R2 -> R3 -> R4 -> R5 -> Subtopic Mastery`).
class RoundStageSpec {
  final int roundNumber;
  final String purposeId;
  final String titleEn;
  final String titleMs;
  final String difficultyLabel;

  const RoundStageSpec({
    required this.roundNumber,
    required this.purposeId,
    required this.titleEn,
    required this.titleMs,
    required this.difficultyLabel,
  });

  String localizedTitle(bool isMs) => isMs ? titleMs : titleEn;
}

class FiveRoundCompletionDecision {
  final int roundNumber;
  final int scorePercent;
  final int passingThreshold;
  final bool passed;
  final int nextCompletedRounds;
  final bool unlockedNextRound;
  final bool subtopicMastered;

  const FiveRoundCompletionDecision({
    required this.roundNumber,
    required this.scorePercent,
    required this.passingThreshold,
    required this.passed,
    required this.nextCompletedRounds,
    required this.unlockedNextRound,
    required this.subtopicMastered,
  });
}

class FiveRoundValidationFinding {
  final String severity; // 'error' | 'warning'
  final String code;
  final String subtopicCode;
  final int? roundNumber;
  final String message;

  const FiveRoundValidationFinding({
    required this.severity,
    required this.code,
    required this.subtopicCode,
    this.roundNumber,
    required this.message,
  });
}

class SubtopicFiveRoundReport {
  final String subtopicCode;
  final int expectedRounds;
  final int actualRounds;
  final Map<int, int> questionCountByRound;
  final int totalUniqueQuestions;
  final int crossRoundDuplicateCount;
  final List<FiveRoundValidationFinding> findings;

  const SubtopicFiveRoundReport({
    required this.subtopicCode,
    this.expectedRounds = 5,
    required this.actualRounds,
    required this.questionCountByRound,
    required this.totalUniqueQuestions,
    required this.crossRoundDuplicateCount,
    required this.findings,
  });

  bool get isComplete =>
      actualRounds == 5 &&
      crossRoundDuplicateCount == 0 &&
      !findings.any((f) => f.severity == 'error');
}

/// Core runtime engine for the Progressive Five-Round Quiz System.
///
/// Guarantees:
/// 1. Loads dedicated independent round pools (`roundNumber == 1..5`) directly
///    without pulling earlier rounds' questions as duplicates.
/// 2. For legacy BTX v1.0 single-quiz-per-subtopic packages, partitions unique
///    questions into strictly disjoint non-overlapping difficulty slices rather
///    than repeating Round 1 across Rounds 2-5.
/// 3. Injects controlled Duolingo-inspired spaced review (2-4 questions on
///    Subtopic 2+) prioritizing unresolved mistakes from [LearnIntelligenceEngine],
///    explicitly tagged with `isReview: true`, `sourceQuestionId`, and
///    `sourceSubtopicTag`.
/// 4. Enforces configurable round unlocking thresholds (default 80%).
class FiveRoundQuizEngine {
  FiveRoundQuizEngine._();

  static const int totalRoundsPerSubtopic = 5;
  /// Absolute minimum questions per round under the Intelligent Question
  /// Quantity Engine (no universal fixed maximum; counts may vary across R1-R5).
  static const int minQuestionsPerRound = 8;
  static const int defaultPassingThreshold = 70;

  static const List<RoundStageSpec> roundSpecs = [
    RoundStageSpec(
      roundNumber: 1,
      purposeId: 'foundation',
      titleEn: 'Round 1: Basic Foundation',
      titleMs: 'Pusingan 1: Asas Fundamental',
      difficultyLabel: 'Basic',
    ),
    RoundStageSpec(
      roundNumber: 2,
      purposeId: 'conceptual',
      titleEn: 'Round 2: Conceptual Understanding',
      titleMs: 'Pusingan 2: Pemahaman Konsep',
      difficultyLabel: 'Easy-Medium',
    ),
    RoundStageSpec(
      roundNumber: 3,
      purposeId: 'application',
      titleEn: 'Round 3: Application & Practice',
      titleMs: 'Pusingan 3: Aplikasi & Latihan',
      difficultyLabel: 'Medium',
    ),
    RoundStageSpec(
      roundNumber: 4,
      purposeId: 'analysis',
      titleEn: 'Round 4: Analysis & Challenge',
      titleMs: 'Pusingan 4: Analisis & Cabaran',
      difficultyLabel: 'Medium-Hard',
    ),
    RoundStageSpec(
      roundNumber: 5,
      purposeId: 'mastery',
      titleEn: 'Round 5: Mastery & Exam Level',
      titleMs: 'Pusingan 5: Penguasaan & Peperiksaan',
      difficultyLabel: 'Hard-Expert',
    ),
  ];

  static RoundStageSpec specForRound(int roundNumber) {
    final clamped = roundNumber.clamp(1, 5);
    return roundSpecs[clamped - 1];
  }

  static int _difficultyRank(String difficulty) {
    final d = difficulty.trim().toLowerCase();
    if (d.contains('basic') || d.contains('easy')) return 1;
    if (d.contains('medium-hard') || d.contains('medium_hard')) return 3;
    if (d.contains('medium')) return 2;
    if (d.contains('expert') || d.contains('mastery')) return 5;
    if (d.contains('hard')) return 4;
    return 2;
  }

  static bool _matchesSubtopic(String? tag, String subtopicCode) {
    if (tag == null || tag.trim().isEmpty) return false;
    final normTag = tag.trim().toLowerCase();
    final normCode = subtopicCode.trim().toLowerCase();
    return normTag == normCode || normTag.startsWith('$normCode.');
  }

  /// Resolves an independent [LearnQuizAssessment] for [subtopicCode] and
  /// [roundNumber] (1..5), with controlled spaced review for Subtopic 2+.
  static LearnQuizAssessment resolveRoundAssessment({
    required LearnChapter chapter,
    required String nodeKey,
    required String subtopicCode,
    required int subtopicIndex, // 0-based (0 = Subtopic 1, >=1 = Subtopic 2+)
    required int roundNumber, // 1..5
    required bool isMs,
    GamificationConfig baseConfig = const GamificationConfig(),
    List<PreQuizPrimerCard> fallbackPrimerCards = const [],
    LearnIntelligenceEngine? intelligence,
  }) {
    final r = roundNumber.clamp(1, 5);
    final spec = specForRound(r);
    final subAssessments = chapter.assessments
        .where((a) =>
            a.kind != LearnAssessmentKind.chapterTest &&
            _matchesSubtopic(a.targetSubtopic, subtopicCode))
        .toList();

    // 1. First Priority: Dedicated Five-Round BTX quiz matching (subtopicCode, roundNumber)
    final dedicatedRoundQuiz = subAssessments
        .where((a) => a.roundNumber == r)
        .firstOrNull;

    List<QuizQuestion> roundCoreQuestions = [];
    List<QuizQuestion> authoredReviews = [];
    List<PreQuizPrimerCard> primerCards = fallbackPrimerCards;
    int passingThreshold = defaultPassingThreshold;

    if (dedicatedRoundQuiz != null && dedicatedRoundQuiz.questions.isNotEmpty) {
      passingThreshold = dedicatedRoundQuiz.effectivePassingPercentage;
      if (dedicatedRoundQuiz.preQuizCards.isNotEmpty) {
        primerCards = dedicatedRoundQuiz.preQuizCards;
      }
      for (final q in dedicatedRoundQuiz.questions) {
        if (q.isSpacedReviewQuestion) {
          authoredReviews.add(q);
        } else {
          roundCoreQuestions.add(q);
        }
      }
    } else {
      // 2. Check questions tagged explicitly with roundNumber == r across subtopic quizzes
      final allSubQs = <QuizQuestion>[];
      final seenIds = <String>{};
      for (final a in subAssessments) {
        if (a.preQuizCards.isNotEmpty && primerCards == fallbackPrimerCards) {
          primerCards = a.preQuizCards;
        }
        for (final q in a.questions) {
          if (seenIds.add(q.id)) allSubQs.add(q);
        }
      }

      final explicitlyTaggedForRound = allSubQs
          .where((q) => q.roundNumber == r)
          .toList();

      if (explicitlyTaggedForRound.isNotEmpty) {
        for (final q in explicitlyTaggedForRound) {
          if (q.isSpacedReviewQuestion) {
            authoredReviews.add(q);
          } else {
            roundCoreQuestions.add(q);
          }
        }
      } else {
        // 3. Backward-compatible fallback for legacy single-quiz BTX v1.0 packages:
        // Partition unique questions into strictly DISJOINT slices by difficulty
        // (R1 easiest -> R5 hardest) so Round 2 NEVER duplicates Round 1.
        final nonReview = allSubQs
            .where((q) => !q.isSpacedReviewQuestion)
            .toList()
          ..sort((a, b) =>
              _difficultyRank(a.difficulty).compareTo(_difficultyRank(b.difficulty)));

        if (nonReview.isNotEmpty) {
          final bucketSize = (nonReview.length / totalRoundsPerSubtopic).ceil();
          final start = (r - 1) * bucketSize;
          if (start < nonReview.length) {
            final end = math.min(start + bucketSize, nonReview.length);
            roundCoreQuestions = nonReview.sublist(start, end);
          }
        }
      }
    }

    // 4. Controlled Duolingo-Inspired Spaced Review (Subtopic 2+ only, 2-4 Qs)
    final reviewQuestions = <QuizQuestion>[];
    final usedIds = <String>{
      for (final q in roundCoreQuestions) q.id,
    };

    if (subtopicIndex > 0) {
      if (authoredReviews.isNotEmpty) {
        for (final rq in authoredReviews.take(4)) {
          if (usedIds.add(rq.id)) reviewQuestions.add(rq);
        }
      } else {
        final intel = intelligence ?? LearnIntelligenceEngine.instance;
        final mistakeIds =
            intel.unresolvedMistakes.map((m) => m.questionId).toSet();

        // Gather candidate questions strictly from EARLIER subtopics
        final priorPool = <QuizQuestion>[];
        final seenPrior = <String>{};
        for (final a in chapter.assessments) {
          if (a.kind == LearnAssessmentKind.chapterTest) continue;
          final aSub = a.targetSubtopic?.trim() ?? '';
          if (aSub.isEmpty || _matchesSubtopic(aSub, subtopicCode)) continue;
          // Only include subtopics that come before subtopicCode
          if (aSub.compareTo(subtopicCode) < 0) {
            for (final q in a.questions) {
              if (!q.isSpacedReviewQuestion &&
                  !usedIds.contains(q.id) &&
                  seenPrior.add(q.id)) {
                priorPool.add(q);
              }
            }
          }
        }

        // Prioritize previously missed questions first, then spread across rounds
        priorPool.sort((a, b) {
          final aMiss = mistakeIds.contains(a.id) ? 0 : 1;
          final bMiss = mistakeIds.contains(b.id) ? 0 : 1;
          if (aMiss != bMiss) return aMiss.compareTo(bMiss);
          return a.id.compareTo(b.id);
        });

        final targetReviewCount = math.min(3, priorPool.length);
        if (targetReviewCount > 0) {
          // Offset non-mistake picks by roundNumber so each round reviews fresh prior items
          final missed = priorPool.where((q) => mistakeIds.contains(q.id)).toList();
          final fresh = priorPool.where((q) => !mistakeIds.contains(q.id)).toList();
          final ordered = <QuizQuestion>[...missed];
          if (fresh.isNotEmpty) {
            final offset = ((r - 1) * targetReviewCount) % fresh.length;
            ordered.addAll(fresh.sublist(offset));
            ordered.addAll(fresh.sublist(0, offset));
          }
          for (final picked in ordered) {
            if (reviewQuestions.length >= targetReviewCount) break;
            if (usedIds.add(picked.id)) {
              final originSub = picked.subtopicTag ?? 'prior';
              reviewQuestions.add(QuizQuestion(
                id: '${picked.id}_rev_${subtopicCode}_r$r',
                question: picked.question,
                type: picked.type,
                options: picked.options,
                correctOptionIndex: picked.correctOptionIndex,
                correctOptionIndices: picked.correctOptionIndices,
                matchingPairs: picked.matchingPairs,
                isSubjective: picked.isSubjective,
                sampleAnswer: picked.sampleAnswer,
                acceptableAnswers: picked.acceptableAnswers,
                explanation: picked.explanation,
                difficulty: picked.difficulty,
                hint: picked.hint,
                points: picked.points,
                questionLocalized: picked.questionLocalized,
                optionsLocalized: picked.optionsLocalized,
                explanationLocalized: picked.explanationLocalized,
                hintLocalized: picked.hintLocalized,
                rubric: picked.rubric,
                numericTolerance: picked.numericTolerance,
                sourceReference: picked.sourceReference,
                unit: picked.unit,
                canonicalTypeId: picked.canonicalTypeId,
                interactionData: {
                  ...?picked.interactionData,
                  'isReview': true,
                  'sourceQuestionId': picked.id,
                  'sourceSubtopicTag': originSub,
                },
                learningObjective: picked.learningObjective,
                conceptTested: picked.conceptTested,
                skillTested: picked.skillTested,
                questionPattern: 'spaced_review',
                cognitiveLevel: picked.cognitiveLevel,
                verificationStatus: picked.verificationStatus,
                subtopicTag: subtopicCode,
                isReview: true,
                roundNumber: r,
                sourceQuestionId: picked.id,
                sourceSubtopicTag: originSub,
                estimatedTimeSeconds: picked.estimatedTimeSeconds,
                marks: picked.marks,
              ));
            }
          }
        }
      }
    }

    final finalQuestions = <QuizQuestion>[
      ...reviewQuestions,
      ...roundCoreQuestions,
    ];

    return LearnQuizAssessment(
      id: dedicatedRoundQuiz?.id ?? '${nodeKey}_r$r',
      title: dedicatedRoundQuiz?.title ??
          '$subtopicCode · ${spec.localizedTitle(isMs)}',
      description: dedicatedRoundQuiz?.description ??
          (isMs
              ? 'Pusingan $r/5 (${spec.difficultyLabel}) · ${finalQuestions.length} soalan bebas'
              : 'Round $r/5 (${spec.difficultyLabel}) · ${finalQuestions.length} independent questions'),
      kind: LearnAssessmentKind.interactiveQuiz,
      questions: finalQuestions,
      preQuizCards: primerCards,
      targetSubtopic: subtopicCode,
      roundNumber: r,
      roundPurpose: spec.purposeId,
      passingThreshold: passingThreshold,
      learningObjectives: dedicatedRoundQuiz?.learningObjectives ?? const [],
      config: baseConfig.copyWith(
        randomizeQuestions: false,
        passingPercentage: passingThreshold,
      ),
    );
  }

  /// Evaluates whether a student passed the current round and unlocks the next.
  /// Failing a round NEVER falsely increments `completedRounds`.
  static FiveRoundCompletionDecision evaluateRoundCompletion({
    required int currentCompletedRounds,
    required int attemptedRoundNumber,
    required int scorePercent,
    int passingThreshold = defaultPassingThreshold,
  }) {
    final passed = scorePercent >= passingThreshold;
    int nextCompleted = currentCompletedRounds.clamp(0, totalRoundsPerSubtopic);
    bool unlockedNext = false;
    if (passed && attemptedRoundNumber > nextCompleted) {
      nextCompleted = attemptedRoundNumber.clamp(0, totalRoundsPerSubtopic);
      unlockedNext = nextCompleted < totalRoundsPerSubtopic;
    }
    return FiveRoundCompletionDecision(
      roundNumber: attemptedRoundNumber,
      scorePercent: scorePercent,
      passingThreshold: passingThreshold,
      passed: passed,
      nextCompletedRounds: nextCompleted,
      unlockedNextRound: unlockedNext,
      subtopicMastered: nextCompleted >= totalRoundsPerSubtopic,
    );
  }

  /// Strict Validation Engine for Five-Round BTX chapters:
  /// verifies 5 rounds per subtopic, >= 8 questions/round (no universal fixed
  /// maximum), ZERO cross-round duplication, and flags superficial numerical
  /// variations within a round.
  static List<SubtopicFiveRoundReport> auditChapterFiveRounds(
    LearnChapter chapter, {
    int minPerRound = minQuestionsPerRound,
    int? maxPerRound,
  }) {
    final subCodes = <String>{};
    for (final a in chapter.assessments) {
      if (a.kind != LearnAssessmentKind.chapterTest &&
          a.targetSubtopic != null &&
          a.targetSubtopic!.trim().isNotEmpty) {
        subCodes.add(a.targetSubtopic!.trim());
      }
    }

    final reports = <SubtopicFiveRoundReport>[];
    for (final code in subCodes) {
      final findings = <FiveRoundValidationFinding>[];
      final byRound = <int, LearnQuizAssessment>{};
      for (final a in chapter.assessments) {
        if (a.kind != LearnAssessmentKind.chapterTest &&
            a.targetSubtopic?.trim() == code &&
            a.roundNumber != null) {
          byRound[a.roundNumber!] = a;
        }
      }

      final countMap = <int, int>{};
      final seenIdsAcrossRounds = <String, int>{};
      final seenStemsAcrossRounds = <String, int>{};
      int dupCount = 0;

      for (int r = 1; r <= totalRoundsPerSubtopic; r++) {
        final quiz = byRound[r];
        if (quiz == null) {
          findings.add(FiveRoundValidationFinding(
            severity: 'error',
            code: 'MISSING_ROUND',
            subtopicCode: code,
            roundNumber: r,
            message: 'Subtopic $code is missing Round $r.',
          ));
          continue;
        }
        final qCount = quiz.questions.length;
        countMap[r] = qCount;

        if (qCount < minPerRound) {
          findings.add(FiveRoundValidationFinding(
            severity: 'error',
            code: 'ROUND_UNDER_MIN_QUESTIONS',
            subtopicCode: code,
            roundNumber: r,
            message:
                'Subtopic $code Round $r has $qCount questions (minimum $minPerRound).',
          ));
        } else if (maxPerRound != null && qCount > maxPerRound) {
          findings.add(FiveRoundValidationFinding(
            severity: 'warning',
            code: 'ROUND_OVER_MAX_QUESTIONS',
            subtopicCode: code,
            roundNumber: r,
            message:
                'Subtopic $code Round $r has $qCount questions (maximum $maxPerRound).',
          ));
        }

        final seenNumTemplatesInRound = <String, String>{};
        for (final q in quiz.questions) {
          final numTemplate = q.question
              .toLowerCase()
              .replaceAll(RegExp(r'\d+(\.\d+)?'), '<N>')
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim();
          if (numTemplate.isNotEmpty) {
            final prevId = seenNumTemplatesInRound[numTemplate];
            if (prevId != null && prevId != q.id) {
              findings.add(FiveRoundValidationFinding(
                severity: 'warning',
                code: 'SUPERFICIAL_VARIATION',
                subtopicCode: code,
                roundNumber: r,
                message:
                    'Question ${q.id} in Round $r appears to be a superficial numerical variation of $prevId.',
              ));
            } else {
              seenNumTemplatesInRound[numTemplate] = q.id;
            }
          }

          // Controlled spaced review from an earlier subtopic is permitted
          if (q.isSpacedReviewQuestion &&
              q.sourceSubtopicTag != null &&
              q.sourceSubtopicTag!.trim() != code) {
            continue;
          }

          final prevRoundById = seenIdsAcrossRounds[q.id];
          if (prevRoundById != null) {
            dupCount++;
            findings.add(FiveRoundValidationFinding(
              severity: 'error',
              code: 'CROSS_ROUND_DUPLICATE_ID',
              subtopicCode: code,
              roundNumber: r,
              message:
                  'Question ${q.id} in Round $r duplicates Round $prevRoundById.',
            ));
          } else {
            seenIdsAcrossRounds[q.id] = r;
          }

          final normStem = q.question
              .toLowerCase()
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim();
          if (normStem.isNotEmpty) {
            final prevRoundByStem = seenStemsAcrossRounds[normStem];
            if (prevRoundByStem != null) {
              dupCount++;
              findings.add(FiveRoundValidationFinding(
                severity: 'error',
                code: 'CROSS_ROUND_DUPLICATE_STEM',
                subtopicCode: code,
                roundNumber: r,
                message:
                    'Question ${q.id} in Round $r repeats question wording from Round $prevRoundByStem.',
              ));
            } else {
              seenStemsAcrossRounds[normStem] = r;
            }
          }
        }
      }

      reports.add(SubtopicFiveRoundReport(
        subtopicCode: code,
        actualRounds: byRound.length,
        questionCountByRound: countMap,
        totalUniqueQuestions: seenIdsAcrossRounds.length,
        crossRoundDuplicateCount: dupCount,
        findings: findings,
      ));
    }
    return reports;
  }
}
