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
        'MOD 3D THREE.JS (ADVANCED): Guna <script type="module"> dengan import terus dari "https://esm.sh/three@0.170.0" dan "https://esm.sh/three@0.170.0/examples/jsm/controls/OrbitControls.js" (ATAU <script src="https://cdnjs.cloudflare.com/ajax/libs/three.js/r128/three.min.js"></script>). JANGAN guna bare import "three" tanpa URL penuh. '
            'Sertakan OrbitControls, pencahayaan 3-titik + bayang (PCFSoftShadowMap), bahan PBR (MeshStandardMaterial), latar gelap #0b1020, DPR <= 2 responsif, touch-action: none untuk sentuhan telefon, serta butang Reset Kamera.',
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

  /// Returns true when a fenced code block can be rendered live in the inline
  /// interactive WebView preview right inside the chat bubble (HTML apps, 2D/3D
  /// games, Three.js, Canvas animations, web designs, SVG graphics).
  static bool isRunnablePreviewCode(String code, {String? lang}) {
    final trimmed = code.trim();
    if (trimmed.length < 24) return false;
    final l = (lang ?? '').trim().toLowerCase();
    if (l == 'html' || l == 'htm' || l == 'svg') {
      return trimmed.contains('<') && trimmed.contains('>');
    }
    if (l.isEmpty || l == 'xml') {
      final lower = trimmed.toLowerCase();
      if (lower.startsWith('<!doctype html') ||
          lower.startsWith('<html') ||
          lower.startsWith('<svg')) {
        return true;
      }
    }
    return false;
  }

  /// Auto-heals AI-generated HTML / SVG / Three.js / Canvas / Game code so it
  /// renders reliably both inside CloudeX inline chat preview and on
  /// `https://cloudex.bytex.work/apps/<slug>` (never a silent blank screen).
  static String prepareRunnableHtml(String rawCode, {String? lang}) {
    var html = rawCode.trim();
    if (html.isEmpty) return html;
    final l = (lang ?? '').trim().toLowerCase();

    // 1. Wrap bare SVG into a centered responsive HTML5 shell.
    if ((l == 'svg' || RegExp(r'^<svg[\s>]', caseSensitive: false).hasMatch(html)) &&
        !RegExp(r'<html[\s>]', caseSensitive: false).hasMatch(html)) {
      html = '''<!DOCTYPE html>
<html lang="ms">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1.0,maximum-scale=1.0,user-scalable=no">
<title>Visual SVG CloudeX</title>
<style>
html,body{margin:0;width:100%;height:100%;background:#0b1020;display:flex;align-items:center;justify-content:center;overflow:hidden}
svg{max-width:94vw;max-height:94vh;width:auto;height:auto}
</style>
</head>
<body>$html</body>
</html>''';
    } else if (!RegExp(r'<html[\s>]', caseSensitive: false).hasMatch(html) &&
        !RegExp(r'<!doctype', caseSensitive: false).hasMatch(html)) {
      // 2. Wrap HTML/Canvas/JS fragments cleanly.
      html = '''<!DOCTYPE html>
<html lang="ms">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1.0,maximum-scale=1.0,user-scalable=no">
<title>Pratonton CloudeX AI</title>
<style>
html,body{margin:0;padding:0;min-height:100vh;background:#0b1020;color:#f8fafc;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,sans-serif}
</style>
</head>
<body>$html</body>
</html>''';
    }

    // 3. Auto-close truncated tags if a small local model hit token limit.
    final openScripts =
        RegExp(r'<script\b', caseSensitive: false).allMatches(html).length;
    final closeScripts =
        RegExp(r'<\/script>', caseSensitive: false).allMatches(html).length;
    if (openScripts > closeScripts) {
      html = '$html\n</script>';
    }
    if (RegExp(r'<body\b', caseSensitive: false).hasMatch(html) &&
        !RegExp(r'<\/body>', caseSensitive: false).hasMatch(html)) {
      html = '$html\n</body>';
    }
    if (RegExp(r'<html\b', caseSensitive: false).hasMatch(html) &&
        !RegExp(r'<\/html>', caseSensitive: false).hasMatch(html)) {
      html = '$html\n</html>';
    }

    // 4. Fix broken Three.js r150+ UMD three.min.js URLs (removed in r150 -> 404).
    html = html.replaceAll(
      RegExp(
        r'''https?:\/\/(?:unpkg\.com|cdn\.jsdelivr\.net\/npm|cdnjs\.cloudflare\.com\/ajax\/libs)\/three(?:@|\/)(?:0\.1[5-9]\d|0\.[2-9]\d\d|r?1[5-9]\d)[^"']*three(?:\.min)?\.js''',
        caseSensitive: false,
      ),
      'https://cdnjs.cloudflare.com/ajax/libs/three.js/r128/three.min.js',
    );
    html = html.replaceAll(
      RegExp(
        r'''https?:\/\/(?:unpkg\.com|cdn\.jsdelivr\.net\/npm)\/three@(?:0\.1[5-9]\d|0\.[2-9]\d\d)[^"']*examples\/js\/controls\/OrbitControls\.js''',
        caseSensitive: false,
      ),
      'https://cdn.jsdelivr.net/npm/three@0.128.0/examples/js/controls/OrbitControls.js',
    );

    // 5. Rewrite ES module Three.js & addons imports directly to esm.sh (which
    // bundles internal 'three' specifiers inside OrbitControls.js automatically,
    // permanently fixing "Failed to resolve module specifier 'three'" in WebViews).
    html = html.replaceAll(
      RegExp(
        r'''from\s+['"](?:\/?\.?\/?three|https?:\/\/(?:unpkg\.com|cdn\.jsdelivr\.net\/npm)\/three@[^'"]*\/build\/three\.module(?:\.min)?\.js)['"]''',
        caseSensitive: false,
      ),
      "from 'https://esm.sh/three@0.170.0'",
    );
    html = html.replaceAllMapped(
      RegExp(
        r'''from\s+['"](?:three\/addons\/|https?:\/\/(?:unpkg\.com|cdn\.jsdelivr\.net\/npm)\/three@[^'"]*\/examples\/jsm\/)([^'"]+)['"]''',
        caseSensitive: false,
      ),
      (m) => "from 'https://esm.sh/three@0.170.0/examples/jsm/${m.group(1)}'",
    );

    // Also inject importmap at top of <head> if any module still references bare 'three'.
    final usesModuleThree = RegExp(
      r'''from\s+['"]three(?:\/addons\/[^'"]*)?['"]''',
      caseSensitive: false,
    ).hasMatch(html);
    final hasImportMap = RegExp(
      r'''type\s*=\s*['"]importmap['"]''',
      caseSensitive: false,
    ).hasMatch(html);
    if (usesModuleThree && !hasImportMap) {
      const importMapTag =
          '<script type="importmap">{"imports":{"three":"https://esm.sh/three@0.170.0","three/addons/":"https://esm.sh/three@0.170.0/examples/jsm/"}}</script>\n';
      html = RegExp(r'<head[^>]*>', caseSensitive: false).hasMatch(html)
          ? html.replaceFirstMapped(
              RegExp(r'<head[^>]*>', caseSensitive: false),
              (m) => '${m.group(0)}\n$importMapTag',
            )
          : '$importMapTag$html';
    }

    // 6. Auto-inject global THREE r128 if code calls THREE.* without loading three.
    final usesGlobalThree = RegExp(
      r'\bTHREE\.(?:Scene|WebGLRenderer|PerspectiveCamera|BoxGeometry|Clock|Mesh)\b',
    ).hasMatch(html);
    final loadsThreeScript = RegExp(
      r'three(?:\.min|\.module)?\.js',
      caseSensitive: false,
    ).hasMatch(html);
    if (usesGlobalThree && !loadsThreeScript && !usesModuleThree) {
      final needsOrbit = RegExp(r'\bOrbitControls\b').hasMatch(html);
      final threeTags =
          '<script src="https://cdnjs.cloudflare.com/ajax/libs/three.js/r128/three.min.js"></script>\n'
          '${needsOrbit ? '<script src="https://cdn.jsdelivr.net/npm/three@0.128.0/examples/js/controls/OrbitControls.js"></script>\n' : ''}';
      html = RegExp(r'<head[^>]*>', caseSensitive: false).hasMatch(html)
          ? html.replaceFirstMapped(
              RegExp(r'<head[^>]*>', caseSensitive: false),
              (m) => '${m.group(0)}\n$threeTags',
            )
          : '$threeTags$html';
    }

    // 7. Ensure mobile viewport meta exists.
    if (!RegExp(r'''name\s*=\s*['"]viewport['"]''', caseSensitive: false)
            .hasMatch(html) &&
        RegExp(r'<head[^>]*>', caseSensitive: false).hasMatch(html)) {
      html = html.replaceFirstMapped(
        RegExp(r'<head[^>]*>', caseSensitive: false),
        (m) =>
            '${m.group(0)}\n<meta name="viewport" content="width=device-width,initial-scale=1.0,maximum-scale=1.0,user-scalable=no">',
      );
    }

    // 8. Lightweight runtime error banner so broken JS never shows a blank screen.
    if (!html.contains('__cloudexErrOverlay')) {
      const errScript =
          "<script>(function(){if(window.__cloudexErrOverlay)return;window.__cloudexErrOverlay=1;function show(m){var d=document.getElementById('cx-err');if(!d){d=document.createElement('div');d.id='cx-err';d.style.cssText='position:fixed;left:10px;right:10px;bottom:10px;z-index:999999;background:rgba(127,29,29,.95);color:#fef2f2;padding:8px 10px;border-radius:10px;font:11.5px/1.4 monospace;border:1px solid #f87171;max-height:35vh;overflow:auto';document.body&&document.body.appendChild(d)}d.textContent='Ralat JS: '+m}window.addEventListener('error',function(e){show(e.message||'Script error')});window.addEventListener('unhandledrejection',function(e){show(String(e.reason||'Promise rejected'))});})();</script>";
      if (RegExp(r'<\/head>', caseSensitive: false).hasMatch(html)) {
        html = html.replaceFirst(
          RegExp(r'<\/head>', caseSensitive: false),
          '$errScript\n</head>',
        );
      } else {
        html = '$errScript\n$html';
      }
    }

    return html;
  }

  /// Extracts a complete runnable HTML document from an AI reply if present
  /// (supports full HTML, HTML fragments, and standalone SVG blocks).
  static String? extractHtmlFromReply(String reply) {
    final fenced = RegExp(
      r'```(html|htm|svg)\s*\n([\s\S]*?)```',
      caseSensitive: false,
    ).firstMatch(reply);
    if (fenced != null) {
      final lang = fenced.group(1)?.trim().toLowerCase() ?? 'html';
      final code = fenced.group(2)?.trim() ?? '';
      if (isRunnablePreviewCode(code, lang: lang)) {
        return prepareRunnableHtml(code, lang: lang);
      }
    }
    final raw = RegExp(
      r'(<!DOCTYPE\s+html[\s\S]*?<\/html>)',
      caseSensitive: false,
    ).firstMatch(reply);
    if (raw != null) {
      return prepareRunnableHtml(raw.group(1)!.trim(), lang: 'html');
    }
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
      final healedHtml = prepareRunnableHtml(html, lang: 'html');
      final resolvedTitle =
          (title != null && title.trim().isNotEmpty)
              ? title.trim()
              : extractTitleFromHtml(healedHtml);
      final baseUrl = BackendGatewayService.instance.cloudflareWorkerUrl
          .replaceAll(RegExp(r'/+$'), '');
      final res = await http
          .post(
            Uri.parse('$baseUrl/api/ai/web-builder/deploy'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'title': resolvedTitle,
              'html': healedHtml,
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
