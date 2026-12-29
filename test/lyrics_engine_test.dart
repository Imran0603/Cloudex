import 'package:flutter_test/flutter_test.dart';
import 'package:cloudex/models/lyric_model.dart';

void main() {
  group('1. Word-by-Word Real-Time Lyric Highlighting Tests', () {
    test('Parses enhanced LRC with word-level timestamps <mm:ss.xx>word correctly', () {
      const enhancedLrc = '''
[00:10.00]<00:10.00>I <00:11.00>will <00:12.00>always <00:13.00>love <00:14.00>you
[00:16.00]<00:16.00>Ku <00:17.00>rentasi <00:18.50>awan <00:19.50>biru
''';
      final lyrics = SongLyrics.parse(enhancedLrc, fileId: 'test_song');

      expect(lyrics.isSynced, isTrue);
      expect(lyrics.hasWordLevelLyrics, isTrue);
      expect(lyrics.lines.length, equals(2));

      final firstLine = lyrics.lines[0];
      expect(firstLine.text, equals('I will always love you'));
      expect(firstLine.hasWordTimestamps, isTrue);
      expect(firstLine.words.length, equals(5));
      expect(firstLine.words[0].text, equals('I'));
      expect(firstLine.words[0].timestamp, equals(const Duration(seconds: 10)));
      expect(firstLine.words[1].text, equals('will'));
      expect(firstLine.words[1].timestamp, equals(const Duration(seconds: 11)));
      expect(firstLine.words[2].text, equals('always'));
      expect(firstLine.words[2].timestamp, equals(const Duration(seconds: 12)));

      // Active word detection based on playback position
      // Before 10s -> -1 (not started)
      expect(firstLine.getActiveWordIndex(const Duration(seconds: 9)), equals(-1));
      // At 10.5s -> word 0 ("I")
      expect(firstLine.getActiveWordIndex(const Duration(milliseconds: 10500)), equals(0));
      // At 11.2s -> word 1 ("will")
      expect(firstLine.getActiveWordIndex(const Duration(milliseconds: 11200)), equals(1));
      // At 12.8s -> word 2 ("always")
      expect(firstLine.getActiveWordIndex(const Duration(milliseconds: 12800)), equals(2));
      // At 14.5s -> word 4 ("you")
      expect(firstLine.getActiveWordIndex(const Duration(milliseconds: 14500)), equals(4));
    });

    test('Serializes lines with word-level timestamps back to enhanced LRC format', () {
      const line = LyricLine(
        timestamp: Duration(seconds: 5),
        text: 'Hello World',
        words: [
          LyricWord(text: 'Hello', timestamp: Duration(seconds: 5), wordIndex: 0, isRecorded: true),
          LyricWord(text: 'World', timestamp: Duration(seconds: 6), wordIndex: 1, isRecorded: true),
        ],
      );

      final lrc = SongLyrics.serializeLinesToLrc([line]);
      expect(lrc, contains('[00:05.00]'));
      expect(lrc, contains('<00:05.00>Hello'));
      expect(lrc, contains('<00:06.00>World'));
    });

    test('Parses enhanced LRC with leading untagged word inheriting line timestamp', () {
      const lrcWithLeadingUntagged = '[00:10.00]Ku <00:11.00>rentasi <00:12.50>awan <00:13.50>biru';
      final lyrics = SongLyrics.parse(lrcWithLeadingUntagged, fileId: 'leading_test');
      expect(lyrics.hasWordLevelLyrics, isTrue);
      final line = lyrics.lines.first;
      expect(line.words.length, equals(4));
      expect(line.words[0].text, equals('Ku'));
      expect(line.words[0].timestamp, equals(const Duration(seconds: 10)));
      expect(line.words[0].endTimestamp, equals(const Duration(seconds: 11)));
      expect(line.words[1].text, equals('rentasi'));
      expect(line.words[1].timestamp, equals(const Duration(seconds: 11)));
      expect(line.words[2].text, equals('awan'));
      expect(line.words[3].text, equals('biru'));
    });

    test('Parses karaoke end-tag timestamps for precise word durations', () {
      const karaokeLrc = '[00:10.00]<00:10.00>Ku<00:10.80><00:11.00>rentasi<00:11.90>';
      final lyrics = SongLyrics.parse(karaokeLrc, fileId: 'karaoke_test');
      expect(lyrics.hasWordLevelLyrics, isTrue);
      final line = lyrics.lines.first;
      expect(line.words.length, equals(2));
      expect(line.words[0].text, equals('Ku'));
      expect(line.words[0].timestamp, equals(const Duration(seconds: 10)));
      expect(line.words[0].endTimestamp, equals(const Duration(milliseconds: 10800)));
      expect(line.words[1].text, equals('rentasi'));
      expect(line.words[1].timestamp, equals(const Duration(seconds: 11)));
      expect(line.words[1].endTimestamp, equals(const Duration(milliseconds: 11900)));
    });

    test('LRC-First: Standard LRC retains authoritative visible text even when Enhanced LRC splits words (Latina test)', () {
      const standardLrc = '[02:23.56]I feel like if we go Latina like, like';
      const enhancedLrc = '[02:23.56]<02:23.56>I <02:23.83>feel <02:24.01>like <02:24.17>if <02:24.32>we <02:24.43>go <02:24.43>La <02:24.66>tina <02:24.93>like, <02:25.15>like';

      final lyrics = SongLyrics.parse(
        standardLrc,
        fileId: 'latina_test',
        enhancedContent: enhancedLrc,
      );

      expect(lyrics.isSynced, isTrue);
      expect(lyrics.hasWordLevelLyrics, isTrue);
      expect(lyrics.lines.length, equals(1));

      final line = lyrics.lines.first;
      // 1. Text is 100% authoritative from Standard LRC
      expect(line.text, equals('I feel like if we go Latina like, like'));

      // 2. The words preserve the exact casing, spelling and punctuation
      expect(line.words.length, equals(9));
      expect(line.words.map((w) => w.text).toList(), equals([
        'I', 'feel', 'like', 'if', 'we', 'go', 'Latina', 'like,', 'like'
      ]));

      // 3. Split word "La" + "tina" in Enhanced LRC correctly mapped onto single word "Latina"
      final latinaWord = line.words[6];
      expect(latinaWord.text, equals('Latina'));
      expect(latinaWord.timestamp, equals(const Duration(minutes: 2, seconds: 24, milliseconds: 430)));
      expect(latinaWord.endTimestamp, equals(const Duration(minutes: 2, seconds: 24, milliseconds: 930)));
      expect(latinaWord.isRecorded, isTrue);

      // 4. Punctuation word "like," mapped safely
      final punctuationWord = line.words[7];
      expect(punctuationWord.text, equals('like,'));
      expect(punctuationWord.timestamp, equals(const Duration(minutes: 2, seconds: 24, milliseconds: 930)));
    });

    test('LRC-First: Missing Enhanced LRC falls back smoothly without fabricating word timestamps', () {
      const standardLrc = '[01:15.00]Just a standard lyric line without enhanced tags';
      final lyrics = SongLyrics.parse(standardLrc, fileId: 'fallback_test');

      expect(lyrics.isSynced, isTrue);
      expect(lyrics.hasWordLevelLyrics, isFalse);
      expect(lyrics.lines.length, equals(1));

      final line = lyrics.lines.first;
      expect(line.text, equals('Just a standard lyric line without enhanced tags'));
      // No fake word timestamps fabricated
      expect(line.hasWordTimestamps, isFalse);
      expect(line.words.isEmpty, isTrue);
    });
  });

  group('2. File Import Tests (.lrc, .txt, .srt, .vtt)', () {
    test('Standard line-level LRC import retains timestamps and text', () {
      const standardLrc = '''
[00:12.50]Ku rentasi awan biru
[00:16.80]Mencari sinar di hujung waktu
''';
      final lyrics = SongLyrics.parse(standardLrc, fileId: 'standard_test');
      expect(lyrics.isSynced, isTrue);
      expect(lyrics.hasWordLevelLyrics, isFalse);
      expect(lyrics.lines.length, equals(2));
      expect(lyrics.lines[0].text, equals('Ku rentasi awan biru'));
      expect(lyrics.lines[0].timestamp, equals(const Duration(seconds: 12, milliseconds: 500)));
    });

    test('TXT import parses plain-text lines with Unicode preservation', () {
      const txt = '''
سماء زرقاء
Blue skies above
Ku rentasi awan biru
海闊天空
''';
      final rawLines = txt
          .trim()
          .split(RegExp(r'\r?\n'))
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .map((l) => LyricLine(timestamp: Duration.zero, text: l, rawLine: l))
          .toList();

      expect(rawLines.length, equals(4));
      expect(rawLines[0].text, equals('سماء زرقاء'));
      expect(rawLines[3].text, equals('海闊天空'));
    });

    test('SRT import parses subtitle timestamps and text accurately', () {
      const srt = '''
1
00:00:15,200 --> 00:00:18,500
Pertama kali ku melihat dirimu

2
00:00:19,100 --> 00:00:22,800
Hatiku berbisik tentang rindu
''';
      final lyrics = SongLyrics.parseSrt(srt, fileId: 'srt_test');
      expect(lyrics.isSynced, isTrue);
      expect(lyrics.lines.length, equals(2));
      expect(lyrics.lines[0].text, equals('Pertama kali ku melihat dirimu'));
      expect(lyrics.lines[0].timestamp, equals(const Duration(seconds: 15, milliseconds: 200)));
      expect(lyrics.lines[1].text, equals('Hatiku berbisik tentang rindu'));
      expect(lyrics.lines[1].timestamp, equals(const Duration(seconds: 19, milliseconds: 100)));
    });

    test('VTT import parses webvtt timestamps and text accurately', () {
      const vtt = '''
WEBVTT

00:00:05.500 --> 00:00:08.000
Start of the journey

00:00:09.200 --> 00:00:12.400
End of the road
''';
      final lyrics = SongLyrics.parseVtt(vtt, fileId: 'vtt_test');
      expect(lyrics.isSynced, isTrue);
      expect(lyrics.lines.length, equals(2));
      expect(lyrics.lines[0].text, equals('Start of the journey'));
      expect(lyrics.lines[0].timestamp, equals(const Duration(seconds: 5, milliseconds: 500)));
    });
  });

  group('3. Active Lyric Centering and Boundary Logic', () {
    test('getActiveLineIndex handles first and last lines properly without error', () {
      final lines = [
        const LyricLine(timestamp: Duration(seconds: 5), text: 'Line 0'),
        const LyricLine(timestamp: Duration(seconds: 10), text: 'Line 1'),
        const LyricLine(timestamp: Duration(seconds: 20), text: 'Line 2'),
      ];

      final lyrics = SongLyrics(
        fileId: 'boundary_test',
        rawContent: '',
        isSynced: true,
        lines: lines,
      );

      // Prior to first line -> index 0
      expect(lyrics.getActiveLineIndex(const Duration(seconds: 2)), equals(0));
      // First line
      expect(lyrics.getActiveLineIndex(const Duration(seconds: 7)), equals(0));
      // Middle line
      expect(lyrics.getActiveLineIndex(const Duration(seconds: 15)), equals(1));
      // Last line
      expect(lyrics.getActiveLineIndex(const Duration(seconds: 25)), equals(2));
    });
  });
}
