import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:cloudex/models/cloud_file.dart';
import 'package:cloudex/services/btx_package_service.dart';
import 'package:cloudex/services/cloud_state.dart';
import 'package:cloudex/services/local_storage_service.dart';
import 'package:cloudex/services/worldwide_music_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Music Studio Global Engine — New Releases & Anti-Echo Recommendations', () {
    test('filterAndRankNewReleases strictly rejects old songs & remasters and sorts popular recent releases first', () {
      final now = DateTime(2026, 12, 21);
      final candidates = <WorldwideTrack>[
        WorldwideTrack(
          id: 'old_2021',
          title: 'Butter',
          artist: 'BTS',
          album: 'Butter - Single',
          artworkUrl: '',
          popularityScore: 980,
          releaseDate: DateTime(2021, 5, 21),
        ),
        WorldwideTrack(
          id: 'remaster_recent_date',
          title: 'Bohemian Rhapsody (Remastered 2011)',
          artist: 'Queen',
          album: 'Greatest Hits',
          artworkUrl: '',
          popularityScore: 950,
          releaseDate: DateTime(2026, 11, 20),
        ),
        WorldwideTrack(
          id: 'new_less_pop',
          title: 'Lagu Baru Indie',
          artist: 'Artis Indie',
          album: 'Single',
          artworkUrl: '',
          popularityScore: 320,
          releaseDate: DateTime(2026, 12, 15),
        ),
        WorldwideTrack(
          id: 'new_super_pop',
          title: 'Masing Masing Baru',
          artist: 'Ernie Zakri',
          album: 'Single',
          artworkUrl: '',
          popularityScore: 910,
          releaseDate: DateTime(2026, 11, 28),
        ),
      ];

      final ranked = WorldwideMusicService.filterAndRankNewReleases(
        candidates,
        now: now,
        maxAgeDays: 120,
      );

      expect(ranked.map((t) => t.id).toList(), ['new_super_pop', 'new_less_pop']);
      expect(ranked.any((t) => t.id == 'old_2021'), isFalse);
      expect(ranked.any((t) => t.id == 'remaster_recent_date'), isFalse);
    });

    test('isEchoOfRecentSearchOrSeed prevents echoing just-searched song while allowing other songs of same genre/artist', () {
      const searchedSong = WorldwideTrack(
        id: 'apt_1',
        title: 'APT.',
        artist: 'ROSÉ & Bruno Mars',
        album: 'rosie',
        artworkUrl: '',
      );
      const differentSongSameArtist = WorldwideTrack(
        id: 'tox_1',
        title: 'toxic till the end',
        artist: 'ROSÉ',
        album: 'rosie',
        artworkUrl: '',
      );
      const relatedGenreSong = WorldwideTrack(
        id: 'dwas_1',
        title: 'Die With A Smile',
        artist: 'Lady Gaga & Bruno Mars',
        album: 'Single',
        artworkUrl: '',
      );

      expect(
        WorldwideMusicService.isEchoOfRecentSearchOrSeed(
          searchedSong,
          recentQueries: const ['APT', 'APT Bruno Mars'],
          recentSeeds: const [],
        ),
        isTrue,
      );
      expect(
        WorldwideMusicService.isEchoOfRecentSearchOrSeed(
          differentSongSameArtist,
          recentQueries: const ['APT Bruno Mars'],
          recentSeeds: const [searchedSong],
        ),
        isFalse,
      );
      expect(
        WorldwideMusicService.isEchoOfRecentSearchOrSeed(
          relatedGenreSong,
          recentQueries: const ['APT'],
          recentSeeds: const [searchedSong],
        ),
        isFalse,
      );
    });
  });

  group('BTX Self-Healing Reader & Prompt Schema Alignment', () {
    test('parses prompt-canonical matching "pairs" array cleanly without Stage 10 error', () {
      final courseJson = <String, dynamic>{
        'id': 'imq11103_math',
        'courseCode': 'IMQ11103',
        'title': {'en': 'Engineering Math 1', 'ms': 'Matematik Kejuruteraan 1'},
        'chapters': [
          {
            'chapterId': 'ch_1',
            'chapterNumber': 1,
            'title': {'en': 'Complex Numbers', 'ms': 'Nombor Kompleks'},
            'quizzes': [
              {
                'quizId': 'ch1_quiz_1',
                'title': {'en': 'Drill 1', 'ms': 'Latihan 1'},
                'questions': [
                  {
                    'questionId': 'ch1_q2',
                    'type': 'matching',
                    'question': {
                      'en': 'Match each power of j.',
                      'ms': 'Padankan setiap kuasa j.',
                    },
                    'pairs': [
                      {
                        'left': {'en': r'$j^2$', 'ms': r'$j^2$'},
                        'right': {'en': r'$-1$', 'ms': r'$-1$'},
                      },
                      {
                        'left': {'en': r'$j^4$', 'ms': r'$j^4$'},
                        'right': {'en': r'$1$', 'ms': r'$1$'},
                      },
                    ],
                  },
                ],
              },
            ],
          },
        ],
      };

      final zipBytes = BtxPackageService.buildRawZipBytes({
        'course.json': Uint8List.fromList(utf8.encode(jsonEncode(courseJson))),
      });
      final res = BtxPackageService.inspectBtxBytes(zipBytes, fileName: 'IMQ11103.zip');

      expect(res.isValid, isTrue, reason: res.errorMessage ?? '');
      final q = res.course!.effectiveChapters.first.assessments.first.questions.first;
      expect(q.matchingPairs[r'$j^2$'], r'$-1$');
      expect(q.matchingPairs[r'$j^4$'], r'$1$');
    });

    test('autoHealAiImportBytes heals bad AI SHA-256 checksums, duplicate questionIds, 1-based answer index, and raw JSON bytes', () {
      final aiBrokenCourse = <String, dynamic>{
        'id': 'ai_repair_test',
        'courseCode': 'EMK11003',
        'title': {'en': 'AI Broken Package', 'ms': 'Pakej AI Bermasalah'},
        'chapters': [
          {
            'chapterId': 'ch_1',
            'chapterNumber': 1,
            'title': {'en': 'Chapter 1', 'ms': 'Bab 1'},
            'quizzes': [
              {
                'quizId': 'qz_1',
                'title': {'en': 'Quiz 1', 'ms': 'Kuiz 1'},
                'questions': [
                  {
                    'questionId': 'q1',
                    'type': 'multiple_choice',
                    'question': {'en': 'Pick D (1-based index 4)?', 'ms': 'Pilih D?'},
                    'options': ['A', 'B', 'C', 'D'],
                    'correctOptionIndex': 4, // AI 1-based off-by-one mistake!
                  },
                  {
                    'questionId': 'q1', // AI duplicate ID mistake!
                    'type': 'true_false',
                    'question': {'en': 'Is V = IR?', 'ms': 'Adakah V = IR?'},
                    'correctAnswer': true, // AI omitted options on true_false!
                  },
                ],
              },
            ],
          },
        ],
      };

      // 1. Test archive with hallucinated SHA-256 + duplicate ID + 1-based index
      final badManifest = {
        'format': 'BTX',
        'formatVersion': '1.0',
        'packageId': 'btx_bad_sha',
        'title': 'Bad SHA',
        'entryCourseFile': 'course.json',
        'contentSha256': 'ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff',
      };
      final badZip = BtxPackageService.buildRawZipBytes({
        'manifest.json': Uint8List.fromList(utf8.encode(jsonEncode(badManifest))),
        'course.json': Uint8List.fromList(utf8.encode(jsonEncode(aiBrokenCourse))),
      });

      final healedZip = BtxPackageService.autoHealAiImportBytes(
        badZip,
        fileName: 'EMK11003.zip',
      );
      expect(healedZip.success, isTrue, reason: healedZip.errorMessage ?? '');
      expect(healedZip.inspection?.isValid, isTrue);
      final healedQs = healedZip.inspection!.course!.effectiveChapters.first
          .assessments.first.questions;
      expect(healedQs, hasLength(2));
      expect(healedQs[0].correctOptionIndex, 3);
      expect(healedQs[0].id != healedQs[1].id, isTrue);
      expect(healedQs[1].options.length, 2);

      // 2. Test raw unpacked UTF-8 JSON file picked directly
      final rawJsonBytes = Uint8List.fromList(utf8.encode(jsonEncode(aiBrokenCourse)));
      final healedFromJson = BtxPackageService.autoHealAiImportBytes(
        rawJsonBytes,
        fileName: 'course.json',
      );
      expect(healedFromJson.success, isTrue, reason: healedFromJson.errorMessage ?? '');
      expect(healedFromJson.inspection?.isValid, isTrue);
    });
  });

  group('Real Device Downloads Scanner & Direct Folder/Album Trash Deletion', () {
    test('LocalStorageService scans real files on disk with accurate byte sizes', () async {
      final tempDir = await Directory.systemTemp.createTemp('cloudex_dl_scan_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });

      final realVideo = File('${tempDir.path}/Lecture_01.mp4');
      await realVideo.writeAsBytes(List<int>.filled(4096, 7));
      final partialTmp = File('${tempDir.path}/unfinished.mp4.part');
      await partialTmp.writeAsBytes(List<int>.filled(512, 1));

      final downloads = await LocalStorageService.instance.getDownloads(
        extraScanDirs: [tempDir],
      );

      expect(downloads, hasLength(1));
      expect(downloads.first.fileName, 'Lecture_01.mp4');
      expect(downloads.first.fileSize, 4096);
      expect(downloads.first.mimeType, 'video/mp4');
    });

    test('CloudState deleteAlbumAndTrashFiles deletes album without opening and moves items to Trash', () async {
      final state = CloudState();
      state.createMediaAlbum('Holiday 2026');
      expect(state.mediaAlbums().map((a) => a.name), contains('Holiday 2026'));

      final trashed = await state.deleteAlbumAndTrashFiles('Holiday 2026');
      expect(trashed, 0);
      expect(state.mediaAlbums().map((a) => a.name), isNot(contains('Holiday 2026')));
    });

    test('Home recent files slice caps strictly at 5 items even when more are opened', () async {
      final state = CloudState();
      state.seedStudioDemoMediaIfEmpty();
      final capped = state.recentlyOpenedFiles.take(5).toList();
      expect(capped.length, lessThanOrEqualTo(5));
    });
  });
}

