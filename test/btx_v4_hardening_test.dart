import 'dart:convert';
import 'dart:typed_data';

import 'package:cloudex/models/quiz_learning_model.dart';
import 'package:cloudex/services/btx_normalization_layer.dart';
import 'package:cloudex/services/btx_package_service.dart';
import 'package:cloudex/services/btx_prompt_library_service.dart';
import 'package:cloudex/services/learn_service.dart';
import 'package:cloudex/services/subject_source_files_service.dart';
import 'package:cloudex/theme/learn_design_system.dart';
import 'package:cloudex/widgets/formatted_study_text.dart';
import 'package:cloudex/widgets/math_expression_renderer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('BTX v4.0 Prompt & ZIP Normalization Hardening', () {
    test('loads latest v6.1.0 prompt without 7-question mandatory poll', () {
      expect(BtxPromptLibraryService.latestPromptVersion, '6.1.0');
      expect(BtxPromptLibraryService.latestPrompt.version, '6.1.0');
      expect(BtxPromptLibraryService.notebookLmShortChatPrompt, contains('GO'));
      expect(
        BtxPromptLibraryService.notebookLmShortChatPrompt.toLowerCase(),
        isNot(contains('7 poll')),
      );
    });

    test('imports wrapped folder .zip containing only course.json (no manifest.json)', () async {
      final courseJson = <String, dynamic>{
        'id': 'csc204_ds',
        'courseCode': 'CSC204',
        'title': 'Data Structures & Algorithms',
        'description': 'University course',
        'chapters': [
          {
            'chapterId': 'ch_1',
            'chapterNumber': 1,
            'title': 'Pointers and Complexity',
            'questions': [
              {
                'questionId': 'q_1',
                'type': 'multiple_choice',
                'questionText': 'What is the worst-case complexity of Binary Search?',
                'choices': ['O(1)', 'O(log n)', 'O(n)', 'O(n^2)'],
                'answer': 'B',
                'explanation': 'Halves the search space on every step.',
              },
              {
                'questionId': 'q_2',
                'type': 'multiple_choice',
                'question': 'What prints for `*ptr` trace?',
                'codeSnippet': r'int x = 5;\nint *ptr = &x;\nprintf("%d", *ptr);',
                'options': ['0', '5', 'Address of x', 'Compile error'],
                'correctIndex': 1,
                'explanation': 'Dereferencing `ptr` reads 5.',
              },
            ],
          },
        ],
      };

      final zipBytes = BtxPackageService.buildRawZipBytes({
        'CSC204_Course/course.json': Uint8List.fromList(utf8.encode(jsonEncode(courseJson))),
      });

      final inspection = BtxPackageService.inspectBtxBytes(
        zipBytes,
        fileName: 'CSC204_Course.zip',
      );

      expect(inspection.isValid, isTrue, reason: inspection.errorMessage ?? '');
      expect(inspection.course, isNotNull);
      final parsedQs = inspection.course!.effectiveChapters.first.assessments.first.questions;
      expect(parsedQs, hasLength(2));
      expect(parsedQs[0].options, ['O(1)', 'O(log n)', 'O(n)', 'O(n^2)']);
      expect(parsedQs[0].correctOptionIndex, 1);
      expect(parsedQs[1].correctOptionIndex, 1);
      expect(parsedQs[1].codeSnippet, contains('\n'));
    });

    test('rejects objective question with blank/empty options instead of showing empty boxes', () async {
      final badCourse = <String, dynamic>{
        'id': 'bad_empty_opt',
        'courseCode': 'ERR101',
        'title': 'Broken Options Test',
        'chapters': [
          {
            'chapterId': 'ch_1',
            'title': 'Chapter 1',
            'quizzes': [
              {
                'quizId': 'q1',
                'title': 'Quiz 1',
                'questions': [
                  {
                    'questionId': 'bad_q1',
                    'type': 'multiple_choice',
                    'question': 'Broken choices?',
                    'options': ['Valid', '', 'Also valid', 'Fourth'],
                    'correctOptionIndex': 0,
                  },
                ],
              },
            ],
          },
        ],
      };

      final zipBytes = BtxPackageService.buildRawZipBytes({
        'course.json': Uint8List.fromList(utf8.encode(jsonEncode(badCourse))),
      });
      final inspection = BtxPackageService.inspectBtxBytes(
        zipBytes,
        fileName: 'bad_opts.zip',
      );

      expect(inspection.isValid, isFalse);
      expect(inspection.errorMessage, contains('non-empty options'));
    });

    test('normalizes choices/correctIndices/option map aliases cleanly', () {
      final res = BtxNormalizationLayer.normalizeQuestionMap(
        {
          'id': 'q_norm',
          'type': 'multiple_select',
          'prompt': 'Pick prime integers.',
          'choices': {'A': '2', 'B': '4', 'C': '5', 'D': '9'},
          'correctIndices': [0, 2],
        },
        jsonPath: 'course.json -> q_norm',
      );

      expect(res['question'], 'Pick prime integers.');
      expect(res['options'], isA<List>());
      expect(res['correctOptionIndices'], [0, 2]);
      expect(res['correctOptionIndex'], 0);
    });

    test('normalizes legacy noteBlocks (body/concept/warning/example) & Map cheatsheet cleanly', () async {
      final legacyCourse = <String, dynamic>{
        'id': 'math_complex_01',
        'courseCode': 'DBM20023',
        'title': 'Complex Numbers',
        'chapters': [
          {
            'chapterId': 'ch_1',
            'chapterNumber': 1,
            'title': 'Complex Number Fundamentals',
            'noteBlocks': [
              {
                'id': 'b1',
                'type': 'concept',
                'title': 'Why j Exists',
                'body': 'Imaginary unit j = sqrt(-1), so j^2 = -1.',
              },
              {
                'id': 'b2',
                'type': 'warning',
                'title': 'Subtraction Trap',
                'body': 'Minus in front flips every sign in the second bracket.',
              },
              {
                'id': 'b3',
                'type': 'example',
                'title': 'Step-by-Step Multiply',
                'items': ['Step 1: Expand FOIL', 'Step 2: Replace j^2 = -1'],
              },
            ],
            'cheatsheet': {
              'title': 'Complex Quick Formulas',
              'keyFormulas': [
                {'name': 'Modulus', 'formula': r'$|z| = \sqrt{a^2 + b^2}$', 'units': 'units'},
              ],
              'quickRules': ['Square negative terms positive inside modulus.'],
            },
            'quizzes': [
              {
                'quizId': 'q_prog',
                'title': 'Progressive Quiz',
                'questions': [
                  {
                    'questionId': 'q1',
                    'type': 'multiple_choice',
                    'difficulty': 'easy',
                    'question': 'What is j^2?',
                    'options': ['1', '-1', 'j', '0'],
                    'correctOptionIndex': 1,
                  },
                ],
              },
            ],
          },
        ],
      };

      final zipBytes = BtxPackageService.buildRawZipBytes({
        'course.json': Uint8List.fromList(utf8.encode(jsonEncode(legacyCourse))),
      });
      final inspection = BtxPackageService.inspectBtxBytes(zipBytes, fileName: 'complex.zip');

      expect(inspection.isValid, isTrue, reason: inspection.errorMessage ?? '');
      final ch = inspection.course!.effectiveChapters.first;
      expect(ch.noteBlocks, hasLength(3));
      expect(ch.noteBlocks[0].content, contains('j^2 = -1'));
      expect(ch.noteBlocks[1].type.name, 'calloutHighlight');
      expect(ch.noteBlocks[2].type.name, 'numberedList');
      expect(ch.cheatsheet, hasLength(2));
      expect(ch.cheatsheet[0].type.name, 'equation');
      expect(ch.cheatsheet[1].type.name, 'keyTakeaways');
    });

    test('latest BTX prompt mandates KaTeX math font, zero basics, syllabus method + easier method below', () async {
      final md = await BtxPromptLibraryService.loadPromptMarkdown();
      final txt = await BtxPromptLibraryService.loadPromptPlainText();
      expect(md, contains('easy'));
      expect(md, contains('expert'));
      expect(md, contains('calloutHighlight'));
      expect(md, contains('"content"'));
      expect(md, contains('KaTeX'));
      expect(md, contains('Cara Lagi Mudah'));
      expect(md, contains('Easier Method'));
      expect(md, contains('NEVER wrap math formulas'));
      expect(txt, contains('PROGRESSIVE QUIZ DIFFICULTY LADDER'));
      expect(txt, contains('MANDATORY MATH FONT (KaTeX)'));
    });

    testWidgets('buildEquationBlockContent renders KaTeX MathExpressionRenderer and prettifyOutsideMath preserves LaTeX', (tester) async {
      expect(
        FormattedStudyText.prettifyOutsideMath(r'Given -> $$\frac{V}{I} = R$$ and a <= b'),
        r'Given → $$\frac{V}{I} = R$$ and a ≤ b',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                FormattedStudyText.buildEquationBlockContent(
                  rawContent: r'$$x = \frac{-b \pm \sqrt{b^2 - 4ac}}{2a}$$',
                  colors: LearnColors.dark,
                  readingStyle: const TextStyle(fontSize: 15, color: Colors.white),
                ),
                FormattedStudyText.buildEquationBlockContent(
                  rawContent: 'V = I × R',
                  colors: LearnColors.dark,
                  readingStyle: const TextStyle(fontSize: 15, color: Colors.white),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(MathExpressionRenderer), findsNWidgets(2));
    });
  });

  group('FormattedStudyText & TerminalCodeBlock Code Rendering', () {
    testWidgets('renders CRLF fenced code blocks and trailing-space tags cleanly', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: FormattedStudyText(
                text: 'Trace this C snippet:\r\n'
                    '```c   \r\n'
                    'int x = 10;\r\n'
                    'printf("%d", x);\r\n'
                    '```\r\n'
                    'And inline ``*ptr`` stays intact.',
                baseStyle: TextStyle(fontSize: 15, color: Colors.white),
                colors: LearnColors.dark,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(TerminalCodeBlock), findsOneWidget);
      final block = tester.widget<TerminalCodeBlock>(find.byType(TerminalCodeBlock));
      expect(block.language, 'c');
      expect(block.code, 'int x = 10;\nprintf("%d", x);');
      expect(find.textContaining('*ptr'), findsOneWidget);
    });

    test('TerminalCodeBlock.normalizeCode unescapes single-line escaped code', () {
      final normalized = TerminalCodeBlock.normalizeCode(
        r'def solve(n):\n\treturn n * 2',
      );
      expect(normalized, 'def solve(n):\n  return n * 2');
    });
  });

  group('Subject Original Source Materials (Slides / PDF / Images)', () {
    test('classifies Slide, PDF, Gambar, and Dokumen extensions accurately', () {
      expect(SubjectSourceFilesService.classifyType('pptx'), 'Slide');
      expect(SubjectSourceFilesService.classifyType('ppt'), 'Slide');
      expect(SubjectSourceFilesService.classifyType('PDF'), 'PDF');
      expect(SubjectSourceFilesService.classifyType('png'), 'Gambar');
      expect(SubjectSourceFilesService.classifyType('jpg'), 'Gambar');
      expect(SubjectSourceFilesService.classifyType('docx'), 'Dokumen');
    });

    test('round-trips LearningTopic.sourceMaterials through JSON & LearnService attach/remove', () async {
      SharedPreferences.setMockInitialValues({});
      final topic = LearningTopic(
        id: 'subj_src_test',
        courseCode: 'EEE210',
        title: 'Complex Numbers',
        category: 'Engineering',
        summary: 'Test subject',
        videoUrl: '',
        videoDuration: '',
        keyNotes: const [],
        questions: const [],
      );
      await LearnService.instance.upsertCourse(topic);

      final pdfItem = LearnResourceItem(
        id: 'src_1',
        title: 'Complex_Notes.pdf',
        type: 'PDF',
        description: 'PDF · Bab 1',
        urlOrContent: '/tmp/Complex_Notes.pdf',
        extension: 'pdf',
        sizeBytes: 2048,
        chapterId: 'ch_1',
        addedBy: 'Lecturer',
      );
      final slideItem = LearnResourceItem(
        id: 'src_2',
        title: 'Lecture_Slides.pptx',
        type: 'Slide',
        description: 'Slide · PPTX',
        urlOrContent: '/tmp/Lecture_Slides.pptx',
        extension: 'pptx',
        sizeBytes: 1572864,
      );

      final updated = await LearnService.instance.attachSourceMaterials(
        'subj_src_test',
        [pdfItem, slideItem],
      );
      expect(updated, isNotNull);
      expect(updated!.sourceMaterials, hasLength(2));
      expect(updated.sourceMaterials[0].formattedSize, '2.0 KB');
      expect(updated.sourceMaterials[1].formattedSize, '1.5 MB');

      final jsonRoundTrip = LearningTopic.fromJson(updated.toJson());
      expect(jsonRoundTrip.sourceMaterials, hasLength(2));
      expect(jsonRoundTrip.sourceMaterials[1].title, 'Lecture_Slides.pptx');

      final afterRemove = await LearnService.instance.removeSourceMaterial(
        'subj_src_test',
        'src_1',
      );
      expect(afterRemove!.sourceMaterials, hasLength(1));
      expect(afterRemove.sourceMaterials.first.id, 'src_2');
    });
  });

  group('BTX Reader Perfection & Safe Repair (v5.2)', () {
    test('decodes UTF-8 BOM, trailing commas, __MACOSX junk, nested wrapper, and subtopic quizzes', () {
      const messyCourseJson = '\uFEFF{\n'
          '  "course": {\n'
          '    "id": "bom_wrap_course",\n'
          '    "courseCode": "BOM101",\n'
          '    "title": {"en": "Reader Resilience", "ms": "Ketahanan Pembaca",},\n'
          '    "chapters": [\n'
          '      {\n'
          '        "chapterId": "ch_1",\n'
          '        "title": {"en": "Chapter 1", "ms": "Bab 1"},\n'
          '        "notes": {"en": "Core formula notes.", "ms": "Nota formula teras."},\n'
          '        "subtopics": [\n'
          '          {\n'
          '            "title": {"en": "1.1 Basics", "ms": "1.1 Asas"},\n'
          '            "questions": [\n'
          '              {\n'
          '                "questionId": "bom_q1",\n'
          '                "type": "math_response",\n'
          '                "question": {"en": "What is 2 + 2?", "ms": "Berapakah 2 + 2?"},\n'
          '                "acceptableAnswers": ["4", "4.0",],\n'
          '                "sampleAnswer": "4",\n'
          '                "explanation": {"en": "2 + 2 = 4.", "ms": "2 + 2 = 4."},\n'
          '              },\n'
          '            ],\n'
          '          },\n'
          '        ],\n'
          '      },\n'
          '    ],\n'
          '  },\n'
          '}';

      final zipBytes = BtxPackageService.buildRawZipBytes({
        '__MACOSX/._course.json': Uint8List.fromList([0, 5, 22, 7]),
        './OuterFolder/InnerFolder/course.json':
            Uint8List.fromList(utf8.encode(messyCourseJson)),
      });

      final inspection = BtxPackageService.inspectBtxBytes(
        zipBytes,
        fileName: 'Reader_Resilience.zip',
      );
      expect(inspection.isValid, isTrue, reason: inspection.errorMessage ?? '');
      expect(inspection.course, isNotNull);
      expect(inspection.course!.effectiveChapters, hasLength(1));
      final ch = inspection.course!.effectiveChapters.first;
      expect(ch.noteBlocks, isNotEmpty);
      expect(ch.assessments.first.questions, hasLength(1));
      expect(ch.assessments.first.questions.first.id, 'bom_q1');
      expect(
        ch.assessments.first.questions.first.effectiveCanonicalTypeId,
        'numerical',
      );
    });

    test('trySafeRepairBytes fixes stale SHA-256 checksums and trailing commas cleanly', () {
      const brokenCourseJson = '{\n'
          '  "id": "stale_hash_course",\n'
          '  "title": {"en": "Stale Hash", "ms": "Hash Lama"},\n'
          '  "chapters": [{\n'
          '    "chapterId": "ch_1",\n'
          '    "quizzes": [{\n'
          '      "quizId": "qz_1",\n'
          '      "questions": [{\n'
          '        "questionId": "q_1",\n'
          '        "type": "multiple_choice",\n'
          '        "question": "Pick A",\n'
          '        "options": ["A", "B", "C", "D"],\n'
          '        "correctOptionIndex": 0,\n'
          '        "explanation": "A is right.",\n'
          '      }]\n'
          '    }]\n'
          '  }]\n'
          '}';
      final staleZip = BtxPackageService.buildRawZipBytes({
        'manifest.json': Uint8List.fromList(utf8.encode(jsonEncode({
          'format': 'BTX',
          'formatVersion': '1.0',
          'packageId': 'btx_stale_1',
          'packageType': 'course',
          'title': 'Stale Hash',
          'description': 'desc',
          'language': 'en',
          'contentSha256':
              '0000000000000000000000000000000000000000000000000000000000000000',
        }))),
        'course.json': Uint8List.fromList(utf8.encode(brokenCourseJson)),
      });

      final initial = BtxPackageService.inspectBtxBytes(staleZip);
      expect(initial.isValid, isFalse);
      expect(initial.canSafeRepair, isTrue);

      final repaired = BtxPackageService.trySafeRepairBytes(staleZip);
      expect(repaired.success, isTrue, reason: repaired.errorMessage ?? '');
      expect(repaired.inspection?.isValid, isTrue);
    });
  });
}
