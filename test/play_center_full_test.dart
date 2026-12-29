import 'package:cloudex/models/quiz_learning_model.dart';
import 'package:cloudex/play/labs/circuit_builder_screen.dart';
import 'package:cloudex/play/labs/circuit_solver_engine.dart';
import 'package:cloudex/play/labs/flowchart_puzzle_screen.dart';
import 'package:cloudex/play/labs/logic_gate_lab_screen.dart';
import 'package:cloudex/play/play_engine_service.dart';
import 'package:cloudex/play/play_game_models.dart';
import 'package:cloudex/play/play_question_bank.dart';
import 'package:cloudex/play/screens/play_admin_screen.dart';
import 'package:cloudex/play/screens/play_arcade_arena_screen.dart';
import 'package:cloudex/play/screens/play_exam_simulator_screen.dart';
import 'package:cloudex/play/screens/play_performance_screen.dart';
import 'package:cloudex/play/screens/play_revision_hub_screen.dart';
import 'package:cloudex/screens/learn_play_screen.dart';
import 'package:cloudex/services/learn_service.dart';
import 'package:cloudex/theme/learn_design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _wrap(Widget child) {
  return MaterialApp(
    theme: ThemeData.dark().copyWith(extensions: const [LearnColors.dark]),
    home: child,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    PlayEngineService.instance.resetForTest();
    await LearnService.instance.ensureInitialized();
    await PlayEngineService.instance.ensureInitialized();
  });

  group('Phase 5 CircuitSolver & Logic Gates', () {
    const solver = CircuitSolver();

    test('evaluates safe LED circuit, overload, series, parallel, and faults', () {
      final safe = solver.solve(const [
        CircuitComponentNode(
            id: 'b',
            kind: CircuitComponentKind.battery,
            fromNode: 'VCC',
            toNode: 'GND',
            value: 5),
        CircuitComponentNode(
            id: 'r',
            kind: CircuitComponentKind.resistor,
            fromNode: 'VCC',
            toNode: 'N1',
            value: 220),
        CircuitComponentNode(
            id: 'led',
            kind: CircuitComponentKind.led,
            fromNode: 'N1',
            toNode: 'GND'),
      ]);
      expect(safe.hasClosedLoop, isTrue);
      expect(safe.ledLit, isTrue);
      expect(safe.ledOverloaded, isFalse);
      expect(safe.currentMa, inInclusiveRange(10.0, 20.0));

      final overload = solver.solve(const [
        CircuitComponentNode(
            id: 'b',
            kind: CircuitComponentKind.battery,
            fromNode: 'VCC',
            toNode: 'GND',
            value: 5),
        CircuitComponentNode(
            id: 'r',
            kind: CircuitComponentKind.resistor,
            fromNode: 'VCC',
            toNode: 'N1',
            value: 10),
        CircuitComponentNode(
            id: 'led',
            kind: CircuitComponentKind.led,
            fromNode: 'N1',
            toNode: 'GND'),
      ]);
      expect(overload.ledOverloaded, isTrue);
      expect(overload.ledLit, isFalse);

      final series = solver.solve(const [
        CircuitComponentNode(
            id: 'b',
            kind: CircuitComponentKind.battery,
            fromNode: 'VCC',
            toNode: 'GND',
            value: 10),
        CircuitComponentNode(
            id: 'r1',
            kind: CircuitComponentKind.resistor,
            fromNode: 'VCC',
            toNode: 'N1',
            value: 200),
        CircuitComponentNode(
            id: 'r2',
            kind: CircuitComponentKind.resistor,
            fromNode: 'N1',
            toNode: 'GND',
            value: 200),
      ]);
      expect(series.equivalentResistanceOhm, closeTo(400, 0.1));

      final parallel = solver.solve(const [
        CircuitComponentNode(
            id: 'b',
            kind: CircuitComponentKind.battery,
            fromNode: 'VCC',
            toNode: 'GND',
            value: 10),
        CircuitComponentNode(
            id: 'r1',
            kind: CircuitComponentKind.resistor,
            fromNode: 'VCC',
            toNode: 'GND',
            value: 200),
        CircuitComponentNode(
            id: 'r2',
            kind: CircuitComponentKind.resistor,
            fromNode: 'VCC',
            toNode: 'GND',
            value: 200),
      ]);
      expect(parallel.equivalentResistanceOhm, closeTo(100, 0.1));

      final shortFault = solver.solve(const [
        CircuitComponentNode(
            id: 'b',
            kind: CircuitComponentKind.battery,
            fromNode: 'VCC',
            toNode: 'GND',
            value: 5),
        CircuitComponentNode(
            id: 'w',
            kind: CircuitComponentKind.wire,
            fromNode: 'VCC',
            toNode: 'GND'),
      ]);
      expect(shortFault.isShortCircuit, isTrue);

      final openSw = solver.solve(const [
        CircuitComponentNode(
            id: 'b',
            kind: CircuitComponentKind.battery,
            fromNode: 'VCC',
            toNode: 'GND',
            value: 5),
        CircuitComponentNode(
            id: 'sw',
            kind: CircuitComponentKind.switchSpst,
            fromNode: 'VCC',
            toNode: 'GND',
            closedOrForward: false),
      ]);
      expect(openSw.hasClosedLoop, isFalse);

      final reverseDiode = solver.solve(const [
        CircuitComponentNode(
            id: 'b',
            kind: CircuitComponentKind.battery,
            fromNode: 'VCC',
            toNode: 'GND',
            value: 5),
        CircuitComponentNode(
            id: 'd',
            kind: CircuitComponentKind.diode,
            fromNode: 'VCC',
            toNode: 'GND',
            closedOrForward: false),
      ]);
      expect(reverseDiode.reversePolarityBlocked, isTrue);

      final capDc = solver.solve(const [
        CircuitComponentNode(
            id: 'b',
            kind: CircuitComponentKind.battery,
            fromNode: 'VCC',
            toNode: 'GND',
            value: 5),
        CircuitComponentNode(
            id: 'c',
            kind: CircuitComponentKind.capacitor,
            fromNode: 'VCC',
            toNode: 'GND',
            value: 100),
      ]);
      expect(capDc.capacitorBlockingDc, isTrue);
    });

    test('all 7 logic gate operations match IEEE truth tables', () {
      expect(LogicGateType.and.evaluate(true, false), isFalse);
      expect(LogicGateType.and.evaluate(true, true), isTrue);
      expect(LogicGateType.or.evaluate(false, true), isTrue);
      expect(LogicGateType.not.evaluate(true, false), isFalse);
      expect(LogicGateType.nand.evaluate(true, true), isFalse);
      expect(LogicGateType.nor.evaluate(false, false), isTrue);
      expect(LogicGateType.xor.evaluate(true, false), isTrue);
      expect(LogicGateType.xor.evaluate(true, true), isFalse);
      expect(LogicGateType.xnor.evaluate(false, false), isTrue);
    });
  });

  group('Phase 2, 3 & 6 Engine Systems', () {
    test('mistake repeats, spaced repetition, achievements & role guard', () async {
      final play = PlayEngineService.instance;
      final learn = LearnService.instance;
      final q = PlayQuestionBank(learn).queryScopedQuestions(scopeId: 'all', limit: 1).first;

      await play.incrementMistakeCount(q.question.id);
      await play.incrementMistakeCount(q.question.id);
      expect(play.mistakeRepeatCount(q.question.id), 2);
      await play.clearMistakeMastered(q.question.id);
      expect(learn.mistakeQuestionIds.contains(q.question.id), isFalse);

      await play.markFlashcardReview('card_sr', known: true);
      expect(play.flashcardRecord('card_sr')?.intervalDays, 2);
      await play.markFlashcardReview('card_sr', known: true);
      expect(play.flashcardRecord('card_sr')?.intervalDays, 4);
      await play.markFlashcardReview('card_sr', known: false);
      expect(play.flashcardRecord('card_sr')?.intervalDays, 1);

      expect(await play.recordLabCompletion('circuit_simple_led', xp: 45), isTrue);
      expect(await play.recordLabCompletion('circuit_simple_led', xp: 45), isFalse);
      expect(await play.recordLabCompletion('logic_1', xp: 35), isTrue);

      await play.recordModeCompletion(
        mode: PlayGameMode.bossChallenge,
        bossStageReached: 5,
        bossDefeated: true,
        record: QuizAttemptRecord(
          attemptId: 'boss1',
          courseId: 'c1',
          chapterId: 'ch1',
          assessmentId: 'boss',
          assessmentTitle: 'Boss',
          scorePercent: 100,
          correctCount: 5,
          totalQuestions: 5,
          xpEarned: 300,
          durationSeconds: 90,
          completedAt: DateTime.now(),
        ),
      );
      await play.equipTitle('Boss Slayer');
      expect(play.equippedTitle, 'Boss Slayer');

      final badges = play.evaluateAchievements(learn);
      expect(
        badges.firstWhere((b) => b.id == 'ach_circuit_master').unlocked,
        isTrue,
      );
      expect(
        badges.firstWhere((b) => b.id == 'ach_boss_slayer').unlocked,
        isTrue,
      );

      // Student role cannot publish Admin challenges
      await learn.setUserRole(LearnUserRole.student);
      await expectLater(
        play.publishAdminChallenge(
          PlayPublishedChallenge(
            id: 'ch1',
            title: 'Test Challenge',
            courseId: 'all',
            difficulty: PlayDifficultyFilter.all,
            questionCount: 5,
            bonusXp: 50,
            createdAt: DateTime.now(),
            validated: true,
          ),
        ),
        throwsStateError,
      );
      await learn.setUserRole(LearnUserRole.admin);
    });
  });

  group('Full Play Screens UI & Navigation Checks', () {
    testWidgets('PlayArcadeArenaScreen Speed Battle, Survival & Boss render cleanly',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      for (final mode in [
        PlayGameMode.speedBattle,
        PlayGameMode.survival,
        PlayGameMode.bossChallenge,
      ]) {
        await tester.pumpWidget(_wrap(PlayArcadeArenaScreen(mode: mode)));
        await tester.pumpAndSettle();
        expect(find.byType(PlayArcadeArenaScreen), findsOneWidget);
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 20));
    });

    testWidgets('PlayExamSimulatorScreen renders navigator, mark review & submit modal',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _wrap(
          const PlayExamSimulatorScreen(
            config: ExamSimulatorConfig(
              questionCount: 1,
              durationMinutes: 10,
              passingPercentage: 60,
              courseId: 'all',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Exam'), findsWidgets);
      expect(find.text('1/1'), findsOneWidget);

      await tester.tap(find.text('1/1'));
      await tester.pumpAndSettle();
      expect(find.text('Question Navigator'), findsOneWidget);
      Navigator.of(tester.element(find.text('Question Navigator'))).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Review & Submit'));
      await tester.pumpAndSettle();
      expect(find.text('Submit Examination?'), findsOneWidget);
      await tester.tap(find.text('Submit Exam'));
      await tester.pumpAndSettle();
      expect(find.text('Examination Report'), findsOneWidget);
      await tester.pump(const Duration(seconds: 16));
    });

    testWidgets('Hands-on Labs & Revision, Performance, Admin & Wired Hub render cleanly',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_wrap(const CircuitBuilderLabScreen()));
      await tester.pumpAndSettle();
      expect(find.text('2D Circuit Builder & DMM'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Validate Circuit Challenge'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Validate Circuit Challenge'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));

      await tester.pumpWidget(_wrap(const LogicGateLabScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Logic Gate Workbench'), findsOneWidget);

      await tester.pumpWidget(_wrap(const FlowchartPuzzleLabScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Flowchart Puzzle Lab'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Validate & Run'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Validate & Run'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Validate & Run'));
      await tester.pumpAndSettle();

      await tester.pumpWidget(_wrap(const PlayRevisionHubScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Study & Revision'), findsOneWidget);

      await tester.pumpWidget(_wrap(const PlayPerformanceScreen()));
      await tester.pumpAndSettle();
      expect(find.text('My Performance'), findsOneWidget);

      await LearnService.instance.setUserRole(LearnUserRole.student);
      await tester.pumpWidget(_wrap(const PlayAdminScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Administrator / Instructor Access Required'), findsOneWidget);
      await LearnService.instance.setUserRole(LearnUserRole.admin);

      await tester.pumpWidget(_wrap(const Scaffold(body: SafeArea(child: LearnPlayScreen()))));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Speed Battle'),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Speed Battle'), findsOneWidget);
      expect(find.text('Boss Challenge'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Tournaments'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Tournaments'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 20));
    });
  });
}
