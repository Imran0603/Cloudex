import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cloudex/models/quiz_evaluation_engine.dart';
import 'package:cloudex/models/quiz_learning_model.dart';
import 'package:cloudex/services/btx_package_service.dart';
import 'package:cloudex/services/five_round_quiz_engine.dart';
import 'package:cloudex/theme/learn_design_system.dart';
import 'package:cloudex/widgets/quiz_renderers/quiz_renderer_base.dart';
import 'package:cloudex/widgets/quiz_renderers/quiz_renderer_dispatcher.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final representativePayloads = <String, Map<String, dynamic>>{
    'multiple_choice': {
      'id': 'rt_mcq',
      'type': 'multiple_choice',
      'question': {'en': 'Derivative of 9?', 'ms': 'Derivative bagi 9?'},
      'options': [
        {'en': '0', 'ms': '0'},
        {'en': '9', 'ms': '9'},
        {'en': '9x', 'ms': '9x'},
        {'en': '1', 'ms': '1'},
      ],
      'correctOptionIndex': 0,
      'explanation': {'en': 'Constant derivative is 0.', 'ms': 'Derivative constant ialah 0.'},
      'sourceReference': 'Slide 4',
    },
    'multiple_select': {
      'id': 'rt_msel',
      'type': 'multiple_select',
      'question': 'Select primes',
      'options': ['2', '4', '5', '9'],
      'correctOptionIndices': [0, 2],
      'explanation': '2 and 5',
    },
    'true_false': {
      'id': 'rt_tf',
      'type': 'true_false',
      'question': 'd/dx(c) = 0',
      'options': ['True', 'False'],
      'correctOptionIndex': 0,
      'explanation': 'True',
    },
    'matching': {
      'id': 'rt_mat',
      'type': 'matching',
      'question': 'Match units',
      'matchingPairs': {'Voltage': 'V', 'Current': 'A'},
      'explanation': 'V and A',
    },
    'process_sequencing': {
      'id': 'rt_seq',
      'type': 'process_sequencing',
      'question': 'Order steps',
      'options': ['Step 1', 'Step 2', 'Step 3'],
      'explanation': '1->2->3',
    },
    'ranking': {
      'id': 'rt_rank',
      'type': 'ranking',
      'question': 'Rank values',
      'options': ['Low', 'Medium', 'High'],
      'explanation': 'Low to High',
    },
    'numerical': {
      'id': 'rt_num',
      'type': 'numerical',
      'question': 'Compute 2/5',
      'sampleAnswer': '0.4',
      'acceptableAnswers': ['0.4', '2/5'],
      'numericTolerance': 0.01,
      'explanation': '0.4',
    },
    'short_answer': {
      'id': 'rt_sa',
      'type': 'short_answer',
      'question': 'Explain Ohm Law',
      'isSubjective': true,
      'sampleAnswer': 'Voltage equals current times resistance.',
      'acceptableAnswers': ['voltage', 'current', 'resistance'],
      'rubric': {'en': 'Mention voltage, current, resistance.', 'ms': 'Nyatakan voltage, current, resistance.'},
      'explanation': 'V = IR',
    },
    'long_answer': {
      'id': 'rt_la',
      'type': 'long_answer',
      'question': 'Discuss series vs parallel circuits.',
      'isSubjective': true,
      'sampleAnswer': 'Series shares current; parallel shares voltage.',
      'rubric': {'en': '2 marks for current/voltage distinction.', 'ms': '2 markah bagi perbezaan current/voltage.'},
      'interactionData': {
        'rubricCriteria': [
          {'description': 'Series shares current', 'marks': 1, 'keywords': ['series', 'current']},
          {'description': 'Parallel shares voltage', 'marks': 1, 'keywords': ['parallel', 'voltage']},
        ],
      },
      'explanation': 'Series vs parallel',
    },
    'show_your_working': {
      'id': 'rt_syw',
      'type': 'show_your_working',
      'question': 'Differentiate 2x^3',
      'isSubjective': true,
      'sampleAnswer': '6x^2',
      'acceptableAnswers': ['6x^2', 'power rule'],
      'rubric': {'en': 'Apply power rule.', 'ms': 'Gunakan power rule.'},
      'explanation': '6x^2',
    },
    'image_selection': {
      'id': 'rt_imgsel',
      'type': 'image_selection',
      'question': 'Pick resistor',
      'options': ['A', 'B', 'C', 'D'],
      'optionImages': <String>[],
      'correctOptionIndex': 1,
      'explanation': 'B',
    },
    'diagram_completion': {
      'id': 'rt_diagcomp',
      'type': 'diagram_completion',
      'question': 'Complete circuit labels',
      'diagramType': 'ohm_circuit',
      'matchingPairs': {'R1': 'Resistor', 'V1': 'Source'},
      'explanation': 'Labels',
    },
    'hotspot_identification': {
      'id': 'rt_hs',
      'type': 'hotspot_identification',
      'question': 'Tap the resistor',
      'diagramType': 'ohm_circuit',
      'diagramHotspots': [
        {'id': 'h1', 'label': 'Resistor', 'normalizedX': 0.5, 'normalizedY': 0.5},
      ],
      'targetHotspotId': 'h1',
      'explanation': 'Center',
    },
    'graph_interpretation': {
      'id': 'rt_graph',
      'type': 'graph_interpretation',
      'question': 'Read slope',
      'diagramType': 'stress_strain',
      'interactionData': {'targetOutputs': {'slope': 2.0}},
      'numericTolerance': 0.1,
      'explanation': 'Slope is 2',
    },
    'predict_output': {
      'id': 'rt_pred',
      'type': 'predict_output',
      'codeSnippet': 'printf("%d", 2+2);',
      'question': 'Output?',
      'options': ['2', '4', '22', 'Error'],
      'correctOptionIndex': 1,
      'explanation': '4',
    },
    'code_tracing': {
      'id': 'rt_trace',
      'type': 'code_tracing',
      'codeSnippet': 'x=1; x+=2;',
      'question': 'Trace x',
      'interactionData': {'expectedTrace': ['1', '3']},
      'explanation': '1 then 3',
    },
    'find_bug': {
      'id': 'rt_bug',
      'type': 'find_bug',
      'codeSnippet': 'int a = 5',
      'question': 'Find bug',
      'options': ['Missing ;', 'Wrong type', 'Overflow', 'None'],
      'correctOptionIndex': 0,
      'explanation': 'Missing semicolon',
    },
  };

  group('BTX v7.3.3 Full Lifecycle Verification', () {
    test('all 17 types survive toJson -> fromJson export/re-import round-trip', () {
      for (final entry in representativePayloads.entries) {
        final q1 = QuizQuestion.fromJson(entry.value);
        final exported = q1.toJson();
        final q2 = QuizQuestion.fromJson(exported);
        expect(q2.id, q1.id, reason: 'ID mismatch on ${entry.key}');
        expect(
          q2.effectiveCanonicalTypeId,
          entry.key,
          reason: 'Canonical type lost on round-trip for ${entry.key}',
        );
      }
    });

    testWidgets('all 17 types render cleanly through QuizRendererDispatcher',
        (tester) async {
      final colors = LearnColors.fromBrightness(true);
      for (final entry in representativePayloads.entries) {
        final q = QuizQuestion.fromJson(entry.value);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: QuizRendererDispatcher(
                  props: QuizRendererProps(
                    question: q,
                    lang: 'en',
                    colors: colors,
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
        expect(
          find.byType(QuizRendererDispatcher),
          findsOneWidget,
          reason: 'Renderer failed for ${entry.key}',
        );
      }
    });

    test('bilingual rubric parses cleanly and structured rubricCriteria scores partial credit', () {
      final q = QuizQuestion.fromJson(representativePayloads['long_answer']!);
      expect(q.rubric, '2 marks for current/voltage distinction.');
      expect(q.localizedRubric('ms'), '2 markah bagi perbezaan current/voltage.');

      final partial = QuizEvaluationEngine.evaluate(
        question: q,
        response: {'text': 'In a series circuit the current is shared across components.'},
      );
      expect(partial.isCorrect, isFalse);
      expect(partial.isPartiallyCorrect, isTrue);
      expect(partial.scoreRatio, closeTo(0.5, 0.01));

      final full = QuizEvaluationEngine.evaluate(
        question: q,
        response: {
          'text': 'Series shares current while parallel shares voltage across branches.'
        },
      );
      expect(full.isCorrect, isTrue);
      expect(full.scoreRatio, closeTo(1.0, 0.01));

      // Without criteria or keywords -> falls back to needsReview
      final openNoCriteria = QuizQuestion.fromJson({
        'id': 'open_fb',
        'type': 'long_answer',
        'question': 'Discuss ethics in AI.',
        'isSubjective': true,
        'rubric': {'en': 'Discuss bias and privacy.', 'ms': 'Bincangkan bias dan privasi.'},
        'explanation': 'Ethics overview',
      });
      final fbRes = QuizEvaluationEngine.evaluate(
        question: openNoCriteria,
        response: {'text': 'AI systems must respect user privacy and avoid unfair bias in training data.'},
      );
      expect(fbRes.requiresReview, isTrue);
      expect(fbRes.assessmentStatus, AssessmentStatus.needsReview);
    });

    test('canonical config.passingPercentage defaults to 70 and syncs legacy passingThreshold', () {
      // 1. Default without either field -> 70
      final defaultQuiz = LearnQuizAssessment.fromJson({
        'id': 'q_def',
        'title': 'Default',
        'questions': [],
      });
      expect(defaultQuiz.config.passingPercentage, 70);
      expect(defaultQuiz.effectivePassingPercentage, 70);

      // 2. Canonical config.passingPercentage -> overrides default
      final canonicalQuiz = LearnQuizAssessment.fromJson({
        'id': 'q_can',
        'title': 'Canonical',
        'config': {'passingPercentage': 80, 'randomizeQuestions': false},
        'questions': [],
      });
      expect(canonicalQuiz.config.passingPercentage, 80);
      expect(canonicalQuiz.effectivePassingPercentage, 80);

      // 3. Legacy root passingThreshold without config.passingPercentage -> synced into config
      final legacyQuiz = LearnQuizAssessment.fromJson({
        'id': 'q_leg',
        'title': 'Legacy',
        'passingThreshold': 85,
        'questions': [],
      });
      expect(legacyQuiz.config.passingPercentage, 85);
      expect(legacyQuiz.effectivePassingPercentage, 85);

      // 4. FiveRoundQuizEngine default threshold is 70
      expect(FiveRoundQuizEngine.defaultPassingThreshold, 70);
      final pass70 = FiveRoundQuizEngine.evaluateRoundCompletion(
        currentCompletedRounds: 0,
        attemptedRoundNumber: 1,
        scorePercent: 70,
      );
      expect(pass70.passed, isTrue);
    });

    test('BTX ZIP import enforces metadata separation (round vs chapterTest) and sourceReference nullability', () {
      final manifest = {
        'format': 'BTX',
        'formatVersion': '1.0',
        'packageId': 'btx_v733_test',
        'packageType': 'course',
        'title': 'v7.3.3 Test',
        'entryCourseFile': 'course.json',
      };
      final course = {
        'id': 'c_v733',
        'courseCode': 'IMQ11103',
        'title': {'en': 'Engineering Math', 'ms': 'Engineering Math'},
        'chapters': [
          {
            'chapterId': 'ch_4',
            'chapterNumber': 4,
            'number': 4,
            'title': {'en': 'Chapter 4', 'ms': 'Bab 4'},
            'subtopics': [
              {'en': '4.1 Power Rule', 'ms': '4.1 Power Rule'},
              {'en': '4.2 Log Rule', 'ms': '4.2 Log Rule'},
            ],
            'noteBlocks': [
              {
                'id': 'nb_1',
                'type': 'definition',
                'stepTag': '4.1',
                'contentOrigin': 'source_content',
                'sourceReference': null,
                'title': {'en': 'Intro', 'ms': 'Pengenalan'},
                'content': {'en': 'Content', 'ms': 'Kandungan'},
              },
            ],
            'cheatsheet': [],
            'quizzes': [
              {
                'quizId': 'ch4_s2_r1',
                'targetSubtopic': '4.2',
                'roundNumber': 1,
                'roundPurpose': 'foundation',
                'kind': 'interactiveQuiz',
                'title': {'en': '4.2 R1', 'ms': '4.2 R1'},
                'config': {'randomizeQuestions': false, 'passingPercentage': 70},
                'questions': [
                  {
                    'questionId': 'ch4_s2_r1_q001',
                    'subtopicTag': '4.2',
                    'roundNumber': 1,
                    'isReview': true,
                    'sourceSubtopicTag': '4.1',
                    'sourceQuestionId': 'ch4_s1_r1_q001',
                    'type': 'multiple_choice',
                    'question': {'en': 'Rev 1', 'ms': 'Rev 1'},
                    'options': ['A', 'B', 'C', 'D'],
                    'correctOptionIndex': 0,
                    'explanation': {'en': 'Exp', 'ms': 'Exp'},
                    'sourceReference': 'Derived from Section 4.1',
                  },
                ],
              },
              {
                'quizId': 'ch4_final_exam',
                'kind': 'chapterTest',
                'title': {'en': 'Chapter 4 Test', 'ms': 'Ujian Bab 4'},
                'config': {'enableTimer': true, 'timeLimitSeconds': 1200, 'passingPercentage': 70},
                'questions': [
                  {
                    'questionId': 'ch4_exam_q001',
                    'subtopicTag': '4.1',
                    'type': 'numerical',
                    'question': {'en': 'Compute 2+2', 'ms': 'Kira 2+2'},
                    'sampleAnswer': '4',
                    'acceptableAnswers': ['4'],
                    'numericTolerance': 0.01,
                    'explanation': {'en': '4', 'ms': '4'},
                    'sourceReference': null,
                  },
                ],
              },
            ],
          },
        ],
      };

      final archive = Archive()
        ..addFile(ArchiveFile('manifest.json', utf8.encode(jsonEncode(manifest)).length, utf8.encode(jsonEncode(manifest))))
        ..addFile(ArchiveFile('course.json', utf8.encode(jsonEncode(course)).length, utf8.encode(jsonEncode(course))));
      final bytes = Uint8List.fromList(ZipEncoder().encode(archive)!);

      final result = BtxPackageService.inspectBtxBytes(bytes);
      expect(result.isValid, isTrue, reason: 'Unexpected findings: ${result.report.findings}');
      final ch = result.course!.chapters.first;
      expect(ch.noteBlocks.first.sourceReference, isNull);

      final roundQuiz = ch.assessments.firstWhere((a) => a.id == 'ch4_s2_r1');
      expect(roundQuiz.config.passingPercentage, 70);
      expect(roundQuiz.questions.first.roundNumber, 1);
      expect(roundQuiz.questions.first.isReview, isTrue);
      expect(roundQuiz.questions.first.sourceSubtopicTag, '4.1');
      expect(roundQuiz.questions.first.sourceQuestionId, 'ch4_s1_r1_q001');

      final exam = ch.assessments.firstWhere((a) => a.id == 'ch4_final_exam');
      expect(exam.kind, LearnAssessmentKind.chapterTest);
      expect(exam.config.passingPercentage, 70);
      expect(exam.questions.first.roundNumber, isNull);
      expect(exam.questions.first.sourceReference, isNull);
    });
  });
}
