import 'package:flutter/material.dart';

/// Supported per-character & per-word animation effects
enum LyricFxAnimationType {
  pulse, // Berdenyut (scale up/down)
  colorShift, // Bertukar warna (animates to target color)
  disappear, // Hilang / Pudar (fade out opacity)
  shrink, // Mengecil (scale down / smaller font)
  bounce, // Melantun (vertical bounce)
  glow, // Neon Glow (bright bloom)
}

extension LyricFxAnimationTypeExt on LyricFxAnimationType {
  String get id {
    switch (this) {
      case LyricFxAnimationType.pulse:
        return 'pulse';
      case LyricFxAnimationType.colorShift:
        return 'color_shift';
      case LyricFxAnimationType.disappear:
        return 'disappear';
      case LyricFxAnimationType.shrink:
        return 'shrink';
      case LyricFxAnimationType.bounce:
        return 'bounce';
      case LyricFxAnimationType.glow:
        return 'glow';
    }
  }

  String get displayName {
    switch (this) {
      case LyricFxAnimationType.pulse:
        return 'Pulse';
      case LyricFxAnimationType.colorShift:
        return 'Color Shift';
      case LyricFxAnimationType.disappear:
        return 'Disappear';
      case LyricFxAnimationType.shrink:
        return 'Shrink';
      case LyricFxAnimationType.bounce:
        return 'Bounce';
      case LyricFxAnimationType.glow:
        return 'Neon Glow';
    }
  }

  IconData get icon {
    switch (this) {
      case LyricFxAnimationType.pulse:
        return Icons.favorite;
      case LyricFxAnimationType.colorShift:
        return Icons.palette;
      case LyricFxAnimationType.disappear:
        return Icons.visibility_off;
      case LyricFxAnimationType.shrink:
        return Icons.zoom_out;
      case LyricFxAnimationType.bounce:
        return Icons.upgrade;
      case LyricFxAnimationType.glow:
        return Icons.wb_incandescent;
    }
  }

  static LyricFxAnimationType fromString(String val) {
    switch (val.toLowerCase().trim()) {
      case 'color_shift':
      case 'colorshift':
      case 'color':
        return LyricFxAnimationType.colorShift;
      case 'disappear':
      case 'fade_out':
        return LyricFxAnimationType.disappear;
      case 'shrink':
      case 'small':
        return LyricFxAnimationType.shrink;
      case 'bounce':
        return LyricFxAnimationType.bounce;
      case 'glow':
        return LyricFxAnimationType.glow;
      case 'pulse':
      default:
        return LyricFxAnimationType.pulse;
    }
  }
}

/// Represents an individual character's animation inside a word or line
class LyricCharFx {
  final String char;
  final LyricFxAnimationType animation;
  final String? colorHex; // e.g. #FF2D55

  const LyricCharFx({
    required this.char,
    this.animation = LyricFxAnimationType.pulse,
    this.colorHex,
  });

  Color? get targetColor {
    if (colorHex == null || colorHex!.isEmpty) return null;
    try {
      final hex = colorHex!.replaceAll('#', '');
      if (hex.length == 6) {
        return Color(int.parse('FF$hex', radix: 16));
      } else if (hex.length == 8) {
        return Color(int.parse(hex, radix: 16));
      }
    } catch (_) {}
    return null;
  }

  Map<String, dynamic> toJson() => {
        'char': char,
        'anim': animation.id,
        if (colorHex != null) 'color': colorHex,
      };

  factory LyricCharFx.fromJson(Map<String, dynamic> json) => LyricCharFx(
        char: json['char'] as String? ?? '',
        animation: LyricFxAnimationTypeExt.fromString(
            json['anim'] as String? ?? 'pulse'),
        colorHex: json['color'] as String?,
      );
}

/// A specific keyframe setting: minit berapa, lirik mana, posisi mana, setiap abjad macam mana
class LyricFxKeyframe {
  final Duration time;
  final int lineIndex;
  final int? wordIndex;
  final String position; // 'center', 'left', 'right'
  final List<LyricCharFx> charEffects;

  const LyricFxKeyframe({
    required this.time,
    required this.lineIndex,
    this.wordIndex,
    this.position = 'center',
    this.charEffects = const [],
  });

  String get formattedTimestamp {
    final minutes = time.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = time.inSeconds.remainder(60).toString().padLeft(2, '0');
    final hundredths =
        ((time.inMilliseconds % 1000) ~/ 10).toString().padLeft(2, '0');
    return '$minutes:$seconds.$hundredths';
  }

  static Duration parseDuration(String str) {
    try {
      final clean = str.trim().replaceAll('[', '').replaceAll(']', '');
      final parts = clean.split(':');
      if (parts.length == 2) {
        final m = int.parse(parts[0]);
        final secParts = parts[1].split('.');
        final s = int.parse(secParts[0]);
        int ms = 0;
        if (secParts.length > 1) {
          final frac = secParts[1].padRight(3, '0').substring(0, 3);
          ms = int.parse(frac);
        }
        return Duration(minutes: m, seconds: s, milliseconds: ms);
      }
    } catch (_) {}
    return Duration.zero;
  }

  Map<String, dynamic> toJson() => {
        'time': formattedTimestamp,
        'line_index': lineIndex,
        if (wordIndex != null) 'word_index': wordIndex,
        'position': position,
        'char_effects': charEffects.map((c) => c.toJson()).toList(),
      };

  factory LyricFxKeyframe.fromJson(Map<String, dynamic> json) =>
      LyricFxKeyframe(
        time: parseDuration(json['time'] as String? ?? '00:00.00'),
        lineIndex: json['line_index'] as int? ?? 0,
        wordIndex: json['word_index'] as int?,
        position: json['position'] as String? ?? 'center',
        charEffects: (json['char_effects'] as List<dynamic>?)
                ?.map((e) => LyricCharFx.fromJson(e as Map<String, dynamic>))
                .toList() ??
            const [],
      );

  LyricFxKeyframe copyWith({
    Duration? time,
    int? lineIndex,
    int? wordIndex,
    String? position,
    List<LyricCharFx>? charEffects,
  }) =>
      LyricFxKeyframe(
        time: time ?? this.time,
        lineIndex: lineIndex ?? this.lineIndex,
        wordIndex: wordIndex ?? this.wordIndex,
        position: position ?? this.position,
        charEffects: charEffects ?? this.charEffects,
      );
}

/// Complete Document containing:
/// 1. Full Standard LRC
/// 2. Full Enhanced LRC
/// 3. Manual Keyframe FX (Minit, Baris, Abjad, Posisi, Animasi)
class LyricFxDocument {
  final String version;
  final String songId;
  final String title;
  final String artist;
  final String standardLrc;
  final String? enhancedLrc;
  final List<LyricFxKeyframe> keyframes;

  const LyricFxDocument({
    this.version = '1.0',
    required this.songId,
    this.title = '',
    this.artist = '',
    required this.standardLrc,
    this.enhancedLrc,
    this.keyframes = const [],
  });

  /// Generate clean, human-readable YAML containing standard LRC, enhanced LRC, and all keyframe FX
  String toYaml() {
    final buffer = StringBuffer();
    buffer
        .writeln('# =========================================================');
    buffer.writeln('# Bytex Cloud Unified Lyrics & FX Specification (YAML)');
    buffer.writeln('# Includes: Full Standard LRC, Enhanced LRC & Keyframe FX');
    buffer
        .writeln('# =========================================================');
    buffer.writeln('version: "$version"');
    buffer.writeln('song_id: "${_escapeYaml(songId)}"');
    buffer.writeln('title: "${_escapeYaml(title)}"');
    buffer.writeln('artist: "${_escapeYaml(artist)}"');
    buffer.writeln();

    // 1. Standard LRC
    buffer.writeln('standard_lrc: |');
    for (final line in standardLrc.split(RegExp(r'\r?\n'))) {
      buffer.writeln('  $line');
    }
    buffer.writeln();

    // 2. Enhanced LRC
    if (enhancedLrc != null && enhancedLrc!.trim().isNotEmpty) {
      buffer.writeln('enhanced_lrc: |');
      for (final line in enhancedLrc!.split(RegExp(r'\r?\n'))) {
        buffer.writeln('  $line');
      }
      buffer.writeln();
    }

    // 3. Keyframes & Animation FX
    buffer.writeln('keyframes:');
    if (keyframes.isEmpty) {
      buffer.writeln('  []');
    } else {
      for (final k in keyframes) {
        buffer.writeln('  - time: "${k.formattedTimestamp}"');
        buffer.writeln('    line_index: ${k.lineIndex}');
        if (k.wordIndex != null) {
          buffer.writeln('    word_index: ${k.wordIndex}');
        }
        buffer.writeln('    position: "${k.position}"');
        buffer.writeln('    char_effects:');
        if (k.charEffects.isEmpty) {
          buffer.writeln('      []');
        } else {
          for (final c in k.charEffects) {
            buffer.writeln('      - char: "${_escapeYaml(c.char)}"');
            buffer.writeln('        anim: "${c.animation.id}"');
            if (c.colorHex != null) {
              buffer.writeln('        color: "${c.colorHex}"');
            }
          }
        }
      }
    }

    return buffer.toString();
  }

  static String _escapeYaml(String s) =>
      s.replaceAll(r'\', r'\\').replaceAll('"', r'\"');

  /// Parse from YAML string
  static LyricFxDocument fromYaml(String yamlString,
      {required String fallbackSongId}) {
    try {
      String version = '1.0';
      String songId = fallbackSongId;
      String title = '';
      String artist = '';
      final StringBuffer stdBuffer = StringBuffer();
      final StringBuffer enhBuffer = StringBuffer();
      final List<LyricFxKeyframe> parsedKeyframes = [];

      String currentSection = 'none';

      final lines = yamlString.split(RegExp(r'\r?\n'));
      LyricFxKeyframe? currentKeyframe;
      List<LyricCharFx> currentChars = [];
      LyricCharFx? currentChar;

      void commitChar() {
        if (currentChar != null) {
          currentChars.add(currentChar!);
          currentChar = null;
        }
      }

      void commitKeyframe() {
        commitChar();
        if (currentKeyframe != null) {
          parsedKeyframes.add(
              currentKeyframe!.copyWith(charEffects: List.from(currentChars)));
          currentKeyframe = null;
          currentChars = [];
        }
      }

      for (int i = 0; i < lines.length; i++) {
        final line = lines[i];
        final trimmed = line.trim();

        if (trimmed.isEmpty || trimmed.startsWith('#')) continue;

        // Top-level keys
        if (!line.startsWith(' ') && !line.startsWith('\t')) {
          commitKeyframe();
          currentSection = 'none';

          if (trimmed.startsWith('version:')) {
            version = _extractYamlValue(trimmed);
          } else if (trimmed.startsWith('song_id:')) {
            songId = _extractYamlValue(trimmed);
          } else if (trimmed.startsWith('title:')) {
            title = _extractYamlValue(trimmed);
          } else if (trimmed.startsWith('artist:')) {
            artist = _extractYamlValue(trimmed);
          } else if (trimmed.startsWith('standard_lrc:')) {
            currentSection = 'standard_lrc';
          } else if (trimmed.startsWith('enhanced_lrc:')) {
            currentSection = 'enhanced_lrc';
          } else if (trimmed.startsWith('keyframes:')) {
            currentSection = 'keyframes';
          }
          continue;
        }

        // Section contents
        if (currentSection == 'standard_lrc') {
          final contentLine =
              line.startsWith('  ') ? line.substring(2) : line.trim();
          stdBuffer.writeln(contentLine);
        } else if (currentSection == 'enhanced_lrc') {
          final contentLine =
              line.startsWith('  ') ? line.substring(2) : line.trim();
          enhBuffer.writeln(contentLine);
        } else if (currentSection == 'keyframes') {
          if (trimmed.startsWith('- time:')) {
            commitKeyframe();
            final timeStr = _extractYamlValue(trimmed);
            currentKeyframe = LyricFxKeyframe(
              time: LyricFxKeyframe.parseDuration(timeStr),
              lineIndex: 0,
            );
          } else if (currentKeyframe != null) {
            if (trimmed.startsWith('line_index:')) {
              final idx = int.tryParse(_extractYamlValue(trimmed)) ?? 0;
              currentKeyframe = currentKeyframe?.copyWith(lineIndex: idx);
            } else if (trimmed.startsWith('word_index:')) {
              final wIdx = int.tryParse(_extractYamlValue(trimmed));
              currentKeyframe = currentKeyframe?.copyWith(wordIndex: wIdx);
            } else if (trimmed.startsWith('position:')) {
              currentKeyframe = currentKeyframe?.copyWith(
                  position: _extractYamlValue(trimmed));
            } else if (trimmed.startsWith('- char:')) {
              commitChar();
              currentChar = LyricCharFx(char: _extractYamlValue(trimmed));
            } else if (currentChar != null) {
              if (trimmed.startsWith('anim:')) {
                final anim = LyricFxAnimationTypeExt.fromString(
                    _extractYamlValue(trimmed));
                currentChar = LyricCharFx(
                    char: currentChar!.char,
                    animation: anim,
                    colorHex: currentChar!.colorHex);
              } else if (trimmed.startsWith('color:')) {
                final col = _extractYamlValue(trimmed);
                currentChar = LyricCharFx(
                    char: currentChar!.char,
                    animation: currentChar!.animation,
                    colorHex: col);
              }
            }
          }
        }
      }
      commitKeyframe();

      return LyricFxDocument(
        version: version,
        songId: songId,
        title: title,
        artist: artist,
        standardLrc: stdBuffer.toString().trim(),
        enhancedLrc: enhBuffer.isNotEmpty ? enhBuffer.toString().trim() : null,
        keyframes: parsedKeyframes,
      );
    } catch (_) {
      return LyricFxDocument(
        songId: fallbackSongId,
        standardLrc: '',
      );
    }
  }

  static String _extractYamlValue(String line) {
    final colonIdx = line.indexOf(':');
    if (colonIdx == -1) return '';
    var val = line.substring(colonIdx + 1).trim();
    if (val.startsWith('"') && val.endsWith('"') && val.length >= 2) {
      val = val.substring(1, val.length - 1);
    } else if (val.startsWith("'") && val.endsWith("'") && val.length >= 2) {
      val = val.substring(1, val.length - 1);
    }
    return val;
  }

  Map<String, dynamic> toJson() => {
        'version': version,
        'song_id': songId,
        'title': title,
        'artist': artist,
        'standard_lrc': standardLrc,
        if (enhancedLrc != null) 'enhanced_lrc': enhancedLrc,
        'keyframes': keyframes.map((k) => k.toJson()).toList(),
      };

  factory LyricFxDocument.fromJson(Map<String, dynamic> json) =>
      LyricFxDocument(
        version: json['version'] as String? ?? '1.0',
        songId: json['song_id'] as String? ?? '',
        title: json['title'] as String? ?? '',
        artist: json['artist'] as String? ?? '',
        standardLrc: json['standard_lrc'] as String? ?? '',
        enhancedLrc: json['enhanced_lrc'] as String?,
        keyframes: (json['keyframes'] as List<dynamic>?)
                ?.map(
                    (e) => LyricFxKeyframe.fromJson(e as Map<String, dynamic>))
                .toList() ??
            const [],
      );

  LyricFxDocument copyWith({
    String? version,
    String? songId,
    String? title,
    String? artist,
    String? standardLrc,
    String? enhancedLrc,
    List<LyricFxKeyframe>? keyframes,
  }) =>
      LyricFxDocument(
        version: version ?? this.version,
        songId: songId ?? this.songId,
        title: title ?? this.title,
        artist: artist ?? this.artist,
        standardLrc: standardLrc ?? this.standardLrc,
        enhancedLrc: enhancedLrc ?? this.enhancedLrc,
        keyframes: keyframes ?? this.keyframes,
      );

  /// Generate a valid, standard Advanced SubStation Alpha (.ass) script with full Karaoke & FX tags
  String toAss() {
    final buffer = StringBuffer();
    buffer.writeln('[Script Info]');
    buffer.writeln('; Script generated by Bytex Music Studio / CloudeX');
    buffer.writeln('Title: ${title.isNotEmpty ? title : "Song Lyrics"}');
    buffer.writeln('Original Script: ${artist.isNotEmpty ? artist : "Bytex"}');
    buffer.writeln('ScriptType: v4.00+');
    buffer.writeln('Collisions: Normal');
    buffer.writeln('PlayResX: 1920');
    buffer.writeln('PlayResY: 1080');
    buffer.writeln('Timer: 100.0000');
    buffer.writeln();

    buffer.writeln('[V4+ Styles]');
    buffer.writeln(
        'Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding');
    // Default style: White text, Purple karaoke highlight (&H00F755A8& in BGR), black outline
    buffer.writeln(
        'Style: Default,Arial,60,&H00FFFFFF,&H00F755A8,&H00000000,&H80000000,-1,0,0,0,100,100,0,0,1,3,2,2,40,40,60,1');
    buffer.writeln(
        'Style: Center,Arial,64,&H00FFFFFF,&H00F755A8,&H00000000,&H80000000,-1,0,0,0,100,100,0,0,1,3,2,5,40,40,60,1');
    buffer.writeln(
        'Style: Right,Arial,60,&H00FFFFFF,&H00F755A8,&H00000000,&H80000000,-1,0,0,0,100,100,0,0,1,3,2,3,40,40,60,1');
    buffer.writeln();

    buffer.writeln('[Events]');
    buffer.writeln(
        'Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text');

    // Parse lines from standardLrc or enhancedLrc
    final lrcLines = (enhancedLrc != null && enhancedLrc!.trim().isNotEmpty)
        ? enhancedLrc!.split(RegExp(r'\r?\n'))
        : standardLrc.split(RegExp(r'\r?\n'));

    final lrcRegex = RegExp(r'\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]');
    final wordTagRegex = RegExp(r'<(\d{1,2}):(\d{2})(?:[.:](\d{1,3}))?>');

    for (int i = 0; i < lrcLines.length; i++) {
      final raw = lrcLines[i].trim();
      final m = lrcRegex.firstMatch(raw);
      if (m == null) continue;

      final startDuration = LyricFxKeyframe.parseDuration(
          '${m.group(1)}:${m.group(2)}.${m.group(3) ?? "00"}');
      final textAfter = raw.replaceAll(lrcRegex, '').trim();
      if (textAfter.isEmpty) continue;

      // Estimate line end: next line start or start + 4s
      Duration endDuration = startDuration + const Duration(seconds: 4);
      if (i + 1 < lrcLines.length) {
        final nextM = lrcRegex.firstMatch(lrcLines[i + 1].trim());
        if (nextM != null) {
          final nextStart = LyricFxKeyframe.parseDuration(
              '${nextM.group(1)}:${nextM.group(2)}.${nextM.group(3) ?? "00"}');
          if (nextStart > startDuration) {
            endDuration = nextStart;
          }
        }
      }

      // Check keyframe overrides for this line
      final kf = keyframes.where((k) => k.lineIndex == i).firstOrNull;
      String styleName = 'Default';
      final fxBuffer = StringBuffer();

      if (kf != null) {
        if (kf.position == 'center') {
          styleName = 'Center';
          fxBuffer.write(r'{\an5}');
        } else if (kf.position == 'right') {
          styleName = 'Right';
          fxBuffer.write(r'{\an3}');
        }
        for (final cf in kf.charEffects) {
          if (cf.animation == LyricFxAnimationType.pulse) {
            fxBuffer.write(r'{\fscx125\fscy125}');
          } else if (cf.animation == LyricFxAnimationType.shrink) {
            fxBuffer.write(r'{\fscx70\fscy70}');
          } else if (cf.animation == LyricFxAnimationType.glow) {
            fxBuffer.write(r'{\blur5}');
          } else if (cf.animation == LyricFxAnimationType.disappear) {
            fxBuffer.write(r'{\fad(0,300)}');
          } else if (cf.animation == LyricFxAnimationType.colorShift &&
              cf.colorHex != null) {
            final hex = cf.colorHex!.replaceAll('#', '');
            if (hex.length == 6) {
              // Convert RGB to BGR for ASS: RRGGBB -> BBGGRR
              final r = hex.substring(0, 2);
              final g = hex.substring(2, 4);
              final b = hex.substring(4, 6);
              fxBuffer.write('{\\1c&H$b$g$r&}');
            }
          }
        }
      }

      // Format dialogue text with karaoke \kf tags if word timestamps exist
      final dialogueText = StringBuffer();
      dialogueText.write(fxBuffer.toString());

      if (wordTagRegex.hasMatch(textAfter)) {
        final tokens =
            textAfter.split(wordTagRegex).where((t) => t.isNotEmpty).toList();
        final tagMatches = wordTagRegex.allMatches(textAfter).toList();

        for (int w = 0; w < tagMatches.length; w++) {
          final currTag = tagMatches[w];
          final currTime = LyricFxKeyframe.parseDuration(
              '${currTag.group(1)}:${currTag.group(2)}.${currTag.group(3) ?? "00"}');
          final nextTime = (w + 1 < tagMatches.length)
              ? LyricFxKeyframe.parseDuration(
                  '${tagMatches[w + 1].group(1)}:${tagMatches[w + 1].group(2)}.${tagMatches[w + 1].group(3) ?? "00"}')
              : endDuration;
          final durationCs =
              ((nextTime.inMilliseconds - currTime.inMilliseconds) ~/ 10)
                  .clamp(5, 500);
          final wordPart = (w < tokens.length) ? tokens[w].trim() : '';

          dialogueText.write('{\\kf$durationCs}$wordPart ');
        }
      } else {
        dialogueText.write(textAfter);
      }

      buffer.writeln(
        'Dialogue: 0,${_formatAssTime(startDuration)},${_formatAssTime(endDuration)},$styleName,,0,0,0,,${dialogueText.toString().trim()}',
      );
    }

    return buffer.toString();
  }

  static String _formatAssTime(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    final cs = ((d.inMilliseconds % 1000) ~/ 10).toString().padLeft(2, '0');
    return '$h:$m:$s.$cs';
  }
}
