// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:cloudex/services/apk_delta_patcher.dart';
import 'package:http/http.dart' as http;
import 'package:crypto/crypto.dart';

const String _currentReleaseNotes =
    '• Android 14-17 Screen Share & Call Stability Fix: Defers mediaProjection Foreground Service until AFTER Android screen-capture approval (fixes Android 17 force-close), restores native "Share single app / Share entire screen" picker, enables WakelockPlus, and adds 10s ICE restart recovery so calls stay connected during long screen shares\n'
    '• Cleaner System Notifications & True Unread Stacking: Removes legacy Antigravity Studio channel, serializes unread message stacking with synchronous commit so all unread messages appear together in one pill, and passes sender avatars in background sync\n'
    '• Full Bound Account Sync (Profile Photo + HF Key + AI Core Tokens): Encodes profile photo as portable 256px data URI and backs up AI Core provider tokens into your AES-256-GCM encrypted account vault so reinstalls restore everything automatically\n'
    '• Real SMS OTP Gateway & AI Core Resilience: Adds Twilio + Webhook real SMS OTP support on Cloudflare Worker and upgrades AI Core with transient retry backoff and 6-step automatic provider fallback';

Future<void> _refreshCurrentReleaseNotes() async {
  const repoId = '6002-30-90/8472916304';
  final tokenFile = File('hf_token.txt');
  final token =
      tokenFile.existsSync() ? tokenFile.readAsStringSync().trim() : '';
  if (token.isEmpty) throw StateError('Hugging Face token is unavailable.');

  final manifestFile = File('version.json');
  final historyFile = File('versions_history.json');
  final manifest =
      jsonDecode(manifestFile.readAsStringSync()) as Map<String, dynamic>;
  final history =
      jsonDecode(historyFile.readAsStringSync()) as Map<String, dynamic>;
  final code = (manifest['versionCode'] as num).toInt();
  manifest['releaseNotes'] = _currentReleaseNotes;
  final versions = history['versions'];
  if (versions is List) {
    for (final version in versions.whereType<Map>()) {
      if ((version['versionCode'] as num?)?.toInt() == code) {
        version['releaseNotes'] = _currentReleaseNotes;
      }
    }
  }
  final manifestJson = const JsonEncoder.withIndent('  ').convert(manifest);
  final historyJson = const JsonEncoder.withIndent('  ').convert(history);
  final operations = [
    jsonEncode({
      'key': 'header',
      'value': {
        'summary': 'Correct CloudeX v${manifest['version']} release notes'
      }
    }),
    jsonEncode({
      'key': 'file',
      'value': {
        'path': 'app_updates/version.json',
        'encoding': 'base64',
        'content': base64Encode(utf8.encode(manifestJson))
      }
    }),
    jsonEncode({
      'key': 'file',
      'value': {
        'path': 'app_updates/versions_history.json',
        'encoding': 'base64',
        'content': base64Encode(utf8.encode(historyJson))
      }
    }),
  ].join('\n');
  final response = await http.post(
    Uri.parse('https://huggingface.co/api/datasets/$repoId/commit/main'),
    headers: {
      'Authorization': 'Bearer $token',
      'Content-Type': 'application/x-ndjson'
    },
    body: utf8.encode('$operations\n'),
  );
  if (response.statusCode != 200 && response.statusCode != 201) {
    throw StateError(
        'Hugging Face metadata commit failed (${response.statusCode}).');
  }
  manifestFile.writeAsStringSync(manifestJson);
  historyFile.writeAsStringSync(historyJson);
  print('Release notes for v${manifest['version']}+${code} updated.');
}

/// Upload any binary file to Hugging Face Dataset Git LFS (supports multipart + basic).
Future<void> _uploadLfsFile({
  required File file,
  required String sha256Hex,
  required String repoId,
  required String token,
  required String label,
}) async {
  final fileSize = file.lengthSync();
  final fileSizeMb = (fileSize / (1024 * 1024)).toStringAsFixed(1);

  print('Meminta kebenaran storan Git LFS ($label - $fileSizeMb MB)...');
  final lfsBatchUrl =
      'https://huggingface.co/datasets/$repoId.git/info/lfs/objects/batch';
  final lfsRes = await http.post(
    Uri.parse(lfsBatchUrl),
    headers: {
      'Accept': 'application/vnd.git-lfs+json',
      'Content-Type': 'application/vnd.git-lfs+json',
      'Authorization': 'Bearer $token',
    },
    body: jsonEncode({
      'operation': 'upload',
      'transfers': ['multipart', 'basic'],
      'ref': {'name': 'refs/heads/main'},
      'objects': [
        {'oid': sha256Hex, 'size': fileSize}
      ],
      'hash_algo': 'sha256',
    }),
  );

  if (lfsRes.statusCode != 200) {
    throw Exception(
        'Ralat Git LFS Batch ($label: ${lfsRes.statusCode}): ${lfsRes.body}');
  }

  final batchData = jsonDecode(lfsRes.body) as Map<String, dynamic>;
  final transferMode = batchData['transfer'] as String? ?? 'basic';
  final objects = batchData['objects'] as List<dynamic>? ?? [];
  if (objects.isEmpty) return;

  final firstObj = objects.first as Map<String, dynamic>;
  final actions = firstObj['actions'] as Map<String, dynamic>?;
  if (actions == null || actions['upload'] == null) {
    print('✓ $label sudah wujud dalam cache storan Cloud LFS!');
    return;
  }

  final uploadAction = actions['upload'] as Map<String, dynamic>;
  final uploadHref = uploadAction['href'] as String;
  final rawHeaders = uploadAction['header'] as Map<String, dynamic>? ?? {};

  if (transferMode == 'multipart') {
    final chunkSize = int.parse(rawHeaders['chunk_size'].toString());
    final partEntries = rawHeaders.entries
        .where((e) => int.tryParse(e.key) != null)
        .map((e) => MapEntry(int.parse(e.key), e.value.toString()))
        .toList()
      ..sort((a, b) => a.key.compareTo(b.key));

    print(
        'Memuat naik $label ($fileSizeMb MB) secara multipart (${partEntries.length} bahagian)...');

    final completedParts = <Map<String, dynamic>>[];
    final raf = file.openSync(mode: FileMode.read);
    try {
      for (final entry in partEntries) {
        final partNumber = entry.key;
        final partUrl = entry.value;
        final offset = (partNumber - 1) * chunkSize;
        final length =
            (offset + chunkSize > fileSize) ? (fileSize - offset) : chunkSize;
        raf.setPositionSync(offset);
        final chunkBytes = raf.readSync(length);

        String? etag;
        for (int attempt = 1; attempt <= 4; attempt++) {
          final client = HttpClient();
          client.connectionTimeout = const Duration(seconds: 45);
          client.idleTimeout = const Duration(minutes: 3);
          bool forceClose = false;
          try {
            final req = await client
                .openUrl('PUT', Uri.parse(partUrl))
                .timeout(const Duration(seconds: 45));
            req.contentLength = chunkBytes.length;
            req.bufferOutput = false;

            const int sliceSize =
                131072; // 128 KB slices keep TCP flowing cleanly
            int sentChunk = 0;
            int lastPrintedMb = -1;
            Stream<List<int>> sliceStream() async* {
              for (int p = 0; p < chunkBytes.length; p += sliceSize) {
                final end = (p + sliceSize > chunkBytes.length)
                    ? chunkBytes.length
                    : p + sliceSize;
                yield Uint8List.sublistView(chunkBytes, p, end);
                sentChunk = end;
                final mbMark = sentChunk ~/ (3 * 1024 * 1024);
                if (mbMark > lastPrintedMb || sentChunk == chunkBytes.length) {
                  lastPrintedMb = mbMark;
                  final sMb = (sentChunk / (1024 * 1024)).toStringAsFixed(1);
                  final tMb =
                      (chunkBytes.length / (1024 * 1024)).toStringAsFixed(1);
                  stdout.write(
                      '\r  -> $label bhg $partNumber/${partEntries.length}: $sMb/$tMb MB');
                }
              }
            }

            await req
                .addStream(sliceStream())
                .timeout(const Duration(minutes: 8));
            stdout.writeln('');
            final resp = await req.close().timeout(const Duration(minutes: 3));
            final respBody = await resp
                .transform(utf8.decoder)
                .join()
                .timeout(const Duration(seconds: 30));
            if (resp.statusCode != 200 &&
                resp.statusCode != 201 &&
                resp.statusCode != 204) {
              throw Exception(
                  'Gagal muat naik bahagian $partNumber (${resp.statusCode}): $respBody');
            }
            etag = resp.headers.value('etag');
            break;
          } catch (e) {
            forceClose = true;
            if (attempt == 4) rethrow;
            print(
                '\n[Retry $attempt/3] $label bahagian $partNumber gagal ($e), mencuba semula...');
            await Future.delayed(Duration(seconds: attempt * 2));
          } finally {
            client.close(force: forceClose);
          }
        }

        completedParts.add({
          'partNumber': partNumber,
          'etag': (etag ?? '').replaceAll('"', ''),
        });
        final uploadedBytes = offset + length;
        final pct = ((uploadedBytes / fileSize) * 100).toStringAsFixed(1);
        final sentMb = (uploadedBytes / (1024 * 1024)).toStringAsFixed(1);
        print(
            '[Progress] $label bahagian $partNumber/${partEntries.length} selesai ($sentMb MB / $fileSizeMb MB - $pct%)');
      }
    } finally {
      raf.closeSync();
    }

    final completeRes = await http.post(
      Uri.parse(uploadHref),
      headers: {
        'Accept': 'application/vnd.git-lfs+json',
        'Content-Type': 'application/vnd.git-lfs+json',
      },
      body: jsonEncode({
        'oid': sha256Hex,
        'parts': completedParts,
      }),
    );
    if (completeRes.statusCode != 200 &&
        completeRes.statusCode != 201 &&
        completeRes.statusCode != 204) {
      throw Exception(
          'Gagal melengkapkan muat naik multipart $label (${completeRes.statusCode}): ${completeRes.body}');
    }
    print('✓ $label berjaya dimuat naik ke storan Cloud (multipart)!');
  } else {
    print('Memuat naik $label ($fileSizeMb MB) ke storan Cloud...');
    for (int attempt = 1; attempt <= 3; attempt++) {
      final client = HttpClient();
      client.connectionTimeout = const Duration(minutes: 5);
      client.idleTimeout = const Duration(minutes: 5);
      bool forceClose = false;
      try {
        final req = await client
            .openUrl('PUT', Uri.parse(uploadHref))
            .timeout(const Duration(seconds: 45));
        rawHeaders.forEach((k, v) => req.headers.set(k, v.toString()));
        req.contentLength = fileSize;
        req.bufferOutput = false;

        int sent = 0;
        await req
            .addStream(
              file.openRead().map((chunk) {
                sent += chunk.length;
                final pct = ((sent / fileSize) * 100).toStringAsFixed(1);
                final sentMb = (sent / (1024 * 1024)).toStringAsFixed(1);
                stdout.write(
                    '\r[Progress] $label: $sentMb MB / $fileSizeMb MB ($pct%)');
                return chunk;
              }),
            )
            .timeout(const Duration(minutes: 8));

        print('');
        final resp = await req.close().timeout(const Duration(minutes: 2));
        if (resp.statusCode != 200 &&
            resp.statusCode != 201 &&
            resp.statusCode != 204) {
          final err = await resp.transform(utf8.decoder).join();
          throw Exception(
              'Gagal muat naik $label ke LFS (${resp.statusCode}): $err');
        }
        print('✓ $label berjaya dimuat naik ke storan Cloud!');
        break;
      } catch (e) {
        forceClose = true;
        if (attempt == 3) rethrow;
        // HTTP exceptions can include presigned storage URLs and credentials.
        print(
            '\n[Retry $attempt/2] $label terputus (${e.runtimeType}), mencuba semula...');
        await Future.delayed(Duration(seconds: attempt * 2));
      } finally {
        client.close(force: forceClose);
      }
    }
  }
}

/// Script to publish new CloudeX build as an OTA (Over-The-Air) update
/// with automatic CDXDELTA v1 incremental binary patches for previous builds.
/// Usage:
///   dart run tool/publish_ota.dart [repoId] [token]
void main(List<String> args) async {
  if (args.contains('--refresh-notes')) {
    try {
      await _refreshCurrentReleaseNotes();
    } catch (e) {
      print('Could not update OTA release notes (${e.runtimeType}).');
      exit(1);
    }
    return;
  }
  print('===================================================');
  print('[CloudeX OTA Publisher] Menyediakan OTA + Smart Delta...');
  print('===================================================');

  final apkFile =
      File('build/app/outputs/flutter-apk/app-release.apk').existsSync()
          ? File('build/app/outputs/flutter-apk/app-release.apk')
          : (File('CloudeX.apk').existsSync()
              ? File('CloudeX.apk')
              : File('../CloudeX.apk'));

  if (!apkFile.existsSync()) {
    print('Ralat: Fail APK tidak ditemui! Sila bina APK terlebih dahulu.');
    exit(1);
  }

  final fileSize = apkFile.lengthSync();
  final fileSizeMb = (fileSize / (1024 * 1024)).toStringAsFixed(1);
  print('Fail APK Ditemui: ${apkFile.path} ($fileSizeMb MB)');

  // Determine Repo & Token (defaults to dedicated opaque numeric OTA dataset)
  String repoId = args.isNotEmpty ? args[0] : '6002-30-90/8472916304';
  String token = args.length > 1 ? args[1] : '';

  if (token.isEmpty) {
    final tokenFile = File('hf_token.txt');
    if (tokenFile.existsSync()) {
      token = tokenFile.readAsStringSync().trim();
    }
  }

  if (token.isEmpty && Platform.environment.containsKey('HF_TOKEN')) {
    token = Platform.environment['HF_TOKEN']!.trim();
  }

  // Read the version baked into the APK to keep its manifest in sync.
  final pubspec = File('pubspec.yaml').readAsStringSync();
  final versionMatch = RegExp(
    r'^version:\s*(\d+\.\d+\.\d+)\+(\d+)\s*$',
    multiLine: true,
  ).firstMatch(pubspec);
  if (versionMatch == null) {
    throw StateError('Could not read the app version from pubspec.yaml.');
  }
  final versionName = versionMatch.group(1)!;
  final versionCode = int.parse(versionMatch.group(2)!);
  if (versionCode <= 0) {
    throw StateError('The OTA version code must be greater than zero.');
  }

  int? previousManifestCode;
  final oldManifestFile = File('version.json');
  if (oldManifestFile.existsSync()) {
    final oldManifest = jsonDecode(oldManifestFile.readAsStringSync());
    if (oldManifest is Map<String, dynamic> &&
        oldManifest['apkUrl']?.toString().contains(repoId) == true &&
        oldManifest['versionCode'] is int) {
      previousManifestCode = oldManifest['versionCode'] as int;
      if (versionCode <= previousManifestCode) {
        throw StateError(
          'Build number $versionCode must be greater than the current OTA build $previousManifestCode.',
        );
      }
    }
  }

  if (token.isEmpty) {
    print('');
    print('[PERHATIAN]: Token Hugging Face tidak dijumpai.');
    print('Sila letakkan token dalam fail hf_token.txt.');
    exit(0);
  }

  try {
    // 1. Calculate SHA-256 of new APK
    print('Mengira hash SHA-256 bagi fail APK baharu...');
    final digest = await sha256.bind(apkFile.openRead()).first;
    final sha256Hex = digest.toString().toLowerCase();
    print('SHA-256: $sha256Hex');

    // 2. Discover cached previous APK builds and generate CDXDELTA v1 patches
    final cacheDir = Directory('build/ota_cache');
    if (!cacheDir.existsSync()) {
      cacheDir.createSync(recursive: true);
    }

    final baseCandidates = <MapEntry<int, File>>[];
    for (final entity in cacheDir.listSync()) {
      if (entity is File) {
        final name = entity.uri.pathSegments.last;
        final m = RegExp(r'^v(\d+)\.apk$').firstMatch(name);
        if (m != null) {
          final oldCode = int.parse(m.group(1)!);
          if (oldCode < versionCode) {
            baseCandidates.add(MapEntry(oldCode, entity));
          }
        }
      }
    }

    // Seed from root CloudeX.apk if cache doesn't already have previousManifestCode
    final rootPrevApk = File('CloudeX.apk');
    if (previousManifestCode != null &&
        previousManifestCode < versionCode &&
        rootPrevApk.existsSync() &&
        rootPrevApk.absolute.path != apkFile.absolute.path &&
        !baseCandidates.any((e) => e.key == previousManifestCode)) {
      baseCandidates.add(MapEntry(previousManifestCode, rootPrevApk));
    }

    // Keep up to 2 most recent previous builds for delta patching
    baseCandidates.sort((a, b) => b.key.compareTo(a.key));
    final selectedBases = baseCandidates.take(2).toList();

    final deltaManifestEntries = <Map<String, dynamic>>[];
    final reverseDeltasByOldCode = <int, Map<String, dynamic>>{};
    final oldShaByOldCode = <int, String>{};
    final deltaLfsOps = <String>[];

    for (final baseEntry in selectedBases) {
      final oldCode = baseEntry.key;
      final oldApk = baseEntry.value;
      final patchFileName = 'v${oldCode}_to_v$versionCode.cdxpatch';
      final patchFile = File('${cacheDir.path}/$patchFileName');

      print('Menjana Smart Delta patch: v$oldCode -> v$versionCode...');
      final buildRes = await ApkDeltaPatcher.generatePatch(
        oldFile: oldApk,
        newFile: apkFile,
        outPatchFile: patchFile,
      );
      oldShaByOldCode[oldCode] = buildRes.fromSha256;
      final patchMb = (buildRes.patchSize / (1024 * 1024)).toStringAsFixed(1);
      final savedPct = (buildRes.savingsRatio * 100).toStringAsFixed(1);
      print(
          '✓ Delta v$oldCode -> v$versionCode: $patchMb MB (jimat $savedPct% berbanding $fileSizeMb MB)');

      if (buildRes.patchSize < (fileSize * 0.85)) {
        final patchSha = await ApkDeltaPatcher.computeFileSha256(patchFile);
        await _uploadLfsFile(
          file: patchFile,
          sha256Hex: patchSha,
          repoId: repoId,
          token: token,
          label: patchFileName,
        );
        final remotePath = 'app_updates/deltas/$patchFileName';
        deltaManifestEntries.add({
          'fromVersionCode': oldCode,
          'fromSha256': buildRes.fromSha256,
          'patchUrl':
              'https://huggingface.co/datasets/$repoId/resolve/main/$remotePath',
          'patchSizeBytes': buildRes.patchSize,
          'patchSize': '$patchMb MB',
        });
        deltaLfsOps.add(jsonEncode({
          'key': 'lfsFile',
          'value': {
            'path': remotePath,
            'algo': 'sha256',
            'oid': patchSha,
            'size': buildRes.patchSize,
          },
        }));
      } else {
        print(
            '  (Delta melebihi 85% saiz penuh; langkau muat naik delta untuk v$oldCode)');
      }

      // Generate Reverse Smart Delta (vNew -> vOld) so users can downgrade
      // without downloading the full old APK.
      final revFileName = 'v${versionCode}_to_v$oldCode.cdxpatch';
      final revPatchFile = File('${cacheDir.path}/$revFileName');
      print('Menjana Reverse Delta downgrade: v$versionCode -> v$oldCode...');
      final revRes = await ApkDeltaPatcher.generatePatch(
        oldFile: apkFile,
        newFile: oldApk,
        outPatchFile: revPatchFile,
      );
      final revMb = (revRes.patchSize / (1024 * 1024)).toStringAsFixed(1);
      final revSavedPct = (revRes.savingsRatio * 100).toStringAsFixed(1);
      print(
          '✓ Reverse Delta v$versionCode -> v$oldCode: $revMb MB (jimat $revSavedPct%)');

      if (revRes.patchSize < (revRes.newSize * 0.85)) {
        final revSha = await ApkDeltaPatcher.computeFileSha256(revPatchFile);
        await _uploadLfsFile(
          file: revPatchFile,
          sha256Hex: revSha,
          repoId: repoId,
          token: token,
          label: revFileName,
        );
        final revRemotePath = 'app_updates/deltas/$revFileName';
        reverseDeltasByOldCode[oldCode] = {
          'fromVersionCode': versionCode,
          'fromSha256': sha256Hex,
          'patchUrl':
              'https://huggingface.co/datasets/$repoId/resolve/main/$revRemotePath',
          'patchSizeBytes': revRes.patchSize,
          'patchSize': '$revMb MB',
        };
        deltaLfsOps.add(jsonEncode({
          'key': 'lfsFile',
          'value': {
            'path': revRemotePath,
            'algo': 'sha256',
            'oid': revSha,
            'size': revRes.patchSize,
          },
        }));
      }
    }

    // 3. Upload full APK to Git LFS (for fresh installs & fallback)
    await _uploadLfsFile(
      file: apkFile,
      sha256Hex: sha256Hex,
      repoId: repoId,
      token: token,
      label: 'CloudeX.apk',
    );

    final now = DateTime.now().toIso8601String();
    const notes = _currentReleaseNotes;

    final manifest = {
      'version': versionName,
      'versionCode': versionCode,
      'releaseDate': now,
      'releaseNotes': notes,
      'apkUrl':
          'https://huggingface.co/datasets/$repoId/resolve/main/app_updates/CloudeX.apk',
      'fileSize': '$fileSizeMb MB',
      'apkSha256': sha256Hex,
      if (deltaManifestEntries.isNotEmpty) 'deltas': deltaManifestEntries,
    };
    final manifestJson = const JsonEncoder.withIndent('  ').convert(manifest);

    final historyList = <Map<String, dynamic>>[
      {
        'version': versionName,
        'versionCode': versionCode,
        'releaseDate': now.split('T').first,
        'releaseNotes': notes,
        'apkUrl':
            'https://huggingface.co/datasets/$repoId/resolve/main/app_updates/CloudeX.apk',
        'fileSize': '$fileSizeMb MB',
        'apkSha256': sha256Hex,
        if (deltaManifestEntries.isNotEmpty) 'deltas': deltaManifestEntries,
      },
    ];

    final oldHistoryFile = File('versions_history.json');
    if (oldHistoryFile.existsSync()) {
      final oldHistory = jsonDecode(oldHistoryFile.readAsStringSync());
      final oldVersions = oldHistory is Map<String, dynamic>
          ? oldHistory['versions'] as List<dynamic>? ?? []
          : <dynamic>[];
      final seenCodes =
          historyList.map((item) => item['versionCode'] as int).toSet();
      historyList.addAll(oldVersions.whereType<Map<String, dynamic>>().where(
          (item) =>
              item['apkUrl']?.toString().contains(repoId) == true &&
              item['versionCode'] is int &&
              seenCodes.add(item['versionCode'] as int)));
      historyList.sort(
        (a, b) => (b['versionCode'] as int).compareTo(a['versionCode'] as int),
      );
      // Attach reverse downgrade deltas onto previous history entries so users
      // downgrading from v$versionCode download only the small reverse patch.
      for (final item in historyList) {
        final code = item['versionCode'] as int?;
        if (code == null) continue;
        final oldSha = oldShaByOldCode[code];
        if (oldSha != null && oldSha.isNotEmpty) {
          item['apkSha256'] = oldSha;
        }
        final revDelta = reverseDeltasByOldCode[code];
        if (revDelta != null) {
          final existing = (item['deltas'] as List<dynamic>? ?? <dynamic>[])
              .whereType<Map<String, dynamic>>()
              .where((d) => d['fromVersionCode'] != versionCode)
              .toList();
          existing.insert(0, revDelta);
          item['deltas'] = existing;
        }
      }
    }

    final historyData = {
      'latest': versionName,
      'latestCode': versionCode,
      'versions': historyList,
    };
    final historyJson = const JsonEncoder.withIndent('  ').convert(historyData);

    // 4. Commit version/config/history, delta patches, and APK atomically via Commit API.
    print('Mengesahkan Git Commit untuk kemas kini OTA...');
    final commitUrl = 'https://huggingface.co/api/datasets/$repoId/commit/main';

    final headerOp = jsonEncode({
      'key': 'header',
      'value': {
        'summary':
            'CloudeX v$versionName+$versionCode (Smart Delta: ${deltaManifestEntries.length} patch)',
      },
    });

    final versionFileOp = jsonEncode({
      'key': 'file',
      'value': {
        'content': base64Encode(utf8.encode(manifestJson)),
        'path': 'app_updates/version.json',
        'encoding': 'base64',
      },
    });

    final historyFileOp = jsonEncode({
      'key': 'file',
      'value': {
        'content': base64Encode(utf8.encode(historyJson)),
        'path': 'app_updates/versions_history.json',
        'encoding': 'base64',
      },
    });

    final uiConfigFile = File('ui_config.json');
    if (!uiConfigFile.existsSync()) {
      throw Exception(
          'ui_config.json tidak ditemui; binaan ini memerlukan konfigurasi UI.');
    }
    final uiConfigFileOp = jsonEncode({
      'key': 'file',
      'value': {
        'content': base64Encode(uiConfigFile.readAsBytesSync()),
        'path': 'app_updates/ui_config.json',
        'encoding': 'base64',
      },
    });

    final apkLfsOp = jsonEncode({
      'key': 'lfsFile',
      'value': {
        'path': 'app_updates/CloudeX.apk',
        'algo': 'sha256',
        'oid': sha256Hex,
        'size': fileSize,
      },
    });

    final allOps = <String>[
      headerOp,
      versionFileOp,
      historyFileOp,
      uiConfigFileOp,
      apkLfsOp,
      ...deltaLfsOps,
    ];
    final ndjsonBody = '${allOps.join('\n')}\n';

    final commitRes = await http.post(
      Uri.parse(commitUrl),
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/x-ndjson',
      },
      body: utf8.encode(ndjsonBody),
    );

    if (commitRes.statusCode == 200 || commitRes.statusCode == 201) {
      print('✓ Git Commit berjaya disahkan!');
      File('version.json').writeAsStringSync(manifestJson);
      File('versions_history.json').writeAsStringSync(historyJson);
      try {
        final cachedTarget = File('${cacheDir.path}/v$versionCode.apk');
        apkFile.copySync(cachedTarget.path);
        // Prune older cached APKs (keep 2 most recent)
        final cachedApks = cacheDir
            .listSync()
            .whereType<File>()
            .where(
                (f) => RegExp(r'^v\d+\.apk$').hasMatch(f.uri.pathSegments.last))
            .toList()
          ..sort(
              (a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
        for (final stale in cachedApks.skip(2)) {
          stale.deleteSync();
        }
        if (File('build/app/outputs/flutter-apk/app-release.apk')
            .existsSync()) {
          File('build/app/outputs/flutter-apk/app-release.apk')
              .copySync('CloudeX.apk');
          print('✓ CloudeX.apk setempat & cache Smart Delta dikemas kini.');
        }
      } catch (_) {}
      print('===================================================');
      print('BERJAYA! OTA v$versionName+$versionCode KINI AKTIF!');
      print('Smart Delta patches diterbitkan: ${deltaManifestEntries.length}');
      print('===================================================');
      try {
        print('Menghantar notifikasi FCM Push OTA serta-merta ke semua peranti...');
        final pushRes = await http
            .post(
              Uri.parse('https://cloudex.bytex.work/api/ota/broadcast-push'),
              headers: {
                'Authorization': 'Bearer $token',
                'Content-Type': 'application/json',
              },
              body: jsonEncode({
                'version': versionName,
                'versionCode': versionCode,
                'releaseNotes': notes,
              }),
            )
            .timeout(const Duration(seconds: 15));
        if (pushRes.statusCode >= 200 && pushRes.statusCode < 300) {
          print('✓ FCM Push OTA berjaya dihantar (${pushRes.body})');
        } else {
          print('! FCM Push OTA status ${pushRes.statusCode}: ${pushRes.body}');
        }
      } catch (pushErr) {
        print('! FCM Push OTA dilangkau (${pushErr.runtimeType})');
      }
    } else {
      throw Exception(
          'Ralat Commit Hugging Face (${commitRes.statusCode}): ${commitRes.body}');
    }
  } catch (e) {
    // Avoid printing raw HTTP errors or stacks: these may contain presigned URLs.
    print('Ralat semasa menerbitkan OTA (${e.runtimeType}).');
    exit(1);
  }
}
