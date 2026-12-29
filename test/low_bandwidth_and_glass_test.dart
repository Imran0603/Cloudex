import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cloudex/services/appearance_service.dart';
import 'package:cloudex/services/hf_service.dart';
import 'package:cloudex/services/worldwide_music_service.dart';
import 'package:cloudex/services/course_join_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('AppearanceService persists liquidGlassBlur including 0.0 (Off/Clear)',
      () async {
    SharedPreferences.setMockInitialValues({});
    final appearance = AppearanceService();
    await appearance.initialize();
    expect(appearance.liquidGlassBlur, 1.0);

    await appearance.setLiquidGlassBlur(0.0);
    expect(appearance.liquidGlassBlur, 0.0);

    final reloaded = AppearanceService();
    await reloaded.initialize();
    expect(reloaded.liquidGlassBlur, 0.0);

    await reloaded.setLiquidGlassBlur(1.4);
    expect(reloaded.liquidGlassBlur, 1.4);
  });

  test('HfService.fetchRepoHeadSha reads lightweight commit sha cleanly',
      () async {
    final mockClient = MockClient((req) async {
      expect(req.url.toString(),
          contains('/api/datasets/user/repo?blobs=false'));
      expect(req.headers['Accept-Encoding'], 'gzip');
      return http.Response(
        jsonEncode({'sha': 'abc123def456', 'lastModified': '2026-12-17'}),
        200,
      );
    });

    final sha = await HfService.fetchRepoHeadSha(
      repoId: 'user/repo',
      token: 'hf_test',
      client: mockClient,
    );
    expect(sha, 'abc123def456');
  });

  test('WorldwideMusicService parses Deezer & iTunes global track payloads', () {
    final dz = WorldwideMusicService.parseDeezerTracksJson(jsonEncode({
      'data': [
        {
          'id': 101,
          'title': 'Blinding Lights',
          'duration': 200,
          'preview': 'https://cdn.example/p.mp3',
          'artist': {'name': 'The Weeknd'},
          'album': {
            'title': 'After Hours',
            'cover_big': 'https://cdn.example/art.jpg',
          },
        }
      ],
    }));
    expect(dz.length, 1);
    expect(dz.first.title, 'Blinding Lights');
    expect(dz.first.artist, 'The Weeknd');
    expect(dz.first.formattedDuration, '3:20');

    final it = WorldwideMusicService.parseItunesTracksJson(jsonEncode({
      'results': [
        {
          'trackId': 202,
          'trackName': 'Siti Bilang Cuti',
          'artistName': 'Danial Zaini',
          'collectionName': 'Single',
          'artworkUrl100': 'https://is1.mzstatic.com/image/100x100bb.jpg',
          'trackTimeMillis': 195000,
          'previewUrl': 'https://audio.example/p.m4a',
        }
      ],
    }));
    expect(it.length, 1);
    expect(it.first.artworkUrl, contains('600x600bb'));
    expect(it.first.durationSec, 195);

    expect(
      WorldwideMusicService.presets.any((p) => p.id == 'cp' && p.label == 'C-Pop'),
      isTrue,
    );
  });

  test('CourseJoinService generates & parses private join codes and QR links',
      () {
    final code = CourseJoinService.generateJoinCode();
    expect(RegExp(r'^CDX-[A-Z0-9]{4}-[A-Z0-9]{4}$').hasMatch(code), isTrue);

    final invite = CourseJoinInvite(
      code: code,
      courseId: 'c1',
      courseTitle: 'Engineering Math',
      courseCode: 'EMK11103',
      institution: 'UniMAP',
      shareRepoId: 'user/d123456',
      sharePath: 'invites/$code.json',
      createdAt: DateTime.now(),
      cloudPublished: true,
    );
    final parsed = CourseJoinService.parseInviteInput(invite.inviteLink);
    expect(parsed.code, code);
    expect(parsed.repo, 'user/d123456');
    expect(parsed.path, 'invites/$code.json');
  });
}
