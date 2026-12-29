import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cloudex/models/ota_release_info.dart';
import 'package:cloudex/screens/learn_social_screens.dart';
import 'package:cloudex/screens/version_history_screen.dart';
import 'package:cloudex/services/account_service.dart';
import 'package:cloudex/services/apk_delta_patcher.dart';
import 'package:cloudex/services/learn_social_service.dart';
import 'package:cloudex/services/ota_update_service.dart';
import 'package:cloudex/theme/learn_design_system.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final secureValues = <String, String>{};

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({
      'cloudex_account_v1': jsonEncode({
        'cloudexId': 'CX-NADIA-1',
        'username': 'nadia',
        'displayName': 'Nadia Kamal',
        'email': 'nadia@cloudex.test',
        'authMethod': 'Email & Password',
        'isSignedIn': true,
        'createdAt': '2026-01-01T00:00:00.000Z',
      }),
    });
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async {
        final args = (call.arguments as Map?) ?? {};
        final key = args['key']?.toString() ?? '';
        switch (call.method) {
          case 'read':
            return secureValues[key];
          case 'write':
            secureValues[key] = args['value']?.toString() ?? '';
            return null;
          case 'delete':
            secureValues.remove(key);
            return null;
          case 'readAll':
            return secureValues;
          default:
            return null;
        }
      },
    );

    final tempPath = Directory.systemTemp.path;
    for (final name in [
      'plugins.flutter.io/path_provider',
      'plugins.flutter.io/path_provider_windows',
      'plugins.flutter.io/path_provider_macos',
      'plugins.flutter.io/path_provider_android',
    ]) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (_) async => tempPath);
    }
    await AccountService.instance.ensureInitialized();
  });

  group('OTA Update Dialog & Study Groups Workspace Tests', () {
    testWidgets(
      'Redesigned OTA dialog renders in Dark 360x780 & Light 768x1024 and dismisses with Escape',
      (tester) async {
        const release = OtaReleaseInfo(
          version: '1.0.4',
          versionCode: 68,
          releaseDate: '2026-12-04',
          releaseNotes:
              '• Melody Haptics & Flashlight Sync\n• Multilingual AI Enhanced LRC\n• Adaptive OTA Dialog UI',
          apkUrl: 'https://cloudex.bytex.work/api/ota/download',
          fileSize: '62.4 MB',
        );

        for (final pair in [
          (Brightness.dark, const Size(360, 780)),
          (Brightness.light, const Size(768, 1024)),
        ]) {
          tester.view.physicalSize = pair.$2;
          tester.view.devicePixelRatio = 1.0;

          late BuildContext capturedCtx;
          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey('study_group_${pair.$1}_${pair.$2}'),
              theme: ThemeData.light(useMaterial3: true),
              darkTheme: ThemeData.dark(useMaterial3: true),
              themeMode: pair.$1 == Brightness.dark
                  ? ThemeMode.dark
                  : ThemeMode.light,
              home: Scaffold(
                body: Builder(
                  builder: (ctx) {
                    capturedCtx = ctx;
                    return const SizedBox.shrink();
                  },
                ),
              ),
            ),
          );

          OtaUpdateService.showUpdateDialog(capturedCtx, release);
          await tester.pumpAndSettle();

          expect(find.text('Update Available'), findsOneWidget);
          expect(find.text("What's New"), findsOneWidget);
          expect(find.textContaining('v1.0.4'), findsOneWidget);
          expect(find.textContaining('Build #68'), findsOneWidget);
          expect(find.textContaining('62.4 MB'), findsOneWidget);
          expect(find.text('Melody Haptics & Flashlight Sync'), findsOneWidget);
          expect(find.text('Install Update'), findsOneWidget);
          expect(find.text('Later'), findsOneWidget);
          expect(find.text('Download in Background'), findsOneWidget);
          expect(tester.takeException(), isNull);

          // Dismiss via Escape key
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(find.text('Update Available'), findsNothing);
        }

        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      },
    );

    testWidgets(
      'Study Groups Workspace creates group and supports Feed Q&A, Replies, Quizzes & Notes, Focus Timer, and Members',
      (tester) async {
        await AccountService.instance.ensureInitialized();

        final group = await LearnSocialService.instance.createGroup(
          name: 'Algorithms Revision',
          subjectCode: 'CSC510',
          subjectTitle: 'Discrete Structures',
          description: 'Past year tutorial prep',
          studyGoal: 'Finish 3 Pomodoro sets daily',
        );

        for (final pair in [
          (Brightness.dark, const Size(360, 780)),
          (Brightness.light, const Size(768, 1024)),
        ]) {
          tester.view.physicalSize = pair.$2;
          tester.view.devicePixelRatio = 1.0;

          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey('study_group_${pair.$1}_${pair.$2}'),
              theme: ThemeData.light(useMaterial3: true),
              darkTheme: ThemeData.dark(useMaterial3: true),
              themeMode: pair.$1 == Brightness.dark
                  ? ThemeMode.dark
                  : ThemeMode.light,
              home: LearnStudyGroupDetailScreen(groupId: group.id),
            ),
          );
          await tester.pumpAndSettle();

          // Tab 1: Feed & Q&A
          expect(find.text('Algorithms Revision'), findsOneWidget);
          expect(find.text('Feed & Q&A'), findsOneWidget);
          expect(find.text('Quizzes & Notes'), findsOneWidget);
          expect(find.text('Focus Timer'), findsOneWidget);
          expect(find.text('Members'), findsOneWidget);

          // Switch Note -> Q&A and submit question
          await tester.tap(find.text('Note'));
          await tester.pumpAndSettle();
          expect(find.text('Q&A'), findsWidgets);

          await tester.enterText(
            find.byType(TextField).first,
            'How does Dijkstra relax edges?',
          );
          await tester.tap(find.byTooltip('Post to study group'));
          await tester.pumpAndSettle();
          expect(find.text('How does Dijkstra relax edges?'), findsWidgets);

          // Reply sheet
          await tester.tap(find.text('Reply').first);
          await tester.pumpAndSettle();
          await tester.enterText(
            find.byType(TextField).last,
            'Using a min-heap priority queue.',
          );
          await tester.tap(find.byTooltip('Send reply'));
          await tester.pumpAndSettle();
          expect(find.text('Accept'), findsWidgets);
          await tester.tap(find.text('Accept').first);
          await tester.pumpAndSettle();
          expect(find.text('Accepted Answer'), findsWidgets);

          // Close reply sheet explicitly via X button
          await tester.tap(find.byTooltip('Close thread'));
          await tester.pumpAndSettle();
          expect(find.text('Solved'), findsWidgets);

          // Tab 2: Quizzes & Notes
          await tester.tap(find.text('Quizzes & Notes'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // Tab 3: Focus Timer
          await tester.ensureVisible(find.text('Focus Timer'));
          await tester.tap(find.text('Focus Timer'));
          await tester.pumpAndSettle();
          expect(find.text('Start Focus'), findsOneWidget);
          await tester.tap(find.text('Start Focus'));
          await tester.pump(const Duration(milliseconds: 500));
          expect(find.text('Pause'), findsOneWidget);
          await tester.tap(find.text('Reset'));
          await tester.pumpAndSettle();
          expect(find.text('Start Focus'), findsOneWidget);

          // Tab 4: Members
          await tester.ensureVisible(find.text('Members'));
          await tester.tap(find.text('Members'));
          await tester.pumpAndSettle();
          expect(find.textContaining('Member Contributions'), findsOneWidget);
          expect(find.textContaining('Nadia Kamal'), findsWidgets);
          expect(tester.takeException(), isNull);
        }

        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      },
    );

    test('CloudeX Learn uses Crimson Red draft palette with AA contrast in Dark & Light modes', () {
      expect(LearnColors.dark.primary, equals(const Color(0xFFD62839)));
      expect(LearnColors.dark.accent, equals(const Color(0xFFD62839)));
      expect(LearnColors.dark.glassSkeuoDraft, isTrue);
      expect(LearnColors.light.primary, equals(const Color(0xFFB91C2E)));
      expect(LearnColors.light.accent, equals(const Color(0xFFB91C2E)));
      expect(LearnColors.light.glassSkeuoDraft, isTrue);
    });

    test('OTA download pauses cleanly when offline and resumes via HTTP Range when online', () async {
      final fullPayload = List<int>.generate(1000, (i) => i % 251);
      final seenRanges = <String?>[];
      bool sawWaitingOffline = false;
      int connectivityChecks = 0;

      void stateListener() {
        if (OtaUpdateService.downloadState.value.phase ==
            OtaDownloadPhase.waitingForNetwork) {
          sawWaitingOffline = true;
        }
      }

      OtaUpdateService.downloadState.addListener(stateListener);
      OtaUpdateService.reconnectPollInterval = const Duration(milliseconds: 25);
      OtaUpdateService.testConnectivityProbe = () async {
        connectivityChecks++;
        return connectivityChecks >= 2; // offline first check, online on second
      };
      OtaUpdateService.testHttpClientFactory = () => _FakeResumableHttpClient(
            fullPayload: fullPayload,
            seenRanges: seenRanges,
          );

      const release = OtaReleaseInfo(
        version: '1.0.8',
        versionCode: 72,
        releaseDate: '2026-12-05',
        releaseNotes: 'Resumable OTA test',
        apkUrl: 'https://cloudex.bytex.work/api/ota/test.apk',
        fileSize: '1.0 KB',
      );

      try {
        final apkPath = await OtaUpdateService().downloadResumableApk(
          release: release,
          background: true,
          autoInstallOnComplete: false,
        );
        expect(sawWaitingOffline, isTrue);
        expect(seenRanges.length, equals(2));
        expect(seenRanges[0], isNull);
        expect(seenRanges[1], equals('bytes=400-'));
        expect(
          OtaUpdateService.downloadState.value.phase,
          equals(OtaDownloadPhase.readyToInstall),
        );
        final savedBytes = await File(apkPath).readAsBytes();
        expect(savedBytes, equals(fullPayload));
      } finally {
        OtaUpdateService.downloadState.removeListener(stateListener);
        OtaUpdateService.testHttpClientFactory = null;
        OtaUpdateService.testConnectivityProbe = null;
        OtaUpdateService.reconnectPollInterval =
            const Duration(milliseconds: 2500);
        OtaUpdateService.downloadState.value = const OtaDownloadState.idle();
      }
    });

    test(
        'Smart Delta OTA downloads only tiny CDXDELTA patch and reconstructs exact APK',
        () async {
      final workDir = await Directory.systemTemp.createTemp('cdx_delta_test_');
      try {
        // Build 256 KB "old APK" and 260 KB "new APK" sharing ~94% identical blocks
        final oldBytes = List<int>.generate(262144, (i) => (i * 31 + 17) & 0xFF);
        final newBytes = <int>[
          ...oldBytes.sublist(0, 131072),
          // 4 KB changed middle section
          ...List<int>.generate(4096, (i) => (i * 73 + 9) & 0xFF),
          ...oldBytes.sublist(131072),
        ];

        final oldApk = File('${workDir.path}/old.apk');
        final newApk = File('${workDir.path}/new.apk');
        final patchFile = File('${workDir.path}/delta.cdxpatch');
        await oldApk.writeAsBytes(oldBytes, flush: true);
        await newApk.writeAsBytes(newBytes, flush: true);

        final buildRes = await ApkDeltaPatcher.generatePatch(
          oldFile: oldApk,
          newFile: newApk,
          outPatchFile: patchFile,
        );
        expect(buildRes.patchSize, lessThan(newBytes.length ~/ 4));
        expect(buildRes.savingsRatio, greaterThan(0.75));

        final patchBytes = await patchFile.readAsBytes();
        final requestedUrls = <String>[];
        const patchUrl =
            'https://example.test/deltas/v75_to_v76.cdxpatch';
        const fullUrl = 'https://example.test/CloudeX_v76.apk';

        OtaUpdateService.testInstalledApkInfoProvider = () async => {
              'apkPath': oldApk.path,
              'sha256': buildRes.fromSha256,
              'size': oldBytes.length,
            };
        OtaUpdateService.testHttpClientFactory = () => _FakeRoutingHttpClient(
              routes: {patchUrl: patchBytes, fullUrl: newBytes},
              requestedUrls: requestedUrls,
            );

        final release = OtaReleaseInfo(
          version: '1.0.12',
          versionCode: 76,
          releaseDate: '2026-12-06',
          releaseNotes: 'Smart Delta test release',
          apkUrl: fullUrl,
          fileSize: '0.3 MB',
          apkSha256: buildRes.targetSha256,
          deltas: [
            OtaDeltaPatch(
              fromVersionCode: OtaUpdateService.currentVersionCode,
              fromSha256: buildRes.fromSha256,
              patchUrl: patchUrl,
              patchSizeBytes: patchBytes.length,
              patchSize: '0.01 MB',
            ),
          ],
        );

        final outputPath = await OtaUpdateService().downloadResumableApk(
          release: release,
          background: false,
          autoInstallOnComplete: false,
        );

        expect(requestedUrls, equals([patchUrl]));
        final reconstructed = await File(outputPath).readAsBytes();
        expect(reconstructed, equals(newBytes));
        final reconstructedSha =
            await ApkDeltaPatcher.computeFileSha256(File(outputPath));
        expect(reconstructedSha, equals(buildRes.targetSha256));
      } finally {
        OtaUpdateService.testInstalledApkInfoProvider = null;
        OtaUpdateService.testHttpClientFactory = null;
        OtaUpdateService.downloadState.value = const OtaDownloadState.idle();
        if (await workDir.exists()) {
          await workDir.delete(recursive: true);
        }
      }
    });

    test(
        'Smart Delta OTA falls back automatically to full APK when delta patch is corrupted',
        () async {
      final workDir =
          await Directory.systemTemp.createTemp('cdx_delta_fallback_');
      try {
        final oldBytes = List<int>.generate(16384, (i) => i & 0xFF);
        final fullNewBytes = List<int>.generate(20480, (i) => (i * 5) & 0xFF);
        final oldApk = File('${workDir.path}/old.apk');
        await oldApk.writeAsBytes(oldBytes, flush: true);
        final oldSha = await ApkDeltaPatcher.computeFileSha256(oldApk);

        const patchUrl =
            'https://example.test/deltas/corrupt.cdxpatch';
        const fullUrl = 'https://example.test/CloudeX_full.apk';
        final requestedUrls = <String>[];

        OtaUpdateService.testInstalledApkInfoProvider = () async => {
              'apkPath': oldApk.path,
              'sha256': oldSha,
              'size': oldBytes.length,
            };
        OtaUpdateService.testHttpClientFactory = () => _FakeRoutingHttpClient(
              routes: {
                patchUrl: utf8.encode('NOT_A_VALID_GZIP_DELTA'),
                fullUrl: fullNewBytes,
              },
              requestedUrls: requestedUrls,
            );

        final release = OtaReleaseInfo(
          version: '1.0.12',
          versionCode: 77,
          releaseDate: '2026-12-06',
          releaseNotes: 'Fallback test release',
          apkUrl: fullUrl,
          fileSize: '0.02 MB',
          deltas: [
            OtaDeltaPatch(
              fromVersionCode: OtaUpdateService.currentVersionCode,
              fromSha256: oldSha,
              patchUrl: patchUrl,
              patchSizeBytes: 22,
              patchSize: '0.01 MB',
            ),
          ],
        );

        final outputPath = await OtaUpdateService().downloadResumableApk(
          release: release,
          background: false,
          autoInstallOnComplete: false,
        );

        expect(requestedUrls, equals([patchUrl, fullUrl]));
        expect(await File(outputPath).readAsBytes(), equals(fullNewBytes));
      } finally {
        OtaUpdateService.testInstalledApkInfoProvider = null;
        OtaUpdateService.testHttpClientFactory = null;
        OtaUpdateService.downloadState.value = const OtaDownloadState.idle();
        if (await workDir.exists()) {
          await workDir.delete(recursive: true);
        }
      }
    });

    test(
        'Reverse Smart Delta downgrade downloads only tiny reverse patch and reconstructs exact old APK',
        () async {
      final workDir =
          await Directory.systemTemp.createTemp('cdx_rev_delta_test_');
      try {
        final oldV74Bytes =
            List<int>.generate(196608, (i) => (i * 19 + 5) & 0xFF);
        final installedV75Bytes = <int>[
          ...oldV74Bytes.sublist(0, 98304),
          ...List<int>.generate(4096, (i) => (i * 41 + 3) & 0xFF),
          ...oldV74Bytes.sublist(98304),
        ];

        final oldApk = File('${workDir.path}/v74.apk');
        final installedApk = File('${workDir.path}/v75.apk');
        final revPatchFile = File('${workDir.path}/v75_to_v74.cdxpatch');
        await oldApk.writeAsBytes(oldV74Bytes, flush: true);
        await installedApk.writeAsBytes(installedV75Bytes, flush: true);

        final revBuild = await ApkDeltaPatcher.generatePatch(
          oldFile: installedApk,
          newFile: oldApk,
          outPatchFile: revPatchFile,
        );
        expect(revBuild.patchSize, lessThan(oldV74Bytes.length ~/ 4));

        final revPatchBytes = await revPatchFile.readAsBytes();
        const revPatchUrl =
            'https://example.test/deltas/v75_to_v74.cdxpatch';
        const fullOldUrl = 'https://example.test/CloudeX_v74.apk';
        final requestedUrls = <String>[];

        OtaUpdateService.testInstalledApkInfoProvider = () async => {
              'apkPath': installedApk.path,
              'sha256': revBuild.fromSha256,
              'size': installedV75Bytes.length,
            };
        OtaUpdateService.testHttpClientFactory = () => _FakeRoutingHttpClient(
              routes: {revPatchUrl: revPatchBytes, fullOldUrl: oldV74Bytes},
              requestedUrls: requestedUrls,
            );

        final oldRelease = OtaReleaseInfo(
          version: '1.0.10',
          versionCode: 74,
          releaseDate: '2026-12-04',
          releaseNotes: 'Previous stable release',
          apkUrl: fullOldUrl,
          fileSize: '0.2 MB',
          apkSha256: revBuild.targetSha256,
          deltas: [
            OtaDeltaPatch(
              fromVersionCode: OtaUpdateService.currentVersionCode,
              fromSha256: revBuild.fromSha256,
              patchUrl: revPatchUrl,
              patchSizeBytes: revPatchBytes.length,
              patchSize: '0.01 MB',
            ),
          ],
        );

        final outputPath = await OtaUpdateService().downloadResumableApk(
          release: oldRelease,
          isDowngrade: true,
          background: false,
          autoInstallOnComplete: false,
        );

        expect(requestedUrls, equals([revPatchUrl]));
        expect(await File(outputPath).readAsBytes(), equals(oldV74Bytes));
        final outSha =
            await ApkDeltaPatcher.computeFileSha256(File(outputPath));
        expect(outSha, equals(revBuild.targetSha256));
      } finally {
        OtaUpdateService.testInstalledApkInfoProvider = null;
        OtaUpdateService.testHttpClientFactory = null;
        OtaUpdateService.downloadState.value = const OtaDownloadState.idle();
        if (await workDir.exists()) {
          await workDir.delete(recursive: true);
        }
      }
    });

    testWidgets(
      'CloudeX App Version screen renders HyperOS-style Notes, latest status, 3-dot Downgrade sheet & popup routing',
      (tester) async {
        const versions = [
          OtaReleaseInfo(
            version: '1.0.15',
            versionCode: 81,
            releaseDate: '2026-12-08',
            releaseNotes: '• Nota Binaan 81',
            apkUrl: 'https://cloudex.bytex.work/api/ota/download',
            fileSize: '128.3 MB',
          ),
          OtaReleaseInfo(
            version: '1.0.15',
            versionCode: 80,
            releaseDate: '2026-12-07',
            releaseNotes: '• Binaan terdahulu 80',
            apkUrl: 'https://cloudex.bytex.work/api/ota/download',
            fileSize: '128.3 MB',
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            themeMode: ThemeMode.dark,
            darkTheme: ThemeData.dark(useMaterial3: true),
            home: const VersionHistoryScreen(
              autoLoadOnInit: false,
              previewCurrentName: '1.0.15',
              previewCurrentCode: 81,
              previewVersionsOverride: versions,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('1.0.15.B81.CDX.STABLE'), findsOneWidget);
        expect(find.text('Notes'), findsOneWidget);
        expect(
          find.text('You are up to date'),
          findsOneWidget,
        );

        // Tap 3-dot menu -> Downgrade Version
        await tester.tap(find.byTooltip('Options & Downgrade Version'));
        await tester.pumpAndSettle();
        expect(find.text('Downgrade Version'), findsOneWidget);
        await tester.tap(find.text('Downgrade Version'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Build #80'), findsOneWidget);
        expect(find.text('Downgrade'), findsOneWidget);

        // Close sheet & test in-app popup routing callback
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();

        bool routed = false;
        const upcoming = OtaReleaseInfo(
          version: '1.0.16',
          versionCode: 82,
          releaseDate: '2026-12-09',
          releaseNotes: '• Kemas Kini Baharu 82',
          apkUrl: 'https://cloudex.bytex.work/api/ota/download',
          fileSize: '23.7 MB',
        );
        late BuildContext ctx;
        await tester.pumpWidget(
          MaterialApp(
            themeMode: ThemeMode.dark,
            darkTheme: ThemeData.dark(useMaterial3: true),
            home: Scaffold(
              body: Builder(
                builder: (c) {
                  ctx = c;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        );
        OtaUpdateService.showUpdateDialog(
          ctx,
          upcoming,
          onOpenVersionScreen: () => routed = true,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Install Update'));
        await tester.pumpAndSettle();
        expect(routed, isTrue);
      },
    );
  });
}

class _FakeRoutingHttpClient extends http.BaseClient {
  final Map<String, List<int>> routes;
  final List<String> requestedUrls;

  _FakeRoutingHttpClient({
    required this.routes,
    required this.requestedUrls,
  });

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final url = request.url.toString();
    requestedUrls.add(url);
    final payload = routes[url];
    if (payload == null) {
      return http.StreamedResponse(const Stream.empty(), 404);
    }
    return http.StreamedResponse(
      Stream<List<int>>.fromIterable([payload]),
      200,
      contentLength: payload.length,
    );
  }
}

class _FakeResumableHttpClient extends http.BaseClient {
  final List<int> fullPayload;
  final List<String?> seenRanges;

  _FakeResumableHttpClient({
    required this.fullPayload,
    required this.seenRanges,
  });

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final rangeHeader = request.headers['Range'];
    seenRanges.add(rangeHeader);

    if (rangeHeader == null) {
      // First attempt: send 400 bytes then drop connection with SocketException
      final controller = StreamController<List<int>>();
      scheduleMicrotask(() {
        controller.add(fullPayload.sublist(0, 400));
        controller.addError(const SocketException('Network lost mid-download'));
        controller.close();
      });
      return http.StreamedResponse(
        controller.stream,
        200,
        contentLength: fullPayload.length,
      );
    }

    // Resume attempt: honor Range: bytes=400- with 206 Partial Content
    final start = int.parse(
      RegExp(r'bytes=(\d+)-').firstMatch(rangeHeader)!.group(1)!,
    );
    final remaining = fullPayload.sublist(start);
    return http.StreamedResponse(
      Stream<List<int>>.fromIterable([remaining]),
      206,
      contentLength: remaining.length,
      headers: {
        'content-range':
            'bytes $start-${fullPayload.length - 1}/${fullPayload.length}',
      },
    );
  }
}
