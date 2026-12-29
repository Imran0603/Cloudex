import 'package:flutter_test/flutter_test.dart';
import 'package:cloudex/services/worldwide_music_service.dart';

void main() {
  group('WorldwideMusicService festive calendar mapping', () {
    test('maps Malaysian and global festive periods accurately', () {
      expect(
        WorldwideMusicService.currentFestiveMeta(DateTime(2026, 12, 24)).id,
        'festive_christmas',
      );
      expect(
        WorldwideMusicService.currentFestiveMeta(DateTime(2026, 2, 1)).id,
        'festive_cny',
      );
      expect(
        WorldwideMusicService.currentFestiveMeta(DateTime(2026, 3, 25)).id,
        'festive_raya',
      );
      expect(
        WorldwideMusicService.currentFestiveMeta(DateTime(2026, 8, 31)).id,
        'festive_merdeka',
      );
      expect(
        WorldwideMusicService.currentFestiveMeta(DateTime(2026, 10, 28)).id,
        'festive_deepavali',
      );
    });
  });

  group('WorldwideMusicService search consensus ranking', () {
    test('ranks original cross-catalog hit above obscure cover', () {
      final raw = <WorldwideTrack>[
        const WorldwideTrack(
          id: 'cover_1',
          title: 'Stay (Acoustic Cover)',
          artist: 'Random Cover Band',
          album: 'Acoustic Covers',
          artworkUrl: 'https://example.com/cover.jpg',
          durationSec: 145,
          source: 'itunes',
          popularityScore: 500,
        ),
        const WorldwideTrack(
          id: 'dz_1',
          title: 'STAY',
          artist: 'The Kid LAROI & Justin Bieber',
          album: 'STAY',
          artworkUrl: 'https://example.com/stay_dz.jpg',
          durationSec: 141,
          source: 'deezer',
          popularityScore: 900,
        ),
        const WorldwideTrack(
          id: 'ap_1',
          title: 'STAY',
          artist: 'The Kid LAROI & Justin Bieber',
          album: 'STAY - Single',
          artworkUrl: 'https://example.com/stay_ap.jpg',
          durationSec: 141,
          source: 'itunes',
          popularityScore: 860,
        ),
      ];

      final ranked =
          WorldwideMusicService.deduplicateAndRankResults('stay', raw);
      expect(ranked, isNotEmpty);
      expect(ranked.first.artist, contains('The Kid LAROI'));
      // Cross-catalog duplicate collapsed into 1 top result
      expect(
        ranked.where((t) => t.artist.contains('The Kid LAROI')).length,
        1,
      );
    });
  });
}
