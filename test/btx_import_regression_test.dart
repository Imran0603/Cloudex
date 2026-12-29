import 'dart:convert';
import 'dart:typed_data';

import 'package:cloudex/services/btx_package_service.dart';
import 'package:cloudex/widgets/safe_svg_renderer.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _utf8(Object obj) =>
    Uint8List.fromList(utf8.encode(obj is String ? obj : jsonEncode(obj)));

Uint8List _buildSignedBtx({
  required String packageId,
  required Map<String, Uint8List> contentFiles,
}) {
  final fileEntries = <Map<String, dynamic>>[];
  for (final entry in contentFiles.entries) {
    final digest = sha256.convert(entry.value).toString();
    fileEntries.add({
      'path': entry.key,
      'size': entry.value.length,
      'sha256': digest,
    });
  }

  final manifest = <String, dynamic>{
    'format': 'BTX',
    'formatVersion': '1.0',
    'packageId': packageId,
    'packageType': 'course',
    'title': {'en': 'BTX Import Regression', 'ms': 'Regresi Import BTX'},
    'description': {
      'en': 'Regression test package',
      'ms': 'Pakej ujian regresi',
    },
    'language': 'en',
    'subject': 'Computer Science',
    'author': 'CloudeX QA',
    'contentVersion': '1.0.0',
    'createdAt': '2026-11-15T00:00:00Z',
    'entryCourseFile': 'course.json',
    'files': fileEntries,
  };

  final allFiles = <String, Uint8List>{
    'manifest.json': _utf8(manifest),
    ...contentFiles,
  };
  return BtxPackageService.buildRawZipBytes(allFiles);
}

List<Map<String, dynamic>> _tenBilingualQuestions() => [
      {
        'questionId': 'q_mc_1',
        'type': 'multiple_choice',
        'question': {'en': 'What is 2 + 2?', 'ms': 'Apakah 2 + 2?'},
        'options': [
          {'id': 'A', 'text': {'en': '3', 'ms': '3'}},
          {'id': 'B', 'text': {'en': '4', 'ms': '4'}},
          {'id': 'C', 'text': {'en': '5', 'ms': '5'}},
          {'id': 'D', 'text': {'en': '6', 'ms': '6'}},
        ],
        'correctAnswer': 'B',
        'media': 'media/images/diagram_1.svg',
      },
      {
        'questionId': 'q_ms_2',
        'type': 'multiple_select',
        'question': {
          'en': 'Select all prime numbers.',
          'ms': 'Pilih semua nombor perdana.',
        },
        'options': [
          {'id': 'A', 'text': {'en': '2', 'ms': '2'}},
          {'id': 'B', 'text': {'en': '3', 'ms': '3'}},
          {'id': 'C', 'text': {'en': '4', 'ms': '4'}},
          {'id': 'D', 'text': {'en': '6', 'ms': '6'}},
        ],
        'correctAnswer': ['A', 'B'],
      },
      {
        'questionId': 'q_tf_3',
        'type': 'true_false',
        'question': {
          'en': 'Binary search runs in O(log n).',
          'ms': 'Carian binari berjalan dalam O(log n).',
        },
        'correctAnswer': true,
      },
      {
        'questionId': 'q_fib_4',
        'type': 'fill_in_the_blank',
        'question': {
          'en': 'The SI unit of current is ____.',
          'ms': 'Unit SI bagi arus ialah ____.',
        },
        'correctAnswer': 'ampere',
      },
      {
        'questionId': 'q_match_5',
        'type': 'matching',
        'question': {
          'en': 'Match CPU component to role.',
          'ms': 'Padankan komponen CPU dengan peranan.',
        },
        'matchingPairs': {'ALU': 'Arithmetic', 'CU': 'Control'},
      },
      {
        'questionId': 'q_rank_6',
        'type': 'ranking',
        'question': {
          'en': 'Rank from fastest to slowest.',
          'ms': 'Susun daripada terpantas ke terlambat.',
        },
        'items': ['O(1)', 'O(log n)', 'O(n)'],
        'correctOrder': ['O(1)', 'O(log n)', 'O(n)'],
      },
      {
        'questionId': 'q_cat_7',
        'type': 'categorization',
        'question': {
          'en': 'Categorize hardware vs software.',
          'ms': 'Kategorikan perkakasan vs perisian.',
        },
        'options': ['CPU', 'Compiler'],
        'categories': {
          'Hardware': ['CPU'],
          'Software': ['Compiler'],
        },
      },
      {
        'questionId': 'q_num_8',
        'type': 'numerical',
        'question': {
          'en': 'Calculate 6 * 7.',
          'ms': 'Kira 6 * 7.',
        },
        'correctAnswer': 42,
        'media': 'media/images/diagram_2.svg',
      },
      {
        'questionId': 'q_bug_9',
        'type': 'find_bug',
        'question': {
          'en': 'Find the buggy line.',
          'ms': 'Cari baris yang bermasalah.',
        },
        'code': 'int x = 0;\nprint(x / 0);\nreturn 0;',
        'options': [
          'Line 1: int x = 0;',
          'Line 2: print(x / 0);',
          'Line 3: return 0;',
          'No bug in code',
        ],
        'correctAnswer': 'B',
        'bugLine': 2,
      },
      {
        'questionId': 'q_short_10',
        'type': 'short_answer',
        'question': {
          'en': 'Define an algorithm.',
          'ms': 'Takrifkan algoritma.',
        },
        'correctAnswer': 'Step-by-step procedure to solve a problem',
      },
    ];

const String _validSvg1 =
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">'
    '<rect x="10" y="10" width="80" height="80" fill="#2563EB"/>'
    '</svg>';

const String _validSvg2 =
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">'
    '<circle cx="50" cy="50" r="35" stroke="#10B981" stroke-width="4" fill="none"/>'
    '</svg>';

void main() {
  group('BTX Import Regression Tests', () {
    test(
        'parses 1 lesson (in chapters), 1 sidecar quiz, 10 bilingual question types, and 2 valid SVGs',
        () async {
      final courseJson = {
        'courseId': 'course_reg_1',
        'title': {'en': 'Algorithms 101', 'ms': 'Algoritma 101'},
        'summary': {
          'en': 'Core algorithms course',
          'ms': 'Kursus algoritma teras',
        },
        'chapters': [
          {
            'id': 'lesson_1',
            'number': 1,
            'title': {'en': 'Introduction', 'ms': 'Pengenalan'},
            'description': {
              'en': 'Lesson 1 notes',
              'ms': 'Nota Pelajaran 1',
            },
            'relatedQuizIds': ['quiz_01'],
          },
        ],
      };

      final quizJson = {
        'quizId': 'quiz_01',
        'title': {'en': 'Chapter 1 Quiz', 'ms': 'Kuiz Bab 1'},
        'questions': _tenBilingualQuestions(),
      };

      final bytes = _buildSignedBtx(
        packageId: 'pkg_reg_1',
        contentFiles: {
          'course.json': _utf8(courseJson),
          'quizzes/quiz_01.json': _utf8(quizJson),
          'media/images/diagram_1.svg': _utf8(_validSvg1),
          'media/images/diagram_2.svg': _utf8(_validSvg2),
        },
      );

      final result = BtxPackageService.inspectBtxBytes(bytes);

      expect(result.isValid, isTrue,
          reason: 'Errors: ${result.report.errors.map((e) => e.message).toList()}');
      expect(result.report.status, BtxValidationStatus.valid);
      expect(result.report.lessonCount, 1);
      expect(result.report.quizCount, 1);
      expect(result.report.questionCount, 10);
      expect(result.report.declaredQuestionCount, 10);
      expect(result.report.rejectedQuestionCount, 0);
      expect(result.report.imageCount, 2);
      expect(result.report.missingMediaCount, 0);
      expect(
        result.report.warnings.where((w) => w.message.toLowerCase().contains('svg')),
        isEmpty,
      );
      expect(
        result.course!.effectiveChapters.first.assessments.first.questions.length,
        10,
      );
    });

    test('parses inline courseJson lessons and quizzes arrays', () async {
      final courseJson = {
        'courseId': 'course_inline_1',
        'title': {'en': 'Inline Course', 'ms': 'Kursus Sebaris'},
        'summary': {'en': 'Summary', 'ms': 'Ringkasan'},
        'lessons': [
          {
            'lessonId': 'les_1',
            'title': {'en': 'Lesson One', 'ms': 'Pelajaran Satu'},
            'description': {'en': 'Notes', 'ms': 'Nota'},
            'relatedQuizIds': ['quiz_inline_1'],
          },
        ],
        'quizzes': [
          {
            'quizId': 'quiz_inline_1',
            'title': {'en': 'Inline Quiz', 'ms': 'Kuiz Sebaris'},
            'questions': _tenBilingualQuestions(),
          },
        ],
      };

      final bytes = _buildSignedBtx(
        packageId: 'pkg_inline_1',
        contentFiles: {
          'course.json': _utf8(courseJson),
          'media/images/diagram_1.svg': _utf8(_validSvg1),
          'media/images/diagram_2.svg': _utf8(_validSvg2),
        },
      );

      final result = BtxPackageService.inspectBtxBytes(bytes);
      expect(result.isValid, isTrue,
          reason: 'Errors: ${result.report.errors.map((e) => e.message).toList()}');
      expect(result.report.lessonCount, 1);
      expect(result.report.quizCount, 1);
      expect(result.report.questionCount, 10);
    });

    test('rejects unsafe SVG containing <script> active content', () async {
      const unsafeSvg =
          '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">'
          '<script>alert(1)</script><rect width="50" height="50"/></svg>';
      expect(SafeSvgRenderer.isSafeSvg(unsafeSvg), isFalse);

      final courseJson = {
        'courseId': 'course_unsafe_svg',
        'title': {'en': 'Unsafe SVG', 'ms': 'SVG Tidak Selamat'},
        'summary': {'en': 'Test', 'ms': 'Ujian'},
        'chapters': [
          {
            'id': 'ch_1',
            'title': {'en': 'L1', 'ms': 'P1'},
            'description': {'en': 'Desc', 'ms': 'Penerangan'},
            'quizzes': [
              {
                'quizId': 'q1',
                'questions': [
                  {
                    'questionId': 'q1',
                    'type': 'true_false',
                    'question': {'en': 'True?', 'ms': 'Benar?'},
                    'correctAnswer': true,
                    'media': 'media/images/bad.svg',
                  }
                ],
              }
            ],
          }
        ],
      };

      final bytes = _buildSignedBtx(
        packageId: 'pkg_unsafe_svg',
        contentFiles: {
          'course.json': _utf8(courseJson),
          'media/images/bad.svg': _utf8(unsafeSvg),
        },
      );

      final result = BtxPackageService.inspectBtxBytes(bytes);
      expect(result.isValid, isFalse);
      expect(result.report.status, BtxValidationStatus.invalid);
      expect(
        result.report.errors.any((e) => e.path == 'media/images/bad.svg'),
        isTrue,
      );
    });

    test(
        'reports exact JSON paths and INVALID when declared questions fail to parse',
        () async {
      final courseJson = {
        'courseId': 'course_bad_qs',
        'title': {'en': 'Bad Questions', 'ms': 'Soalan Rosak'},
        'summary': {'en': 'Test', 'ms': 'Ujian'},
        'chapters': [
          {
            'id': 'ch_1',
            'title': {'en': 'L1', 'ms': 'P1'},
            'description': {'en': 'Lesson notes', 'ms': 'Nota pelajaran'},
            'relatedQuizIds': ['quiz_bad'],
          }
        ],
      };

      final badQuiz = {
        'quizId': 'quiz_bad',
        'title': {'en': 'Bad Quiz', 'ms': 'Kuiz Rosak'},
        'questions': [
          {
            'type': 'multiple_choice',
            'question': {'en': 'Missing ID', 'ms': 'Tiada ID'},
          },
          {
            'questionId': 'q_unsup',
            'type': 'vr_hologram_3d',
            'question': {'en': 'Unsupported', 'ms': 'Tidak disokong'},
          },
          {
            'questionId': 'q_no_opts',
            'type': 'multiple_choice',
            'question': {'en': 'No options', 'ms': 'Tiada pilihan'},
          },
        ],
      };

      final bytes = _buildSignedBtx(
        packageId: 'pkg_bad_qs',
        contentFiles: {
          'course.json': _utf8(courseJson),
          'quizzes/quiz_bad.json': _utf8(badQuiz),
        },
      );

      final result = BtxPackageService.inspectBtxBytes(bytes);
      expect(result.isValid, isFalse);
      expect(result.report.status, BtxValidationStatus.invalid);
      expect(result.report.declaredQuestionCount, 3);
      expect(result.report.questionCount, 0);
      expect(result.report.rejectedQuestionCount, 3);
      expect(result.report.unsupportedQuestionCount, 1);

      final paths = result.report.errors.map((e) => e.path).toList();
      expect(paths, contains('quizzes/quiz_bad.json -> questions[0].questionId'));
      expect(paths, contains('quizzes/quiz_bad.json -> questions[1].type'));
      expect(paths, contains('quizzes/quiz_bad.json -> questions[2].options'));
    });
  });
}
