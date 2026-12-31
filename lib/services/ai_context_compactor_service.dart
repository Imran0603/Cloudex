/// Automatic Rolling Chat Context Compactor for CloudeX AI (Cloud & Local).
///
/// When a chat thread grows beyond the active sliding window (e.g. > 6 turns on
/// Local AI or > 8 turns on Cloud AI), older turns are deterministically
/// compacted into a dense, token-safe memory block preserving:
/// 1. User goals & recurring topics
/// 2. Key facts, decisions, preferences, names, URLs, and numbers
/// 3. Files, documents, generated artifacts, and tools discussed
/// 4. Chronological checkpoints from earlier turns
///
/// Zero extra API cost and 0ms blocking latency — works identically offline
/// for small 1B-4B Local AI models and online for Cloud AI models.
class AiContextCompactorService {
  AiContextCompactorService._();
  static final AiContextCompactorService instance =
      AiContextCompactorService._();

  /// Represents a minimal chat turn for compaction without coupling to UI models.
  static String compactOlderTurns({
    required List<Map<String, String>> olderTurns,
    String? existingSummary,
    required bool compactForLocal,
  }) {
    if (olderTurns.isEmpty) {
      return (existingSummary ?? '').trim();
    }

    final maxTotalChars = compactForLocal ? 540 : 1450;
    final userGoals = <String>[];
    final keyFacts = <String>[];
    final filesMentioned = <String>{};
    final checkpoints = <String>[];

    final fileRegex = RegExp(
      r'```file:([^\s\n`]+)|([A-Za-z0-9_\-]+\.(?:pdf|docx|xlsx|csv|json|md|txt|html|dart|kt|py|js|mp4|png|jpg|apk))',
      caseSensitive: false,
    );
    final factSignalRegex = RegExp(
      r'\b(nama\s+saya|nama\s+aku|saya\s+nak|aku\s+nak|keputusan|pilih|bajet|rm\s?\d+|tarikh|projek|repo|github\.com|huggingface\.co|version|v\d+\.\d+|api|url|penting|ingat)\b',
      caseSensitive: false,
    );

    for (final turn in olderTurns) {
      final role = (turn['role'] ?? 'user').toLowerCase();
      final raw = (turn['text'] ?? '').trim();
      if (raw.isEmpty) continue;

      // Collect any file/document/artifact names mentioned
      for (final m in fileRegex.allMatches(raw)) {
        final f = (m.group(1) ?? m.group(2) ?? '').trim();
        if (f.isNotEmpty && f.length <= 64) {
          filesMentioned.add(f);
        }
      }

      // Strip fenced code blocks before extracting conversational meaning
      final noCode = raw
          .replaceAll(RegExp(r'```[\s\S]*?```'), ' [kod/fail] ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (noCode.isEmpty) continue;

      if (role == 'user') {
        final shortGoal =
            noCode.length > 95 ? '${noCode.substring(0, 95)}...' : noCode;
        if (!userGoals.contains(shortGoal)) {
          userGoals.add(shortGoal);
        }
        if (factSignalRegex.hasMatch(noCode)) {
          final fact =
              noCode.length > 110 ? '${noCode.substring(0, 110)}...' : noCode;
          if (!keyFacts.contains(fact)) {
            keyFacts.add(fact);
          }
        }
      } else {
        // Assistant turn: extract first crisp sentence as a checkpoint
        final firstSentence = noCode.split(RegExp(r'(?<=[.!?])\s+')).first;
        final clipped = firstSentence.length > 95
            ? '${firstSentence.substring(0, 95)}...'
            : firstSentence;
        if (clipped.length >= 16 && !checkpoints.contains(clipped)) {
          checkpoints.add(clipped);
        }
      }
    }

    final maxGoals = compactForLocal ? 3 : 6;
    final maxFacts = compactForLocal ? 3 : 6;
    final maxChecks = compactForLocal ? 2 : 5;

    final sections = <String>[];
    if (userGoals.isNotEmpty) {
      final recentGoals = userGoals.length > maxGoals
          ? userGoals.sublist(userGoals.length - maxGoals)
          : userGoals;
      sections.add('Topik/Permintaan awal: ${recentGoals.join(' | ')}');
    }
    if (keyFacts.isNotEmpty) {
      final recentFacts = keyFacts.length > maxFacts
          ? keyFacts.sublist(keyFacts.length - maxFacts)
          : keyFacts;
      sections.add('Fakta & Keputusan: ${recentFacts.join(' ; ')}');
    }
    if (filesMentioned.isNotEmpty) {
      sections.add('Fail/Artefak: ${filesMentioned.take(6).join(', ')}');
    }
    if (checkpoints.isNotEmpty) {
      final recentChecks = checkpoints.length > maxChecks
          ? checkpoints.sublist(checkpoints.length - maxChecks)
          : checkpoints;
      sections.add('Ringkasan jawapan awal: ${recentChecks.join(' | ')}');
    }

    var combined = sections.join('\n');
    if (combined.isEmpty && existingSummary != null && existingSummary.isNotEmpty) {
      combined = existingSummary.trim();
    }
    if (combined.length > maxTotalChars) {
      combined = '${combined.substring(0, maxTotalChars - 3)}...';
    }
    return combined;
  }

  /// Wraps a compacted summary into a clean prompt block for Cloud or Local AI.
  static String buildPromptBlock(String compactedSummary, {required bool isLocal}) {
    final trimmed = compactedSummary.trim();
    if (trimmed.isEmpty) return '';
    if (isLocal) {
      return '[RINGKASAN PERBUALAN AWAL]\n$trimmed\n[TAMAT RINGKASAN]';
    }
    return '[COMPACTED CONVERSATION MEMORY — EARLIER TURNS IN THIS CHAT]\n'
        '$trimmed\n'
        '[END COMPACTED MEMORY — Keep continuity with these earlier points.]';
  }
}
