import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cloudex/services/btx_package_service.dart';
import 'package:cloudex/services/btx_prompt_library_service.dart';
import 'package:cloudex/widgets/formatted_study_text.dart';
import 'package:cloudex/widgets/math_expression_renderer.dart';
import 'package:cloudex/widgets/question_content_renderer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('v1.0.92 BTX Parser, Chapter Number, Subtopic Engine & KaTeX Math', () {
    test(
      'accepts manifest format "cloudex-learn-btx" + formatVersion "1.0.0" + stale SHA-256 and detects Chapter 4',
      () {
        final manifestJson = <String, dynamic>{
          'format': 'cloudex-learn-btx',
          'formatVersion': '1.0.0',
          'packageId': 'btx_chapter_4_diff',
          'title': 'Differentiation & Integration',
          'subject': 'Mathematics',
          'author': 'External AI',
          'entryCourseFile': 'course.json',
          'contentSha256': '0000000000000000000000000000000000000000000000000000000000000000',
        };

        final courseJson = <String, dynamic>{
          'id': 'math_calc_101',
          'title': {
            'en': 'Differentiation & Integration',
            'ms': 'Pembezaan dan Pengamiran',
          },
          'description': {
            'en': 'Chapter 4 covers differentiation rules and techniques.',
            'ms': 'Bab 4 merangkumi peraturan dan teknik pembezaan.',
          },
          'chapters': [
            {
              'chapterId': 'ch4',
              'chapterNumber': 4,
              'title': {
                'en': 'Differentiation & Integration',
                'ms': 'Pembezaan dan Pengamiran',
              },
              // Simulate AI putting structured block arrays inside subtopics[]
              'subtopics': [
                [
                  {
                    'type': 'paragraph',
                    'content': {
                      'en': 'Differentiation finds the derivative of a function.',
                      'ms': 'Pembezaan mencari terbitan sesuatu fungsi.',
                    },
                  },
                  {
                    'type': 'formula',
                    'content': {
                      'en': r"Common notation: $f'(x)$ and $\frac{dy}{dx}$.",
                      'ms': r"Notasi biasa: $f'(x)$ dan $\frac{dy}{dx}$.",
                    },
                  },
                ],
                {
                  'id': '1.2',
                  'title': {
                    'en': '1.2 Logarithmic Derivatives',
                    'ms': '1.2 Terbitan Logaritma',
                  },
                  'blocks': [
                    {
                      'type': 'formula',
                      'content': {
                        'en': r'$$\frac{d}{dx}[\ln(u)] = \frac{u^\prime}{u}$$',
                        'ms': r'$$\frac{d}{dx}[\ln(u)] = \frac{u^\prime}{u}$$',
                      },
                    },
                  ],
                  'questions': [
                    {
                      'questionId': 'ch4_s2_q1',
                      'isReview': true,
                      'type': 'multiple_choice',
                      'difficulty': 'easy',
                      'question': {
                        'en': r'[Review 4.1] Differentiate $y = 2x^{3}$.',
                        'ms': r'[Ulang Kaji 4.1] Bezakan $y = 2x^{3}$.',
                      },
                      'options': [
                        {'en': r'$6x^{2}$', 'ms': r'$6x^{2}$'},
                        {'en': r'$2x^{2}$', 'ms': r'$2x^{2}$'},
                        {'en': r'$6x$', 'ms': r'$6x$'},
                        {'en': r'$3x^{2}$', 'ms': r'$3x^{2}$'},
                      ],
                      'correctOptionIndex': 0,
                      'explanation': {
                        'en': r'Power rule gives $6x^{2}$.',
                        'ms': r'Peraturan kuasa memberikan $6x^{2}$.',
                      },
                    },
                    {
                      'questionId': 'ch4_s2_q2',
                      'type': 'multiple_choice',
                      'difficulty': 'hard',
                      'question': {
                        'en': r'Differentiate y=\ln(3x-1).',
                        'ms': r'Terbitkan y=\ln(3x-1).',
                      },
                      'options': [
                        {'en': r'$\frac{1}{3x-1}$', 'ms': r'$\frac{1}{3x-1}$'},
                        {'en': r'3\ln(3x-1)', 'ms': r'3\ln(3x-1)'},
                        {'en': r'$\frac{3}{3x-1}$', 'ms': r'$\frac{3}{3x-1}$'},
                        {'en': r'$\frac{3x}{3x-1}$', 'ms': r'$\frac{3x}{3x-1}$'},
                      ],
                      'correctOptionIndex': 2,
                      'explanation': {
                        'en': r'Chain rule gives $\frac{3}{3x-1}$.',
                        'ms': r'Petua rantai memberikan $\frac{3}{3x-1}$.',
                      },
                    },
                  ],
                },
              ],
            },
          ],
        };

        final zipBytes = BtxPackageService.buildRawZipBytes({
          'manifest.json':
              Uint8List.fromList(utf8.encode(jsonEncode(manifestJson))),
          'course.json':
              Uint8List.fromList(utf8.encode(jsonEncode(courseJson))),
        });

        final res = BtxPackageService.inspectBtxBytes(
          zipBytes,
          fileName:
              'CloudeX_Chapter_4_Differentiation_Integration_v5.4_FIXED.zip',
        );

        expect(res.isValid, isTrue, reason: res.errorMessage);
        expect(res.course, isNotNull);
        final ch = res.course!.effectiveChapters.single;

        // Real Chapter 4 preserved (never downgraded to Chapter 1!)
        expect(ch.number, 4);

        // Zero raw [{type: paragraph...}] leaks in subtopic titles!
        final subsMs = ch.localizedSubtopics('ms');
        expect(subsMs.length, 2);
        for (final st in subsMs) {
          expect(st.contains('[{type:'), isFalse);
          expect(st.contains('content: {en:'), isFalse);
        }
        expect(subsMs[0], startsWith('4.1'));
        expect(subsMs[1], '4.2 Terbitan Logaritma');

        // Subtopic blocks were lifted into chapter.noteBlocks with stepTag 4.1 & 4.2
        expect(ch.noteBlocks.length, 3);
        expect(
          ch.noteBlocks.where((b) => b.stepTag == '4.1').length,
          2,
        );
        expect(
          ch.noteBlocks.where((b) => b.stepTag == '4.2').length,
          1,
        );

        // Subtopic 4.2 quiz lifted with targetSubtopic 4.2 and spaced-review flag
        expect(ch.assessments.length, 1);
        final sub2Quiz = ch.assessments.single;
        expect(sub2Quiz.targetSubtopic, '4.2');
        expect(sub2Quiz.questions.first.isSpacedReviewQuestion, isTrue);
        expect(sub2Quiz.questions.first.subtopicTag, '4.2');

        final reviewTitle =
            QuestionLayoutController.resolveTitle(sub2Quiz.questions.first);
        expect(reviewTitle.ms, contains('Ulang Kaji Subtopik Lepas'));
      },
    );

    test(
      'auto-wraps bare y=\\ln(3x-1) and 3\\ln(3x-1) into KaTeX math without double-escaping \\ln(',
      () {
        final sanitizedStem = FormattedStudyText.sanitizeStudyText(
          r'Terbitkan y=\ln(3x-1). Hasil yang manakah betul?',
        );
        expect(sanitizedStem, contains(r'$y=\ln(3x-1)$'));

        final sanitizedOpt =
            FormattedStudyText.sanitizeStudyText(r'3\ln(3x-1)');
        expect(sanitizedOpt, r'$3\ln(3x-1)$');

        // Verify toTexSource keeps \ln( intact and never corrupts it into \\ln(
        final tex = MathExpressionRenderer.toTexSource(r'$3\ln(3x-1)$');
        expect(tex, r'3\ln(3x-1)');
        expect(tex.contains(r'\\ln('), isFalse);

        // Fallback inline math formatter strips \ln cleanly too
        expect(FormattedStudyText.formatInlineMath(r'$3\ln(3x-1)$'), '3ln(3x-1)');
      },
    );

    test('official v7.3.3 BTX Creator Prompt contains zero em dashes and enforces per-subtopic rules', () {
      expect(BtxPromptLibraryService.latestPromptVersion, '7.3.3');
      final md = File('assets/btx/prompts/btx_creator_latest.md')
          .readAsStringSync();
      final txt = File('assets/btx/prompts/btx_creator_latest.txt')
          .readAsStringSync();
      expect(md.contains('\u2014'), isFalse);
      expect(txt.contains('\u2014'), isFalse);
      expect(md, contains('"targetSubtopic"'));
      expect(md, contains('"isReview": true'));
      expect(md, contains('"format": "BTX"'));
      expect(md, contains('"formatVersion": "1.0"'));
    });
  });
}
