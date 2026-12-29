import 'package:cloudex/models/quiz_learning_model.dart';
import 'package:cloudex/play/play_engine_service.dart';
import 'package:cloudex/play/play_game_models.dart';
import 'package:cloudex/play/play_question_bank.dart';
import 'package:cloudex/screens/learn_play_screen.dart';
import 'package:cloudex/screens/learn_quiz_engine_screen.dart';
import 'package:cloudex/services/learn_service.dart';
import 'package:cloudex/theme/learn_design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    PlayEngineService.instance.resetForTest();
    await LearnService.instance.ensureInitialized();
  });

  test('PlayQuestionBank deduplicates by ID and returns empty when filter misses',
      () {
    final bank = PlayQuestionBank(LearnService.instance);
    final all = bank.queryScopedQuestions(scopeId: 'all', shuffle: false);
    expect(all, isNotEmpty);

    final ids = all.map((e) => e.question.id).toSet();
    expect(ids.length, all.length);

    final nonExistent = bank.queryScopedQuestions(
      scopeId: 'non_existent_course_id_999',
      shuffle: false,
    );
    expect(nonExistent, isEmpty);
  });

  test(
      'PlayEngineService blocks duplicate Daily Challenge bonus claims and preserves chapter completion',
      () async {
    final learn = LearnService.instance;
    final play = PlayEngineService.instance;
    await play.ensureInitialized();

    final xpBefore = learn.totalXp;
    final course = learn.activeCourses.first;
    final chapter = course.effectiveChapters.first;

    final record = await learn.recordQuizCompletion(
      courseId: course.id,
      chapterId: chapter.id,
      assessmentId: 'play_daily_test_${DateTime.now().millisecondsSinceEpoch}',
      assessmentTitle: 'Daily Goal Drill',
      correctCount: 5,
      totalQuestions: 5,
      durationSeconds: 45,
      config: const GamificationConfig(
        enableXp: true,
        xpPerCorrectAnswer: 10,
        completionBonusXp: 0,
      ),
      markChapterCompleted: false,
    );

    expect(learn.completedChapterIds.contains(chapter.id), isFalse);

    final firstClaim = await play.recordDailyChallengeResult(
      record,
      configuredBonusXp: 100,
    );
    final xpAfterFirst = learn.totalXp;

    final secondClaim = await play.recordDailyChallengeResult(
      record,
      configuredBonusXp: 100,
    );
    final xpAfterSecond = learn.totalXp;

    expect(firstClaim, isTrue);
    expect(secondClaim, isFalse);
    expect(xpAfterFirst, xpBefore + 50 + 100);
    expect(xpAfterSecond, xpAfterFirst);
    expect(play.isDailyChallengeCompletedToday, isTrue);
  });

  test('PlayEngineService tracks Personal Best and Flashcard revision priority',
      () async {
    final play = PlayEngineService.instance;
    await play.ensureInitialized();

    await play.recordModeCompletion(
      mode: PlayGameMode.timedSprint,
      record: QuizAttemptRecord(
        attemptId: 'sprint_1',
        courseId: 'c1',
        chapterId: 'ch1',
        assessmentId: 'a1',
        assessmentTitle: 'Timed Sprint',
        correctCount: 7,
        totalQuestions: 8,
        scorePercent: 88,
        xpEarned: 200,
        durationSeconds: 70,
        completedAt: DateTime.now(),
      ),
    );
    expect(play.personalBest.timedSprintBestScore, 88);

    const cardA = PlayFlashcardItem(
      id: 'card_a',
      courseId: 'c1',
      subject: 'ENG',
      title: 'Card A',
      content: 'Answer A',
    );
    const cardB = PlayFlashcardItem(
      id: 'card_b',
      courseId: 'c1',
      subject: 'ENG',
      title: 'Card B',
      content: 'Answer B',
    );

    await play.markFlashcardReview(cardA.id, known: true);
    await play.markFlashcardReview(cardB.id, known: false);

    final ordered = play.orderFlashcardsForRevision([cardA, cardB]);
    expect(ordered.first.id, cardB.id);
  });

  test('Mistake Clinic groups saved mistakes referencing original IDs',
      () async {
    final learn = LearnService.instance;
    final bank = PlayQuestionBank(learn);
    final sample = bank.queryScopedQuestions(scopeId: 'all', limit: 1).first;

    await learn.recordMistake(sample.question.id);
    final groups = bank.groupMistakesBySubject(scopeId: 'all');
    expect(groups, isNotEmpty);
    final ids = groups.expand((g) => g.questions.map((q) => q.id)).toList();
    expect(ids.where((id) => id == sample.question.id).length, 1);
  });

  for (final size in [const Size(360, 740), const Size(1024, 768)]) {
    testWidgets(
        'LearnPlayScreen renders without overflow and opens Phase 1 sheets at ${size.width.toInt()}x${size.height.toInt()}',
        (tester) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark().copyWith(
            extensions: const [LearnColors.dark],
          ),
          home: const Scaffold(
            body: SafeArea(child: LearnPlayScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Play'), findsOneWidget);
      expect(find.text('Calculator'), findsOneWidget);
      expect(find.text('Daily Goal Drill'), findsOneWidget);

      final mainScroll = find.byType(Scrollable).first;

      await tester.scrollUntilVisible(
        find.text('Quick Drill'),
        150,
        scrollable: mainScroll,
      );
      expect(find.text('Quick Drill'), findsOneWidget);
      expect(find.text('Timed Sprint'), findsOneWidget);
      expect(find.text('Quiz Duel'), findsOneWidget);
      expect(find.text('Survival'), findsOneWidget);

      await tester.tap(find.text('Quick Drill'));
      await tester.pumpAndSettle();
      expect(find.text('Length'), findsOneWidget);
      Navigator.of(tester.element(find.text('Length'))).pop();
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Explore Interactive Labs'),
        200,
        scrollable: mainScroll,
      );
      expect(find.text('Explore Interactive Labs'), findsOneWidget);
      await tester.tap(find.text('Explore Interactive Labs'));
      await tester.pumpAndSettle();
      expect(find.text('Circuit Builder & Oscilloscope'), findsOneWidget);
      expect(find.text('Logic Gate Lab'), findsOneWidget);
      expect(find.text('CodeLab & Flowchart Studio'), findsOneWidget);
      expect(find.text('Mathematics Workspace'), findsOneWidget);
      Navigator.of(tester.element(find.text('Logic Gate Lab'))).pop();
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('My Performance'),
        200,
        scrollable: mainScroll,
      );
      expect(find.text('Flashcards & Smart Revision'), findsOneWidget);
      expect(find.text('Mistake Clinic'), findsOneWidget);
      expect(find.text('Exam Simulator'), findsOneWidget);
      expect(find.text('My Performance'), findsOneWidget);

      // Verify end-to-end launch into LearnQuizEngineScreen via Quick Drill on ENG-101.
      await tester.scrollUntilVisible(
        find.text('Quick Drill'),
        -160,
        scrollable: mainScroll,
      );
      await tester.ensureVisible(find.text('Quick Drill'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Quick Drill'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('ENG-101').last);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.textContaining('Start Quick Drill'),
        150,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.textContaining('Start Quick Drill'));
      await tester.pumpAndSettle();
      expect(find.byType(LearnQuizEngineScreen), findsOneWidget);
      // Drain LearnService 15s auto-sync debounce timer cleanly for test invariant.
      await tester.pump(const Duration(seconds: 16));
    });
  }
}
