import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'backend_gateway_service.dart';

class AiApkBuildJob {
  final String slug;
  final String appName;
  final String mode; // 'web' | 'flutter'
  final String packageId;
  final String actionsUrl;
  final String expectedApkUrl;
  final String repoUrl;
  final DateTime createdAt;

  const AiApkBuildJob({
    required this.slug,
    required this.appName,
    required this.mode,
    required this.packageId,
    required this.actionsUrl,
    required this.expectedApkUrl,
    required this.repoUrl,
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => {
        'slug': slug,
        'appName': appName,
        'mode': mode,
        'packageId': packageId,
        'actionsUrl': actionsUrl,
        'expectedApkUrl': expectedApkUrl,
        'repoUrl': repoUrl,
        'createdAt': createdAt.toIso8601String(),
      };

  factory AiApkBuildJob.fromJson(Map<String, dynamic> j) => AiApkBuildJob(
        slug: (j['slug'] ?? '').toString(),
        appName: (j['appName'] ?? 'CloudeX App').toString(),
        mode: (j['mode'] ?? 'web').toString(),
        packageId: (j['packageId'] ?? 'com.bytex.ai.app').toString(),
        actionsUrl: (j['actionsUrl'] ?? '').toString(),
        expectedApkUrl: (j['expectedApkUrl'] ?? '').toString(),
        repoUrl: (j['repoUrl'] ?? '').toString(),
        createdAt: DateTime.tryParse((j['createdAt'] ?? '').toString()) ??
            DateTime.now(),
      );
}

class AiApkBuildStatus {
  final bool ok;
  final String status; // queued | in_progress | completed | unknown
  final String conclusion; // success | failure | ''
  final bool releaseReady;
  final String apkUrl;
  final String runUrl;
  final String error;

  const AiApkBuildStatus({
    required this.ok,
    required this.status,
    required this.conclusion,
    required this.releaseReady,
    required this.apkUrl,
    required this.runUrl,
    this.error = '',
  });
}

class AiApkProjectPayload {
  final String mode; // 'web' | 'flutter'
  final String appName;
  final String? html;
  final Map<String, String> files;

  const AiApkProjectPayload({
    required this.mode,
    required this.appName,
    this.html,
    this.files = const {},
  });
}

/// Cloud APK Factory client for CloudeX AI.
///
/// Supports two build modes via Cloudflare Worker -> GitHub Actions (`Imran0603/cloudex-app-factory`):
/// 1. Fast Mode (`web`): wraps AI-generated HTML/CSS/JS or live URL into a signed Android APK (~1–2 min).
/// 2. Full Mode (`flutter`): compiles full Flutter projects (`pubspec.yaml` + `lib/*.dart`) in the cloud (~3–6 min).
class AiApkFactoryService {
  AiApkFactoryService._();
  static final AiApkFactoryService instance = AiApkFactoryService._();

  static const String _jobsKey = 'cloudex_ai_apk_jobs_v1';
  static const String _tokenKey = 'cloudex_ai_apk_gh_token_v1';

  final List<AiApkBuildJob> _jobs = [];
  bool _loaded = false;

  List<AiApkBuildJob> get jobs => List.unmodifiable(_jobs);

  static bool isApkBuilderPrompt(String prompt) {
    final lower = prompt.toLowerCase();
    return RegExp(
      r'\b(buat\s+apk|bina\s+apk|build\s+apk|jadikan\s+apk|apk\s+flutter|bina\s+app\s+android|buat\s+app\s+android|compile\s+apk)\b',
    ).hasMatch(lower);
  }

  static const String apkBuilderSystemInstruction =
      'APABILA pengguna minta bina APK Android: '
      '(1) Untuk app ringan / web / game / kalkulator, hasilkan SATU fail HTML lengkap dalam blok ```html ... ``` — pengguna boleh tekan "Bina APK" terus (Mod Pantas ~1 minit). '
      '(2) Untuk app Flutter penuh (native Android), hasilkan blok ```apk_project dengan JSON sah: '
      '{"mode":"flutter","appName":"Nama App","files":{"pubspec.yaml":"...","lib/main.dart":"..."}} '
      '(pastikan pubspec.yaml guna sdk: ">=3.0.0 <4.0.0" dan hanya dependensi standard Flutter supaya kompilasi Cloud GitHub Actions berjaya).';

  /// Extracts a Flutter `apk_project` JSON payload from an AI reply if present.
  static AiApkProjectPayload? extractFlutterProjectFromReply(String reply) {
    final m = RegExp(
      r'```apk_project\s*\n([\s\S]*?)```',
      caseSensitive: false,
    ).firstMatch(reply);
    if (m == null) return null;
    try {
      final decoded = jsonDecode(m.group(1)!.trim());
      if (decoded is Map) {
        final mode = (decoded['mode'] ?? 'flutter').toString().toLowerCase();
        final appName = (decoded['appName'] ?? 'CloudeX Flutter App').toString();
        final rawFiles = decoded['files'];
        final files = <String, String>{};
        if (rawFiles is Map) {
          for (final entry in rawFiles.entries) {
            files[entry.key.toString()] = entry.value.toString();
          }
        }
        if (files.isNotEmpty) {
          return AiApkProjectPayload(
            mode: mode == 'web' ? 'web' : 'flutter',
            appName: appName,
            files: files,
          );
        }
      }
    } catch (_) {}
    return null;
  }

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_jobsKey);
      if (raw != null && raw.isNotEmpty) {
        final list = jsonDecode(raw) as List<dynamic>;
        _jobs
          ..clear()
          ..addAll(list.whereType<Map>().map(
                (m) => AiApkBuildJob.fromJson(Map<String, dynamic>.from(m)),
              ));
      }
    } catch (_) {}
  }

  Future<String> getSavedGithubToken() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getString(_tokenKey) ?? '').trim();
  }

  Future<void> saveGithubToken(String token) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_tokenKey, token.trim());
  }

  /// Submits either a Web-to-APK or Full Flutter APK job to the Cloudflare Worker APK Factory.
  Future<({AiApkBuildJob? job, String? error, bool needsToken})> triggerBuild({
    required String mode, // 'web' | 'flutter'
    required String appName,
    String? html,
    String? webUrl,
    Map<String, String>? files,
    String? githubTokenOverride,
  }) async {
    await ensureLoaded();
    try {
      final token = (githubTokenOverride ?? await getSavedGithubToken()).trim();
      final uri =
          Uri.parse('${BackendGatewayService.instance.cloudflareWorkerUrl}/api/ai/apk-factory/build');
      final res = await http
          .post(
            uri,
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'mode': mode,
              'appName': appName,
              if (html != null && html.isNotEmpty) 'html': html,
              if (webUrl != null && webUrl.isNotEmpty) 'webUrl': webUrl,
              if (files != null && files.isNotEmpty) 'files': files,
              if (token.isNotEmpty) 'githubToken': token,
            }),
          )
          .timeout(const Duration(seconds: 35));

      final data = jsonDecode(res.body);
      if (res.statusCode == 401 || (data is Map && data['needsToken'] == true)) {
        return (
          job: null,
          error: (data is Map ? data['error'] : null)?.toString() ??
              'Token GitHub diperlukan untuk mencetuskan Cloud APK Factory.',
          needsToken: true,
        );
      }
      if (res.statusCode == 200 && data is Map && data['ok'] == true) {
        final job = AiApkBuildJob(
          slug: (data['slug'] ?? '').toString(),
          appName: (data['appName'] ?? appName).toString(),
          mode: (data['mode'] ?? mode).toString(),
          packageId: (data['packageId'] ?? '').toString(),
          actionsUrl: (data['actionsUrl'] ?? '').toString(),
          expectedApkUrl: (data['expectedApkUrl'] ?? '').toString(),
          repoUrl: (data['repoUrl'] ?? '').toString(),
          createdAt: DateTime.now(),
        );
        _jobs.insert(0, job);
        if (_jobs.length > 25) _jobs.removeRange(25, _jobs.length);
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          _jobsKey,
          jsonEncode(_jobs.map((j) => j.toJson()).toList()),
        );
        return (job: job, error: null, needsToken: false);
      }
      return (
        job: null,
        error: (data is Map ? data['error'] : null)?.toString() ??
            'Gagal memulakan APK Factory (${res.statusCode}).',
        needsToken: false,
      );
    } catch (e) {
      return (job: null, error: 'Ralat rangkaian: $e', needsToken: false);
    }
  }

  /// Polls live build status and checks if the compiled `.apk` release is ready to download.
  Future<AiApkBuildStatus> checkStatus(AiApkBuildJob job) async {
    try {
      final uri = Uri.parse(
        '${BackendGatewayService.instance.cloudflareWorkerUrl}/api/ai/apk-factory/status'
        '?slug=${Uri.encodeQueryComponent(job.slug)}'
        '&mode=${Uri.encodeQueryComponent(job.mode)}',
      );
      final res = await http.get(uri).timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map) {
          return AiApkBuildStatus(
            ok: data['ok'] == true,
            status: (data['status'] ?? 'unknown').toString(),
            conclusion: (data['conclusion'] ?? '').toString(),
            releaseReady: data['releaseReady'] == true,
            apkUrl: (data['apkUrl'] ?? job.expectedApkUrl).toString(),
            runUrl: (data['runUrl'] ?? job.actionsUrl).toString(),
          );
        }
      }
    } catch (e) {
      return AiApkBuildStatus(
        ok: false,
        status: 'unknown',
        conclusion: '',
        releaseReady: false,
        apkUrl: job.expectedApkUrl,
        runUrl: job.actionsUrl,
        error: e.toString(),
      );
    }
    return AiApkBuildStatus(
      ok: false,
      status: 'unknown',
      conclusion: '',
      releaseReady: false,
      apkUrl: job.expectedApkUrl,
      runUrl: job.actionsUrl,
    );
  }
}
