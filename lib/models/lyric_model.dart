/// Represents an individual timestamped word within a lyric line
class LyricWord {
  final String text;
  final Duration timestamp;
  final Duration? endTimestamp;
  final int wordIndex;
  final bool isRecorded;

  const LyricWord({
    required this.text,
    required this.timestamp,
    this.endTimestamp,
    this.wordIndex = 0,
    this.isRecorded = true,
  });

  LyricWord copyWith({
    String? text,
    Duration? timestamp,
    Duration? endTimestamp,
    int? wordIndex,
    bool? isRecorded,
  }) =>
      LyricWord(
        text: text ?? this.text,
        timestamp: timestamp ?? this.timestamp,
        endTimestamp: endTimestamp ?? this.endTimestamp,
        wordIndex: wordIndex ?? this.wordIndex,
        isRecorded: isRecorded ?? this.isRecorded,
      );

  String get formattedTimestamp {
    final minutes =
        timestamp.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds =
        timestamp.inSeconds.remainder(60).toString().padLeft(2, '0');
    final hundredths =
        ((timestamp.inMilliseconds % 1000) ~/ 10).toString().padLeft(2, '0');
    return '$minutes:$seconds.$hundredths';
  }

  Map<String, dynamic> toJson() => {
        'text': text,
        'ms': timestamp.inMilliseconds,
        if (endTimestamp != null) 'endMs': endTimestamp!.inMilliseconds,
        'idx': wordIndex,
        'rec': isRecorded,
      };

  factory LyricWord.fromJson(Map<String, dynamic> json) => LyricWord(
        text: json['text'] as String? ?? '',
        timestamp: Duration(milliseconds: json['ms'] as int? ?? 0),
        endTimestamp: json['endMs'] != null
            ? Duration(milliseconds: json['endMs'] as int)
            : null,
        wordIndex: json['idx'] as int? ?? 0,
        isRecorded: json['rec'] as bool? ?? true,
      );
}

/// Timing segment parsed from Enhanced LRC tags <mm:ss.xx>Word
class EnhancedTimingSegment {
  final Duration timestamp;
  final Duration? endTimestamp;
  final String text;

  const EnhancedTimingSegment({
    required this.timestamp,
    this.endTimestamp,
    required this.text,
  });
}

/// Represents a single timestamped lyric line
/// Standard LRC is the authoritative source for visible text, line timestamps, and structure.
class LyricLine {
  final Duration timestamp;
  final String text; // Authoritative visible text from Standard LRC
  final String rawLine;
  final List<LyricWord>
      words; // Optional word-level timing mapped from Enhanced LRC

  const LyricLine({
    required this.timestamp,
    required this.text,
    this.rawLine = '',
    this.words = const [],
  });

  /// True ONLY if this line has genuine, recorded word-level timestamps from Enhanced LRC
  bool get hasWordTimestamps =>
      words.isNotEmpty && words.any((w) => w.isRecorded);

  LyricLine copyWith({
    Duration? timestamp,
    String? text,
    String? rawLine,
    List<LyricWord>? words,
  }) =>
      LyricLine(
        timestamp: timestamp ?? this.timestamp,
        text: text ?? this.text,
        rawLine: rawLine ?? this.rawLine,
        words: words ?? this.words,
      );

  /// Find active word index for a given playback position.
  /// Returns the word currently being sung (or -1 if between words or before/after).
  int getActiveWordIndex(Duration position) {
    if (!hasWordTimestamps) return -1;
    if (position < words.first.timestamp) return -1;

    for (int i = 0; i < words.length; i++) {
      final w = words[i];
      if (!w.isRecorded) continue;

      if (position >= w.timestamp) {
        if (w.endTimestamp != null) {
          if (position <= w.endTimestamp!) {
            return i;
          }
        } else {
          final nextIdx = words.indexWhere((nw) => nw.isRecorded, i + 1);
          if (nextIdx != -1) {
            if (position < words[nextIdx].timestamp) {
              return i;
            }
          } else {
            // Last word on this line: active for up to 3 seconds
            if (position <= w.timestamp + const Duration(milliseconds: 3000)) {
              return i;
            }
          }
        }
      }
    }
    return -1;
  }

  String get formattedTimestamp {
    final minutes =
        timestamp.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds =
        timestamp.inSeconds.remainder(60).toString().padLeft(2, '0');
    final hundredths =
        ((timestamp.inMilliseconds % 1000) ~/ 10).toString().padLeft(2, '0');
    return '$minutes:$seconds.$hundredths';
  }

  Map<String, dynamic> toJson() => {
        'ms': timestamp.inMilliseconds,
        'text': text,
        'raw': rawLine,
        'words': words.map((w) => w.toJson()).toList(),
      };

  factory LyricLine.fromJson(Map<String, dynamic> json) => LyricLine(
        timestamp: Duration(milliseconds: json['ms'] as int? ?? 0),
        text: json['text'] as String? ?? '',
        rawLine: json['raw'] as String? ?? '',
        words: (json['words'] as List<dynamic>?)
                ?.map((e) => LyricWord.fromJson(e as Map<String, dynamic>))
                .toList() ??
            [],
      );
}

/// Complete lyrics data for a song.
///
/// ARCHITECTURE: LRC-First
/// - Standard LRC is the primary and authoritative source: controls visible text, spelling,
///   punctuation, line-level timestamps, line selection, and vertical scrolling.
/// - Enhanced LRC is an optional word-level animation layer that attaches to the Standard LRC lines.
/// - Missing Enhanced LRC never breaks playback or displays errors; smooth line-level highlight is used.
class SongLyrics {
  final String fileId;
  final String rawContent; // Maintained for backward compatibility
  final String standardLrc; // Authoritative Standard LRC content
  final String? enhancedLrc; // Optional Enhanced LRC timing layer
  final bool isSynced;
  final List<LyricLine> lines;
  final DateTime updatedAt;

  SongLyrics({
    required this.fileId,
    required this.rawContent,
    String? standardLrc,
    this.enhancedLrc,
    required this.isSynced,
    required this.lines,
    DateTime? updatedAt,
  })  : standardLrc = standardLrc ??
            (rawContent.isNotEmpty
                ? rawContent
                : serializeLinesToStandardLrc(lines)),
        updatedAt = updatedAt ?? DateTime.now();

  bool get hasLyrics =>
      lines.isNotEmpty ||
      standardLrc.trim().isNotEmpty ||
      rawContent.trim().isNotEmpty;
  bool get isSynchronized => isSynced && lines.isNotEmpty;
  bool get hasWordLevelLyrics => lines.any((l) => l.hasWordTimestamps);

  SongLyrics copyWith({
    String? fileId,
    String? rawContent,
    String? standardLrc,
    String? enhancedLrc,
    bool? isSynced,
    List<LyricLine>? lines,
    DateTime? updatedAt,
  }) =>
      SongLyrics(
        fileId: fileId ?? this.fileId,
        rawContent: rawContent ?? this.rawContent,
        standardLrc: standardLrc ?? this.standardLrc,
        enhancedLrc: enhancedLrc ?? this.enhancedLrc,
        isSynced: isSynced ?? this.isSynced,
        lines: lines ?? this.lines,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  /// Shift all timestamps forward or backward by an offset
  SongLyrics shiftTimestamps(Duration offset) {
    final shifted = lines.map((l) {
      final newMs = (l.timestamp.inMilliseconds + offset.inMilliseconds)
          .clamp(0, 3600000);
      final shiftedWords = l.words.map((w) {
        final wMs = (w.timestamp.inMilliseconds + offset.inMilliseconds)
            .clamp(0, 3600000);
        final endMs = w.endTimestamp != null
            ? (w.endTimestamp!.inMilliseconds + offset.inMilliseconds)
                .clamp(0, 3600000)
            : null;
        return w.copyWith(
          timestamp: Duration(milliseconds: wMs),
          endTimestamp: endMs != null ? Duration(milliseconds: endMs) : null,
        );
      }).toList();

      return l.copyWith(
        timestamp: Duration(milliseconds: newMs),
        words: shiftedWords,
      );
    }).toList();

    return copyWith(
      lines: shifted,
      standardLrc: serializeLinesToStandardLrc(shifted),
      enhancedLrc:
          hasWordLevelLyrics ? serializeLinesToLrc(shifted) : enhancedLrc,
      rawContent: serializeLinesToStandardLrc(shifted),
      isSynced: true,
      updatedAt: DateTime.now(),
    );
  }

  /// Serializes strictly to Standard LRC (line timestamps only, preserving original visible text)
  static String serializeLinesToStandardLrc(List<LyricLine> lines) {
    final buffer = StringBuffer();
    for (final line in lines) {
      buffer.writeln('[${line.formattedTimestamp}]${line.text}');
    }
    return buffer.toString().trim();
  }

  /// Serializes to Enhanced LRC if word timestamps exist, or pure Standard LRC if word timestamps do not exist
  static String serializeLinesToLrc(List<LyricLine> lines) {
    final buffer = StringBuffer();
    for (final line in lines) {
      if (line.hasWordTimestamps) {
        final wordBuffer = StringBuffer();
        for (final w in line.words) {
          if (w.isRecorded) {
            wordBuffer.write('<${w.formattedTimestamp}>${w.text} ');
          } else {
            wordBuffer.write('${w.text} ');
          }
        }
        buffer.writeln(
            '[${line.formattedTimestamp}]${wordBuffer.toString().trim()}');
      } else {
        buffer.writeln('[${line.formattedTimestamp}]${line.text}');
      }
    }
    return buffer.toString().trim();
  }

  String toStandardLrcString() => serializeLinesToStandardLrc(lines);
  String toLrcString() => serializeLinesToLrc(lines);

  /// Find active lyric line index for a given playback position
  int getActiveLineIndex(Duration position) {
    if (lines.isEmpty) return -1;
    if (position < lines.first.timestamp) return -1;

    int activeIndex = 0;
    for (int i = 0; i < lines.length; i++) {
      if (lines[i].timestamp <= position) {
        activeIndex = i;
      } else {
        break;
      }
    }
    return activeIndex;
  }

  Map<String, dynamic> toJson() => {
        'fileId': fileId,
        'rawContent': rawContent,
        'standardLrc': standardLrc,
        if (enhancedLrc != null) 'enhancedLrc': enhancedLrc,
        'isSynced': isSynced,
        'lines': lines.map((l) => l.toJson()).toList(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory SongLyrics.fromJson(Map<String, dynamic> json) {
    final raw = json['rawContent'] as String? ?? '';
    final std = json['standardLrc'] as String? ?? raw;
    final enh = json['enhancedLrc'] as String?;
    final lines = (json['lines'] as List<dynamic>?)
            ?.map((e) => LyricLine.fromJson(e as Map<String, dynamic>))
            .toList() ??
        [];
    return SongLyrics(
      fileId: json['fileId'] as String? ?? '',
      rawContent: raw,
      standardLrc: std,
      enhancedLrc: enh,
      isSynced: json['isSynced'] as bool? ?? false,
      lines: lines,
      updatedAt: json['updatedAt'] != null
          ? DateTime.tryParse(json['updatedAt'] as String) ?? DateTime.now()
          : DateTime.now(),
    );
  }

  /// Helper to parse tag duration like [02:23.56] or <02:23.56>
  static Duration _parseTagDuration(Match m) {
    final min = int.tryParse(m.group(1) ?? '0') ?? 0;
    final sec = int.tryParse(m.group(2) ?? '0') ?? 0;
    final frac = m.group(3) ?? '0';
    int ms = 0;
    if (frac.length == 3) {
      ms = int.tryParse(frac) ?? 0;
    } else if (frac.length == 2) {
      ms = (int.tryParse(frac) ?? 0) * 10;
    } else if (frac.length == 1) {
      ms = (int.tryParse(frac) ?? 0) * 100;
    }
    return Duration(minutes: min, seconds: sec, milliseconds: ms);
  }

  /// Maps Enhanced LRC timing segments onto authoritative Standard LRC words.
  ///
  /// GUARANTEES:
  /// 1. Standard LRC text, spelling, punctuation, and word spacing remain the 100% authoritative source of truth.
  /// 2. Split words in Enhanced LRC (e.g. "<02:24.43>La <02:24.66>tina") map cleanly onto the single Standard LRC word ("Latina") without modifying its visible text.
  /// 3. If timing segments cannot be mapped with high confidence, the Standard LRC word is retained and word highlighting is disabled for that ambiguous section.
  /// 4. Never fabricates word timestamps if no genuine word timing exists.
  static List<LyricWord> mapEnhancedTimingToStandardText({
    required String standardLineText,
    required List<EnhancedTimingSegment> enhancedSegments,
    required Duration lineTimestamp,
  }) {
    final rawTokens = standardLineText
        .trim()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();
    if (rawTokens.isEmpty) return const [];
    if (enhancedSegments.isEmpty) {
      return const [];
    }

    final List<LyricWord> mappedWords = [];
    int segIdx = 0;

    // Unicode-aware cleaner: strips punctuation and symbols across ALL world scripts (Latin, Arabic, CJK, Cyrillic, etc.)
    String cleanForMatch(String s) => s
        .replaceAll(RegExp(r'[\p{P}\p{S}\s]', unicode: true), '')
        .toLowerCase();

    for (int tIdx = 0; tIdx < rawTokens.length; tIdx++) {
      final stdWord = rawTokens[tIdx];
      final stdClean = cleanForMatch(stdWord);

      // If token is pure punctuation (e.g. "--" or "..."), attach line time and mark unrecorded
      if (stdClean.isEmpty) {
        mappedWords.add(LyricWord(
          text: stdWord,
          timestamp: lineTimestamp,
          wordIndex: tIdx,
          isRecorded: false,
        ));
        continue;
      }

      if (segIdx >= enhancedSegments.length) {
        mappedWords.add(LyricWord(
          text: stdWord,
          timestamp: lineTimestamp,
          wordIndex: tIdx,
          isRecorded: false,
        ));
        continue;
      }

      final currentSeg = enhancedSegments[segIdx];
      final currentSegClean = cleanForMatch(currentSeg.text);

      // Case A: Direct exact match (e.g. "feel" == "feel")
      if (currentSegClean == stdClean) {
        final nextTime = (segIdx + 1 < enhancedSegments.length)
            ? enhancedSegments[segIdx + 1].timestamp
            : null;
        mappedWords.add(LyricWord(
          text: stdWord, // Authoritative Standard LRC word text
          timestamp: currentSeg.timestamp,
          endTimestamp: currentSeg.endTimestamp ?? nextTime,
          wordIndex: tIdx,
          isRecorded: true,
        ));
        segIdx++;
        continue;
      }

      // Case B: Split word in Enhanced LRC (e.g. Standard word "Latina" vs Enhanced segments "La" + "tina")
      if (stdClean.startsWith(currentSegClean) && currentSegClean.isNotEmpty) {
        String accumulated = currentSegClean;
        final Duration startTime = currentSeg.timestamp;
        Duration? endTime = currentSeg.endTimestamp;
        int lookAhead = segIdx + 1;

        while (accumulated.length < stdClean.length &&
            lookAhead < enhancedSegments.length) {
          final nextSeg = enhancedSegments[lookAhead];
          final nextClean = cleanForMatch(nextSeg.text);
          accumulated += nextClean;
          endTime = nextSeg.endTimestamp ??
              (lookAhead + 1 < enhancedSegments.length
                  ? enhancedSegments[lookAhead + 1].timestamp
                  : null);
          lookAhead++;
        }

        if (accumulated == stdClean) {
          // Perfectly matched split segments! E.g. "La" + "tina" -> "Latina"
          mappedWords.add(LyricWord(
            text: stdWord, // Authoritative Standard LRC word text: "Latina"
            timestamp: startTime,
            endTimestamp: endTime,
            wordIndex: tIdx,
            isRecorded: true,
          ));
          segIdx = lookAhead;
          continue;
        }
      }

      // Case C: Standard word is a prefix of Enhanced segment
      if (currentSegClean.startsWith(stdClean) && stdClean.isNotEmpty) {
        final nextTime = (segIdx + 1 < enhancedSegments.length)
            ? enhancedSegments[segIdx + 1].timestamp
            : null;
        mappedWords.add(LyricWord(
          text: stdWord,
          timestamp: currentSeg.timestamp,
          endTimestamp: currentSeg.endTimestamp ?? nextTime,
          wordIndex: tIdx,
          isRecorded: true,
        ));
        if (currentSegClean == stdClean) {
          segIdx++;
        }
        continue;
      }

      // Case D: Lookahead search within 3 segments for skipped punctuation or interjections
      int foundIdx = -1;
      for (int k = 1; k <= 3 && (segIdx + k) < enhancedSegments.length; k++) {
        final candidateClean = cleanForMatch(enhancedSegments[segIdx + k].text);
        if (candidateClean == stdClean ||
            (stdClean.startsWith(candidateClean) &&
                candidateClean.isNotEmpty)) {
          foundIdx = segIdx + k;
          break;
        }
      }

      if (foundIdx != -1) {
        segIdx = foundIdx;
        final matchedSeg = enhancedSegments[segIdx];
        final nextTime = (segIdx + 1 < enhancedSegments.length)
            ? enhancedSegments[segIdx + 1].timestamp
            : null;
        mappedWords.add(LyricWord(
          text: stdWord,
          timestamp: matchedSeg.timestamp,
          endTimestamp: matchedSeg.endTimestamp ?? nextTime,
          wordIndex: tIdx,
          isRecorded: true,
        ));
        segIdx++;
        continue;
      }

      // Case E: Ambiguous section that cannot be mapped with confidence:
      // Retain Standard LRC text and disable word highlighting for this section
      mappedWords.add(LyricWord(
        text: stdWord,
        timestamp: lineTimestamp,
        wordIndex: tIdx,
        isRecorded: false,
      ));
    }

    return mappedWords;
  }

  /// Parses timing segments from a line that may contain <mm:ss.xx> tags
  static List<EnhancedTimingSegment> _extractTimingSegments(
      String contentAfterLineTags, Duration lineTimestamp) {
    final wordTagRegex = RegExp(r'<(\d{1,2}):(\d{2})(?:[.:](\d{1,3}))?>');
    final tagMatches = wordTagRegex.allMatches(contentAfterLineTags).toList();
    if (tagMatches.isEmpty) return const [];

    final List<EnhancedTimingSegment> segments = [];

    // Leading untagged text before first tag
    if (tagMatches.first.start > 0) {
      final leadingText =
          contentAfterLineTags.substring(0, tagMatches.first.start).trim();
      if (leadingText.isNotEmpty) {
        final firstTagTime = _parseTagDuration(tagMatches.first);
        for (final tok
            in leadingText.split(RegExp(r'\s+')).where((t) => t.isNotEmpty)) {
          segments.add(EnhancedTimingSegment(
            text: tok,
            timestamp: lineTimestamp,
            endTimestamp: firstTagTime,
          ));
        }
      }
    }

    for (int ti = 0; ti < tagMatches.length; ti++) {
      final currentTag = tagMatches[ti];
      final currentTime = _parseTagDuration(currentTag);
      final nextStart = (ti + 1 < tagMatches.length)
          ? tagMatches[ti + 1].start
          : contentAfterLineTags.length;
      final textSlice =
          contentAfterLineTags.substring(currentTag.end, nextStart).trim();

      if (textSlice.isNotEmpty) {
        final nextTime = (ti + 1 < tagMatches.length)
            ? _parseTagDuration(tagMatches[ti + 1])
            : null;
        for (final tok
            in textSlice.split(RegExp(r'\s+')).where((t) => t.isNotEmpty)) {
          segments.add(EnhancedTimingSegment(
            text: tok,
            timestamp: currentTime,
            endTimestamp: nextTime,
          ));
        }
      } else if (segments.isNotEmpty && ti + 1 < tagMatches.length) {
        // Tag with empty text serves as end timestamp for preceding segment
        final last = segments.last;
        segments[segments.length - 1] = EnhancedTimingSegment(
          text: last.text,
          timestamp: last.timestamp,
          endTimestamp: currentTime,
        );
      }
    }

    return segments;
  }

  static final RegExp _lrcMetaTagRegex = RegExp(
    r'^\[(ti|ar|al|au|by|re|ve|length|lang|tool|id|la|lr|sign|hash|total|qq|kuwo|kugou|netease):.*\]$',
    caseSensitive: false,
  );
  static final RegExp _lrcOffsetTagRegex = RegExp(
    r'^\[offset:\s*([+-]?\d+)\s*\]$',
    caseSensitive: false,
  );
  static final RegExp _instrumentalPlaceholderRegex = RegExp(
    r'^(?:[\s♪♫🎵🎶•·.…\-–—~*]+|[\(\[\{]?\s*(?:instrumental|music|interlude|solo|outro|intro|break|bgm)\s*[\)\]\}]?)$',
    caseSensitive: false,
  );

  /// Returns true if a line is an LRC metadata tag or pure instrumental marker
  /// that should not be rendered as sung lyrics.
  static bool isMetadataOrPlaceholderLine(String text) {
    final t = text.trim();
    if (t.isEmpty) return true;
    if (_lrcMetaTagRegex.hasMatch(t) || _lrcOffsetTagRegex.hasMatch(t)) {
      return true;
    }
    return _instrumentalPlaceholderRegex.hasMatch(t);
  }

  /// Robust LRC-First Parser:
  /// - Standard LRC is authoritative for text, spelling, punctuation, and line-level timestamps.
  /// - Enhanced LRC is parsed as an optional word-timing layer.
  /// - Strips UTF-8 BOM, parses [offset:±ms], ignores [ti:]/[ar:]/[al:] metadata tags,
  ///   and filters pure instrumental markers so >=11s instrumental breaks stay accurate.
  static SongLyrics parse(String content,
      {required String fileId, String? enhancedContent}) {
    final clean = content.replaceFirst('\uFEFF', '').trim();
    if (clean.isEmpty) {
      return SongLyrics(
          fileId: fileId,
          rawContent: '',
          standardLrc: '',
          isSynced: false,
          lines: []);
    }

    // Standard LRC timestamp regex: [mm:ss.xx], [mm:ss.xxx], [mm:ss:xx], or [mm:ss]
    final lrcRegex = RegExp(r'\[(\d{1,2}):(\d{2})(?:[.:](\d{1,3}))?\]');
    final wordTagRegex = RegExp(r'<(\d{1,2}):(\d{2})(?:[.:](\d{1,3}))?>');

    final hasLrc = lrcRegex.hasMatch(clean);
    final hasInlineEnhanced = wordTagRegex.hasMatch(clean);

    if (hasLrc) {
      final List<LyricLine> parsedLines = [];
      final rawLines = clean.split(RegExp(r'\r?\n'));
      int globalOffsetMs = 0;

      // Optional external enhanced content parsed by line timestamp
      final Map<int, List<EnhancedTimingSegment>> externalSegmentsByMs = {};
      if (enhancedContent != null && enhancedContent.isNotEmpty) {
        for (final enhRaw in enhancedContent
            .replaceFirst('\uFEFF', '')
            .split(RegExp(r'\r?\n'))) {
          final m = lrcRegex.firstMatch(enhRaw);
          if (m != null) {
            final ms = _parseTagDuration(m).inMilliseconds;
            final body = enhRaw.replaceAll(lrcRegex, '').trim();
            final segs =
                _extractTimingSegments(body, Duration(milliseconds: ms));
            if (segs.isNotEmpty) {
              externalSegmentsByMs[ms] = segs;
            }
          }
        }
      }

      int stampedCount = 0;
      for (final raw in rawLines) {
        final trimmedRaw = raw.trim();
        if (trimmedRaw.isEmpty) continue;

        final offsetMatch = _lrcOffsetTagRegex.firstMatch(trimmedRaw);
        if (offsetMatch != null) {
          globalOffsetMs = int.tryParse(offsetMatch.group(1) ?? '0') ?? 0;
          continue;
        }
        if (_lrcMetaTagRegex.hasMatch(trimmedRaw)) {
          continue;
        }

        final matches = lrcRegex.allMatches(trimmedRaw).toList();
        if (matches.isNotEmpty) {
          final contentAfterLineTags =
              trimmedRaw.replaceAll(lrcRegex, '').trim();

          // Extract clean authoritative Standard LRC text
          String standardLineText;
          List<EnhancedTimingSegment> lineSegments = [];

          if (hasInlineEnhanced &&
              wordTagRegex.hasMatch(contentAfterLineTags)) {
            standardLineText = contentAfterLineTags
                .replaceAll(wordTagRegex, ' ')
                .replaceAll(RegExp(r'\s+'), ' ')
                .trim();
            final firstTime = _parseTagDuration(matches.first);
            lineSegments =
                _extractTimingSegments(contentAfterLineTags, firstTime);
          } else {
            standardLineText = contentAfterLineTags
                .replaceAll(RegExp(r'[\s\u00A0]+'), ' ')
                .trim();
          }

          if (standardLineText.isEmpty ||
              isMetadataOrPlaceholderLine(standardLineText)) {
            continue;
          }

          for (final m in matches) {
            final rawTs = _parseTagDuration(m);
            final adjustedMs =
                (rawTs.inMilliseconds - globalOffsetMs).clamp(0, 3600000);
            final lineTimestamp = Duration(milliseconds: adjustedMs);

            // Check if external enhanced timing is available for this timestamp
            final effectiveSegments = lineSegments.isNotEmpty
                ? (globalOffsetMs == 0
                    ? lineSegments
                    : lineSegments
                        .map((s) => EnhancedTimingSegment(
                              text: s.text,
                              timestamp: Duration(
                                  milliseconds:
                                      (s.timestamp.inMilliseconds -
                                              globalOffsetMs)
                                          .clamp(0, 3600000)),
                              endTimestamp: s.endTimestamp != null
                                  ? Duration(
                                      milliseconds:
                                          (s.endTimestamp!.inMilliseconds -
                                                  globalOffsetMs)
                                              .clamp(0, 3600000))
                                  : null,
                            ))
                        .toList())
                : (externalSegmentsByMs[rawTs.inMilliseconds] ?? const []);

            // Map word timings onto authoritative Standard LRC words
            final mappedWords = mapEnhancedTimingToStandardText(
              standardLineText: standardLineText,
              enhancedSegments: effectiveSegments,
              lineTimestamp: lineTimestamp,
            );

            parsedLines.add(LyricLine(
              timestamp: lineTimestamp,
              text: standardLineText,
              rawLine: trimmedRaw,
              words: mappedWords,
            ));
            stampedCount++;
          }
        }
      }

      if (stampedCount > 0) {
        parsedLines.sort((a, b) => a.timestamp.compareTo(b.timestamp));
      }

      final standardLrcString = serializeLinesToStandardLrc(parsedLines);
      final enhancedLrcString =
          (hasInlineEnhanced || externalSegmentsByMs.isNotEmpty) &&
                  parsedLines.any((l) => l.hasWordTimestamps)
              ? serializeLinesToLrc(parsedLines)
              : null;

      return SongLyrics(
        fileId: fileId,
        rawContent: standardLrcString,
        standardLrc: standardLrcString,
        enhancedLrc: enhancedLrcString,
        isSynced: parsedLines.isNotEmpty,
        lines: parsedLines,
      );
    } else {
      // Check for SRT / VTT subtitle formats
      if (clean.contains('-->')) {
        return parseSrt(clean, fileId: fileId);
      }

      // Plain text lyrics without timestamps
      final rawLines = clean
          .split(RegExp(r'\r?\n'))
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .toList();

      final lines = rawLines.map((text) {
        return LyricLine(timestamp: Duration.zero, text: text, rawLine: text);
      }).toList();

      return SongLyrics(
        fileId: fileId,
        rawContent: clean,
        standardLrc: clean,
        isSynced: false,
        lines: lines,
      );
    }
  }

  /// Parser for SRT and WebVTT subtitle files
  static SongLyrics parseSrt(String content, {required String fileId}) {
    final clean = content.trim();
    final List<LyricLine> parsedLines = [];

    final timeRegex = RegExp(
        r'(?:(\d{1,2}):)?(\d{1,2}):(\d{2})[,\.](\d{1,3})\s*-->\s*(?:(\d{1,2}):)?(\d{1,2}):(\d{2})[,\.](\d{1,3})');

    final blocks = clean.split(RegExp(r'\r?\n\r?\n'));
    for (final block in blocks) {
      final lines = block
          .split(RegExp(r'\r?\n'))
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();
      if (lines.isEmpty) continue;

      int timeLineIdx = -1;
      Match? match;
      for (int i = 0; i < lines.length; i++) {
        final m = timeRegex.firstMatch(lines[i]);
        if (m != null) {
          timeLineIdx = i;
          match = m;
          break;
        }
      }

      if (match != null && timeLineIdx != -1) {
        final hours = int.tryParse(match.group(1) ?? '0') ?? 0;
        final mins = int.tryParse(match.group(2) ?? '0') ?? 0;
        final secs = int.tryParse(match.group(3) ?? '0') ?? 0;
        final msStr = match.group(4) ?? '0';
        int ms = int.tryParse(msStr.padRight(3, '0').substring(0, 3)) ?? 0;

        final timestamp = Duration(
            hours: hours, minutes: mins, seconds: secs, milliseconds: ms);

        final textLines = lines.sublist(timeLineIdx + 1);
        final lyricText =
            textLines.join(' ').replaceAll(RegExp(r'<[^>]*>'), '').trim();

        if (lyricText.isNotEmpty) {
          parsedLines.add(LyricLine(
            timestamp: timestamp,
            text: lyricText,
            rawLine: block,
          ));
        }
      }
    }

    parsedLines.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    final stdLrc = serializeLinesToStandardLrc(parsedLines);

    return SongLyrics(
      fileId: fileId,
      rawContent: stdLrc,
      standardLrc: stdLrc,
      isSynced: parsedLines.isNotEmpty,
      lines: parsedLines,
    );
  }

  static SongLyrics parseVtt(String content, {required String fileId}) =>
      parseSrt(content, fileId: fileId);

  /// Parser for ASS (Advanced SubStation Alpha) karaoke and subtitle files
  static SongLyrics parseAss(String content, {required String fileId}) {
    final clean = content.trim();
    final List<LyricLine> parsedLines = [];

    final dialogueRegex = RegExp(
        r'^Dialogue:\s*[^,]*,([^,]+),([^,]+),[^,]*,[^,]*,[^,]*,[^,]*,[^,]*,[^,]*,(.*)$',
        multiLine: true);
    final kTagRegex = RegExp(r'\{[\\/]k[fFoO]?(\d+)\}([^{]*)');

    final matches = dialogueRegex.allMatches(clean);
    for (final m in matches) {
      final startStr = m.group(1)?.trim() ?? '0:00:00.00';
      final startDuration = _parseAssTimestamp(startStr);
      final rawText = m.group(3)?.trim() ?? '';

      // Clean visible text by stripping all {override} tags and \N newline codes
      final cleanText = rawText
          .replaceAll(r'\N', ' ')
          .replaceAll(r'\n', ' ')
          .replaceAll(RegExp(r'\{[^}]*\}'), '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();

      if (cleanText.isEmpty) continue;

      // Check if line contains {\k...} karaoke syllable tags
      final List<LyricWord> words = [];
      final kMatches = kTagRegex.allMatches(rawText).toList();
      if (kMatches.isNotEmpty) {
        int currentWordMs = startDuration.inMilliseconds;
        for (int wIdx = 0; wIdx < kMatches.length; wIdx++) {
          final km = kMatches[wIdx];
          final cs = int.tryParse(km.group(1) ?? '0') ?? 0;
          final sylText = (km.group(2) ?? '').replaceAll(r'\N', ' ').trim();
          final durationMs = cs * 10;

          if (sylText.isNotEmpty) {
            words.add(LyricWord(
              text: sylText,
              timestamp: Duration(milliseconds: currentWordMs),
              endTimestamp: Duration(milliseconds: currentWordMs + durationMs),
              wordIndex: wIdx,
              isRecorded: true,
            ));
          }
          currentWordMs += durationMs;
        }
      }

      parsedLines.add(LyricLine(
        timestamp: startDuration,
        text: cleanText,
        rawLine: rawText,
        words: words,
      ));
    }

    parsedLines.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    final stdLrc = serializeLinesToStandardLrc(parsedLines);
    final hasWords = parsedLines.any((l) => l.hasWordTimestamps);
    final enhLrc = hasWords ? serializeLinesToLrc(parsedLines) : null;

    return SongLyrics(
      fileId: fileId,
      rawContent: clean,
      standardLrc: stdLrc,
      enhancedLrc: enhLrc,
      isSynced: parsedLines.isNotEmpty,
      lines: parsedLines,
    );
  }

  static Duration _parseAssTimestamp(String str) {
    try {
      final parts = str.trim().split(':');
      if (parts.length >= 2) {
        int h = 0;
        int m = 0;
        double s = 0;
        if (parts.length == 3) {
          h = int.parse(parts[0]);
          m = int.parse(parts[1]);
          s = double.parse(parts[2]);
        } else {
          m = int.parse(parts[0]);
          s = double.parse(parts[1]);
        }
        final ms = (s * 1000).round();
        return Duration(hours: h, minutes: m, milliseconds: ms);
      }
    } catch (_) {}
    return Duration.zero;
  }

  /// Automatically estimate realistic line-level Standard LRC timestamps across song duration
  static SongLyrics autoAlignPlainLyrics({
    required String fileId,
    required String plainText,
    required Duration songDuration,
  }) {
    final rawLines = plainText
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    if (rawLines.isEmpty) {
      return SongLyrics(
          fileId: fileId,
          rawContent: plainText,
          standardLrc: plainText,
          isSynced: false,
          lines: []);
    }

    final effectiveDuration = songDuration.inMilliseconds > 20000
        ? songDuration
        : const Duration(seconds: 210);

    final introMs =
        (effectiveDuration.inMilliseconds * 0.08).clamp(5000, 15000).toInt();
    final outroMs =
        (effectiveDuration.inMilliseconds * 0.07).clamp(6000, 18000).toInt();
    final singingDurationMs =
        effectiveDuration.inMilliseconds - introMs - outroMs;

    final List<int> weights = rawLines.map((line) {
      final words = line.split(RegExp(r'\s+')).length;
      return (line.length + (words * 3)).clamp(8, 120);
    }).toList();

    final totalWeight = weights.fold<int>(0, (acc, w) => acc + w);
    final List<LyricLine> alignedLines = [];

    int currentMs = introMs;
    for (int i = 0; i < rawLines.length; i++) {
      alignedLines.add(LyricLine(
        timestamp: Duration(milliseconds: currentMs),
        text: rawLines[i],
        rawLine: rawLines[i],
      ));

      final lineFraction = totalWeight > 0
          ? (weights[i] / totalWeight)
          : (1.0 / rawLines.length);
      final lineDurationMs =
          (singingDurationMs * lineFraction).round().clamp(1800, 14000);
      currentMs += lineDurationMs;
    }

    final lrcString = serializeLinesToStandardLrc(alignedLines);

    return SongLyrics(
      fileId: fileId,
      rawContent: lrcString,
      standardLrc: lrcString,
      isSynced: true,
      lines: alignedLines,
    );
  }
}
