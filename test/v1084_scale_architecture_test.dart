import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:cloudex/services/backend_gateway_service.dart';
import 'package:cloudex/services/cloud_op_queue.dart';
import 'package:cloudex/services/learn_service.dart';
import 'package:cloudex/services/messenger_service.dart';
import 'package:cloudex/services/worldwide_music_service.dart';

String _buildTestJwt({required int expEpochSeconds, String sub = 'BYTEX-10001'}) {
  final hdr = base64Url
      .encode(utf8.encode(jsonEncode({'alg': 'RS256', 'kid': 'k1'})))
      .replaceAll('=', '');
  final payload = base64Url
      .encode(utf8.encode(jsonEncode({'sub': sub, 'exp': expEpochSeconds})))
      .replaceAll('=', '');
  return '$hdr.$payload.sig';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('v1.0.84 Million-User Scale Architecture', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await CloudOpQueue.instance.clearForTesting();
      await MessengerService.instance.clearOutboxForTesting();
    });

    test('decodeTokenExpiryUtc parses JWT & cdx_sess_v1 expiry and ensureFreshIdToken coalesces refresh',
        () async {
      final pastExp =
          (DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000) - 60;
      final futureExp =
          (DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000) + 3600;

      final expiredJwt = _buildTestJwt(expEpochSeconds: pastExp);
      final freshJwt = _buildTestJwt(expEpochSeconds: futureExp);

      final parsedPast = BackendGatewayService.decodeTokenExpiryUtc(expiredJwt);
      expect(parsedPast, isNotNull);
      expect(parsedPast!.millisecondsSinceEpoch ~/ 1000, pastExp);

      var refreshNetworkCalls = 0;
      final mockClient = MockClient((req) async {
        refreshNetworkCalls += 1;
        await Future<void>.delayed(const Duration(milliseconds: 25));
        return http.Response(
          jsonEncode({
            'id_token': freshJwt,
            'refresh_token': 'ref_v2',
          }),
          200,
        );
      });

      BackendGatewayService.instance.seedTokensForTesting(
        idToken: expiredJwt,
        refreshToken: 'ref_v1',
      );

      final concurrent = await Future.wait<String?>([
        BackendGatewayService.instance.ensureFreshIdToken(client: mockClient),
        BackendGatewayService.instance.ensureFreshIdToken(client: mockClient),
        BackendGatewayService.instance.ensureFreshIdToken(client: mockClient),
      ]);

      expect(refreshNetworkCalls, 1);
      expect(concurrent, everyElement(equals(freshJwt)));
      expect(
        BackendGatewayService.instance.tokenRemainingSeconds,
        greaterThan(3000),
      );
    });

    test('CloudOpQueue jittered backoff scales monotonically and self-heals converged conflicts',
        () async {
      final d1 = CloudOpQueue.computeJitteredRetryDelay(
        1,
        deterministicJitterMs: 120,
      );
      final d3 = CloudOpQueue.computeJitteredRetryDelay(
        3,
        deterministicJitterMs: 120,
      );
      final d6 = CloudOpQueue.computeJitteredRetryDelay(
        6,
        deterministicJitterMs: 120,
      );
      expect(d1.inMilliseconds, 2120);
      expect(d3.inMilliseconds, greaterThan(d1.inMilliseconds));
      expect(d6.inMilliseconds, greaterThan(d3.inMilliseconds));

      final moveOp = PendingCloudOp(
        id: 'op_move_1',
        type: CloudMutationType.move,
        sourceRepo: 'Im222/phone',
        targetRepo: 'Im222/phone',
        oldPath: 'videos/clip.mp4',
        newPath: 'albums/Trips/clip.mp4',
        commitMessage: 'Move clip to Trips',
        createdAtMs: DateTime.now().millisecondsSinceEpoch,
      );

      // Remote already reflects oldPath deleted (false) and newPath created (true)
      final converged = await CloudOpQueue.isBatchAlreadyConverged(
        [moveOp],
        checkExists: (repo, path) async {
          if (path == 'albums/Trips/clip.mp4') return true;
          if (path == 'videos/clip.mp4') return false;
          return null;
        },
      );
      expect(converged, isTrue);

      // Not converged if newPath is still missing on remote
      final notConverged = await CloudOpQueue.isBatchAlreadyConverged(
        [moveOp],
        checkExists: (repo, path) async => false,
      );
      expect(notConverged, isFalse);
    });

    test('MessengerService durable offline outbox deduplicates by message ID and persists',
        () async {
      await MessengerService.instance.enqueueOutboxForTesting({
        'id': 'msg_offline_1',
        'threadId': 'BYTEX-10001__BYTEX-10002',
        'payloadJson': '{"id":"msg_offline_1","body":"Hello v1"}',
        'queuedAtMs': 1000,
      });
      await MessengerService.instance.enqueueOutboxForTesting({
        'id': 'msg_offline_1',
        'threadId': 'BYTEX-10001__BYTEX-10002',
        'payloadJson': '{"id":"msg_offline_1","body":"Hello updated"}',
        'queuedAtMs': 1005,
      });
      await MessengerService.instance.enqueueOutboxForTesting({
        'id': 'msg_offline_2',
        'threadId': 'BYTEX-10001__BYTEX-10002',
        'payloadJson': '{"id":"msg_offline_2","body":"Second"}',
        'queuedAtMs': 1010,
      });

      expect(MessengerService.instance.pendingOutboxCount, 2);
      final prefs = await SharedPreferences.getInstance();
      final savedRaw = prefs.getString('cdx_messenger_outbox_v1');
      expect(savedRaw, isNotNull);
      final decoded = jsonDecode(savedRaw!) as List<dynamic>;
      expect(decoded.length, 2);
      expect(
        (decoded.first as Map)['payloadJson'],
        contains('Hello updated'),
      );
    });

    test('WorldwideMusicService selectUpcomingLookaheadTracks skips non-song items and wraps around',
        () {
      const queue = <WorldwideTrack>[
        WorldwideTrack(
          id: 's1',
          title: 'Song One',
          artist: 'Artist A',
          album: 'Alb',
          artworkUrl: '',
          source: 'itunes',
        ),
        WorldwideTrack(
          id: 'alb1',
          title: 'Album Entry',
          artist: 'Artist A',
          album: 'Alb',
          artworkUrl: '',
          source: 'itunes_catalog',
          catalogType: 'album',
        ),
        WorldwideTrack(
          id: 's2',
          title: 'Song Two',
          artist: 'Artist B',
          album: 'Alb',
          artworkUrl: '',
          source: 'deezer',
        ),
        WorldwideTrack(
          id: 's3',
          title: 'Song Three',
          artist: 'Artist C',
          album: 'Alb',
          artworkUrl: '',
          source: 'itunes',
        ),
      ];

      final upcomingFrom0 =
          WorldwideMusicService.selectUpcomingLookaheadTracks(queue, 0, lookahead: 2);
      expect(upcomingFrom0.map((t) => t.id).toList(), ['s2', 's3']);

      final upcomingFromEnd =
          WorldwideMusicService.selectUpcomingLookaheadTracks(queue, 3, lookahead: 2);
      expect(upcomingFromEnd.map((t) => t.id).toList(), ['s1', 's2']);
    });

    test('LearnService.mergeMasteryPayloads performs conflict-free max-merge without losing XP or lessons',
        () {
      final merged = LearnService.mergeMasteryPayloads(
        {
          'xp': 450,
          'streakDays': 5,
          'lastStudyDate': '2026-12-21',
          'completedLessonIds': ['ch1_l1', 'ch1_l2'],
          'completedQuizIds': ['qz_1'],
          'mistakeQuestionIds': ['q_9'],
        },
        {
          'xp': 620,
          'streakDays': 3,
          'lastStudyDate': '2026-12-20',
          'completedLessonIds': ['ch1_l2', 'ch2_l1'],
          'completedQuizIds': ['qz_1', 'qz_2'],
          'mistakeQuestionIds': ['q_4'],
        },
      );

      expect(merged['xp'], 620);
      expect(merged['streakDays'], 5);
      expect(merged['lastStudyDate'], '2026-12-21');
      expect(
        merged['completedLessonIds'],
        containsAll(<String>['ch1_l1', 'ch1_l2', 'ch2_l1']),
      );
      expect(
        merged['completedQuizIds'],
        containsAll(<String>['qz_1', 'qz_2']),
      );
    });

    test('Music Studio diacritic folding, honorific stripping & CJK/inverted-collab InnerTube matching never drop to 30s preview',
        () {
      // 1. ROSÉ & Bruno Mars -> folds 'ROSÉ' == 'rose'
      expect(WorldwideMusicService.normalizeTokens('ROSÉ'), 'rose');
      expect(WorldwideMusicService.primaryArtistKey('ROSÉ & Bruno Mars'), 'rose');

      // 2. Dato' Sri Siti Nurhaliza -> strips honorific prefix cleanly
      expect(
        WorldwideMusicService.extractPrimaryArtistDisplay(
            "Dato' Sri Siti Nurhaliza"),
        'Siti Nurhaliza',
      );

      // 3. Inverted collab credit ("Adrian Khalif & Juicy Luicy") + diacritic ("ROSÉ") + CJK ("周杰伦" vs "周杰倫")
      final mockYtJson = {
        'contents': [
          {
            'videoRenderer': {
              'videoId': '8Ebqe2Dbzls',
              'title': {'simpleText': 'ROSE & Bruno Mars - APT. (Official Lyric Video)'},
              'ownerText': {'simpleText': 'Bruno Mars'},
              'lengthText': {'simpleText': '2:50'},
            },
          },
          {
            'videoRenderer': {
              'videoId': '_m6l5nKEGIA',
              'title': {'simpleText': 'Adrian Khalif & Juicy Luicy - Sialan (Official Lyric Video)'},
              'ownerText': {'simpleText': 'Emotion Entertainment'},
              'lengthText': {'simpleText': '4:11'},
            },
          },
          {
            'videoRenderer': {
              'videoId': '3-DteAHyRnI',
              'title': {'simpleText': '晴天 周杰伦 (歌词版)'},
              'ownerText': {'simpleText': 'GM Lyric'},
              'lengthText': {'simpleText': '4:30'},
            },
          },
        ],
      };

      const aptTrack = WorldwideTrack(
        id: 't_apt',
        title: 'APT.',
        artist: 'ROSÉ & Bruno Mars',
        album: 'APT. - Single',
        artworkUrl: '',
        durationSec: 169,
        source: 'itunes',
      );
      expect(
        WorldwideMusicService.selectVerifiedInnerTubeVideoId(mockYtJson, aptTrack),
        '8Ebqe2Dbzls',
      );

      const sialanTrack = WorldwideTrack(
        id: 't_sialan',
        title: 'Sialan',
        artist: 'Juicy Luicy & Adrian Khalif',
        album: 'Nonfiksi',
        artworkUrl: '',
        durationSec: 248,
        source: 'itunes',
      );
      expect(
        WorldwideMusicService.selectVerifiedInnerTubeVideoId(
            mockYtJson, sialanTrack),
        '_m6l5nKEGIA',
      );

      const jayChouTrack = WorldwideTrack(
        id: 't_jay',
        title: '晴天',
        artist: '周杰倫',
        album: '葉惠美',
        artworkUrl: '',
        durationSec: 269,
        source: 'itunes',
      );
      expect(
        WorldwideMusicService.selectVerifiedInnerTubeVideoId(
            mockYtJson, jayChouTrack),
        '3-DteAHyRnI',
      );
    });
  });
}

