import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cloudex/models/quiz_learning_model.dart';
import 'package:cloudex/services/btx_prompt_library_service.dart';
import 'package:cloudex/services/learn_intelligence_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    LearnIntelligenceEngine.instance.resetForTesting();
  });

  group('BTX v1.0 Backward Compatibility & v7.0.0 Schema Extensions', () {
    test('parses legacy BTX v1.0 StudyNoteBlock & QuizQuestion without new fields',
        () {
      final legacyBlock = StudyNoteBlock.fromJson({
        'id': 'b1',
        'type': 'definition',
        'title': 'Legacy Title',
        'content': 'Legacy content',
      });
      expect(legacyBlock.contentOrigin, isNull);
      expect(legacyBlock.sourceReference, isNull);

      final legacyQ = QuizQuestion.fromJson({
        'id': 'q1',
        'type': 'multiple_choice',
        'question': 'What is 2 + 2?',
        'options': ['3', '4', '5', '6'],
        'correctOptionIndex': 1,
        'explanation': '2 + 2 = 4',
      });
      expect(legacyQ.learningObjective, isNull);
      expect(legacyQ.cognitiveLevel, isNull);
      expect(legacyQ.isReview, isFalse);
      expect(legacyQ.correctOptionIndex, 1);
    });

    test('round-trips v7.0.0 Source Fidelity and Pedagogical Metadata fields', () {
      final block = StudyNoteBlock.fromJson({
        'id': 'ch4_s1_b2',
        'type': 'equation',
        'stepTag': '4.1',
        'contentOrigin': 'source_content',
        'sourceReference': 'Slide 4, Eq (4.1)',
        'title': {'en': 'Power Rule', 'ms': 'Peraturan Kuasa'},
        'content': {'en': r'$$\frac{d}{dx}(x^n)=nx^{n-1}$$'},
      });
      expect(block.contentOrigin, 'source_content');
      expect(block.sourceReference, 'Slide 4, Eq (4.1)');
      expect(block.toJson()['contentOrigin'], 'source_content');
      expect(block.toJson()['sourceReference'], 'Slide 4, Eq (4.1)');

      final q = QuizQuestion.fromJson({
        'id': 'ch4_s2_q1',
        'subtopicTag': '4.2',
        'isReview': true,
        'type': 'multiple_choice',
        'difficulty': 'medium',
        'cognitiveLevel': 'application',
        'learningObjective': 'Apply power rule to polynomials',
        'conceptTested': 'Power Rule',
        'skillTested': 'Differentiation',
        'questionPattern': 'direct_computation',
        'sourceReference': 'Slide 6',
        'estimatedTimeSeconds': 45,
        'marks': 2,
        'verificationStatus': 'verified',
        'question': 'Differentiate 5x^4',
        'options': ['20x^3', '5x^3', '20x^4', '4x^3'],
        'correctOptionIndex': 0,
        'explanation': '5*4*x^3 = 20x^3',
      });
      expect(q.subtopicTag, '4.2');
      expect(q.isReview, isTrue);
      expect(q.cognitiveLevel, 'application');
      expect(q.learningObjective, 'Apply power rule to polynomials');
      expect(q.conceptTested, 'Power Rule');
      expect(q.marks, 2);
      expect(q.estimatedTimeSeconds, 45);
      expect(q.verificationStatus, 'verified');
      expect(q.toJson()['verificationStatus'], 'verified');
    });
  });

  group('BTX Validation Engine 2.0 (BtxQualityAuditor)', () {
    test('detects missing chapterTest, duplicate questions, and invalid correctOptionIndex',
        () {
      final course = LearningTopic(
        id: 'test_math',
        courseCode: 'IMQ11103',
        title: 'Engineering Mathematics',
        category: 'Mathematics',
        summary: 'Test summary',
        videoUrl: '',
        videoDuration: '10m',
        keyNotes: const [],
        questions: const [],
        chapters: [
          LearnChapter(
            id: 'ch_4',
            number: 4,
            title: 'Chapter 4: Differentiation',
            noteBlocks: const [
              StudyNoteBlock(
                id: 'b1',
                type: StudyNoteBlockType.definition,
                contentOrigin: 'source_content',
                title: 'Intro',
                content: 'Body',
              ),
            ],
            assessments: [
              LearnQuizAssessment(
                id: 'ch4_sub1_quiz',
                title: '4.1 Quiz',
                kind: LearnAssessmentKind.interactiveQuiz,
                questions: [
                  const QuizQuestion(
                    id: 'q1',
                    question: 'Differentiate y = 9',
                    options: ['0', '9', '9x', '1'],
                    correctOptionIndex: 0,
                    explanation: 'Constant is 0',
                  ),
                  const QuizQuestion(
                    id: 'q2',
                    question: 'Differentiate y = 9',
                    options: ['0', '9', '9x', '1'],
                    correctOptionIndex: 5, // invalid index
                    verificationStatus: 'needs_review',
                    explanation: 'Duplicate & bad index',
                  ),
                ],
              ),
            ],
          ),
        ],
      );

      final report = BtxQualityAuditor.auditCourse(course);
      expect(report.hasErrors, isTrue);
      expect(report.duplicateQuestionCount, 1);
      expect(report.needsReviewCount, 1);
      expect(report.chapterTestCount, 0);
      expect(report.taggedContentOriginBlocks, 1);
      expect(
        report.findings.any((f) => f.code == 'INVALID_CORRECT_OPTION_INDEX'),
        isTrue,
      );
      expect(
        report.findings.any((f) => f.code == 'MISSING_CHAPTER_TEST'),
        isTrue,
      );
    });
  });

  group('LearnIntelligenceEngine (Mistake Notebook, Spaced Review & Mastery)', () {
    test('tracks mistakes, schedules spaced review, and enforces transparent mastery criteria',
        () async {
      final engine = LearnIntelligenceEngine.instance;
      const q = QuizQuestion(
        id: 'ch4_s1_q2',
        subtopicTag: '4.1',
        conceptTested: 'Negative Index Power Rule',
        question: 'Differentiate 4/x^2',
        options: ['2/x', '-8/x^3', '-8/x', '8/x^3'],
        correctOptionIndex: 1,
        explanation: '4(-2)x^-3 = -8/x^3',
      );

      // Opening notes only -> viewed, NEVER mastered
      await engine.markSubtopicViewed('ch_4::4.1');
      final viewedOnly = engine.evaluateSubtopicMastery(
        chapterId: 'ch_4',
        subtopicTag: '4.1',
      );
      expect(viewedOnly.stage, LearnMasteryStage.viewed);

      final t0 = DateTime(2026, 12, 27, 10, 0);
      await engine.recordQuestionOutcome(
        question: q,
        courseId: 'imq11103',
        chapterId: 'ch_4',
        isCorrect: false,
        studentAnswer: '-8/x',
        now: t0,
      );
      expect(engine.unresolvedMistakes.length, 1);
      expect(engine.weakConceptCounts['Negative Index Power Rule'], 1);
      expect(
        engine.unresolvedMistakes.first.nextRecommendedReviewAt,
        t0.add(const Duration(days: 1)),
      );

      // Two unassisted correct retries resolve the mistake and advance schedule
      for (int i = 0; i < 4; i++) {
        await engine.recordQuestionOutcome(
          question: q,
          courseId: 'imq11103',
          chapterId: 'ch_4',
          isCorrect: true,
          studentAnswer: '-8/x^3',
          now: t0.add(Duration(days: i + 1)),
        );
      }
      expect(engine.unresolvedMistakes, isEmpty);
      final mastered = engine.evaluateSubtopicMastery(
        chapterId: 'ch_4',
        subtopicTag: '4.1',
      );
      expect(mastered.stage, LearnMasteryStage.mastered);
      expect(mastered.accuracyPercent, 80.0);
    });
  });

  group('BTX Creator Prompt Library v7.3.3', () {
    test('exposes v7.3.3 as latest prompt while keeping BTX schema v1.0', () {
      expect(BtxPromptLibraryService.latestPromptVersion, '7.3.3');
      expect(BtxPromptLibraryService.latestPrompt.version, '7.3.3');
      expect(BtxPromptLibraryService.latestPrompt.supportedSchemaVersion, '1.0');
      expect(
        BtxPromptLibraryService.notebookLmShortChatPrompt
            .contains('v7.3.3'),
        isTrue,
      );
    });
  });
}
