import '../models/quiz_learning_model.dart';

/// Standard SubRip (.srt) and WebVTT (.vtt) parser + serializer for CloudeX Learn.
/// Powers real-time synced CC overlays and clickable transcripts in Video & Podcast Study.
class SrtSubtitleParser {
  static final RegExp _timeRangeRegex = RegExp(
    r'(\d{1,2}:)?(\d{1,2}):(\d{2})[,.](\d{1,3})\s*-->\s*(\d{1,2}:)?(\d{1,2}):(\d{2})[,.](\d{1,3})',
  );

  /// Parses an `.srt` or `.vtt` string into sorted [VideoSubtitleLine] entries.
  static List<VideoSubtitleLine> parse(String raw) {
    final cleaned = raw.replaceAll('\uFEFF', '').replaceAll('\r\n', '\n').trim();
    if (cleaned.isEmpty) return const [];

    final blocks = cleaned.split(RegExp(r'\n\s*\n'));
    final result = <VideoSubtitleLine>[];

    for (final block in blocks) {
      final lines = block
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .toList();
      if (lines.isEmpty) continue;

      int timeLineIdx = -1;
      RegExpMatch? match;
      for (int i = 0; i < lines.length; i++) {
        final m = _timeRangeRegex.firstMatch(lines[i]);
        if (m != null) {
          timeLineIdx = i;
          match = m;
          break;
        }
      }
      if (match == null || timeLineIdx < 0) continue;

      final startSec = _toSeconds(match.group(1), match.group(2)!, match.group(3)!);
      final endSec = _toSeconds(match.group(5), match.group(6)!, match.group(7)!);
      final textLines = lines.sublist(timeLineIdx + 1);
      final text = textLines
          .join(' ')
          .replaceAll(RegExp(r'<[^>]+>'), '')
          .trim();
      if (text.isEmpty) continue;

      result.add(
        VideoSubtitleLine(
          startSeconds: startSec,
          endSeconds: endSec < startSec ? startSec + 2 : endSec,
          text: text,
        ),
      );
    }

    result.sort((a, b) => a.startSeconds.compareTo(b.startSeconds));
    return result;
  }

  /// Returns the index of the active subtitle line for [currentSeconds], or -1 if none.
  static int activeIndexAt(List<VideoSubtitleLine> lines, int currentSeconds) {
    for (int i = 0; i < lines.length; i++) {
      final l = lines[i];
      if (currentSeconds >= l.startSeconds && currentSeconds < l.endSeconds) {
        return i;
      }
    }
    return -1;
  }

  /// Serializes [VideoSubtitleLine] entries back into a standard `.srt` string.
  static String toSrt(List<VideoSubtitleLine> lines) {
    final buf = StringBuffer();
    for (int i = 0; i < lines.length; i++) {
      final l = lines[i];
      buf.writeln('${i + 1}');
      buf.writeln('${_fmtSrtTime(l.startSeconds)} --> ${_fmtSrtTime(l.endSeconds)}');
      buf.writeln(l.text);
      if (i + 1 < lines.length) buf.writeln();
    }
    return buf.toString();
  }

  static int _toSeconds(String? hoursGroup, String mins, String secs) {
    final h = hoursGroup == null
        ? 0
        : int.tryParse(hoursGroup.replaceAll(':', '')) ?? 0;
    final m = int.tryParse(mins) ?? 0;
    final s = int.tryParse(secs) ?? 0;
    return h * 3600 + m * 60 + s;
  }

  static String _fmtSrtTime(int totalSeconds) {
    final h = (totalSeconds ~/ 3600).toString().padLeft(2, '0');
    final m = ((totalSeconds % 3600) ~/ 60).toString().padLeft(2, '0');
    final s = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$h:$m:$s,000';
  }
}
