import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:cloudex/services/cloud_state.dart';
import 'package:cloudex/services/worldwide_music_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Reads at least [targetBytes] using ExoPlayer's exact open-ended `Range: bytes=0-`
/// request without `MockHttpOverrides` so real network streaming past 1 MB is proven.
Future<({int statusCode, int bytesRead, int contentLength})>
    _streamOpenRangeBytes(
  String url,
  Map<String, String> headers, {
  required int targetBytes,
}) async {
  final ioClient = HttpClient();
  try {
    final uri = Uri.parse(url);
    final req = await ioClient.getUrl(uri).timeout(const Duration(seconds: 10));
    headers.forEach((k, v) {
      if (k.toLowerCase() == 'user-agent') {
        req.headers.set(HttpHeaders.userAgentHeader, v);
      } else {
        req.headers.set(k, v);
      }
    });
    final isHls = url.toLowerCase().contains('.m3u8') ||
        url.toLowerCase().contains('manifest.googlevideo.com/api/manifest/hls');
    if (!isHls) {
      req.headers.set('Range', 'bytes=0-');
    }
    final res = await req.close().timeout(const Duration(seconds: 10));
    final code = res.statusCode;
    final clen = res.contentLength;
    if (code != 200 && code != 206) {
      return (statusCode: code, bytesRead: 0, contentLength: clen);
    }
    int total = 0;
    final done = Completer<void>();
    late StreamSubscription<List<int>> sub;
    sub = res.listen(
      (chunk) {
        total += chunk.length;
        if (isHls) {
          final txt = utf8.decode(chunk, allowMalformed: true);
          if (txt.contains('#EXTM3U') && !done.isCompleted) {
            done.complete();
            sub.cancel();
          }
        } else if (total >= targetBytes && !done.isCompleted) {
          done.complete();
          sub.cancel();
        }
      },
      onError: (Object e) {
        if (!done.isCompleted) done.completeError(e);
      },
      onDone: () {
        if (!done.isCompleted) done.complete();
      },
      cancelOnError: true,
    );
    await done.future.timeout(const Duration(seconds: 20));
    return (statusCode: code, bytesRead: total, contentLength: clen);
  } finally {
    ioClient.close(force: true);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    // Allow real HTTPS sockets in flutter_test for live end-to-end verification.
    HttpOverrides.global = null;
  });

  group('v1.0.86 VISIONOS Full-Track Playback Engine', () {
    test('extracts visitorData from InnerTube responseContext', () {
      final vis = WorldwideMusicService.extractVisitorDataFromJson({
        'responseContext': {
          'visitorData': 'CgtTestVisitorToken123456%3D%3D',
        },
      });
      expect(vis, 'CgtTestVisitorToken123456%3D%3D');
      expect(WorldwideMusicService.extractVisitorDataFromJson({}), isNull);
    });

    test('builds VISIONOS client headers and payload with visitorData', () {
      final hdrs =
          WorldwideMusicService.buildVisionOsPlayerHeaders('CgtVisToken999');
      expect(hdrs['X-YouTube-Client-Name'], '101');
      expect(hdrs['X-YouTube-Client-Version'], '0.1');
      expect(hdrs['X-Goog-Visitor-Id'], 'CgtVisToken999');

      final body = WorldwideMusicService.buildVisionOsPlayerPayload(
        'kPa7bsKwL-c',
        'CgtVisToken999',
      );
      final client = (body['context'] as Map)['client'] as Map;
      expect(client['clientName'], 'VISIONOS');
      expect(client['clientVersion'], '0.1');
      expect(client['deviceModel'], 'RealityDevice14,1');
      expect(client['visitorData'], 'CgtVisToken999');
    });

    test(
      'live E2E: resolves full-track streams across Global, Malay, Indo, K-Pop, C-Pop and streams >1.25 MB over open Range: bytes=0-',
      () async {
        await WorldwideMusicService.instance.warmEngine();
        final tracks = <WorldwideTrack>[
          // Simulates Apple RSS chart items (durationSec: 0, previewUrl: '')
          const WorldwideTrack(
            id: 'test_apple_us_die_with_a_smile',
            title: 'Die With A Smile',
            artist: 'Lady Gaga & Bruno Mars',
            album: 'Top Charts',
            artworkUrl: '',
            durationSec: 0,
            source: 'itunes',
          ),
          const WorldwideTrack(
            id: 'test_apple_my_masing_masing',
            title: 'Masing Masing',
            artist: 'Ernie Zakri & Ade Govinda',
            album: 'Top Charts',
            artworkUrl: '',
            durationSec: 0,
            source: 'itunes',
          ),
          const WorldwideTrack(
            id: 'test_apple_kr_apt',
            title: 'APT.',
            artist: 'ROSÉ & Bruno Mars',
            album: 'rosie',
            artworkUrl: '',
            durationSec: 170,
            source: 'itunes',
          ),
          const WorldwideTrack(
            id: 'test_apple_id_sialan',
            title: 'Sialan',
            artist: 'Adrian Khalif & Juicy Luicy',
            album: 'Nonfiksi',
            artworkUrl: '',
            durationSec: 242,
            source: 'itunes',
          ),
          const WorldwideTrack(
            id: 'test_apple_tw_qingtian',
            title: '晴天',
            artist: '周杰倫',
            album: '葉惠美',
            artworkUrl: '',
            durationSec: 269,
            source: 'itunes',
          ),
        ];

        for (final t in tracks) {
          final sw = Stopwatch()..start();
          final resolved = await WorldwideMusicService.instance
              .resolveFullSongStream(t, skipCache: true);
          sw.stop();

          expect(
            resolved,
            isNotNull,
            reason: 'Expected resolved stream for ${t.title} - ${t.artist}',
          );
          expect(
            resolved!.isFullTrack,
            isTrue,
            reason:
                'Expected full track (NOT 30s preview) for ${t.title} - ${t.artist}',
          );

          // Stream > 1.25 MB (1,310,720 bytes) over open-ended Range: bytes=0-
          // to prove ExoPlayer will not hit HTTP 403 at byte 0 OR at the 1 MB wall.
          final check = await _streamOpenRangeBytes(
            resolved.streamUrl,
            resolved.headers,
            targetBytes: 1310720,
          );
          // ignore: avoid_print
          print(
            '[LIVE OK] ${t.title} - ${t.artist} | resolve=${sw.elapsedMilliseconds}ms '
            '| HTTP ${check.statusCode} | streamed=${check.bytesRead}B / clen=${check.contentLength}',
          );
          expect(
            check.statusCode == 200 || check.statusCode == 206,
            isTrue,
            reason:
                'Open Range: bytes=0- failed with HTTP ${check.statusCode} for ${t.title}',
          );
          final isHls = resolved.streamUrl.contains('.m3u8') ||
              resolved.streamUrl
                  .contains('manifest.googlevideo.com/api/manifest/hls');
          if (!isHls) {
            expect(
              check.bytesRead,
              greaterThanOrEqualTo(1310720),
              reason:
                  'Stream cut off before 1.25 MB (${check.bytesRead}B) for ${t.title}',
            );
          }
        }
      },
      timeout: const Timeout(Duration(seconds: 90)),
    );

    test('zero dummy data and Im222/CloudeX auto-purge when unauthenticated',
        () async {
      SharedPreferences.setMockInitialValues({
        'hf_repo_id': 'Im222/CloudeX',
        'cdx_cloud_files_cache_v1': jsonEncode([
          {
            'id': 'folders/Test_Folder/Nested/note.txt',
            'filename': 'note.txt',
            'path': 'folders/Test_Folder/Nested/note.txt',
            'size': 8598323,
            'mimeType': 'text/plain',
            'extension': 'txt',
            'downloadUrl':
                'https://huggingface.co/datasets/Im222/CloudeX/resolve/main/folders/Test_Folder/Nested/note.txt',
          }
        ]),
        'saved_gallery_folders_v1': jsonEncode([
          {'id': 'fld_test_folder', 'name': 'Test Folder', 'isVault': false}
        ]),
      });

      final state = CloudState();
      expect(state.repoId, isEmpty);
      expect(CloudState.isLegacyDummyRepo('Im222/CloudeX'), isTrue);

      await state.init(syncRemote: false);
      state.seedStudioDemoMediaIfEmpty();

      expect(state.repoId, isEmpty);
      expect(state.isConnected, isFalse);
      expect(state.allFiles, isEmpty);
      expect(state.totalSizeBytes, 0);
      expect(state.folders, isEmpty);
    });
  });
}
