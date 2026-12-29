import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cloudex/models/quiz_learning_model.dart';
import 'package:cloudex/screens/btx_creator_prompt_screen.dart';
import 'package:cloudex/screens/btx_studio_screen.dart';
import 'package:cloudex/services/btx_package_service.dart';
import 'package:cloudex/services/btx_prompt_library_service.dart';
import 'package:cloudex/services/learn_service.dart';

Uint8List _encodeTestZip(Map<String, Uint8List> files) {
  final out = BytesBuilder(copy: false);
  final centralDir = BytesBuilder(copy: false);
  int offset = 0;
  int entryCount = 0;

  for (final entry in files.entries) {
    final nameBytes = utf8.encode(entry.key);
    final data = entry.value;

    final lfh = ByteData(30);
    lfh.setUint32(0, 0x04034b50, Endian.little);
    lfh.setUint16(4, 20, Endian.little);
    lfh.setUint16(6, 0x0800, Endian.little);
    lfh.setUint16(8, 0, Endian.little);
    lfh.setUint32(14, 0, Endian.little);
    lfh.setUint32(18, data.length, Endian.little);
    lfh.setUint32(22, data.length, Endian.little);
    lfh.setUint16(26, nameBytes.length, Endian.little);
    lfh.setUint16(28, 0, Endian.little);

    out.add(lfh.buffer.asUint8List());
    out.add(nameBytes);
    out.add(data);

    final cdh = ByteData(46);
    cdh.setUint32(0, 0x02014b50, Endian.little);
    cdh.setUint16(4, 20, Endian.little);
    cdh.setUint16(6, 20, Endian.little);
    cdh.setUint16(8, 0x0800, Endian.little);
    cdh.setUint32(20, data.length, Endian.little);
    cdh.setUint32(24, data.length, Endian.little);
    cdh.setUint16(28, nameBytes.length, Endian.little);
    cdh.setUint32(42, offset, Endian.little);

    centralDir.add(cdh.buffer.asUint8List());
    centralDir.add(nameBytes);

    offset += 30 + nameBytes.length + data.length;
    entryCount++;
  }

  final cdBytes = centralDir.toBytes();
  out.add(cdBytes);

  final eocd = ByteData(22);
  eocd.setUint32(0, 0x06054b50, Endian.little);
  eocd.setUint16(8, entryCount, Endian.little);
  eocd.setUint16(10, entryCount, Endian.little);
  eocd.setUint32(12, cdBytes.length, Endian.little);
  eocd.setUint32(16, offset, Endian.little);
  out.add(eocd.buffer.asUint8List());

  return out.toBytes();
}

LearningTopic _sampleCourse() {
  return const LearningTopic(
    id: 'btx_eng_test_001',
    packageId: 'btx_eng_test_001',
    courseCode: 'ENG-101',
    title: 'Engineering Science Test',
    category: 'Engineering',
    summary: 'Test course for BTX v1.0 specification.',
    videoUrl: '',
    videoDuration: '5 min',
    keyNotes: ['Ohm Law: V = I * R'],
    questions: [
      QuizQuestion(
        id: 'Q001',
        question: 'What is the SI unit of resistance?',
        type: QuizQuestionType.multipleChoice,
        options: ['Volt', 'Ampere', 'Ohm', 'Watt'],
        correctOptionIndex: 2,
        explanation: 'Resistance is measured in Ohms.',
      ),
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('BTX Format & 15-Stage Validator', () {
    test('Validates and round-trips a complete BTX v1.0 package', () {
      final course = _sampleCourse();
      final bytes = BtxPackageService.buildBtxZipBytes(course: course);
      final inspection = BtxPackageService.inspectBtxBytes(
        bytes,
        fileName: 'engineering.btx',
      );

      expect(inspection.isValid, isTrue);
      expect(inspection.report.status, BtxValidationStatus.valid);
      expect(inspection.manifest?.format, 'BTX');
      expect(inspection.manifest?.formatVersion, '1.0');
      expect(inspection.manifest?.packageType, 'course');
      expect(inspection.manifest?.checksumAlgorithm, 'SHA-256');
      expect(inspection.archiveFiles.keys, contains('manifest.json'));
      expect(inspection.archiveFiles.keys, contains('course.json'));
      expect(inspection.archiveFiles.keys, contains('lessons/lesson_001.json'));
      expect(inspection.archiveFiles.keys, contains('schemas/btx_schema_version.json'));
      expect(inspection.course?.id, course.id);
      expect(inspection.course?.questions.first.id, 'Q001');
    });

    test('Rejects missing manifest.json', () {
      final zip = _encodeTestZip({
        'course.json': Uint8List.fromList(utf8.encode('{}')),
      });
      final res = BtxPackageService.inspectBtxBytes(zip);
      expect(res.isValid, isFalse);
      expect(res.errorMessage, contains('manifest.json'));
    });

    test('Rejects invalid JSON in manifest.json', () {
      final zip = _encodeTestZip({
        'manifest.json': Uint8List.fromList(utf8.encode('{bad json')),
      });
      final res = BtxPackageService.inspectBtxBytes(zip);
      expect(res.isValid, isFalse);
      expect(res.errorMessage, contains('Invalid JSON'));
    });

    test('Rejects unsupported BTX version 2.0', () {
      final zip = _encodeTestZip({
        'manifest.json': Uint8List.fromList(utf8.encode(jsonEncode({
          'format': 'BTX',
          'formatVersion': '2.0',
          'packageId': 'pkg_1',
          'title': 'Test',
        }))),
        'course.json': Uint8List.fromList(utf8.encode('{}')),
      });
      final res = BtxPackageService.inspectBtxBytes(zip);
      expect(res.isValid, isFalse);
      expect(res.errorMessage, contains('Unsupported BTX version: 2.0'));
    });

    test('Rejects missing course.json', () {
      final zip = _encodeTestZip({
        'manifest.json': Uint8List.fromList(utf8.encode(jsonEncode({
          'format': 'BTX',
          'formatVersion': '1.0',
          'packageId': 'pkg_1',
          'title': 'Test',
        }))),
      });
      final res = BtxPackageService.inspectBtxBytes(zip);
      expect(res.isValid, isFalse);
      expect(res.errorMessage, contains('course.json'));
    });

    test('Rejects duplicate question IDs', () {
      const course = LearningTopic(
        id: 'dup_q',
        title: 'Dup Q',
        category: 'Science',
        summary: 'Summary',
        videoUrl: '',
        videoDuration: '1m',
        keyNotes: ['Note'],
        questions: [
          QuizQuestion(
            id: 'Q001',
            question: 'First?',
            options: ['A', 'B'],
            correctOptionIndex: 0,
            explanation: 'Exp',
          ),
          QuizQuestion(
            id: 'Q001',
            question: 'Second?',
            options: ['A', 'B'],
            correctOptionIndex: 1,
            explanation: 'Exp',
          ),
        ],
      );
      final bytes = BtxPackageService.buildBtxZipBytes(course: course);
      final res = BtxPackageService.inspectBtxBytes(bytes);
      expect(res.isValid, isFalse);
      expect(res.errorMessage, contains('Duplicate question ID'));
    });

    test('Detects missing referenced media file', () {
      const course = LearningTopic(
        id: 'missing_media',
        title: 'Media Test',
        category: 'Engineering',
        summary: 'Summary',
        videoUrl: '',
        videoDuration: '1m',
        keyNotes: ['Note'],
        questions: [
          QuizQuestion(
            id: 'Q005',
            question: 'Identify the component.',
            type: QuizQuestionType.imageQuestion,
            imageUrl: 'media/images/circuit_01.png',
            options: ['Resistor', 'Capacitor'],
            correctOptionIndex: 0,
            explanation: 'Resistor.',
          ),
        ],
      );
      final bytes = BtxPackageService.buildBtxZipBytes(course: course);
      final res = BtxPackageService.inspectBtxBytes(bytes);
      expect(res.isValid, isFalse);
      expect(res.errorMessage, contains('Missing media file: media/images/circuit_01.png'));
    });

    test('Detects unknown answer option reference', () {
      const course = LearningTopic(
        id: 'bad_opt',
        title: 'Bad Option',
        category: 'Engineering',
        summary: 'Summary',
        videoUrl: '',
        videoDuration: '1m',
        keyNotes: ['Note'],
        questions: [
          QuizQuestion(
            id: 'Q005',
            question: 'Pick one',
            type: QuizQuestionType.multipleChoice,
            options: ['A', 'B', 'C', 'D'],
            correctOptionIndex: 4,
            explanation: 'Out of range.',
          ),
        ],
      );
      final bytes = BtxPackageService.buildBtxZipBytes(course: course);
      final res = BtxPackageService.inspectBtxBytes(bytes);
      expect(res.isValid, isFalse);
      expect(res.errorMessage, contains('Question Q005 references an unknown answer option'));
    });

    test('Rejects SHA-256 checksum mismatch', () {
      final zip = _encodeTestZip({
        'manifest.json': Uint8List.fromList(utf8.encode(jsonEncode({
          'format': 'BTX',
          'formatVersion': '1.0',
          'packageId': 'pkg_sha',
          'title': 'SHA Test',
          'contentSha256': '00000000000000000000000000000000',
        }))),
        'course.json': Uint8List.fromList(utf8.encode(jsonEncode(
          _sampleCourse().toJson(),
        ))),
      });
      final res = BtxPackageService.inspectBtxBytes(zip);
      expect(res.isValid, isFalse);
      expect(res.errorMessage, contains('SHA-256'));
    });
  });

  group('Archive Security Checks', () {
    test('Rejects path traversal entries', () {
      final zip = _encodeTestZip({
        '../evil.txt': Uint8List.fromList(utf8.encode('bad')),
      });
      final res = BtxPackageService.inspectBtxBytes(zip);
      expect(res.isValid, isFalse);
      expect(res.errorMessage, contains('unsafe archive path'));
    });

    test('Rejects absolute paths', () {
      final zip = _encodeTestZip({
        '/etc/passwd': Uint8List.fromList(utf8.encode('bad')),
      });
      final res = BtxPackageService.inspectBtxBytes(zip);
      expect(res.isValid, isFalse);
      expect(res.errorMessage, contains('unsafe archive path'));
    });

    test('Rejects executable scripts (.js, .sh)', () {
      final zip = _encodeTestZip({
        'scripts/payload.js': Uint8List.fromList(utf8.encode('alert(1)')),
      });
      final res = BtxPackageService.inspectBtxBytes(zip);
      expect(res.isValid, isFalse);
      expect(res.errorMessage, contains('Executable script'));
    });

    test('Enforces maxExtractedSizeBytes & maxFileCount limits', () {
      final bytes = BtxPackageService.buildBtxZipBytes(course: _sampleCourse());
      final tooManyFiles = BtxPackageService.inspectBtxBytes(
        bytes,
        limits: const BtxValidationLimits(maxFileCount: 2),
      );
      expect(tooManyFiles.isValid, isFalse);

      final tooLarge = BtxPackageService.inspectBtxBytes(
        bytes,
        limits: const BtxValidationLimits(maxExtractedSizeBytes: 50),
      );
      expect(tooLarge.isValid, isFalse);
    });

    test('Rejects invalid/corrupted archive bytes', () {
      final res = BtxPackageService.inspectBtxBytes(
        Uint8List.fromList([1, 2, 3, 4, 5, 6]),
      );
      expect(res.isValid, isFalse);
    });

    test('Accepts valid BTX inside .zip without manual renaming', () {
      final bytes = BtxPackageService.buildBtxZipBytes(course: _sampleCourse());
      final res = BtxPackageService.inspectBtxBytes(
        bytes,
        fileName: 'Engineering_Science_Chapter_01.zip',
      );
      expect(res.isValid, isTrue);
      expect(res.containerFormat, BtxContainerFormat.zip);
      expect(res.report.infos, isNotEmpty);
      expect(res.course?.title, 'Engineering Science Test');
    });

    test('Accepts valid BTX inside wrong extension (.bin) with warning', () {
      final bytes = BtxPackageService.buildBtxZipBytes(course: _sampleCourse());
      final res = BtxPackageService.inspectBtxBytes(
        bytes,
        fileName: 'downloaded_package.bin',
      );
      expect(res.isValid, isTrue);
      expect(res.containerFormat, BtxContainerFormat.otherArchive);
      expect(res.report.status, BtxValidationStatus.validWithWarnings);
    });

    test('Detects BYTEX_AI_STUDIO/app.py and repairs safely on working copy', () {
      final course = _sampleCourse();
      final bytes = BtxPackageService.buildBtxZipBytes(
        course: course,
        extraAssets: {
          'BYTEX_AI_STUDIO/app.py':
              Uint8List.fromList(utf8.encode('print("hello")')),
        },
      );
      final bad = BtxPackageService.inspectBtxBytes(
        bytes,
        fileName: 'ai_output.zip',
      );
      expect(bad.isValid, isFalse);
      expect(bad.canSafeRepair, isTrue);
      expect(bad.forbiddenFiles.map((f) => f.path),
          contains('BYTEX_AI_STUDIO/app.py'));

      final repaired = BtxPackageService.trySafeRepairBytes(
        bytes,
        fileName: 'ai_output.zip',
      );
      expect(repaired.success, isTrue);
      expect(repaired.removedPaths, contains('BYTEX_AI_STUDIO/app.py'));
      expect(repaired.inspection?.isValid, isTrue);
      expect(repaired.inspection?.course?.id, course.id);
    });

    test('Rejects executable binary disguised as .txt', () {
      final bytes = BtxPackageService.buildBtxZipBytes(
        course: _sampleCourse(),
        extraAssets: {
          'media/documents/notes.txt': Uint8List.fromList([0x4D, 0x5A, 0x90, 0x00]),
        },
      );
      final res = BtxPackageService.inspectBtxBytes(bytes);
      expect(res.isValid, isFalse);
      expect(res.forbiddenFiles.map((f) => f.path),
          contains('media/documents/notes.txt'));
    });

    test('importBtxBytes honours cancellation without registering course', () async {
      final bytes = BtxPackageService.buildBtxZipBytes(course: _sampleCourse());
      final res = await BtxPackageService.importBtxBytes(
        bytes,
        originalFileName: 'cancel_test.btx',
        isCancelled: () => true,
      );
      expect(res.isValid, isFalse);
      expect(res.errorMessage, contains('cancelled'));
    });
  });

  group('Export & Prompt Library & Idempotent Progress', () {
    test('exportCourseToBtxFile writes validated .btx archive', () async {
      final tmpDir = await Directory.systemTemp.createTemp('btx_export_test_');
      try {
        final dest = File('${tmpDir.path}/exported.btx');
        await BtxPackageService.exportCourseToBtxFile(
          course: _sampleCourse(),
          destinationFile: dest,
          contentVersion: '1.0.2',
        );
        expect(await dest.exists(), isTrue);
        final recheck = BtxPackageService.inspectBtxBytes(
          await dest.readAsBytes(),
          fileName: dest.path,
        );
        expect(recheck.isValid, isTrue);
        expect(recheck.manifest?.contentVersion, '1.0.2');
        expect(recheck.course?.id, 'btx_eng_test_001');
      } finally {
        await tmpDir.delete(recursive: true);
      }
    });

    test('Official BTX Creator Prompt is complete and contains no secrets', () async {
      final md = await BtxPromptLibraryService.loadPromptMarkdown();
      expect(md, contains('OFFICIAL CLOUDEX BTX CREATOR PROMPT'));
      expect(md, contains('Bytex Teaching eXchange'));
      expect(md, contains('MANIFEST.JSON'));
      expect(md, isNot(contains('hf_')));
      expect(md, isNot(contains('AIza')));
      expect(BtxPromptLibraryService.officialV1.supportedSchemaVersion, '1.0');
    });

    test('LearnService prevents duplicate XP for identical attemptId', () async {
      final learn = LearnService.instance;
      await learn.ensureInitialized();
      final xpBefore = learn.totalXp;

      await learn.recordQuizCompletion(
        attemptId: 'unique_attempt_123',
        courseId: 'eng_101',
        chapterId: 'ch_1',
        assessmentId: 'quiz_1',
        assessmentTitle: 'Quiz 1',
        correctCount: 5,
        totalQuestions: 5,
        durationSeconds: 30,
        config: const GamificationConfig(),
      );
      final xpAfterFirst = learn.totalXp;
      expect(xpAfterFirst, greaterThan(xpBefore));

      await learn.recordQuizCompletion(
        attemptId: 'unique_attempt_123',
        courseId: 'eng_101',
        chapterId: 'ch_1',
        assessmentId: 'quiz_1',
        assessmentTitle: 'Quiz 1',
        correctCount: 5,
        totalQuestions: 5,
        durationSeconds: 30,
        config: const GamificationConfig(),
      );
      expect(learn.totalXp, equals(xpAfterFirst));
    });
  });

  group('BTX UI Theme Support', () {
    testWidgets('BtxCreatorPromptScreen renders in Light & OLED Dark Mode',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.light(),
          home: const BtxCreatorPromptScreen(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('BTX Creator Prompt'), findsWidgets);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: const BtxCreatorPromptScreen(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('BTX Creator Prompt'), findsWidgets);
    });

    testWidgets('BtxStudioScreen renders cleanly', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: const BtxStudioScreen(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('BTX Studio'), findsOneWidget);
      expect(find.text('My BTX Packages'), findsOneWidget);
    });
  });

  group('Critical BTX Format Engine Correction (8 End-to-End Scenarios)', () {
    test('1. Real ZIP containing valid BTX content passes', () {
      final zipBytes = BtxPackageService.buildBtxZipBytes(course: _sampleCourse());
      expect(BtxPackageService.isZipSignature(zipBytes), isTrue);
      final res = BtxPackageService.inspectBtxBytes(
        zipBytes,
        fileName: 'Engineering_Science.zip',
      );
      expect(res.isValid, isTrue);
      expect(res.containerFormat, BtxContainerFormat.zip);
      expect(res.course?.title, 'Engineering Science Test');
    });

    test('2. ZIP renamed to .btx (still valid ZIP archive) passes', () {
      final zipBytes = BtxPackageService.buildBtxZipBytes(course: _sampleCourse());
      final res = BtxPackageService.inspectBtxBytes(
        zipBytes,
        fileName: 'Engineering_Science.btx',
      );
      expect(res.isValid, isTrue);
      expect(res.containerFormat, BtxContainerFormat.btx);
      expect(res.course?.effectiveChapters, isNotEmpty);
    });

    test('3. Plain text file renamed to .btx is rejected clearly', () {
      final fakeText = Uint8List.fromList(
        utf8.encode('This is just plain text pretending to be a .btx file.'),
      );
      expect(BtxPackageService.isZipSignature(fakeText), isFalse);
      final res = BtxPackageService.inspectBtxBytes(
        fakeText,
        fileName: 'fake_course.btx',
      );
      expect(res.isValid, isFalse);
      expect(res.errorMessage?.toLowerCase(), contains('not a valid binary zip'));
    });

    test('4. Empty .btx file is rejected clearly', () {
      final emptyBytes = Uint8List(0);
      final res = BtxPackageService.inspectBtxBytes(
        emptyBytes,
        fileName: 'empty.btx',
      );
      expect(res.isValid, isFalse);
      expect(res.errorMessage?.toLowerCase(), contains('empty'));
    });

    test('5. Corrupted ZIP is rejected', () {
      final validBytes = BtxPackageService.buildBtxZipBytes(course: _sampleCourse());
      final corrupted = Uint8List.fromList(validBytes.sublist(0, 45));
      final res = BtxPackageService.inspectBtxBytes(
        corrupted,
        fileName: 'corrupted.zip',
      );
      expect(res.isValid, isFalse);
      expect(res.errorMessage?.toLowerCase(), contains('corrupted'));
    });

    test('6. Valid ZIP with missing manifest.json is rejected', () {
      final noManifest = _buildRawZip({
        'course.json': Uint8List.fromList(utf8.encode('{"title":"No Manifest"}')),
      });
      final res = BtxPackageService.inspectBtxBytes(
        noManifest,
        fileName: 'missing_manifest.zip',
      );
      expect(res.isValid, isFalse);
      expect(res.errorMessage, contains('manifest.json'));
    });

    test('7. Valid package containing executable files is rejected', () {
      final bytes = BtxPackageService.buildBtxZipBytes(
        course: _sampleCourse(),
        extraAssets: {
          'tools/runner.py': Uint8List.fromList(utf8.encode('print("bad")')),
          'bin/payload.exe': Uint8List.fromList([0x4D, 0x5A, 0x90, 0x00]),
        },
      );
      final res = BtxPackageService.inspectBtxBytes(
        bytes,
        fileName: 'with_exec.zip',
      );
      expect(res.isValid, isFalse);
      expect(res.forbiddenFiles.length, 2);
    });

    test('8. Package with actual lessons, quizzes, and media passes & exports real .btx', () async {
      final fakePng = Uint8List.fromList([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
      ]);
      const course = LearningTopic(
        id: 'eng_media_course',
        courseCode: 'ENG-202',
        title: 'Circuit Analysis with Media',
        category: 'Engineering',
        summary: 'Real lessons, quizzes, and diagram media.',
        videoUrl: '',
        videoDuration: '0:00',
        keyNotes: ['Ohm Law'],
        questions: [
          QuizQuestion(
            id: 'q_img_1',
            type: QuizQuestionType.imageQuestion,
            question: 'Identify the resistor diagram.',
            options: ['Resistor', 'Capacitor'],
            correctOptionIndex: 0,
            explanation: 'Color bands indicate a resistor.',
            imageUrl: 'media/images/resistor.png',
          ),
        ],
        chapters: [
          LearnChapter(
            id: 'ch_1',
            number: 1,
            title: 'Resistors',
            description: 'Ohm law fundamentals.',
            noteBlocks: [
              StudyNoteBlock(
                id: 'nb_1',
                type: StudyNoteBlockType.paragraph,
                title: 'Ohm Law',
                content: 'V = I * R describes linear resistance.',
              ),
            ],
            assessments: [
              LearnQuizAssessment(
                id: 'quiz_ch_1',
                title: 'Chapter 1 Quiz',
                kind: LearnAssessmentKind.interactiveQuiz,
                questions: [
                  QuizQuestion(
                    id: 'q_ch_1',
                    question: 'What is V when I=2A and R=5Ω?',
                    options: ['10 V', '2.5 V', '7 V', '3 V'],
                    correctOptionIndex: 0,
                    explanation: 'V = 2 * 5 = 10 V.',
                  ),
                ],
              ),
            ],
          ),
        ],
      );

      final zipBytes = BtxPackageService.buildBtxZipBytes(
        course: course,
        extraAssets: {'media/images/resistor.png': fakePng},
      );
      final inspection = BtxPackageService.inspectBtxBytes(
        zipBytes,
        fileName: 'Circuit_Analysis.zip',
      );
      expect(inspection.isValid, isTrue);
      expect(inspection.report.lessonCount, greaterThanOrEqualTo(1));
      expect(inspection.report.quizCount, greaterThanOrEqualTo(1));
      expect(inspection.report.imageCount, 1);

      final tmpDir = await Directory.systemTemp.createTemp('btx_export_e2e_');
      try {
        final exportedFile = await BtxPackageService.exportCourseToBtxFile(
          course: course,
          destinationFile: File('${tmpDir.path}/Circuit_Analysis.btx'),
          extraAssets: {'media/images/resistor.png': fakePng},
        );
        final exportedBytes = await exportedFile.readAsBytes();
        expect(BtxPackageService.isZipSignature(exportedBytes), isTrue);
        final recheck = BtxPackageService.inspectBtxBytes(
          exportedBytes,
          fileName: exportedFile.path,
        );
        expect(recheck.isValid, isTrue);
      } finally {
        await tmpDir.delete(recursive: true);
      }
    });

    test('Rejects archive with only manifest.json & empty course.json', () {
      final emptyCourse = jsonEncode({'title': 'Empty Course'});
      final bytes = _buildRawZip({
        'manifest.json': Uint8List.fromList(utf8.encode(jsonEncode({
          'format': 'BTX',
          'formatVersion': '1.0',
          'packageId': 'pkg_empty',
          'title': 'Empty Course',
          'entryCourseFile': 'course.json',
        }))),
        'course.json': Uint8List.fromList(utf8.encode(emptyCourse)),
      });
      final res = BtxPackageService.inspectBtxBytes(bytes, fileName: 'empty_content.zip');
      expect(res.isValid, isFalse);
    });

    test('Rejects package with missing referenced media file in question', () {
      const course = LearningTopic(
        id: 'missing_media_course',
        title: 'Missing Media',
        category: 'Science',
        summary: 'Test missing media',
        videoUrl: '',
        videoDuration: '0:00',
        keyNotes: [],
        questions: [
          QuizQuestion(
            id: 'q1',
            question: 'Look at image',
            options: ['A', 'B', 'C', 'D'],
            correctOptionIndex: 0,
            explanation: 'A',
            imageUrl: 'media/images/does_not_exist.png',
          ),
        ],
      );
      final bytes = BtxPackageService.buildBtxZipBytes(course: course);
      final res = BtxPackageService.inspectBtxBytes(bytes, fileName: 'missing_media.zip');
      expect(res.isValid, isFalse);
      expect(res.errorMessage, contains('does_not_exist.png'));
    });

    test('Prompt library instructs AI to generate real downloadable .zip archive', () async {
      final txt = await File('assets/btx/prompts/btx_creator_v1.0.txt').readAsString();
      final md = await File('assets/btx/prompts/btx_creator_v1.0.md').readAsString();
      expect(
        txt,
        contains('Generate a real downloadable ZIP archive containing a complete BTX v1.0 educational package'),
      );
      expect(
        md,
        contains('Generate a real downloadable ZIP archive containing a complete BTX v1.0 educational package'),
      );
    });

    test('Bilingual EN+MS BTX package parses localized notes, options & answers accurately', () {
      final manifest = jsonEncode({
        'format': 'BTX',
        'formatVersion': '1.0',
        'packageId': 'btx_bilingual_01',
        'packageType': 'course',
        'title': 'Ohm Law Bilingual',
        'packageName': 'Ohm Law Bilingual',
        'packageDescription': 'Bilingual test course',
        'createdAt': '2026-11-13T10:00:00Z',
        'creator': 'CloudeX Test',
        'files': ['manifest.json', 'course.json'],
      });
      final courseJson = jsonEncode({
        'id': 'ohm_bilingual',
        'courseCode': 'EEE-101',
        'title': {'en': 'Ohm Law Basics', 'ms': 'Asas Hukum Ohm'},
        'summary': {'en': 'Learn voltage and current simply.', 'ms': 'Pelajari voltan dan arus dengan mudah.'},
        'chapters': [
          {
            'id': 'ch1',
            'number': 1,
            'title': {'en': 'Chapter 1: Voltage', 'ms': 'Bab 1: Voltan'},
            'description': {'en': 'Simple intro', 'ms': 'Pengenalan mudah'},
            'sections': [
              {
                'id': 'sec1',
                'type': 'heading',
                'title': {'en': 'What is Voltage?', 'ms': 'Apakah itu Voltan?'},
                'content': {'en': 'Voltage pushes electric charge.', 'ms': 'Voltan menolak cas elektrik.'},
                'extraDetail': {'en': 'Think of water pressure in a pipe.', 'ms': 'Bayangkan tekanan air dalam paip.'},
                'stepTag': 'Step 1',
              },
              {
                'id': 'sec2',
                'type': 'equation',
                'title': {'en': 'Worked Calculation', 'ms': 'Pengiraan Langkah demi Langkah'},
                'content': {
                  'en': 'Step 1: V = I x R\nStep 2: I = 2 A, R = 5 ohm\nStep 3: V = 2 x 5 = 10 V',
                  'ms': 'Langkah 1: V = I x R\nLangkah 2: I = 2 A, R = 5 ohm\nLangkah 3: V = 2 x 5 = 10 V',
                },
              },
            ],
            'quizzes': [
              {
                'id': 'qset_1',
                'title': {'en': 'Quick Check', 'ms': 'Semakan Pantas'},
                'questions': [
                  {
                    'questionId': 'Q001',
                    'type': 'multiple_choice',
                    'question': {'en': 'What is the function of a capacitor?', 'ms': 'Apakah fungsi kapasitor?'},
                    'options': [
                      {'id': 'A', 'text': {'en': 'Store electrical energy', 'ms': 'Menyimpan tenaga elektrik'}},
                      {'id': 'B', 'text': {'en': 'Generate heat only', 'ms': 'Menjana haba sahaja'}},
                      {'id': 'C', 'text': {'en': 'Amplify current gain', 'ms': 'Menguatkan gandaan arus'}},
                      {'id': 'D', 'text': {'en': 'Step down AC voltage', 'ms': 'Menurunkan voltan AC'}},
                    ],
                    'correctAnswer': ['A'],
                    'explanation': {'en': 'Capacitors store charge in an electric field.', 'ms': 'Kapasitor menyimpan cas dalam medan elektrik.'},
                    'hint': {'en': 'Think about temporary energy storage.', 'ms': 'Fikir tentang simpanan tenaga sementara.'},
                  },
                ],
              },
            ],
          },
        ],
      });

      final bytes = _buildRawZip({
        'manifest.json': Uint8List.fromList(utf8.encode(manifest)),
        'course.json': Uint8List.fromList(utf8.encode(courseJson)),
      });
      final inspection = BtxPackageService.inspectBtxBytes(bytes, fileName: 'bilingual.zip');
      expect(inspection.isValid, isTrue);
      expect(inspection.report.isFullyBilingual, isTrue);
      expect(inspection.course, isNotNull);

      final course = inspection.course!;
      expect(course.localizedTitle('en'), 'Ohm Law Basics');
      expect(course.localizedTitle('ms'), 'Asas Hukum Ohm');
      expect(course.videoUrl, isEmpty);
      expect(course.effectiveChapters.first.videoLessons, isEmpty);

      final q = course.effectiveChapters.first.assessments.first.questions.first;
      expect(q.correctOptionIndex, 0);
      expect(q.localizedQuestion('en'), 'What is the function of a capacitor?');
      expect(q.localizedQuestion('ms'), 'Apakah fungsi kapasitor?');
      expect(q.localizedOptions('ms')[0], 'Menyimpan tenaga elektrik');
      expect(q.localizedHint('ms'), 'Fikir tentang simpanan tenaga sementara.');
      expect(q.localizedExplanation('ms'), 'Kapasitor menyimpan cas dalam medan elektrik.');

      final block = course.effectiveChapters.first.noteBlocks.first;
      expect(block.localizedExtraDetail('en'), 'Think of water pressure in a pipe.');
      expect(block.localizedExtraDetail('ms'), 'Bayangkan tekanan air dalam paip.');
      expect(block.stepTag, 'Step 1');
    });

    test('Missing or invalid objective correctAnswer is rejected (never silently invented)', () {
      final manifest = jsonEncode({
        'format': 'BTX',
        'formatVersion': '1.0',
        'packageId': 'btx_bad_ans',
        'packageType': 'course',
        'title': 'Broken Quiz',
        'packageName': 'Broken Quiz',
        'createdAt': '2026-11-13T10:00:00Z',
        'files': ['manifest.json', 'course.json'],
      });
      final missingAnsCourse = jsonEncode({
        'id': 'broken_1',
        'title': {'en': 'Broken Quiz', 'ms': 'Kuiz Rosak'},
        'chapters': [
          {
            'id': 'ch1',
            'title': {'en': 'Ch 1', 'ms': 'Bab 1'},
            'quizzes': [
              {
                'id': 'qz1',
                'title': {'en': 'Quiz 1', 'ms': 'Kuiz 1'},
                'questions': [
                  {
                    'questionId': 'Q1',
                    'type': 'multiple_choice',
                    'question': {'en': 'Pick A', 'ms': 'Pilih A'},
                    'options': [
                      {'id': 'A', 'text': {'en': 'Opt A', 'ms': 'Pilihan A'}},
                      {'id': 'B', 'text': {'en': 'Opt B', 'ms': 'Pilihan B'}},
                      {'id': 'C', 'text': {'en': 'Opt C', 'ms': 'Pilihan C'}},
                      {'id': 'D', 'text': {'en': 'Opt D', 'ms': 'Pilihan D'}},
                    ],
                  },
                ],
              },
            ],
          },
        ],
      });
      final bytes1 = _buildRawZip({
        'manifest.json': Uint8List.fromList(utf8.encode(manifest)),
        'course.json': Uint8List.fromList(utf8.encode(missingAnsCourse)),
      });
      final res1 = BtxPackageService.inspectBtxBytes(bytes1, fileName: 'missing_ans.zip');
      expect(res1.isValid, isFalse);
      expect(res1.report.errors.map((e) => e.message).join(' '), contains('correctAnswer'));

      final invalidRefCourse = jsonEncode({
        'id': 'broken_2',
        'title': {'en': 'Bad Ref', 'ms': 'Rujukan Salah'},
        'chapters': [
          {
            'id': 'ch1',
            'title': {'en': 'Ch 1', 'ms': 'Bab 1'},
            'quizzes': [
              {
                'id': 'qz1',
                'title': {'en': 'Quiz 1', 'ms': 'Kuiz 1'},
                'questions': [
                  {
                    'questionId': 'Q1',
                    'type': 'multiple_choice',
                    'question': {'en': 'Pick Z', 'ms': 'Pilih Z'},
                    'options': [
                      {'id': 'A', 'text': {'en': 'Opt A', 'ms': 'Pilihan A'}},
                      {'id': 'B', 'text': {'en': 'Opt B', 'ms': 'Pilihan B'}},
                      {'id': 'C', 'text': {'en': 'Opt C', 'ms': 'Pilihan C'}},
                      {'id': 'D', 'text': {'en': 'Opt D', 'ms': 'Pilihan D'}},
                    ],
                    'correctAnswer': 'Z',
                  },
                ],
              },
            ],
          },
        ],
      });
      final bytes2 = _buildRawZip({
        'manifest.json': Uint8List.fromList(utf8.encode(manifest)),
        'course.json': Uint8List.fromList(utf8.encode(invalidRefCourse)),
      });
      final res2 = BtxPackageService.inspectBtxBytes(bytes2, fileName: 'bad_ref.zip');
      expect(res2.isValid, isFalse);
    });

    test('Video integrity: valid MP4 accepted, missing or unsupported video rejected, missing MS warns', () {
      final manifest = jsonEncode({
        'format': 'BTX',
        'formatVersion': '1.0',
        'packageId': 'btx_vid_check',
        'packageType': 'course',
        'title': 'Video Integrity',
        'packageName': 'Video Integrity',
        'packageDescription': 'Video integrity test course',
        'createdAt': '2026-11-13T10:00:00Z',
        'creator': 'CloudeX Test',
        'files': ['manifest.json', 'course.json', 'media/videos/intro.mp4'],
      });
      final validCourse = jsonEncode({
        'id': 'vid_ok',
        'title': {'en': 'Video Course'},
        'chapters': [
          {
            'id': 'ch1',
            'title': {'en': 'Intro'},
            'videos': [
              {
                'id': 'v1',
                'title': 'Intro Video',
                'videoUrl': 'media/videos/intro.mp4',
                'duration': '01:20',
              },
            ],
            'quizzes': [
              {
                'id': 'qz1',
                'title': 'Check',
                'questions': [
                  {
                    'questionId': 'Q1',
                    'type': 'true_false',
                    'question': 'Video exists?',
                    'options': ['True', 'False'],
                    'correctAnswer': 'True',
                    'explanation': 'Yes.',
                  },
                ],
              },
            ],
          },
        ],
      });
      final validZip = _buildRawZip({
        'manifest.json': Uint8List.fromList(utf8.encode(manifest)),
        'course.json': Uint8List.fromList(utf8.encode(validCourse)),
        'media/videos/intro.mp4': Uint8List.fromList([0, 0, 0, 24, 102, 116, 121, 112]),
      });
      final validRes = BtxPackageService.inspectBtxBytes(validZip, fileName: 'vid_ok.zip');
      expect(validRes.isValid, isTrue, reason: validRes.errorMessage);
      expect(
        validRes.report.mediaChecks
            .where((m) => m.status == BtxMediaStatus.available)
            .length,
        1,
      );
      expect(validRes.report.missingMediaCount, 0);
      expect(validRes.report.isFullyBilingual, isFalse);
      expect(
        validRes.report.findings.map((f) => f.message).join(' '),
        contains('Bahasa Melayu'),
      );

      // Missing MP4 binary
      final missingVidZip = _buildRawZip({
        'manifest.json': Uint8List.fromList(utf8.encode(manifest)),
        'course.json': Uint8List.fromList(utf8.encode(validCourse)),
      });
      final missingRes = BtxPackageService.inspectBtxBytes(missingVidZip, fileName: 'vid_missing.zip');
      expect(missingRes.isValid, isFalse);
      expect(missingRes.errorMessage, contains('intro.mp4'));
    });

    test('LearnService language, explanation level & text scale persist without losing progress', () async {
      SharedPreferences.setMockInitialValues({});
      final learn = LearnService.instance;
      await learn.ensureInitialized();
      await learn.recordQuizCompletion(
        courseId: 'c1',
        chapterId: 'ch1',
        assessmentId: 'qz1',
        assessmentTitle: 'Quiz 1',
        correctCount: 9,
        totalQuestions: 10,
        durationSeconds: 45,
        config: const GamificationConfig(),
      );
      final xpBefore = learn.totalXp;

      await learn.setPreferredLanguage(LearnLanguage.ms);
      await learn.setExplanationLevel(LearnExplanationLevel.detailed);
      await learn.setTextScalePreset(LearnTextScalePreset.large);

      expect(learn.langCode, 'ms');
      expect(learn.explanationLevel, LearnExplanationLevel.detailed);
      expect(learn.textScaleMultiplier, closeTo(1.18, 0.01));
      expect(learn.totalXp, xpBefore);
      expect(learn.bestScoreForAssessment('qz1'), 90);

      await learn.setPreferredLanguage(LearnLanguage.en);
      expect(learn.langCode, 'en');
      expect(learn.totalXp, xpBefore);
    });
  });
}

/// Helper to build a raw store PKZIP for negative/edge testing.
Uint8List _buildRawZip(Map<String, Uint8List> files) {
  final out = BytesBuilder(copy: false);
  final cd = BytesBuilder(copy: false);
  int offset = 0;
  for (final e in files.entries) {
    final name = utf8.encode(e.key);
    final data = e.value;
    final lfh = ByteData(30)
      ..setUint32(0, 0x04034b50, Endian.little)
      ..setUint16(4, 20, Endian.little)
      ..setUint16(6, 0x0800, Endian.little)
      ..setUint32(18, data.length, Endian.little)
      ..setUint32(22, data.length, Endian.little)
      ..setUint16(26, name.length, Endian.little);
    out.add(lfh.buffer.asUint8List());
    out.add(name);
    out.add(data);

    final cdh = ByteData(46)
      ..setUint32(0, 0x02014b50, Endian.little)
      ..setUint16(4, 20, Endian.little)
      ..setUint16(6, 20, Endian.little)
      ..setUint16(8, 0x0800, Endian.little)
      ..setUint32(20, data.length, Endian.little)
      ..setUint32(24, data.length, Endian.little)
      ..setUint16(28, name.length, Endian.little)
      ..setUint32(42, offset, Endian.little);
    cd.add(cdh.buffer.asUint8List());
    cd.add(name);
    offset += 30 + name.length + data.length;
  }
  final cdBytes = cd.toBytes();
  out.add(cdBytes);
  final eocd = ByteData(22)
    ..setUint32(0, 0x06054b50, Endian.little)
    ..setUint16(8, files.length, Endian.little)
    ..setUint16(10, files.length, Endian.little)
    ..setUint32(12, cdBytes.length, Endian.little)
    ..setUint32(16, offset, Endian.little);
  out.add(eocd.buffer.asUint8List());
  return out.toBytes();
}
