import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:cloudex/services/ai_enhanced_lrc_service.dart';

void main() {
  group('AiLrcFormatter Multilingual & Hook Preservation Tests', () {
    test('repairs clamped stuck timestamps into strictly monotonic order', () {
      final raw = [
        const AiTimedWord(start: 81.34, end: 81.34, text: 'I'),
        const AiTimedWord(start: 81.34, end: 81.34, text: 'just'),
        const AiTimedWord(start: 81.34, end: 81.34, text: 'wanna'),
        const AiTimedWord(start: 81.34, end: 81.34, text: 'keep'),
        const AiTimedWord(start: 81.34, end: 81.34, text: 'the'),
        const AiTimedWord(start: 81.34, end: 81.34, text: 'shots'),
        const AiTimedWord(start: 81.34, end: 81.34, text: 'going'),
      ];

      final repaired = AiLrcFormatter.repairWordTimings(raw);
      expect(repaired.length, 7);
      for (int i = 1; i < repaired.length; i++) {
        expect(repaired[i].start, greaterThan(repaired[i - 1].start));
        expect(repaired[i].end, greaterThan(repaired[i].start));
      }
    });

    test('preserves legitimate love-love-love hooks and 3+ mixed scripts', () {
      final raw = [
        // English
        const AiTimedWord(start: 1.0, end: 1.3, text: 'I'),
        const AiTimedWord(start: 1.35, end: 1.65, text: "don't"),
        const AiTimedWord(start: 1.7, end: 1.95, text: 'need'),
        const AiTimedWord(start: 2.0, end: 2.3, text: 'your'),
        const AiTimedWord(
            start: 2.35, end: 4.5, text: 'love-love-love-love-love-love-love'),
        // Korean after pause
        const AiTimedWord(start: 5.5, end: 5.8, text: '이유'),
        const AiTimedWord(start: 5.85, end: 6.2, text: '따윈'),
        const AiTimedWord(start: 6.25, end: 6.6, text: '없이'),
        // Malay / Japanese mix after pause
        const AiTimedWord(start: 7.4, end: 7.7, text: 'Kita'),
        const AiTimedWord(start: 7.75, end: 8.1, text: 'teruskan'),
        const AiTimedWord(start: 8.15, end: 8.6, text: '夜まで'),
      ];

      final out = AiLrcFormatter.formatLines(raw);
      expect(out.enhancedLrc, contains('love-love-love-love-love-love-love'));
      expect(out.enhancedLrc, contains('이유'));
      expect(out.enhancedLrc, contains('따윈'));
      expect(out.enhancedLrc, contains('Kita'));
      expect(out.enhancedLrc, contains('夜まで'));
      expect(out.lineCount, greaterThanOrEqualTo(3));
    });

    test('stitches overlapping audio chunks without losing or duplicating words', () {
      final chunk0 = [
        const AiTimedWord(start: 0.2, end: 0.5, text: 'Now'),
        const AiTimedWord(start: 0.55, end: 0.85, text: 'we'),
        const AiTimedWord(start: 0.9, end: 1.4, text: 'outside'),
      ];
      final chunk1 = [
        const AiTimedWord(start: 0.92, end: 1.42, text: 'outside'),
        const AiTimedWord(start: 1.6, end: 2.0, text: '어디든가'),
      ];

      final stitched = AiLrcFormatter.stitchChunkWordLists([chunk0, chunk1]);
      final texts = stitched.map((w) => w.text).toList();
      expect(texts, ['Now', 'we', 'outside', '어디든가']);
    });

    test('aligns multilingual reference lyrics (ALLDAY PROJECT - CRASH sample) accurately', () {
      const refLyrics = '''
[ar: ALLDAY PROJECT]
[ti: CRASH]

[00:00.02]I just wanna keep the shots going
Blame it on me
이유 따윈 없이 We crash the party

오늘 밤은 무계획
You tryin' me, two drinks 'cause I'm the one
I don't need your love-love-love-love-love-love-love
''';

      final heardWords = [
        const AiTimedWord(start: 0.10, end: 0.35, text: 'I'),
        const AiTimedWord(start: 0.45, end: 0.75, text: 'just'),
        const AiTimedWord(start: 0.80, end: 1.10, text: 'wanna'),
        const AiTimedWord(start: 1.15, end: 1.50, text: 'keep'),
        const AiTimedWord(start: 1.55, end: 2.05, text: 'shots'),
        const AiTimedWord(start: 2.10, end: 2.60, text: 'going'),
        const AiTimedWord(start: 2.75, end: 3.15, text: 'Blame'),
        const AiTimedWord(start: 3.50, end: 3.90, text: 'me'),
        const AiTimedWord(start: 6.10, end: 6.45, text: 'We'),
        const AiTimedWord(start: 6.50, end: 6.90, text: 'crash'),
        const AiTimedWord(start: 7.05, end: 7.45, text: 'party'),
        const AiTimedWord(start: 25.2, end: 25.6, text: '오늘'),
        const AiTimedWord(start: 25.8, end: 26.2, text: '밤은'),
        const AiTimedWord(start: 28.0, end: 28.4, text: 'try'),
        const AiTimedWord(start: 29.1, end: 29.5, text: 'drinks'),
        const AiTimedWord(start: 30.2, end: 30.6, text: 'one'),
        const AiTimedWord(start: 34.0, end: 34.3, text: 'I'),
        const AiTimedWord(start: 34.4, end: 34.7, text: "don't"),
        const AiTimedWord(start: 34.8, end: 35.1, text: 'need'),
        const AiTimedWord(start: 36.2, end: 38.0, text: 'love'),
      ];

      final aligned = AiLrcFormatter.alignReferenceLyricsToWords(
        refLyrics,
        heardWords,
        totalDurationSec: 45.0,
      );

      expect(aligned.standardLrc, contains('I just wanna keep the shots going'));
      expect(aligned.standardLrc, contains('이유 따윈 없이 We crash the party'));
      expect(aligned.standardLrc, contains('오늘 밤은 무계획'));
      expect(
        aligned.standardLrc,
        contains("You tryin' me, two drinks 'cause I'm the one"),
      );
      expect(
        aligned.standardLrc,
        contains("I don't need your love-love-love-love-love-love-love"),
      );
      expect(aligned.enhancedLrc, contains('<'));
    });

    test('LrclibLyricsHelper cleans messy filenames and picks duration-matched synced match', () {
      final parsed = LrclibLyricsHelper.parseTrackQuery(
        filename: 'ALLDAY PROJECT - CRASH (Official Audio) [320kbps].mp3',
        profileTitle: null,
        profileArtist: 'Bytex Music Studio',
        profileAlbum: 'Bytex Cloud Lossless',
      );
      expect(parsed.artist, equals('ALLDAY PROJECT'));
      expect(parsed.title, equals('CRASH'));
      expect(parsed.album, isNull);

      final selected = LrclibLyricsHelper.selectBestLrclibCandidate(
        [
          {
            'id': 1,
            'trackName': 'CRASH (Sped Up)',
            'artistName': 'Nightcore Covers',
            'albumName': '',
            'duration': 122.0,
            'syncedLyrics': '[00:01.00]wrong cover',
            'plainLyrics': 'wrong cover',
          },
          {
            'id': 2,
            'trackName': 'CRASH',
            'artistName': 'ALLDAY PROJECT',
            'albumName': 'CRASH - EP',
            'duration': 173.0,
            'syncedLyrics': '[00:00.17]I just wanna keep the shots going\n[00:04.48]이유 따윈 없이 We crash the party',
            'plainLyrics': 'I just wanna keep the shots going',
          },
        ],
        title: parsed.title,
        artist: parsed.artist,
        durationSec: 172.0,
      );
      expect(selected, isNotNull);
      expect(selected!.id, equals(2));
      expect(selected.hasSyncedLyrics, isTrue);
    });

    test('enhanceSyncedLrcToWordLevel preserves Hangul + hooks with vocal envelope sync', () {
      const synced = '''
[00:00.17]I just wanna keep the shots going
[00:04.48]이유 따윈 없이 We crash the party

[00:58.40]I don't need your love-love-love-love-love-love-love
''';
      // 70 seconds @ 20 Hz (50ms per bin): mark vocal bursts cleanly
      final env = List<int>.filled(1400, 5);
      for (int i = 4; i < 60; i++) {
        env[i] = 80;
      }
      for (int i = 90; i < 150; i++) {
        env[i] = 85;
      }
      for (int i = 1170; i < 1245; i++) {
        env[i] = 92;
      }

      final out = AiLrcFormatter.enhanceSyncedLrcToWordLevel(
        synced,
        vocalEnvelope: env,
        envelopeHopSec: 0.05,
        globalShiftSec: 0.0,
        totalDurationSec: 70.0,
      );

      expect(out.lineCount, equals(3));
      expect(out.standardLrc, contains('이유 따윈 없이 We crash the party'));
      expect(out.enhancedLrc, contains('love-love-love-love-love-love-love'));
      expect(out.enhancedLrc, contains('<'));
    });

    test('alignReferenceLyricsToWords matches Hangul inflection & English contractions via similarity', () {
      expect(AiLrcFormatter.tokenSimilarity('파틸', '파티'), greaterThanOrEqualTo(0.75));
      expect(AiLrcFormatter.tokenSimilarity("tryin'", 'try'), greaterThanOrEqualTo(0.70));

      const ref = '''
오늘 밤은 네 파틸 엎어
You tryin' me
''';
      final heard = [
        const AiTimedWord(start: 10.0, end: 10.3, text: '오늘'),
        const AiTimedWord(start: 10.4, end: 10.8, text: '밤은'),
        const AiTimedWord(start: 11.2, end: 11.6, text: '파티'),
        const AiTimedWord(start: 14.0, end: 14.4, text: 'try'),
      ];
      final out = AiLrcFormatter.alignReferenceLyricsToWords(
        ref,
        heard,
        totalDurationSec: 20.0,
      );
      expect(out.standardLrc, contains('오늘 밤은 네 파틸 엎어'));
      expect(out.standardLrc, contains("You tryin' me"));
      expect(out.standardLrc, contains('[00:10.00]'));
      expect(out.standardLrc, contains('[00:1'));
    });

    test('detects untitled tracks and multi-song medleys/mixes accurately', () {
      expect(LrclibLyricsHelper.isGenericOrUntitled('Track 01'), isTrue);
      expect(LrclibLyricsHelper.isGenericOrUntitled('AUD_20261204_1200'), isTrue);
      expect(LrclibLyricsHelper.isGenericOrUntitled('untitled_mix'), isTrue);
      expect(LrclibLyricsHelper.isGenericOrUntitled('ALLDAY PROJECT - CRASH'), isFalse);

      expect(LrclibLyricsHelper.isLikelyMultiSongMix('DJ Nonstop Mix 2026', 240.0), isTrue);
      expect(LrclibLyricsHelper.isLikelyMultiSongMix('Chill Playlist', 1350.0), isTrue);
      expect(LrclibLyricsHelper.isLikelyMultiSongMix('CRASH', 172.0), isFalse);
    });

    test('tags standalone ad-libs and soft support echoes as backing vocals', () {
      final adlib = AiLrcFormatter.formatLineWithBackingDetection('yeah yeah');
      expect(adlib, equals('(yeah yeah)'));

      final normal = AiLrcFormatter.formatLineWithBackingDetection('We crash the party');
      expect(normal, equals('We crash the party'));

      // Soft support vocal echo (< 32% peak envelope) wrapped automatically in (...)
      final env = List<int>.filled(400, 90);
      for (int i = 100; i < 160; i++) {
        env[i] = 18;
      }
      final raw = [
        const AiTimedWord(start: 1.0, end: 1.4, text: 'We'),
        const AiTimedWord(start: 1.45, end: 1.85, text: 'crash'),
        const AiTimedWord(start: 1.9, end: 2.3, text: 'the'),
        const AiTimedWord(start: 2.35, end: 2.8, text: 'party'),
        const AiTimedWord(start: 5.2, end: 5.6, text: 'crash'),
        const AiTimedWord(start: 5.65, end: 6.1, text: 'it'),
      ];
      final out = AiLrcFormatter.formatLines(
        raw,
        vocalEnvelope: env,
        envelopeHopSec: 0.05,
      );
      expect(out.standardLrc, contains('We crash the party'));
      expect(out.standardLrc, contains('(crash it)'));
    });

    test('verifyLyricsMatchAudio rejects wrong-song lyrics even with shared common words', () {
      final heardFromCrash = [
        const AiTimedWord(start: 0.2, end: 0.5, text: 'I'),
        const AiTimedWord(start: 0.5, end: 0.8, text: 'just'),
        const AiTimedWord(start: 0.8, end: 1.1, text: 'wanna'),
        const AiTimedWord(start: 1.1, end: 1.4, text: 'keep'),
        const AiTimedWord(start: 1.4, end: 1.7, text: 'the'),
        const AiTimedWord(start: 1.7, end: 2.0, text: 'shots'),
        const AiTimedWord(start: 2.0, end: 2.4, text: 'going'),
        const AiTimedWord(start: 2.6, end: 3.0, text: 'Blame'),
        const AiTimedWord(start: 3.1, end: 3.4, text: 'it'),
        const AiTimedWord(start: 3.4, end: 3.7, text: 'on'),
        const AiTimedWord(start: 3.7, end: 4.0, text: 'me'),
        const AiTimedWord(start: 4.5, end: 5.0, text: 'crash'),
        const AiTimedWord(start: 5.1, end: 5.6, text: 'party'),
      ];

      const wrongSongLyrics = '''
[00:01.00]I just wanna love you now and forever
[00:05.00]You know that baby I got you in the night
[00:09.00]Hold my hand and never let go
''';

      const rightSongLyrics = '''
[00:00.02]I just wanna keep the shots going
[00:02.67]Blame it on me
[00:04.48]이유 따윈 없이 We crash the party
''';

      expect(
        AiEnhancedLrcService.verifyLyricsMatchAudio(
          wrongSongLyrics,
          heardFromCrash,
        ),
        isFalse,
      );
      expect(
        AiEnhancedLrcService.verifyLyricsMatchAudio(
          rightSongLyrics,
          heardFromCrash,
        ),
        isTrue,
      );
    });

    test('snapLinesToOfficialDictionary fixes DJ remix repeated/chopped lines at real DJ timestamps', () {
      const official = '''
[00:00.02]I just wanna keep the shots going
[00:02.67]Blame it on me
[00:04.48]이유 따윈 없이 We crash the party
''';
      // DJ remix loops the hook twice at 01:10 and 01:16 with slightly garbled Whisper spelling,
      // plus a custom DJ shoutout at 01:22 that is NOT in the official lyrics.
      final djHeard = [
        const AiTimedWord(start: 70.0, end: 70.3, text: 'I'),
        const AiTimedWord(start: 70.35, end: 70.65, text: 'just'),
        const AiTimedWord(start: 70.7, end: 71.0, text: 'wanna'),
        const AiTimedWord(start: 71.05, end: 71.35, text: 'keep'),
        const AiTimedWord(start: 71.4, end: 71.7, text: 'shots'),
        const AiTimedWord(start: 71.75, end: 72.1, text: "goin'"),
        // Second DJ loop at 76s
        const AiTimedWord(start: 76.0, end: 76.3, text: 'I'),
        const AiTimedWord(start: 76.35, end: 76.65, text: 'just'),
        const AiTimedWord(start: 76.7, end: 77.0, text: 'wanna'),
        const AiTimedWord(start: 77.05, end: 77.35, text: 'keep'),
        const AiTimedWord(start: 77.4, end: 77.7, text: 'shots'),
        const AiTimedWord(start: 77.75, end: 78.1, text: "goin'"),
        // Custom DJ shoutout at 82s (should remain untouched!)
        const AiTimedWord(start: 82.0, end: 82.4, text: 'DJ'),
        const AiTimedWord(start: 82.45, end: 82.9, text: 'Bytex'),
        const AiTimedWord(start: 82.95, end: 83.4, text: 'remix'),
      ];

      final snapped = AiLrcFormatter.snapLinesToOfficialDictionary(djHeard, official);
      expect(snapped.standardLrc, contains('[01:10.00]I just wanna keep the shots going'));
      expect(snapped.standardLrc, contains('[01:16.00]I just wanna keep the shots going'));
      expect(snapped.standardLrc, contains('[01:22.00]DJ Bytex remix'));
    });

    test('resamplePcm16Wav rescales 16-bit mono WAV cleanly for 0.80x and 1.22x', () {
      const sampleCount = 1600;
      final wav = Uint8List(44 + sampleCount * 2);
      final bd = ByteData.sublistView(wav);
      // RIFF....WAVEfmt ....data....
      wav.setRange(0, 4, [0x52, 0x49, 0x46, 0x46]);
      bd.setUint32(4, 36 + sampleCount * 2, Endian.little);
      wav.setRange(8, 12, [0x57, 0x41, 0x56, 0x45]);
      bd.setUint16(22, 1, Endian.little); // mono
      bd.setUint32(24, 16000, Endian.little); // 16 kHz
      bd.setUint16(34, 16, Endian.little); // 16-bit
      bd.setUint32(40, sampleCount * 2, Endian.little);
      for (int i = 0; i < sampleCount; i++) {
        bd.setInt16(44 + i * 2, ((i % 40) - 20) * 500, Endian.little);
      }

      final slowed = AiEnhancedLrcService.resamplePcm16Wav(wav, 0.80);
      final sped = AiEnhancedLrcService.resamplePcm16Wav(wav, 1.22);
      expect(slowed, isNotNull);
      expect(sped, isNotNull);
      // 0.80x produces 25% more samples (slower/lower pitch)
      expect((slowed!.length - 44) ~/ 2, equals(2000));
      // 1.22x produces fewer samples (faster/higher pitch)
      expect((sped!.length - 44) ~/ 2, closeTo((1600 / 1.22).round(), 2));
    });

    test('alignReferenceLyricsToWords detects gap backing/harmony vocals and soft support lines', () {
      const ref = '''
We crash the party
Take it or leave
''';
      final heard = [
        const AiTimedWord(start: 2.0, end: 2.3, text: 'We'),
        const AiTimedWord(start: 2.35, end: 2.7, text: 'crash'),
        const AiTimedWord(start: 2.75, end: 3.0, text: 'the'),
        const AiTimedWord(start: 3.05, end: 3.5, text: 'party'),
        // Unmatched backing/harmony ad-lib heard cleanly in the 5-second gap!
        const AiTimedWord(start: 6.2, end: 6.5, text: 'oh'),
        const AiTimedWord(start: 6.55, end: 6.9, text: 'yeah'),
        // Next lead reference line
        const AiTimedWord(start: 10.0, end: 10.3, text: 'Take'),
        const AiTimedWord(start: 10.35, end: 10.6, text: 'it'),
        const AiTimedWord(start: 10.65, end: 10.9, text: 'or'),
        const AiTimedWord(start: 10.95, end: 11.4, text: 'leave'),
      ];
      final aligned = AiLrcFormatter.alignReferenceLyricsToWords(
        ref,
        heard,
        totalDurationSec: 15.0,
      );
      expect(aligned.standardLrc, contains('We crash the party'));
      expect(aligned.standardLrc, contains('(oh yeah)'));
      expect(aligned.standardLrc, contains('Take it or leave'));
    });
  });
}
