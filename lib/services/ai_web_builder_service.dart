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
      r'\b(buat\s+web|bina\s+web|buat\s+website|bina\s+website|buat\s+app|bina\s+app|build\s+(?:a\s+)?(?:web|app|site)|create\s+(?:a\s+)?(?:web|app|website)|landing\s+page|web\s+app|game\s+html|dashboard\s+html|deploy\s+web)\b',
    ).hasMatch(lower);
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
