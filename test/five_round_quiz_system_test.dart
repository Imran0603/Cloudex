import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cloudex/models/quiz_learning_model.dart';
import 'package:cloudex/services/five_round_quiz_engine.dart';
import 'package:cloudex/services/learn_intelligence_engine.dart';

LearnQuizAssessment _buildIndependentRound({
  required String subtopicCode,
  required int subIdx,
  required int roundNumber,
  int count = 20,
}) {
  final spec = FiveRoundQuizEngine.specForRound(roundNumber);
  return LearnQuizAssessment(
    id: 'ch4_s${subIdx}_r$roundNumber',
    title: '$subtopicCode ${spec.titleEn}',
    kind: LearnAssessmentKind.interactiveQuiz,
    targetSubtopic: subtopicCode,
    roundNumber: roundNumber,
    roundPurpose: spec.purposeId,
    passingThreshold: 80,
    questions: [
      for (int q = 1; q <= count; q++)
        QuizQuestion(
          id: 'ch4_s${subIdx}_r${roundNumber}_q${q.toString().padLeft(3, '0')}',
          subtopicTag: subtopicCode,
          roundNumber: roundNumber,
          difficulty: spec.difficultyLabel,
          conceptTested: 'Concept_${subIdx}_${roundNumber}_$q',
          learningObjective: 'LO_${subIdx}_$roundNumber',
          question:
              'Subtopic $subtopicCode Round $roundNumber (${spec.purposeId}) independent problem #$q',
          options: const ['A', 'B', 'C', 'D'],
          correctOptionIndex: q % 4,
          explanation: 'Verified solution for $subtopicCode R$roundNumber Q$q',
          verificationStatus: 'verified',
        ),
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    LearnIntelligenceEngine.instance.resetForTesting();
  });

  group('Progressive Five-Round Quiz System (Independent Pools & Spaced Review)',
      () {
    test(
        'loads 5 strictly independent rounds (20 Qs each = 100 unique Qs/subtopic) with ZERO cross-round duplication',
        () {
      final chapter = LearnChapter(
        id: 'ch_4',
        number: 4,
        title: 'Chapter 4: Differentiation',
        subtopics: const ['4.1 Power Rule', '4.2 Logarithmic Derivatives'],
        assessments: [
          for (int r = 1; r <= 5; r++)
            _buildIndependentRound(subtopicCode: '4.1', subIdx: 1, roundNumber: r),
          for (int r = 1; r <= 5; r++)
            _buildIndependentRound(subtopicCode: '4.2', subIdx: 2, roundNumber: r),
        ],
      );

      // Audit confirms both subtopics have 5/5 rounds, 20 Qs/round, 100 unique Qs, 0 duplicates
      final reports = FiveRoundQuizEngine.auditChapterFiveRounds(chapter);
      expect(reports.length, 2);
      for (final rep in reports) {
        expect(rep.isComplete, isTrue);
        expect(rep.actualRounds, 5);
        expect(rep.totalUniqueQuestions, 100);
        expect(rep.crossRoundDuplicateCount, 0);
      }

      // Load Rounds 1..5 for Subtopic 4.1 and verify ZERO overlap between ANY two rounds
      final seenAcrossRounds = <String>{};
      for (int r = 1; r <= 5; r++) {
        final assessment = FiveRoundQuizEngine.resolveRoundAssessment(
          chapter: chapter,
          nodeKey: 'ch4_4.1',
          subtopicCode: '4.1',
          subtopicIndex: 0,
          roundNumber: r,
          isMs: false,
        );
        expect(assessment.roundNumber, r);
        expect(assessment.questions.length, 20);
        for (final q in assessment.questions) {
          expect(
            seenAcrossRounds.add(q.id),
            isTrue,
            reason: 'Round $r must NOT duplicate earlier round question ${q.id}',
          );
        }
      }
      expect(seenAcrossRounds.length, 100);
    });

    test(
        'injects Duolingo-inspired spaced review on Subtopic 2+ prioritizing student mistakes with full provenance',
        () async {
      final chapter = LearnChapter(
        id: 'ch_4',
        number: 4,
        title: 'Chapter 4: Differentiation',
        assessments: [
          for (int r = 1; r <= 5; r++)
            _buildIndependentRound(subtopicCode: '4.1', subIdx: 1, roundNumber: r),
          for (int r = 1; r <= 5; r++)
            _buildIndependentRound(subtopicCode: '4.2', subIdx: 2, roundNumber: r),
        ],
      );

      // Record a real mistake in Subtopic 4.1
      final missedQ = chapter.assessments.first.questions[3];
      await LearnIntelligenceEngine.instance.recordQuestionOutcome(
        question: missedQ,
        courseId: 'imq11103',
        chapterId: 'ch_4',
        isCorrect: false,
        studentAnswer: 'B',
      );

      final sub2Round1 = FiveRoundQuizEngine.resolveRoundAssessment(
        chapter: chapter,
        nodeKey: 'ch4_4.2',
        subtopicCode: '4.2',
        subtopicIndex: 1,
        roundNumber: 1,
        isMs: false,
      );

      final reviewQs =
          sub2Round1.questions.where((q) => q.isSpacedReviewQuestion).toList();
      expect(reviewQs.length, inInclusiveRange(2, 4));
      expect(reviewQs.first.sourceQuestionId, missedQ.id);
      expect(reviewQs.first.sourceSubtopicTag, '4.1');
    });

    test('enforces 80% passing threshold gate before unlocking next round', () {
      // Failing Round 1 with 60% does NOT unlock Round 2
      final failR1 = FiveRoundQuizEngine.evaluateRoundCompletion(
        currentCompletedRounds: 0,
        attemptedRoundNumber: 1,
        scorePercent: 60,
      );
      expect(failR1.passed, isFalse);
      expect(failR1.nextCompletedRounds, 0);
      expect(failR1.unlockedNextRound, isFalse);

      // Passing Round 1 with 85% unlocks Round 2
      final passR1 = FiveRoundQuizEngine.evaluateRoundCompletion(
        currentCompletedRounds: 0,
        attemptedRoundNumber: 1,
        scorePercent: 85,
      );
      expect(passR1.passed, isTrue);
      expect(passR1.nextCompletedRounds, 1);
      expect(passR1.unlockedNextRound, isTrue);
      expect(passR1.subtopicMastered, isFalse);

      // Passing Round 5 achieves Subtopic Mastery
      final passR5 = FiveRoundQuizEngine.evaluateRoundCompletion(
        currentCompletedRounds: 4,
        attemptedRoundNumber: 5,
        scorePercent: 90,
      );
      expect(passR5.passed, isTrue);
      expect(passR5.nextCompletedRounds, 5);
      expect(passR5.subtopicMastered, isTrue);
    });

    test('detects cumulative/copied rounds and under-minimum question counts', () {
      final r1 = _buildIndependentRound(
        subtopicCode: '4.1',
        subIdx: 1,
        roundNumber: 1,
        count: 6, // under minimum 8!
      );
      // Bad Round 2 copies Round 1 questions
      final badR2 = LearnQuizAssessment(
        id: 'ch4_s1_r2',
        title: '4.1 Round 2',
        targetSubtopic: '4.1',
        roundNumber: 2,
        questions: r1.questions,
      );

      final chapter = LearnChapter(
        id: 'ch_4',
        number: 4,
        title: 'Chapter 4',
        assessments: [r1, badR2],
      );

      final reports = FiveRoundQuizEngine.auditChapterFiveRounds(chapter);
      expect(reports.single.isComplete, isFalse);
      expect(reports.single.crossRoundDuplicateCount, greaterThan(0));
      expect(
        reports.single.findings.any((f) => f.code == 'ROUND_UNDER_MIN_QUESTIONS'),
        isTrue,
      );
      expect(
        reports.single.findings.any((f) => f.code == 'MISSING_ROUND'),
        isTrue,
      );
    });

    test('partitions legacy single-quiz BTX v1.0 packages into disjoint slices',
        () {
      final legacyQuiz = LearnQuizAssessment(
        id: 'legacy_4_1',
        title: '4.1 Legacy Quiz',
        targetSubtopic: '4.1',
        questions: [
          for (int i = 1; i <= 15; i++)
            QuizQuestion(
              id: 'leg_q$i',
              subtopicTag: '4.1',
              difficulty: i <= 5 ? 'easy' : (i <= 10 ? 'medium' : 'hard'),
              question: 'Legacy Q$i',
              options: const ['A', 'B', 'C', 'D'],
              correctOptionIndex: 0,
              explanation: 'Exp $i',
            ),
        ],
      );
      final chapter = LearnChapter(
        id: 'ch_4',
        number: 4,
        title: 'Legacy Ch 4',
        assessments: [legacyQuiz],
      );

      final r1Ids = FiveRoundQuizEngine.resolveRoundAssessment(
        chapter: chapter,
        nodeKey: 'ch4_4.1',
        subtopicCode: '4.1',
        subtopicIndex: 0,
        roundNumber: 1,
        isMs: false,
      ).questions.map((q) => q.id).toSet();

      final r2Ids = FiveRoundQuizEngine.resolveRoundAssessment(
        chapter: chapter,
        nodeKey: 'ch4_4.1',
        subtopicCode: '4.1',
        subtopicIndex: 0,
        roundNumber: 2,
        isMs: false,
      ).questions.map((q) => q.id).toSet();

      expect(r1Ids.length, 3);
      expect(r2Ids.length, 3);
      expect(r1Ids.intersection(r2Ids), isEmpty);
    });

    test('supports intelligent variable round counts (>=8, no fixed max) and flags superficial numerical variations', () {
      final variableCounts = [8, 10, 14, 9, 12];
      final rounds = [
        for (int r = 1; r <= 5; r++)
          LearnQuizAssessment(
            id: 'ch4_s1_r$r',
            title: '4.1 Round $r',
            targetSubtopic: '4.1',
            roundNumber: r,
            questions: [
              for (int i = 1; i <= variableCounts[r - 1]; i++)
                QuizQuestion(
                  id: 'var_r${r}_q$i',
                  subtopicTag: '4.1',
                  roundNumber: r,
                  question: 'Distinct skill ${String.fromCharCode(64 + i)} for round $r concept check',
                  options: const ['A', 'B', 'C', 'D'],
                  correctOptionIndex: 0,
                  explanation: 'Exp',
                ),
            ],
          ),
      ];
      final validReport = FiveRoundQuizEngine.auditChapterFiveRounds(
        LearnChapter(id: 'ch_4', number: 4, title: 'Ch 4', assessments: rounds),
      ).single;
      expect(validReport.isComplete, isTrue);

      // Superficial numerical variations within a round trigger SUPERFICIAL_VARIATION warning
      final shallowRound = LearnQuizAssessment(
        id: 'ch4_s2_r1',
        title: '4.2 R1',
        targetSubtopic: '4.2',
        roundNumber: 1,
        questions: [
          for (int i = 2; i <= 9; i++)
            QuizQuestion(
              id: 'sh_q$i',
              subtopicTag: '4.2',
              roundNumber: 1,
              question: 'Differentiate x^$i with respect to x.',
              options: const ['A', 'B', 'C', 'D'],
              correctOptionIndex: 0,
              explanation: 'Exp',
            ),
        ],
      );
      final shallowReport = FiveRoundQuizEngine.auditChapterFiveRounds(
        LearnChapter(id: 'ch_4', number: 4, title: 'Ch 4', assessments: [shallowRound]),
      ).single;
      expect(
        shallowReport.findings.any((f) => f.code == 'SUPERFICIAL_VARIATION'),
        isTrue,
      );
    });
  });
}
