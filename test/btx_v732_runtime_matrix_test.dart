import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cloudex/models/btx_capability_registry.dart';
import 'package:cloudex/models/quiz_evaluation_engine.dart';
import 'package:cloudex/models/quiz_learning_model.dart';
import 'package:cloudex/services/btx_package_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('BTX v7.3.2 Actual Runtime Verification for All 17 Prompt Question Types',
      () {
    const typesToVerify = <String>[
      'multiple_choice',
      'multiple_select',
      'true_false',
      'matching',
      'process_sequencing',
      'ranking',
      'numerical',
      'short_answer',
      'long_answer',
      'show_your_working',
      'image_selection',
      'diagram_completion',
      'hotspot_identification',
      'graph_interpretation',
      'predict_output',
      'code_tracing',
      'find_bug',
    ];

    test('all 17 types exist in BtxCapabilityRegistry and map to explicit strategies',
        () {
      for (final typeId in typesToVerify) {
        final cap = BtxCapabilityRegistry.lookup(typeId);
        expect(cap, isNotNull, reason: 'Missing registry entry for $typeId');
        expect(cap!.supportState, QuestionSupportState.fullySupported,
            reason: '$typeId should be fullySupported');
      }
    });

    test('parses & evaluates representative payloads for all 17 question types',
        () {
      // 1. multiple_choice
      final mcq = QuizQuestion.fromJson({
        'id': 't1',
        'type': 'multiple_choice',
        'question': 'Derivative of 9?',
        'options': ['0', '9', '9x', '1'],
        'correctOptionIndex': 0,
        'explanation': '0',
        'sourceReference': null,
      });
      expect(mcq.sourceReference, isNull);
      expect(
        QuizEvaluationEngine.evaluate(question: mcq, response: {'selectedIndex': 0})
            .isCorrect,
        isTrue,
      );

      // 2. multiple_select (partial credit check)
      final msel = QuizQuestion.fromJson({
        'id': 't2',
        'type': 'multiple_select',
        'question': 'Select primes',
        'options': ['2', '4', '5', '9'],
        'correctOptionIndices': [0, 2],
        'explanation': '2 and 5',
      });
      final mselPartial = QuizEvaluationEngine.evaluate(
        question: msel,
        response: {'selectedIndices': [0]},
      );
      expect(mselPartial.isCorrect, isFalse);
      expect(mselPartial.scoreRatio, greaterThan(0.0));

      // 3. true_false
      final tf = QuizQuestion.fromJson({
        'id': 't3',
        'type': 'true_false',
        'question': 'd/dx(c) = 0',
        'options': ['True', 'False'],
        'correctOptionIndex': 0,
        'explanation': 'True',
      });
      expect(
        QuizEvaluationEngine.evaluate(question: tf, response: {'selectedIndex': 0})
            .isCorrect,
        isTrue,
      );

      // 4. matching (partial credit check)
      final mat = QuizQuestion.fromJson({
        'id': 't4',
        'type': 'matching',
        'question': 'Match units',
        'matchingPairs': {'Voltage': 'V', 'Current': 'A'},
        'explanation': 'V and A',
      });
      final matPart = QuizEvaluationEngine.evaluate(
        question: mat,
        response: {
          'pairs': {'Voltage': 'V', 'Current': 'Ohm'},
        },
      );
      expect(matPart.scoreRatio, closeTo(0.5, 0.01));

      // 5 & 6. process_sequencing & ranking
      for (final seqType in ['process_sequencing', 'ranking']) {
        final q = QuizQuestion.fromJson({
          'id': 't_$seqType',
          'type': seqType,
          'question': 'Order steps',
          'options': ['Step 1', 'Step 2', 'Step 3'],
          'explanation': '1->2->3',
        });
        expect(
          QuizEvaluationEngine.evaluate(
            question: q,
            response: {
              'sequence': ['Step 1', 'Step 2', 'Step 3'],
            },
          ).isCorrect,
          isTrue,
        );
      }

      // 7. numerical (tolerance check)
      final numQ = QuizQuestion.fromJson({
        'id': 't7',
        'type': 'numerical',
        'question': 'Compute 2/5',
        'sampleAnswer': '0.4',
        'acceptableAnswers': ['0.4', '2/5'],
        'numericTolerance': 0.01,
        'explanation': '0.4',
      });
      expect(
        QuizEvaluationEngine.evaluate(question: numQ, response: {'text': '0.405'})
            .isCorrect,
        isTrue,
      );

      // 8, 9, 10. short_answer, long_answer, show_your_working
      for (final subType in ['short_answer', 'long_answer', 'show_your_working']) {
        final q = QuizQuestion.fromJson({
          'id': 't_$subType',
          'type': subType,
          'question': 'Explain Ohm Law',
          'isSubjective': true,
          'sampleAnswer': 'Voltage equals current times resistance V = IR',
          'acceptableAnswers': ['voltage', 'current', 'resistance'],
          'rubric': 'Mention voltage, current, and resistance.',
          'explanation': 'V = IR',
        });
        final res = QuizEvaluationEngine.evaluate(
          question: q,
          response: {'text': 'Voltage is proportional to current and resistance'},
        );
        expect(res.scoreRatio, greaterThan(0.0));
      }

      // 11. image_selection
      final imgSel = QuizQuestion.fromJson({
        'id': 't11',
        'type': 'image_selection',
        'question': 'Pick resistor',
        'options': ['A', 'B', 'C', 'D'],
        'optionImages': ['media/a.png', 'media/b.png', 'media/c.png', 'media/d.png'],
        'correctOptionIndex': 1,
        'explanation': 'B',
      });
      expect(
        QuizEvaluationEngine.evaluate(
          question: imgSel,
          response: {'selectedIndex': 1},
        ).isCorrect,
        isTrue,
      );

      // 12. diagram_completion
      final diagComp = QuizQuestion.fromJson({
        'id': 't12',
        'type': 'diagram_completion',
        'question': 'Complete circuit labels',
        'diagramType': 'ohm_circuit',
        'matchingPairs': {'R1': 'Resistor', 'V1': 'Source'},
        'explanation': 'Labels',
      });
      expect(
        QuizEvaluationEngine.evaluate(
          question: diagComp,
          response: {
            'pairs': {'R1': 'Resistor', 'V1': 'Source'},
          },
        ).isCorrect,
        isTrue,
      );

      // 13. hotspot_identification
      final hs = QuizQuestion.fromJson({
        'id': 't13',
        'type': 'hotspot_identification',
        'question': 'Tap the resistor',
        'diagramType': 'ohm_circuit',
        'diagramHotspots': [
          {'id': 'h1', 'label': 'Resistor', 'normalizedX': 0.5, 'normalizedY': 0.5},
        ],
        'targetHotspotId': 'h1',
        'explanation': 'Center',
      });
      expect(
        QuizEvaluationEngine.evaluate(
          question: hs,
          response: {'hotspotId': 'h1', 'x': 0.5, 'y': 0.5},
        ).isCorrect,
        isTrue,
      );

      // 14. graph_interpretation
      final graphQ = QuizQuestion.fromJson({
        'id': 't14',
        'type': 'graph_interpretation',
        'question': 'Read slope',
        'diagramType': 'stress_strain',
        'interactionData': {
          'targetOutputs': {'slope': 2.0},
        },
        'numericTolerance': 0.1,
        'explanation': 'Slope is 2',
      });
      expect(
        QuizEvaluationEngine.evaluate(
          question: graphQ,
          response: {
            'simulationOutputs': {'slope': 2.0},
          },
        ).isCorrect,
        isTrue,
      );

      // 15, 16, 17. predict_output, code_tracing, find_bug
      final pred = QuizQuestion.fromJson({
        'id': 't15',
        'type': 'predict_output',
        'codeSnippet': 'printf("%d", 2+2);',
        'question': 'Output?',
        'options': ['2', '4', '22', 'Error'],
        'correctOptionIndex': 1,
        'explanation': '4',
      });
      expect(
        QuizEvaluationEngine.evaluate(
          question: pred,
          response: {'selectedIndex': 1},
        ).isCorrect,
        isTrue,
      );

      final trace = QuizQuestion.fromJson({
        'id': 't16',
        'type': 'code_tracing',
        'codeSnippet': 'x=1; x+=2;',
        'question': 'Trace x',
        'interactionData': {
          'expectedTrace': ['1', '3'],
        },
        'explanation': '1 then 3',
      });
      expect(
        QuizEvaluationEngine.evaluate(
          question: trace,
          response: {
            'traceValues': ['1', '3'],
          },
        ).isCorrect,
        isTrue,
      );

      final bug = QuizQuestion.fromJson({
        'id': 't17',
        'type': 'find_bug',
        'codeSnippet': 'int a = 5',
        'question': 'Find bug',
        'options': ['Missing ;', 'Wrong type', 'Overflow', 'None'],
        'correctOptionIndex': 0,
        'explanation': 'Missing semicolon',
      });
      expect(
        QuizEvaluationEngine.evaluate(
          question: bug,
          response: {'selectedIndex': 0},
        ).isCorrect,
        isTrue,
      );
    });

    test('imports a real v7.3.2 BTX ZIP package with 2 preQuizCards & chapterTest cleanly',
        () async {
      final manifest = {
        'format': 'BTX',
        'formatVersion': '1.0',
        'packageId': 'btx_imq11103_ch4_v732',
        'packageType': 'course',
        'title': 'Engineering Mathematics: Chapter 4 Differentiation',
        'description': 'Verified v7.3.2 BTX package',
        'language': 'bilingual',
        'subject': 'Mathematics',
        'author': 'CloudeX Test',
        'contentVersion': '1.0.0',
        'createdAt': '2026-12-27T00:00:00Z',
        'entryCourseFile': 'course.json',
      };
      final course = {
        'id': 'imq11103_engineering_mathematics',
        'courseCode': 'IMQ11103',
        'title': {'en': 'Engineering Mathematics', 'ms': 'Engineering Mathematics'},
        'description': {
          'en': 'Chapter 4 mastery',
          'ms': 'Penguasaan Bab 4',
        },
        'category': 'Mathematics',
        'language': 'bilingual',
        'chapters': [
          {
            'chapterId': 'ch_4',
            'chapterNumber': 4,
            'number': 4,
            'title': {'en': 'Chapter 4: Differentiation', 'ms': 'Bab 4: Differentiation'},
            'subtopics': [
              {'en': '4.1 Power Rule', 'ms': '4.1 Power Rule'},
              {'en': '4.2 Logarithmic Derivatives', 'ms': '4.2 Logarithmic Derivatives'},
            ],
            'noteBlocks': [
              {
                'id': 'ch4_s1_b1',
                'type': 'definition',
                'stepTag': '4.1',
                'contentOrigin': 'teacher_explanation',
                'sourceReference': 'Section 4.1',
                'title': {'en': 'What is Differentiation?', 'ms': 'Apakah Differentiation?'},
                'content': {'en': 'Rate of change', 'ms': 'Kadar perubahan'},
              },
            ],
            'cheatsheet': [
              {
                'id': 'ch4_cs1',
                'type': 'equation',
                'stepTag': '4.1',
                'contentOrigin': 'source_content',
                'title': {'en': 'Power Rule', 'ms': 'Power Rule'},
                'content': {'en': r'$$\frac{d}{dx}(ax^n)=anx^{n-1}$$', 'ms': r'$$\frac{d}{dx}(ax^n)=anx^{n-1}$$'},
              },
            ],
            'quizzes': [
              {
                'quizId': 'ch4_s1_r1',
                'targetSubtopic': '4.1',
                'roundNumber': 1,
                'roundPurpose': 'foundation',
                'passingThreshold': 80,
                'kind': 'interactiveQuiz',
                'title': {'en': '4.1 Round 1', 'ms': '4.1 Pusingan 1'},
                'config': {'randomizeQuestions': false, 'passingPercentage': 80},
                'preQuizCards': [
                  {
                    'badge': 'Formula',
                    'title': {'en': 'Power Rule', 'ms': 'Power Rule'},
                    'bullets': [{'en': 'Multiply by n', 'ms': 'Darab dengan n'}],
                  },
                  {
                    'badge': 'Exam Trap',
                    'title': {'en': 'Constants', 'ms': 'Constants'},
                    'bullets': [{'en': 'Derivative is 0', 'ms': 'Derivative ialah 0'}],
                  },
                ],
                'questions': [
                  {
                    'questionId': 'ch4_s1_r1_q001',
                    'subtopicTag': '4.1',
                    'roundNumber': 1,
                    'type': 'multiple_choice',
                    'difficulty': 'easy',
                    'question': {'en': 'Derivative of 9?', 'ms': 'Derivative bagi 9?'},
                    'options': [
                      {'en': r'$0$', 'ms': r'$0$'},
                      {'en': r'$9$', 'ms': r'$9$'},
                      {'en': r'$9x$', 'ms': r'$9x$'},
                      {'en': r'$1$', 'ms': r'$1$'},
                    ],
                    'correctOptionIndex': 0,
                    'explanation': {'en': 'Constant is 0.', 'ms': 'Constant ialah 0.'},
                  },
                ],
              },
              {
                'quizId': 'ch4_final_exam',
                'kind': 'chapterTest',
                'title': {'en': 'Chapter 4 Final Exam', 'ms': 'Peperiksaan Akhir Bab 4'},
                'config': {
                  'enableTimer': true,
                  'timeLimitSeconds': 1200,
                  'passingPercentage': 70,
                  'randomizeQuestions': false,
                },
                'questions': [
                  {
                    'questionId': 'ch4_exam_q001',
                    'subtopicTag': '4.1',
                    'type': 'numerical',
                    'difficulty': 'medium',
                    'marks': 3,
                    'question': {'en': 'Find f\'(2) for 2x^3', 'ms': 'Hitungkan f\'(2) bagi 2x^3'},
                    'sampleAnswer': '24',
                    'acceptableAnswers': ['24', '24.0'],
                    'numericTolerance': 0.01,
                    'explanation': {'en': '6(4)=24', 'ms': '6(4)=24'},
                  },
                ],
              },
            ],
          },
        ],
      };

      final archive = Archive();
      final mBytes = utf8.encode(jsonEncode(manifest));
      final cBytes = utf8.encode(jsonEncode(course));
      archive.addFile(ArchiveFile('manifest.json', mBytes.length, mBytes));
      archive.addFile(ArchiveFile('course.json', cBytes.length, cBytes));
      final zipBytes = Uint8List.fromList(ZipEncoder().encode(archive)!);

      final inspection = BtxPackageService.inspectBtxBytes(zipBytes);
      expect(
        inspection.report.status,
        isNot(BtxValidationStatus.invalid),
        reason: inspection.report.errors.map((e) => e.message).join(' | '),
      );
      expect(inspection.course, isNotNull);
      expect(inspection.course!.chapters.single.number, 4);
      expect(
        inspection.course!.chapters.single.assessments
            .any((a) => a.kind == LearnAssessmentKind.chapterTest),
        isTrue,
        reason: inspection.course!.chapters.single.assessments
            .map((a) => '${a.id}:${a.kind.name}')
            .join(', '),
      );
    });
  });
}
