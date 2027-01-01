/// Lightweight Malaysian Malay chat shortform expander for Local On-Device LLMs.
///
/// Small quantized local models (1B–4B) often misunderstand Malaysian SMS/WhatsApp
/// shorthand (`xtau`, `dh`, `mcm`, `blh`, `xde`, `skrg`, `knp`, `camne`, etc.).
/// Expanding them strictly in the prompt sent to Local AI preserves the user's
/// original chat bubble while dramatically improving comprehension & natural replies.
class MalayShortformNormalizer {
  MalayShortformNormalizer._();

  static const Map<String, String> _dictionary = {
    'xtau': 'tak tahu',
    'xtahu': 'tak tahu',
    'xde': 'tiada',
    'xda': 'tiada',
    'xdk': 'tiada',
    'xnak': 'tak nak',
    'xnk': 'tak nak',
    'xboleh': 'tak boleh',
    'xblh': 'tak boleh',
    'xpe': 'tak apa',
    'xpa': 'tak apa',
    'xpayah': 'tak payah',
    'xpyh': 'tak payah',
    'xsuka': 'tak suka',
    'xfaham': 'tak faham',
    'xfhm': 'tak faham',
    'xphm': 'tak faham',
    'xjadi': 'tak jadi',
    'xjd': 'tak jadi',
    'xkan': 'takkan',
    'xkn': 'takkan',
    'xberapa': 'tak berapa',
    'xbrp': 'tak berapa',
    'x': 'tak',
    'tk': 'tak',
    'xdehal': 'tiada masalah',
    'dh': 'dah',
    'blh': 'boleh',
    'bleh': 'boleh',
    'bolh': 'boleh',
    'mcm': 'macam',
    'mcam': 'macam',
    'camne': 'macam mana',
    'cmne': 'macam mana',
    'cmna': 'macam mana',
    'camna': 'macam mana',
    'cane': 'macam mana',
    'nk': 'nak',
    'yg': 'yang',
    'yng': 'yang',
    'dgn': 'dengan',
    'ngan': 'dengan',
    'ngn': 'dengan',
    'skrg': 'sekarang',
    'skg': 'sekarang',
    'skang': 'sekarang',
    'knp': 'kenapa',
    'knpa': 'kenapa',
    'nape': 'kenapa',
    'napa': 'kenapa',
    'sbb': 'sebab',
    'sbab': 'sebab',
    'sbbtu': 'sebab itu',
    'tgh': 'tengah',
    'kt': 'dekat',
    'kat': 'dekat',
    'org': 'orang',
    'orng': 'orang',
    'sy': 'saya',
    'sye': 'saya',
    'aq': 'aku',
    'ak': 'aku',
    'ko': 'kau',
    'hg': 'kau',
    'hang': 'kau',
    'awk': 'awak',
    'je': 'sahaja',
    'jer': 'sahaja',
    'ja': 'sahaja',
    'lg': 'lagi',
    'lgi': 'lagi',
    'tp': 'tapi',
    'tpi': 'tapi',
    'klu': 'kalau',
    'klo': 'kalau',
    'klau': 'kalau',
    'sgt': 'sangat',
    'sgat': 'sangat',
    'utk': 'untuk',
    'untk': 'untuk',
    'dr': 'dari',
    'drp': 'daripada',
    'drpd': 'daripada',
    'dlm': 'dalam',
    'pd': 'pada',
    'bgtau': 'bagitahu',
    'bgthu': 'bagitahu',
    'bgtahu': 'bagitahu',
    'tlg': 'tolong',
    'tlng': 'tolong',
    'bkn': 'bukan',
    'bkan': 'bukan',
    'mmg': 'memang',
    'mmng': 'memang',
    'ptg': 'petang',
    'mlm': 'malam',
    'pg': 'pagi',
    'smlm': 'semalam',
    'sblum': 'sebelum',
    'sblm': 'sebelum',
    'slps': 'selepas',
    'lps': 'lepas',
    'pstu': 'lepas itu',
    'pastu': 'lepas itu',
    'brg': 'barang',
    'bnyk': 'banyak',
    'byk': 'banyak',
    'skit': 'sikit',
    'tgk': 'tengok',
    'tngk': 'tengok',
    'dgr': 'dengar',
    'ckp': 'cakap',
    'mkn': 'makan',
    'mnm': 'minum',
    'tdr': 'tidur',
    'jln': 'jalan',
    'krja': 'kerja',
    'keje': 'kerja',
    'sklh': 'sekolah',
    'knl': 'kenal',
    'phm': 'faham',
    'fhm': 'faham',
    'ingt': 'ingat',
    'prlu': 'perlu',
    'wtpe': 'buat apa',
    'buatpe': 'buat apa',
    'ape': 'apa',
    'apahal': 'apa hal',
    'bg': 'bagi',
    'bgi': 'bagi',
    'jd': 'jadi',
    'jdi': 'jadi',
    'dtg': 'datang',
    'dtng': 'datang',
    'blk': 'balik',
    'blik': 'balik',
    'smpai': 'sampai',
    'smpy': 'sampai',
    'bwh': 'bawah',
    'ats': 'atas',
    'dpn': 'depan',
    'blkg': 'belakang',
    'hr': 'hari',
    'hri': 'hari',
    'bln': 'bulan',
    'thn': 'tahun',
    'mggu': 'minggu',
    'ws': 'WhatsApp',
    'tq': 'terima kasih',
    'tqs': 'terima kasih',
    'thx': 'terima kasih',
    'pls': 'tolong',
    'plz': 'tolong',
    'baca': 'baca',
    'ringkas': 'ringkasan',
    'ni': 'ini',
    'tu': 'itu',
  };

  /// Expands Malaysian chat shortforms into clear Bahasa Melayu while preserving
  /// punctuation, numbers, URLs, and code blocks.
  static String expandForLocalAi(String input) {
    if (input.trim().isEmpty) return input;
    return input.replaceAllMapped(RegExp(r'\b([A-Za-z]+)\b'), (m) {
      final raw = m.group(1)!;
      final lower = raw.toLowerCase();
      final replacement = _dictionary[lower];
      if (replacement == null) return raw;
      // Preserve initial capitalization
      if (raw[0] == raw[0].toUpperCase() && raw[0] != raw[0].toLowerCase()) {
        return replacement[0].toUpperCase() + replacement.substring(1);
      }
      return replacement;
    });
  }

  /// Cleans common Indonesian slips and leaked reasoning tags from small Local AI
  /// replies so output reads like natural Malaysian Malay.
  static String polishLocalAiReply(String reply) {
    if (reply.trim().isEmpty) return reply;
    var out = reply
        // Strip leaked <think>...</think> blocks from Qwen/DeepSeek local models
        .replaceAll(RegExp(r'<think>[\s\S]*?</think>', caseSensitive: false), '')
        .replaceAll(RegExp(r'</?think>', caseSensitive: false), '')
        .trim();

    // Only polish Malay-leaning prose outside fenced code blocks
    final parts = out.split('```');
    for (int i = 0; i < parts.length; i += 2) {
      parts[i] = parts[i]
          .replaceAll(RegExp(r'\bAnda\b'), 'Awak')
          .replaceAll(RegExp(r'\banda\b'), 'awak')
          .replaceAll(RegExp(r'\bBisa\b'), 'Boleh')
          .replaceAll(RegExp(r'\bbisa\b'), 'boleh')
          .replaceAll(RegExp(r'\bGimana\b'), 'Macam mana')
          .replaceAll(RegExp(r'\bgimana\b'), 'macam mana')
          .replaceAll(RegExp(r'\bNggak\b|\bGak\b'), 'Tak')
          .replaceAll(RegExp(r'\bnggak\b|\bgak\b'), 'tak')
          .replaceAll(RegExp(r'\bbanget\b'), 'sangat')
          .replaceAll(RegExp(r'\bmembutuhkan\b'), 'perlukan')
          .replaceAll(RegExp(r'\bberbicara\b'), 'bercakap')
          .replaceAll(RegExp(r'\bmenghafaskan\b'), 'memahami')
          // Fix awkward AI forced-translations of standard English tech terms (DBP/industry usage)
          .replaceAll(
            RegExp(r'\bantara\s?muka\s+pengaturcaraan\s+aplikasi\b', caseSensitive: false),
            'API',
          )
          .replaceAll(
            RegExp(r'\bpepijat\s+perisian\b', caseSensitive: false),
            'bug',
          )
          .replaceAll(
            RegExp(r'\bpepijat\s+kod\b', caseSensitive: false),
            'bug kod',
          )
          .replaceAll(
            RegExp(r'\bawan\s+pengkomputeran\b', caseSensitive: false),
            'cloud computing',
          )
          .replaceAll(
            RegExp(r'\brangka\s+kerja\s+perisian\b', caseSensitive: false),
            'framework',
          )
          // Politeness & hallucination guard: never insult the user
          .replaceAll(
            RegExp(r'^\s*(tolol|goblok|bego|bodoh)[,!\s?]*', caseSensitive: false),
            'Maaf, ',
          )
          .replaceAll(
            RegExp(r'\b(tolol|goblok|bego)\b', caseSensitive: false),
            'maaf',
          )
          .replaceAll(
            RegExp(r'\bkeperluan\s+keamalan\b', caseSensitive: false),
            'privasi',
          );
    }
    return parts.join('```').trim();
  }

  /// Smart extractive snippet selector for long PDFs/documents on Local AI.
  /// Always keeps the opening paragraph (title/context) and appends the highest
  /// keyword-matching paragraphs for the user's question within [maxChars].
  static String extractRelevantSnippet(
    String fullDoc,
    String query, {
    int maxChars = 2400,
  }) {
    final trimmed = fullDoc.trim();
    if (trimmed.length <= maxChars) return trimmed;

    final paragraphs = trimmed
        .split(RegExp(r'\n{2,}'))
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    if (paragraphs.length <= 2) {
      return '${trimmed.substring(0, maxChars)}\n...[dipendekkan]';
    }

    final queryTokens = query
        .toLowerCase()
        .split(RegExp(r'[^a-z0-9]+'))
        .where((t) => t.length >= 3)
        .toSet();

    final scored = <({int index, int score, String text})>[];
    for (int i = 0; i < paragraphs.length; i++) {
      final lower = paragraphs[i].toLowerCase();
      int score = 0;
      for (final tok in queryTokens) {
        if (lower.contains(tok)) score += 2;
      }
      scored.add((index: i, score: score, text: paragraphs[i]));
    }
    scored.sort((a, b) {
      final cmp = b.score.compareTo(a.score);
      return cmp != 0 ? cmp : a.index.compareTo(b.index);
    });

    final chosen = <int, String>{};
    int used = 0;

    // 1. Always include highest-scoring matching paragraphs first
    for (final item in scored) {
      if (item.score <= 0) break;
      final remaining = maxChars - used - (chosen.isEmpty ? 0 : 2);
      if (remaining < 80) break;
      final piece = item.text.length > remaining
          ? '${item.text.substring(0, remaining)}...'
          : item.text;
      chosen[item.index] = piece;
      used += piece.length + (chosen.length > 1 ? 2 : 0);
      if (used >= maxChars * 0.92) break;
    }

    // 2. Include intro context (paragraph 0) if space allows, capped so it never crowds out matches
    if (!chosen.containsKey(0) && used < maxChars * 0.85) {
      final introBudget = (maxChars - used - (chosen.isEmpty ? 0 : 2))
          .clamp(0, chosen.isEmpty ? maxChars : (maxChars ~/ 3));
      if (introBudget >= 60) {
        final p0 = paragraphs[0];
        chosen[0] = p0.length > introBudget
            ? '${p0.substring(0, introBudget)}...'
            : p0;
        used += chosen[0]!.length + (chosen.length > 1 ? 2 : 0);
      }
    }

    // 3. Fill any remaining budget with next best paragraphs
    if (chosen.isEmpty) {
      return '${trimmed.substring(0, maxChars)}\n...[dipendekkan]';
    }
    final orderedKeys = chosen.keys.toList()..sort();
    final result = orderedKeys.map((i) => chosen[i]!).join('\n\n');
    return result.length > maxChars
        ? '${result.substring(0, maxChars)}\n...[dipendekkan]'
        : result;
  }
}
