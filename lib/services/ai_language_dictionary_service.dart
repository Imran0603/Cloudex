import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'backend_gateway_service.dart';

/// Hybrid Cloud + Offline 7-Language Dictionary & Translation Helper for Local AI.
///
/// Covers: Bahasa Melayu (`ms`), English (`en`), Chinese (`zh`), Korean (`ko`),
/// Japanese (`ja`), Thai (`th`), and Arabic (`ar`).
///
/// Storage design:
/// - **Online (0 MB on device):** Calls `POST /api/ai/dictionary` on Cloudflare Worker
///   for accurate live translations, romanization/pronunciation, and definitions.
/// - **Offline (< 25 KB on device):** Uses a compact built-in 7-language phrasebook +
///   auto-caches up to 250 previously looked-up entries in `SharedPreferences` so
///   offline mode works cleanly without consuming megabytes of storage.
class AiLanguageDictionaryService {
  AiLanguageDictionaryService._();
  static final AiLanguageDictionaryService instance =
      AiLanguageDictionaryService._();

  static const _cachePrefsKey = 'cloudex_ai_7lang_dict_cache_v1';
  static const int _maxCachedEntries = 250;

  bool _loaded = false;
  final Map<String, String> _offlineCache = {};

  /// Ultra-lightweight built-in 7-language offline core glossary (< 5 KB).
  static const Map<String, Map<String, String>> _coreGlossary = {
    'terima kasih': {
      'en': 'Thank you',
      'zh': '谢谢 (xièxie)',
      'ko': '감사합니다 (gamsahamnida)',
      'ja': 'ありがとうございます (arigatou gozaimasu)',
      'th': 'ขอบคุณ (khop khun)',
      'ar': 'شكراً (shukran)',
    },
    'apa khabar': {
      'en': 'How are you?',
      'zh': '你好吗？(nǐ hǎo ma?)',
      'ko': '잘 지내세요? (jal jinaeseyo?)',
      'ja': 'お元気ですか？(ogenki desu ka?)',
      'th': 'สบายดีไหม (sabai dee mai)',
      'ar': 'كيف حالك؟ (kayfa haluk?)',
    },
    'selamat pagi': {
      'en': 'Good morning',
      'zh': '早上好 (zǎoshang hǎo)',
      'ko': '좋은 아침이에요 (joheun achimieyo)',
      'ja': 'おはようございます (ohayou gozaimasu)',
      'th': 'อรุณสวัสดิ์ (arun sawat)',
      'ar': 'صباح الخير (sabah al-khayr)',
    },
    'selamat malam': {
      'en': 'Good night',
      'zh': '晚安 (wǎn\'ān)',
      'ko': '안녕히 주무세요 (annyeonghi jumuseyo)',
      'ja': 'おやすみなさい (oyasuminasai)',
      'th': 'ราตรีสวัสดิ์ (ratree sawat)',
      'ar': 'تصبح على خير (tusbih ala khayr)',
    },
    'maaf': {
      'en': 'Sorry / Excuse me',
      'zh': '对不起 (duìbuqǐ)',
      'ko': '죄송합니다 (joesonghamnida)',
      'ja': 'すみません (sumimasen)',
      'th': 'ขอโทษ (kho thot)',
      'ar': 'آسف (aasif)',
    },
    'tolong': {
      'en': 'Please / Help',
      'zh': '请 / 帮忙 (qǐng / bāngmáng)',
      'ko': '도와주세요 (dowajuseyo)',
      'ja': '助けてください (tasukete kudasai)',
      'th': 'ช่วยด้วย / กรุณา (chuay duay)',
      'ar': 'من فضلك / ساعدني (min fadlik)',
    },
    'ya': {
      'en': 'Yes',
      'zh': '是的 (shì de)',
      'ko': '네 (ne)',
      'ja': 'はい (hai)',
      'th': 'ใช่ / ครับ / ค่ะ (chai)',
      'ar': 'نعم (na\'am)',
    },
    'tidak': {
      'en': 'No',
      'zh': '不是 (bù shì)',
      'ko': '아니요 (aniyo)',
      'ja': 'いいえ (iie)',
      'th': 'ไม่ (mai)',
      'ar': 'لا (la)',
    },
  };

  Future<void> _ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cachePrefsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          for (final e in decoded.entries) {
            _offlineCache[e.key.toString()] = e.value.toString();
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _persistCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_cachePrefsKey, jsonEncode(_offlineCache));
    } catch (_) {}
  }

  /// Detects if [prompt] asks for a dictionary lookup or translation across
  /// BM, EN, ZH, KO, JA, TH, or AR.
  static ({String targetLang, String queryText})? detectLanguageRequest(
    String prompt,
  ) {
    final lower = prompt.toLowerCase().trim();
    if (lower.length < 4) return null;

    final hasIntent = RegExp(
      r'\b(terjemah|terjemahkan|translate|maksud|erti|makna|kamus|dictionary|dalam bahasa|bahasa cina|bahasa china|bahasa korea|bahasa jepun|bahasa arab|bahasa thai|bahasa inggeris|bahasa melayu|in chinese|in korean|in japanese|in arabic|in thai|in malay|in english)\b',
    ).hasMatch(lower);
    if (!hasIntent) return null;

    String target = 'ms';
    if (RegExp(r'\b(cina|china|chinese|mandarin|中文)\b').hasMatch(lower)) {
      target = 'zh';
    } else if (RegExp(r'\b(korea|korean|한국어)\b').hasMatch(lower)) {
      target = 'ko';
    } else if (RegExp(r'\b(jepun|japan|japanese|日本語)\b').hasMatch(lower)) {
      target = 'ja';
    } else if (RegExp(r'\b(arab|arabic|العربية)\b').hasMatch(lower)) {
      target = 'ar';
    } else if (RegExp(r'\b(thai|thailand|ภาษาไทย)\b').hasMatch(lower)) {
      target = 'th';
    } else if (RegExp(r'\b(inggeris|english|bi)\b').hasMatch(lower)) {
      target = 'en';
    } else if (RegExp(r'\b(melayu|malay|bm)\b').hasMatch(lower)) {
      target = 'ms';
    }

    // Extract quoted phrase first if present, else clean instruction prefix
    final quoteM = RegExp(r'["“]([^"”]{1,240})["”]').firstMatch(prompt);
    String clean = quoteM?.group(1)?.trim() ?? prompt;
    if (quoteM == null) {
      clean = clean
          .replaceFirst(
            RegExp(
              r'^(tolong\s+|boleh\s+)?(terjemah(?:kan)?|translate|apa\s+maksud|maksud|erti|kamus)\s*(ke\s+bahasa\s+\w+\s*(?:malaysia)?\s*)?(dalam\s+bahasa\s+\w+\s*)?[:\-]?\s*',
              caseSensitive: false,
            ),
            '',
          )
          .replaceAll(
            RegExp(
              r'\s*(ke|dalam|in)\s+(bahasa\s+)?(melayu|malaysia|inggeris|english|cina|china|chinese|mandarin|korea|korean|jepun|japanese|arab|arabic|thai|thailand)\b[?!.]*$',
              caseSensitive: false,
            ),
            '',
          )
          .trim();
    }
    if (clean.isEmpty) return null;
    return (targetLang: target, queryText: clean);
  }

  /// Looks up accurate translation/dictionary info from Cloud Worker (0 MB on device),
  /// falling back automatically to cached entries & built-in offline core glossary.
  Future<String> buildDictionaryContextIfNeeded(String userPrompt) async {
    final req = detectLanguageRequest(userPrompt);
    if (req == null) return '';

    await _ensureLoaded();
    final key = '${req.targetLang}|${req.queryText.toLowerCase()}';

    // 1. Check built-in offline glossary first (0ms)
    final glossaryHit = _coreGlossary[req.queryText.toLowerCase()]?[req.targetLang];
    if (glossaryHit != null) {
      return 'Kamus 7-Bahasa (Tepat): "${req.queryText}" (${req.targetLang.toUpperCase()}) = $glossaryHit';
    }

    // 2. Check local offline cache (0ms, works offline)
    final cached = _offlineCache[key];
    if (cached != null && cached.isNotEmpty) {
      return cached;
    }

    // 3. Query Cloud Worker `/api/ai/dictionary` (0 MB storage on phone!)
    try {
      final baseUrl = BackendGatewayService.instance.cloudflareWorkerUrl
          .replaceAll(RegExp(r'/+$'), '');
      final res = await http
          .post(
            Uri.parse('$baseUrl/api/ai/dictionary'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'text': req.queryText,
              'target': req.targetLang,
            }),
          )
          .timeout(const Duration(seconds: 5));

      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map && decoded['ok'] == true) {
          final translated = (decoded['translated'] ?? '').toString().trim();
          final romanized = (decoded['romanized'] ?? '').toString().trim();
          final definition = (decoded['definition'] ?? '').toString().trim();
          if (translated.isNotEmpty) {
            final buf = StringBuffer(
              'Kamus 7-Bahasa Cloud (Tepat): "${req.queryText}" → [${req.targetLang.toUpperCase()}] $translated',
            );
            if (romanized.isNotEmpty && romanized != translated) {
              buf.write(' (Sebutan: $romanized)');
            }
            if (definition.isNotEmpty) {
              buf.write('\nTakrif: $definition');
            }
            final formatted = buf.toString();
            if (_offlineCache.length >= _maxCachedEntries) {
              _offlineCache.remove(_offlineCache.keys.first);
            }
            _offlineCache[key] = formatted;
            await _persistCache();
            return formatted;
          }
        }
      }
    } catch (_) {
      // Offline — gracefully return empty so Local AI answers with its own weights
    }
    return '';
  }
}
