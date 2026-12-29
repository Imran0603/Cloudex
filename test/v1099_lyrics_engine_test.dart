import 'package:flutter_test/flutter_test.dart';
import 'package:cloudex/models/lyric_model.dart';
import 'package:cloudex/services/ai_enhanced_lrc_service.dart';
import 'package:cloudex/services/lyric_romanizer.dart';

void main() {
  group('SongLyrics.parse & sync accuracy', () {
    test('strips UTF-8 BOM, metadata tags, and instrumental markers', () {
      const raw = '\uFEFF'
          '[ti:Test Song]\n'
          '[ar:Test Artist]\n'
          '[al:Test Album]\n'
          '[by:LRCGET]\n'
          '[00:14.00]First real lyric\n'
          '[00:20.00]♪\n'
          '[00:22.00](Instrumental)\n'
          '[00:36.50]Second real lyric\n';

      final parsed = SongLyrics.parse(raw, fileId: 'track_1');
      expect(parsed.isSynced, isTrue);
      expect(parsed.lines.length, 2);
      expect(parsed.lines[0].text, 'First real lyric');
      expect(parsed.lines[0].timestamp, const Duration(seconds: 14));
      expect(parsed.lines[1].text, 'Second real lyric');
      expect(parsed.lines[1].timestamp, const Duration(milliseconds: 36500));

      // Before first timestamp -> -1 (no premature bolding)
      expect(parsed.getActiveLineIndex(Duration.zero), -1);
      expect(parsed.getActiveLineIndex(const Duration(seconds: 13)), -1);
      expect(parsed.getActiveLineIndex(const Duration(seconds: 14)), 0);
      expect(parsed.getActiveLineIndex(const Duration(seconds: 37)), 1);
    });

    test('applies [offset:ms] and sorts multi-timestamp choruses chronologically', () {
      const raw = '[offset:500]\n'
          '[00:05.00]Verse one\n'
          '[00:20.00][01:00.00]Repeated chorus\n'
          '[00:40.00]Verse two\n';

      final parsed = SongLyrics.parse(raw, fileId: 'track_2');
      expect(parsed.lines.length, 4);
      expect(parsed.lines.map((l) => l.text).toList(), [
        'Verse one',
        'Repeated chorus',
        'Verse two',
        'Repeated chorus',
      ]);
      // [offset:500] shifts timestamps earlier by 500ms
      expect(parsed.lines[0].timestamp, const Duration(milliseconds: 4500));
      expect(parsed.lines[1].timestamp, const Duration(milliseconds: 19500));
      expect(parsed.lines[2].timestamp, const Duration(milliseconds: 39500));
      expect(parsed.lines[3].timestamp, const Duration(milliseconds: 59500));
    });

    test('supports colon fractional timestamps [mm:ss:xx]', () {
      const raw = '[00:12:50]Hello world\n[00:18:25]Next line\n';
      final parsed = SongLyrics.parse(raw, fileId: 'track_3');
      expect(parsed.lines.length, 2);
      expect(parsed.lines[0].timestamp, const Duration(milliseconds: 12500));
      expect(parsed.lines[1].timestamp, const Duration(milliseconds: 18250));
    });
  });

  group('LrclibLyricsHelper strict matching', () {
    test('rejects wrong artist and >35s duration mismatch', () {
      final candidates = <Map<String, dynamic>>[
        {
          'id': 1,
          'trackName': 'Stay',
          'artistName': 'Completely Wrong Singer',
          'albumName': 'Other',
          'duration': 142,
          'syncedLyrics': '[00:05.00]Wrong song',
          'plainLyrics': 'Wrong song',
        },
        {
          'id': 2,
          'trackName': 'Stay',
          'artistName': 'The Kid LAROI',
          'albumName': 'Stay (Slowed + Reverb)',
          'duration': 210, // +68s mismatch -> reject
          'syncedLyrics': '[00:08.00]Slowed version',
          'plainLyrics': 'Slowed version',
        },
        {
          'id': 3,
          'trackName': 'Stay',
          'artistName': 'The Kid LAROI',
          'albumName': 'Stay',
          'duration': 141,
          'syncedLyrics': '[00:04.00]I do the same thing I told you',
          'plainLyrics': 'I do the same thing I told you',
        },
      ];

      final best = LrclibLyricsHelper.selectBestLrclibCandidate(
        candidates,
        title: 'Stay',
        artist: 'The Kid LAROI',
        durationSec: 142.0,
      );
      expect(best, isNotNull);
      expect(best!.id, 3);
    });
  });

  group('LyricRomanizer multilingual support', () {
    test('romanizes Korean, Japanese, Chinese, and Thai', () {
      expect(LyricRomanizer.romanize('사랑해'), isNot('사랑해'));
      expect(LyricRomanizer.romanize('ありがとう'), 'arigatou');
      expect(LyricRomanizer.romanize('我爱你'), 'wo ai ni');
      expect(LyricRomanizer.romanize('รัก'), isNot('รัก'));
    });
  });
}
