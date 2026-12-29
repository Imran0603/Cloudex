import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cloudex/services/btx_package_service.dart';
import 'package:cloudex/services/learn_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('All 5 UniMAP Sem 1 official courses bundle parses cleanly with EN/MS, images, formulas, and sourceMaterials', () async {
    SharedPreferences.setMockInitialValues({});
    final bundleFile = File('assets/learn/sem1/sem1_courses.json');
    expect(bundleFile.existsSync(), isTrue, reason: 'sem1_courses.json must exist');

    final decoded = jsonDecode(await bundleFile.readAsString()) as Map<String, dynamic>;
    final rawCourses = decoded['courses'] as List<dynamic>;
    expect(rawCourses.length, equals(5));

    final expectedIds = <String>{
      'emk11003_c_programming',
      'emk11103_eng_science',
      'imq11103_eng_math1',
      'emk18003_cad',
      'emk18103_eng_skills1',
    };

    final seenIds = <String>{};
    for (final raw in rawCourses) {
      final courseMap = Map<String, dynamic>.from(raw as Map);
      final topic = BtxPackageService.parseWebCourseJson(courseMap);
      seenIds.add(topic.id);

      // Bilingual course title & summary
      expect(topic.localizedTitle('en').trim().isNotEmpty, isTrue);
      expect(topic.localizedTitle('ms').trim().isNotEmpty, isTrue);
      expect(topic.localizedSummary('en').trim().isNotEmpty, isTrue);
      expect(topic.localizedSummary('ms').trim().isNotEmpty, isTrue);

      // Original source materials attached
      expect(topic.sourceMaterials.isNotEmpty, isTrue, reason: '${topic.id} needs sourceMaterials');

      // Chapters, subtopics, notes, cheatsheets, quizzes
      expect(topic.effectiveChapters.isNotEmpty, isTrue);
      for (final ch in topic.effectiveChapters) {
        expect(ch.noteBlocks.isNotEmpty, isTrue, reason: '${topic.id}/${ch.id} needs noteBlocks');
        expect(ch.effectiveCheatsheet.isNotEmpty, isTrue, reason: '${topic.id}/${ch.id} needs cheatsheet');
        expect(ch.localizedSubtopics('en').isNotEmpty, isTrue);
        expect(ch.localizedSubtopics('ms').isNotEmpty, isTrue);
        expect(ch.assessments.isNotEmpty, isTrue);

        for (final nb in ch.noteBlocks) {
          final img = (nb.imageUrl ?? '').trim();
          if (img.startsWith('assets/')) {
            expect(File(img).existsSync(), isTrue, reason: 'Missing note image $img');
          }
        }
        for (final a in ch.assessments) {
          expect(a.questions.isNotEmpty, isTrue);
          for (final q in a.questions) {
            expect(q.localizedQuestion('en').trim().isNotEmpty, isTrue);
            expect(q.localizedQuestion('ms').trim().isNotEmpty, isTrue);
            if (q.effectiveCanonicalTypeId == 'process_sequencing' ||
                q.effectiveCanonicalTypeId == 'find_bug') {
              expect(q.options.isNotEmpty, isTrue,
                  reason: '${q.id} (${q.effectiveCanonicalTypeId}) must have non-empty options');
              expect(q.options.every((o) => o.trim().isNotEmpty), isTrue,
                  reason: '${q.id} has empty option box');
            }
            final qImg = (q.imageUrl ?? '').trim();
            if (qImg.startsWith('assets/')) {
              expect(File(qImg).existsSync(), isTrue, reason: 'Missing quiz image $qImg');
            }
          }
        }
      }
    }
    expect(seenIds, equals(expectedIds));

    // Verify LearnService automatically loads ONLY the 5 Sem 1 courses (no legacy dummy subjects)
    final learn = LearnService.instance;
    await learn.ensureInitialized();
    for (final id in expectedIds) {
      expect(learn.getCourseById(id), isNotNull, reason: 'LearnService should load $id');
    }
    expect(learn.activeCourses.map((c) => c.id).toSet(), equals(expectedIds));
  });
}
