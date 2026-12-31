import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';
import '../models/ota_release_info.dart';
import 'apk_delta_patcher.dart';
import 'hf_service.dart';
import 'ota_notification_service.dart';
import 'system_notice_service.dart';

enum OtaDownloadPhase {
  idle,
  downloading,
  waitingForNetwork,
  readyToInstall,
  failed,
}

class OtaDownloadState {
  final OtaDownloadPhase phase;
  final OtaReleaseInfo? release;
  final int receivedBytes;
  final int totalBytes;
  final String statusText;
  final String? errorMessage;
  final String? apkFilePath;
  final bool isDowngrade;

  const OtaDownloadState({
    this.phase = OtaDownloadPhase.idle,
    this.release,
    this.receivedBytes = 0,
    this.totalBytes = 0,
    this.statusText = 'Ready to update',
    this.errorMessage,
    this.apkFilePath,
    this.isDowngrade = false,
  });

  const OtaDownloadState.idle() : this();

  double get progress {
    if (totalBytes <= 0) return 0.0;
    return (receivedBytes / totalBytes).clamp(0.0, 1.0);
  }

  bool get isActive =>
      phase == OtaDownloadPhase.downloading ||
      phase == OtaDownloadPhase.waitingForNetwork;

  bool matchesRelease(OtaReleaseInfo target) =>
      release != null && release!.versionCode == target.versionCode;
}

/// Centralized service for OTA (Over-The-Air) App Updates
class OtaUpdateService {
  static const String systemOtaRepoId = '6002-30-90/8472916304';
  static const String systemOtaGatewayBase =
      'https://cloudex.bytex.work/api/ota';
  static const String systemPublicApkUrl =
      'https://huggingface.co/datasets/6002-30-90/8472916304/resolve/main/app_updates/CloudeX.apk';

  static int _cachedVersionCode = 196;
  static String _cachedVersionName = '1.0.130';

  static int get currentVersionCode => _cachedVersionCode;
  static String get currentVersionName => _cachedVersionName;

  static const MethodChannel _nativeChannel =
      MethodChannel('com.bytex.cloudex/audio_player');

  static final OtaUpdateService _instance = OtaUpdateService._internal();
  factory OtaUpdateService() => _instance;
  OtaUpdateService._internal();

  /// Query native Android package manager for actual installed version
  static Future<Map<String, dynamic>> getInstalledVersion() async {
    try {
      final res = await _nativeChannel
          .invokeMapMethod<String, dynamic>('getAppVersion');
      if (res != null) {
        if (res['versionCode'] is int) {
          _cachedVersionCode = res['versionCode'] as int;
        }
        if (res['versionName'] is String &&
            (res['versionName'] as String).isNotEmpty) {
          _cachedVersionName = res['versionName'] as String;
        }
      }
    } catch (e) {
      debugPrint('[OTA] Error getting native app version: $e');
    }
    return {
      'versionName': _cachedVersionName,
      'versionCode': _cachedVersionCode
    };
  }

  /// Check system Cloudflare OTA Gateway (with public HF fallback) for updates
  Future<OtaReleaseInfo?> checkUpdate({
    String repoId = '',
    String token = '',
    String? customManifestUrl,
  }) async {
    try {
      await getInstalledVersion();
      final effectiveRepo =
          repoId.trim().isNotEmpty ? repoId.trim() : systemOtaRepoId;
      final isSystemRepo =
          effectiveRepo == systemOtaRepoId || repoId.trim().isEmpty;

      final candidateUrls = <String>[
        if (customManifestUrl != null && customManifestUrl.isNotEmpty)
          customManifestUrl,
        if (isSystemRepo) '$systemOtaGatewayBase/version',
        'https://huggingface.co/datasets/$effectiveRepo/resolve/main/app_updates/version.json',
      ];

      for (final manifestUrl in candidateUrls) {
        try {
          final headers = <String, String>{'Cache-Control': 'no-cache'};
          if (token.isNotEmpty &&
              !manifestUrl.contains('cloudex.bytex.work') &&
              !manifestUrl.contains(systemOtaRepoId)) {
            headers['Authorization'] = 'Bearer ${token.trim()}';
          }
          final res = await http
              .get(Uri.parse(manifestUrl), headers: headers)
              .timeout(const Duration(seconds: 12));
          if (res.statusCode == 200) {
            final data = jsonDecode(res.body) as Map<String, dynamic>;
            final release = OtaReleaseInfo.fromJson(data);
            if (release.versionCode > currentVersionCode) {
              return release;
            }
            return null;
          }
        } catch (_) {}
      }
    } catch (e) {
      debugPrint('[OTA] Error checking for update: $e');
    }
    return null;
  }

  /// Fetch release history and changelogs from Cloudflare OTA Gateway
  Future<List<OtaReleaseInfo>> fetchVersionHistory({
    String repoId = '',
    String token = '',
  }) async {
    await getInstalledVersion();
    final effectiveRepo =
        repoId.trim().isNotEmpty ? repoId.trim() : systemOtaRepoId;
    final isSystemRepo =
        effectiveRepo == systemOtaRepoId || repoId.trim().isEmpty;

    final candidateUrls = <String>[
      if (isSystemRepo) '$systemOtaGatewayBase/history',
      'https://huggingface.co/datasets/$effectiveRepo/raw/main/app_updates/versions_history.json',
    ];

    for (final historyUrl in candidateUrls) {
      try {
        final headers = <String, String>{'Cache-Control': 'no-cache'};
        if (token.isNotEmpty &&
            !historyUrl.contains('cloudex.bytex.work') &&
            !historyUrl.contains(systemOtaRepoId)) {
          headers['Authorization'] = 'Bearer ${token.trim()}';
        }
        final res = await http
            .get(Uri.parse(historyUrl), headers: headers)
            .timeout(const Duration(seconds: 12));
        if (res.statusCode == 200) {
          final data = jsonDecode(res.body);
          if (data is Map<String, dynamic> && data['versions'] is List) {
            final list = (data['versions'] as List)
                .map((e) => OtaReleaseInfo.fromJson(e as Map<String, dynamic>))
                .toList();
            if (list.isNotEmpty) {
              return list;
            }
          }
        }
      } catch (e) {
        debugPrint('[OTA] Error fetching version history: $e');
      }
    }
    return defaultVersionHistory;
  }

  /// Clean v1.0.x baseline history fallback
  static List<OtaReleaseInfo> get defaultVersionHistory => const [
        OtaReleaseInfo(
          version: '1.0.6',
          versionCode: 70,
          releaseDate: '2026-12-05',
          releaseNotes:
              '• CloudeX Learn Crimson Red Draft Theme: unified WCAG AA Crimson Red accent (#D62839 Dark / #B91C2E Light) across Home, Subject, Subject Detail (Chapters/Library/Exam), and Chapter Hub (6 Formats + Path)\n'
              '• Study Group Academic Workspace (Learn): role-based moderation (owner/moderator/member), Q&A Accepted Answers & Solved badges, real offline/error retry banner, and Share Invite via iMessage bridge\n'
              '• CloudeX Cloud iMessage Hardening: tappable Failed-to-Retry message recovery, revocable Cloud Resource Grants, and interactive Study Group deep-link invite cards',
          apkUrl: systemPublicApkUrl,
          fileSize: '120.7 MB',
        ),
        OtaReleaseInfo(
          version: '1.0.5',
          versionCode: 69,
          releaseDate: '2026-12-04',
          releaseNotes:
              '• Multi-Texture Musical Haptics & High-Contrast Flashlight: separated centered melody, kick thud, snare double-snap, and vocal sustains with pitch-mapped primitives, dark rests, and pure Melody / Melody & Beat / Beat Only modes\n'
              '• Smart Multilingual AI Enhanced LRC: hybrid LRCLIB matching + clean 24s audio alignment (zero cross-language prompt bias) + native vocal activity envelope word-sync for 3+ mixed languages\n'
              '• Beat Sync & Lyrics Dialog Polish: 3-mode Response Feel selector and clearer Vocal EQ & Online Lyrics controls',
          apkUrl: systemPublicApkUrl,
          fileSize: '120.6 MB',
        ),
        OtaReleaseInfo(
          version: '1.0.4',
          versionCode: 68,
          releaseDate: '2026-12-04',
          releaseNotes:
              '• Melody-Expressive Music Haptics & Flashlight Sync: 40 Hz 3-band tactile and variable-torch synthesis locked to AudioTrack so melody, rhythm, bass, and rests remain recognizable even when audio is muted\n'
              '• Multilingual AI Enhanced LRC & Forced Alignment: supports 3+ mixed languages per song, preserves musical hooks like love-love-love, formats clean LRC lines, and aligns pasted lyrics to audio\n'
              '• Adaptive OTA Dialog & Version History Contrast: clean Dark and Light Mode update modal with Escape dismissal and high-contrast typography\n'
              '• Complete eLearning Study Groups Workspace: Q&A feed, pinned quizzes and notes, Pomodoro Focus Timer, and member XP leaderboard\n'
              '• Upgraded Friends Sharing Messenger: general group chats, Smart Invites, chat pinning/archiving/mute/biometric lock, privacy controls, theme personalization, and Shared With You hub',
          apkUrl: systemPublicApkUrl,
          fileSize: '120.0 MB',
        ),
        OtaReleaseInfo(
          version: '1.0.3',
          versionCode: 67,
          releaseDate: '2026-12-04',
          releaseNotes:
              '• Speaker-Clock Locked Beat Sync: locks Music Haptics and Flashlight Sync directly to ExoPlayer AudioTrack playback clock so pulses hit exactly on the audible beat\n'
              '• Musical Peak-Picked Onset Detector: filters kick drums (35 to 125 Hz) and snare/claps (3 kHz) with overlapping 20 ms flux peak picking, eliminating random bass hum and vocal triggers\n'
              '• Independent Hardware Lead & Offset Calibration: compensates rear LED turn-on lead (~45 ms) vs haptic motor lead (~15 ms), plus bipolar -200 to +200 ms fine-tuning',
          apkUrl: systemPublicApkUrl,
          fileSize: '119.9 MB',
        ),
        OtaReleaseInfo(
          version: '1.0.2',
          versionCode: 66,
          releaseDate: '2026-12-04',
          releaseNotes:
              '• Real-Time Music Haptics: drives Android vibration pulses directly from decoded ExoPlayer PCM bass kicks and snares with adjustable strength\n'
              '• Real-Time Flashlight Beat Sync: pulses rear camera flash on strong kick beats with automatic pause shutoff and variable brightness control on supported Android devices\n'
              '• Independent Sync Timing & Analysis: works even when Equalizer is Off, with adjustable audio buffer offset (0 to 250 ms) for speakers and Bluetooth devices',
          apkUrl: systemPublicApkUrl,
          fileSize: '119.8 MB',
        ),
        OtaReleaseInfo(
          version: '1.0.1',
          versionCode: 65,
          releaseDate: '2026-12-04',
          releaseNotes:
              '• 3-Band Linkwitz-Riley Multiband Audio Engine: independent low dynamics, harmonic kick punch, center vocal clarity, high-band de-esser, and balanced studio presets without vocal drowning\n'
              '• Redesigned Sound Sheet UI: adaptive Dark and Light palette with interactive frequency sculpting and precision faders\n'
              '• Apple iMessage Friends and Chat UI: pinned contacts grid, blue unread indicators, curved speech bubbles with tails, centered timestamps, Delivered and Read receipts, Tapbacks, and inline pill composer',
          apkUrl: systemPublicApkUrl,
          fileSize: '119.7 MB',
        ),
        OtaReleaseInfo(
          version: '1.0.0',
          versionCode: 64,
          releaseDate: '2026-12-04',
          releaseNotes:
              '• Version 1.0.0 Unified System Release: Dedicated Cloudflare + Hugging Face backend for eLearning, Friends Chat/Sharing & OTA Updates (isolated from personal CloudeX Cloud storage)\n'
              '• Real Optical Fluid Liquid Glass (Impeller GLSL Shader) adaptive for Dark & Light Mode across navigation dock, cards, action menus, dialogs, filter pills & buttons\n'
              '• AI Enhanced LRC with Android Native Vocal Isolation EQ, anti-skip Whisper engine & multi-language selector\n'
              '• Pro 10-Band Studio EQ + Subwoofer + VCA Limiter & Native WebRTC Audio/Video Calls',
          apkUrl: systemPublicApkUrl,
          fileSize: '119.7 MB',
        ),
      ];

  static final ValueNotifier<OtaDownloadState> downloadState =
      ValueNotifier<OtaDownloadState>(const OtaDownloadState.idle());

  /// Optional test hooks for deterministic unit testing of network drop & resume.
  @visibleForTesting
  static http.Client Function()? testHttpClientFactory;

  @visibleForTesting
  static Future<bool> Function()? testConnectivityProbe;

  @visibleForTesting
  static Future<Map<String, dynamic>?> Function()? testInstalledApkInfoProvider;

  /// Returns `{'apkPath': String, 'sha256': String, 'size': int}` for the
  /// currently installed Android APK, used for Smart Delta patching.
  static Future<Map<String, dynamic>?> getInstalledApkInfo() async {
    if (testInstalledApkInfoProvider != null) {
      return testInstalledApkInfoProvider!();
    }
    if (!Platform.isAndroid) return null;
    try {
      return await _nativeChannel
          .invokeMapMethod<String, dynamic>('getInstalledApkInfo');
    } catch (e) {
      debugPrint('[OTA] getInstalledApkInfo unavailable: $e');
      return null;
    }
  }

  @visibleForTesting
  static Duration reconnectPollInterval = const Duration(milliseconds: 2500);

  @visibleForTesting
  static Duration chunkInactivityTimeout = const Duration(seconds: 18);

  static bool _activeDownloadRunning = false;
  static bool _cancelRequested = false;
  static bool _inBackgroundMode = false;
  static http.Client? _activeClient;

  /// Parse total byte size from HTTP `Content-Range: bytes start-end/total`.
  static int? parseContentRangeTotal(String? contentRangeHeader) {
    if (contentRangeHeader == null || contentRangeHeader.isEmpty) return null;
    final match = RegExp(r'/(\d+)\s*$').firstMatch(contentRangeHeader.trim());
    if (match == null) return null;
    return int.tryParse(match.group(1)!);
  }

  static bool _isRecoverableNetworkError(Object error) {
    return error is SocketException ||
        error is TimeoutException ||
        error is http.ClientException ||
        error is HandshakeException ||
        error is TlsException ||
        error is HttpException;
  }

  static Future<bool> _hasInternetConnection() async {
    if (testConnectivityProbe != null) {
      return testConnectivityProbe!();
    }
    for (final host in const [
      'cloudex.bytex.work',
      'huggingface.co',
      '1.1.1.1'
    ]) {
      try {
        final result = await InternetAddress.lookup(host)
            .timeout(const Duration(seconds: 4));
        if (result.isNotEmpty && result.first.rawAddress.isNotEmpty) {
          return true;
        }
      } catch (_) {}
    }
    return false;
  }

  /// Move an ongoing download into background mode while the user keeps using CloudeX.
  static Future<void> prepareDowngradeInstall(
    String apkFilePath,
    String versionName,
  ) async {
    await _nativeChannel.invokeMethod('prepareDowngrade', {
      'filePath': apkFilePath,
      'versionName': versionName,
    });
  }

  static Future<void> moveDownloadToBackground() async {
    _inBackgroundMode = true;
    final st = downloadState.value;
    if (st.isActive && st.release != null) {
      final pct = (st.progress * 100).round();
      final msg = st.phase == OtaDownloadPhase.waitingForNetwork
          ? 'OTA v${st.release!.version} dijeda ($pct%) · Menunggu internet...'
          : 'OTA v${st.release!.version} dimuat turun di latar belakang ($pct%)...';
      SystemNoticeService.instance.show(
        msg,
        type: st.phase == OtaDownloadPhase.waitingForNetwork
            ? SystemNoticeType.warning
            : SystemNoticeType.progress,
        progress: st.progress > 0 ? st.progress : null,
        persistent: true,
      );
    }
  }

  /// Cancel an ongoing or paused OTA download and clean up its partial file.
  static Future<void> cancelActiveDownload() async {
    _cancelRequested = true;
    _inBackgroundMode = false;
    try {
      _activeClient?.close();
    } catch (_) {}
    _activeClient = null;
    final rel = downloadState.value.release;
    downloadState.value = const OtaDownloadState.idle();
    await OtaNotificationService.cancelOtaDownloadProgress();
    SystemNoticeService.instance.dismiss();
    if (rel != null) {
      try {
        final tempDir = await getTemporaryDirectory();
        final partFile =
            File('${tempDir.path}/CloudeX_OTA_v${rel.versionCode}.apk.part');
        if (await partFile.exists()) {
          await partFile.delete();
        }
      } catch (_) {}
    }
  }

  /// Resumable download with automatic pause when offline and seamless HTTP Range resume
  /// when internet returns. Supports foreground + background transitions without restarting.
  Future<String> downloadResumableApk({
    required OtaReleaseInfo release,
    String token = '',
    bool isDowngrade = false,
    bool background = false,
    void Function(double progress, int receivedBytes, int totalBytes)?
        onProgress,
    bool autoInstallOnComplete = true,
    bool allowDelta = true,
  }) async {
    if (Platform.isIOS) {
      throw Exception(
        'iPhone updates are delivered via TestFlight / App Store and automatic Shorebird patches.',
      );
    }
    if (release.apkUrl.isEmpty) {
      throw Exception('Invalid APK download link.');
    }

    if (_activeDownloadRunning) {
      if (background) {
        moveDownloadToBackground();
      }
      final existing = downloadState.value;
      if (existing.matchesRelease(release) && existing.apkFilePath != null) {
        return existing.apkFilePath!;
      }
      if (background) {
        SystemNoticeService.instance.show(
          'OTA v${release.version} sedang dimuat turun di latar belakang.',
          type: SystemNoticeType.info,
        );
      }
      return '';
    }

    _activeDownloadRunning = true;
    _cancelRequested = false;
    _inBackgroundMode = background;

    // Check if an incremental Smart Delta patch (upgrade or reverse downgrade)
    // matches the currently installed APK.
    OtaDeltaPatch? activeDelta;
    String? baseApkPath;
    if (allowDelta && release.deltas.isNotEmpty) {
      final installedInfo = await getInstalledApkInfo();
      final installedSha = installedInfo?['sha256'] as String?;
      final installedPath = installedInfo?['apkPath'] as String?;
      if (installedPath != null && installedPath.isNotEmpty) {
        final matched = release.findMatchingDelta(
          installedVersionCode: currentVersionCode,
          installedApkSha256: installedSha,
        );
        if (matched != null) {
          activeDelta = matched;
          baseApkPath = installedPath;
        }
      }
    }

    final targetUrl = activeDelta?.patchUrl ?? release.apkUrl;
    final tempDir = await getTemporaryDirectory();
    final partFile = File(activeDelta != null
        ? '${tempDir.path}/CloudeX_OTA_v${release.versionCode}.cdxpatch.part'
        : '${tempDir.path}/CloudeX_OTA_v${release.versionCode}.apk.part');
    final finalApkFile = File('${tempDir.path}/CloudeX_OTA_Update.apk');

    // Clean stale .part files from older versions
    try {
      await for (final entity in tempDir.list()) {
        if (entity is File &&
            entity.path.contains('CloudeX_OTA_v') &&
            (entity.path.endsWith('.apk.part') ||
                entity.path.endsWith('.cdxpatch.part')) &&
            entity.path != partFile.path) {
          await entity.delete();
        }
      }
    } catch (_) {}

    int receivedBytes = await partFile.exists() ? await partFile.length() : 0;
    int totalBytes = 0;
    int lastNotifiedPct = -1;
    int lastUiEmitMs = 0;

    void emitState({
      required OtaDownloadPhase phase,
      required String statusText,
      String? errorMessage,
      String? apkFilePath,
      bool forceNotify = false,
    }) {
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final ratio =
          totalBytes > 0 ? (receivedBytes / totalBytes).clamp(0.0, 1.0) : 0.0;
      if (forceNotify || nowMs - lastUiEmitMs >= 120) {
        lastUiEmitMs = nowMs;
        downloadState.value = OtaDownloadState(
          phase: phase,
          release: release,
          receivedBytes: receivedBytes,
          totalBytes: totalBytes,
          statusText: statusText,
          errorMessage: errorMessage,
          apkFilePath: apkFilePath,
          isDowngrade: isDowngrade,
        );
        if (onProgress != null && totalBytes > 0) {
          onProgress(ratio, receivedBytes, totalBytes);
        }
      }
    }

    emitState(
      phase: OtaDownloadPhase.downloading,
      statusText: activeDelta != null
          ? (receivedBytes > 0
              ? 'Smart Delta (${activeDelta.patchSize}) · Menyambung dari ${(receivedBytes / (1024 * 1024)).toStringAsFixed(1)} MB...'
              : 'Smart Delta (${activeDelta.patchSize}) · Memuat turun perubahan sahaja...')
          : (receivedBytes > 0
              ? 'Menyambung muat turun dari ${(receivedBytes / (1024 * 1024)).toStringAsFixed(1)} MB...'
              : 'Memulakan muat turun APK...'),
      forceNotify: true,
    );

    if (_inBackgroundMode) {
      SystemNoticeService.instance.show(
        'Memuat turun CloudeX v${release.version} di latar belakang...',
        type: SystemNoticeType.progress,
        progress: 0.02,
        persistent: true,
      );
    }
    await OtaNotificationService.showOtaDownloadProgress(
      versionName: release.version,
      progressPercent: 0,
      detail: 'Memulakan muat turun...',
    );

    try {
      while (!_cancelRequested) {
        IOSink? sink;
        http.Client? client;
        try {
          receivedBytes = await partFile.exists() ? await partFile.length() : 0;

          final effectiveToken = (targetUrl.contains(systemOtaRepoId) ||
                  targetUrl.contains('cloudex.bytex.work'))
              ? ''
              : token;

          // Always resolve a fresh pre-signed URL before each attempt/resume
          final downloadUrl = testHttpClientFactory != null
              ? targetUrl
              : await HfService.getDirectMediaUrl(
                  targetUrl,
                  token: effectiveToken,
                ).timeout(const Duration(seconds: 20));

          client = testHttpClientFactory != null
              ? testHttpClientFactory!()
              : http.Client();
          _activeClient = client;

          final request = http.Request('GET', Uri.parse(downloadUrl));
          if (effectiveToken.isNotEmpty &&
              !downloadUrl.contains('amazonaws.com') &&
              !downloadUrl.contains('cloudfront.net')) {
            request.headers['Authorization'] =
                'Bearer ${effectiveToken.trim()}';
          }
          if (receivedBytes > 0) {
            request.headers['Range'] = 'bytes=$receivedBytes-';
          }

          final response =
              await client.send(request).timeout(const Duration(seconds: 25));

          if (response.statusCode == 416) {
            final serverTotal =
                parseContentRangeTotal(response.headers['content-range']);
            if (serverTotal != null &&
                receivedBytes > 0 &&
                receivedBytes >= serverTotal) {
              totalBytes = serverTotal;
              break;
            }
            // Corrupt/oversized partial file -> restart cleanly
            if (await partFile.exists()) await partFile.delete();
            receivedBytes = 0;
            continue;
          }

          if (response.statusCode != 200 && response.statusCode != 206) {
            throw Exception(
              'Muat turun APK gagal (kod: ${response.statusCode})',
            );
          }

          final isPartial = response.statusCode == 206 && receivedBytes > 0;
          if (isPartial) {
            final rangeTotal =
                parseContentRangeTotal(response.headers['content-range']);
            final remainingLen = response.contentLength ?? 0;
            totalBytes = rangeTotal ??
                (remainingLen > 0
                    ? receivedBytes + remainingLen
                    : (totalBytes > 0 ? totalBytes : receivedBytes));
            sink = partFile.openWrite(mode: FileMode.append);
          } else {
            receivedBytes = 0;
            totalBytes = response.contentLength ?? 120 * 1024 * 1024;
            sink = partFile.openWrite(mode: FileMode.write);
          }

          final iterator = StreamIterator<List<int>>(response.stream);
          try {
            while (!_cancelRequested) {
              final hasNext =
                  await iterator.moveNext().timeout(chunkInactivityTimeout);
              if (!hasNext) break;
              final chunk = iterator.current;
              sink.add(chunk);
              receivedBytes += chunk.length;

              final ratio = totalBytes > 0
                  ? (receivedBytes / totalBytes).clamp(0.0, 1.0)
                  : 0.0;
              final pct = (ratio * 100).round();
              final recMb = (receivedBytes / (1024 * 1024)).toStringAsFixed(1);
              final totMb = (totalBytes / (1024 * 1024)).toStringAsFixed(1);

              emitState(
                phase: OtaDownloadPhase.downloading,
                statusText: '$recMb MB / $totMb MB ($pct%)',
              );

              if (pct >= lastNotifiedPct + 4 || pct == 100) {
                lastNotifiedPct = pct;
                if (_inBackgroundMode) {
                  SystemNoticeService.instance.show(
                    'OTA v${release.version}: $pct% ($recMb / $totMb MB)',
                    type: SystemNoticeType.progress,
                    progress: ratio,
                    persistent: true,
                  );
                }
                await OtaNotificationService.showOtaDownloadProgress(
                  versionName: release.version,
                  progressPercent: pct,
                  detail: '$recMb MB / $totMb MB ($pct%)',
                );
              }
            }
          } finally {
            await iterator.cancel();
          }

          await sink.flush();
          await sink.close();
          sink = null;
          client.close();
          _activeClient = null;

          if (_cancelRequested) {
            return '';
          }

          // Verify stream didn't truncate early without throwing
          if (totalBytes > 0 && receivedBytes < totalBytes) {
            throw const SocketException(
                'Connection closed before download completed');
          }

          // Complete!
          break;
        } catch (e) {
          try {
            await sink?.flush();
            await sink?.close();
          } catch (_) {}
          try {
            client?.close();
          } catch (_) {}
          _activeClient = null;

          if (_cancelRequested) {
            return '';
          }

          if (_isRecoverableNetworkError(e)) {
            receivedBytes = await partFile.exists()
                ? await partFile.length()
                : receivedBytes;
            final ratio = totalBytes > 0
                ? (receivedBytes / totalBytes).clamp(0.0, 1.0)
                : 0.0;
            final pct = (ratio * 100).round();
            final recMb = (receivedBytes / (1024 * 1024)).toStringAsFixed(1);
            final totMb = totalBytes > 0
                ? ' / ${(totalBytes / (1024 * 1024)).toStringAsFixed(1)} MB'
                : ' MB';
            final pausedDetail =
                'Tiada internet · Dijeda pada $pct% ($recMb$totMb). Menyambung automatik bila internet kembali...';

            emitState(
              phase: OtaDownloadPhase.waitingForNetwork,
              statusText: pausedDetail,
              forceNotify: true,
            );
            await OtaNotificationService.showOtaDownloadProgress(
              versionName: release.version,
              progressPercent: pct,
              detail: 'Tiada internet · Dijeda ($pct%), menunggu sambungan...',
            );
            if (_inBackgroundMode) {
              SystemNoticeService.instance.show(
                'OTA v${release.version} dijeda ($pct%) · Menunggu internet kembali...',
                type: SystemNoticeType.warning,
                progress: ratio > 0 ? ratio : null,
                persistent: true,
              );
            }

            // Wait until internet returns (or user cancels)
            while (!_cancelRequested) {
              await Future<void>.delayed(reconnectPollInterval);
              if (_cancelRequested) return '';
              if (await _hasInternetConnection()) {
                emitState(
                  phase: OtaDownloadPhase.downloading,
                  statusText:
                      'Internet kembali! Menyambung muat turun dari $pct%...',
                  forceNotify: true,
                );
                if (_inBackgroundMode) {
                  SystemNoticeService.instance.show(
                    'Internet kembali · Menyambung OTA v${release.version} ($pct%)...',
                    type: SystemNoticeType.progress,
                    progress: ratio > 0 ? ratio : null,
                    persistent: true,
                  );
                }
                break;
              }
            }
            continue;
          }

          rethrow;
        }
      }

      if (_cancelRequested) {
        return '';
      }

      if (await finalApkFile.exists()) {
        await finalApkFile.delete();
      }
      if (activeDelta != null && baseApkPath != null) {
        emitState(
          phase: OtaDownloadPhase.downloading,
          statusText: 'Patching & verifying APK (SHA-256)...',
          forceNotify: true,
        );
        try {
          if (Platform.isAndroid && testHttpClientFactory == null) {
            await _nativeChannel.invokeMapMethod<String, dynamic>(
              'applyApkDeltaPatch',
              {
                'patchPath': partFile.path,
                'outputPath': finalApkFile.path,
                'baseApkPath': baseApkPath,
                if (release.apkSha256 != null)
                  'expectedSha256': release.apkSha256,
              },
            );
          } else {
            await ApkDeltaPatcher.applyPatch(
              baseFile: File(baseApkPath),
              patchFile: partFile,
              outputFile: finalApkFile,
              expectedTargetSha256: release.apkSha256,
            );
          }
          try {
            if (await partFile.exists()) await partFile.delete();
          } catch (_) {}
        } catch (patchErr) {
          debugPrint(
              '[OTA] Smart Delta apply failed ($patchErr), falling back to full APK...');
          try {
            if (await partFile.exists()) await partFile.delete();
            if (await finalApkFile.exists()) await finalApkFile.delete();
          } catch (_) {}
          _activeDownloadRunning = false;
          _activeClient = null;
          return await downloadResumableApk(
            release: release,
            token: token,
            isDowngrade: isDowngrade,
            background: _inBackgroundMode,
            onProgress: onProgress,
            autoInstallOnComplete: autoInstallOnComplete,
            allowDelta: false,
          );
        }
      } else {
        await partFile.rename(finalApkFile.path);
      }

      if (release.apkSha256 != null && release.apkSha256!.trim().isNotEmpty) {
        final actualSha256 =
            (await sha256.bind(finalApkFile.openRead()).first).toString();
        if (actualSha256.toLowerCase() !=
            release.apkSha256!.trim().toLowerCase()) {
          await finalApkFile.delete();
          throw StateError('Downloaded APK failed SHA-256 verification.');
        }
      }

      emitState(
        phase: OtaDownloadPhase.readyToInstall,
        statusText: 'Download complete! Opening Android installer...',
        apkFilePath: finalApkFile.path,
        forceNotify: true,
      );

      await OtaNotificationService.cancelOtaDownloadProgress();
      await OtaNotificationService.showUpdateReadyNotification(
        versionName: release.version,
        notes: release.releaseNotes,
        apkFilePath: finalApkFile.path,
      );
      if (_inBackgroundMode) {
        SystemNoticeService.instance.show(
          'OTA v${release.version} siap dimuat turun! Membuka pemasang...',
          type: SystemNoticeType.success,
        );
      }

      if (autoInstallOnComplete) {
        if (isDowngrade) {
          await _nativeChannel.invokeMethod('prepareDowngrade', {
            'filePath': finalApkFile.path,
            'versionName': release.version,
          });
        } else {
          await installApkFile(finalApkFile.path);
        }
      }

      return finalApkFile.path;
    } catch (e) {
      if (activeDelta != null && !_cancelRequested) {
        debugPrint(
            '[OTA] Smart Delta download failed ($e), falling back to full APK...');
        try {
          if (await partFile.exists()) await partFile.delete();
        } catch (_) {}
        _activeDownloadRunning = false;
        _activeClient = null;
        return downloadResumableApk(
          release: release,
          token: token,
          isDowngrade: isDowngrade,
          background: _inBackgroundMode,
          onProgress: onProgress,
          autoInstallOnComplete: autoInstallOnComplete,
          allowDelta: false,
        );
      }
      await OtaNotificationService.cancelOtaDownloadProgress();
      emitState(
        phase: OtaDownloadPhase.failed,
        statusText: 'Muat turun gagal',
        errorMessage: e.toString(),
        forceNotify: true,
      );
      if (_inBackgroundMode) {
        SystemNoticeService.instance.show(
          'Muat turun OTA gagal: $e',
          type: SystemNoticeType.error,
        );
      }
      rethrow;
    } finally {
      _activeDownloadRunning = false;
      _activeClient = null;
    }
  }

  /// Download the APK with resumable progress streaming and invoke native Android package installer.
  Future<void> downloadAndInstall({
    required OtaReleaseInfo release,
    String token = '',
    bool isDowngrade = false,
    required void Function(double progress, int receivedBytes, int totalBytes)
        onProgress,
  }) async {
    await downloadResumableApk(
      release: release,
      token: token,
      isDowngrade: isDowngrade,
      background: false,
      onProgress: onProgress,
    );
  }

  /// Invoke native Android package installer for an already downloaded APK.
  static Future<void> installApkFile(String filePath) async {
    await _nativeChannel.invokeMethod('installApk', {
      'filePath': filePath,
    });
  }

  /// Download OTA APK in background (with auto-pause/resume on internet drop)
  /// so the user can keep using CloudeX while downloading.
  Future<void> downloadInBackground({
    required OtaReleaseInfo release,
    String token = '',
    bool isDowngrade = false,
  }) async {
    try {
      await downloadResumableApk(
        release: release,
        token: token,
        isDowngrade: isDowngrade,
        background: true,
      );
    } catch (_) {
      // Handled via downloadState + SystemNoticeService
    }
  }

  /// Display adaptive Light/Dark OTA Update modal dialog
  static Future<void> showUpdateDialog(
    BuildContext context,
    OtaReleaseInfo release, {
    String token = '',
    bool isDowngrade = false,
    VoidCallback? onOpenVersionScreen,
  }) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.56),
      builder: (ctx) => _OtaUpdateDialog(
          release: release,
          token: token,
          isDowngrade: isDowngrade,
          onOpenVersionScreen: onOpenVersionScreen),
    );
  }
}

class _OtaUpdateDialog extends StatefulWidget {
  final OtaReleaseInfo release;
  final String token;
  final bool isDowngrade;
  final VoidCallback? onOpenVersionScreen;

  const _OtaUpdateDialog({
    required this.release,
    required this.token,
    this.isDowngrade = false,
    this.onOpenVersionScreen,
  });

  @override
  State<_OtaUpdateDialog> createState() => _OtaUpdateDialogState();
}

class _OtaUpdateDialogState extends State<_OtaUpdateDialog> {
  Future<void> _startUpdate() async {
    if (widget.onOpenVersionScreen != null && !widget.isDowngrade) {
      Navigator.pop(context);
      widget.onOpenVersionScreen!();
      return;
    }

    final current = OtaUpdateService.downloadState.value;
    if (current.matchesRelease(widget.release) &&
        current.phase == OtaDownloadPhase.readyToInstall &&
        current.apkFilePath != null &&
        await File(current.apkFilePath!).exists()) {
      await OtaUpdateService.installApkFile(current.apkFilePath!);
      return;
    }

    try {
      await OtaUpdateService().downloadResumableApk(
        release: widget.release,
        token: widget.token,
        isDowngrade: widget.isDowngrade,
        background: false,
      );
    } catch (_) {
      // Error state is already emitted to OtaUpdateService.downloadState
    }
  }

  void _minimizeToBackground(bool isActiveDownload) {
    if (isActiveDownload) {
      OtaUpdateService.moveDownloadToBackground();
      Navigator.pop(context);
    } else {
      Navigator.pop(context);
      OtaUpdateService().downloadInBackground(
        release: widget.release,
        token: widget.token,
        isDowngrade: widget.isDowngrade,
      );
    }
  }

  List<String> _parseReleaseNotes(String raw) {
    final lines = raw
        .replaceAll('\r\n', '\n')
        .split('\n')
        .map((l) => l.trim().replaceFirst(RegExp(r'^[-*•]\s*'), ''))
        .where((l) => l.isNotEmpty)
        .toList();
    return lines;
  }

  @override
  Widget build(BuildContext context) {
    final isDowngrade = widget.isDowngrade;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Adaptive WCAG AA/AAA verified surface & text tokens
    final dialogBg = isDark ? const Color(0xFF141417) : const Color(0xFFFFFFFF);
    final wellBg = isDark ? const Color(0xFF1C1C21) : const Color(0xFFF4F4F6);
    final hairline = isDark ? const Color(0xFF2A2A32) : const Color(0xFFE4E4E7);
    final primaryText =
        isDark ? const Color(0xFFF4F4F2) : const Color(0xFF141416);
    final secondaryText =
        isDark ? const Color(0xFFA8A8B3) : const Color(0xFF52525B);
    final changelogText =
        isDark ? const Color(0xFFE2E2E8) : const Color(0xFF27272A);

    final accentFill = isDowngrade
        ? (isDark ? const Color(0xFFF59E0B) : const Color(0xFFB45309))
        : (isDark ? const Color(0xFFF4F4F6) : const Color(0xFF141417));
    final accentFg = (isDowngrade && isDark) || (!isDowngrade && isDark)
        ? const Color(0xFF141417)
        : const Color(0xFFFFFFFF);
    final badgeBg = isDowngrade
        ? accentFill.withValues(alpha: isDark ? 0.16 : 0.12)
        : wellBg;
    final badgeFg = isDowngrade
        ? (isDark ? const Color(0xFFF59E0B) : const Color(0xFFB45309))
        : primaryText;

    final warnBg = isDark ? const Color(0xFF292114) : const Color(0xFFFEF3C7);
    final warnText = isDark ? const Color(0xFFFDE68A) : const Color(0xFF78350F);
    final errBg = isDark ? const Color(0xFF2A1618) : const Color(0xFFFEE2E2);
    final errText = isDark ? const Color(0xFFFCA5A5) : const Color(0xFFB91C1C);

    final notesList = _parseReleaseNotes(widget.release.releaseNotes);
    final dateShort = widget.release.releaseDate.split('T').first.trim();
    final matchedDelta = widget.release.findMatchingDelta(
      installedVersionCode: OtaUpdateService.currentVersionCode,
    );
    final sizeDisplay =
        matchedDelta != null && matchedDelta.patchSize.isNotEmpty
            ? 'Smart Delta ${matchedDelta.patchSize}'
            : widget.release.fileSize;
    final metaParts = <String>[
      'v${widget.release.version}',
      'Build #${widget.release.versionCode}',
      if (sizeDisplay.trim().isNotEmpty) sizeDisplay,
      if (dateShort.isNotEmpty) dateShort,
    ];

    return ValueListenableBuilder<OtaDownloadState>(
      valueListenable: OtaUpdateService.downloadState,
      builder: (context, dlState, _) {
        final forThisRelease = dlState.matchesRelease(widget.release);
        final isDownloading =
            forThisRelease && dlState.phase == OtaDownloadPhase.downloading;
        final isWaitingOffline = forThisRelease &&
            dlState.phase == OtaDownloadPhase.waitingForNetwork;
        final isActive = isDownloading || isWaitingOffline;
        final isReady =
            forThisRelease && dlState.phase == OtaDownloadPhase.readyToInstall;
        final error = forThisRelease && dlState.phase == OtaDownloadPhase.failed
            ? dlState.errorMessage
            : null;
        final progress = forThisRelease ? dlState.progress : 0.0;
        final statusText =
            forThisRelease ? dlState.statusText : 'Ready to update';

        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): () {
              if (isActive) {
                OtaUpdateService.moveDownloadToBackground();
              }
              Navigator.pop(context);
            },
          },
          child: Focus(
            autofocus: true,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
                  child: Material(
                    color: dialogBg,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                      side: BorderSide(color: hairline, width: 1),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: widget.onOpenVersionScreen != null && !isActive
                          ? () {
                              Navigator.pop(context);
                              widget.onOpenVersionScreen!();
                            }
                          : null,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Top Header Row: Flat Icon + Title + Close/Minimize Trigger
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: badgeBg,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: badgeFg.withValues(alpha: 0.28),
                                      width: 1,
                                    ),
                                  ),
                                  alignment: Alignment.center,
                                  child: Icon(
                                    isDowngrade
                                        ? CupertinoIcons.arrow_counterclockwise
                                        : CupertinoIcons.arrow_down_to_line,
                                    color: badgeFg,
                                    size: 21,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        isDowngrade
                                            ? 'Reinstall Version'
                                            : 'Update Available',
                                        style: TextStyle(
                                          color: primaryText,
                                          fontSize: 18,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: -0.3,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        metaParts.join(' · '),
                                        style: TextStyle(
                                          color: secondaryText,
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w500,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures()
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Semantics(
                                  button: true,
                                  label: isActive
                                      ? 'Continue download in background'
                                      : 'Close update dialog',
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(10),
                                    onTap: () {
                                      if (isActive) {
                                        OtaUpdateService
                                            .moveDownloadToBackground();
                                      }
                                      Navigator.pop(context);
                                    },
                                    child: SizedBox(
                                      width: 44,
                                      height: 44,
                                      child: Icon(
                                        CupertinoIcons.xmark,
                                        size: 18,
                                        color: secondaryText,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),

                            if (isDowngrade) ...[
                              const SizedBox(height: 14),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(11),
                                decoration: BoxDecoration(
                                  color: warnBg,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(
                                      CupertinoIcons
                                          .exclamationmark_triangle_fill,
                                      color: warnText,
                                      size: 16,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'Android may block direct downgrades. If the installer rejects it, uninstall the newer build first.',
                                        style: TextStyle(
                                          color: warnText,
                                          fontSize: 12,
                                          height: 1.38,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],

                            const SizedBox(height: 16),
                            Text(
                              "What's New",
                              style: TextStyle(
                                color: primaryText,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 8),

                            // Clean Structured Release Notes Well
                            Container(
                              width: double.infinity,
                              constraints: const BoxConstraints(maxHeight: 245),
                              padding: const EdgeInsets.all(13),
                              decoration: BoxDecoration(
                                color: wellBg,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: hairline, width: 1),
                              ),
                              child: notesList.isEmpty
                                  ? Text(
                                      'Performance and stability improvements for v${widget.release.version}.',
                                      style: TextStyle(
                                        color: changelogText,
                                        fontSize: 13,
                                        height: 1.45,
                                      ),
                                    )
                                  : Scrollbar(
                                      thumbVisibility: notesList.length > 2,
                                      child: SingleChildScrollView(
                                        padding:
                                            const EdgeInsets.only(right: 6),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            for (int i = 0;
                                                i < notesList.length;
                                                i++) ...[
                                              if (i > 0)
                                                const SizedBox(height: 7),
                                              Row(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Padding(
                                                    padding:
                                                        const EdgeInsets.only(
                                                            top: 6, right: 8),
                                                    child: Container(
                                                      width: 5,
                                                      height: 5,
                                                      decoration: BoxDecoration(
                                                        color: badgeFg,
                                                        shape: BoxShape.circle,
                                                      ),
                                                    ),
                                                  ),
                                                  Expanded(
                                                    child: Text(
                                                      notesList[i],
                                                      style: TextStyle(
                                                        color: changelogText,
                                                        fontSize: 13,
                                                        height: 1.42,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ),
                            ),

                            if (isActive || isReady) ...[
                              const SizedBox(height: 16),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: LinearProgressIndicator(
                                  value: isReady
                                      ? 1.0
                                      : (progress > 0 ? progress : null),
                                  backgroundColor: hairline,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    isWaitingOffline
                                        ? const Color(0xFFF59E0B)
                                        : accentFill,
                                  ),
                                  minHeight: 7,
                                ),
                              ),
                              const SizedBox(height: 8),
                              if (isWaitingOffline)
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 8),
                                  decoration: BoxDecoration(
                                    color: warnBg,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Icon(
                                        CupertinoIcons.wifi_slash,
                                        color: warnText,
                                        size: 15,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          statusText,
                                          style: TextStyle(
                                            color: warnText,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            height: 1.35,
                                            fontFeatures: const [
                                              FontFeature.tabularFigures()
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              else
                                Text(
                                  statusText,
                                  style: TextStyle(
                                    color: secondaryText,
                                    fontSize: 12.5,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures()
                                    ],
                                  ),
                                ),
                            ] else if (error != null) ...[
                              const SizedBox(height: 14),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(11),
                                decoration: BoxDecoration(
                                  color: errBg,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(
                                      CupertinoIcons.xmark_circle_fill,
                                      color: errText,
                                      size: 16,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        error,
                                        style: TextStyle(
                                          color: errText,
                                          fontSize: 12,
                                          height: 1.38,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],

                            const SizedBox(height: 18),

                            // Primary & Secondary Actions (>= 44px touch targets)
                            Row(
                              children: [
                                if (!isActive) ...[
                                  Expanded(
                                    child: OutlinedButton(
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: primaryText,
                                        minimumSize: const Size(0, 48),
                                        side: BorderSide(
                                            color: hairline, width: 1),
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(12),
                                        ),
                                      ),
                                      onPressed: () => Navigator.pop(context),
                                      child: const Text(
                                        'Later',
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                ] else ...[
                                  Expanded(
                                    child: OutlinedButton(
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: errText,
                                        minimumSize: const Size(0, 48),
                                        side: BorderSide(
                                          color: errText.withValues(alpha: 0.4),
                                          width: 1,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(12),
                                        ),
                                      ),
                                      onPressed: () async {
                                        await OtaUpdateService
                                            .cancelActiveDownload();
                                      },
                                      child: const Text(
                                        'Cancel',
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                ],
                                Expanded(
                                  flex: 2,
                                  child: ElevatedButton(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: accentFill,
                                      foregroundColor: accentFg,
                                      disabledBackgroundColor:
                                          accentFill.withValues(alpha: 0.45),
                                      disabledForegroundColor:
                                          accentFg.withValues(alpha: 0.7),
                                      elevation: 0,
                                      minimumSize: const Size(0, 48),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    ),
                                    onPressed: isActive
                                        ? () => _minimizeToBackground(true)
                                        : _startUpdate,
                                    child: Text(
                                      isActive
                                          ? 'Use CloudeX (Background)'
                                          : (isReady
                                              ? 'Install Now'
                                              : (error != null
                                                  ? 'Retry Download'
                                                  : (isDowngrade
                                                      ? 'Downgrade Now'
                                                      : 'Install Update'))),
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),

                            if (!isActive && !isReady) ...[
                              const SizedBox(height: 6),
                              SizedBox(
                                width: double.infinity,
                                child: TextButton.icon(
                                  style: TextButton.styleFrom(
                                    foregroundColor: secondaryText,
                                    minimumSize: const Size(0, 44),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                  onPressed: () => _minimizeToBackground(false),
                                  icon: Icon(
                                    CupertinoIcons.arrow_down_circle,
                                    size: 16,
                                    color: secondaryText,
                                  ),
                                  label: Text(
                                    'Download in Background',
                                    style: TextStyle(
                                      color: secondaryText,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
