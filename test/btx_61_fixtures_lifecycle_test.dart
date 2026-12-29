import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cloudex/models/btx_capability_registry.dart';
import 'package:cloudex/models/btx_demo_catalog.dart';
import 'package:cloudex/models/quiz_evaluation_engine.dart';
import 'package:cloudex/models/quiz_learning_model.dart';
import 'package:cloudex/services/btx_normalization_layer.dart';
import 'package:cloudex/services/btx_package_service.dart';
import 'package:cloudex/theme/learn_design_system.dart';
import 'package:cloudex/widgets/quiz_renderers/quiz_renderer_base.dart';
import 'package:cloudex/widgets/quiz_renderers/quiz_renderer_dispatcher.dart';

Map<String, dynamic> _questionToNativeBtxJson(
  QuizQuestion q,
  BtxQuestionCapability cap,
) {
  final map = q.toJson();
  map['id'] = q.id;
  map['type'] = cap.typeId;
  map['questionText'] = q.questionLocalized ?? {'en': q.question};
  if (q.displayTitleLocalized != null || q.displayTitle != null) {
    map['displayTitle'] =
        q.displayTitleLocalized ?? {'en': q.displayTitle ?? cap.titleEn};
  }
  if (q.instructionsLocalized != null || q.instructions != null) {
    map['instruction'] =
        q.instructionsLocalized ?? {'en': q.instructions ?? ''};
  }
  if (q.options.isNotEmpty) {
    map['options'] = List<dynamic>.generate(q.options.length, (i) {
      if (q.optionsLocalized != null && i < q.optionsLocalized!.length) {
        return q.optionsLocalized![i];
      }
      return q.options[i];
    });
  }
  if (q.correctOptionIndices.isNotEmpty) {
    map['correctAnswer'] = q.correctOptionIndices;
  } else if (q.correctOptionIndex >= 0) {
    map['correctAnswer'] = q.correctOptionIndex;
  } else if (q.acceptableAnswers.isNotEmpty) {
    map['acceptableAnswers'] = q.acceptableAnswers;
    map['correctAnswer'] = q.acceptableAnswers.first;
  } else if (q.sampleAnswer.isNotEmpty) {
    map['sampleAnswer'] = q.sampleAnswer;
  }
  if (q.matchingPairs.isNotEmpty) {
    map['matchingPairs'] = q.matchingPairs;
  }
  return map;
}

Uint8List _wrapCourseAsZip({
  required String packageId,
  required Map<String, dynamic> courseJson,
}) {
  final courseBytes = Uint8List.fromList(utf8.encode(jsonEncode(courseJson)));
  final archiveFiles = <String, Uint8List>{
    'course.json': courseBytes,
  };

  void addDummyMediaIfNeeded(String? path) {
    if (path == null || path.trim().isEmpty) return;
    final clean = path.trim();
    if (clean.startsWith('http://') || clean.startsWith('https://')) return;
    if (archiveFiles.containsKey(clean)) return;
    final lower = clean.toLowerCase();
    if (lower.endsWith('.mp4') || lower.endsWith('.webm') || lower.endsWith('.mov')) {
      archiveFiles[clean] = Uint8List.fromList([
        0x00, 0x00, 0x00, 0x18, 0x66, 0x74, 0x79, 0x70, 0x6D, 0x70, 0x34, 0x32,
        0x00, 0x00, 0x00, 0x00, 0x6D, 0x70, 0x34, 0x32, 0x69, 0x73, 0x6F, 0x6D,
      ]);
    } else if (lower.endsWith('.mp3') || lower.endsWith('.wav') || lower.endsWith('.m4a')) {
      archiveFiles[clean] = Uint8List.fromList([
        0x49, 0x44, 0x33, 0x03, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xFF, 0xFB,
      ]);
    } else if (lower.endsWith('.svg')) {
      archiveFiles[clean] = Uint8List.fromList(utf8.encode(
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100"><circle cx="50" cy="50" r="40"/></svg>',
      ));
    } else {
      // Minimal valid 1x1 PNG
      archiveFiles[clean] = Uint8List.fromList([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
        0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
        0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
        0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
        0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
        0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
      ]);
    }
  }

  final chapters = courseJson['chapters'] as List<dynamic>? ?? const [];
  for (final ch in chapters.whereType<Map>()) {
    for (final qz in (ch['quizzes'] as List<dynamic>? ?? const []).whereType<Map>()) {
      for (final q in (qz['questions'] as List<dynamic>? ?? const []).whereType<Map>()) {
        addDummyMediaIfNeeded(q['imageUrl']?.toString());
        addDummyMediaIfNeeded(q['audioUrl']?.toString());
        addDummyMediaIfNeeded(q['videoUrl']?.toString());
        for (final oi in (q['optionImages'] as List<dynamic>? ?? const [])) {
          addDummyMediaIfNeeded(oi?.toString());
        }
      }
    }
  }

  final fileEntries = archiveFiles.entries.map((e) {
    return {
      'path': e.key,
      'size': e.value.length,
      'sha256': sha256.convert(e.value).toString(),
    };
  }).toList();

  final manifest = {
    'format': 'BTX',
    'formatVersion': '1.0',
    'packageId': packageId,
    'packageType': 'course',
    'title': courseJson['title'] ?? {'en': packageId},
    'subject': 'Engineering & Computer Science',
    'author': 'CloudeX BTX v2.0',
    'contentVersion': '2.0.0',
    'createdAt': '2026-11-15T00:00:00Z',
    'entryCourseFile': 'course.json',
    'files': fileEntries,
  };
  return BtxPackageService.buildRawZipBytes({
    'manifest.json': Uint8List.fromList(utf8.encode(jsonEncode(manifest))),
    ...archiveFiles,
  });
}

String _rendererNameFor(String typeId) {
  switch (typeId) {
    case 'multiple_choice':
    case 'multiple_select':
    case 'true_false':
    case 'choose_best_sentence':
    case 'odd_one_out':
    case 'identify_incorrect_statement':
    case 'scenario_based':
    case 'assertion_reason':
      return 'SelectionQuestionRenderer';
    case 'matching':
    case 'drag_to_match':
    case 'sentence_ordering':
    case 'paragraph_ordering':
    case 'process_sequencing':
    case 'ranking':
    case 'categorization':
      return 'MatchingOrderingRenderer';
    case 'fill_in_blank':
    case 'cloze_passage':
    case 'sentence_completion':
    case 'equation_completion':
    case 'code_completion':
    case 'diagram_completion':
      return 'CompletionQuestionRenderer';
    case 'image_identification':
    case 'image_selection':
    case 'image_labelling':
    case 'hotspot_identification':
    case 'find_difference':
    case 'graph_interpretation':
    case 'diagram_comparison':
      return 'VisualQuestionRenderer';
    case 'numerical':
    case 'show_your_working':
    case 'formula_selection':
    case 'unit_conversion':
    case 'equation_balancing':
    case 'fault_diagnosis':
    case 'simulation_based':
      return 'MathEngineeringRenderer';
    case 'predict_output':
    case 'find_bug':
    case 'code_ordering':
    case 'code_tracing':
    case 'pseudocode_completion':
    case 'flowchart_builder':
    case 'code_to_flowchart':
    case 'flowchart_to_pseudocode':
    case 'pseudocode_to_flowchart':
    case 'flowchart_error_correction':
    case 'block_based_programming':
      return 'ProgrammingQuestionRenderer';
    case 'audio_listening':
    case 'video_comprehension':
    case 'speech_pronunciation':
    case 'transcription':
    case 'video_timestamp_identification':
      return 'AudioVideoQuestionRenderer';
    default:
      return 'OpenEndedQuestionRenderer';
  }
}

void main() {
  testWidgets(
      'Generates & verifies all 61 individual fixtures, combined 61-type package, and negative fixtures through full BTX lifecycle',
      (tester) async {
    final demos = BtxDemoCatalog.buildAllDemos();
    expect(demos.length, greaterThanOrEqualTo(61));

    final fixturesDir = Directory('CLOUDEX_BTX_TEST_FIXTURES');
    final indivDir = Directory('CLOUDEX_BTX_TEST_FIXTURES/individual');
    final negDir = Directory('CLOUDEX_BTX_TEST_FIXTURES/negative');
    if (!indivDir.existsSync()) indivDir.createSync(recursive: true);
    if (!negDir.existsSync()) negDir.createSync(recursive: true);

    final registryMd = StringBuffer()
      ..writeln('# CloudeX BTX 61 Official Question Type Registry')
      ..writeln()
      ..writeln(
          '| No. | Official ID | Display Name | Input Structure | Answer Structure | Renderer | Grading Method |')
      ..writeln('|---|---|---|---|---|---|---|');

    final examplesJson = <Map<String, dynamic>>[];
    final combinedQuestions = <Map<String, dynamic>>[];
    final encoder = const JsonEncoder.withIndent('  ');

    for (int i = 0; i < demos.length; i++) {
      final demo = demos[i];
      final cap = demo.capability;
      final q = demo.question!;
      final nativeQ = _questionToNativeBtxJson(q, cap);
      final strategy = QuizEvaluationEngine.strategyFor(q);
      final renderer = _rendererNameFor(cap.typeId);

      registryMd.writeln(
        '| ${cap.number} | `${cap.typeId}` | ${cap.titleEn} | ${cap.interactionSummary} | ${cap.expectedAnswerFormat} | `$renderer` | `${strategy.name}` |',
      );
      final numStr = (i + 1).toString().padLeft(2, '0');
      examplesJson.add(nativeQ);
      combinedQuestions.add({...nativeQ, 'id': 'q_${numStr}_${cap.typeId}'});

      File('${indivDir.path}/${numStr}_${cap.typeId}.json')
          .writeAsStringSync(encoder.convert(nativeQ));

      // 1. Individual BTX ZIP -> Import -> Parse -> Recognize
      final singleCourse = {
        'id': 'fixture_${cap.typeId}',
        'title': {'en': 'Fixture: ${cap.titleEn}'},
        'chapters': [
          {
            'id': 'ch1',
            'number': 1,
            'title': {'en': 'Chapter 1'},
            'description': 'Fixture chapter',
            'quizzes': [
              {
                'id': 'qz1',
                'title': {'en': 'Quiz 1'},
                'questions': [nativeQ],
              },
            ],
          },
        ],
      };
      final zipBytes = _wrapCourseAsZip(
        packageId: 'fixture_${cap.typeId}',
        courseJson: singleCourse,
      );
      final importRes = BtxPackageService.inspectBtxBytes(zipBytes);
      expect(importRes.isValid, isTrue,
          reason: 'Import failed for ${cap.typeId}: ${importRes.errorMessage}');
      expect(importRes.report.questionCount, 1,
          reason: 'Expected 1 parsed question for ${cap.typeId}');

      final importedQ =
          importRes.course!.chapters.first.assessments.first.questions.first;
      expect(importedQ.effectiveCanonicalTypeId, cap.typeId);

      // 2. Render in Light Mode
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: QuizRendererDispatcher(
                props: QuizRendererProps(
                  question: importedQ,
                  colors: LearnColors.fromBrightness(false),
                  lang: 'bilingual',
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
      expect(find.byType(QuizRendererDispatcher), findsOneWidget);

      // 3. Evaluate
      final eval = QuizEvaluationEngine.evaluate(
        question: importedQ,
        response: const {'selectedIndex': 0, 'text': 'test'},
        lang: 'en',
      );
      expect(eval.strategy, strategy);

      // 4. Persistence & Reload round-trip
      final progress = InterruptedQuizSession(
        courseId: 'fixture_${cap.typeId}',
        chapterId: 'ch1',
        assessmentId: 'qz1',
        assessmentTitle: 'Quiz 1',
        currentQuestionIndex: 0,
        correctSoFar: eval.isCorrect ? 1 : 0,
        xpSoFar: eval.earnedPoints,
        remainingHearts: 5,
        elapsedSeconds: 12,
        savedAnswers: {
          importedQ.id: {'selectedIndex': 0, 'earnedPoints': eval.earnedPoints},
        },
        savedAt: DateTime.utc(2026, 11, 15),
      );
      final reloaded = InterruptedQuizSession.fromJson(
        jsonDecode(jsonEncode(progress.toJson())) as Map<String, dynamic>,
      );
      expect(reloaded.savedAnswers[importedQ.id], isNotNull);
    }

    // Write Registry Markdown + 61 JSON Examples + Combined 61-Type Course Fixture
    File('CLOUDEX_BTX_61_QUESTION_REGISTRY.md')
        .writeAsStringSync(registryMd.toString());
    File('CLOUDEX_BTX_61_JSON_EXAMPLES.json')
        .writeAsStringSync(encoder.convert(examplesJson));

    final combinedCourse = {
      'id': 'cloudex_all_61_types',
      'title': {
        'en': 'CloudeX Complete 61 Question Types Benchmark',
        'ms': 'Penanda Aras Lengkap 61 Jenis Soalan CloudeX',
      },
      'description': {
        'en': 'Combined course containing all 61 canonical BTX question types.',
        'ms': 'Kursus gabungan yang mengandungi kesemua 61 jenis soalan BTX.',
      },
      'chapters': [
        {
          'id': 'ch_all_61',
          'number': 1,
          'title': {'en': 'All 61 Question Types'},
          'description': 'Complete 61-type assessment suite',
          'quizzes': [
            {
              'id': 'quiz_all_61',
              'title': {'en': '61-Type Assessment'},
              'questions': combinedQuestions,
            },
          ],
        },
      ],
    };
    File('${fixturesDir.path}/combined_61_types_course.json')
        .writeAsStringSync(encoder.convert(combinedCourse));

    final combinedZip = _wrapCourseAsZip(
      packageId: 'cloudex_all_61_types',
      courseJson: combinedCourse,
    );
    final combinedRes = BtxPackageService.inspectBtxBytes(combinedZip);
    expect(combinedRes.isValid, isTrue,
        reason: combinedRes.errorMessage ?? 'Combined 61-type import failed');
    expect(combinedRes.report.questionCount, demos.length);

    // Negative test fixtures
    final badChapters = {
      'id': 'neg_bad_chapters',
      'title': 'Malformed Chapters',
      'chapters': {'not': 'a list'},
    };
    File('${negDir.path}/malformed_chapters_type.json')
        .writeAsStringSync(encoder.convert(badChapters));
    final normErr = BtxNormalizationLayer.normalizeCourseJson(badChapters);
    expect(normErr.hasErrors, isTrue);

    final unknownTypeCourse = {
      'id': 'neg_unknown_type',
      'title': 'Unknown Type Course',
      'chapters': [
        {
          'id': 'ch1',
          'number': 1,
          'title': 'Ch 1',
          'quizzes': [
            {
              'id': 'qz1',
              'title': 'Quiz 1',
              'questions': [
                {
                  'id': 'q_bad',
                  'type': 'nonexistent_question_type_xyz',
                  'questionText': 'Unknown type',
                },
              ],
            },
          ],
        },
      ],
    };
    File('${negDir.path}/unknown_question_type.json')
        .writeAsStringSync(encoder.convert(unknownTypeCourse));
    final unknownRes = BtxPackageService.inspectBtxBytes(
      _wrapCourseAsZip(
        packageId: 'neg_unknown_type',
        courseJson: unknownTypeCourse,
      ),
    );
    expect(unknownRes.isValid, isFalse);
  });
}

