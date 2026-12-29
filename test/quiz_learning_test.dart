import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cloudex/models/quiz_learning_model.dart';
import 'package:cloudex/services/appearance_service.dart';
import 'package:cloudex/services/btx_package_service.dart';
import 'package:cloudex/services/cloud_state.dart';
import 'package:cloudex/services/learn_service.dart';
import 'package:cloudex/screens/learning_hub_screen.dart';
import 'package:cloudex/theme/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Quiz & Learning Models & Complete CloudeX Learn Suite', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('Default topics are non-empty, well-structured, and include Engineering hierarchy', () {
      final topics = LearningTopic.defaultTopics;
      expect(topics.isNotEmpty, isTrue);
      expect(topics.length, greaterThanOrEqualTo(6));

      final engSci = topics.firstWhere((t) => t.id == 'eng_science_101');
      expect(engSci.category, equals('Engineering'));
      expect(engSci.academicYear, equals('Year 1'));
      expect(engSci.semester, equals('Semester 1'));
      expect(engSci.effectiveChapters.length, equals(6));
      expect(engSci.finalAssessment, isNotNull);

      for (final topic in topics) {
        expect(topic.id.isNotEmpty, isTrue);
        expect(topic.title.isNotEmpty, isTrue);
        expect(topic.category.isNotEmpty, isTrue);
        expect(topic.summary.isNotEmpty, isTrue);
        expect(topic.videoUrl.startsWith('http'), isTrue);
        expect(topic.keyNotes.isNotEmpty, isTrue);
        expect(topic.questions.isNotEmpty, isTrue);
      }
    });

    test('All 22 supported QuizQuestionType variants are present and serialize cleanly', () {
      expect(QuizQuestionType.values.length, equals(22));
      final engSci = LearningTopic.defaultTopics
          .firstWhere((t) => t.id == 'eng_science_101');
      final typesInCourse = engSci.questions.map((q) => q.type).toSet();
      expect(typesInCourse.length, equals(12));

      for (final q in engSci.questions) {
        final json = q.toJson();
        final restored = QuizQuestion.fromJson(json);
        expect(restored.id, equals(q.id));
        expect(restored.type, equals(q.type));
        expect(restored.typeLabel.isNotEmpty, isTrue);
      }
    });

    test('Objective quiz questions have valid correctOptionIndex within range', () {
      final topics = LearningTopic.defaultTopics;
      for (final topic in topics) {
        for (final q in topic.questions) {
          if (!q.isSubjective) {
            expect(q.options.isNotEmpty, isTrue);
            expect(q.correctOptionIndex, greaterThanOrEqualTo(0));
            expect(q.correctOptionIndex, lessThan(q.options.length));
          } else {
            expect(q.sampleAnswer.isNotEmpty, isTrue);
            expect(q.correctOptionIndex, equals(-1));
          }
          expect(q.explanation.isNotEmpty, isTrue);
        }
      }
    });

    test('LearnService enforces Role-Based Access Control and manages Hide/Archive/Delete/Restore', () async {
      final learn = LearnService.instance;
      await learn.ensureInitialized();
      await learn.setUserRole(LearnUserRole.admin);

      const newCourse = LearningTopic(
        id: 'test_robotics_301',
        courseCode: 'ROB-301',
        title: 'Autonomous Robotics & Control Systems',
        category: 'Engineering',
        academicYear: 'Year 3',
        semester: 'Semester 1',
        summary: 'Kinematics, PID controllers, and sensor fusion.',
        videoUrl: 'https://example.com/robotics.mp4',
        videoDuration: '08:00',
        keyNotes: ['PID loops combine Proportional, Integral, and Derivative terms.'],
        questions: [
          QuizQuestion(
            id: 'rob_q1',
            question: 'What does the P in a PID controller stand for?',
            options: ['Proportional', 'Passive', 'Parallel', 'Periodic'],
            correctOptionIndex: 0,
            explanation: 'P stands for Proportional gain.',
          ),
        ],
      );

      await learn.createOrUpdateCourse(newCourse);
      expect(learn.activeCourses.any((c) => c.id == 'test_robotics_301'), isTrue);

      // Hide course
      await learn.setCourseVisibility('test_robotics_301', LearnCourseVisibility.hidden);
      expect(learn.activeCourses.any((c) => c.id == 'test_robotics_301'), isFalse);
      expect(learn.hiddenCourses.any((c) => c.id == 'test_robotics_301'), isTrue);

      // Archive course
      await learn.setCourseVisibility('test_robotics_301', LearnCourseVisibility.archived);
      expect(learn.archivedCourses.any((c) => c.id == 'test_robotics_301'), isTrue);

      // Soft-delete course
      await learn.setCourseVisibility('test_robotics_301', LearnCourseVisibility.recentlyDeleted);
      expect(learn.recentlyDeletedCourses.any((c) => c.id == 'test_robotics_301'), isTrue);

      // Restore course
      await learn.setCourseVisibility('test_robotics_301', LearnCourseVisibility.active);
      expect(learn.activeCourses.any((c) => c.id == 'test_robotics_301'), isTrue);

      // Switch to Student role and verify permission check blocks mutation
      await learn.setUserRole(LearnUserRole.student);
      expect(
        () => learn.setCourseVisibility('test_robotics_301', LearnCourseVisibility.hidden),
        throwsStateError,
      );

      // Restore Admin role and clean up
      await learn.setUserRole(LearnUserRole.admin);
      await learn.permanentlyDeleteCourse('test_robotics_301');
      expect(learn.getCourseById('test_robotics_301'), isNull);
    });

    test('LearnService records quiz completion, XP, best scores, and interrupted sessions', () async {
      final learn = LearnService.instance;
      await learn.ensureInitialized();
      final initialXp = learn.totalXp;

      final session = InterruptedQuizSession(
        courseId: 'eng_science_101',
        chapterId: 'eng_sci_y1s1_ch1',
        assessmentId: 'es_c1_q1',
        assessmentTitle: 'Chapter 1 Quiz',
        currentQuestionIndex: 2,
        correctSoFar: 2,
        xpSoFar: 30,
        remainingHearts: 4,
        elapsedSeconds: 45,
        savedAt: DateTime(2026, 11, 13),
      );
      await learn.saveInterruptedQuizSession(session);
      expect(learn.interruptedSession, isNotNull);
      expect(learn.interruptedSession!.currentQuestionIndex, equals(2));

      final record = await learn.recordQuizCompletion(
        courseId: 'eng_science_101',
        chapterId: 'eng_sci_y1s1_ch1',
        assessmentId: 'es_c1_q1',
        assessmentTitle: 'Chapter 1 Quiz',
        correctCount: 4,
        totalQuestions: 4,
        durationSeconds: 75,
        config: const GamificationConfig(),
      );

      expect(record.scorePercent, equals(100));
      expect(learn.totalXp, greaterThan(initialXp));
      expect(learn.bestScoreForAssessment('es_c1_q1'), equals(100));
      expect(learn.interruptedSession, isNull);
    });

    test('BTX Package Engine validates SHA-256 and blocks executable scripts in archive', () {
      final sampleCourse = LearningTopic.defaultTopics.first;
      final validBytes = BtxPackageService.buildBtxZipBytes(course: sampleCourse);
      final validInspection = BtxPackageService.inspectBtxBytes(validBytes);
      expect(validInspection.isValid, isTrue);
      expect(validInspection.packageSha256.length, equals(64));

      // Inject a forbidden executable script (.sh) and verify security rejection
      final maliciousBytes = BtxPackageService.buildBtxZipBytes(
        course: sampleCourse,
        extraAssets: {
          'assets/exploit.sh': Uint8List.fromList(utf8.encode('#!/bin/sh\nrm -rf /')),
        },
      );
      final rejected = BtxPackageService.inspectBtxBytes(maliciousBytes);
      expect(rejected.isValid, isFalse);
      expect(rejected.errorMessage, contains('Security violation'));
    });

    test('Levels, Quests, Mistake Review & Offline Course tracking work properly', () async {
      final learn = LearnService.instance;
      await learn.ensureInitialized();

      final lvl = LearnLevelInfo.fromTotalXp(450);
      expect(lvl.level, equals(3));
      expect(lvl.title, equals('Explorer'));

      await learn.recordMistake('eng_q1');
      expect(learn.mistakeQuestionIds.contains('eng_q1'), isTrue);
      await learn.clearMistake('eng_q1');
      expect(learn.mistakeQuestionIds.contains('eng_q1'), isFalse);

      final beforeOffline = learn.offlineCourseIds.contains('eng_circuit_201');
      await learn.toggleOfflineCourse('eng_circuit_201');
      expect(learn.offlineCourseIds.contains('eng_circuit_201'), equals(!beforeOffline));

      expect(learn.dailyQuests.length, equals(3));
      expect(learn.weeklyQuests.length, equals(2));
      expect(QuizQuestionType.values.length, equals(22));
    });

    testWidgets('CloudeX Learn 4-Tab Hub renders Home, Subject, Play & Profile across themes and breakpoints', (tester) async {
      final appearance = AppearanceService();
      await appearance.initialize();
      final cloud = CloudState();
      await LearnService.instance.ensureInitialized();

      // Test mobile viewport (390x844)
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: appearance),
            ChangeNotifierProvider.value(value: cloud),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: ThemeMode.dark,
            home: const LearningHubScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify Home tab elements from sketch
      expect(find.text('Continue'), findsOneWidget);
      expect(find.text('Enrolled Subject'), findsOneWidget);
      expect(find.text('View All'), findsOneWidget);
      expect(find.text('Quiz'), findsOneWidget);

      // Verify 4-tab curved bottom navigation dock (Save folded into Subject + Play)
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Subject'), findsOneWidget);
      expect(find.text('Play'), findsOneWidget);
      expect(find.text('Save'), findsNothing);
      expect(find.text('Profile'), findsOneWidget);

      // Navigate to Subject tab via bottom bar & verify category/Saved filter chips
      await tester.tap(find.text('Subject').last);
      await tester.pumpAndSettle();
      expect(find.text('Saved'), findsOneWidget);
      expect(find.text('MATH'), findsOneWidget);
      expect(find.text('SCIENCE'), findsOneWidget);

      // Click Saved filter chip & MATH filter chip on Subject tab
      await tester.tap(find.text('Saved'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('MATH'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('All').first);
      await tester.pumpAndSettle();

      // Switch to Play tab and verify Drill & Study Targets
      await tester.tap(find.text('Play').last);
      await tester.pumpAndSettle();
      expect(find.text('Daily Goal Drill'), findsOneWidget);
      expect(find.text('Quick 5 Drill'), findsOneWidget);
      expect(find.text('Timed Sprint'), findsOneWidget);
      expect(find.text('Mistake Clinic'), findsOneWidget);
      expect(find.text('Flashcard Flip'), findsOneWidget);

      // Scroll down on Play tab to bring Study Targets into view above the bottom dock
      await tester.drag(find.byType(ListView).first, const Offset(0, -440));
      await tester.pumpAndSettle();
      expect(find.text('Study Targets'), findsOneWidget);
      await tester.tap(find.text('Weekly'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Daily'));
      await tester.pumpAndSettle();

      // Switch to Profile tab and verify Profile Card & Settings sections
      await tester.tap(find.text('Profile').last);
      await tester.pumpAndSettle();
      expect(find.text('Edit'), findsOneWidget);
      expect(find.textContaining('Beginner'), findsOneWidget);
      expect(find.text('Following'), findsOneWidget);
      expect(find.text('Followers'), findsOneWidget);
      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('Language'), findsOneWidget);
      expect(find.text('Appearance'), findsOneWidget);
      expect(find.text('Text Size'), findsOneWidget);
      expect(find.text('Community'), findsOneWidget);
      await tester.drag(find.byType(ListView).first, const Offset(0, -340));
      await tester.pumpAndSettle();
      expect(find.text('Account'), findsOneWidget);
      expect(find.text('CloudeX Account'), findsOneWidget);
      expect(find.text('Bind HuggingFace Dataset'), findsOneWidget);
      await tester.drag(find.byType(ListView).first, const Offset(0, -280));
      await tester.pumpAndSettle();
      expect(find.text('BTX Studio'), findsOneWidget);
      expect(find.text('BTX Studio Management'), findsOneWidget);
      expect(find.text('BTX Creator Prompt'), findsOneWidget);

      // Switch to Light theme and Desktop breakpoint (1280x900)
      await appearance.setThemeMode(ThemeMode.light);
      tester.view.physicalSize = const Size(1280, 900);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Home').last);
      await tester.pumpAndSettle();
      expect(find.text('Continue'), findsOneWidget);
    });
  });
}
