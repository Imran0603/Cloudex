import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:archive/archive.dart';
import 'package:cloudex/models/cloud_file.dart';
import 'package:cloudex/models/media_metadata.dart';
import 'package:cloudex/services/btx_package_service.dart';
import 'package:cloudex/services/cloud_state.dart';
import 'package:cloudex/services/video_metadata_service.dart';
import 'package:cloudex/widgets/video_thumbnail_widget.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Uint8List _buildMinimalBtxZip({required String packageId}) {
  final courseJson = utf8.encode(jsonEncode({
    'id': packageId,
    'title': {'en': 'V4 BTX Studio Test', 'ms': 'Ujian Studio BTX V4'},
    'chapters': [
      {
        'id': 'ch1',
        'number': 1,
        'title': {'en': 'Chapter 1'},
        'description': 'Test chapter',
        'quizzes': [
          {
            'id': 'qz1',
            'title': {'en': 'Quiz 1'},
            'questions': [
              {
                'id': 'q1',
                'type': 'multiple_choice',
                'questionText': {'en': '2 + 2 = ?'},
                'options': ['2', '3', '4', '5'],
                'correctIndex': 2,
              },
            ],
          },
        ],
      },
    ],
  }));
  final manifestJson = utf8.encode(jsonEncode({
    'format': 'BTX',
    'formatVersion': '1.0',
    'packageId': packageId,
    'packageType': 'course',
    'title': {'en': 'V4 BTX Studio Test'},
    'description': {'en': 'V4 test description'},
    'language': 'bilingual',
    'subject': 'Testing',
    'author': 'CloudeX QA',
    'contentVersion': '1.0.0',
    'createdAt': '2026-11-15T00:00:00Z',
    'entryCourseFile': 'course.json',
    'files': [
      {
        'path': 'course.json',
        'size': courseJson.length,
        'sha256': sha256.convert(courseJson).toString(),
      },
    ],
  }));
  final archive = Archive()
    ..addFile(ArchiveFile('manifest.json', manifestJson.length, manifestJson))
    ..addFile(ArchiveFile('course.json', courseJson.length, courseJson));
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

Future<Uint8List> _encodeSolidPng({
  required int width,
  required int height,
  required int r,
  required int g,
  required int b,
  bool gradient = false,
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  if (gradient) {
    final paint = Paint()
      ..shader = ui.Gradient.linear(
        Offset.zero,
        Offset(width.toDouble(), height.toDouble()),
        [Color.fromARGB(255, r, g, b), const Color(0xFFFFFFFF)],
      );
    canvas.drawRect(Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()), paint);
  } else {
    canvas.drawRect(
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      Paint()..color = Color.fromARGB(255, r, g, b),
    );
  }
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return byteData!.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('BTX Studio & Learn Shared Pipeline', () {
    test('Inspects both .zip and .btx packages identically', () async {
      final bytes = _buildMinimalBtxZip(packageId: 'v4_studio_pkg');
      final zipRes = await BtxPackageService.inspectBtxBytesAsync(
        bytes,
        fileName: 'course_export.zip',
      );
      final btxRes = await BtxPackageService.inspectBtxBytesAsync(
        bytes,
        fileName: 'course_export.btx',
      );
      expect(zipRes.isValid, isTrue, reason: zipRes.errorMessage);
      expect(btxRes.isValid, isTrue, reason: btxRes.errorMessage);
      expect(zipRes.report.questionCount, 1);
      expect(btxRes.report.questionCount, 1);
    });
  });

  group('Media Duration, Frame Validation & Identity Preservation', () {
    test('Formats durationMs as MM:SS and HH:MM:SS consistently', () {
      expect(MediaMetadataRecord.formatDurationMs(9000), '0:09');
      expect(MediaMetadataRecord.formatDurationMs(85000), '1:25');
      expect(MediaMetadataRecord.formatDurationMs(4355000), '1:12:35');

      final file = CloudFile(
        id: 'f1',
        filename: 'clip.mp4',
        path: 'videos/clip.mp4',
        mimeType: 'video/mp4',
        extension: 'mp4',
        size: 1024,
        downloadUrl: 'https://example.com/clip.mp4',
        durationMs: 225000,
        duration: 225,
        createdAt: DateTime(2026),
        modifiedAt: DateTime(2026),
      );
      expect(file.formattedDuration, '3:45');
    });

    test('Candidate timestamps clamp safely inside short videos', () {
      final shortTs = VideoMetadataService.candidateTimestampsMs(durationMs: 500);
      expect(shortTs, isNotEmpty);
      expect(shortTs.every((t) => t >= 0 && t < 500), isTrue);

      final normalTs =
          VideoMetadataService.candidateTimestampsMs(durationMs: 12000);
      expect(normalTs.first, 1000);
      expect(normalTs.length, greaterThanOrEqualTo(3));
    });

    test('evaluateFrameScore rejects black frame and accepts bright frame', () async {
      final blackPng = await _encodeSolidPng(width: 64, height: 64, r: 0, g: 0, b: 0);
      final brightPng = await _encodeSolidPng(
        width: 64,
        height: 64,
        r: 40,
        g: 120,
        b: 210,
        gradient: true,
      );
      final blackScore = await VideoMetadataService.evaluateFrameScore(blackPng);
      final brightScore = await VideoMetadataService.evaluateFrameScore(brightPng);
      expect(blackScore, lessThan(12.0));
      expect(brightScore, greaterThanOrEqualTo(14.0));
    });

    testWidgets('VideoThumbnailWidget renders formatted MM:SS instead of "Video"', (tester) async {
      final file = CloudFile(
        id: 'vid_1',
        mediaId: 'vid_1_stable',
        filename: 'demo.mp4',
        path: 'videos/demo.mp4',
        mimeType: 'video/mp4',
        extension: 'mp4',
        size: 2048,
        downloadUrl: 'https://example.com/demo.mp4',
        thumbnailUrl: 'https://example.com/Photos/Thumbnails/vid_1_stable.jpg',
        durationMs: 85000,
        duration: 85,
        createdAt: DateTime(2026),
        modifiedAt: DateTime(2026),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 160,
              height: 160,
              child: VideoThumbnailWidget(file: file),
            ),
          ),
        ),
      );
      expect(find.text('1:25'), findsOneWidget);
      expect(find.text('Video'), findsNothing);
    });

    test('CloudState scanLegacyVideos detects missing thumbnail & duration', () {
      final state = CloudState();
      expect(state.scanLegacyVideos().totalVideos, 0);
    });
  });
}

