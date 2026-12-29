import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cloudex/services/hf_service.dart';
import 'package:cloudex/services/worldwide_music_service.dart';
import 'package:cloudex/services/cloud_op_queue.dart';
import 'package:cloudex/models/cloud_file.dart';
import 'package:cloudex/widgets/ambient_apple_music_backdrop.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('3-Dataset Structural Auto-Discovery from HF API Key', () {
    test(
      'accurately recovers Phone, PC, and Private Vault datasets among 20+ unrelated datasets without .cloud_registry.json',
      () {
        final candidates = <({String id, bool isPrivate, List<String> paths})>[
          // 15 unrelated public & private ML/research datasets on the same HF account
          for (int i = 1; i <= 12; i++)
            (
              id: 'Im222/ml-benchmark-dataset-$i',
              isPrivate: i.isEven,
              paths: const [
                '.gitattributes',
                'README.md',
                'train.parquet',
                'validation.parquet',
              ],
            ),
          (
            id: 'Im222/llm-finetune-lora',
            isPrivate: true,
            paths: const ['.gitattributes', 'data/prompts.jsonl', 'README.md'],
          ),
          // Actual CloudeX PC Cloud Disk dataset
          (
            id: 'Im222/dedbead61f631468',
            isPrivate: false,
            paths: const [
              '.gitattributes',
              '.pc_devices.json',
              'pc_sync/Desktop/report.pdf',
            ],
          ),
          // Actual CloudeX Phone General Storage dataset
          (
            id: 'Im222/de561eb8c01551a6',
            isPrivate: false,
            paths: const [
              '.gitattributes',
              '.file_dates.json',
              '.trash_index.json',
              '.albums_index.json',
              'photos/IMG_001.jpg',
              'videos/CLIP_002.mp4',
              'music/song.mp3',
              'folders/Work/notes.pdf',
            ],
          ),
          // Actual CloudeX Private Vault dataset (even if .cloud_registry.json was lost!)
          (
            id: 'Im222/dee126ac95303279',
            isPrivate: true,
            paths: const [
              '.gitattributes',
              '.vault_meta.json',
              'vault/videos/secret_clip.mp4',
              'vault/folders/ID_Cards/ic.jpg',
            ],
          ),
        ];

        final classified = HfService.classifyThreeDatasetsFromMetadata(
          username: 'Im222',
          candidates: candidates,
        );

        expect(classified['phoneRepoId'], 'Im222/de561eb8c01551a6');
        expect(classified['pcRepoId'], 'Im222/dedbead61f631468');
        expect(classified['vaultRepoId'], 'Im222/dee126ac95303279');
      },
    );
  });

  group('Music Studio Search Ranking, Deduplication & Verification', () {
    test(
      'deduplicates multi-provider tracks, merges verified full-stream URL, and ranks popular original above covers/karaoke',
      () {
        final rawResults = <WorldwideTrack>[
          // Obscure karaoke upload that happened to appear early
          const WorldwideTrack(
            id: 'it_karaoke_1',
            title: 'Bukan Cinta Biasa (Karaoke Version)',
            artist: 'Party Tyme Karaoke',
            album: 'Karaoke Hits',
            artworkUrl: 'https://example.com/k.jpg',
            durationSec: 248,
            source: 'itunes',
            popularityScore: 820,
          ),
          // Cover by another singer with lower popularity
          const WorldwideTrack(
            id: 'dz_cover_2',
            title: 'Bukan Cinta Biasa',
            artist: 'Indie Cover Singer',
            album: 'Acoustic Sessions',
            artworkUrl: 'https://example.com/c.jpg',
            durationSec: 240,
            source: 'deezer',
            popularityScore: 210,
          ),
          // Famous original on Deezer
          const WorldwideTrack(
            id: 'dz_orig',
            title: 'Bukan Cinta Biasa (Official Audio)',
            artist: 'Siti Nurhaliza',
            album: 'E.M.A.S',
            artworkUrl: 'https://example.com/dz_big.jpg',
            previewUrl: 'https://example.com/dz_prev.mp3',
            durationSec: 249,
            source: 'deezer',
            popularityScore: 910,
          ),
          // Same famous original on iTunes (duplicate!)
          const WorldwideTrack(
            id: 'it_orig',
            title: 'Bukan Cinta Biasa - Single',
            artist: 'Siti Nurhaliza',
            album: 'E.M.A.S',
            artworkUrl: 'https://example.com/600x600bb.jpg',
            previewUrl: 'https://example.com/it_prev.m4a',
            durationSec: 250,
            source: 'itunes',
            popularityScore: 860,
          ),
          // Same famous original on JioSaavn with direct 320kbps full stream (duplicate!)
          const WorldwideTrack(
            id: 'saavn_orig',
            title: 'Bukan Cinta Biasa',
            artist: 'Siti Nurhaliza',
            album: 'E.M.A.S',
            artworkUrl: 'https://example.com/150x150.jpg',
            previewUrl: 'https://aac.saavncdn.com/full_320.mp4',
            directFullStreamUrl: 'https://aac.saavncdn.com/full_320.mp4',
            durationSec: 250,
            source: 'saavn',
            popularityScore: 620,
          ),
        ];

        final ranked = WorldwideMusicService.deduplicateAndRankResults(
          'Bukan Cinta Biasa',
          rawResults,
        );

        // 3 duplicate provider entries for Siti Nurhaliza must collapse into 1!
        final sitiEntries = ranked
            .where((t) =>
                t.catalogType == 'song' &&
                t.artist.toLowerCase().contains('siti nurhaliza'))
            .toList();
        expect(sitiEntries.length, 1);

        // Popular original by Siti Nurhaliza MUST sit at #1 above cover & karaoke
        expect(ranked.first.artist, 'Siti Nurhaliza');
        // Merged direct full stream from Saavn preserved on high-res iTunes metadata!
        expect(
          ranked.first.directFullStreamUrl,
          'https://aac.saavncdn.com/full_320.mp4',
        );
        expect(ranked.first.artworkUrl, contains('600x600bb'));
        // Karaoke pushed to the very bottom
        expect(ranked.last.artist, 'Party Tyme Karaoke');
      },
    );

    test(
      'detects Artist Name search intent and puts Artist profile + popular original songs first',
      () {
        final rawResults = <WorldwideTrack>[
          const WorldwideTrack(
            id: 'artist_99',
            title: 'Jay Chou',
            artist: 'Jay Chou',
            album: 'Mandopop',
            artworkUrl: '',
            source: 'itunes_catalog',
            catalogType: 'artist',
            artistId: 99,
          ),
          const WorldwideTrack(
            id: 'it_1',
            title: '晴天',
            artist: 'Jay Chou',
            album: '葉惠美',
            artworkUrl: 'https://example.com/jay_600x600bb.jpg',
            durationSec: 269,
            source: 'itunes',
            popularityScore: 950,
          ),
          const WorldwideTrack(
            id: 'it_2',
            title: '告白氣球',
            artist: 'Jay Chou',
            album: '周杰倫的床邊故事',
            artworkUrl: 'https://example.com/jay2_600x600bb.jpg',
            durationSec: 215,
            source: 'itunes',
            popularityScore: 920,
          ),
          const WorldwideTrack(
            id: 'it_tribute',
            title: 'Jay Chou Tribute Medley (Karaoke)',
            artist: 'Karaoke Stars',
            album: 'Tribute',
            artworkUrl: 'https://example.com/k.jpg',
            durationSec: 300,
            source: 'itunes',
            popularityScore: 700,
          ),
        ];

        final ranked = WorldwideMusicService.deduplicateAndRankResults(
          'Jay Chou',
          rawResults,
        );

        expect(ranked.first.catalogType, 'artist');
        expect(ranked.first.title, 'Jay Chou');
        // Enriched artist artwork from top song!
        expect(ranked.first.artworkUrl, 'https://example.com/jay_600x600bb.jpg');
        expect(ranked[1].title, '晴天');
        expect(ranked[2].title, '告白氣球');
      },
    );

    test(
      'selectVerifiedInnerTubeVideoId rejects wrong artist, 1-hour loop, and cover, selecting verified Official Topic audio',
      () {
        const target = WorldwideTrack(
          id: 'it_bl',
          title: 'Blinding Lights',
          artist: 'The Weeknd',
          album: 'After Hours',
          artworkUrl: '',
          durationSec: 200,
        );

        final fakeInnerTubeJson = {
          'contents': [
            {
              // Wrong first videoId (unrelated promo / different song)
              'videoRenderer': {
                'videoId': 'WRONG_AD_01',
                'title': {
                  'runs': [
                    {'text': 'Top Pop Hits Mix 2026 Nonstop'}
                  ]
                },
                'ownerText': {
                  'runs': [
                    {'text': 'Charts Channel'}
                  ]
                },
                'lengthText': {'simpleText': '58:12'},
              }
            },
            {
              // Acoustic cover by another person
              'videoRenderer': {
                'videoId': 'COVER_VID02',
                'title': {
                  'runs': [
                    {'text': 'Blinding Lights - The Weeknd (Acoustic Cover)'}
                  ]
                },
                'ownerText': {
                  'runs': [
                    {'text': 'Bedroom Guitarist'}
                  ]
                },
                'lengthText': {'simpleText': '3:18'},
              }
            },
            {
              // True official YouTube Music Topic audio matching duration (3:20 = 200s)
              'videoRenderer': {
                'videoId': 'fHI8X4OXluQ',
                'title': {
                  'runs': [
                    {'text': 'Blinding Lights'}
                  ]
                },
                'ownerText': {
                  'runs': [
                    {'text': 'The Weeknd - Topic'}
                  ]
                },
                'lengthText': {'simpleText': '3:20'},
              }
            },
          ],
        };

        final chosenId = WorldwideMusicService.selectVerifiedInnerTubeVideoId(
          fakeInnerTubeJson,
          target,
        );
        expect(chosenId, 'fHI8X4OXluQ');
      },
    );

    test(
      'buildRecommendedPlaylists creates personalized playlists matched to user taste',
      () async {
        SharedPreferences.setMockInitialValues({});
        final svc = WorldwideMusicService.instance;
        await svc.recordSearchQuery('mandopop jay chou');

        final cpopTracks = List.generate(
          6,
          (i) => WorldwideTrack(
            id: 'cp_$i',
            title: '華語熱門歌曲 $i',
            artist: '周杰倫',
            album: 'Mandopop Hits',
            artworkUrl: 'https://example.com/cp_$i.jpg',
            durationSec: 220,
            popularityScore: 900 - i * 10,
          ),
        );
        final myTracks = List.generate(
          6,
          (i) => WorldwideTrack(
            id: 'my_$i',
            title: 'Lagu Cinta $i',
            artist: 'Siti Nurhaliza',
            album: 'Malay Hits',
            artworkUrl: 'https://example.com/my_$i.jpg',
            durationSec: 230,
            popularityScore: 880 - i * 10,
          ),
        );

        final playlists = await svc.buildRecommendedPlaylists(
          recentTracks: [cpopTracks.first, myTracks.first],
          favoriteTracks: [cpopTracks[1]],
          homeCharts: {
            'cp': cpopTracks,
            'my': myTracks,
            'global': [...cpopTracks.take(3), ...myTracks.take(3)],
          },
        );

        expect(playlists, isNotEmpty);
        expect(
          playlists.any((p) =>
              p.title.contains('Mandopop') ||
              p.title.contains('Daily Rotation')),
          isTrue,
        );
      },
    );
  });

  group('CloudOpQueue Cross-Repo Copy Optimistic Overlay', () {
    test(
        'applyOverlay projects cross-repo copy into target repository while retaining source',
        () async {
      SharedPreferences.setMockInitialValues({});
      await CloudOpQueue.instance.clearForTesting();

      final srcFile = CloudFile(
        id: 'v:vault/photos/pic.jpg',
        filename: 'pic.jpg',
        path: 'vault/photos/pic.jpg',
        size: 1024,
        mimeType: 'image/jpeg',
        extension: 'jpg',
        downloadUrl:
            'https://huggingface.co/datasets/Im222/vault/resolve/main/vault/photos/pic.jpg',
        createdAt: DateTime(2026, 12, 1),
        modifiedAt: DateTime(2026, 12, 1),
        isVault: true,
      );

      await CloudOpQueue.instance.enqueue(
        PendingCloudOp(
          id: 'copy_1',
          type: CloudMutationType.copy,
          sourceRepo: 'Im222/vault',
          targetRepo: 'Im222/phone',
          oldPath: 'vault/photos/pic.jpg',
          newPath: 'albums/Holiday/pic.jpg',
          commitMessage: 'Copy from Vault to Holiday album',
          filename: 'pic.jpg',
          isVaultTarget: false,
          createdAtMs: DateTime.now().millisecondsSinceEpoch,
        ),
        token: '', // keep queued without draining over network
      );

      final combinedView = <CloudFile>[srcFile];
      CloudOpQueue.instance.applyOverlay(combinedView);

      expect(combinedView.length, 2);
      expect(
        combinedView.any((f) => f.isVault && f.path == 'vault/photos/pic.jpg'),
        isTrue,
      );
      final copied = combinedView.firstWhere((f) => !f.isVault);
      expect(copied.path, 'albums/Holiday/pic.jpg');
      expect(copied.albumName, 'Holiday');

      await CloudOpQueue.instance.clearForTesting();
    });
  });

  group('Aurora Full-Album Palette Extraction', () {
    test('extractFullAlbumPalette captures all distinct vivid colors across album cover',
        () {
      // Synthetic 4-quadrant RGBA album cover: crimson, teal, gold, violet
      final pixels = <int>[];
      void addBlock(int r, int g, int b, int count) {
        for (int i = 0; i < count; i++) {
          pixels.addAll([r, g, b, 255]);
        }
      }

      addBlock(220, 38, 90, 120); // crimson/magenta
      addBlock(16, 185, 165, 120); // aurora teal
      addBlock(245, 180, 35, 100); // warm gold
      addBlock(110, 65, 235, 100); // electric violet

      final palette = AmbientAppleMusicBackdrop.extractFullAlbumPalette(
        Uint8List.fromList(pixels),
      );

      expect(palette.length, greaterThanOrEqualTo(4));
      // Ensure distinct hue families are preserved (not collapsed into one average)
      final hues = palette.map((c) => HSLColor.fromColor(c).hue).toList();
      final maxHueSpread = hues.reduce((a, b) => a > b ? a : b) -
          hues.reduce((a, b) => a < b ? a : b);
      expect(maxHueSpread, greaterThan(120.0));
    });
  });

  group('Real-World Im222 5-Dataset & JioSaavn DES & Trending Song Search', () {
    test('classifies exact Im222 5-dataset account topology even when PC repo only has .gitattributes',
        () {
      final classified = HfService.classifyThreeDatasetsFromMetadata(
        username: 'Im222',
        candidates: const [
          (
            id: 'Im222/CloudeX',
            isPrivate: false,
            paths: ['.cloudex_dates.json', '.gitattributes', 'Music/Tracks/test.mp3'],
          ),
          (
            id: 'Im222/de561eb8c01551a6',
            isPrivate: false,
            paths: [
              '.cloudex/accounts/BYTEX-57752.json',
              '.cloudex_dates.json',
              '.gitattributes',
              'Photos/Metadata/vid_1.json',
              'Photos/Metadata/vid_2.json',
              'Photos/Metadata/vid_3.json',
              'Photos/Metadata/vid_4.json',
            ],
          ),
          (
            id: 'Im222/dedbead61f631468',
            isPrivate: false,
            paths: ['.gitattributes'],
          ),
          (
            id: 'Im222/dee126ac95303279',
            isPrivate: true,
            paths: ['.cloud_registry.json', '.gitattributes', '.pc_devices.json'],
          ),
          (
            id: 'Im222/d62aa7398546301c',
            isPrivate: false,
            paths: ['.gitattributes', 'invites/CDX-KHEH-24XW.json'],
          ),
        ],
      );

      expect(classified['phoneRepoId'], 'Im222/de561eb8c01551a6');
      expect(classified['pcRepoId'], 'Im222/dedbead61f631468');
      expect(classified['vaultRepoId'], 'Im222/dee126ac95303279');
    });

    test('trending song search is never hijacked by an obscure artist with the same name and merges collab duplicates',
        () {
      final raw = <WorldwideTrack>[
        const WorldwideTrack(
          id: 'artist_obscure',
          title: 'Apt',
          artist: 'Apt',
          album: 'Artist',
          artworkUrl: 'https://example.com/obscure.jpg',
          catalogType: 'artist',
          artistId: 111,
        ),
        const WorldwideTrack(
          id: 'album_obscure',
          title: 'Weird Underground EP',
          artist: 'Apt',
          album: 'Weird Underground EP',
          artworkUrl: 'https://example.com/weird_ep.jpg',
          catalogType: 'album',
          collectionId: 222,
        ),
        const WorldwideTrack(
          id: 'obscure_song_1',
          title: 'Random Track 1',
          artist: 'Apt',
          album: 'Weird Underground EP',
          artworkUrl: 'https://example.com/weird_ep.jpg',
          durationSec: 180,
          popularityScore: 220,
        ),
        const WorldwideTrack(
          id: 'obscure_song_2',
          title: 'Random Track 2',
          artist: 'Apt',
          album: 'Weird Underground EP',
          artworkUrl: 'https://example.com/weird_ep.jpg',
          durationSec: 190,
          popularityScore: 200,
        ),
        // Duplicate 1: Apple iTunes collab version
        const WorldwideTrack(
          id: 'it_apt',
          title: 'APT.',
          artist: 'ROSÉ & Bruno Mars',
          album: 'rosie',
          artworkUrl: 'https://example.com/apt_600x600bb.jpg',
          durationSec: 170,
          source: 'itunes',
          popularityScore: 860,
        ),
        // Duplicate 2: Deezer single-artist credit version
        const WorldwideTrack(
          id: 'dz_apt',
          title: 'APT',
          artist: 'ROSÉ',
          album: 'APT. - Single',
          artworkUrl: 'https://example.com/apt_cover_big.jpg',
          durationSec: 169,
          source: 'deezer',
          popularityScore: 980,
        ),
      ];

      final ranked = WorldwideMusicService.deduplicateAndRankResults('APT', raw);

      // #1 MUST be the trending hit song APT., NOT the obscure artist 'Apt'!
      expect(ranked.first.catalogType, 'song');
      expect(ranked.first.title, 'APT.');
      expect(ranked.first.artist, 'ROSÉ & Bruno Mars');

      // Duplicate 'APT.' and 'APT' by ROSÉ collapsed into 1 entry
      final roseSongs = ranked
          .where((t) =>
              t.catalogType == 'song' &&
              t.artist.toUpperCase().contains('ROS'))
          .toList();
      expect(roseSongs.length, 1);

      // Weird unrelated album 'Weird Underground EP' filtered out
      expect(
        ranked.any((t) => t.title == 'Weird Underground EP'),
        isFalse,
      );
    });
  });
}
