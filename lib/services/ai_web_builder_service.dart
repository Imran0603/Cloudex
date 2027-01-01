import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'backend_gateway_service.dart';

class AiDeployedWebApp {
  final String slug;
  final String title;
  final String url;
  final DateTime deployedAt;

  const AiDeployedWebApp({
    required this.slug,
    required this.title,
    required this.url,
    required this.deployedAt,
  });

  Map<String, dynamic> toJson() => {
        'slug': slug,
        'title': title,
        'url': url,
        'deployedAt': deployedAt.toIso8601String(),
      };

  factory AiDeployedWebApp.fromJson(Map<String, dynamic> j) =>
      AiDeployedWebApp(
        slug: (j['slug'] ?? '').toString(),
        title: (j['title'] ?? 'CloudeX Web App').toString(),
        url: (j['url'] ?? '').toString(),
        deployedAt: DateTime.tryParse((j['deployedAt'] ?? '').toString()) ??
            DateTime.now(),
      );
}

/// AI Web & App Builder + Instant 1-Tap Live Deploy Service.
/// Deploys AI-generated single-file HTML/CSS/JS web apps directly to
/// `https://cloudex.bytex.work/apps/<slug>` (backed by Cloudflare D1).
class AiWebBuilderService {
  AiWebBuilderService._();
  static final AiWebBuilderService instance = AiWebBuilderService._();

  static const String _prefsKey = 'cloudex_ai_deployed_apps_v1';

  final List<AiDeployedWebApp> _history = [];
  bool _loaded = false;

  List<AiDeployedWebApp> get deployedApps => List.unmodifiable(_history);

  static bool isWebBuilderPrompt(String prompt) {
    final lower = prompt.toLowerCase();
    return RegExp(
      r'\b(buat\s+web|bina\s+web|buat\s+website|bina\s+website|buat\s+app|bina\s+app|build\s+(?:a\s+)?(?:web|app|site|game|3d|2d|video|animation|shader|slide)|create\s+(?:a\s+)?(?:web|app|website|game|3d|2d|video|animation|shader|slide)|landing\s+page|web\s+app|game\s+html|buat\s+game|bina\s+game|mini\s+game|permainan\s+(?:2d|3d)|game\s+2d|game\s+3d|buat\s+3d|bina\s+3d|3d\s+box|kubus\s+3d|test\s+3d|three\.?js|webgl|glsl|shader|canvas\s+2d|animasi\s+2d|animasi\s+3d|buat\s+video|bina\s+video|video\s+animasi|motion\s+graphics|visual\s+3d|visual\s+2d|simulasi|simulation|svg\s+logo|logo\s+svg|buat\s+logo|reka\s+logo|poster\s+svg|infografik\s+svg|beatmaker|synth|synthesizer|slide\s+pembentangan|presentation\s+slides|dashboard\s+html|deploy\s+web)\b',
    ).hasMatch(lower);
  }

  /// Builds a specialized, production-grade Creative Studio instruction tailored
  /// to whether the user asked for Three.js 3D, 2D Game/Physics, Motion Video (.webm),
  /// GLSL Shader / SVG Visual, Web Audio Synth, Interactive Slides, or Web App.
  static String buildStudioSystemInstruction(String prompt) {
    final lower = prompt.toLowerCase();
    final wants3d = RegExp(
      r'\b(three\.?js|3d|webgl|orbit|pbr|cube|planet|solar|kereta\s+3d|dunia\s+3d|model\s+3d)\b',
    ).hasMatch(lower);
    final wantsVideo = RegExp(
      r'\b(buat\s+video|bina\s+video|video\s+animasi|motion\s+graphics|reel|shorts|tiktok|intro\s+video|explainer\s+video|webm|animasi\s+2d|animasi\s+3d)\b',
    ).hasMatch(lower);
    final wantsGame = RegExp(
      r'\b(game|permainan|arcade|shooter|platformer|flappy|snake|racing|puzzle|rpg|2d\s+game|3d\s+game)\b',
    ).hasMatch(lower);
    final wantsShaderOrSvg = RegExp(
      r'\b(glsl|shader|fractal|generative\s+art|svg|logo|poster|infografik|simulasi|simulation)\b',
    ).hasMatch(lower);
    final wantsAudioOrSlides = RegExp(
      r'\b(synth|synthesizer|beatmaker|drum\s+machine|lo-?fi|muzik\s+web|slide|pembentangan|presentation|pitch\s+deck)\b',
    ).hasMatch(lower);

    final addons = <String>[
      if (wants3d)
        'MOD 3D THREE.JS (ADVANCED): Guna <script type="importmap"> dengan "three": "https://unpkg.com/three@0.170.0/build/three.module.js" dan "three/addons/": "https://unpkg.com/three@0.170.0/examples/jsm/". '
            'Sertakan OrbitControls, pencahayaan 3-titik + bayang (PCFSoftShadowMap), bahan PBR (MeshStandardMaterial), DPR <= 2 responsif, touch-action: none untuk sentuhan telefon, serta butang Reset Kamera.',
      if (wantsGame)
        'MOD GAME 2D/3D (ADVANCED): Bina gelung permainan 60fps dengan delta-time (clamped <= 0.05s), fizik & perlanggaran tepat, kesan zarah (particles) + screen shake, bunyi kesan prosedur Web Audio API (tiada pautan MP3 rosak), HUD skor & rekod tertinggi (localStorage), butang Mula/Jeda/Main Semula, serta kawalan sentuh telefon (on-screen D-pad/butang) + papan kekunci.',
      if (wantsVideo)
        'MOD STUDIO VIDEO ANIMASI (.WEBM): Bina adegan animasi berasaskan garis masa (timeline) yang lancar dalam <canvas> 2D atau Three.js 3D dengan butang Main/Jeda, pelaras garis masa, suis nisbah 9:16 (Shorts/Reels) & 16:9 (YouTube), kesan bunyi Web Audio API, dan WAJIB sertakan butang "Rekod & Muat Turun Video (.webm)" menggunakan canvas.captureStream(30) + MediaRecorder (mimeType video/webm) yang terus memuat turun fail .webm!',
      if (wantsShaderOrSvg)
        'MOD SHADER GLSL / VISUAL SVG: Jika shader/simulasi, bina WebGL2/Canvas masa nyata dengan slider parameter interaktif; jika SVG/logo/poster, jana SVG vektor tajam dengan butang "Muat Turun SVG" & "Muat Turun PNG".',
      if (wantsAudioOrSlides)
        'MOD AUDIO SYNTH / SLIDE PEMBENTANGAN: Jika audio/beatmaker, guna Web Audio API dengan sequencer interaktif & kawalan BPM; jika slide pembentangan, bina dek slide 16:9 boleh leret (swipe + kekunci anak panah) dengan nombor halaman & mod cetak PDF.',
      'PERATURAN REKA BENTUK ANTI-SLOP (WAJIB): Gunakan hierarki tipografi yang jelas (maksimum 2 gaya fon), palet warna berdisiplin dengan 1 warna aksen utama dan kontras WCAG >= 4.5:1, jarak/margin yang kemas, sasaran sentuh telefon >= 44px, sifar limpahan melintang (no horizontal overflow), dan teks sebenar yang ringkas. DILARANG menggunakan gradien ungu/neon generik AI-slop, kad 3-kolum berulang dengan ikon bulat generik, "Lorem ipsum", atau ayat iklan kosong.',
    ];

    return [
      'APABILA pengguna minta bina website, web app, visual 2D/3D, Three.js, shader, game, slide, atau video animasi: '
          'hasilkan SATU fail HTML lengkap yang terus boleh dijalankan dalam blok ```html ... ``` bermula dengan <!DOCTYPE html> (CSS moden responsif telefon & desktop, JS bersih tanpa dependensi rosak).',
      ...addons,
      'Selepas blok kod, beri ringkasan pendek cara guna dan maklumkan pengguna boleh tekan "Deploy Live" (terus hidup di cloudex.bytex.work) atau "Bina APK (Cloud)" di bawah.',
    ].join('\n');
  }

  static const String webBuilderSystemInstruction =
      'APABILA pengguna minta bina website, web app, permainan, kalkulator web, atau landing page: '
      'hasilkan SATU fail HTML lengkap yang terus boleh dijalankan dalam blok ```html ... ``` bermula dengan <!DOCTYPE html> (sertakan CSS moden responsif dan JS di dalamnya, tiada dependensi luaran yang rosak). '
      'Selepas blok kod, beri ringkasan pendek cara guna dan maklumkan pengguna boleh tekan butang "Deploy Live" di bawah untuk terus terbitkan ke URL cloudex.bytex.work.';

  /// Extracts a complete HTML document from an AI reply if present.
  static String? extractHtmlFromReply(String reply) {
    final fenced = RegExp(
      r'```(?:html|htm)\s*\n([\s\S]*?)```',
      caseSensitive: false,
    ).firstMatch(reply);
    if (fenced != null) {
      final code = fenced.group(1)?.trim() ?? '';
      if (code.toLowerCase().contains('<html') ||
          code.toLowerCase().contains('<!doctype')) {
        return code;
      }
    }
    final raw = RegExp(
      r'(<!DOCTYPE\s+html[\s\S]*?<\/html>)',
      caseSensitive: false,
    ).firstMatch(reply);
    if (raw != null) return raw.group(1)?.trim();
    return null;
  }

  static String extractTitleFromHtml(String html, {String fallback = 'CloudeX Web App'}) {
    final m = RegExp(r'<title>([^<]{2,80})<\/title>', caseSensitive: false)
        .firstMatch(html);
    return m?.group(1)?.trim().isNotEmpty == true ? m!.group(1)!.trim() : fallback;
  }

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw != null && raw.isNotEmpty) {
        final list = jsonDecode(raw);
        if (list is List) {
          _history
            ..clear()
            ..addAll(
              list
                  .whereType<Map>()
                  .map((m) =>
                      AiDeployedWebApp.fromJson(Map<String, dynamic>.from(m)))
                  .where((a) => a.url.isNotEmpty),
            );
        }
      }
    } catch (_) {}
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefsKey,
        jsonEncode(_history.take(30).map((a) => a.toJson()).toList()),
      );
    } catch (_) {}
  }

  /// Deploys [html] live to `https://cloudex.bytex.work/apps/<slug>`.
  Future<AiDeployedWebApp?> deployLiveWebApp({
    required String html,
    String? title,
  }) async {
    await ensureLoaded();
    try {
      final resolvedTitle =
          (title != null && title.trim().isNotEmpty)
              ? title.trim()
              : extractTitleFromHtml(html);
      final baseUrl = BackendGatewayService.instance.cloudflareWorkerUrl
          .replaceAll(RegExp(r'/+$'), '');
      final res = await http
          .post(
            Uri.parse('$baseUrl/api/ai/web-builder/deploy'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'title': resolvedTitle,
              'html': html,
            }),
          )
          .timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) return null;
      final decoded = jsonDecode(res.body);
      if (decoded is! Map || decoded['ok'] != true) return null;
      final app = AiDeployedWebApp(
        slug: (decoded['slug'] ?? '').toString(),
        title: (decoded['title'] ?? resolvedTitle).toString(),
        url: (decoded['url'] ?? '').toString(),
        deployedAt: DateTime.now(),
      );
      if (app.url.isEmpty) return null;
      _history.insert(0, app);
      await _save();
      return app;
    } catch (_) {
      return null;
    }
  }
}
