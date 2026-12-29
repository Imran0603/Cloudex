import 'dart:convert';
import 'dart:io';
import 'package:cloudex/services/cloud_state.dart';
import 'package:cloudex/services/social_media_download_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SocialMediaDownloadService URL & Hybrid Resolver Tests', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('extractUrl & detectPlatform handle noisy share text accurately', () {
      const ttShare = 'Tengok video ni! https://vt.tiktok.com/ZSNx12345/ kelakar';
      final ttUrl = SocialMediaDownloadService.extractUrl(ttShare);
      expect(ttUrl, 'https://vt.tiktok.com/ZSNx12345/');
      expect(
        SocialMediaDownloadService.detectPlatform(ttUrl!),
        SocialMediaPlatform.tiktok,
      );

      const xShare = 'Check this thread https://x.com/bytex/status/189999111222?s=20.';
      final xUrl = SocialMediaDownloadService.extractUrl(xShare);
      expect(xUrl, 'https://x.com/bytex/status/189999111222?s=20');
      expect(
        SocialMediaDownloadService.detectPlatform(xUrl!),
        SocialMediaPlatform.x,
      );

      const ytShare = 'https://youtube.com/shorts/dQw4w9WgXcQ';
      expect(
        SocialMediaDownloadService.detectPlatform(ytShare),
        SocialMediaPlatform.youtube,
      );
    });

    test('Option 2 custom yt-dlp backend response rewrites relative paths', () async {
      await SocialMediaDownloadService.setCustomBackendConfig(
        url: 'https://demo-ytdlp.hf.space',
        secret: 's3cr3t',
      );

      final client = MockClient((req) async {
        expect(req.url.toString(), 'https://demo-ytdlp.hf.space/resolve');
        expect(req.headers['X-Cloudex-Secret'], 's3cr3t');
        return http.Response(
          jsonEncode({
            'ok': true,
            'source': 'ytdlp_server',
            'platform': 'youtube',
            'title': 'CloudeX Demo: 1080p?',
            'author': 'Bytex',
            'thumbnailUrl': 'https://img.example/thumb.jpg',
            'durationSec': 95,
            'items': [
              {
                'id': 'vid_0_1080',
                'label': 'Video 1080p MP4',
                'kind': 'video',
                'ext': 'mp4',
                'mimeType': 'video/mp4',
                'height': 1080,
                'serverDownloadPath': '/download?url=yt&mode=video',
                'needsServerMerge': true,
              },
              {
                'id': 'aud_0_mp3',
                'label': 'Audio MP3',
                'kind': 'audio',
                'ext': 'mp3',
                'mimeType': 'audio/mpeg',
                'serverDownloadPath': '/download?url=yt&mode=audio',
                'needsServerMerge': true,
              },
            ],
          }),
          200,
        );
      });

      final pkg = await SocialMediaDownloadService.resolve(
        'https://youtu.be/dQw4w9WgXcQ',
        httpClient: client,
      );

      expect(pkg.platform, SocialMediaPlatform.youtube);
      expect(pkg.source, 'ytdlp_server');
      expect(pkg.title, 'CloudeX Demo_ 1080p');
      expect(pkg.items.length, 2);
      expect(
        pkg.items.first.directUrl,
        'https://demo-ytdlp.hf.space/download?url=yt&mode=video',
      );
      expect(pkg.items.last.kind, SocialMediaItemKind.audio);
    });

    test('Option 1 fallback resolves multi-photo X posts and TikTok slideshows', () async {
      final client = MockClient((req) async {
        final host = req.url.host;
        if (host.contains('cloudex.bytex.work')) {
          return http.Response(jsonEncode({'ok': false}), 422);
        }
        if (host == 'api.fxtwitter.com') {
          return http.Response(
            jsonEncode({
              'tweet': {
                'text': 'Sunset shots https://t.co/abc',
                'author': {'name': 'Imran', 'screen_name': 'imran'},
                'media': {
                  'photos': [
                    {'url': 'https://pbs.twimg.com/media/p1.jpg', 'width': 1200, 'height': 900},
                    {'url': 'https://pbs.twimg.com/media/p2.jpg', 'width': 1200, 'height': 900},
                  ],
                  'videos': [],
                },
              },
            }),
            200,
          );
        }
        if (host == 'www.tikwm.com') {
          return http.Response(
            jsonEncode({
              'code': 0,
              'data': {
                'id': '999',
                'title': 'Kampung sunrise',
                'author': {'nickname': 'Aina'},
                'hdplay': 'https://cdn.tikwm.example/hd.mp4',
                'play': 'https://cdn.tikwm.example/sd.mp4',
                'music': 'https://cdn.tikwm.example/song.mp3',
              },
            }),
            200,
          );
        }
        return http.Response('not found', 404);
      });

      final xPkg = await SocialMediaDownloadService.resolve(
        'https://x.com/imran/status/123456',
        httpClient: client,
      );
      expect(xPkg.platform, SocialMediaPlatform.x);
      expect(xPkg.title, 'Sunset shots');
      expect(xPkg.items.length, 2);
      expect(xPkg.items.every((i) => i.kind == SocialMediaItemKind.image), true);

      final ttPkg = await SocialMediaDownloadService.resolve(
        'https://www.tiktok.com/@aina/video/999',
        httpClient: client,
      );
      expect(ttPkg.platform, SocialMediaPlatform.tiktok);
      expect(ttPkg.items.length, 3);
      expect(ttPkg.items.first.directUrl, 'https://cdn.tikwm.example/hd.mp4');
    });

    test('Multi-link extractUrls, FB/IG/Web detection, and Background Queue work concurrently', () async {
      const bulk = '''
      https://www.youtube.com/watch?v=abc123
      https://www.facebook.com/reel/12345
      https://www.instagram.com/reel/Cxyz123/
      https://example.com/clip.mp4
      https://www.youtube.com/watch?v=abc123
      ''';

      final urls = SocialMediaDownloadService.extractUrls(bulk);
      expect(urls.length, 4);
      expect(SocialMediaDownloadService.detectPlatform(urls[1]), SocialMediaPlatform.facebook);
      expect(SocialMediaDownloadService.detectPlatform(urls[2]), SocialMediaPlatform.instagram);
      expect(SocialMediaDownloadService.detectPlatform(urls[3]), SocialMediaPlatform.web);

      final cloudState = CloudState();
      final resolvedUrls = <String>[];
      final queue = SocialBackgroundQueueService(
        maxConcurrent: 2,
        resolver: (url) async {
          resolvedUrls.add(url);
          await Future<void>.delayed(const Duration(milliseconds: 15));
          return SocialMediaResolvedPackage(
            platform: SocialMediaDownloadService.detectPlatform(url),
            source: 'mock',
            title: 'Item_${resolvedUrls.length}',
            author: 'Tester',
            thumbnailUrl: '',
            durationSec: 10,
            items: const [
              SocialMediaItem(
                id: 'v0',
                label: 'Video HD',
                kind: SocialMediaItemKind.video,
                ext: 'mp4',
                mimeType: 'video/mp4',
                directUrl: 'https://example.com/video.mp4',
              ),
            ],
          );
        },
        downloader: ({
          required CloudState cloudState,
          required SocialMediaResolvedPackage package,
          required List<SocialMediaItem> items,
          String? targetFolder,
          bool isVault = false,
          void Function(double progress, String statusText)? onProgress,
        }) async {
          onProgress?.call(0.5, 'Downloading ${package.title}...');
          await Future<void>.delayed(const Duration(milliseconds: 10));
          onProgress?.call(1.0, 'Saved 1/1 to Cloud!');
          return items.length;
        },
      );

      final added = queue.enqueueUrls(urls, cloudState: cloudState);
      expect(added, 4);
      expect(queue.activeCount, 4);

      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(queue.activeCount, 0);
      expect(queue.completedCount, 4);
      expect(queue.failedCount, 0);
      expect(queue.overallProgress, 1.0);
    });

    test('Web resolver extracts real MP4 sources, skips 404/HTML embed og:video, and sets Referer/Proxy fallback', () async {
      final client = MockClient((req) async {
        final url = req.url.toString();
        if (url == 'https://video-site.example/view_video.php?viewkey=abc123') {
          return http.Response(
            '''
            <html>
              <head>
                <title>Test Clip Page</title>
                <meta property="og:video" content="https://video-site.example/embed/abc123">
                <meta property="og:image" content="/thumbs/poster.jpg">
              </head>
              <body>
                <script>
                  var media = {"video_url":"https:\\/\\/cdn.video-site.example\\/720p.mp4?token=ok"};
                </script>
              </body>
            </html>
            ''',
            200,
            headers: {
              'content-type': 'text/html; charset=utf-8',
              'set-cookie': 'sess=xyz123; Path=/; HttpOnly',
            },
          );
        }
        if (url == 'https://video-site.example/embed/abc123') {
          return http.Response('<html>player</html>', 200, headers: {'content-type': 'text/html'});
        }
        if (url == 'https://cdn.video-site.example/720p.mp4?token=ok' && req.method == 'HEAD') {
          return http.Response('', 200, headers: {
            'content-type': 'video/mp4',
            'content-length': '2048000',
          });
        }
        return http.Response('not found', 404);
      });

      final pkg = await SocialMediaDownloadService.resolve(
        'https://video-site.example/view_video.php?viewkey=abc123',
        httpClient: client,
      );

      expect(pkg.platform, SocialMediaPlatform.web);
      expect(pkg.source, 'on_device_web');
      expect(pkg.title, 'Test Clip Page');
      expect(pkg.pageUrl, 'https://video-site.example/view_video.php?viewkey=abc123');
      final videos = pkg.items.where((i) => i.kind == SocialMediaItemKind.video).toList();
      expect(videos.length, 1);
      expect(videos.first.directUrl, 'https://cdn.video-site.example/720p.mp4?token=ok');
      expect(videos.first.refererUrl, 'https://video-site.example/view_video.php?viewkey=abc123');
      expect(videos.first.cookieHeader, 'sess=xyz123');
      expect(videos.first.proxyUrl, contains('/api/social/proxy?url='));
      final images = pkg.items.where((i) => i.kind == SocialMediaItemKind.image).toList();
      expect(images.first.directUrl, 'https://video-site.example/thumbs/poster.jpg');
    });

    test('YouTube chunked range retries transient 503 mid-download and throws on mid-stream 403', () async {
      final tmpDir = await Directory.systemTemp.createTemp('cdx_yt_chunk_test_');
      try {
        final payload = List<int>.generate(25, (i) => 65 + (i % 26));
        int chunk2Calls = 0;
        final retryClient = MockClient((req) async {
          final range = req.url.queryParameters['range'] ?? '';
          if (range == '0-9') {
            return http.Response.bytes(payload.sublist(0, 10), 206, headers: {
              'content-range': 'bytes 0-9/25',
            });
          }
          if (range == '10-19') {
            chunk2Calls++;
            if (chunk2Calls == 1) {
              return http.Response('Service Unavailable', 503);
            }
            return http.Response.bytes(payload.sublist(10, 20), 206, headers: {
              'content-range': 'bytes 10-19/25',
            });
          }
          if (range == '20-24') {
            return http.Response.bytes(payload.sublist(20, 25), 206, headers: {
              'content-range': 'bytes 20-24/25',
            });
          }
          return http.Response('Bad Range $range', 400);
        });

        final outFile = File('${tmpDir.path}/ok.mp4');
        final ok = await SocialMediaDownloadService.downloadChunkedRangeForTest(
          client: retryClient,
          url: 'https://rr1.googlevideo.com/videoplayback?clen=25&range=0-99',
          outputFile: outFile,
          chunkSize: 10,
        );
        expect(ok, isTrue);
        expect(chunk2Calls, 2);
        expect(await outFile.readAsBytes(), payload);

        final forbiddenClient = MockClient((req) async {
          final range = req.url.queryParameters['range'] ?? '';
          if (range == '0-9') {
            return http.Response.bytes(payload.sublist(0, 10), 206, headers: {
              'content-range': 'bytes 0-9/25',
            });
          }
          return http.Response('Forbidden', 403);
        });

        final failFile = File('${tmpDir.path}/fail.mp4');
        await expectLater(
          () => SocialMediaDownloadService.downloadChunkedRangeForTest(
            client: forbiddenClient,
            url: 'https://rr1.googlevideo.com/videoplayback?clen=25',
            outputFile: failFile,
            chunkSize: 10,
          ),
          throwsA(predicate((e) => e.toString().contains('HTTP 403'))),
        );

        expect(
          SocialMediaDownloadService.extractYouTubeVideoIdForTest(
            const SocialMediaResolvedPackage(
              platform: SocialMediaPlatform.youtube,
              source: 'on_device_youtube_innertube_vr',
              title: 'Demo Clip',
              author: 'Channel',
              thumbnailUrl: 'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
              pageUrl: '',
              durationSec: 10,
              items: [],
            ),
          ),
          'dQw4w9WgXcQ',
        );
      } finally {
        await tmpDir.delete(recursive: true);
      }
    });
  });
}
