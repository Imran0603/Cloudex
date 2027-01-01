import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:cloudex/services/ai_agent_timer_service.dart';
import 'package:cloudex/services/ai_apk_factory_service.dart';
import 'package:cloudex/services/ai_chat_sessions_service.dart';
import 'package:cloudex/services/ai_context_compactor_service.dart';
import 'package:cloudex/services/ai_document_export_service.dart';
import 'package:cloudex/services/ai_image_gen_service.dart';
import 'package:cloudex/services/ai_language_dictionary_service.dart';
import 'package:cloudex/services/ai_recursive_self_improvement_service.dart';
import 'package:cloudex/services/ai_tool_ecosystem_service.dart';
import 'package:cloudex/services/ai_web_builder_service.dart';
import 'package:cloudex/services/ai_web_search_service.dart';
import 'package:cloudex/services/cloudex_ai_app_agent.dart';
import 'package:cloudex/services/local_ai_model_store.dart';
import 'package:cloudex/services/local_document_text_extractor.dart';
import 'package:cloudex/services/local_neural_tts_service.dart';
import 'package:cloudex/services/malay_shortform_normalizer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Minimal valid 1x1 red PNG image for testing real image embedding into PDF & DOCX.
final Uint8List _samplePng1x1 = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('1. Malay Shortform, Polisher & Extractive PDF RAG (Real Data)', () {
    test('expands Malaysian Malay shortforms accurately without breaking words', () {
      final expanded = MalayShortformNormalizer.expandForLocalAi(
        'bro xtau knp fail ni x blh bukak, tlg bgtau skrg camne nk settle',
      );
      final lower = expanded.toLowerCase();
      expect(lower, contains('tak tahu'));
      expect(lower, contains('kenapa'));
      expect(lower, contains('boleh'));
      expect(lower, contains('tolong'));
      expect(lower, contains('sekarang'));
      expect(lower, contains('macam mana'));
      expect(lower, contains('nak'));
    });

    test('polishes Local AI replies: strips <think> & converts Indonesianisms to BM', () {
      final raw =
          '<think>internal reasoning here</think>Halo, Anda bisa menggunakan fitur ini untuk berbicara dengan AI. Ngapain bingung, nggak susah kok.';
      final polished = MalayShortformNormalizer.polishLocalAiReply(raw);
      expect(polished, isNot(contains('<think>')));
      expect(polished, isNot(contains('internal reasoning')));
      expect(polished.toLowerCase(), isNot(contains('anda')));
      expect(polished.toLowerCase(), isNot(contains('bisa')));
      expect(polished.toLowerCase(), isNot(contains('nggak')));
      expect(polished.toLowerCase(), contains('boleh'));
    });

    test('extractRelevantSnippet finds exact relevant section in long multi-page PDF', () {
      final doc = [
        'Bab 1: Pengenalan sejarah syarikat dan latar belakang operasi tahun 2020 hingga 2023. ' * 20,
        'Bab 2: Polisi Cuti Tahunan Pekerja — Pekerja tetap layak mendapat 18 hari cuti tahunan dan 14 hari cuti sakit berbayar.',
        'Bab 3: Garis panduan keselamatan pejabat dan parkir kenderaan di tingkat bawah tanah. ' * 20,
      ].join('\n\n');

      final snippet = MalayShortformNormalizer.extractRelevantSnippet(
        doc,
        'berapa hari cuti tahunan pekerja tetap?',
        maxChars: 500,
      );
      expect(snippet, contains('18 hari cuti tahunan'));
      expect(snippet.length, lessThanOrEqualTo(520));
    });
  });

  group('2. Automatic Rolling Chat Context Compactor (20-Turn Simulation)', () {
    test('compacts long 20-turn chat while preserving goals, facts, RM budget, and files', () {
      final turns = <Map<String, String>>[
        {'role': 'user', 'text': 'Nama saya Imran. Saya nak bina projek CloudeX v2 dengan bajet RM1200.'},
        {'role': 'assistant', 'text': 'Baik Imran! Kita boleh rancang projek CloudeX v2 dalam bajet RM1200.'},
        for (int i = 1; i <= 8; i++) ...[
          {'role': 'user', 'text': 'Langkah $i: semak modul ke-$i dan pastikan tiada bug.'},
          {'role': 'assistant', 'text': 'Modul ke-$i telah disemak dan berfungsi dengan stabil.'},
        ],
        {'role': 'user', 'text': 'Tolong rujuk fail bajet_2026.pdf dan jana pelan_kerja.docx'},
        {'role': 'assistant', 'text': 'Siap!\n```file:pelan_kerja.docx\n# Pelan Kerja\nIsi\n```'},
      ];

      final localSummary = AiContextCompactorService.compactOlderTurns(
        olderTurns: turns,
        compactForLocal: true,
      );
      expect(localSummary.length, lessThanOrEqualTo(540));
      expect(localSummary, contains('bajet_2026.pdf'));
      expect(localSummary, contains('pelan_kerja.docx'));

      final cloudSummary = AiContextCompactorService.compactOlderTurns(
        olderTurns: turns,
        compactForLocal: false,
      );
      expect(cloudSummary.length, lessThanOrEqualTo(1450));
      expect(cloudSummary, contains('Imran'));
      expect(cloudSummary, contains('RM1200'));
    });
  });

  group('3. 140+ AI Tools Ecosystem — Real User Prompt Execution', () {
    test('catalog has >= 140 tools and executes offline deterministic skills accurately', () async {
      final svc = AiToolEcosystemService.instance;
      await svc.ensureLoaded();
      expect(svc.allTools.length, greaterThanOrEqualTo(140));

      // BMI calculation (3-letter keyword!)
      final bmiRes = await svc.resolveAndRunToolForPrompt('kira bmi berat 72 kg tinggi 175 cm');
      expect(bmiRes, isNotNull, reason: 'BMI tool must trigger');
      expect(bmiRes!.contextOutput, contains('23.5'));

      // Percentage / discount
      final pctRes = await svc.resolveAndRunToolForPrompt('kira diskaun 20% dari 250');
      expect(pctRes, isNotNull, reason: 'Percentage tool must trigger');
      expect(pctRes!.contextOutput, contains('50'));

      // SHA-256 hash
      final shaRes = await svc.resolveAndRunToolForPrompt('jana sha256 untuk hello');
      expect(shaRes, isNotNull, reason: 'SHA-256 tool must trigger');
      expect(shaRes!.contextOutput.toLowerCase(), contains('sha-256'));

      // UUID v4 (4-letter keyword!)
      final uuidRes = await svc.resolveAndRunToolForPrompt('jana uuid baru');
      expect(uuidRes, isNotNull, reason: 'UUID tool must trigger');
      expect(
        RegExp(r'[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}')
            .hasMatch(uuidRes!.contextOutput),
        isTrue,
      );

      // Secure Password
      final pwRes = await svc.resolveAndRunToolForPrompt('jana kata laluan selamat');
      expect(pwRes, isNotNull, reason: 'Password generator must trigger');

      // HEX to RGB
      final hexRes = await svc.resolveAndRunToolForPrompt('tukar kod warna #0A84FF ke rgb');
      expect(hexRes, isNotNull, reason: 'HEX/RGB tool must trigger');
      expect(hexRes!.contextOutput, contains('rgb(10, 132, 255)'));

      // QR Code
      final qrRes = await svc.resolveAndRunToolForPrompt('buat qr code https://cloudex.bytex.work');
      expect(qrRes, isNotNull, reason: 'QR Code tool must trigger');
      expect(qrRes!.mediaCards, isNotEmpty);
    });

    test('DevOps & Cloud CLI skills trigger and return exact copy-paste commands', () async {
      final svc = AiToolEcosystemService.instance;
      await svc.ensureLoaded();

      final cfRes = await svc.resolveAndRunToolForPrompt('cara deploy cloudflare worker guna wrangler');
      expect(cfRes, isNotNull, reason: 'Cloudflare DevOps skill must trigger');
      expect(cfRes!.contextOutput, contains('npx wrangler deploy'));

      final fbRes = await svc.resolveAndRunToolForPrompt('bagi command firebase deploy firestore rules');
      expect(fbRes, isNotNull, reason: 'Firebase CLI skill must trigger');
      expect(fbRes!.contextOutput, contains('firebase-tools@latest deploy'));

      final flRes = await svc.resolveAndRunToolForPrompt('arahan flutter build apk dan adb logcat');
      expect(flRes, isNotNull, reason: 'Flutter/ADB CLI skill must trigger');
      expect(flRes!.contextOutput, contains('flutter build apk'));

      final dkRes = await svc.resolveAndRunToolForPrompt('command docker compose dan nginx');
      expect(dkRes, isNotNull, reason: 'Linux/Docker skill must trigger');
      expect(dkRes!.contextOutput, contains('docker compose'));

      final secRes = await svc.resolveAndRunToolForPrompt('buat audit keselamatan owasp untuk sql injection');
      expect(secRes, isNotNull, reason: 'OWASP Security Audit skill must trigger');
      expect(secRes!.contextOutput, contains('OWASP'));
    });

    test('1-Paste Custom Skill Installer parses SKILL.md and activates it immediately', () async {
      final svc = AiToolEcosystemService.instance;
      await svc.ensureLoaded();

      const sampleSkillMd = '''
---
name: Resipi Chef Malaysia
description: Pakar mencadangkan resipi masakan Malaysia lengkap dengan sukatan tepat.
---
Apabila pengguna tanya tentang resipi, senaraikan bahan dengan gram/sudu, langkah bernombor, dan anggaran masa memasak.
''';

      final installed = await svc.tryInstallSkillFromChat(
        prompt: 'pasang skill ini',
        attachedFileName: 'resipi_chef.SKILL.md',
        attachedFileText: sampleSkillMd,
      );
      expect(installed, isNotNull);
      expect(installed!.name, equals('Resipi Chef Malaysia'));
      expect(installed.installed, isTrue);

      final exec = await svc.resolveAndRunToolForPrompt('guna resipi chef malaysia untuk nasi lemak');
      expect(exec, isNotNull, reason: 'Newly installed custom skill must execute on matching prompt');
      expect(exec!.tool.id, equals(installed.id));
    });
  });

  group('4. Universal Document Export (PDF + DOCX with Real Embedded PNG Charts)', () {
    test('PDF embeds real PNG image bytes as valid XObject alongside tables', () {
      final md = '''
# Laporan Jualan Suku 1

| Bulan | Jualan (RM) |
| --- | --- |
| Jan | 12000 |
| Feb | 15500 |
| Mac | 19800 |
''';
      final pdfBytes = AiDocumentExportService.buildPdfBytes(
        title: 'Laporan Jualan',
        markdownContent: md,
        images: [
          AiExportEmbeddedImage(
            pngBytes: _samplePng1x1,
            widthPx: 1,
            heightPx: 1,
            caption: 'Graf Jualan S1',
          ),
        ],
      );
      final text = latin1.decode(pdfBytes);
      expect(text, startsWith('%PDF-1.4'));
      expect(text, contains('/Subtype /Image'));
      expect(text, contains('%%EOF'));
    });

    test('DOCX embeds real PNG image inside word/media/image1.png and word/document.xml', () {
      final docxBytes = AiDocumentExportService.buildDocxBytes(
        title: 'Cadangan Projek',
        markdownContent: '# Ringkasan\n- Sasaran 1\n- Sasaran 2',
        images: [
          AiExportEmbeddedImage(
            pngBytes: _samplePng1x1,
            widthPx: 1,
            heightPx: 1,
            caption: 'Carta Alir',
          ),
        ],
      );
      final archive = ZipDecoder().decodeBytes(docxBytes);
      final names = archive.files.map((f) => f.name).toSet();
      expect(names, contains('word/document.xml'));
      expect(names, contains('word/media/image1.png'));
    });
  });

  group('5. Creative 3D/2D/Video/Game Studio & APK Factory Detection', () {
    test('detects all studio modes and generates specialized instructions', () {
      expect(AiWebBuilderService.isWebBuilderPrompt('buat adegan 3d three.js sistem suria'), isTrue);
      expect(AiWebBuilderService.buildStudioSystemInstruction('buat adegan 3d three.js'), contains('three@0.170.0'));

      expect(AiWebBuilderService.isWebBuilderPrompt('buat game 2d flappy bird'), isTrue);
      expect(AiWebBuilderService.buildStudioSystemInstruction('buat game 2d flappy bird'), contains('60fps'));

      expect(AiWebBuilderService.isWebBuilderPrompt('buat video animasi promo 9:16'), isTrue);
      expect(AiWebBuilderService.buildStudioSystemInstruction('buat video animasi promo'), contains('MediaRecorder'));

      expect(AiWebBuilderService.isWebBuilderPrompt('buat shader glsl fractal'), isTrue);
      expect(AiWebBuilderService.isWebBuilderPrompt('reka logo svg moden'), isTrue);
      expect(AiWebBuilderService.isWebBuilderPrompt('bina slide pembentangan 16:9'), isTrue);
      expect(AiWebBuilderService.isWebBuilderPrompt('buat beatmaker drum machine'), isTrue);

      expect(AiWebBuilderService.isWebBuilderPrompt('cuaca hari ni hujan ke?'), isFalse);
      expect(AiApkFactoryService.isApkBuilderPrompt('apa khabar hari ni?'), isFalse);
      expect(AiApkFactoryService.isApkBuilderPrompt('bina apk android kalkulator'), isTrue);
    });
  });

  group('6. 14 Male & Female Offline Neural Voices (7 Languages)', () {
    test('every one of 7 languages has both Female and Male neural voice specs', () {
      const langs = ['ms', 'en', 'zh', 'ko', 'ja', 'th', 'ar'];
      expect(LocalNeuralTtsService.catalog.length, equals(14));
      for (final lang in langs) {
        final forLang = LocalNeuralTtsService.voicesForLanguage(lang);
        expect(forLang.length, equals(2), reason: '$lang must have 2 voices');
        expect(forLang.any((v) => v.gender == NeuralVoiceGender.female), isTrue);
        expect(forLang.any((v) => v.gender == NeuralVoiceGender.male), isTrue);
        for (final v in forLang) {
          expect(v.archiveUrl, startsWith('https://'));
          expect(v.archiveUrl, endsWith('.tar.bz2'));
        }
      }
    });
  });

  group('7. Multi-Session Chat Persistence & Compaction', () {
    test('creates, switches, compacts, pins, and deletes sessions cleanly', () async {
      final svc = AiChatSessionsService.instance;
      await svc.ensureLoaded();
      final s1 = await svc.createNewSession();
      await svc.updateActiveSessionMeta(firstUserPrompt: 'Projek A', messageCount: 12);
      await svc.saveActiveCompactedSummary('Topik: Projek A | Bajet RM500');
      expect(svc.getActiveCompactedSummary(), contains('Projek A'));

      final s2 = await svc.createNewSession();
      expect(svc.activeSessionId, equals(s2));
      expect(svc.getActiveCompactedSummary(), isEmpty);

      await svc.selectSession(s1);
      expect(svc.getActiveCompactedSummary(), contains('RM500'));

      await svc.togglePin(s1);
      expect(svc.sessions.first.id, equals(s1));

      await svc.deleteSession(s1);
      expect(svc.sessions.any((s) => s.id == s1), isFalse);
    });
  });

  group('8. Recursive Self-Improvement (RSI) Rubric & Quality Audit', () {
    test('penalizes Indonesianisms in Malay replies and triggers refinement', () async {
      final rsi = AiRecursiveSelfImprovementService.instance;
      await rsi.ensureLoaded();

      final badEval = rsi.evaluateReply(
        userPrompt: 'macam mana nak buat laporan projek?',
        reply: 'Halo Anda bisa menggunakan fitur ini untuk berbicara dengan sistem.',
        hasGroundedContext: false,
        isMalayPrompt: true,
      );
      final goodEval = rsi.evaluateReply(
        userPrompt: 'macam mana nak buat laporan projek?',
        reply: 'Awak boleh mula dengan tajuk, objektif, dan jadual kerja yang jelas.',
        hasGroundedContext: false,
        isMalayPrompt: true,
      );
      expect(badEval.overallScore, lessThan(goodEval.overallScore));
    });
  });

  group('9. Live Web Search Auto-Trigger', () {
    test('triggers on live news/prices/weather and stays quiet on pure math/chat', () {
      expect(AiWebSearchService.shouldAutoSearch('berita terkini malaysia hari ini'), isTrue);
      expect(AiWebSearchService.shouldAutoSearch('harga bitcoin usd sekarang'), isTrue);
      expect(AiWebSearchService.shouldAutoSearch('apa khabar'), isFalse);
    });
  });

  group('10. 7-Language Hybrid Dictionary', () {
    test('resolves offline dictionary lookup cleanly without crashing', () async {
      final dict = AiLanguageDictionaryService.instance;
      final ctx = await dict.buildDictionaryContextIfNeeded('terjemah terima kasih ke bahasa jepun');
      expect(ctx, isA<String>());
    });
  });

  group('11. CloudeX Full-App AI Agent Action Tag Parser', () {
    test('strips [[CX_ACTION:...]] control tags cleanly from user-facing replies', () {
      const raw = 'Baik, saya dah tambah tugasan! [[CX_ACTION:create_task|Hantar Laporan]] [[CX_ACTION:music_pause]]';
      final stripped = CloudexAiAppAgent.stripActionTags(raw);
      expect(stripped, equals('Baik, saya dah tambah tugasan!'));
      expect(stripped, isNot(contains('CX_ACTION')));
    });
  });

  group('12. Text-to-Image Prompt Detection', () {
    test('detects image generation requests and avoids false triggers', () {
      expect(AiImageGenService.extractImagePrompt('lukis gambar kucing memakai baju melayu'), isNotNull);
      expect(AiImageGenService.extractImagePrompt('tolong semak pdf ni'), isNull);
    });
  });

  group('13. On-Device Local AI Model Store Catalog Integrity', () {
    test('catalog contains valid models including multimodal vision models', () {
      expect(LocalAiModelStore.catalog.length, greaterThanOrEqualTo(15));
      expect(
        LocalAiModelStore.catalog.any(
          (m) => m.capabilities.any((c) => c.toLowerCase().contains('vision')),
        ),
        isTrue,
      );
      for (final m in LocalAiModelStore.catalog) {
        expect(m.id.trim(), isNotEmpty);
        expect(m.name.trim(), isNotEmpty);
        expect(m.minRamLabel.trim(), isNotEmpty);
      }
    });
  });

  group('14. Offline Document Extractor (Real DOCX Round-Trip)', () {
    test('extracts exact text back out of a real generated DOCX binary', () {
      final docxBytes = AiDocumentExportService.buildDocxBytes(
        title: 'Minit Mesyuarat',
        markdownContent: '# Keputusan Utama\nPelancaran CloudeX dijadualkan pada 15 Mei.',
      );
      expect(LocalDocumentTextExtractor.isSupportedDocument('minit.docx'), isTrue);
      final extracted = LocalDocumentTextExtractor.extractText(docxBytes, 'minit.docx');
      expect(extracted, contains('Pelancaran CloudeX dijadualkan pada 15 Mei'));
    });
  });

  group('15. Design UI/UX & Zero AI-Slop Skill', () {
    test('triggers design_ui_antislop skill and injects Anti-Slop directive in Studio', () async {
      final svc = AiToolEcosystemService.instance;
      await svc.ensureLoaded();
      final res = await svc.resolveAndRunToolForPrompt('tolong design ui dashboard moden tanpa ai slop');
      expect(res, isNotNull);
      expect(res!.tool.id, equals('design_ui_antislop'));
      expect(res.contextOutput, contains('WCAG'));

      final studioInst = AiWebBuilderService.buildStudioSystemInstruction('buat web dashboard jualan');
      expect(studioInst, contains('ANTI-SLOP'));
    });
  });

  group('16. Advanced Voice & Multi-Language Detection (7 Langs + Jawi + Manglish)', () {
    test('accurately classifies short BM greetings, Manglish, Jawi, Arabic, JA, ZH, KO, TH, EN', () {
      expect(LocalNeuralTtsService.detectLanguage('Selamat pagi'), equals('ms'));
      expect(LocalNeuralTtsService.detectLanguage('Terima kasih banyak'), equals('ms'));
      expect(LocalNeuralTtsService.detectLanguage('tolong deploy API server ni ke cloudflare'), equals('ms'));
      expect(LocalNeuralTtsService.detectLanguage('ساي سوك ماكن ناسي لمق چمڤور'), equals('ms')); // Jawi
      expect(LocalNeuralTtsService.detectLanguage('مرحبا كيف حالك اليوم'), equals('ar'));
      expect(LocalNeuralTtsService.detectLanguage('こんにちは世界'), equals('ja'));
      expect(LocalNeuralTtsService.detectLanguage('你好世界'), equals('zh'));
      expect(LocalNeuralTtsService.detectLanguage('안녕하세요 반갑습니다'), equals('ko'));
      expect(LocalNeuralTtsService.detectLanguage('สวัสดีครับ'), equals('th'));
      expect(LocalNeuralTtsService.detectLanguage('Please summarize this document clearly'), equals('en'));
    });
  });

  group('17. Kamus Dewan (DBP) Malay & Zero Forced Tech Translations', () {
    test('replaces awkward forced translations back to standard English tech terms', () {
      const raw = 'Sistem ini membaiki pepijat perisian pada antaramuka pengaturcaraan aplikasi dan awan pengkomputeran serta rangka kerja perisian.';
      final polished = MalayShortformNormalizer.polishLocalAiReply(raw);
      expect(polished, contains('bug'));
      expect(polished, contains('API'));
      expect(polished, contains('cloud computing'));
      expect(polished, contains('framework'));
    });
  });

  group('18. Autonomous AI Agent Background Timer & Check-Back', () {
    test('parses natural BM/EN timer prompts, AI action tags, and executes real callback', () async {
      final parsed = AiAgentTimerService.parseTimerRequest(
        'set timer 30 saat untuk semak https://cloudex.bytex.work/api/ota/version',
      );
      expect(parsed, isNotNull);
      expect(parsed!.duration.inSeconds, equals(30));
      expect(parsed.url, equals('https://cloudex.bytex.work/api/ota/version'));

      final fromTag = AiAgentTimerService.parseActionTag(
        'Baik saya tunggu dulu. [[CX_ACTION:agent_timer|15|Semak status build APK]]',
      );
      expect(fromTag, isNotNull);
      expect(fromTag!.duration.inSeconds, equals(15));
      expect(fromTag.task, equals('Semak status build APK'));

      String? receivedReport;
      AiAgentTimerService.instance.scheduleTimer(
        duration: const Duration(milliseconds: 60),
        taskDescription: 'Semak tugasan latar belakang',
        onCompleted: (job, report) async {
          receivedReport = report;
        },
      );
      await Future.delayed(const Duration(milliseconds: 160));
      expect(receivedReport, isNotNull);
      expect(receivedReport, contains('Semak tugasan latar belakang'));
    });
  });

  group('19. All 150+ Skills Activation Verification (Zero Silent Null Drops)', () {
    test('catalog has >= 150 skills and non-switch skills now activate cleanly', () async {
      final svc = AiToolEcosystemService.instance;
      await svc.ensureLoaded();
      expect(svc.allTools.length, greaterThanOrEqualTo(150));

      for (final prompt in [
        'tolong buat minit mesyuarat projek mingguan',
        'tulis sop langkah kerja onboarding staf baru',
        'kira zakat pendapatan dan kwsp saya',
        'buat rangka karangan tentang teknologi hijau',
        'bina peta minda bab 3 biologi',
      ]) {
        final res = await svc.resolveAndRunToolForPrompt(prompt);
        expect(res, isNotNull, reason: 'Skill must activate for: $prompt');
        expect(res!.contextOutput.trim(), isNotEmpty);
      }
    });
  });

  group('20. Polyglot Coding & All Programming Languages Mastery', () {
    test('activates coding, debugging & backend skills across languages', () async {
      final svc = AiToolEcosystemService.instance;
      await svc.ensureLoaded();

      final pyRes = await svc.resolveAndRunToolForPrompt('tolong tulis kod python untuk baca csv');
      expect(pyRes, isNotNull);
      expect(pyRes!.tool.id, equals('polyglot_coding_master'));
      expect(pyRes.contextOutput, contains('python3'));

      final rustRes = await svc.resolveAndRunToolForPrompt('buat kod rust untuk web server laju');
      expect(rustRes, isNotNull);
      expect(rustRes!.contextOutput, contains('cargo run'));

      final dbgRes = await svc.resolveAndRunToolForPrompt('tolong debug stack trace exception ini');
      expect(dbgRes, isNotNull);
      expect(dbgRes!.tool.id, equals('code_debugger_fixer'));

      final apiRes = await svc.resolveAndRunToolForPrompt('bina backend rest api guna fastapi');
      expect(apiRes, isNotNull);
      expect(apiRes!.tool.id, equals('fullstack_api_builder'));
    });
  });

  group('21. Real PDF Readability & CID-Font Gibberish OCR Fallback', () {
    test('rejects CID-font PDF gibberish so Android OCR runs, accepts real text', () {
      expect(LocalDocumentTextExtractor.looksLikeReadableText(''), isFalse);
      expect(LocalDocumentTextExtractor.looksLikeReadableText('!@# \$%^ &*() 12 34'), isFalse);
      expect(LocalDocumentTextExtractor.looksLikeReadableText('### %%% /// 0x01 0x02'), isFalse);
      expect(
        LocalDocumentTextExtractor.looksLikeReadableText(
          'Laporan Kewangan Suku Pertama 2026 menunjukkan peningkatan jualan sebanyak 25 peratus.',
        ),
        isTrue,
      );
      expect(
        LocalDocumentTextExtractor.looksLikeReadableText(
          'これは日本語のテストドキュメントです。すべての文字が正しく読み取れます。',
        ),
        isTrue,
      );
    });
  });

  group('22. Real User Screenshot Regression Suite (9 Screenshots)', () {
    test('never spams web search on location/skills/3D prompts, cleans rude Local AI output, and never echoes assistant insults', () {
      // Screenshots 1 & 2: GPS/location & self-skill questions must NEVER trigger web search
      expect(AiWebSearchService.shouldAutoSearch('kau boleh akses location aku?'), isFalse);
      expect(AiWebSearchService.shouldAutoSearch('can you see my location?'), isFalse);
      expect(AiWebSearchService.shouldAutoSearch('cari skills yang ada'), isFalse);

      // Screenshot 6: "buat 3d box je" must trigger 3D Studio Builder and NOT web search
      expect(AiWebBuilderService.isWebBuilderPrompt('buat 3d box je..aku nak test 3d je'), isTrue);
      expect(AiWebSearchService.shouldAutoSearch('buat 3d box je..aku nak test 3d je'), isFalse);

      // Screenshot 4: Local AI must NEVER insult the user ("Tolol") or output "keperluan keamalan"
      final cleaned = MalayShortformNormalizer.polishLocalAiReply(
        'Tolol, aku hanya boleh menghormati data dan keperluan keamalan.',
      );
      expect(cleaned.toLowerCase(), isNot(contains('tolol')));
      expect(cleaned.toLowerCase(), isNot(contains('keperluan keamalan')));
      expect(cleaned.toLowerCase(), contains('privasi'));

      // Screenshot 5: Compactor must NEVER echo assistant insults back into memory
      final compacted = AiContextCompactorService.compactOlderTurns(
        olderTurns: [
          {'role': 'user', 'text': 'buat poll ujian'},
          {'role': 'assistant', 'text': 'Tolol, aku tak boleh menguji jawapan.'},
        ],
        compactForLocal: true,
      );
      expect(compacted.toLowerCase(), isNot(contains('tolol')));
    });
  });

  group('23. Big-Tech Episodic Recall (Callback to Old Chat Messages Higher Up)', () {
    test('retrieves exact older turn from 20 messages ago when user asks back about it', () {
      final olderTurns = <Map<String, String>>[
        {'role': 'user', 'text': 'Bajet projek rumah pintar aku ialah RM4500 guna ESP32.'},
        {'role': 'assistant', 'text': 'Baik, kita catat bajet RM4500 untuk projek ESP32.'},
        for (int i = 0; i < 12; i++) ...[
          {'role': 'user', 'text': 'Sembang topik lain ke-$i tentang cuaca dan makanan.'},
          {'role': 'assistant', 'text': 'Menarik! Saya faham tentang topik ke-$i.'},
        ],
      ];

      final recalled = AiContextCompactorService.recallRelevantOlderTurns(
        olderTurns: olderTurns,
        currentQuery: 'eh pasal bajet ESP32 kat atas tadi berapa?',
        isLocal: true,
      );
      expect(recalled, contains('[RUJUKAN MESEJ LAMA DI ATAS]'));
      expect(recalled, contains('RM4500'));
      expect(recalled, contains('ESP32'));
    });
  });

  group('24. Anthropic-Style Tool Search & Live Self-Introspection', () {
    test('searches live 150+ skill catalog via "cari skill ..." and builds accurate self-introspection snapshot', () async {
      final svc = AiToolEcosystemService.instance;
      await svc.ensureLoaded();

      final searchRes = await svc.resolveAndRunToolForPrompt('cari skill coding python');
      expect(searchRes, isNotNull);
      expect(searchRes!.contextOutput, contains('CARIAN KATALOG SKILL CLOUDEX'));
      expect(searchRes.contextOutput, contains('Pakar Coding Semua Bahasa'));

      final snap = svc.buildSelfIntrospectionSnapshot(
        isLocal: true,
        activeModelName: 'Qwen3-4B',
      );
      expect(snap, contains('Qwen3-4B'));
      expect(snap, contains('Private Vault'));
      expect(snap, contains('eLearning'));
    });
  });

  group('25. Inline Live Web/3D/SVG Preview & Blank-Screen Auto-Heal', () {
    test('heals broken Three.js r170 three.min.js URLs, injects missing THREE/importmap, and wraps bare SVG', () {
      const brokenThree = '''<!DOCTYPE html>
<html><head><title>3D Cube</title>
<script src="https://unpkg.com/three@0.170.0/build/three.min.js"></script>
</head><body><script>const scene = new THREE.Scene();</script></body></html>''';
      final healed = AiWebBuilderService.prepareRunnableHtml(brokenThree, lang: 'html');
      expect(healed, contains('cdnjs.cloudflare.com/ajax/libs/three.js/r128/three.min.js'));
      expect(healed, isNot(contains('three@0.170.0/build/three.min.js')));
      expect(healed, contains('__cloudexErrOverlay'));

      const missingThree = '''<!DOCTYPE html>
<html><head><title>No Import</title></head>
<body><script>const clock = new THREE.Clock();</script></body></html>''';
      final healedMissing = AiWebBuilderService.prepareRunnableHtml(missingThree, lang: 'html');
      expect(healedMissing, contains('three.js/r128/three.min.js'));

      const bareSvg = '<svg viewBox="0 0 100 100"><circle cx="50" cy="50" r="40" fill="#22c55e"/></svg>';
      expect(AiWebBuilderService.isRunnablePreviewCode(bareSvg, lang: 'svg'), isTrue);
      final wrappedSvg = AiWebBuilderService.prepareRunnableHtml(bareSvg, lang: 'svg');
      expect(wrappedSvg, contains('<!DOCTYPE html>'));
      expect(wrappedSvg, contains('<circle'));

      const bareModuleThree = '''<!DOCTYPE html>
<html><head><title>3D Module</title></head><body>
<script type="module">
import * as THREE from '/three';
import { OrbitControls } from 'https://unpkg.com/three@0.170.0/examples/jsm/controls/OrbitControls.js';
</script></body></html>''';
      final healedModule = AiWebBuilderService.prepareRunnableHtml(bareModuleThree, lang: 'html');
      expect(healedModule, contains("from 'https://esm.sh/three@0.170.0'"));
      expect(healedModule, contains("from 'https://esm.sh/three@0.170.0/examples/jsm/controls/OrbitControls.js'"));
      expect(healedModule, isNot(contains("from '/three'")));

      expect(
        AiWebSearchService.shouldAutoSearch('cuba kau cari maklumat lagu justin bieber Ghost'),
        isTrue,
      );
      expect(
        AiWebSearchService.optimizeQuery('cuba kau cari maklumat lagu justin bieber Ghost'),
        equals('lagu justin bieber Ghost'),
      );
      expect(
        AiWebSearchService.shouldAutoSearch('cari skill coding python'),
        isFalse,
      );
    });
  });
}
