import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:http/http.dart' as http;
import 'package:crypto/crypto.dart';
import '../models/cloud_file.dart';

class _DirectUrlCacheEntry {
  final String directUrl;
  final DateTime expiresAt;

  _DirectUrlCacheEntry({
    required this.directUrl,
    required this.expiresAt,
  });

  bool get isValid => DateTime.now().isBefore(expiresAt);
}

class HfService {
  static const String baseUrl = 'https://huggingface.co';

  /// Keeps collection names in one dataset path segment, including slashes.
  /// Simple human-readable names (letters, digits, spaces, hyphens, dots) use
  /// underscore-for-space (`ID Cards` -> `ID_Cards`) while names containing
  /// underscores, slashes, or special characters use lossless `v2-` URI encoding.
  static String collectionSegment(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return 'Untitled';
    final isSimple =
        RegExp(r'^[\p{L}\p{N} .\-]+$', unicode: true).hasMatch(trimmed) &&
            trimmed != '.' &&
            trimmed != '..';
    if (isSimple) {
      return trimmed.replaceAll(RegExp(r'\s+'), '_');
    }
    return 'v2-${Uri.encodeComponent(trimmed)}';
  }

  /// Shared persistent HTTP keep-alive client so consecutive Hugging Face API
  /// calls reuse the same TCP/TLS session (saves 300-800ms + TLS bytes per op
  /// on slow or unstable mobile networks).
  static final http.Client _sharedClient = http.Client();
  static final Map<String, Future<String?>> _inflightHeadSha = {};

  /// Ultra-lightweight (~400-byte) HEAD commit SHA lookup for a dataset repo
  /// with Single-Flight request coalescing across concurrent UI callers.
  static Future<String?> fetchRepoHeadSha({
    required String repoId,
    required String token,
    http.Client? client,
  }) async {
    final cleanRepo = repoId.trim();
    if (cleanRepo.isEmpty) return null;
    final flightKey = '$cleanRepo::${token.trim().hashCode}';
    if (client == null && _inflightHeadSha.containsKey(flightKey)) {
      return _inflightHeadSha[flightKey]!;
    }
    final c = client ?? _sharedClient;
    final future = () async {
      try {
        final headers = <String, String>{
          'Accept': 'application/json',
          'Accept-Encoding': 'gzip',
        };
        if (token.trim().isNotEmpty) {
          headers['Authorization'] = 'Bearer ${token.trim()}';
        }
        final res = await c
            .get(
              Uri.parse('$baseUrl/api/datasets/$cleanRepo?blobs=false'),
              headers: headers,
            )
            .timeout(const Duration(seconds: 8));
        if (res.statusCode == 200) {
          final decoded = jsonDecode(res.body);
          if (decoded is Map<String, dynamic>) {
            final sha = (decoded['sha'] ?? decoded['lastModified'])?.toString();
            if (sha != null && sha.isNotEmpty) return sha;
          }
        }
      } catch (_) {}
      return null;
    }();
    if (client == null) {
      _inflightHeadSha[flightKey] = future;
      unawaited(future.whenComplete(() => _inflightHeadSha.remove(flightKey)));
    }
    return future;
  }

  /// Lightweight remote file existence probe (`Range: bytes=0-0`, 1 byte transfer)
  /// used by `CloudOpQueue` self-healing conflict resolution.
  /// Returns `true` if present (200/206/302), `false` if definitively absent (404),
  /// or `null` if network/transient error prevented verification.
  static Future<bool?> checkFileExists({
    required String repoId,
    required String token,
    required String path,
    http.Client? client,
  }) async {
    final cleanRepo = repoId.trim();
    final cleanPath = path.trim();
    if (cleanRepo.isEmpty || cleanPath.isEmpty) return false;
    final encodedPath = cleanPath.split('/').map(Uri.encodeComponent).join('/');
    final c = client ?? _sharedClient;
    try {
      final req = http.Request(
        'GET',
        Uri.parse('$baseUrl/datasets/$cleanRepo/resolve/main/$encodedPath'),
      );
      req.followRedirects = false;
      req.headers['Range'] = 'bytes=0-0';
      if (token.trim().isNotEmpty) {
        req.headers['Authorization'] = 'Bearer ${token.trim()}';
      }
      final res = await c.send(req).timeout(const Duration(seconds: 6));
      await res.stream.drain<void>().catchError((_) {});
      if (res.statusCode == 200 ||
          res.statusCode == 206 ||
          res.statusCode == 301 ||
          res.statusCode == 302 ||
          res.statusCode == 307) {
        return true;
      }
      if (res.statusCode == 404) return false;
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Classify file into specialized structured folders or albums on Hugging Face
  static String classifyPath(String filename,
      {bool isVault = false, String? folder, String? album}) {
    if (album != null && album.trim().isNotEmpty) {
      final safeAlbum = collectionSegment(album);
      return isVault
          ? 'vault/albums/$safeAlbum/$filename'
          : 'albums/$safeAlbum/$filename';
    }
    if (folder != null && folder.trim().isNotEmpty) {
      final safeFolder = collectionSegment(folder);
      return isVault
          ? 'vault/folders/$safeFolder/$filename'
          : 'folders/$safeFolder/$filename';
    }
    if (isVault) return 'vault/$filename';

    final ext =
        filename.contains('.') ? filename.split('.').last.toLowerCase() : '';
    if (ext == 'btx') {
      return 'packages/$filename';
    } else if (['jpg', 'jpeg', 'png', 'webp', 'heic', 'gif', 'svg', 'raw']
        .contains(ext)) {
      return 'photos/$filename';
    } else if (['mp4', 'mov', 'mkv', 'webm', 'avi', '3gp', 'flv']
        .contains(ext)) {
      return 'videos/$filename';
    } else if (['mp3', 'wav', 'flac', 'm4a', 'aac', 'ogg', 'wma']
        .contains(ext)) {
      return 'music/$filename';
    } else if (['pdf'].contains(ext)) {
      return 'documents/pdf/$filename';
    } else if (['doc', 'docx', 'odt', 'rtf'].contains(ext)) {
      return 'documents/word/$filename';
    } else if (['ppt', 'pptx', 'odp'].contains(ext)) {
      return 'documents/ppt/$filename';
    } else if (['xls', 'xlsx', 'csv', 'ods'].contains(ext)) {
      return 'documents/excel/$filename';
    } else if (['txt', 'md', 'json', 'yaml', 'xml', 'log'].contains(ext)) {
      return 'documents/text/$filename';
    } else if (['zip', 'rar', '7z', 'tar', 'gz', 'bz2', 'iso'].contains(ext)) {
      return 'archives/$filename';
    } else if ([
      'dart',
      'ts',
      'js',
      'py',
      'html',
      'css',
      'cpp',
      'c',
      'java',
      'kt',
      'swift',
      'go',
      'rs',
      'sql'
    ].contains(ext)) {
      return 'code/$filename';
    } else {
      return 'others/$filename';
    }
  }

  /// Validate user access token and return user profile details
  static Future<Map<String, dynamic>> validateToken(String token) async {
    final response = await http.get(
      Uri.parse('$baseUrl/api/whoami-v2'),
      headers: {
        'Authorization': 'Bearer ${token.trim()}',
        'Accept': 'application/json',
      },
    );

    if (response.statusCode == 200) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    } else {
      throw Exception(
          'Invalid Hugging Face token (${response.statusCode}): ${response.body}');
    }
  }

  static const String _registryFilePath = '.cloud_registry.json';

  /// Generates an opaque, unsearchable random dataset name (no brand or app keywords).
  static String generateOpaqueDatasetName() {
    const chars = '0123456789abcdef';
    final rng = Random.secure();
    final buf = StringBuffer('d');
    for (int i = 0; i < 15; i++) {
      buf.write(chars[rng.nextInt(chars.length)]);
    }
    return buf.toString();
  }

  /// Creates a Hugging Face dataset repository (public or private) and returns its `repoId`.
  static Future<String> createDataset({
    required String token,
    required String name,
    required bool isPrivate,
  }) async {
    final res = await http.post(
      Uri.parse('$baseUrl/api/repos/create'),
      headers: {
        'Authorization': 'Bearer ${token.trim()}',
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      },
      body: jsonEncode({
        'type': 'dataset',
        'name': name.trim(),
        'private': isPrivate,
      }),
    );

    if (res.statusCode == 200 || res.statusCode == 201) {
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final url = data['url'] as String? ?? '';
      // e.g. https://huggingface.co/datasets/username/d9f4a...
      final idx = url.indexOf('/datasets/');
      if (idx != -1) {
        return url.substring(idx + '/datasets/'.length);
      }
      final whoami = await validateToken(token);
      final user = whoami['name'] as String? ?? '';
      return user.isNotEmpty ? '$user/$name' : name;
    }

    throw Exception(
        'Failed to create dataset (${res.statusCode}): ${res.body}');
  }

  /// Permanently deletes a Hugging Face dataset repository (`owner/name` or `name`).
  /// Returns `true` if deleted or already absent (404).
  static Future<bool> deleteDataset({
    required String token,
    required String repoId,
  }) async {
    final cleanToken = token.trim();
    final cleanRepo = repoId.trim();
    if (cleanToken.isEmpty || cleanRepo.isEmpty) return false;

    String owner = '';
    String name = cleanRepo;
    if (cleanRepo.contains('/')) {
      final parts = cleanRepo.split('/');
      owner = parts.first.trim();
      name = parts.sublist(1).join('/').trim();
    }

    Future<http.Response> sendDelete(Map<String, dynamic> body) {
      return http.delete(
        Uri.parse('$baseUrl/api/repos/delete'),
        headers: {
          'Authorization': 'Bearer $cleanToken',
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: jsonEncode(body),
      );
    }

    try {
      final res = await sendDelete({
        'type': 'dataset',
        'name': name,
      });
      if (res.statusCode == 200 ||
          res.statusCode == 204 ||
          res.statusCode == 404) {
        return true;
      }
      if (owner.isNotEmpty) {
        final orgRes = await sendDelete({
          'type': 'dataset',
          'name': name,
          'organization': owner,
        });
        return orgRes.statusCode == 200 ||
            orgRes.statusCode == 204 ||
            orgRes.statusCode == 404;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Lists all datasets (both public and private) owned by [username].
  static Future<List<Map<String, dynamic>>> listUserDatasets({
    required String token,
    required String username,
  }) async {
    final res = await _sharedClient
        .get(
          Uri.parse(
              '$baseUrl/api/datasets?author=${Uri.encodeComponent(username)}&limit=500'),
          headers: {
            'Authorization': 'Bearer ${token.trim()}',
            'Accept': 'application/json',
          },
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode == 200) {
      final decoded = jsonDecode(res.body);
      if (decoded is List) {
        return decoded.whereType<Map<String, dynamic>>().toList();
      }
    }
    return const [];
  }

  /// Pure structural fingerprint classifier that identifies a user's 3 CloudeX
  /// datasets (`phoneRepoId`, `pcRepoId`, `vaultRepoId`) among an arbitrary number
  /// of Hugging Face datasets on the same account, even when `.cloud_registry.json`
  /// is missing or was never written.
  @visibleForTesting
  static Map<String, String> classifyThreeDatasetsFromMetadata({
    required String username,
    required List<({String id, bool isPrivate, List<String> paths})> candidates,
  }) {
    final opaqueHexRe = RegExp(r'^d[0-9a-f]{12,20}$', caseSensitive: false);

    bool isIgnoredGitMeta(String p) {
      final low = p.toLowerCase();
      return low == '.gitattributes' || low == 'readme.md' || low == '.gitignore';
    }

    int scoreVault(({String id, bool isPrivate, List<String> paths}) c) {
      final shortName = c.id.contains('/') ? c.id.split('/').last : c.id;
      final isOpaque = opaqueHexRe.hasMatch(shortName);
      final lowerPaths = c.paths.map((p) => p.toLowerCase()).toList();
      final hasRegistry = lowerPaths.contains('.cloud_registry.json');
      final hasVaultMeta = lowerPaths.contains('.vault_meta.json');
      final hasVaultDir = lowerPaths.any(
        (p) => p.startsWith('vault/') || p.endsWith('.enc'),
      );
      if (!c.isPrivate && !hasVaultMeta && !hasRegistry) return 0;

      int score = 0;
      if (hasRegistry) score += 220;
      if (hasVaultMeta) score += 200;
      if (hasVaultDir) score += 140;
      if (c.isPrivate && isOpaque) score += 80;
      if (c.isPrivate && shortName.toLowerCase().contains('vault')) score += 60;
      final realFiles = lowerPaths.where((p) => !isIgnoredGitMeta(p)).length;
      if (score > 0) score += realFiles.clamp(0, 60);
      return score;
    }

    ({int phoneScore, int pcScore, int mediaCount}) scorePublicRole(
      ({String id, bool isPrivate, List<String> paths}) c,
    ) {
      final shortName = c.id.contains('/') ? c.id.split('/').last : c.id;
      final isOpaque = opaqueHexRe.hasMatch(shortName);
      final lowerPaths = c.paths.map((p) => p.toLowerCase()).toList();

      final hasPcDevices = lowerPaths.contains('.pc_devices.json') ||
          lowerPaths.any((p) => p.startsWith('pc_sync/'));
      final isSharingInviteRepo =
          lowerPaths.any((p) => p.startsWith('invites/'));
      final hasPhoneMeta = lowerPaths.contains('.file_dates.json') ||
          lowerPaths.contains('.cloudex_dates.json') ||
          lowerPaths.contains('.trash_index.json') ||
          lowerPaths.contains('.albums_index.json') ||
          lowerPaths.contains('.music_catalog.json') ||
          lowerPaths.any((p) => p.startsWith('.cloudex/'));

      int phoneMediaCount = 0;
      for (final p in c.paths) {
        final low = p.toLowerCase();
        if (isIgnoredGitMeta(low) || isInternalSystemPath(p)) continue;
        if (low.startsWith('vault/') ||
            low.endsWith('.enc') ||
            low.startsWith('pc_sync/') ||
            low.startsWith('invites/')) {
          continue;
        }
        phoneMediaCount++;
      }

      final realFiles = lowerPaths.where((p) => !isIgnoredGitMeta(p)).length;

      int pScore = 0;
      if (!isSharingInviteRepo) {
        if (hasPhoneMeta) pScore += 140;
        if (phoneMediaCount > 0) {
          // Real user files strongly dominate empty datasets (even if private)
          pScore += 160 + (phoneMediaCount * 5).clamp(0, 320);
        }
        if (!c.isPrivate && isOpaque) pScore += 55;
        if (shortName.toLowerCase() == 'cloudex') pScore += 25;
        if (pScore > 0 && !hasPcDevices) pScore += 30;
      }

      int cScore = 0;
      if (!isSharingInviteRepo) {
        if (hasPcDevices) cScore += 220;
        if (!c.isPrivate && isOpaque) cScore += 95;
        if (shortName.toLowerCase().contains('pc')) cScore += 45;
        if (cScore > 0) cScore += realFiles.clamp(0, 40);
      }

      return (phoneScore: pScore, pcScore: cScore, mediaCount: phoneMediaCount);
    }

    // 1. Pick Vault dataset first
    String vaultId = '';
    int bestVaultScore = 0;
    for (final c in candidates) {
      final s = scoreVault(c);
      if (s > bestVaultScore) {
        bestVaultScore = s;
        vaultId = c.id;
      }
    }

    // 2. Pick Phone Storage dataset (prioritize highest real CloudeX phone media/metadata;
    //    never skip private non-vault datasets if they contain the user's real files!)
    String phoneId = '';
    int bestPhoneScore = 0;
    final publicScores = <String, ({int phoneScore, int pcScore, int mediaCount})>{};
    for (final c in candidates) {
      if (c.id == vaultId) continue;
      final sc = scorePublicRole(c);
      publicScores[c.id] = sc;
      if (sc.phoneScore > bestPhoneScore) {
        bestPhoneScore = sc.phoneScore;
        phoneId = c.id;
      }
    }

    // Disambiguate if the chosen phoneId was actually a pure PC repo (0 phone media) and another candidate exists
    if (phoneId.isNotEmpty) {
      final chosen = publicScores[phoneId]!;
      if (chosen.mediaCount == 0 && chosen.pcScore >= 220) {
        String altPhone = '';
        int altScore = 0;
        for (final entry in publicScores.entries) {
          if (entry.key == phoneId) continue;
          if (entry.value.phoneScore > altScore) {
            altScore = entry.value.phoneScore;
            altPhone = entry.key;
          }
        }
        if (altPhone.isNotEmpty) {
          phoneId = altPhone;
        }
      }
    }

    // 3. Pick PC Cloud Disk dataset among remaining candidates
    String pcId = '';
    int bestPcScore = 0;
    for (final c in candidates) {
      if (c.id == vaultId || c.id == phoneId) continue;
      final sc = publicScores[c.id] ?? scorePublicRole(c);
      if (sc.pcScore > bestPcScore) {
        bestPcScore = sc.pcScore;
        pcId = c.id;
      }
    }

    return {
      'username': username,
      'phoneRepoId': phoneId,
      'pcRepoId': pcId,
      'vaultRepoId': vaultId,
    };
  }

  static Future<List<String>> _fetchDatasetFilePathsQuick({
    required String repoId,
    required String token,
  }) async {
    try {
      final res = await _sharedClient
          .get(
            Uri.parse(
                '$baseUrl/api/datasets/${repoId.trim()}/tree/main?recursive=true'),
            headers: {
              'Authorization': 'Bearer ${token.trim()}',
              'Accept': 'application/json',
            },
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is List) {
          return decoded
              .whereType<Map>()
              .where((e) => e['type'] != 'directory')
              .map((e) => (e['path'] ?? '').toString())
              .where((p) => p.isNotEmpty)
              .toList();
        }
      }
    } catch (_) {}
    return const [];
  }

  /// Auto-discovers existing 3 CloudeX datasets (`phoneRepoId`, `pcRepoId`, `vaultRepoId`)
  /// using ONLY the Hugging Face API key (`token`), even when the HF account owns dozens
  /// of unrelated datasets and even if `.cloud_registry.json` was lost.
  /// Only creates a missing dataset role if none exists on the account.
  static Future<Map<String, String>> ensureThreeRandomDatasets({
    required String token,
    bool createMissing = true,
  }) async {
    final cleanToken = token.trim();
    final whoami = await validateToken(cleanToken);
    final username = (whoami['name'] as String? ?? '').trim();
    if (username.isEmpty) {
      throw Exception('Unable to resolve Hugging Face username.');
    }

    final datasets = await listUserDatasets(
      token: cleanToken,
      username: username,
    );
    final ownedIds = datasets
        .map((d) => (d['id'] as String? ?? '').trim())
        .where((id) => id.isNotEmpty)
        .toSet();

    // Pass 1: Fast `.cloud_registry.json` check across private datasets first (then opaque public)
    final registryCandidates = [
      ...datasets.where((d) => d['private'] == true),
      ...datasets.where((d) {
        if (d['private'] == true) return false;
        final id = (d['id'] as String? ?? '').split('/').last;
        return RegExp(r'^d[0-9a-f]{12,20}$', caseSensitive: false).hasMatch(id);
      }),
    ];

    String regPhone = '';
    String regPc = '';
    String regVault = '';
    for (final ds in registryCandidates) {
      final dsId = (ds['id'] as String? ?? '').trim();
      if (dsId.isEmpty) continue;
      final raw = await readTextFile(
        repoId: dsId,
        token: cleanToken,
        path: _registryFilePath,
      );
      if (raw != null && raw.isNotEmpty) {
        try {
          final reg = jsonDecode(raw) as Map<String, dynamic>;
          final p = (reg['phoneRepoId'] as String? ?? '').trim();
          final c = (reg['pcRepoId'] as String? ?? '').trim();
          final v = (reg['vaultRepoId'] as String? ?? '').trim();
          if (p.isNotEmpty && ownedIds.contains(p)) regPhone = p;
          if (c.isNotEmpty && ownedIds.contains(c)) regPc = c;
          if (v.isNotEmpty && ownedIds.contains(v)) regVault = v;
          if (regPhone.isNotEmpty && regPc.isNotEmpty && regVault.isNotEmpty) {
            // Sanity check: never blindly trust a stale registry pointing phoneRepoId
            // at an empty dataset when another dataset on the account holds the real files!
            final regPhonePaths = await _fetchDatasetFilePathsQuick(
              repoId: regPhone,
              token: cleanToken,
            );
            final regHasUserFiles = regPhonePaths.any((p) {
              final low = p.toLowerCase();
              return low != '.gitattributes' &&
                  low != 'readme.md' &&
                  low != '.gitignore' &&
                  !isInternalSystemPath(p);
            });
            if (regHasUserFiles) {
              return {
                'username': username,
                'phoneRepoId': regPhone,
                'pcRepoId': regPc,
                'vaultRepoId': regVault,
              };
            }
            // Fall through to Pass 2 to verify whether another dataset actually
            // contains the user's files and self-heal the registry.
            break;
          }
        } catch (_) {}
      }
    }

    // Pass 2: Deep structural fingerprint scan across all user datasets in parallel batches of 6.
    // Prioritizes opaque `de...` names, private datasets, and CloudeX-named repos first,
    // while scanning up to 60 datasets on the account so real user data is never missed.
    final sortedDs = List<Map<String, dynamic>>.from(datasets)
      ..sort((a, b) {
        int prio(Map<String, dynamic> d) {
          final id = (d['id'] as String? ?? '').split('/').last.toLowerCase();
          final isOpaque = RegExp(r'^d[0-9a-f]{12,20}$').hasMatch(id);
          final isPriv = d['private'] == true;
          return (isOpaque ? 4 : 0) +
              (isPriv ? 2 : 0) +
              (id.contains('cloudex') || id.contains('vault') ? 3 : 0);
        }

        return prio(b).compareTo(prio(a));
      });

    final toInspect = sortedDs.take(60).toList();
    final inspected = <({String id, bool isPrivate, List<String> paths})>[];
    const batchSize = 6;
    for (int i = 0; i < toInspect.length; i += batchSize) {
      final chunk = toInspect.skip(i).take(batchSize).toList();
      final results = await Future.wait(chunk.map((d) async {
        final dsId = (d['id'] as String? ?? '').trim();
        final isPriv = d['private'] == true;
        if (dsId.isEmpty) {
          return (id: '', isPrivate: isPriv, paths: const <String>[]);
        }
        final paths = await _fetchDatasetFilePathsQuick(
          repoId: dsId,
          token: cleanToken,
        );
        return (id: dsId, isPrivate: isPriv, paths: paths);
      }));
      inspected.addAll(results.where((r) => r.id.isNotEmpty));
    }

    final classified = classifyThreeDatasetsFromMetadata(
      username: username,
      candidates: inspected,
    );

    final classifiedPhone = classified['phoneRepoId'] ?? '';
    final classifiedPhoneHasFiles = classifiedPhone.isNotEmpty &&
        inspected.any((c) =>
            c.id == classifiedPhone &&
            c.paths.any((p) {
              final low = p.toLowerCase();
              return low != '.gitattributes' &&
                  low != 'readme.md' &&
                  low != '.gitignore' &&
                  !isInternalSystemPath(p);
            }));

    String phoneRepoId = classifiedPhoneHasFiles
        ? classifiedPhone
        : (regPhone.isNotEmpty ? regPhone : classifiedPhone);
    String pcRepoId = (regPc.isNotEmpty && regPc != phoneRepoId)
        ? regPc
        : (classified['pcRepoId'] ?? '');
    String vaultRepoId = (regVault.isNotEmpty && regVault != phoneRepoId)
        ? regVault
        : (classified['vaultRepoId'] ?? '');

    if (!createMissing) {
      return {
        'username': username,
        'phoneRepoId': phoneRepoId,
        'pcRepoId': pcRepoId,
        'vaultRepoId': vaultRepoId,
      };
    }

    // Pass 3: Only provision roles that genuinely do not exist yet on this account
    bool healedOrCreated = false;
    if (phoneRepoId.isEmpty) {
      phoneRepoId = await createDataset(
        token: cleanToken,
        name: generateOpaqueDatasetName(),
        isPrivate: false,
      );
      healedOrCreated = true;
    }
    if (pcRepoId.isEmpty || pcRepoId == phoneRepoId) {
      pcRepoId = await createDataset(
        token: cleanToken,
        name: generateOpaqueDatasetName(),
        isPrivate: false,
      );
      healedOrCreated = true;
    }
    if (vaultRepoId.isEmpty ||
        vaultRepoId == phoneRepoId ||
        vaultRepoId == pcRepoId) {
      vaultRepoId = await createDataset(
        token: cleanToken,
        name: generateOpaqueDatasetName(),
        isPrivate: true,
      );
      healedOrCreated = true;
    }

    // Self-heal `.cloud_registry.json` inside the Private Vault dataset so future
    // logins and `npx cloudex login` resolve all 3 datasets in a single read!
    if (healedOrCreated ||
        regPhone != phoneRepoId ||
        regPc != pcRepoId ||
        regVault != vaultRepoId) {
      final registryPayload = const JsonEncoder.withIndent('  ').convert({
        'version': 1,
        'username': username,
        'phoneRepoId': phoneRepoId,
        'pcRepoId': pcRepoId,
        'vaultRepoId': vaultRepoId,
        'updatedAt': DateTime.now().toIso8601String(),
      });
      unawaited(
        uploadTextContent(
          repoId: vaultRepoId,
          token: cleanToken,
          targetPath: _registryFilePath,
          content: registryPayload,
          commitMessage: 'Sync CloudeX 3-dataset storage registry',
        ).catchError((_) => false),
      );
    }

    return {
      'username': username,
      'phoneRepoId': phoneRepoId,
      'pcRepoId': pcRepoId,
      'vaultRepoId': vaultRepoId,
    };
  }

  static final Map<String, _DirectUrlCacheEntry> _directUrlCache = {};

  /// Invalidate cached direct URL if a link expires or an access error occurs
  static void invalidateDirectUrl(String url, {String token = ''}) {
    final key = '${url.trim()}|${token.trim().hashCode}';
    _directUrlCache.remove(key);
  }

  /// Resolves a Hugging Face resolve/main URL to the direct pre-signed CDN streaming URL
  /// This prevents ExoPlayer / VideoPlayer from failing with 400 Bad Request / 403 on redirected requests.
  /// Also detects and resolves Git LFS pointer text files directly to S3 / Cloudfront presigned URLs!
  static Future<String> getDirectMediaUrl(String url,
      {String token = ''}) async {
    if (url.isEmpty) return url;
    if (url.startsWith('file://') ||
        url.startsWith('/') ||
        url.contains('cdn-lfs.huggingface.co') ||
        url.contains('amazonaws.com') ||
        url.contains('cloudfront.net')) {
      return url;
    }

    final cacheKey = '${url.trim()}|${token.trim().hashCode}';
    final cached = _directUrlCache[cacheKey];
    if (cached != null && cached.isValid) {
      return cached.directUrl;
    }

    try {
      final sanitizedUrl = Uri.encodeFull(Uri.decodeFull(url));
      final client = HttpClient();
      client.connectionTimeout = const Duration(seconds: 12);
      final request = await client.getUrl(Uri.parse(sanitizedUrl));
      request.followRedirects = false;
      if (token.isNotEmpty) {
        request.headers
            .set(HttpHeaders.authorizationHeader, 'Bearer ${token.trim()}');
      }
      final response =
          await request.close().timeout(const Duration(seconds: 12));

      String? resolvedUrl;

      if (response.statusCode == 302 ||
          response.statusCode == 307 ||
          response.statusCode == 301 ||
          response.statusCode == 303) {
        final location = response.headers.value(HttpHeaders.locationHeader);
        if (location != null && location.isNotEmpty) {
          resolvedUrl = Uri.parse(sanitizedUrl).resolve(location).toString();
        }
      } else if (response.statusCode == 200) {
        // Check if content is a Git LFS pointer text file (common in 2GB files)
        final body = await response.transform(utf8.decoder).join();
        if (body.startsWith('version https://git-lfs.github.com/spec/v1')) {
          final oidMatch = RegExp(r'oid sha256:([a-f0-9]+)').firstMatch(body);
          final sizeMatch = RegExp(r'size (\d+)').firstMatch(body);
          if (oidMatch != null) {
            final oid = oidMatch.group(1)!;
            final size =
                sizeMatch != null ? int.tryParse(sizeMatch.group(1)!) ?? 0 : 0;

            final repoMatch =
                RegExp(r'/datasets/([^/]+/[^/]+)/').firstMatch(sanitizedUrl);
            if (repoMatch != null) {
              final repoId = repoMatch.group(1)!;
              final directLfs = await getLfsDownloadUrl(
                repoId: repoId,
                token: token,
                oid: oid,
                size: size,
              );
              if (directLfs.isNotEmpty) {
                resolvedUrl = directLfs;
              }
            }
          }
        }
      }

      if (resolvedUrl != null && resolvedUrl.isNotEmpty) {
        // Calculate safe TTL: inspect 'Expires' timestamp query param if present
        DateTime expiresAt = DateTime.now().add(const Duration(minutes: 15));
        try {
          final uri = Uri.parse(resolvedUrl);
          final expStr = uri.queryParameters['Expires'];
          if (expStr != null) {
            final expSec = int.tryParse(expStr);
            if (expSec != null) {
              // Deduct 2 minutes safety margin
              expiresAt = DateTime.fromMillisecondsSinceEpoch(expSec * 1000)
                  .subtract(const Duration(minutes: 2));
            }
          }
        } catch (_) {}

        _directUrlCache[cacheKey] = _DirectUrlCacheEntry(
          directUrl: resolvedUrl,
          expiresAt: expiresAt,
        );
        return resolvedUrl;
      }
    } catch (_) {}
    return url;
  }

  /// Request presigned S3 / Cloudfront download URL directly via Hugging Face Git LFS Batch API
  static Future<String> getLfsDownloadUrl({
    required String repoId,
    required String token,
    required String oid,
    required int size,
  }) async {
    try {
      final lfsBatchUrl =
          '$baseUrl/datasets/$repoId.git/info/lfs/objects/batch';
      final response = await http.post(
        Uri.parse(lfsBatchUrl),
        headers: {
          'Accept': 'application/vnd.git-lfs+json',
          'Content-Type': 'application/vnd.git-lfs+json',
          if (token.isNotEmpty) 'Authorization': 'Bearer ${token.trim()}',
        },
        body: jsonEncode({
          'operation': 'download',
          'transfers': ['basic'],
          'ref': {'name': 'refs/heads/main'},
          'objects': [
            {
              'oid': oid,
              'size': size,
            }
          ],
          'hash_algo': 'sha256',
        }),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final objects = data['objects'] as List<dynamic>? ?? [];
        if (objects.isNotEmpty) {
          final first = objects.first as Map<String, dynamic>;
          final actions = first['actions'] as Map<String, dynamic>?;
          if (actions != null && actions['download'] != null) {
            final downloadAction = actions['download'] as Map<String, dynamic>;
            final href = downloadAction['href'] as String?;
            if (href != null && href.isNotEmpty) {
              return href;
            }
          }
        }
      }
    } catch (_) {}
    return '';
  }

  /// Returns true for internal CloudeX/Git/HF system metadata paths that must
  /// never appear in user-facing Gallery, Docs, Code, or Library listings.
  static bool isInternalSystemPath(String rawPath) {
    final p = rawPath.trim();
    if (p.isEmpty) return true;
    final lower = p.toLowerCase();
    final segments = lower.split('/');
    // Any hidden dot-file or dot-folder (e.g. .gitattributes, music/.bytex_catalog.json)
    if (segments.any((s) => s.startsWith('.'))) return true;
    if (lower.startsWith('appdata/') ||
        lower.startsWith('app_updates/') ||
        lower.startsWith('index/') ||
        lower.startsWith('photos/thumbnails/') ||
        lower.startsWith('photos/metadata/')) {
      return true;
    }
    const rootSystemFiles = {
      'readme.md',
      'ui_config.json',
      'version.json',
      'versions_history.json',
      'storage_manifest.json',
    };
    if (segments.length == 1 && rootSystemFiles.contains(segments.first)) {
      return true;
    }
    return false;
  }

  /// List all files in the dataset repository tree (with transient-error retry
  /// and Link-header pagination so files never silently vanish after commits).
  static Future<List<CloudFile>> fetchFiles({
    required String repoId,
    required String token,
    String path = '',
    bool recursive = true,
  }) async {
    // Never pass expand=true on recursive dataset trees: Hugging Face computes
    // per-file git commit metadata on the fly and hangs/times out (>20s) once a
    // dataset reaches ~300-1,000+ entries, causing Gallery to show 0 files.
    // Without expand=true, /tree/main?recursive=true returns path, size, oid,
    // and lfs metadata in <1s, and FileDateLedger restores exact file dates.
    final query = recursive ? '?recursive=true' : '';
    final initialUrl =
        '$baseUrl/api/datasets/$repoId/tree/main${path.isNotEmpty ? '/$path' : ''}$query';
    final headers = <String, String>{
      'Accept': 'application/json',
      'Accept-Encoding': 'gzip',
    };
    if (token.isNotEmpty) {
      headers['Authorization'] = 'Bearer ${token.trim()}';
    }

    final List<CloudFile> allFiles = [];
    String? nextUrl = initialUrl;
    int pageGuard = 0;

    // Support up to 500 pages (500,000 entries) so large cloud libraries never
    // silently truncate at Page 21+.
    while (nextUrl != null && pageGuard < 500) {
      pageGuard++;
      http.Response? response;
      Object? lastErr;
      for (int attempt = 0; attempt < 3; attempt++) {
        try {
          final res = await _sharedClient
              .get(Uri.parse(nextUrl), headers: headers)
              .timeout(const Duration(seconds: 15));
          final transient = res.statusCode == 429 ||
              res.statusCode >= 500 ||
              (res.statusCode == 404 && path.isEmpty);
          if (transient && attempt < 2) {
            await Future.delayed(Duration(milliseconds: 600 * (attempt + 1)));
            continue;
          }
          response = res;
          break;
        } catch (e) {
          lastErr = e;
          if (attempt < 2) {
            await Future.delayed(Duration(milliseconds: 600 * (attempt + 1)));
          }
        }
      }

      if (response == null) {
        throw Exception('Failed to reach Hugging Face for $repoId: $lastErr');
      }

      if (response.statusCode == 200) {
        final List<dynamic> tree = jsonDecode(response.body);
        for (var item in tree) {
          if (item['type'] == 'file' || item['type'] == null) {
            final itemPath = item['path'] as String? ?? '';
            if (isInternalSystemPath(itemPath)) {
              continue;
            }
            allFiles.add(
                CloudFile.fromHfTree(item as Map<String, dynamic>, repoId));
          }
        }
        nextUrl = _parseNextLinkHeader(response.headers['link']);
      } else if (response.statusCode == 404) {
        if (path.isNotEmpty) {
          return allFiles;
        }
        // Never silently treat a root-tree 404 as "0 files" (prevents wiping user's
        // cloud library during transient Hugging Face post-commit CDN propagation).
        throw Exception(
            'Dataset tree temporarily unavailable (404) for $repoId');
      } else {
        throw Exception(
            'Failed to read dataset (${response.statusCode}): ${response.body}');
      }
    }

    return allFiles;
  }

  static String? _parseNextLinkHeader(String? linkHeader) {
    if (linkHeader == null || linkHeader.isEmpty) return null;
    for (final part in linkHeader.split(',')) {
      if (part.contains('rel="next"')) {
        final match = RegExp(r'<([^>]+)>').firstMatch(part);
        if (match != null) return match.group(1);
      }
    }
    return null;
  }

  /// Lists `Photos/Metadata/*.json` paths in the Hugging Face dataset repository.
  static Future<List<String>> fetchMediaMetadataPaths({
    required String repoId,
    required String token,
  }) async {
    final endpoint =
        '$baseUrl/api/datasets/$repoId/tree/main/Photos/Metadata?recursive=true';
    final headers = <String, String>{
      'Accept': 'application/json',
      'Accept-Encoding': 'gzip',
    };
    if (token.isNotEmpty) {
      headers['Authorization'] = 'Bearer ${token.trim()}';
    }
    try {
      final response = await _sharedClient
          .get(Uri.parse(endpoint), headers: headers)
          .timeout(const Duration(seconds: 12));
      if (response.statusCode == 200) {
        final List<dynamic> tree = jsonDecode(response.body);
        return tree
            .where((item) =>
                item is Map &&
                (item['type'] == 'file' || item['type'] == null) &&
                (item['path']?.toString().endsWith('.json') ?? false))
            .map((item) => item['path'].toString())
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  /// Upload a file directly to Hugging Face dataset via Git LFS Streaming + Commit API
  static Future<bool> uploadFile({
    required String repoId,
    required String token,
    required File file,
    required String targetPath,
    String commitMessage = 'Upload file via Bytex Cloud Mobile',
    void Function(
            double progress, int bytesSent, int totalBytes, String statusText)?
        onProgress,
  }) async {
    if (token.isEmpty) {
      throw Exception('Hugging Face User Access Token is required to upload.');
    }
    if (repoId.isEmpty) throw Exception('Dataset Repository ID is required.');

    final fileSize = await file.length();

    // 1. Calculate SHA-256 hash using stream with progress tracking
    onProgress?.call(0.02, 0, fileSize, 'Preparing file...');
    final digest = await sha256.bind(file.openRead()).first;
    final sha256Hex = digest.toString();
    onProgress?.call(0.05, 0, fileSize, 'Connecting to cloud storage...');

    // 2. Request LFS upload authorization & presigned URL from Hugging Face Git LFS Batch API
    final lfsBatchUrl = '$baseUrl/datasets/$repoId.git/info/lfs/objects/batch';
    final lfsBatchResponse = await _sharedClient.post(
      Uri.parse(lfsBatchUrl),
      headers: {
        'Accept': 'application/vnd.git-lfs+json',
        'Content-Type': 'application/vnd.git-lfs+json',
        'Authorization': 'Bearer ${token.trim()}',
      },
      body: jsonEncode({
        'operation': 'upload',
        'transfers': ['basic'],
        'ref': {'name': 'refs/heads/main'},
        'objects': [
          {
            'oid': sha256Hex,
            'size': fileSize,
          }
        ],
        'hash_algo': 'sha256',
      }),
    );

    if (lfsBatchResponse.statusCode == 401 ||
        lfsBatchResponse.statusCode == 403) {
      throw Exception(
          'Hugging Face access denied (${lfsBatchResponse.statusCode}): Please ensure your token has "Write" permissions for this dataset.');
    } else if (lfsBatchResponse.statusCode != 200) {
      throw Exception(
          'LFS Batch error (${lfsBatchResponse.statusCode}): ${lfsBatchResponse.body}');
    }

    final batchData = jsonDecode(lfsBatchResponse.body) as Map<String, dynamic>;
    final objects = batchData['objects'] as List<dynamic>? ?? [];
    if (objects.isNotEmpty) {
      final firstObj = objects.first as Map<String, dynamic>;
      final actions = firstObj['actions'] as Map<String, dynamic>?;
      if (actions != null && actions['upload'] != null) {
        final uploadAction = actions['upload'] as Map<String, dynamic>;
        final uploadHref = uploadAction['href'] as String;
        final rawHeaders =
            uploadAction['header'] as Map<String, dynamic>? ?? {};

        // Use Dart HttpClient configured for large file streaming & high resilience
        final client = HttpClient();
        client.connectionTimeout = const Duration(minutes: 10);
        client.idleTimeout = const Duration(minutes: 10);

        try {
          final request = await client.openUrl('PUT', Uri.parse(uploadHref));
          rawHeaders.forEach((k, v) => request.headers.set(k, v.toString()));
          request.contentLength = fileSize;
          request.bufferOutput = false; // direct stream to network socket

          int bytesSent = 0;
          final progressStream = file.openRead().transform(
            StreamTransformer<List<int>, List<int>>.fromHandlers(
              handleData: (chunk, sink) {
                bytesSent += chunk.length;
                if (fileSize > 0) {
                  final progress = 0.05 + ((bytesSent / fileSize) * 0.93);
                  final sentMb = (bytesSent / (1024 * 1024)).toStringAsFixed(1);
                  final totalMb = (fileSize / (1024 * 1024)).toStringAsFixed(1);
                  onProgress?.call(
                    progress.clamp(0.05, 0.98),
                    bytesSent,
                    fileSize,
                    'Uploading $sentMb MB / $totalMb MB',
                  );
                }
                sink.add(chunk);
              },
            ),
          );

          // addStream strictly respects network socket backpressure (real upload speed)
          await request.addStream(progressStream);

          onProgress?.call(
              0.98, fileSize, fileSize, 'Finalizing cloud storage transfer...');
          final response =
              await request.close().timeout(const Duration(seconds: 12));
          if (response.statusCode != 200 &&
              response.statusCode != 201 &&
              response.statusCode != 204) {
            final errBody = await response.transform(utf8.decoder).join();
            throw Exception(
                'Failed to upload data to LFS storage (${response.statusCode}): $errBody');
          }
        } finally {
          client.close();
        }
      }
    }

    return _commitSingleLfsPointer(
      repoId: repoId,
      token: token,
      targetPath: targetPath,
      sha256Hex: sha256Hex,
      fileSize: fileSize,
      commitMessage: commitMessage,
      onProgress: onProgress,
    );
  }

  static final Map<String, Future<void>> _repoCommitLocks = {};
  static final Map<String, DateTime> _repoLastCommitAt = {};

  /// Serializes Hugging Face `/commit/main` requests per repository and retries
  /// HTTP 429 (rate limit), 409 (concurrent Git lock), and 5xx responses using
  /// `Retry-After` / exponential backoff so batch link uploads never fail with 429.
  @visibleForTesting
  static Duration parseRetryDelay(http.Response response, int attempt) {
    final retryHeader = response.headers['retry-after']?.trim();
    if (retryHeader != null && retryHeader.isNotEmpty) {
      final secs = int.tryParse(retryHeader);
      if (secs != null && secs > 0) {
        return Duration(seconds: secs.clamp(2, 45));
      }
    }
    final bodyMatch = RegExp(
      r'retry\s+after\s+(\d+)\s*s',
      caseSensitive: false,
    ).firstMatch(response.body);
    if (bodyMatch != null) {
      final secs = int.tryParse(bodyMatch.group(1)!) ?? 5;
      return Duration(seconds: secs.clamp(2, 45));
    }
    const backoffSeconds = [3, 6, 12, 20, 30];
    final idx = attempt.clamp(0, backoffSeconds.length - 1);
    return Duration(seconds: backoffSeconds[idx]);
  }

  static Future<http.Response> _postCommitNdjsonWithRetry({
    required String repoId,
    required String token,
    required String ndjsonBody,
    void Function(String status)? onRetryStatus,
  }) async {
    final prev = _repoCommitLocks[repoId] ?? Future<void>.value();
    final completer = Completer<void>();
    _repoCommitLocks[repoId] = prev.then((_) => completer.future);
    try {
      await prev;
      final commitUrl = '$baseUrl/api/datasets/$repoId/commit/main';
      final bodyBytes = utf8.encode(ndjsonBody);
      http.Response? lastResponse;

      for (int attempt = 0; attempt < 6; attempt++) {
        // Gentle per-repo pacing prevents burst HTTP 429 when multiple link downloads finish together
        final lastAt = _repoLastCommitAt[repoId];
        if (lastAt != null) {
          final elapsedMs = DateTime.now().difference(lastAt).inMilliseconds;
          if (elapsedMs < 1100) {
            await Future<void>.delayed(Duration(milliseconds: 1100 - elapsedMs));
          }
        }

        final resp = await _sharedClient
            .post(
              Uri.parse(commitUrl),
              headers: {
                'Authorization': 'Bearer ${token.trim()}',
                'Content-Type': 'application/x-ndjson',
              },
              body: bodyBytes,
            )
            .timeout(const Duration(seconds: 45));
        _repoLastCommitAt[repoId] = DateTime.now();
        lastResponse = resp;

        if (resp.statusCode == 200 || resp.statusCode == 201) {
          return resp;
        }
        final retryable = resp.statusCode == 429 ||
            resp.statusCode == 409 ||
            resp.statusCode == 500 ||
            resp.statusCode == 502 ||
            resp.statusCode == 503 ||
            resp.statusCode == 504;
        if (!retryable || attempt == 5) {
          return resp;
        }
        final delay = parseRetryDelay(resp, attempt);
        onRetryStatus?.call(
          resp.statusCode == 429
              ? 'Cloud rate limit, retrying in ${delay.inSeconds}s...'
              : 'Cloud busy (${resp.statusCode}), retrying in ${delay.inSeconds}s...',
        );
        await Future<void>.delayed(delay);
      }
      return lastResponse!;
    } finally {
      if (!completer.isCompleted) completer.complete();
    }
  }

  // 3. Commit file pointer to Git repository via Hugging Face Commit API (NDJSON)
  static Future<bool> _commitSingleLfsPointer({
    required String repoId,
    required String token,
    required String targetPath,
    required String sha256Hex,
    required int fileSize,
    required String commitMessage,
    void Function(double progress, int sentBytes, int totalBytes, String status)?
        onProgress,
  }) async {
    onProgress?.call(
        0.99, fileSize, fileSize, 'Committing file pointer to Hugging Face...');
    final headerOp = jsonEncode({
      'key': 'header',
      'value': {
        'summary': commitMessage,
      },
    });
    final fileOp = jsonEncode({
      'key': 'lfsFile',
      'value': {
        'path': targetPath,
        'algo': 'sha256',
        'oid': sha256Hex,
        'size': fileSize,
      },
    });
    final ndjsonBody = '$headerOp\n$fileOp\n';
    final commitResponse = await _postCommitNdjsonWithRetry(
      repoId: repoId,
      token: token,
      ndjsonBody: ndjsonBody,
      onRetryStatus: (msg) => onProgress?.call(0.99, fileSize, fileSize, msg),
    );
    if (commitResponse.statusCode == 200 || commitResponse.statusCode == 201) {
      onProgress?.call(1.0, fileSize, fileSize, 'Upload complete (100%)');
      return true;
    }
    throw Exception(
        'Hugging Face commit error (${commitResponse.statusCode}): ${commitResponse.body}');
  }

  /// Download file stream from Hugging Face resolve URL to local disk with progress
  static Future<File> downloadFile({
    required String url,
    required String savePath,
    String token = '',
    void Function(double progress, int receivedBytes, int totalBytes)?
        onProgress,
  }) async {
    final client = http.Client();
    final targetFile = File(savePath);
    if (!await targetFile.parent.exists()) {
      await targetFile.parent.create(recursive: true);
    }
    final tempDir = Directory('${Directory.systemTemp.path}/cloudex_dl_parts');
    if (!await tempDir.exists()) {
      await tempDir.create(recursive: true);
    }
    final safeKey = sha256.convert(utf8.encode(savePath)).toString().substring(0, 24);
    final partialFile = File('${tempDir.path}/$safeKey.part');
    final resumeFile = File('${tempDir.path}/$safeKey.resume.json');
    final uri = Uri.parse(url);
    final stableQuery = Map<String, String>.from(uri.queryParameters)
      ..removeWhere((key, _) =>
          const {
            'token',
            'signature',
            'sig',
            'expire',
            'expires',
            'ip',
            'range',
            'x-amz-algorithm',
            'x-amz-credential',
            'x-amz-date',
            'x-amz-expires',
            'x-amz-security-token',
            'x-amz-signature',
            'x-amz-signedheaders',
          }.contains(key.toLowerCase()) ||
          key.toLowerCase().startsWith('x-amz-') ||
          key.toLowerCase().startsWith('x-goog-'));
    final resourceKey = uri.replace(queryParameters: stableQuery).toString();

    try {
      final previous = await resumeFile.exists()
          ? jsonDecode(await resumeFile.readAsString())
          : null;
      final canResume = previous is Map &&
          previous['resource'] == resourceKey &&
          await partialFile.exists();
      if (!canResume) {
        if (await partialFile.exists()) await partialFile.delete();
        await resumeFile.writeAsString(jsonEncode({'resource': resourceKey}));
      }
      var offset = canResume ? await partialFile.length() : 0;
      final request = http.Request('GET', uri);
      if (token.isNotEmpty) {
        request.headers['Authorization'] = 'Bearer ${token.trim()}';
      }
      if (offset > 0) request.headers['Range'] = 'bytes=$offset-';

      final response =
          await client.send(request).timeout(const Duration(seconds: 45));
      if (response.statusCode != 200 && response.statusCode != 206) {
        await response.stream.drain<void>();
        throw HttpException('Download failed (${response.statusCode}).');
      }

      if (response.statusCode == 200 && offset > 0) {
        // The server ignored Range, so replace the partial file with this full response.
        offset = 0;
      }
      final contentRange = response.headers['content-range'];
      if (response.statusCode == 206 && offset > 0 && contentRange != null) {
        final returnedStart = int.tryParse(
          RegExp(r'^bytes\s+(\d+)-').firstMatch(contentRange)?.group(1) ?? '',
        );
        if (returnedStart != null && returnedStart != offset) {
          await response.stream.drain<void>();
          throw HttpException('Server resumed from an unexpected byte offset.');
        }
      }
      final totalFromRange = contentRange != null && contentRange.contains('/')
          ? int.tryParse(contentRange.split('/').last.trim())
          : null;
      final totalBytes = totalFromRange ??
          (response.contentLength != null
              ? response.contentLength! + offset
              : 0);
      var receivedBytes = offset;
      final sink = partialFile.openWrite(
        mode: offset == 0 ? FileMode.write : FileMode.append,
      );
      try {
        await for (final chunk in response.stream.timeout(
          const Duration(seconds: 45),
        )) {
          sink.add(chunk);
          receivedBytes += chunk.length;
          if (totalBytes > 0 && onProgress != null) {
            onProgress(
              (receivedBytes / totalBytes).clamp(0.0, 1.0),
              receivedBytes,
              totalBytes,
            );
          }
        }
        await sink.flush();
      } finally {
        await sink.close();
      }

      final actualBytes = await partialFile.length();
      if (actualBytes == 0 || (totalBytes > 0 && actualBytes < totalBytes)) {
        throw HttpException(
            'Download interrupted at $actualBytes/$totalBytes bytes.');
      }
      if (await targetFile.exists()) await targetFile.delete();
      await partialFile.rename(targetFile.path);
      if (await resumeFile.exists()) await resumeFile.delete();
      onProgress?.call(
          1.0, actualBytes, totalBytes > 0 ? totalBytes : actualBytes);
      return targetFile;
    } finally {
      client.close();
    }
  }

  /// Resolves a unique repository path by appending ` (1)`, ` (2)`, etc. if [desiredPath] exists.
  static String resolveUniqueTargetPath(
    String desiredPath,
    Set<String> existingPaths,
  ) {
    if (!existingPaths.contains(desiredPath)) return desiredPath;
    final slashIdx = desiredPath.lastIndexOf('/');
    final dir = slashIdx >= 0 ? desiredPath.substring(0, slashIdx + 1) : '';
    final fileName =
        slashIdx >= 0 ? desiredPath.substring(slashIdx + 1) : desiredPath;
    final dotIdx = fileName.lastIndexOf('.');
    final base = dotIdx > 0 ? fileName.substring(0, dotIdx) : fileName;
    final ext = dotIdx > 0 ? fileName.substring(dotIdx) : '';

    var counter = 1;
    while (true) {
      final candidate = '$dir$base ($counter)$ext';
      if (!existingPaths.contains(candidate)) return candidate;
      counter++;
    }
  }

  /// Move or rename a file on Hugging Face in a single atomic commit.
  /// Preserves LFS OIDs without re-uploading large media files.
  static Future<bool> moveOrRenameFile({
    required String repoId,
    required String token,
    required String oldPath,
    required String newPath,
    String commitMessage = 'Move/rename file via Bytex Cloud Mobile',
  }) async {
    if (token.isEmpty || repoId.isEmpty) return false;
    if (oldPath == newPath) return true;

    String? lfsOid;
    int lfsSize = 0;

    try {
      final infoResp = await http
          .post(
            Uri.parse('$baseUrl/api/datasets/$repoId/paths-info/main'),
            headers: {
              'Authorization': 'Bearer ${token.trim()}',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'paths': [oldPath],
            }),
          )
          .timeout(const Duration(seconds: 15));
      if (infoResp.statusCode == 200) {
        final decoded = jsonDecode(infoResp.body);
        if (decoded is List && decoded.isNotEmpty) {
          final first = decoded.first as Map<String, dynamic>;
          final lfs = first['lfs'] as Map<String, dynamic>?;
          if (lfs != null && lfs['oid'] != null) {
            lfsOid = lfs['oid'].toString();
            lfsSize = (lfs['size'] as num?)?.toInt() ??
                (first['size'] as num?)?.toInt() ??
                0;
          }
        }
      }
    } catch (_) {}

    final headerOp = jsonEncode({
      'key': 'header',
      'value': {'summary': commitMessage},
    });

    String createOp;
    if (lfsOid != null && lfsOid.isNotEmpty) {
      createOp = jsonEncode({
        'key': 'lfsFile',
        'value': {
          'path': newPath,
          'algo': 'sha256',
          'oid': lfsOid,
          'size': lfsSize,
        },
      });
    } else {
      final encodedOld = oldPath.split('/').map(Uri.encodeComponent).join('/');
      final dlResp = await http.get(
        Uri.parse('$baseUrl/datasets/$repoId/resolve/main/$encodedOld'),
        headers: {'Authorization': 'Bearer ${token.trim()}'},
      );
      if (dlResp.statusCode != 200) {
        throw Exception(
            'Failed to read source file for move/rename (${dlResp.statusCode})');
      }
      createOp = jsonEncode({
        'key': 'file',
        'value': {
          'path': newPath,
          'content': base64Encode(dlResp.bodyBytes),
          'encoding': 'base64',
        },
      });
    }

    final deleteOp = jsonEncode({
      'key': 'deletedFile',
      'value': {'path': oldPath},
    });

    final ndjsonBody = '$headerOp\n$createOp\n$deleteOp\n';
    final response = await http
        .post(
          Uri.parse('$baseUrl/api/datasets/$repoId/commit/main'),
          headers: {
            'Authorization': 'Bearer ${token.trim()}',
            'Content-Type': 'application/x-ndjson',
          },
          body: utf8.encode(ndjsonBody),
        )
        .timeout(const Duration(seconds: 25));

    if (response.statusCode == 200 || response.statusCode == 201) {
      invalidateDirectUrl('$baseUrl/datasets/$repoId/resolve/main/$oldPath',
          token: token);
      invalidateDirectUrl('$baseUrl/datasets/$repoId/resolve/main/$newPath',
          token: token);
      return true;
    }
    throw Exception(
        'Failed to move/rename file on Hugging Face (${response.statusCode}): ${response.body}');
  }

  /// Batch-moves/renames multiple files inside the SAME Hugging Face dataset repo
  /// in a single `paths-info` lookup + single atomic NDJSON Git commit (~1s total).
  static Future<bool> moveFilesBatch({
    required String repoId,
    required String token,
    required List<({String oldPath, String newPath})> moves,
    String commitMessage = 'Batch move/rename files via CloudeX',
  }) async {
    final validMoves = moves
        .where((m) =>
            m.oldPath.trim().isNotEmpty &&
            m.newPath.trim().isNotEmpty &&
            m.oldPath != m.newPath)
        .toList();
    if (token.isEmpty || repoId.isEmpty || validMoves.isEmpty) return false;
    if (validMoves.length == 1) {
      return moveOrRenameFile(
        repoId: repoId,
        token: token,
        oldPath: validMoves.first.oldPath,
        newPath: validMoves.first.newPath,
        commitMessage: commitMessage,
      );
    }

    // 1. Single batch paths-info lookup for all source AND destination files (for idempotent retry)
    final lfsByPath = <String, ({String oid, int size})>{};
    final existingPaths = <String>{};
    bool pathsInfoSucceeded = false;
    try {
      final checkPaths = <String>{
        for (final m in validMoves) m.oldPath,
        for (final m in validMoves) m.newPath,
      }.toList();
      final infoResp = await _sharedClient
          .post(
            Uri.parse('$baseUrl/api/datasets/$repoId/paths-info/main'),
            headers: {
              'Authorization': 'Bearer ${token.trim()}',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'paths': checkPaths}),
          )
          .timeout(const Duration(seconds: 15));
      if (infoResp.statusCode == 200) {
        pathsInfoSucceeded = true;
        final decoded = jsonDecode(infoResp.body);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map<String, dynamic>) {
              final p = item['path']?.toString() ?? '';
              if (p.isNotEmpty) existingPaths.add(p);
              final lfs = item['lfs'] as Map<String, dynamic>?;
              if (p.isNotEmpty && lfs != null && lfs['oid'] != null) {
                lfsByPath[p] = (
                  oid: lfs['oid'].toString(),
                  size: (lfs['size'] as num?)?.toInt() ??
                      (item['size'] as num?)?.toInt() ??
                      0,
                );
              }
            }
          }
        }
      }
    } catch (_) {}

    final lines = <String>[
      jsonEncode({
        'key': 'header',
        'value': {'summary': commitMessage},
      }),
    ];

    int alreadyMovedCount = 0;
    for (final m in validMoves) {
      if (pathsInfoSucceeded &&
          !existingPaths.contains(m.oldPath) &&
          existingPaths.contains(m.newPath)) {
        alreadyMovedCount++;
        continue;
      }
      final lfs = lfsByPath[m.oldPath];
      if (lfs != null && lfs.oid.isNotEmpty) {
        lines.add(jsonEncode({
          'key': 'lfsFile',
          'value': {
            'path': m.newPath,
            'algo': 'sha256',
            'oid': lfs.oid,
            'size': lfs.size,
          },
        }));
      } else {
        final encodedOld =
            m.oldPath.split('/').map(Uri.encodeComponent).join('/');
        final dlResp = await _sharedClient
            .get(
              Uri.parse('$baseUrl/datasets/$repoId/resolve/main/$encodedOld'),
              headers: {'Authorization': 'Bearer ${token.trim()}'},
            )
            .timeout(const Duration(seconds: 20));
        if (dlResp.statusCode == 404 && existingPaths.contains(m.newPath)) {
          alreadyMovedCount++;
          continue;
        }
        if (dlResp.statusCode != 200) {
          throw Exception(
              'Failed to read source file "${m.oldPath}" for batch move (${dlResp.statusCode})');
        }
        lines.add(jsonEncode({
          'key': 'file',
          'value': {
            'path': m.newPath,
            'content': base64Encode(dlResp.bodyBytes),
            'encoding': 'base64',
          },
        }));
      }
      lines.add(jsonEncode({
        'key': 'deletedFile',
        'value': {'path': m.oldPath},
      }));
    }

    if (lines.length <= 1) {
      return alreadyMovedCount > 0;
    }
    final response = await _sharedClient
        .post(
          Uri.parse('$baseUrl/api/datasets/$repoId/commit/main'),
          headers: {
            'Authorization': 'Bearer ${token.trim()}',
            'Content-Type': 'application/x-ndjson',
          },
          body: utf8.encode('${lines.join('\n')}\n'),
        )
        .timeout(const Duration(seconds: 25));

    if (response.statusCode == 200 || response.statusCode == 201) {
      for (final m in validMoves) {
        invalidateDirectUrl(
            '$baseUrl/datasets/$repoId/resolve/main/${m.oldPath}',
            token: token);
        invalidateDirectUrl(
            '$baseUrl/datasets/$repoId/resolve/main/${m.newPath}',
            token: token);
      }
      return true;
    }
    return false;
  }

  /// Copies one or more files within the same Hugging Face dataset repository
  /// in a single atomic zero-byte LFS pointer commit (keeps the original file).
  static Future<bool> copyFilesBatch({
    required String repoId,
    required String token,
    required List<({String oldPath, String newPath})> copies,
    String commitMessage = 'Copy files via CloudeX',
  }) async {
    if (token.isEmpty || repoId.isEmpty || copies.isEmpty) return false;
    final valid = copies
        .where((c) =>
            c.oldPath.trim().isNotEmpty &&
            c.newPath.trim().isNotEmpty &&
            c.oldPath.trim() != c.newPath.trim())
        .toList();
    if (valid.isEmpty) return true;

    final lfsByPath = <String, ({String oid, int size})>{};
    try {
      final infoResp = await _sharedClient
          .post(
            Uri.parse('$baseUrl/api/datasets/$repoId/paths-info/main'),
            headers: {
              'Authorization': 'Bearer ${token.trim()}',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'paths': valid.map((c) => c.oldPath).toList(),
            }),
          )
          .timeout(const Duration(seconds: 15));
      if (infoResp.statusCode == 200) {
        final decoded = jsonDecode(infoResp.body);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map<String, dynamic>) {
              final p = item['path']?.toString() ?? '';
              final lfs = item['lfs'] as Map<String, dynamic>?;
              if (p.isNotEmpty && lfs != null && lfs['oid'] != null) {
                lfsByPath[p] = (
                  oid: lfs['oid'].toString(),
                  size: (lfs['size'] as num?)?.toInt() ??
                      (item['size'] as num?)?.toInt() ??
                      0,
                );
              }
            }
          }
        }
      }
    } catch (_) {}

    final lines = <String>[
      jsonEncode({
        'key': 'header',
        'value': {'summary': commitMessage},
      }),
    ];

    for (final c in valid) {
      final lfs = lfsByPath[c.oldPath];
      if (lfs != null && lfs.oid.isNotEmpty) {
        lines.add(jsonEncode({
          'key': 'lfsFile',
          'value': {
            'path': c.newPath,
            'algo': 'sha256',
            'oid': lfs.oid,
            'size': lfs.size,
          },
        }));
      } else {
        final encodedOld =
            c.oldPath.split('/').map(Uri.encodeComponent).join('/');
        final dlResp = await _sharedClient.get(
          Uri.parse('$baseUrl/datasets/$repoId/resolve/main/$encodedOld'),
          headers: {'Authorization': 'Bearer ${token.trim()}'},
        ).timeout(const Duration(seconds: 20));
        if (dlResp.statusCode != 200) continue;
        lines.add(jsonEncode({
          'key': 'file',
          'value': {
            'path': c.newPath,
            'content': base64Encode(dlResp.bodyBytes),
            'encoding': 'base64',
          },
        }));
      }
    }

    if (lines.length <= 1) return false;
    final response = await _sharedClient
        .post(
          Uri.parse('$baseUrl/api/datasets/$repoId/commit/main'),
          headers: {
            'Authorization': 'Bearer ${token.trim()}',
            'Content-Type': 'application/x-ndjson',
          },
          body: utf8.encode('${lines.join('\n')}\n'),
        )
        .timeout(const Duration(seconds: 25));
    return response.statusCode == 200 || response.statusCode == 201;
  }

  /// Transfers a file across two different Hugging Face dataset repositories
  /// (e.g., main CloudeX storage <-> dedicated Private Vault dataset), then
  /// removes the original file from [sourceRepoId].
  /// Uses a fast 0-byte LFS pointer dedup check first (~1s) before falling back
  /// Batched 0-byte cross-repo copy (e.g. Private Vault <-> General Storage)
  /// preserving the source files in [sourceRepoId].
  static Future<bool> copyFilesBatchBetweenRepos({
    required String sourceRepoId,
    required String targetRepoId,
    required String token,
    required List<({String oldPath, String newPath})> copies,
    String commitMessage = 'Copy cloud files via CloudeX',
  }) {
    return transferFilesBatchBetweenRepos(
      sourceRepoId: sourceRepoId,
      targetRepoId: targetRepoId,
      token: token,
      moves: copies,
      commitMessage: commitMessage,
      deleteSource: false,
    );
  }

  /// Batched 0-byte cross-repo transfer (Private Vault <-> Gallery).
  /// Moves or copies N files in 2–3 HTTP calls total (~1.2s) instead of N * 4 sequential calls!
  static Future<bool> transferFilesBatchBetweenRepos({
    required String sourceRepoId,
    required String targetRepoId,
    required String token,
    required List<({String oldPath, String newPath})> moves,
    String commitMessage = 'Sync cloud storage',
    bool deleteSource = true,
  }) async {
    if (token.isEmpty ||
        sourceRepoId.isEmpty ||
        targetRepoId.isEmpty ||
        moves.isEmpty) {
      return false;
    }
    if (sourceRepoId == targetRepoId) {
      return deleteSource
          ? moveFilesBatch(
              repoId: sourceRepoId,
              token: token,
              moves: moves,
              commitMessage: commitMessage,
            )
          : copyFilesBatch(
              repoId: sourceRepoId,
              token: token,
              copies: moves,
              commitMessage: commitMessage,
            );
    }

    final remaining = <({String oldPath, String newPath})>[];
    final lfsReady =
        <({String oldPath, String newPath, String oid, int size})>[];

    try {
      final infoResp = await _sharedClient
          .post(
            Uri.parse('$baseUrl/api/datasets/$sourceRepoId/paths-info/main'),
            headers: {
              'Authorization': 'Bearer ${token.trim()}',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'paths': moves.map((m) => m.oldPath).toList(),
            }),
          )
          .timeout(const Duration(seconds: 12));

      final byPath = <String, Map<String, dynamic>>{};
      if (infoResp.statusCode == 200) {
        final decoded = jsonDecode(infoResp.body);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map<String, dynamic>) {
              final p = item['path']?.toString() ?? '';
              if (p.isNotEmpty) byPath[p] = item;
            }
          }
        }
      }

      for (final m in moves) {
        final info = byPath[m.oldPath];
        final lfs = info?['lfs'] as Map<String, dynamic>?;
        final oid = lfs?['oid']?.toString() ?? '';
        final size = (lfs?['size'] as num?)?.toInt() ??
            (info?['size'] as num?)?.toInt() ??
            0;
        if (oid.isNotEmpty && size > 0) {
          lfsReady.add((
            oldPath: m.oldPath,
            newPath: m.newPath,
            oid: oid,
            size: size,
          ));
        } else {
          remaining.add(m);
        }
      }

      if (lfsReady.isNotEmpty) {
        // Attempt direct 0-byte atomic commit of all LFS pointers into targetRepo!
        final lines = <String>[
          jsonEncode({
            'key': 'header',
            'value': {'summary': commitMessage},
          }),
          for (final item in lfsReady)
            jsonEncode({
              'key': 'lfsFile',
              'value': {
                'path': item.newPath,
                'algo': 'sha256',
                'oid': item.oid,
                'size': item.size,
              },
            }),
        ];
        final commitResp = await _sharedClient
            .post(
              Uri.parse('$baseUrl/api/datasets/$targetRepoId/commit/main'),
              headers: {
                'Authorization': 'Bearer ${token.trim()}',
                'Content-Type': 'application/x-ndjson',
              },
              body: utf8.encode('${lines.join('\n')}\n'),
            )
            .timeout(const Duration(seconds: 20));
        if (commitResp.statusCode == 200 || commitResp.statusCode == 201) {
          final sourceRemoved = deleteSource
              ? await deleteFilesBatch(
                  repoId: sourceRepoId,
                  token: token,
                  targetPaths: lfsReady.map((e) => e.oldPath).toList(),
                  commitMessage: 'Sync cloud storage',
                  purgeGitHistory: false,
                )
              : true;
          for (final item in lfsReady) {
            if (deleteSource) {
              invalidateDirectUrl(
                  '$baseUrl/datasets/$sourceRepoId/resolve/main/${item.oldPath}',
                  token: token);
            }
            invalidateDirectUrl(
                '$baseUrl/datasets/$targetRepoId/resolve/main/${item.newPath}',
                token: token);
          }
          if (!sourceRemoved) {
            remaining.addAll(lfsReady
                .map((item) => (oldPath: item.oldPath, newPath: item.newPath)));
          }
        } else {
          for (final item in lfsReady) {
            remaining.add((oldPath: item.oldPath, newPath: item.newPath));
          }
        }
      }
    } catch (_) {
      remaining.addAll(moves);
    }

    bool allOk = true;
    for (final m in remaining) {
      final ok = await transferFileBetweenRepos(
        sourceRepoId: sourceRepoId,
        targetRepoId: targetRepoId,
        token: token,
        oldPath: m.oldPath,
        newPath: m.newPath,
        commitMessage: commitMessage,
        deleteSource: deleteSource,
      );
      if (!ok) allOk = false;
    }
    return allOk;
  }

  /// Cross-repo single file move or copy with 0-byte LFS dedup fast-path and
  /// streaming download + re-upload fallback.
  static Future<bool> transferFileBetweenRepos({
    required String sourceRepoId,
    required String targetRepoId,
    required String token,
    required String oldPath,
    required String newPath,
    String commitMessage = 'Transfer file to Private Vault via CloudeX',
    bool deleteSource = true,
  }) async {
    if (token.isEmpty || sourceRepoId.isEmpty || targetRepoId.isEmpty) {
      return false;
    }
    if (sourceRepoId == targetRepoId) {
      return deleteSource
          ? moveOrRenameFile(
              repoId: sourceRepoId,
              token: token,
              oldPath: oldPath,
              newPath: newPath,
              commitMessage: commitMessage,
            )
          : copyFilesBatch(
              repoId: sourceRepoId,
              token: token,
              copies: [(oldPath: oldPath, newPath: newPath)],
              commitMessage: commitMessage,
            );
    }

    // Fast path (~1s, 0 bytes downloaded): check if source is an LFS blob already
    // deduplicated on Hugging Face storage so targetRepo can link it instantly.
    try {
      final infoResp = await _sharedClient
          .post(
            Uri.parse('$baseUrl/api/datasets/$sourceRepoId/paths-info/main'),
            headers: {
              'Authorization': 'Bearer ${token.trim()}',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'paths': [oldPath],
            }),
          )
          .timeout(const Duration(seconds: 12));
      if (infoResp.statusCode == 200) {
        final decoded = jsonDecode(infoResp.body);
        if (decoded is List && decoded.isNotEmpty) {
          final first = decoded.first as Map<String, dynamic>;
          final lfs = first['lfs'] as Map<String, dynamic>?;
          final oid = lfs?['oid']?.toString() ?? '';
          final size = (lfs?['size'] as num?)?.toInt() ??
              (first['size'] as num?)?.toInt() ??
              0;
          if (oid.isNotEmpty && size > 0) {
            final lfsBatchResp = await _sharedClient
                .post(
                  Uri.parse(
                      '$baseUrl/datasets/$targetRepoId.git/info/lfs/objects/batch'),
                  headers: {
                    'Authorization': 'Bearer ${token.trim()}',
                    'Accept': 'application/vnd.git-lfs+json',
                    'Content-Type': 'application/vnd.git-lfs+json',
                  },
                  body: jsonEncode({
                    'operation': 'upload',
                    'transfers': ['basic'],
                    'objects': [
                      {'oid': oid, 'size': size},
                    ],
                  }),
                )
                .timeout(const Duration(seconds: 12));
            if (lfsBatchResp.statusCode == 200) {
              final batchJson = jsonDecode(lfsBatchResp.body);
              final objs =
                  batchJson is Map ? batchJson['objects'] as List? : null;
              final firstObj =
                  (objs != null && objs.isNotEmpty && objs.first is Map)
                      ? objs.first as Map
                      : null;
              final actions = firstObj?['actions'];
              final alreadyStored = firstObj != null &&
                  firstObj['error'] == null &&
                  (actions == null || (actions is Map && actions.isEmpty));
              if (alreadyStored) {
                final ndjson = '${jsonEncode({
                      'key': 'header',
                      'value': {'summary': commitMessage},
                    })}\n${jsonEncode({
                      'key': 'lfsFile',
                      'value': {
                        'path': newPath,
                        'algo': 'sha256',
                        'oid': oid,
                        'size': size,
                      },
                    })}\n';
                final commitResp = await _sharedClient
                    .post(
                      Uri.parse(
                          '$baseUrl/api/datasets/$targetRepoId/commit/main'),
                      headers: {
                        'Authorization': 'Bearer ${token.trim()}',
                        'Content-Type': 'application/x-ndjson',
                      },
                      body: utf8.encode(ndjson),
                    )
                    .timeout(const Duration(seconds: 20));
                if (commitResp.statusCode == 200 ||
                    commitResp.statusCode == 201) {
                  final sourceRemoved = deleteSource
                      ? await deleteFilesBatch(
                          repoId: sourceRepoId,
                          token: token,
                          targetPaths: [oldPath],
                          commitMessage:
                              'Remove original after Vault transfer',
                          purgeGitHistory: false,
                        )
                      : true;
                  if (deleteSource) {
                    invalidateDirectUrl(
                        '$baseUrl/datasets/$sourceRepoId/resolve/main/$oldPath',
                        token: token);
                  }
                  invalidateDirectUrl(
                      '$baseUrl/datasets/$targetRepoId/resolve/main/$newPath',
                      token: token);
                  if (sourceRemoved) return true;
                }
              }
            }
          }
        }
      }
    } catch (_) {}

    final encodedOld = oldPath.split('/').map(Uri.encodeComponent).join('/');
    final directUrl = await getDirectMediaUrl(
      '$baseUrl/datasets/$sourceRepoId/resolve/main/$encodedOld',
      token: token,
    );
    final tmpFile = File(
      '${Directory.systemTemp.path}/cdx_vault_xfer_${DateTime.now().microsecondsSinceEpoch}',
    );
    try {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 20);
      try {
        final req = await client.getUrl(Uri.parse(directUrl));
        if (!directUrl.contains('amazonaws.com') &&
            !directUrl.contains('cloudfront.net')) {
          req.headers
              .set(HttpHeaders.authorizationHeader, 'Bearer ${token.trim()}');
        }
        final resp = await req.close().timeout(const Duration(seconds: 45));
        if (resp.statusCode != 200) {
          throw Exception(
              'Failed to download source file (${resp.statusCode})');
        }
        final sink = tmpFile.openWrite();
        await resp.pipe(sink);
      } finally {
        client.close();
      }

      final uploaded = await uploadFile(
        repoId: targetRepoId,
        token: token,
        file: tmpFile,
        targetPath: newPath,
        commitMessage: commitMessage,
      );
      if (!uploaded) return false;

      final sourceRemoved = deleteSource
          ? await deleteFilesBatch(
              repoId: sourceRepoId,
              token: token,
              targetPaths: [oldPath],
              commitMessage: 'Remove original after Vault transfer',
              purgeGitHistory: false,
            )
          : true;
      if (deleteSource) {
        invalidateDirectUrl(
            '$baseUrl/datasets/$sourceRepoId/resolve/main/$oldPath',
            token: token);
      }
      invalidateDirectUrl(
          '$baseUrl/datasets/$targetRepoId/resolve/main/$newPath',
          token: token);
      return sourceRemoved;
    } finally {
      try {
        if (await tmpFile.exists()) await tmpFile.delete();
      } catch (_) {}
    }
  }

  /// Squash all historical commits on [branch] into a single tip commit via
  /// Hugging Face's official `super-squash` endpoint so deleted files leave
  /// zero commit/path history in the dataset repository's Git log.
  static Future<bool> superSquashHistory({
    required String repoId,
    required String token,
    String branch = 'main',
    String message = 'Purge deleted history via CloudeX',
    http.Client? client,
  }) async {
    if (token.isEmpty || repoId.isEmpty) return false;
    final c = client ?? http.Client();
    final ownsClient = client == null;
    try {
      final response = await c
          .post(
            Uri.parse('$baseUrl/api/datasets/$repoId/super-squash/$branch'),
            headers: {
              'Authorization': 'Bearer ${token.trim()}',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'message': message}),
          )
          .timeout(const Duration(seconds: 25));
      return response.statusCode == 200 || response.statusCode == 201;
    } catch (e) {
      debugPrint('HfService.superSquashHistory skipped: $e');
      return false;
    } finally {
      if (ownsClient) c.close();
    }
  }

  /// Delete multiple files from Hugging Face dataset in a single atomic commit.
  static Future<bool> deleteFilesBatch({
    required String repoId,
    required String token,
    required List<String> targetPaths,
    String commitMessage = 'Batch delete files via Bytex Cloud Mobile',
    bool purgeGitHistory = true,
    http.Client? client,
  }) async {
    final cleanPaths = targetPaths
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toSet()
        .toList();
    if (token.isEmpty || repoId.isEmpty || cleanPaths.isEmpty) return false;
    final c = client ?? _sharedClient;
    // Filter out paths already deleted on remote `main` so partial/retried batch deletes are 100% idempotent
    List<String> pathsToDelete = cleanPaths;
    try {
      final infoResp = await c
          .post(
            Uri.parse('$baseUrl/api/datasets/$repoId/paths-info/main'),
            headers: {
              'Authorization': 'Bearer ${token.trim()}',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'paths': cleanPaths}),
          )
          .timeout(const Duration(seconds: 12));
      if (infoResp.statusCode == 200) {
        final decoded = jsonDecode(infoResp.body);
        if (decoded is List) {
          final livePaths = decoded
              .whereType<Map>()
              .map((e) => (e['path'] ?? '').toString())
              .where((p) => p.isNotEmpty)
              .toSet();
          pathsToDelete = cleanPaths.where(livePaths.contains).toList();
          if (pathsToDelete.isEmpty) return true;
        }
      }
    } catch (_) {}

    final lines = <String>[
      jsonEncode({
        'key': 'header',
        'value': {'summary': commitMessage},
      }),
      for (final path in pathsToDelete)
        jsonEncode({
          'key': 'deletedFile',
          'value': {'path': path},
        }),
    ];
    try {
      final response = await c
          .post(
            Uri.parse('$baseUrl/api/datasets/$repoId/commit/main'),
            headers: {
              'Authorization': 'Bearer ${token.trim()}',
              'Content-Type': 'application/x-ndjson',
            },
            body: utf8.encode('${lines.join('\n')}\n'),
          )
          .timeout(const Duration(seconds: 25));
      if (response.statusCode == 200 || response.statusCode == 201) {
        if (purgeGitHistory) {
          if (client != null) {
            await superSquashHistory(
              repoId: repoId,
              token: token,
              client: client,
            ).catchError((_) => false);
          } else {
            // Run Git history squash in the background so delete never blocks the UI for 10-20s.
            unawaited(
              superSquashHistory(
                repoId: repoId,
                token: token,
              ).catchError((_) => false),
            );
          }
        }
        return true;
      }
      throw Exception(
          'Batch delete failed (${response.statusCode}): ${response.body}');
    } finally {}
  }

  /// Delete a file from Hugging Face dataset via Git Commit API (NDJSON format)
  static Future<bool> deleteFile({
    required String repoId,
    required String token,
    required String targetPath,
    String commitMessage = 'Delete file via Bytex Cloud Mobile',
    bool purgeGitHistory = true,
    http.Client? client,
  }) async {
    if (token.isEmpty || repoId.isEmpty) return false;

    final commitUrl = '$baseUrl/api/datasets/$repoId/commit/main';

    final headerOp = jsonEncode({
      'key': 'header',
      'value': {
        'summary': commitMessage,
      },
    });

    final deleteOp = jsonEncode({
      'key': 'deletedFile',
      'value': {
        'path': targetPath,
      },
    });

    final ndjsonBody = '$headerOp\n$deleteOp\n';

    final c = client ?? http.Client();
    final ownsClient = client == null;
    try {
      final response = await c.post(
        Uri.parse(commitUrl),
        headers: {
          'Authorization': 'Bearer ${token.trim()}',
          'Content-Type': 'application/x-ndjson',
        },
        body: utf8.encode(ndjsonBody),
      );

      if (response.statusCode == 200 || response.statusCode == 201) {
        if (purgeGitHistory) {
          await superSquashHistory(
            repoId: repoId,
            token: token,
            client: c,
          );
        }
        return true;
      } else {
        throw Exception(
            'Failed to delete file from Hugging Face (${response.statusCode}): ${response.body}');
      }
    } finally {
      if (ownsClient) c.close();
    }
  }

  /// Read a text/JSON file directly from Hugging Face dataset
  static Future<String?> readTextFile({
    required String repoId,
    required String token,
    required String path,
    bool bypassCache = false,
  }) async {
    try {
      final rawUrl = 'https://huggingface.co/datasets/$repoId/resolve/main/$path';
      final targetUrl = bypassCache
          ? '$rawUrl?t=${DateTime.now().millisecondsSinceEpoch}'
          : await getDirectMediaUrl(rawUrl, token: token);
      final response = await _sharedClient.get(
        Uri.parse(targetUrl),
        headers: {
          'Accept-Encoding': 'gzip',
          if (bypassCache) 'Cache-Control': 'no-cache',
          if (token.isNotEmpty &&
              !targetUrl.contains('amazonaws.com') &&
              !targetUrl.contains('cloudfront.net'))
            'Authorization': 'Bearer ${token.trim()}',
        },
      ).timeout(const Duration(seconds: 12));
      if (response.statusCode == 200) {
        return utf8.decode(response.bodyBytes);
      }
    } catch (_) {}
    return null;
  }

  /// Upload text/JSON content directly to Hugging Face dataset
  static Future<bool> uploadTextContent({
    required String repoId,
    required String token,
    required String targetPath,
    required String content,
    String commitMessage = 'Update file via Bytex Cloud Mobile',
  }) async {
    try {
      final tempDir = await getTemporaryDirectory();
      final tempFile = File(
          '${tempDir.path}/upload_${DateTime.now().millisecondsSinceEpoch}.tmp');
      await tempFile.writeAsString(content);
      final ok = await uploadFile(
        repoId: repoId,
        token: token,
        file: tempFile,
        targetPath: targetPath,
        commitMessage: commitMessage,
      );
      try {
        await tempFile.delete();
      } catch (_) {}
      return ok;
    } catch (e) {
      debugPrint('uploadTextContent error: $e');
      return false;
    }
  }

  /// Upload raw bytes (e.g. `.btxm` all-in-one music package) to Hugging Face dataset.
  /// Works on both native (via temp file streaming) and web (via LFS HTTP PUT).
  static Future<bool> uploadBytes({
    required String repoId,
    required String token,
    required List<int> bytes,
    required String targetPath,
    String commitMessage = 'Upload file via CloudeX',
    void Function(
            double progress, int bytesSent, int totalBytes, String statusText)?
        onProgress,
  }) async {
    if (token.isEmpty) {
      throw Exception('Hugging Face User Access Token is required to upload.');
    }
    if (repoId.isEmpty) throw Exception('Dataset Repository ID is required.');

    if (!kIsWeb) {
      final tempDir = await getTemporaryDirectory();
      final tempFile = File(
          '${tempDir.path}/btxm_upload_${DateTime.now().millisecondsSinceEpoch}.tmp');
      await tempFile.writeAsBytes(bytes, flush: true);
      try {
        return await uploadFile(
          repoId: repoId,
          token: token,
          file: tempFile,
          targetPath: targetPath,
          commitMessage: commitMessage,
          onProgress: onProgress,
        );
      } finally {
        try {
          if (await tempFile.exists()) await tempFile.delete();
        } catch (_) {}
      }
    }

    final fileSize = bytes.length;
    onProgress?.call(0.05, 0, fileSize, 'Preparing package...');
    final sha256Hex = sha256.convert(bytes).toString();

    final lfsBatchUrl = '$baseUrl/datasets/$repoId.git/info/lfs/objects/batch';
    final lfsBatchResponse = await http.post(
      Uri.parse(lfsBatchUrl),
      headers: {
        'Accept': 'application/vnd.git-lfs+json',
        'Content-Type': 'application/vnd.git-lfs+json',
        'Authorization': 'Bearer ${token.trim()}',
      },
      body: jsonEncode({
        'operation': 'upload',
        'transfers': ['basic'],
        'ref': {'name': 'refs/heads/main'},
        'objects': [
          {'oid': sha256Hex, 'size': fileSize}
        ],
        'hash_algo': 'sha256',
      }),
    );

    if (lfsBatchResponse.statusCode != 200) {
      throw Exception(
          'LFS Batch error (${lfsBatchResponse.statusCode}): ${lfsBatchResponse.body}');
    }

    final batchData = jsonDecode(lfsBatchResponse.body) as Map<String, dynamic>;
    final objects = batchData['objects'] as List<dynamic>? ?? [];
    if (objects.isNotEmpty) {
      final firstObj = objects.first as Map<String, dynamic>;
      final actions = firstObj['actions'] as Map<String, dynamic>?;
      if (actions != null && actions['upload'] != null) {
        final uploadAction = actions['upload'] as Map<String, dynamic>;
        final uploadHref = uploadAction['href'] as String;
        final rawHeaders =
            uploadAction['header'] as Map<String, dynamic>? ?? {};
        final headers = <String, String>{};
        rawHeaders.forEach((k, v) => headers[k] = v.toString());

        onProgress?.call(0.4, 0, fileSize, 'Uploading package...');
        final putRes = await http.put(
          Uri.parse(uploadHref),
          headers: headers,
          body: bytes,
        );
        if (putRes.statusCode != 200 &&
            putRes.statusCode != 201 &&
            putRes.statusCode != 204) {
          throw Exception(
              'Failed to upload package (${putRes.statusCode}): ${putRes.body}');
        }
      }
    }

    return _commitSingleLfsPointer(
      repoId: repoId,
      token: token,
      targetPath: targetPath,
      sha256Hex: sha256Hex,
      fileSize: fileSize,
      commitMessage: commitMessage,
      onProgress: onProgress,
    );
  }
}
