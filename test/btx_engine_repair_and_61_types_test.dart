import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cloudex/models/btx_capability_registry.dart';
import 'package:cloudex/models/btx_demo_catalog.dart';
import 'package:cloudex/models/quiz_evaluation_engine.dart';
import 'package:cloudex/services/btx_normalization_layer.dart';
import 'package:cloudex/services/btx_package_service.dart';
import 'package:cloudex/theme/learn_design_system.dart';
import 'package:cloudex/widgets/quiz_renderers/quiz_renderer_base.dart';
import 'package:cloudex/widgets/quiz_renderers/quiz_renderer_dispatcher.dart';

Uint8List _buildTestZip({
  required Map<String, dynamic> courseJson,
  String courseId = 'eng_sci_60_test',
}) {
  final rawCourseBytes = Uint8List.fromList(utf8.encode(jsonEncode(courseJson)));
  final courseSha = sha256.convert(rawCourseBytes).toString();
  final manifest = {
    'format': 'BTX',
    'formatVersion': '1.0',
    'packageId': courseId,
    'packageType': 'course',
    'title': courseJson['title'] ?? 'Test Course',
    'author': 'CloudeX Test',
    'subject': 'Engineering Science',
    'entryCourseFile': 'course.json',
    'createdAt': '2026-11-15T00:00:00Z',
    'files': [
      {
        'path': 'course.json',
        'size': rawCourseBytes.length,
        'sha256': courseSha,
      },
    ],
  };
  return BtxPackageService.buildRawZipBytes({
    'manifest.json': Uint8List.fromList(utf8.encode(jsonEncode(manifest))),
    'course.json': rawCourseBytes,
  });
}

void main() {
  group('BTX Engine Repair — Stage 2 Normalization & Importer', () {
    test(
        'Imports course.json cleanly when matchingPairs is List<dynamic> (fixes List vs Map cast crash)',
        () {
      final courseJson = {
        'id': 'eng_sci_60',
        'title': {'en': 'Engineering Science All 60 Types', 'ms': 'Sains Kejuruteraan'},
        'description': {'en': 'Regression test for List matchingPairs'},
        'chapters': [
          {
            'id': 'ch1',
            'number': 1,
            'title': {'en': 'Chapter 1: Mechanics'},
            'description': 'Basics of mechanics',
            'quizzes': [
              {
                'id': 'q1',
                'title': {'en': 'Matching & Selection Quiz'},
                'questions': [
                  {
                    'id': 'q_match_list',
                    'type': 'matching',
                    'displayTitle': {'en': 'Match SI Units'},
                    'instruction': {'en': 'Pair each quantity with its SI unit.'},
                    'questionText': {'en': 'Match the physical quantities.'},
                    'matchingPairs': [
                      {'id': 'p1', 'left': 'Force', 'right': 'Newton (N)'},
                      {'id': 'p2', 'left': 'Resistance', 'right': 'Ohm (Ω)'},
                    ],
                  },
                  {
                    'id': 'q_drag_list',
                    'type': 'drag_to_match',
                    'questionText': {'en': 'Drag to match formulas.'},
                    'matchingPairs': [
                      {'prompt': 'Ohm Law', 'match': 'V = IR'},
                      {'prompt': 'Power', 'match': 'P = VI'},
                    ],
                  },
                  {
                    'id': 'q_map_opts',
                    'type': 'multiple_choice',
                    'questionText': {'en': 'Unit of energy?'},
                    'options': {'A': 'Joule', 'B': 'Watt', 'C': 'Newton', 'D': 'Pascal'},
                    'correctAnswer': 'A',
                    'hints': [
                      {'en': 'Named after James Joule'},
                    ],
                    'feedback': 'Correct: 1 J = 1 N·m',
                  },
                ],
              },
            ],
          },
        ],
      };

      final zipBytes = _buildTestZip(courseJson: courseJson);
      final res = BtxPackageService.inspectBtxBytes(zipBytes);

      expect(res.isValid, isTrue, reason: res.errorMessage ?? 'Should import cleanly');
      expect(res.report.questionCount, 3);
      final qs = res.course!.chapters.first.assessments.first.questions;
      expect(qs[0].matchingPairs['Force'], 'Newton (N)');
      expect(qs[1].matchingPairs['Ohm Law'], 'V = IR');
      expect(qs[2].options, ['Joule', 'Watt', 'Newton', 'Pascal']);
      expect(qs[2].correctOptionIndex, 0);
    });

    test('Reports exact JSON path, actual type, and expected type on schema mismatch', () {
      final badCourse = <String, dynamic>{
        'id': 'bad_1',
        'title': 'Bad Schema',
        'chapters': {'invalid': 'map instead of list'},
        'finalAssessment': ['invalid', 'list instead of map'],
      };

      final norm = BtxNormalizationLayer.normalizeCourseJson(badCourse);
      expect(norm.hasErrors, isTrue);
      expect(
        norm.findings.any((f) =>
            f.path == 'course.json -> chapters' &&
            f.message.contains('Map<String, dynamic>') &&
            f.message.contains('List<dynamic>')),
        isTrue,
      );
      expect(
        norm.findings.any((f) =>
            f.path == 'course.json -> finalAssessment' &&
            f.message.contains('List<dynamic>') &&
            f.message.contains('Map<String, dynamic>')),
        isTrue,
      );
    });
  });

  group('Complete 61 Question Types — Registry, Rendering & Evaluation Matrix', () {
    test('Canonical registry and dispatcher both contain all 61 unique types', () {
      final regIds = BtxCapabilityRegistry.allCapabilities.map((c) => c.typeId).toSet();
      final dispIds = QuizRendererDispatcher.all61TypeIds.toSet();
      expect(regIds.length, BtxCapabilityRegistry.totalCount);
      expect(dispIds.length, BtxCapabilityRegistry.totalCount);
      expect(dispIds.difference(regIds), isEmpty);
      expect(regIds.difference(dispIds), isEmpty);
    });

    testWidgets('All 61 official question types render and evaluate with valid strategy',
        (tester) async {
      final demos = BtxDemoCatalog.buildAllDemos();
      expect(demos.length, BtxCapabilityRegistry.totalCount);

      for (final demo in demos) {
        final q = demo.question!;
        final typeId = demo.capability.typeId;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: QuizRendererDispatcher(
                  props: QuizRendererProps(
                    question: q,
                    colors: LearnColors.fromBrightness(false),
                    lang: 'en',
                    phase: QuizInteractionPhase.initial,
                    response: const {},
                    onResponseChanged: (_) {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.byType(QuizRendererDispatcher), findsOneWidget,
            reason: 'Renderer failed for $typeId');

        final eval = QuizEvaluationEngine.evaluate(
          question: q,
          response: const {'selectedIndex': 0, 'text': 'test'},
          lang: 'en',
        );
        expect(eval.strategy, isNotNull,
            reason: 'Evaluation strategy missing for $typeId');
      }
    });
  });
}
