import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import '../models/cloud_file.dart';
import '../models/lyric_model.dart';
import 'account_service.dart';
import 'backend_gateway_service.dart';
import 'bytex_audio_playback_service.dart';
import 'lyrics_service.dart';
import 'music_catalog_sync_service.dart';
import 'song_profile_service.dart';

class AiEnhancedLrcResult {
  final bool success;
  final String? standardLrc;
  final String? enhancedLrc;
  final SongLyrics? savedLyrics;
  final int lineCount;
  final int wordCount;
  final String? language;
  final String? error;

  const AiEnhancedLrcResult({
    required this.success,
    this.standardLrc,
    this.enhancedLrc,
    this.savedLyrics,
    this.lineCount = 0,
    this.wordCount = 0,
    this.language,
    this.error,
  });
}

class AiTimedWord {
  final double start;
  final double end;
  final String text;

  const AiTimedWord({
    required this.start,
    required this.end,
    required this.text,
  });

  AiTimedWord copyWith({double? start, double? end, String? text}) =>
      AiTimedWord(
        start: start ?? this.start,
        end: end ?? this.end,
        text: text ?? this.text,
      );
}

class AiFormattedLrcOutput {
  final String standardLrc;
  final String enhancedLrc;
  final int lineCount;
  final int wordCount;

  const AiFormattedLrcOutput({
    required this.standardLrc,
    required this.enhancedLrc,
    required this.lineCount,
    required this.wordCount,
  });
}

class LrclibCandidate {
  final int id;
  final String trackName;
  final String artistName;
  final String albumName;
  final double durationSec;
  final String syncedLyrics;
  final String plainLyrics;

  const LrclibCandidate({
    required this.id,
    required this.trackName,
    required this.artistName,
    required this.albumName,
    required this.durationSec,
    required this.syncedLyrics,
    required this.plainLyrics,
  });

  bool get hasSyncedLyrics => syncedLyrics.trim().isNotEmpty;
  bool get hasPlainLyrics => plainLyrics.trim().isNotEmpty;

  factory LrclibCandidate.fromJson(Map<String, dynamic> json) {
    return LrclibCandidate(
      id: (json['id'] as num?)?.toInt() ?? 0,
      trackName: (json['trackName'] ?? '').toString().trim(),
      artistName: (json['artistName'] ?? '').toString().trim(),
      albumName: (json['albumName'] ?? '').toString().trim(),
      durationSec: (json['duration'] as num?)?.toDouble() ?? 0.0,
      syncedLyrics: (json['syncedLyrics'] ?? '').toString().trim(),
      plainLyrics: (json['plainLyrics'] ?? '').toString().trim(),
    );
  }
}

/// Pure query sanitizer & high-precision candidate ranker for LRCLIB multilingual lookup.
class LrclibLyricsHelper {
  static final RegExp _extRegex = RegExp(
    r'\.(mp3|m4a|aac|flac|wav|ogg|opus|wma|btxm|webm)$',
    caseSensitive: false,
  );
  static final RegExp _noiseBracketRegex = RegExp(
    r'[\(\[\{]\s*(?:official\s*(?:music\s*)?(?:video|audio|mv|lyric\s*video)|lyric\s*video|lyrics?|audio|mv|visualizer|hd|4k|hq|explicit|clean|m4a|mp3|flac|\d{3}kbps)\s*[\)\]\}]',
    caseSensitive: false,
  );
  static final RegExp _noiseWordRegex = RegExp(
    r'\b(?:official\s*(?:music\s*)?(?:video|audio|mv)|320kbps|128kbps|lyrics\s*video)\b',
    caseSensitive: false,
  );

  static const Set<String> _defaultArtists = {
    'bytex music studio',
    'cloudex audio',
    'unknown artist',
    'unknown',
    'various artists',
  };

  static String _cleanQueryPart(String raw) {
    return raw
        .replaceAll(_extRegex, '')
        .replaceAll('_', ' ')
        .replaceAll(_noiseBracketRegex, ' ')
        .replaceAll(_noiseWordRegex, ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static final RegExp _genericTitleRegex = RegExp(
    r'^(?:track[\s_-]*\d+|audio[\s_-]*\d*|aud[\s_-]+\d[\d_-]*|vid[\s_-]+\d[\d_-]*|ptt[\s_-]+\d[\d_-]*|rec(?:ording)?[\s_-]*\d[\d_-]*|voice[\s_-]*\d[\d_-]*|untitled(?:[\s_-].*)?|unknown(?:[\s_-].*)?|song[\s_-]*\d+|whatsapp\s*audio.*|\d{4,})$',
    caseSensitive: false,
  );
  static final RegExp _medleyKeywordRegex = RegExp(
    r'\b(?:medley|mashup|megamix|nonstop|non[\s-]?stop|dj\s*mix|full\s*album|compilation|playlist|mixtape)\b',
    caseSensitive: false,
  );

  static bool isGenericOrUntitled(String title) {
    final clean = title.trim();
    if (clean.length < 2) return true;
    return _genericTitleRegex.hasMatch(clean);
  }

  static bool isLikelyMultiSongMix(String title, double durationSec) {
    if (durationSec >= 480.0) return true; // 8+ minutes likely medley/mix
    return _medleyKeywordRegex.hasMatch(title);
  }

  static ({String title, String? artist, String? album}) parseTrackQuery({
    required String filename,
    String? profileTitle,
    String? profileArtist,
    String? profileAlbum,
  }) {
    final cleanedFile = _cleanQueryPart(filename);
    final rawProfTitle = (profileTitle ?? '').trim();
    final hasProfTitle = rawProfTitle.isNotEmpty &&
        rawProfTitle.toLowerCase() != 'untitled track';

    String title = hasProfTitle ? _cleanQueryPart(rawProfTitle) : cleanedFile;
    if (title.isEmpty) title = cleanedFile;

    final rawArtist = (profileArtist ?? '').trim();
    String? artist = rawArtist.isNotEmpty &&
            !_defaultArtists.contains(rawArtist.toLowerCase())
        ? rawArtist
        : null;

    if (artist == null && title.contains(' - ')) {
      final dashIdx = title.indexOf(' - ');
      final left = title.substring(0, dashIdx).trim();
      final right = title.substring(dashIdx + 3).trim();
      if (left.isNotEmpty && right.isNotEmpty) {
        artist = left;
        title = right;
      }
    }

    final rawAlbum = (profileAlbum ?? '').trim();
    final album =
        rawAlbum.isNotEmpty && rawAlbum.toLowerCase() != 'bytex cloud lossless'
            ? rawAlbum
            : null;

    return (title: title, artist: artist, album: album);
  }

  static double bigramSimilarity(String a, String b) {
    final na = AiLrcFormatter.normToken(a);
    final nb = AiLrcFormatter.normToken(b);
    if (na.isEmpty || nb.isEmpty) return 0.0;
    if (na == nb) return 1.0;
    if (na.length < 2 || nb.length < 2) {
      return na.contains(nb) || nb.contains(na) ? 0.75 : 0.0;
    }

    final aGrams = <String, int>{};
    for (int i = 0; i < na.length - 1; i++) {
      final g = na.substring(i, i + 2);
      aGrams[g] = (aGrams[g] ?? 0) + 1;
    }
    int matches = 0;
    for (int i = 0; i < nb.length - 1; i++) {
      final g = nb.substring(i, i + 2);
      final count = aGrams[g] ?? 0;
      if (count > 0) {
        matches++;
        aGrams[g] = count - 1;
      }
    }
    return (2.0 * matches) / ((na.length - 1) + (nb.length - 1));
  }

  static LrclibCandidate? selectBestLrclibCandidate(
    List<Map<String, dynamic>> rawCandidates, {
    required String title,
    String? artist,
    double? durationSec,
  }) {
    final queryTitleNorm = AiLrcFormatter.normToken(title);
    if (queryTitleNorm.isEmpty) return null;
    final queryArtistNorm =
        artist != null ? AiLrcFormatter.normToken(artist) : '';

    LrclibCandidate? best;
    double bestScore = -1000.0;

    for (final raw in rawCandidates) {
      final cand = LrclibCandidate.fromJson(raw);
      if (!cand.hasSyncedLyrics && !cand.hasPlainLyrics) continue;

      final candTitleNorm = AiLrcFormatter.normToken(cand.trackName);
      if (candTitleNorm.isEmpty) continue;

      double score = 0.0;
      final titleSim = bigramSimilarity(queryTitleNorm, candTitleNorm);
      final exactTitle = candTitleNorm == queryTitleNorm;
      final containsTitle = candTitleNorm.contains(queryTitleNorm) ||
          queryTitleNorm.contains(candTitleNorm);

      if (!exactTitle && !containsTitle && titleSim < 0.45) {
        continue;
      }
      score += titleSim * 40.0;
      if (exactTitle) {
        score += 36.0;
      } else if (containsTitle) {
        score += 18.0;
      }

      if (queryArtistNorm.isNotEmpty) {
        final candArtistNorm = AiLrcFormatter.normToken(cand.artistName);
        if (candArtistNorm.isNotEmpty) {
          final aSim = bigramSimilarity(queryArtistNorm, candArtistNorm);
          if (candArtistNorm == queryArtistNorm) {
            score += 36.0;
          } else if (candArtistNorm.contains(queryArtistNorm) ||
              queryArtistNorm.contains(candArtistNorm)) {
            score += 26.0;
          } else if (aSim >= 0.55) {
            score += 20.0 * aSim;
          } else if (queryArtistNorm.length >= 3 && aSim < 0.35) {
            // Hard reject mismatched artists so common titles never attach wrong song's lyrics
            continue;
          } else if (queryArtistNorm.length >= 3) {
            score -= 32.0;
          }
        }
      }

      if (durationSec != null &&
          durationSec > 10.0 &&
          cand.durationSec > 10.0) {
        final diff = (cand.durationSec - durationSec).abs();
        if (diff > 35.0) {
          // Reject sped-up / slowed / live / wrong-edit timestamps
          continue;
        }
        if (diff <= 4.0) {
          score += 35.0;
        } else if (diff <= 10.0) {
          score += 20.0;
        } else if (diff <= 18.0) {
          score += 8.0;
        } else {
          score -= 45.0;
        }
      }

      score += cand.hasSyncedLyrics ? 26.0 : 8.0;

      if (score > bestScore) {
        bestScore = score;
        best = cand;
      }
    }

    return bestScore >= 48.0 ? best : null;
  }
}

/// Pure Dart formatter, timestamp repairer, overlap stitcher, and reference-lyrics
/// aligner for multi-language songs (3+ mixed languages).
class AiLrcFormatter {
  static String fmtTime(double sec) {
    final safe = sec.isFinite && sec > 0 ? sec : 0.0;
    final mins = safe ~/ 60;
    final secs = (safe % 60).floor();
    final cs = (((safe - safe.floor()) * 100).floor()).clamp(0, 99);
    return '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}.${cs.toString().padLeft(2, '0')}';
  }

  static String normToken(String raw) {
    return raw
        .toLowerCase()
        .replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '')
        .trim();
  }

  /// Decomposes precomposed Hangul syllables into individual Jamo so morphological
  /// suffixes/inflections (e.g. "파틸" vs "파티") match with high phonetic recall.
  static String _expandHangulJamo(String s) {
    final buf = StringBuffer();
    for (final r in s.runes) {
      if (r >= 0xAC00 && r <= 0xD7A3) {
        final idx = r - 0xAC00;
        final cho = idx ~/ 588;
        final jung = (idx % 588) ~/ 28;
        final jong = idx % 28;
        buf.writeCharCode(0x1100 + cho);
        buf.writeCharCode(0x1161 + jung);
        if (jong > 0) buf.writeCharCode(0x11A7 + jong);
      } else {
        buf.writeCharCode(r);
      }
    }
    return buf.toString();
  }

  static double _diceCoeff(String a, String b) {
    if (a.length < 2 || b.length < 2) return 0.0;
    final counts = <String, int>{};
    for (int i = 0; i < a.length - 1; i++) {
      final g = a.substring(i, i + 2);
      counts[g] = (counts[g] ?? 0) + 1;
    }
    int hit = 0;
    for (int i = 0; i < b.length - 1; i++) {
      final g = b.substring(i, i + 2);
      final c = counts[g] ?? 0;
      if (c > 0) {
        hit++;
        counts[g] = c - 1;
      }
    }
    return (2.0 * hit) / ((a.length - 1) + (b.length - 1));
  }

  static double tokenSimilarity(String rawA, String rawB) {
    final a = normToken(rawA);
    final b = normToken(rawB);
    if (a.isEmpty || b.isEmpty) return 0.0;
    if (a == b) return 1.0;

    final ja = _expandHangulJamo(a);
    final jb = _expandHangulJamo(b);
    if (ja == jb) return 0.96;

    if (a.length >= 3 && b.length >= 3 && (a.contains(b) || b.contains(a))) {
      return 0.78;
    }
    if (ja.length >= 3 &&
        jb.length >= 3 &&
        (ja.contains(jb) || jb.contains(ja))) {
      return 0.76;
    }

    final dice = math.max(_diceCoeff(a, b), _diceCoeff(ja, jb));
    if (dice >= 0.52) {
      return (0.50 + 0.42 * dice).clamp(0.50, 0.92);
    }
    return 0.0;
  }

  static String detectScript(String token) {
    for (final rune in token.runes) {
      if ((rune >= 0xAC00 && rune <= 0xD7AF) ||
          (rune >= 0x1100 && rune <= 0x11FF) ||
          (rune >= 0x3130 && rune <= 0x318F)) {
        return 'hangul';
      }
      if (rune >= 0x3040 && rune <= 0x30FF) return 'kana';
      if (rune >= 0x4E00 && rune <= 0x9FFF) return 'cjk';
      if (rune >= 0x0600 && rune <= 0x06FF) return 'arabic';
      if (rune >= 0x0400 && rune <= 0x04FF) return 'cyrillic';
    }
    return 'latin';
  }

  static double tokenWeight(String token) {
    final hyphenCount = '-'.allMatches(token).length;
    final alnumLen =
        token.replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '').length;
    return math.max(
        1.0, math.min(8.0, alnumLen * 0.4 + hyphenCount * 0.8 + 0.6));
  }

  static bool isJunkLine(String text) {
    final raw = text.trim();
    if (raw.isEmpty) return true;
    final alphaNum =
        raw.replaceAll(RegExp(r'[\s\p{P}\p{S}]', unicode: true), '');
    if (alphaNum.isEmpty) return true;

    final lower = raw.toLowerCase();
    const junk = [
      'thank you for watching',
      'thanks for watching',
      'subscribe to my channel',
      'like and subscribe',
      'please subscribe',
      'subtitles by',
      'amara.org',
      'mbc뉴스',
      'mbc 뉴스',
      '시청해 주셔서 감사합니다',
      '구독과 좋아요',
      'ご視聴ありがとうございました',
      'チャンネル登録',
      'terima kasih kerana menonton',
      'terima kasih telah menonton',
      'jangan lupa subscribe',
    ];
    for (final j in junk) {
      if (lower.includes(j) && lower.length <= j.length + 18) return true;
    }

    final tokens =
        lower.split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    if (tokens.length >= 10 && !lower.contains('-')) {
      if (tokens.toSet().length == 1) return true;
    }
    return false;
  }

  /// Repairs collapsed/duplicate or backwards word timestamps using monotonic anchor interpolation.
  static List<AiTimedWord> repairWordTimings(List<AiTimedWord> raw) {
    if (raw.isEmpty) return const [];
    final words = raw
        .where((w) => w.text.trim().isNotEmpty)
        .map((w) => AiTimedWord(
              start: math.max(0.0, w.start.isFinite ? w.start : 0.0),
              end: w.end.isFinite ? math.max(0.0, w.end) : 0.0,
              text: w.text.trim(),
            ))
        .toList();
    if (words.isEmpty) return const [];

    final anchors = <int>[0];
    double lastAnchorStart = words[0].start;
    for (int i = 1; i < words.length; i++) {
      if (words[i].start > lastAnchorStart + 0.025) {
        anchors.add(i);
        lastAnchorStart = words[i].start;
      }
    }

    for (int a = 0; a < anchors.length; a++) {
      final startIdx = anchors[a];
      final startSec = words[startIdx].start;
      final hasNext = a + 1 < anchors.length;
      final nextIdx = hasNext ? anchors[a + 1] : words.length;
      final count = nextIdx - startIdx;
      if (count <= 1) continue;

      double totalW = 0.0;
      for (int k = startIdx; k < nextIdx; k++) {
        totalW += tokenWeight(words[k].text);
      }
      final double span = hasNext
          ? math.max(0.18 * count, words[nextIdx].start - startSec)
          : math.max(
              0.28 * count,
              words[nextIdx - 1].end > startSec
                  ? words[nextIdx - 1].end - startSec
                  : 0.28 * count,
            );

      double accumW = 0.0;
      for (int k = startIdx; k < nextIdx; k++) {
        final frac = totalW > 0 ? accumW / totalW : (k - startIdx) / count;
        words[k] = words[k].copyWith(start: startSec + span * frac);
        accumW += tokenWeight(words[k].text);
      }
    }

    for (int i = 0; i < words.length; i++) {
      double s = words[i].start;
      if (i > 0 && s <= words[i - 1].start + 0.02) {
        s = words[i - 1].start + 0.14;
      }
      final nextStart = i + 1 < words.length ? words[i + 1].start : s + 0.36;
      final estEnd = words[i].end > s + 0.08
          ? words[i].end
          : math.min(nextStart, s + 0.42);
      words[i] = words[i].copyWith(
        start: s,
        end: math.max(s + 0.08, estEnd),
      );
    }
    return words;
  }

  /// Stitches consecutive chunk word lists, deduplicating the 3s overlap region cleanly.
  static List<AiTimedWord> stitchChunkWordLists(
      List<List<AiTimedWord>> chunkLists) {
    final merged = <AiTimedWord>[];

    for (final rawList in chunkLists) {
      final chunk = repairWordTimings(rawList);
      if (chunk.isEmpty) continue;
      if (merged.isEmpty) {
        merged.addAll(chunk);
        continue;
      }

      final overlapStart = chunk.first.start;
      final mergedEnd = merged.last.end;

      // Drop exact/fuzzy overlap suffix in `merged` vs prefix in `chunk`
      int bestMergedCut = merged.length;
      int bestChunkSkip = 0;

      if (mergedEnd >= overlapStart - 0.35) {
        final tailStart = math.max(0, merged.length - 18);
        int bestMatchLen = 0;

        for (int mIdx = tailStart; mIdx < merged.length; mIdx++) {
          if (merged[mIdx].start < overlapStart - 1.5) continue;
          final mNorm = normToken(merged[mIdx].text);
          if (mNorm.isEmpty) continue;

          for (int cIdx = 0; cIdx < math.min(12, chunk.length); cIdx++) {
            final cNorm = normToken(chunk[cIdx].text);
            if (cNorm.isEmpty) continue;
            if (mNorm == cNorm &&
                (merged[mIdx].start - chunk[cIdx].start).abs() <= 2.2) {
              int k = 1;
              while (mIdx + k < merged.length &&
                  cIdx + k < chunk.length &&
                  normToken(merged[mIdx + k].text) ==
                      normToken(chunk[cIdx + k].text)) {
                k++;
              }
              if (k > bestMatchLen) {
                bestMatchLen = k;
                // Keep the earlier chunk's anchor up to match end, skip matching prefix of new chunk
                bestMergedCut = mIdx + k;
                bestChunkSkip = cIdx + k;
              }
            }
          }
        }

        if (bestMatchLen == 0) {
          // Time-based fallback: drop words in chunk earlier than merged's last end - 0.08s
          while (bestChunkSkip < chunk.length &&
              chunk[bestChunkSkip].start <= mergedEnd - 0.08) {
            bestChunkSkip++;
          }
        }
      }

      if (bestMergedCut < merged.length) {
        merged.removeRange(bestMergedCut, merged.length);
      }
      if (bestChunkSkip < chunk.length) {
        merged.addAll(chunk.sublist(bestChunkSkip));
      }
    }

    return repairWordTimings(merged);
  }

  static const Set<String> _adlibTokens = {
    'yeah',
    'yea',
    'yuh',
    'uh',
    'ooh',
    'ooo',
    'oooh',
    'aah',
    'ahh',
    'ah',
    'oh',
    'ohh',
    'woah',
    'whoa',
    'hey',
    'ey',
    'ayy',
    'ay',
    'eh',
    'mm',
    'mmm',
    'hmm',
    'la',
    'na',
    'da',
    'ha',
    'hah',
    'skrrt',
    'brr',
    'yah',
  };

  /// Detects standalone soft backing/support vocal ad-libs and wraps them in `(...)`
  /// so the synced lyrics renderer displays them smaller and softer beneath lead vocals.
  static String formatLineWithBackingDetection(
    String lineText, {
    double? lineStartSec,
    double? lineEndSec,
    List<int> vocalEnvelope = const [],
    double envelopeHopSec = 0.05,
  }) {
    final trimmed = lineText.trim();
    if (trimmed.isEmpty) return trimmed;
    if ((trimmed.startsWith('(') && trimmed.endsWith(')')) ||
        (trimmed.startsWith('[') && trimmed.endsWith(']'))) {
      return trimmed;
    }

    final words =
        trimmed.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return trimmed;

    final allAdlibs = words.length <= 3 &&
        words.every((w) => _adlibTokens.contains(normToken(w)));
    if (allAdlibs) {
      return '($trimmed)';
    }

    if (vocalEnvelope.isNotEmpty &&
        lineStartSec != null &&
        lineEndSec != null &&
        envelopeHopSec > 0.005 &&
        words.length <= 4) {
      final sBin = (lineStartSec / envelopeHopSec)
          .floor()
          .clamp(0, vocalEnvelope.length - 1);
      final eBin = (lineEndSec / envelopeHopSec)
          .ceil()
          .clamp(sBin + 1, vocalEnvelope.length);
      int peakEnv = 0;
      for (int b = sBin; b < eBin; b++) {
        if (vocalEnvelope[b] > peakEnv) peakEnv = vocalEnvelope[b];
      }
      // Quiet support-vocal echo / harmony whisper (peak energy < 32% of track p95)
      if (peakEnv > 0 && peakEnv < 32) {
        return '($trimmed)';
      }
    }
    return trimmed;
  }

  /// Splits repaired flat words into crisp musical lyric lines with instrumental gap markers
  /// and automatic backing/support vocal tagging.
  static AiFormattedLrcOutput formatLines(
    List<AiTimedWord> inputWords, {
    List<int> vocalEnvelope = const [],
    double envelopeHopSec = 0.05,
  }) {
    final words = repairWordTimings(inputWords);
    if (words.isEmpty) {
      return const AiFormattedLrcOutput(
        standardLrc: '',
        enhancedLrc: '',
        lineCount: 0,
        wordCount: 0,
      );
    }

    final stdLines = <String>[];
    final enhLines = <String>[];
    final bucket = <AiTimedWord>[];
    int validLineCount = 0;
    int validWordCount = 0;

    void flushBucket() {
      if (bucket.isEmpty) return;
      final rawLineText = bucket.map((w) => w.text).join(' ').trim();
      if (!isJunkLine(rawLineText)) {
        final decorated = formatLineWithBackingDetection(
          rawLineText,
          lineStartSec: bucket.first.start,
          lineEndSec: bucket.last.end,
          vocalEnvelope: vocalEnvelope,
          envelopeHopSec: envelopeHopSec,
        );
        final wrappedBacking = decorated.startsWith('(') &&
            decorated.endsWith(')') &&
            !rawLineText.startsWith('(');
        final tag = '[${fmtTime(bucket.first.start)}]';
        stdLines.add('$tag$decorated');
        final enhWords = <String>[];
        for (int i = 0; i < bucket.length; i++) {
          var tok = bucket[i].text;
          if (wrappedBacking) {
            if (i == 0) tok = '($tok';
            if (i == bucket.length - 1) tok = '$tok)';
          }
          enhWords.add(
            i == 0 ? tok : '<${fmtTime(bucket[i].start)}>$tok',
          );
        }
        enhLines.add('$tag${enhWords.join(' ')}');
        validLineCount++;
        validWordCount += bucket.length;
      }
      bucket.clear();
    }

    for (int i = 0; i < words.length; i++) {
      final w = words[i];
      if (bucket.isNotEmpty) {
        final prev = bucket.last;
        final gap = w.start - prev.end;
        final dur = w.start - bucket.first.start;
        final chars =
            bucket.fold<int>(0, (sum, item) => sum + item.text.length + 1);
        final prevScript = detectScript(prev.text);
        final curScript = detectScript(w.text);
        final endPunct = RegExp(r'[.?!]$').hasMatch(prev.text);
        final commaSplit = prev.text.endsWith(',') && bucket.length >= 4;
        final scriptSwitch =
            prevScript != curScript && bucket.length >= 2 && gap >= 0.22;

        if (gap >= 0.55 ||
            endPunct ||
            commaSplit ||
            scriptSwitch ||
            bucket.length >= 9 ||
            chars >= 42 ||
            dur >= 4.0) {
          flushBucket();
          if (gap >= 2.2 && stdLines.isNotEmpty) {
            final breakTag = '[${fmtTime(prev.end + 0.05)}]';
            stdLines.add(breakTag);
            enhLines.add(breakTag);
          }
        }
      }
      bucket.add(w);
    }
    flushBucket();

    return AiFormattedLrcOutput(
      standardLrc: stdLines.join('\n'),
      enhancedLrc: enhLines.join('\n'),
      lineCount: validLineCount,
      wordCount: validWordCount,
    );
  }

  /// Distributes [tokens] start timestamps across `[windowStart, windowEnd]` guided by active vocal
  /// bins in [vocalEnvelope] when available, falling back smoothly to token-weight interpolation.
  static List<double> _distributeWindowTimes({
    required double windowStart,
    required double windowEnd,
    required List<String> tokens,
    List<int> vocalEnvelope = const [],
    double envelopeHopSec = 0.05,
  }) {
    final count = tokens.length;
    if (count == 0) return const [];
    final safeStart = math.max(0.0, windowStart);
    final safeEnd = math.max(safeStart + 0.14 * count, windowEnd);
    final totalW = tokens.fold<double>(0.0, (s, t) => s + tokenWeight(t));

    if (vocalEnvelope.isNotEmpty && envelopeHopSec > 0.005) {
      final startBin = (safeStart / envelopeHopSec)
          .floor()
          .clamp(0, vocalEnvelope.length - 1);
      final endBin = (safeEnd / envelopeHopSec)
          .ceil()
          .clamp(startBin + 1, vocalEnvelope.length);
      final activeTimes = <double>[];
      final cumEnergy = <double>[];
      double running = 0.0;

      for (int b = startBin; b < endBin; b++) {
        final e = vocalEnvelope[b];
        if (e >= 16) {
          final w = math.sqrt(e.toDouble());
          activeTimes.add(b * envelopeHopSec);
          cumEnergy.add(running);
          running += w;
        }
      }

      if (activeTimes.length >= 3 && running > 0.0) {
        final out = <double>[];
        double accW = 0.0;
        for (int i = 0; i < count; i++) {
          final targetFrac = totalW > 0 ? accW / totalW : i / count;
          final targetEnergy = targetFrac * running;
          int idx = 0;
          while (idx + 1 < cumEnergy.length &&
              cumEnergy[idx + 1] <= targetEnergy) {
            idx++;
          }
          final t =
              math.max(safeStart, math.min(safeEnd - 0.04, activeTimes[idx]));
          out.add(t);
          accW += tokenWeight(tokens[i]);
        }
        return out;
      }
    }

    final span = safeEnd - safeStart;
    final out = <double>[];
    double acc = 0.0;
    for (int i = 0; i < count; i++) {
      out.add(safeStart + span * (totalW > 0 ? acc / totalW : i / count));
      acc += tokenWeight(tokens[i]);
    }
    return out;
  }

  /// Aligns user-provided or plain online multilingual lyrics directly against heard Whisper words
  /// using Hangul/multilingual fuzzy anchor matching + vocal-envelope guided interpolation.
  static AiFormattedLrcOutput alignReferenceLyricsToWords(
    String referenceLyrics,
    List<AiTimedWord> heardWordsRaw, {
    double totalDurationSec = 180.0,
    List<int> vocalEnvelope = const [],
    double envelopeHopSec = 0.05,
  }) {
    final heard = repairWordTimings(heardWordsRaw);
    final rawLines = referenceLyrics.replaceAll('\r\n', '\n').split('\n');

    final lrcTagStrip = RegExp(
        r'(\[\d{1,2}:\d{2}(?:\.\d{1,3})?\]|<\d{1,2}:\d{2}(?:[.:]\d{1,3})?>)');
    final metaLine = RegExp(r'^\[(id|ar|al|ti|length|by|offset|re|ve):.*\]$',
        caseSensitive: false);

    final refLines = <List<String>>[]; // empty inner list == blank break line
    final flatTargetNorms = <String>[];
    final flatLineMap = <({int lineIdx, int wordIdx, String raw})>[];

    for (final raw in rawLines) {
      final trimmed = raw.trim();
      if (metaLine.hasMatch(trimmed)) continue;
      final clean = trimmed
          .replaceAll(lrcTagStrip, '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (clean.isEmpty) {
        if (refLines.isNotEmpty && refLines.last.isNotEmpty) {
          refLines.add(const []);
        }
        continue;
      }
      final tokens = clean.split(' ').where((t) => t.isNotEmpty).toList();
      if (tokens.isEmpty) continue;
      final lineIdx = refLines.length;
      refLines.add(tokens);
      for (int wi = 0; wi < tokens.length; wi++) {
        flatTargetNorms.add(normToken(tokens[wi]));
        flatLineMap.add((lineIdx: lineIdx, wordIdx: wi, raw: tokens[wi]));
      }
    }

    if (flatLineMap.isEmpty) {
      return formatLines(heard);
    }

    if (heard.isEmpty) {
      final dur = math.max(10.0, totalDurationSec);
      final times = _distributeWindowTimes(
        windowStart: 0.2,
        windowEnd: dur - 0.3,
        tokens: flatLineMap.map((e) => e.raw).toList(),
        vocalEnvelope: vocalEnvelope,
        envelopeHopSec: envelopeHopSec,
      );
      final synthetic = <AiTimedWord>[];
      for (int i = 0; i < flatLineMap.length; i++) {
        final s = i < times.length ? times[i] : 0.2 + i * 0.25;
        synthetic.add(
            AiTimedWord(start: s, end: s + 0.30, text: flatLineMap[i].raw));
      }
      return _assembleAlignedOutput(
          refLines, flatLineMap, repairWordTimings(synthetic));
    }

    // Match reference tokens to heard Whisper words monotonically via fuzzy multilingual similarity
    final heardNorms = heard.map((h) => normToken(h.text)).toList();
    final int m = flatTargetNorms.length;
    final int n = heardNorms.length;

    final List<double?> matchedTimes = List<double?>.filled(m, null);
    final Set<int> usedHeardIndices = <int>{};
    int hCursor = 0;

    for (int ti = 0; ti < m; ti++) {
      final tNorm = flatTargetNorms[ti];
      if (tNorm.isEmpty) continue;

      final expectedPos = ((ti / math.max(1, m)) * n).round();
      final winStart = math.max(hCursor, expectedPos - 20);
      final winEnd = math.min(n - 1, math.max(hCursor + 26, expectedPos + 24));

      int bestH = -1;
      double bestScore = 0.0;

      for (int hi = winStart; hi <= winEnd; hi++) {
        final hNorm = heardNorms[hi];
        if (hNorm.isEmpty) continue;
        final score = tokenSimilarity(tNorm, hNorm);
        if (score <= 0) continue;

        final distPenalty = (hi - hCursor).abs() * 0.011;
        final net = score - distPenalty;
        if (net > bestScore) {
          bestScore = net;
          bestH = hi;
        }
      }

      if (bestH != -1 && bestScore >= 0.45) {
        matchedTimes[ti] = heard[bestH].start;
        usedHeardIndices.add(bestH);
        hCursor = bestH + 1;
      }
    }

    // Interpolate all unmatched reference tokens cleanly between known anchors
    final double globalStart = heard.first.start;
    final double globalEnd = math.max(
      heard.last.end,
      math.min(totalDurationSec, heard.last.start + 1.0),
    );

    final anchors = <int>[];
    for (int i = 0; i < m; i++) {
      if (matchedTimes[i] != null) anchors.add(i);
    }

    final resolved = List<double>.filled(m, globalStart);
    if (anchors.isEmpty) {
      final dist = _distributeWindowTimes(
        windowStart: globalStart,
        windowEnd: math.max(globalStart + 2.0, globalEnd),
        tokens: flatLineMap.map((e) => e.raw).toList(),
        vocalEnvelope: vocalEnvelope,
        envelopeHopSec: envelopeHopSec,
      );
      for (int i = 0; i < m; i++) {
        resolved[i] = dist[i];
      }
    } else {
      // Fill prefix before first anchor
      final firstA = anchors.first;
      if (firstA > 0) {
        final firstTime = matchedTimes[firstA]!;
        final double leadStart =
            math.max(0.02, math.min(globalStart, firstTime - firstA * 0.32));
        final preTokens =
            flatLineMap.sublist(0, firstA).map((e) => e.raw).toList();
        final dist = _distributeWindowTimes(
          windowStart: leadStart,
          windowEnd: math.max(leadStart + 0.2 * firstA, firstTime - 0.10),
          tokens: preTokens,
          vocalEnvelope: vocalEnvelope,
          envelopeHopSec: envelopeHopSec,
        );
        for (int i = 0; i < firstA; i++) {
          resolved[i] = dist[i];
        }
      }

      // Fill gaps between consecutive anchors
      for (int a = 0; a < anchors.length; a++) {
        final idxA = anchors[a];
        final timeA = matchedTimes[idxA]!;
        resolved[idxA] = timeA;
        if (a + 1 >= anchors.length) break;
        final idxB = anchors[a + 1];
        final timeB = matchedTimes[idxB]!;
        if (idxB - idxA <= 1) continue;

        final midTokens =
            flatLineMap.sublist(idxA + 1, idxB).map((e) => e.raw).toList();
        final span = math.max(0.16 * (idxB - idxA), timeB - timeA);
        final dist = _distributeWindowTimes(
          windowStart: timeA + math.min(0.18, span * 0.08),
          windowEnd: math.max(timeA + 0.16 * midTokens.length, timeB - 0.08),
          tokens: midTokens,
          vocalEnvelope: vocalEnvelope,
          envelopeHopSec: envelopeHopSec,
        );
        for (int k = 0; k < midTokens.length; k++) {
          resolved[idxA + 1 + k] = dist[k];
        }
      }

      // Fill suffix after last anchor
      final lastA = anchors.last;
      final lastTime = matchedTimes[lastA]!;
      if (lastA + 1 < m) {
        final remCount = m - 1 - lastA;
        final tailEnd = math.max(lastTime + remCount * 0.34, globalEnd);
        final postTokens =
            flatLineMap.sublist(lastA + 1).map((e) => e.raw).toList();
        final dist = _distributeWindowTimes(
          windowStart: lastTime + 0.16,
          windowEnd: tailEnd,
          tokens: postTokens,
          vocalEnvelope: vocalEnvelope,
          envelopeHopSec: envelopeHopSec,
        );
        for (int k = 0; k < postTokens.length; k++) {
          resolved[lastA + 1 + k] = dist[k];
        }
      }
    }

    // Enforce monotonic progression across aligned words
    final alignedWords = <AiTimedWord>[];
    for (int i = 0; i < m; i++) {
      double s = resolved[i];
      if (i > 0 && s <= alignedWords[i - 1].start + 0.02) {
        s = alignedWords[i - 1].start + 0.14;
      }
      alignedWords.add(
        AiTimedWord(start: s, end: s + 0.30, text: flatLineMap[i].raw),
      );
    }

    final unmatchedHeard = <AiTimedWord>[
      for (int hi = 0; hi < heard.length; hi++)
        if (!usedHeardIndices.contains(hi)) heard[hi],
    ];

    return _assembleAlignedOutput(
      refLines,
      flatLineMap,
      alignedWords,
      vocalEnvelope: vocalEnvelope,
      envelopeHopSec: envelopeHopSec,
      unmatchedHeard: unmatchedHeard,
    );
  }

  static final RegExp _lrcLineTimeRegex =
      RegExp(r'^\[(\d{1,2}):(\d{2}(?:\.\d{1,3})?)\](.*)$');
  static final RegExp _anyLrcTagStrip = RegExp(
      r'(\[\d{1,2}:\d{2}(?:\.\d{1,3})?\]|<\d{1,2}:\d{2}(?:[.:]\d{1,3})?>)');
  static final RegExp _lrcMetaLineRegex = RegExp(
      r'^\[(id|ar|al|ti|length|by|offset|re|ve):.*\]$',
      caseSensitive: false);

  static List<({double start, String text})> _parseSyncedLines(
      String syncedLrc) {
    final out = <({double start, String text})>[];
    for (final rawLine in syncedLrc.replaceAll('\r\n', '\n').split('\n')) {
      final trimmed = rawLine.trim();
      if (trimmed.isEmpty || _lrcMetaLineRegex.hasMatch(trimmed)) continue;
      final m = _lrcLineTimeRegex.firstMatch(trimmed);
      if (m == null) continue;
      final mins = int.tryParse(m.group(1) ?? '0') ?? 0;
      final secs = double.tryParse(m.group(2) ?? '0') ?? 0.0;
      final startSec = mins * 60.0 + secs;
      final text = (m.group(3) ?? '')
          .replaceAll(_anyLrcTagStrip, '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (text.isEmpty && (out.isEmpty || out.last.text.isEmpty)) continue;
      out.add((start: startSec, text: text));
    }
    return out;
  }

  /// Estimates consistent audio timing offset between reference [syncedLrc] lines and real
  /// audio Whisper anchor words (returns null if uncertain or difference is negligible).
  static double? estimateGlobalShiftSec(
    String syncedLrc,
    List<AiTimedWord> anchorWords,
  ) {
    if (anchorWords.isEmpty) return null;
    final lines =
        _parseSyncedLines(syncedLrc).where((l) => l.text.isNotEmpty).toList();
    if (lines.isEmpty) return null;

    final deltas = <double>[];
    for (final anchor in anchorWords) {
      final aNorm = normToken(anchor.text);
      if (aNorm.length < 3) continue;

      double? matchedDelta;
      double bestScore = 0.0;
      for (int li = 0; li < lines.length; li++) {
        final line = lines[li];
        if ((line.start - anchor.start).abs() > 10.0) continue;
        final nextStart =
            li + 1 < lines.length ? lines[li + 1].start : line.start + 3.5;
        final tokens = line.text.split(' ').where((t) => t.isNotEmpty).toList();
        final lineSpan = math.max(0.6, math.min(5.0, nextStart - line.start));
        for (int wi = 0; wi < tokens.length; wi++) {
          final sim = tokenSimilarity(aNorm, tokens[wi]);
          if (sim >= 0.78 && sim > bestScore) {
            bestScore = sim;
            final estWordTime =
                line.start + (lineSpan * wi) / math.max(1, tokens.length);
            matchedDelta = anchor.start - estWordTime;
          }
        }
      }
      if (matchedDelta != null && matchedDelta.abs() <= 8.0) {
        deltas.add(matchedDelta);
      }
    }

    if (deltas.length < 4) return null;
    deltas.sort();
    final median = deltas[deltas.length ~/ 2];
    final q1 = deltas[(deltas.length * 0.25).floor()];
    final q3 =
        deltas[(deltas.length * 0.75).floor().clamp(0, deltas.length - 1)];
    if ((q3 - q1) > 1.1) return null;
    if (median.abs() < 0.20) return null;
    return median;
  }

  /// Upgrades human-verified synced LRC into word-level `<mm:ss.xx>` Enhanced LRC using
  /// real audio [vocalEnvelope] and optional Whisper [anchorWords], keeping every multilingual line intact.
  static AiFormattedLrcOutput enhanceSyncedLrcToWordLevel(
    String syncedLrc, {
    List<AiTimedWord> anchorWords = const [],
    List<int> vocalEnvelope = const [],
    double envelopeHopSec = 0.05,
    double globalShiftSec = 0.0,
    double totalDurationSec = 180.0,
  }) {
    final parsed = _parseSyncedLines(syncedLrc);
    if (parsed.isEmpty) {
      return formatLines(anchorWords);
    }

    final repairedAnchors = repairWordTimings(anchorWords);
    final shifted = parsed
        .map((l) =>
            (start: math.max(0.02, l.start + globalShiftSec), text: l.text))
        .toList();

    final stdOut = <String>[];
    final enhOut = <String>[];
    int lineCount = 0;
    int wordCount = 0;
    double prevWordStart = -1.0;

    for (int li = 0; li < shifted.length; li++) {
      final line = shifted[li];
      if (line.text.isEmpty) {
        final tag = '[${fmtTime(math.max(prevWordStart + 0.08, line.start))}]';
        if (stdOut.isNotEmpty) {
          stdOut.add(tag);
          enhOut.add(tag);
        }
        continue;
      }

      final tokens = line.text.split(' ').where((t) => t.isNotEmpty).toList();
      if (tokens.isEmpty) continue;

      final double rawNextStart = (li + 1 < shifted.length)
          ? shifted[li + 1].start
          : math.max(line.start + tokens.length * 0.48 + 0.6, totalDurationSec);
      final double hardCapEnd =
          math.max(line.start + 0.22 * tokens.length, rawNextStart - 0.04);
      final double lineWindowEnd = math.min(
        hardCapEnd,
        math.max(line.start + 1.1, line.start + tokens.length * 0.52 + 0.6),
      );

      final estTimes = _distributeWindowTimes(
        windowStart: line.start,
        windowEnd: lineWindowEnd,
        tokens: tokens,
        vocalEnvelope: vocalEnvelope,
        envelopeHopSec: envelopeHopSec,
      );

      // Override individual tokens where clean Whisper anchors match inside the line window
      final lineWordTimes = List<double>.from(estTimes);
      if (repairedAnchors.isNotEmpty) {
        int aCursor = 0;
        for (int wi = 0; wi < tokens.length; wi++) {
          final tNorm = normToken(tokens[wi]);
          if (tNorm.isEmpty) continue;
          double bestSim = 0.0;
          int bestIdx = -1;
          for (int ai = aCursor; ai < repairedAnchors.length; ai++) {
            final aw = repairedAnchors[ai];
            if (aw.start < line.start - 0.40) continue;
            if (aw.start > hardCapEnd + 0.35) break;
            final sim = tokenSimilarity(tNorm, aw.text);
            if (sim >= 0.68 && sim > bestSim) {
              bestSim = sim;
              bestIdx = ai;
            }
          }
          if (bestIdx >= 0) {
            lineWordTimes[wi] = repairedAnchors[bestIdx]
                .start
                .clamp(math.max(0.02, line.start - 0.15), hardCapEnd);
            aCursor = bestIdx + 1;
          }
        }
      }

      // Enforce strict monotonicity across every line and word
      final lineStartTime = prevWordStart >= 0.0
          ? math.max(line.start, prevWordStart + 0.08)
          : line.start;
      final finalWordTimes = List<double>.filled(tokens.length, lineStartTime);
      for (int wi = 0; wi < tokens.length; wi++) {
        double t = wi == 0
            ? lineStartTime
            : math.max(lineWordTimes[wi], finalWordTimes[wi - 1] + 0.06);
        finalWordTimes[wi] = t;
      }
      prevWordStart = finalWordTimes.last;

      final lineTag = '[${fmtTime(finalWordTimes.first)}]';
      stdOut.add('$lineTag${tokens.join(' ')}');
      final enhSeq = <String>[];
      for (int wi = 0; wi < tokens.length; wi++) {
        enhSeq.add(
          wi == 0
              ? tokens[wi]
              : '<${fmtTime(finalWordTimes[wi])}>${tokens[wi]}',
        );
      }
      enhOut.add('$lineTag${enhSeq.join(' ')}');
      lineCount++;
      wordCount += tokens.length;
    }

    return AiFormattedLrcOutput(
      standardLrc: stdOut.join('\n'),
      enhancedLrc: enhOut.join('\n'),
      lineCount: lineCount,
      wordCount: wordCount,
    );
  }

  static AiFormattedLrcOutput _assembleAlignedOutput(
    List<List<String>> refLines,
    List<({int lineIdx, int wordIdx, String raw})> flatLineMap,
    List<AiTimedWord> alignedWords, {
    List<int> vocalEnvelope = const [],
    double envelopeHopSec = 0.05,
    List<AiTimedWord> unmatchedHeard = const [],
  }) {
    final wordsByLine = <int, List<AiTimedWord>>{};
    for (int i = 0; i < flatLineMap.length; i++) {
      wordsByLine
          .putIfAbsent(flatLineMap[i].lineIdx, () => [])
          .add(alignedWords[i]);
    }

    // Build chronological entries (reference lines + optional gap backing/harmony vocal ad-libs)
    final entries =
        <({double start, String stdLine, String enhLine, int words})>[];
    final refOccupiedSpans = <({double start, double end})>[];

    for (int li = 0; li < refLines.length; li++) {
      final tokens = refLines[li];
      if (tokens.isEmpty) {
        final prevWords = wordsByLine[li - 1];
        if (prevWords != null && prevWords.isNotEmpty) {
          final breakT = prevWords.last.end + 0.05;
          final breakTag = '[${fmtTime(breakT)}]';
          entries.add(
              (start: breakT, stdLine: breakTag, enhLine: breakTag, words: 0));
        }
        continue;
      }

      final lineWords = wordsByLine[li];
      if (lineWords == null || lineWords.isEmpty) continue;
      final lineStart = lineWords.first.start;
      final lineEnd = lineWords.last.end;
      refOccupiedSpans.add((start: lineStart, end: lineEnd));

      final rawText = lineWords.map((w) => w.text).join(' ');
      final taggedText = formatLineWithBackingDetection(
        rawText,
        lineStartSec: lineStart,
        lineEndSec: lineEnd,
        vocalEnvelope: vocalEnvelope,
        envelopeHopSec: envelopeHopSec,
      );
      final wrappedAsBacking = !rawText.startsWith('(') &&
          taggedText.startsWith('(') &&
          taggedText.endsWith(')');

      final tag = '[${fmtTime(lineStart)}]';
      final enhSeq = <String>[];
      for (int wi = 0; wi < lineWords.length; wi++) {
        String wt = lineWords[wi].text;
        if (wrappedAsBacking) {
          if (wi == 0) wt = '($wt';
          if (wi == lineWords.length - 1) wt = '$wt)';
        }
        enhSeq.add(wi == 0 ? wt : '<${fmtTime(lineWords[wi].start)}>$wt');
      }
      entries.add((
        start: lineStart,
        stdLine: '$tag$taggedText',
        enhLine: '$tag${enhSeq.join(' ')}',
        words: lineWords.length,
      ));
    }

    // Group unmatched Whisper words that fall cleanly in empty vocal gaps (>= 1.1s away
    // from lead reference lines) and insert them as smaller `(backing/harmony vocal)` lines!
    if (unmatchedHeard.isNotEmpty) {
      final gapGroups = <List<AiTimedWord>>[];
      for (final w in unmatchedHeard) {
        if (normToken(w.text).length < 2) continue;
        final nearRef = refOccupiedSpans.any(
          (sp) => w.start >= sp.start - 1.1 && w.start <= sp.end + 1.1,
        );
        if (nearRef) continue;
        if (gapGroups.isEmpty ||
            w.start - gapGroups.last.last.end > 0.85 ||
            gapGroups.last.length >= 6) {
          gapGroups.add([w]);
        } else {
          gapGroups.last.add(w);
        }
      }
      for (final grp in gapGroups) {
        if (grp.isEmpty) continue;
        final rawText = grp.map((w) => w.text).join(' ').trim();
        if (rawText.length < 2) continue;
        final display = rawText.startsWith('(') ? rawText : '($rawText)';
        final tag = '[${fmtTime(grp.first.start)}]';
        final enhSeq = <String>[];
        for (int wi = 0; wi < grp.length; wi++) {
          String wt = grp[wi].text;
          if (!rawText.startsWith('(')) {
            if (wi == 0) wt = '($wt';
            if (wi == grp.length - 1) wt = '$wt)';
          }
          enhSeq.add(wi == 0 ? wt : '<${fmtTime(grp[wi].start)}>$wt');
        }
        entries.add((
          start: grp.first.start,
          stdLine: '$tag$display',
          enhLine: '$tag${enhSeq.join(' ')}',
          words: grp.length,
        ));
      }
      entries.sort((a, b) => a.start.compareTo(b.start));
    }

    final stdOut = <String>[];
    final enhOut = <String>[];
    int lineCount = 0;
    int wordCount = 0;
    for (final e in entries) {
      stdOut.add(e.stdLine);
      enhOut.add(e.enhLine);
      if (e.words > 0) {
        lineCount++;
        wordCount += e.words;
      }
    }

    return AiFormattedLrcOutput(
      standardLrc: stdOut.join('\n'),
      enhancedLrc: enhOut.join('\n'),
      lineCount: lineCount,
      wordCount: wordCount,
    );
  }

  /// Auto DJ Remix / Chopped-Track Line-by-Line Lyric Snapping:
  /// Keeps 100% of the real timestamps from [heardWords] (so repeated choruses, cut verses,
  /// tempo changes, and mashups stay locked to the DJ audio), while snapping each heard line's
  /// spelling & multilingual script (Hangul/Japanese/Malay/English) to the closest matching
  /// official line in [officialLyrics].
  static AiFormattedLrcOutput snapLinesToOfficialDictionary(
    List<AiTimedWord> heardWords,
    String officialLyrics, {
    List<int> vocalEnvelope = const [],
    double envelopeHopSec = 0.05,
  }) {
    final base = formatLines(
      heardWords,
      vocalEnvelope: vocalEnvelope,
      envelopeHopSec: envelopeHopSec,
    );
    if (base.lineCount == 0 || officialLyrics.trim().isEmpty) return base;

    final dictLines = <({String raw, List<String> norms})>[];
    final seenDict = <String>{};
    for (final raw in officialLyrics.replaceAll('\r\n', '\n').split('\n')) {
      final t = raw.trim();
      if (t.isEmpty || _lrcMetaLineRegex.hasMatch(t)) continue;
      final clean = t
          .replaceAll(_anyLrcTagStrip, '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (clean.length < 2) continue;
      final key = clean.toLowerCase();
      if (!seenDict.add(key)) continue;
      final norms =
          clean.split(' ').map(normToken).where((n) => n.isNotEmpty).toList();
      if (norms.isNotEmpty) {
        dictLines.add((raw: clean, norms: norms));
      }
    }
    if (dictLines.isEmpty) return base;

    final parsedBase = _parseSyncedLines(base.standardLrc);
    if (parsedBase.isEmpty) return base;

    final stdOut = <String>[];
    final enhOut = <String>[];
    int lineCount = 0;
    int wordCount = 0;

    for (int li = 0; li < parsedBase.length; li++) {
      final line = parsedBase[li];
      if (line.text.isEmpty) {
        final tag = '[${fmtTime(line.start)}]';
        if (stdOut.isNotEmpty) {
          stdOut.add(tag);
          enhOut.add(tag);
        }
        continue;
      }

      final isBackingWrapped =
          line.text.startsWith('(') && line.text.endsWith(')');
      final innerText = isBackingWrapped
          ? line.text.substring(1, line.text.length - 1).trim()
          : line.text;
      final heardNorms = innerText
          .split(' ')
          .map(normToken)
          .where((n) => n.isNotEmpty)
          .toList();

      String chosenText = line.text;
      if (heardNorms.isNotEmpty) {
        String? bestDict;
        double bestScore = 0.0;
        int bestMatches = 0;

        for (final cand in dictLines) {
          // Skip wildly different length lines
          if ((cand.norms.length - heardNorms.length).abs() >
              math.max(3, (heardNorms.length * 0.75).ceil())) {
            continue;
          }
          int matched = 0;
          double simSum = 0.0;
          for (final h in heardNorms) {
            double localBest = 0.0;
            for (final c in cand.norms) {
              final s = tokenSimilarity(h, c);
              if (s > localBest) localBest = s;
            }
            if (localBest >= 0.72) {
              matched++;
              simSum += localBest;
            }
          }
          if (matched == 0) continue;
          final precision = simSum / heardNorms.length;
          final recall = simSum / cand.norms.length;
          final f1 = (precision + recall) > 0
              ? (2.0 * precision * recall) / (precision + recall)
              : 0.0;
          if (f1 > bestScore) {
            bestScore = f1;
            bestMatches = matched;
            bestDict = cand.raw;
          }
        }

        final passes = bestDict != null &&
            ((bestMatches >= 2 && bestScore >= 0.52) ||
                (heardNorms.length <= 2 && bestScore >= 0.75));
        if (passes) {
          chosenText = isBackingWrapped && !bestDict.startsWith('(')
              ? '($bestDict)'
              : bestDict;
        }
      }

      final tokens = chosenText.split(' ').where((t) => t.isNotEmpty).toList();
      if (tokens.isEmpty) continue;

      final nextStart = (li + 1 < parsedBase.length)
          ? parsedBase[li + 1].start
          : line.start + math.max(1.2, tokens.length * 0.42);
      final winEnd = math.min(
        math.max(line.start + 0.14 * tokens.length, nextStart - 0.14),
        line.start + math.max(1.0, tokens.length * 0.46 + 0.4),
      );
      final times = _distributeWindowTimes(
        windowStart: line.start,
        windowEnd: winEnd,
        tokens: tokens,
        vocalEnvelope: vocalEnvelope,
        envelopeHopSec: envelopeHopSec,
      );

      final lineTag = '[${fmtTime(line.start)}]';
      stdOut.add('$lineTag${tokens.join(' ')}');
      final enhSeq = <String>[];
      for (int wi = 0; wi < tokens.length; wi++) {
        final wt = wi < times.length ? times[wi] : line.start + wi * 0.15;
        enhSeq.add(wi == 0 ? tokens[wi] : '<${fmtTime(wt)}>${tokens[wi]}');
      }
      enhOut.add('$lineTag${enhSeq.join(' ')}');
      lineCount++;
      wordCount += tokens.length;
    }

    return AiFormattedLrcOutput(
      standardLrc: stdOut.join('\n'),
      enhancedLrc: enhOut.join('\n'),
      lineCount: lineCount,
      wordCount: wordCount,
    );
  }
}

extension on String {
  bool includes(String needle) => contains(needle);
}

/// Generates word-synced Enhanced LRC lyrics via CloudeX Cloudflare Workers AI Whisper,
/// enhanced on Android with 14-second native Vocal Isolation EQ chunks, zero language locking
/// so 3+ mixed languages transcribe natively per chunk, raw-mono chunk retry fallback,
/// and optional reference-lyrics forced alignment.
class AiEnhancedLrcService {
  static final AiEnhancedLrcService instance = AiEnhancedLrcService._();
  AiEnhancedLrcService._();

  static const int _maxDirectUploadBytes = 18 * 1024 * 1024;
  static const int _maxSourceDownloadBytes = 180 * 1024 * 1024;
  static const MethodChannel _audioChannel =
      MethodChannel('com.bytex.cloudex/audio_player');

  List<AiTimedWord> _extractWordsFromWorker(
    Map<String, dynamic> decoded, {
    double defaultOffset = 0.0,
  }) {
    final flatRaw = decoded['words'];
    if (flatRaw is List && flatRaw.isNotEmpty) {
      final words = <AiTimedWord>[];
      for (final w in flatRaw) {
        if (w is! Map) continue;
        final t = (w['text'] ?? w['word'] ?? '').toString().trim();
        if (t.isEmpty) continue;
        final s = (w['start'] as num?)?.toDouble() ?? defaultOffset;
        final e = (w['end'] as num?)?.toDouble() ?? (s + 0.30);
        words.add(AiTimedWord(
            start: math.max(0.0, s), end: math.max(s + 0.08, e), text: t));
      }
      if (words.isNotEmpty) return AiLrcFormatter.repairWordTimings(words);
    }

    final rawLines = decoded['lines'];
    final collected = <AiTimedWord>[];
    if (rawLines is List) {
      for (final item in rawLines) {
        if (item is! Map) continue;
        if (item['isBreak'] == true) continue;
        final text = (item['text'] ?? '').toString().trim();
        if (text.isEmpty) continue;
        final start = (item['start'] as num?)?.toDouble() ?? defaultOffset;
        final end = (item['end'] as num?)?.toDouble() ?? (start + 2.2);
        final rawWords = item['words'];
        if (rawWords is List && rawWords.isNotEmpty) {
          for (final w in rawWords) {
            if (w is! Map) continue;
            final wt = (w['text'] ?? w['word'] ?? '').toString().trim();
            if (wt.isEmpty) continue;
            final ws = (w['start'] as num?)?.toDouble() ?? start;
            final we = (w['end'] as num?)?.toDouble() ?? (ws + 0.30);
            collected.add(AiTimedWord(
                start: math.max(0.0, ws),
                end: math.max(ws + 0.08, we),
                text: wt));
          }
        } else {
          final tokens =
              text.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
          final span = math.max(0.4, end - start);
          for (int i = 0; i < tokens.length; i++) {
            final ws = start + (span * i) / math.max(1, tokens.length);
            final we = start + (span * (i + 1)) / math.max(1, tokens.length);
            collected.add(AiTimedWord(start: ws, end: we, text: tokens[i]));
          }
        }
      }
    }
    return AiLrcFormatter.repairWordTimings(collected);
  }

  Future<Map<String, dynamic>> _postChunkToWorker({
    required Uri baseUri,
    required Map<String, String> baseHeaders,
    required Uint8List audioBytes,
    String? language,
    String? prompt,
    double offsetSec = 0,
  }) async {
    final q = Map<String, String>.from(baseUri.queryParameters);
    if (language != null &&
        language.trim().isNotEmpty &&
        language != 'auto' &&
        language != 'multi') {
      q['language'] = language.trim();
    } else {
      q.remove('language');
    }
    if (prompt != null && prompt.trim().isNotEmpty) {
      final cleanPrompt = prompt.trim();
      q['prompt'] = cleanPrompt.length > 320
          ? cleanPrompt.substring(0, 320)
          : cleanPrompt;
    } else {
      q.remove('prompt');
    }
    if (offsetSec > 0.01) {
      q['offsetSec'] = offsetSec.toStringAsFixed(3);
    } else {
      q.remove('offsetSec');
    }

    final uri = baseUri.replace(queryParameters: q.isEmpty ? null : q);
    final headers = Map<String, String>.from(baseHeaders)
      ..['Content-Type'] = 'application/octet-stream';

    final res = await http
        .post(uri, headers: headers, body: audioBytes)
        .timeout(const Duration(seconds: 120));
    final decoded = jsonDecode(res.body);
    if (res.statusCode != 200 || decoded is! Map || decoded['ok'] != true) {
      final errMsg = (decoded is Map ? decoded['error']?.toString() : null) ??
          'Server error (${res.statusCode})';
      throw Exception(errMsg);
    }
    return Map<String, dynamic>.from(decoded);
  }

  int _countValidWords(List<AiTimedWord> words) {
    int count = 0;
    for (final w in words) {
      if (AiLrcFormatter.normToken(w.text).isNotEmpty &&
          !AiLrcFormatter.isJunkLine(w.text)) {
        count++;
      }
    }
    return count;
  }

  Future<LrclibCandidate?> _fetchLrclibBestMatch({
    required String title,
    String? artist,
    String? album,
    double? durationSec,
  }) async {
    if (title.trim().isEmpty) return null;
    const headers = {
      'User-Agent': 'CloudeX/1.0.5 (https://cloudex.bytex.work)',
      'Accept': 'application/json',
    };

    try {
      if (artist != null && artist.trim().isNotEmpty) {
        final getParams = <String, String>{
          'track_name': title.trim(),
          'artist_name': artist.trim(),
          if (album != null && album.trim().isNotEmpty)
            'album_name': album.trim(),
          if (durationSec != null && durationSec > 10.0)
            'duration': durationSec.round().toString(),
        };
        final uri = Uri.https('lrclib.net', '/api/get', getParams);
        final res = await http
            .get(uri, headers: headers)
            .timeout(const Duration(seconds: 7));
        if (res.statusCode == 200) {
          final parsed = jsonDecode(res.body);
          if (parsed is Map<String, dynamic>) {
            final exact = LrclibLyricsHelper.selectBestLrclibCandidate(
              [parsed],
              title: title,
              artist: artist,
              durationSec: durationSec,
            );
            if (exact != null && exact.hasSyncedLyrics) return exact;
          }
        }
      }

      final queries = <String>[
        if (artist != null && artist.trim().isNotEmpty)
          '${artist.trim()} ${title.trim()}',
        title.trim(),
      ];
      for (final q in queries) {
        final searchUri = Uri.https('lrclib.net', '/api/search', {'q': q});
        final res = await http
            .get(searchUri, headers: headers)
            .timeout(const Duration(seconds: 8));
        if (res.statusCode != 200) continue;
        final decoded = jsonDecode(res.body);
        if (decoded is! List) continue;
        final maps = decoded
            .whereType<Map>()
            .map((m) => Map<String, dynamic>.from(m))
            .toList();
        final match = LrclibLyricsHelper.selectBestLrclibCandidate(
          maps,
          title: title,
          artist: artist,
          durationSec: durationSec,
        );
        if (match != null) return match;
      }
    } catch (e) {
      debugPrint('LRCLIB lookup skipped/failed: $e');
    }
    return null;
  }

  static final RegExp _creditLineRegex = RegExp(
    r'^(?:\[\d{1,2}:\d{2}(?:\.\d{1,3})?\]\s*)?(?:作词|作曲|编曲|制作人|混音|母带|录音|出品|发行|和声|吉他|贝斯|鼓|键盘|词|曲|op|sp|composed\s*by|lyrics?\s*by|lyricist|producer|arranger|mixed\s*by|mastered\s*by)\s*[:：]',
    caseSensitive: false,
  );

  static String _cleanFetchedLrcCredits(String raw) {
    final lines = raw.replaceAll('\r\n', '\n').split('\n');
    final kept = <String>[];
    for (final line in lines) {
      final t = line.trim();
      if (t.isEmpty) continue;
      if (_creditLineRegex.hasMatch(t)) continue;
      kept.add(t);
    }
    return kept.join('\n');
  }

  /// Backup Source 2: NetEase Cloud Music (strong coverage for latest K-Pop, J-Pop,
  /// C-Pop, Malaysian, Indonesian, Thai, and global releases with synced LRC).
  Future<LrclibCandidate?> _fetchNetEaseCandidate({
    required String title,
    String? artist,
    double? durationSec,
  }) async {
    final query = [
      if (artist != null && artist.trim().isNotEmpty) artist.trim(),
      title.trim(),
    ].join(' ').trim();
    if (query.isEmpty) return null;

    const headers = {
      'Referer': 'https://music.163.com',
      'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)',
      'Accept': 'application/json',
    };
    try {
      final searchUri = Uri.https('music.163.com', '/api/cloudsearch/pc', {
        's': query,
        'type': '1',
        'limit': '4',
      });
      final searchRes = await http
          .get(searchUri, headers: headers)
          .timeout(const Duration(seconds: 7));
      if (searchRes.statusCode != 200) return null;
      final searchJson = jsonDecode(searchRes.body);
      final songs = (searchJson is Map && searchJson['result'] is Map)
          ? searchJson['result']['songs'] as List?
          : null;
      if (songs == null || songs.isEmpty) return null;

      for (final rawSong in songs.whereType<Map>()) {
        final songId = rawSong['id'];
        if (songId == null) continue;
        final songName = (rawSong['name'] ?? '').toString().trim();
        final arList = rawSong['ar'] as List?;
        final artistName =
            (arList != null && arList.isNotEmpty && arList.first is Map)
                ? (arList.first['name'] ?? '').toString().trim()
                : (artist ?? '');
        final dtMs = (rawSong['dt'] as num?)?.toDouble() ?? 0.0;
        final songDur = dtMs > 0 ? dtMs / 1000.0 : 0.0;
        if (durationSec != null &&
            durationSec > 15.0 &&
            songDur > 15.0 &&
            (songDur - durationSec).abs() > 26.0) {
          continue;
        }

        final lyricUri = Uri.https('music.163.com', '/api/song/lyric', {
          'id': songId.toString(),
          'lv': '1',
          'tv': '-1',
        });
        final lyricRes = await http
            .get(lyricUri, headers: headers)
            .timeout(const Duration(seconds: 7));
        if (lyricRes.statusCode != 200) continue;
        final lyricJson = jsonDecode(lyricRes.body);
        final rawLrc = (lyricJson is Map && lyricJson['lrc'] is Map)
            ? (lyricJson['lrc']['lyric'] ?? '').toString()
            : '';
        final cleaned = _cleanFetchedLrcCredits(rawLrc);
        if (cleaned.length < 40) continue;
        final hasTimestamps = RegExp(r'\[\d{1,2}:\d{2}').hasMatch(cleaned);
        return LrclibCandidate(
          id: (songId as num).toInt(),
          trackName: songName.isNotEmpty ? songName : title,
          artistName: artistName,
          albumName: '',
          durationSec: songDur,
          syncedLyrics: hasTimestamps ? cleaned : '',
          plainLyrics: cleaned,
        );
      }
    } catch (e) {
      debugPrint('NetEase lyrics lookup skipped: $e');
    }
    return null;
  }

  /// Backup Source 3: KuGou synced LRC catalog (strong J-Pop, Anime, C-Pop, K-Pop & global).
  Future<LrclibCandidate?> _fetchKugouCandidate({
    required String title,
    String? artist,
    double? durationSec,
  }) async {
    final query = [
      if (artist != null && artist.trim().isNotEmpty) artist.trim(),
      title.trim(),
    ].join(' ').trim();
    if (query.isEmpty) return null;

    try {
      final params = <String, String>{
        'ver': '1',
        'man': 'yes',
        'client': 'mobi',
        'keyword': query,
        if (durationSec != null && durationSec > 10.0)
          'duration': (durationSec * 1000).round().toString(),
      };
      final searchUri = Uri.https('krcs.kugou.com', '/search', params);
      final searchRes =
          await http.get(searchUri).timeout(const Duration(seconds: 7));
      if (searchRes.statusCode != 200) return null;
      final decoded = jsonDecode(searchRes.body);
      final candidates =
          (decoded is Map ? decoded['candidates'] : null) as List?;
      if (candidates == null || candidates.isEmpty) return null;

      for (final raw in candidates.whereType<Map>().take(2)) {
        final id = (raw['id'] ?? '').toString();
        final accessKey = (raw['accesskey'] ?? '').toString();
        if (id.isEmpty || accessKey.isEmpty) continue;

        final dlUri = Uri.https('krcs.kugou.com', '/download', {
          'ver': '1',
          'client': 'pc',
          'id': id,
          'accesskey': accessKey,
          'fmt': 'lrc',
          'charset': 'utf8',
        });
        final dlRes = await http.get(dlUri).timeout(const Duration(seconds: 7));
        if (dlRes.statusCode != 200) continue;
        final dlJson = jsonDecode(dlRes.body);
        final b64 =
            (dlJson is Map ? dlJson['content'] : null)?.toString() ?? '';
        if (b64.isEmpty) continue;
        final decodedText =
            utf8.decode(base64Decode(b64), allowMalformed: true);
        final cleaned = _cleanFetchedLrcCredits(decodedText);
        if (cleaned.length < 40) continue;
        final hasTimestamps = RegExp(r'\[\d{1,2}:\d{2}').hasMatch(cleaned);
        return LrclibCandidate(
          id: int.tryParse(id) ?? 0,
          trackName: (raw['song'] ?? title).toString(),
          artistName: (raw['singer'] ?? artist ?? '').toString(),
          albumName: '',
          durationSec: ((raw['duration'] as num?)?.toDouble() ?? 0.0) / 1000.0,
          syncedLyrics: hasTimestamps ? cleaned : '',
          plainLyrics: cleaned,
        );
      }
    } catch (e) {
      debugPrint('KuGou lyrics lookup skipped: $e');
    }
    return null;
  }

  /// Backup Source 4: Lyrics.ovh plain lyrics (Western & global fallback for forced alignment).
  Future<LrclibCandidate?> _fetchLyricsOvhCandidate({
    required String title,
    String? artist,
  }) async {
    if (artist == null || artist.trim().isEmpty || title.trim().isEmpty) {
      return null;
    }
    try {
      final uri = Uri.https(
        'api.lyrics.ovh',
        '/v1/${Uri.encodeComponent(artist.trim())}/${Uri.encodeComponent(title.trim())}',
      );
      final res = await http.get(uri).timeout(const Duration(seconds: 7));
      if (res.statusCode != 200) return null;
      final decoded = jsonDecode(res.body);
      final plain =
          (decoded is Map ? decoded['lyrics'] : null)?.toString().trim() ?? '';
      if (plain.length < 40) return null;
      return LrclibCandidate(
        id: 0,
        trackName: title,
        artistName: artist,
        albumName: '',
        durationSec: 0.0,
        syncedLyrics: '',
        plainLyrics: plain,
      );
    } catch (e) {
      debugPrint('Lyrics.ovh lookup skipped: $e');
    }
    return null;
  }

  /// 4-Source Multi-Country Verified Lyrics Cascade:
  /// LRCLIB -> NetEase Cloud Music -> KuGou -> Lyrics.ovh.
  /// Every candidate MUST pass [verifyLyricsMatchAudio] when [heardWords] are available.
  Future<LrclibCandidate?> _fetchMultiSourceVerifiedMatch({
    required String title,
    String? artist,
    String? album,
    double? durationSec,
    List<AiTimedWord> heardWords = const [],
  }) async {
    final providers = <Future<LrclibCandidate?> Function()>[
      () => _fetchLrclibBestMatch(
            title: title,
            artist: artist,
            album: album,
            durationSec: durationSec,
          ),
      () => _fetchNetEaseCandidate(
            title: title,
            artist: artist,
            durationSec: durationSec,
          ),
      () => _fetchKugouCandidate(
            title: title,
            artist: artist,
            durationSec: durationSec,
          ),
      () => _fetchLyricsOvhCandidate(
            title: title,
            artist: artist,
          ),
    ];

    for (final fetch in providers) {
      final cand = await fetch();
      if (cand == null) continue;
      if (heardWords.length >= 4) {
        final candText =
            cand.hasSyncedLyrics ? cand.syncedLyrics : cand.plainLyrics;
        if (!verifyLyricsMatchAudio(candText, heardWords)) {
          debugPrint(
            'Rejected mismatched candidate "${cand.trackName}" by "${cand.artistName}" (audio verification failed).',
          );
          continue;
        }
      }
      return cand;
    }
    return null;
  }

  /// Finds published lyrics using the existing metadata-verified provider
  /// cascade. This does not invent lyrics or send a track to an AI model.
  Future<SongLyrics?> lookupLyricsForTrack({
    required String fileId,
    required String title,
    String? artist,
    String? album,
    double? durationSec,
  }) async {
    final candidate = await _fetchMultiSourceVerifiedMatch(
      title: title,
      artist: artist,
      album: album,
      durationSec: durationSec,
    );
    if (candidate == null) return null;
    final raw = candidate.hasSyncedLyrics
        ? candidate.syncedLyrics
        : candidate.plainLyrics;
    final content = _cleanFetchedLrcCredits(raw);
    if (content.trim().isEmpty) return null;
    final lyrics = SongLyrics.parse(content, fileId: fileId);
    return lyrics.hasLyrics ? lyrics : null;
  }

  /// Recognizes an untitled song or a song inside a long mashup/medley by querying
  /// Deezer's free public search with heard Whisper lyric phrases, then fetching
  /// official multilingual synced lyrics from LRCLIB and verifying lyric overlap.
  Future<LrclibCandidate?> _recognizeSongFromHeardWords(
    List<AiTimedWord> heardWords, {
    double? targetDurationSec,
  }) async {
    final cleanTokens = heardWords
        .map((w) => w.text.trim())
        .where((t) => AiLrcFormatter.normToken(t).length >= 2)
        .toList();
    if (cleanTokens.length < 4) return null;

    // Pick up to 2 distinct 7-word lyric phrases to maximize song recognition hit rate
    final probes = <String>[];
    probes.add(cleanTokens.take(7).join(' '));
    if (cleanTokens.length >= 14) {
      probes.add(cleanTokens.skip(6).take(7).join(' '));
    }

    for (final phrase in probes) {
      if (phrase.length < 12) continue;
      try {
        final uri = Uri.https('api.deezer.com', '/search', {
          'q': phrase,
          'limit': '4',
        });
        final res = await http.get(uri, headers: const {
          'Accept': 'application/json'
        }).timeout(const Duration(seconds: 7));
        if (res.statusCode != 200) continue;
        final decoded = jsonDecode(res.body);
        final items = (decoded is Map ? decoded['data'] : null) as List?;
        if (items == null || items.isEmpty) continue;

        for (final item in items.whereType<Map>()) {
          final title = (item['title'] ?? '').toString().trim();
          final artistObj = item['artist'];
          final artist = artistObj is Map
              ? (artistObj['name'] ?? '').toString().trim()
              : '';
          final dur = (item['duration'] as num?)?.toDouble();
          if (title.isEmpty) continue;

          final candidate = await _fetchMultiSourceVerifiedMatch(
            title: title,
            artist: artist.isNotEmpty ? artist : null,
            durationSec: targetDurationSec ?? dur,
            heardWords: heardWords,
          );
          if (candidate != null) {
            return candidate;
          }
        }
      } catch (e) {
        debugPrint('Deezer song recognition skipped: $e');
      }
    }
    return null;
  }

  static const Set<String> _commonStopWords = {
    'the',
    'and',
    'you',
    'your',
    'that',
    'this',
    'with',
    'for',
    'from',
    'are',
    'was',
    'were',
    'have',
    'has',
    'had',
    'not',
    'but',
    'all',
    'can',
    'will',
    'just',
    'now',
    'out',
    'one',
    'two',
    'yeah',
    'yea',
    'ooh',
    'oh',
    'hey',
    'whoa',
    'baby',
    'love',
    'like',
    'know',
    'want',
    'wanna',
    'gonna',
    'dont',
    'cant',
    'wont',
    'its',
    'im',
    'youre',
    'got',
    'get',
    'let',
    'dan',
    'yang',
    'aku',
    'kau',
    'kamu',
    'kita',
    'dia',
    'ini',
    'itu',
    'tak',
    'tidak',
    'ada',
    'untuk',
    'dalam',
    'pada',
    'dari',
    'bila',
  };

  /// Strictly verifies that [candidateLyrics] genuinely belong to the same song
  /// as [heardWords] from the actual audio, ignoring common stop-words so a
  /// different song sharing a title or generic words is NEVER accepted.
  @visibleForTesting
  static bool verifyLyricsMatchAudio(
    String candidateLyrics,
    List<AiTimedWord> heardWords,
  ) {
    final cleanedRef = candidateLyrics
        .replaceAll(RegExp(r'\[\d{1,2}:\d{2}(?:\.\d{1,3})?\]'), ' ')
        .replaceAll(RegExp(r'<\d{1,2}:\d{2}(?:[.:]\d{1,3})?>'), ' ');
    final refTokenList = cleanedRef
        .split(RegExp(r'\s+'))
        .map(AiLrcFormatter.normToken)
        .where((t) => t.length >= 2)
        .toList();
    if (refTokenList.length < 4) return false;

    final refSet = refTokenList.toSet();
    final refBigrams = <String>{};
    for (int i = 0; i + 1 < refTokenList.length; i++) {
      refBigrams.add('${refTokenList[i]} ${refTokenList[i + 1]}');
    }

    final heardNorms = heardWords
        .map((w) => AiLrcFormatter.normToken(w.text))
        .where((t) => t.length >= 2)
        .take(36)
        .toList();
    if (heardNorms.length < 3) return false;

    int distinctiveChecked = 0;
    int distinctiveHits = 0;
    final matchedDistinctive = <String>{};
    for (final tok in heardNorms) {
      final isCjkOrHangul =
          RegExp(r'[\u3040-\u30ff\u3400-\u9fff\uac00-\ud7af]').hasMatch(tok);
      if (!isCjkOrHangul &&
          (tok.length < 3 || _commonStopWords.contains(tok))) {
        continue;
      }
      distinctiveChecked++;
      final exact = refSet.contains(tok);
      final fuzzy = !exact &&
          tok.length >= 4 &&
          refSet.any((r) =>
              r.length >= 4 && AiLrcFormatter.tokenSimilarity(tok, r) >= 0.85);
      if (exact || fuzzy) {
        distinctiveHits++;
        matchedDistinctive.add(tok);
      }
    }

    int bigramHits = 0;
    for (int i = 0; i + 1 < heardNorms.length; i++) {
      final a = heardNorms[i];
      final b = heardNorms[i + 1];
      if (_commonStopWords.contains(a) && _commonStopWords.contains(b))
        continue;
      if (refBigrams.contains('$a $b')) {
        bigramHits++;
      }
    }

    if (distinctiveChecked == 0) return false;
    final ratio = distinctiveHits / distinctiveChecked;

    // Require strong phrase evidence OR high distinctive vocabulary overlap
    if (bigramHits >= 2 && matchedDistinctive.length >= 2) return true;
    if (bigramHits >= 1 && matchedDistinctive.length >= 3 && ratio >= 0.30) {
      return true;
    }
    return matchedDistinctive.length >= 4 && ratio >= 0.42;
  }

  Future<File?> _streamDownloadToTemp(
    String url,
    Map<String, String> headers,
    String ext,
  ) async {
    final client = http.Client();
    IOSink? sink;
    File? outFile;
    try {
      final req = http.Request('GET', Uri.parse(url))..headers.addAll(headers);
      final streamed =
          await client.send(req).timeout(const Duration(seconds: 90));
      if (streamed.statusCode != 200) return null;
      if (streamed.contentLength != null &&
          streamed.contentLength! > _maxSourceDownloadBytes) {
        throw Exception(
            'Fail audio melebihi had 180 MB untuk AI Enhanced LRC.');
      }
      final tmp = await getTemporaryDirectory();
      outFile = File(
        '${tmp.path}/ai_lrc_dl_${DateTime.now().millisecondsSinceEpoch}.$ext',
      );
      final activeSink = outFile.openWrite();
      sink = activeSink;
      int received = 0;
      await for (final chunk in streamed.stream) {
        received += chunk.length;
        if (received > _maxSourceDownloadBytes) {
          await activeSink.close();
          sink = null;
          if (await outFile.exists()) await outFile.delete();
          throw Exception(
              'Fail audio melebihi had 180 MB untuk AI Enhanced LRC.');
        }
        activeSink.add(chunk);
      }
      await activeSink.flush();
      await activeSink.close();
      sink = null;
      return outFile;
    } catch (e) {
      try {
        await sink?.close();
      } catch (_) {}
      rethrow;
    } finally {
      client.close();
    }
  }

  /// Linearly resamples a 16-bit mono PCM WAV by [speedFactor] so pitched/tempo-shifted
  /// vocals (Nightcore/Sped-Up -> 0.80, Slowed+Reverb -> 1.22) return to natural human
  /// speech formants for Whisper transcription.
  @visibleForTesting
  static Uint8List? resamplePcm16Wav(Uint8List wavBytes, double speedFactor) {
    if (wavBytes.length <= 44 || speedFactor <= 0.4 || speedFactor >= 2.2) {
      return null;
    }
    // Verify RIFF/WAVE header
    if (wavBytes[0] != 0x52 ||
        wavBytes[1] != 0x49 ||
        wavBytes[2] != 0x46 ||
        wavBytes[3] != 0x46) {
      return null;
    }
    final inData = ByteData.sublistView(wavBytes);
    final channels = inData.getUint16(22, Endian.little);
    final sampleRate = inData.getUint32(24, Endian.little);
    final bitsPerSample = inData.getUint16(34, Endian.little);
    if (channels != 1 || bitsPerSample != 16 || sampleRate < 8000) return null;

    final inSampleCount = (wavBytes.length - 44) ~/ 2;
    if (inSampleCount < 160) return null;

    // speedFactor < 1.0 => slower output (more samples, lower pitch)
    // speedFactor > 1.0 => faster output (fewer samples, higher pitch)
    final outSampleCount =
        (inSampleCount / speedFactor).round().clamp(160, 16000 * 45);
    final outDataBytes = outSampleCount * 2;
    final out = Uint8List(44 + outDataBytes);
    // Copy original 44-byte WAV header, then patch chunk sizes
    out.setRange(0, 44, wavBytes, 0);
    final outHeader = ByteData.sublistView(out);
    outHeader.setUint32(4, 36 + outDataBytes, Endian.little);
    outHeader.setUint32(40, outDataBytes, Endian.little);

    for (int i = 0; i < outSampleCount; i++) {
      final srcPos = i * speedFactor;
      final idx0 = srcPos.floor().clamp(0, inSampleCount - 1);
      final idx1 = math.min(idx0 + 1, inSampleCount - 1);
      final frac = srcPos - idx0;
      final s0 = inData.getInt16(44 + idx0 * 2, Endian.little);
      final s1 = inData.getInt16(44 + idx1 * 2, Endian.little);
      final sample = (s0 + (s1 - s0) * frac).round().clamp(-32768, 32767);
      outHeader.setInt16(44 + i * 2, sample, Endian.little);
    }
    return out;
  }

  Future<AiEnhancedLrcResult> generateAndSave({
    required CloudFile file,
    File? localAudioFile,
    String? languageHint,
    String? promptHint,
    String? hfToken,
    bool useVocalEq = true,
    bool useOnlineLookup = true,
    bool alignReferenceLyrics = false,
    void Function(String status, double progress)? onProgress,
  }) async {
    File? createdTempSource;
    String? nativeSessionDir;

    try {
      onProgress?.call('Menghubung pelayan AI...', 0.04);
      final gw = BackendGatewayService.instance;
      await gw.ensureInitialized();
      final base = gw.cloudflareWorkerUrl.replaceAll(RegExp(r'/+$'), '');
      final baseUri = Uri.parse('$base/api/music/enhanced-lrc');

      final baseHeaders = <String, String>{};
      final idToken = gw.firebaseIdToken;
      if (idToken != null && idToken.isNotEmpty) {
        baseHeaders['Authorization'] = 'Bearer $idToken';
      }
      final cid = AccountService.instance.account.cloudexId;
      if (cid.isNotEmpty) {
        baseHeaders['X-CloudeX-Id'] = cid;
      }

      String? profileTitle;
      String? profileArtist;
      String? profileAlbum;
      try {
        final prof = await SongProfileService().getProfile(
          file.id,
          fallbackFile: file,
        );
        profileTitle = prof.title;
        profileArtist = prof.artist;
        profileAlbum = prof.album;
      } catch (_) {}

      // Resolve audio source file
      File? resolvedLocalFile;
      if (localAudioFile != null && !kIsWeb && await localAudioFile.exists()) {
        resolvedLocalFile = localAudioFile;
      } else if (!kIsWeb &&
          file.path.isNotEmpty &&
          File(file.path).existsSync()) {
        resolvedLocalFile = File(file.path);
      } else if (!kIsWeb && file.isBtxmPackage) {
        onProgress?.call('Membuka pakej .btxm...', 0.08);
        final unpacked = await BtxmPackageService.instance.ensureUnpacked(
          file,
          token: hfToken,
        );
        if (unpacked?.audioPath != null &&
            File(unpacked!.audioPath!).existsSync()) {
          resolvedLocalFile = File(unpacked.audioPath!);
        } else if (unpacked?.audioBytes != null &&
            unpacked!.audioBytes!.isNotEmpty) {
          final tmp = await getTemporaryDirectory();
          final ext = unpacked.audioExt.isNotEmpty ? unpacked.audioExt : 'mp3';
          createdTempSource = File(
              '${tmp.path}/ai_lrc_src_${DateTime.now().millisecondsSinceEpoch}.$ext');
          await createdTempSource.writeAsBytes(unpacked.audioBytes!,
              flush: true);
          resolvedLocalFile = createdTempSource;
        }
      } else if (!kIsWeb && file.downloadUrl.startsWith('http')) {
        onProgress?.call(
            'Memuat turun audio (penstriman selamat RAM)...', 0.10);
        final dlHeaders = <String, String>{};
        if (hfToken != null && hfToken.trim().isNotEmpty) {
          dlHeaders['Authorization'] = 'Bearer ${hfToken.trim()}';
        }
        final ext =
            file.extension.isNotEmpty ? file.extension.toLowerCase() : 'mp3';
        createdTempSource = await _streamDownloadToTemp(
          file.downloadUrl,
          dlHeaders,
          ext,
        );
        if (createdTempSource != null && await createdTempSource.exists()) {
          resolvedLocalFile = createdTempSource;
        }
      }

      final fixedLang = (languageHint != null &&
              languageHint.trim().isNotEmpty &&
              languageHint != 'auto' &&
              languageHint != 'multi')
          ? languageHint.trim()
          : null;
      final detectedLangs = <String>{};

      final cleanUserRef = (alignReferenceLyrics &&
              promptHint != null &&
              promptHint.trim().isNotEmpty)
          ? promptHint.trim()
          : null;

      // Native 24s streaming chunked pipeline + 20 Hz vocal activity envelope (Android & iPhone)
      if (!kIsWeb &&
          (Platform.isAndroid || Platform.isIOS) &&
          resolvedLocalFile != null) {
        try {
          onProgress?.call(
              'Menganalisis bentuk gelombang & vokal audio...', 0.15);
          final pre = await _audioChannel.invokeMapMethod<String, dynamic>(
            'preprocessAudioForAiLyrics',
            {
              'inputPath': resolvedLocalFile.path,
              'chunkDurationSec': 24.0,
              'overlapSec': 4.0,
              'vocalIsolation': true,
            },
          );

          if (pre != null && pre['chunks'] is List) {
            nativeSessionDir = pre['sessionDir']?.toString();
            final totalDuration =
                (pre['durationSec'] as num?)?.toDouble() ?? 180.0;
            final envHopSec =
                (pre['envelopeHopSec'] as num?)?.toDouble() ?? 0.05;
            final vocalEnv = (pre['vocalEnvelope'] is List)
                ? (pre['vocalEnvelope'] as List)
                    .map((e) => (e as num).toInt().clamp(0, 100))
                    .toList()
                : const <int>[];
            final rawChunks = (pre['chunks'] as List)
                .whereType<Map>()
                .map((m) => Map<String, dynamic>.from(m))
                .toList();

            var activeChunks = rawChunks
                .where((c) =>
                    ((c['vocalRms'] as num?)?.toDouble() ?? 0) >= 0.0020 ||
                    ((c['rawRms'] as num?)?.toDouble() ?? 0) >= 0.0025)
                .toList();
            if (activeChunks.isEmpty) activeChunks = rawChunks;

            String? activeRefLyrics = cleanUserRef;
            String? djDictionaryLyrics;

            // Smart Multilingual LRCLIB Match + Automatic Song Recognition (Untitled & Multi-Song Mixes)
            final parsedQuery = LrclibLyricsHelper.parseTrackQuery(
              filename: file.filename,
              profileTitle: profileTitle,
              profileArtist: profileArtist,
              profileAlbum: profileAlbum,
            );
            final bool isMultiSongMix = LrclibLyricsHelper.isLikelyMultiSongMix(
              parsedQuery.title,
              totalDuration,
            );
            final bool isUntitled =
                LrclibLyricsHelper.isGenericOrUntitled(parsedQuery.title);

            if (activeRefLyrics == null && useOnlineLookup && !isMultiSongMix) {
              // ALWAYS probe 1-2 vocal chunks from the real audio first so every
              // online lyrics source (LRCLIB, NetEase, KuGou, Lyrics.ovh) is strictly
              // verified against what is actually singing (never wrong song!).
              final List<AiTimedWord> probedAnchorWords = [];
              if (activeChunks.isNotEmpty) {
                onProgress?.call(
                    'Mendengar audio untuk mengesahkan lagu sebenar...', 0.22);
                for (final probeChunk in activeChunks.take(2)) {
                  try {
                    final pStart =
                        (probeChunk['startSec'] as num?)?.toDouble() ?? 0.0;
                    final pPath = (probeChunk['eqPath'] ??
                            probeChunk['path'] ??
                            probeChunk['rawPath'])
                        .toString();
                    if (pPath.isEmpty || !File(pPath).existsSync()) continue;
                    final pRes = await _postChunkToWorker(
                      baseUri: baseUri,
                      baseHeaders: baseHeaders,
                      audioBytes: await File(pPath).readAsBytes(),
                      language: fixedLang,
                      prompt: null,
                      offsetSec: pStart,
                    );
                    probedAnchorWords.addAll(
                      _extractWordsFromWorker(pRes, defaultOffset: pStart),
                    );
                    if (_countValidWords(probedAnchorWords) >= 10) break;
                  } catch (_) {}
                }
              }

              onProgress?.call(
                  'Mencari lirik rasmi (LRCLIB, NetEase, KuGou)...', 0.34);
              LrclibCandidate? onlineMatch;
              if (!isUntitled) {
                onlineMatch = await _fetchMultiSourceVerifiedMatch(
                  title: parsedQuery.title,
                  artist: parsedQuery.artist,
                  album: parsedQuery.album,
                  durationSec: totalDuration,
                  heardWords: probedAnchorWords,
                );
              }

              // Fallback: auto-recognize untitled, renamed, or mismatched track via Deezer -> 4-source verified cascade
              if (onlineMatch == null && probedAnchorWords.length >= 4) {
                onProgress?.call(
                    'Mengecam lagu sebenar daripada audio secara automatik...',
                    0.42);
                onlineMatch = await _recognizeSongFromHeardWords(
                  probedAnchorWords,
                  targetDurationSec: totalDuration,
                );
              }

              // NEVER trust human-made synced LRC timers blindly (they often drift or mismatch
              // intro/MV/edit lengths). Always use verified official lyrics as the TEXT reference
              // and let CloudeX re-sync every line, word, and backing vocal against the REAL audio!
              if (onlineMatch != null) {
                final refText = onlineMatch.hasSyncedLyrics
                    ? onlineMatch.syncedLyrics
                    : onlineMatch.plainLyrics;
                if (refText.trim().isNotEmpty) {
                  final estimatedShift = onlineMatch.hasSyncedLyrics
                      ? AiLrcFormatter.estimateGlobalShiftSec(
                          onlineMatch.syncedLyrics,
                          probedAnchorWords,
                        )
                      : null;
                  final isDjOrTempoMismatch = onlineMatch.hasSyncedLyrics &&
                      probedAnchorWords.length >= 6 &&
                      estimatedShift == null;
                  if (isDjOrTempoMismatch) {
                    djDictionaryLyrics = refText;
                  } else {
                    activeRefLyrics = refText;
                  }
                }
              }
            }

            if (activeChunks.isNotEmpty) {
              final chunkWordLists = <List<AiTimedWord>>[];
              int completed = 0;
              final totalChunks = activeChunks.length;

              for (final ch in activeChunks) {
                final startSec = (ch['startSec'] as num?)?.toDouble() ?? 0.0;
                final vocalRms = (ch['vocalRms'] as num?)?.toDouble() ?? 0.0;
                final rawRms = (ch['rawRms'] as num?)?.toDouble() ?? vocalRms;
                final pct = 0.28 + 0.64 * (completed / totalChunks);
                onProgress?.call(
                  'Mentranskripsi segmen ${completed + 1}/$totalChunks...',
                  pct.clamp(0.28, 0.94),
                );

                final cleanPath =
                    (ch['eqPath'] ?? ch['path'] ?? ch['rawPath']).toString();
                final eqPath = ch['eqPath']?.toString() ?? '';
                final primaryPath = (useVocalEq &&
                        eqPath.isNotEmpty &&
                        File(eqPath).existsSync())
                    ? eqPath
                    : cleanPath;
                final altPath =
                    (useVocalEq && eqPath.isNotEmpty) ? cleanPath : eqPath;

                // Never poison multilingual auto chunks with rollingTail from another language!
                final refSlice = activeRefLyrics != null
                    ? _slicePromptHint(activeRefLyrics, startSec, totalDuration)
                    : null;

                final primaryBytes = await File(primaryPath).readAsBytes();
                var chRes = await _postChunkToWorker(
                  baseUri: baseUri,
                  baseHeaders: baseHeaders,
                  audioBytes: primaryBytes,
                  language: fixedLang,
                  prompt: refSlice,
                  offsetSec: startSec,
                );
                var words =
                    _extractWordsFromWorker(chRes, defaultOffset: startSec);

                // Automatic alternate-track retry whenever primary misses or gives sparse words
                if (_countValidWords(words) < 4 &&
                    math.max(vocalRms, rawRms) >= 0.005 &&
                    altPath.isNotEmpty &&
                    altPath != primaryPath &&
                    File(altPath).existsSync()) {
                  try {
                    final altBytes = await File(altPath).readAsBytes();
                    final altRes = await _postChunkToWorker(
                      baseUri: baseUri,
                      baseHeaders: baseHeaders,
                      audioBytes: altBytes,
                      language: fixedLang,
                      prompt: refSlice,
                      offsetSec: startSec,
                    );
                    final altWords = _extractWordsFromWorker(altRes,
                        defaultOffset: startSec);
                    if (_countValidWords(altWords) > _countValidWords(words)) {
                      chRes = altRes;
                      words = altWords;
                    }
                  } catch (_) {}
                }

                // 100% Automatic Tempo/Pitch Normalization Retry for Nightcore/Sped-Up (0.80x)
                // and Slowed+Reverb (1.22x) when vocal energy is strong but Whisper still missed
                if (_countValidWords(words) < 4 &&
                    math.max(vocalRms, rawRms) >= 0.008) {
                  for (final factor in const [0.80, 1.22]) {
                    try {
                      final resampled = resamplePcm16Wav(primaryBytes, factor);
                      if (resampled == null) continue;
                      final speedRes = await _postChunkToWorker(
                        baseUri: baseUri,
                        baseHeaders: baseHeaders,
                        audioBytes: resampled,
                        language: fixedLang,
                        prompt: refSlice,
                        offsetSec: 0.0,
                      );
                      final rawSpeedWords =
                          _extractWordsFromWorker(speedRes, defaultOffset: 0.0);
                      final mappedWords = rawSpeedWords
                          .map((w) => AiTimedWord(
                                start: startSec + w.start * factor,
                                end: startSec + w.end * factor,
                                text: w.text,
                              ))
                          .toList();
                      if (_countValidWords(mappedWords) >
                          _countValidWords(words)) {
                        chRes = speedRes;
                        words = mappedWords;
                        if (_countValidWords(words) >= 5) break;
                      }
                    } catch (_) {}
                  }
                }

                completed += 1;
                final det = (chRes['language'] ?? '').toString().trim();
                if (det.isNotEmpty && det != 'auto') {
                  detectedLangs.add(det);
                }
                if (words.isNotEmpty) {
                  chunkWordLists.add(words);
                }
              }

              final stitchedWords =
                  AiLrcFormatter.stitchChunkWordLists(chunkWordLists);
              if (stitchedWords.isEmpty && activeRefLyrics == null) {
                return const AiEnhancedLrcResult(
                  success: false,
                  error: 'No vocals or lyrics could be detected in this audio.',
                );
              }

              onProgress?.call('Menyusun baris & pemasaan perkataan...', 0.96);
              AiFormattedLrcOutput formatted;
              if (activeRefLyrics != null) {
                formatted = AiLrcFormatter.alignReferenceLyricsToWords(
                  activeRefLyrics,
                  stitchedWords,
                  totalDurationSec: totalDuration,
                  vocalEnvelope: vocalEnv,
                  envelopeHopSec: envHopSec,
                );
              } else if (djDictionaryLyrics != null &&
                  stitchedWords.isNotEmpty) {
                formatted = AiLrcFormatter.snapLinesToOfficialDictionary(
                  stitchedWords,
                  djDictionaryLyrics,
                  vocalEnvelope: vocalEnv,
                  envelopeHopSec: envHopSec,
                );
              } else if (isMultiSongMix &&
                  useOnlineLookup &&
                  stitchedWords.length >= 16) {
                // Multi-song medley/mix: scan in tight 75s windows so song switches are caught
                // accurately, clip any verified song strictly to its [cursor, segEnd] window,
                // and NEVER bleed Song A's lyrics into Song B!
                final stdParts = <String>[];
                final enhParts = <String>[];
                int totalLines = 0;
                int totalWords = 0;
                const double segWindowSec = 75.0;
                double cursor = 0.0;
                while (cursor < totalDuration) {
                  final segEnd = math.min(totalDuration, cursor + segWindowSec);
                  final segWords = stitchedWords
                      .where((w) => w.start >= cursor && w.start < segEnd)
                      .toList();
                  if (segWords.isEmpty) {
                    cursor = segEnd;
                    continue;
                  }
                  LrclibCandidate? segMatch;
                  if (_countValidWords(segWords) >= 8) {
                    segMatch = await _recognizeSongFromHeardWords(segWords);
                  }
                  AiFormattedLrcOutput? segOut;
                  if (segMatch != null && segMatch.hasSyncedLyrics) {
                    final shift = AiLrcFormatter.estimateGlobalShiftSec(
                      segMatch.syncedLyrics,
                      segWords,
                    );
                    if (shift != null) {
                      final clippedLines = <String>[];
                      for (final rawLine in segMatch.syncedLyrics.split('\n')) {
                        final m =
                            RegExp(r'^\[(\d{1,2}):(\d{2}(?:\.\d{1,3})?)\](.*)$')
                                .firstMatch(rawLine.trim());
                        if (m == null) continue;
                        final mins = int.tryParse(m.group(1) ?? '0') ?? 0;
                        final secs = double.tryParse(m.group(2) ?? '0') ?? 0.0;
                        final shiftedT = mins * 60.0 + secs + shift;
                        if (shiftedT >= cursor - 1.0 && shiftedT < segEnd) {
                          clippedLines.add(
                            '[${AiLrcFormatter.fmtTime(math.max(0.02, shiftedT))}]${m.group(3) ?? ''}',
                          );
                        }
                      }
                      if (clippedLines.length >= 2) {
                        segOut = AiLrcFormatter.enhanceSyncedLrcToWordLevel(
                          clippedLines.join('\n'),
                          anchorWords: segWords,
                          vocalEnvelope: vocalEnv,
                          envelopeHopSec: envHopSec,
                          globalShiftSec: 0.0,
                          totalDurationSec: segEnd,
                        );
                      }
                    } else {
                      // Song recognized in DJ medley, but chopped/looped/tempo-shifted ->
                      // automatically snap heard lines to official lyrics at 100% real DJ times!
                      segOut = AiLrcFormatter.snapLinesToOfficialDictionary(
                        segWords,
                        segMatch.syncedLyrics,
                        vocalEnvelope: vocalEnv,
                        envelopeHopSec: envHopSec,
                      );
                    }
                  } else if (segMatch != null && segMatch.hasPlainLyrics) {
                    segOut = AiLrcFormatter.snapLinesToOfficialDictionary(
                      segWords,
                      segMatch.plainLyrics,
                      vocalEnvelope: vocalEnv,
                      envelopeHopSec: envHopSec,
                    );
                  }
                  segOut ??= AiLrcFormatter.formatLines(
                    segWords,
                    vocalEnvelope: vocalEnv,
                    envelopeHopSec: envHopSec,
                  );
                  if (segOut.lineCount > 0) {
                    stdParts.add(segOut.standardLrc);
                    enhParts.add(segOut.enhancedLrc);
                    totalLines += segOut.lineCount;
                    totalWords += segOut.wordCount;
                  }
                  cursor = segEnd;
                }
                formatted = totalLines > 0
                    ? AiFormattedLrcOutput(
                        standardLrc: stdParts.join('\n'),
                        enhancedLrc: enhParts.join('\n'),
                        lineCount: totalLines,
                        wordCount: totalWords,
                      )
                    : AiLrcFormatter.formatLines(
                        stitchedWords,
                        vocalEnvelope: vocalEnv,
                        envelopeHopSec: envHopSec,
                      );
              } else {
                formatted = AiLrcFormatter.formatLines(
                  stitchedWords,
                  vocalEnvelope: vocalEnv,
                  envelopeHopSec: envHopSec,
                );
              }

              final langSummary = fixedLang ??
                  (detectedLangs.length > 1
                      ? detectedLangs.take(4).join('+')
                      : (detectedLangs.isNotEmpty
                          ? detectedLangs.first
                          : 'auto'));

              return await _persistLrc(
                file: file,
                standardLrc: formatted.standardLrc,
                enhancedLrc: formatted.enhancedLrc,
                lineCount: formatted.lineCount,
                wordCount: formatted.wordCount,
                language: langSummary,
              );
            }
          }
        } catch (nativeErr) {
          debugPrint(
              'Native AI chunking fallback to direct upload: $nativeErr');
        }
      }

      // Online LRCLIB synced-lyrics fallback on Web/Desktop before raw Whisper upload
      String? directRefLyrics = cleanUserRef;
      if (directRefLyrics == null && useOnlineLookup) {
        onProgress?.call('Mencari rujukan lirik berbilang bahasa...', 0.25);
        final q = LrclibLyricsHelper.parseTrackQuery(
          filename: file.filename,
          profileTitle: profileTitle,
          profileArtist: profileArtist,
          profileAlbum: profileAlbum,
        );
        final onlineMatch = await _fetchLrclibBestMatch(
          title: q.title,
          artist: q.artist,
          album: q.album,
        );
        if (onlineMatch != null && onlineMatch.hasSyncedLyrics) {
          final enhanced = AiLrcFormatter.enhanceSyncedLrcToWordLevel(
            onlineMatch.syncedLyrics,
          );
          if (enhanced.lineCount > 0) {
            return await _persistLrc(
              file: file,
              standardLrc: enhanced.standardLrc,
              enhancedLrc: enhanced.enhancedLrc,
              lineCount: enhanced.lineCount,
              wordCount: enhanced.wordCount,
              language: fixedLang ?? 'multi+sync',
            );
          }
        } else if (onlineMatch != null && onlineMatch.hasPlainLyrics) {
          directRefLyrics = onlineMatch.plainLyrics;
        }
      }

      // Direct upload fallback (Web or small files)
      onProgress?.call('Memproses audio terus melalui AI Whisper...', 0.45);
      Uint8List? directBytes;
      if (resolvedLocalFile != null && await resolvedLocalFile.exists()) {
        final len = await resolvedLocalFile.length();
        if (len <= _maxDirectUploadBytes) {
          directBytes = await resolvedLocalFile.readAsBytes();
        }
      }

      Map<String, dynamic> decoded;
      if (directBytes != null && directBytes.isNotEmpty) {
        decoded = await _postChunkToWorker(
          baseUri: baseUri,
          baseHeaders: baseHeaders,
          audioBytes: directBytes,
          language: fixedLang,
          prompt: directRefLyrics,
        );
      } else if (file.downloadUrl.startsWith('http')) {
        final jsonHeaders = Map<String, String>.from(baseHeaders)
          ..['Content-Type'] = 'application/json';
        final res = await http
            .post(
              baseUri,
              headers: jsonHeaders,
              body: jsonEncode({
                'audioUrl': file.downloadUrl,
                if (fixedLang != null) 'language': fixedLang,
                if (directRefLyrics != null && directRefLyrics.isNotEmpty)
                  'prompt': directRefLyrics,
              }),
            )
            .timeout(const Duration(seconds: 120));
        final parsed = jsonDecode(res.body);
        if (res.statusCode != 200 || parsed is! Map || parsed['ok'] != true) {
          final errMsg = (parsed is Map ? parsed['error']?.toString() : null) ??
              'Server error (${res.statusCode})';
          return AiEnhancedLrcResult(success: false, error: errMsg);
        }
        decoded = Map<String, dynamic>.from(parsed);
      } else {
        return const AiEnhancedLrcResult(
          success: false,
          error: 'Sumber audio lagu tidak ditemui.',
        );
      }

      final directWords = _extractWordsFromWorker(decoded);
      if (directRefLyrics != null && directRefLyrics.trim().isNotEmpty) {
        final aligned = AiLrcFormatter.alignReferenceLyricsToWords(
          directRefLyrics,
          directWords,
        );
        return await _persistLrc(
          file: file,
          standardLrc: aligned.standardLrc,
          enhancedLrc: aligned.enhancedLrc,
          lineCount: aligned.lineCount,
          wordCount: aligned.wordCount,
          language: decoded['language']?.toString() ?? fixedLang ?? 'auto',
        );
      }

      final standardLrc = (decoded['standardLrc'] ?? '').toString().trim();
      final enhancedLrc = (decoded['enhancedLrc'] ?? '').toString().trim();
      if (standardLrc.isEmpty && enhancedLrc.isEmpty) {
        return const AiEnhancedLrcResult(
          success: false,
          error: 'No lyrics could be detected in this audio.',
        );
      }

      return await _persistLrc(
        file: file,
        standardLrc: standardLrc.isNotEmpty ? standardLrc : enhancedLrc,
        enhancedLrc: enhancedLrc.isNotEmpty ? enhancedLrc : standardLrc,
        lineCount: (decoded['lineCount'] as num?)?.toInt() ?? 0,
        wordCount: (decoded['wordCount'] as num?)?.toInt() ?? 0,
        language: decoded['language']?.toString() ?? fixedLang ?? 'auto',
      );
    } catch (e) {
      debugPrint('AiEnhancedLrcService error: $e');
      return AiEnhancedLrcResult(success: false, error: e.toString());
    } finally {
      if (nativeSessionDir != null) {
        try {
          await _audioChannel.invokeMethod('cleanupAiLyricsChunks', {
            'sessionDir': nativeSessionDir,
          });
        } catch (_) {}
      }
      if (createdTempSource != null) {
        try {
          if (await createdTempSource.exists()) {
            await createdTempSource.delete();
          }
        } catch (_) {}
      }
    }
  }

  String? _slicePromptHint(
    String? promptHint,
    double chunkStartSec,
    double totalDurationSec,
  ) {
    if (promptHint == null) return null;
    final clean = promptHint
        .replaceAll(RegExp(r'\[\d+:\d+(?:\.\d+)?\]'), '')
        .replaceAll(RegExp(r'<\d+:\d+(?:\.\d+)?>'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (clean.isEmpty) return null;
    if (clean.length <= 280) return clean;
    final frac =
        (chunkStartSec / math.max(1.0, totalDurationSec)).clamp(0.0, 1.0);
    final center = (frac * clean.length).round();
    final int start =
        (center - 110).clamp(0, math.max(0, clean.length - 280)).toInt();
    final int end = math.min(clean.length, start + 280);
    return clean.substring(start, end);
  }

  Future<AiEnhancedLrcResult> _persistLrc({
    required CloudFile file,
    required String standardLrc,
    required String enhancedLrc,
    required int lineCount,
    required int wordCount,
    required String language,
  }) async {
    final lyricsService = LyricsService();
    await lyricsService.saveStandardLrc(
      file: file,
      standardLrcText: standardLrc,
    );
    final saved = await lyricsService.saveEnhancedLrc(
      file: file,
      enhancedLrcContent: enhancedLrc,
    );
    await BytexAudioPlaybackService.instance.refreshLyrics();
    return AiEnhancedLrcResult(
      success: true,
      standardLrc: standardLrc,
      enhancedLrc: enhancedLrc,
      savedLyrics: saved,
      lineCount: lineCount > 0 ? lineCount : saved.lines.length,
      wordCount: wordCount,
      language: language,
    );
  }
}
