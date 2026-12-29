import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/cloud_file.dart';
import 'hf_service.dart';

/// Remembers the ORIGINAL date of every file by content identity (LFS sha256 or
/// git oid) so moving, restoring, or renaming a file (which rewrites its path
/// and makes Hugging Face report a brand-new commit date) never makes an old
/// file jump to "Today".
///
/// Stored locally and mirrored to the hidden `.cloudex_dates.json` in the
/// user's dataset so it survives reinstalls and multiple devices.
class FileDateLedger {
  FileDateLedger._();
  static final FileDateLedger instance = FileDateLedger._();

  static const String _prefsKey = 'cdx_file_date_ledger_v1';
  static const String cloudPath = '.cloudex_dates.json';

  final Map<String, int> _secondsByKey = {};
  bool _loaded = false;
  bool _dirty = false;
  bool _cloudMerged = false;
  Timer? _uploadTimer;

  static String? keyFor(CloudFile f) {
    final raw = (f.sha256 != null && f.sha256!.isNotEmpty)
        ? f.sha256!
        : (f.gitOid ?? '');
    if (raw.length < 12) return null;
    return raw.substring(0, 20).toLowerCase();
  }

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          decoded.forEach((k, v) {
            if (v is num) _secondsByKey[k.toString()] = v.toInt();
          });
        }
      }
    } catch (_) {}
  }

  /// Parses a capture date embedded in camera / messenger style file names
  /// (IMG_20240512_101530.jpg, VID-20240512-WA0001.mp4, 2024-05-12 10.15.30.png).
  static DateTime? dateFromFilename(String name) {
    final compact = RegExp(r'(?<!\d)(20\d{2}|19\d{2})(0[1-9]|1[0-2])(0[1-9]|[12]\d|3[01])(?!\d)')
        .firstMatch(name);
    final dashed = RegExp(r'(?<!\d)(20\d{2}|19\d{2})[-._](0[1-9]|1[0-2])[-._](0[1-9]|[12]\d|3[01])(?!\d)')
        .firstMatch(name);
    final m = compact ?? dashed;
    if (m == null) return null;
    final y = int.parse(m.group(1)!);
    final mo = int.parse(m.group(2)!);
    final d = int.parse(m.group(3)!);
    final dt = DateTime(y, mo, d, 12);
    if (dt.isAfter(DateTime.now().add(const Duration(days: 1)))) return null;
    return dt;
  }

  /// Rewrites createdAt/modifiedAt of [files] in place to their original dates
  /// and records any first-seen identities. Returns true if the ledger grew.
  bool applyTo(List<CloudFile> files) {
    var changed = false;
    for (var i = 0; i < files.length; i++) {
      final f = files[i];
      final key = keyFor(f);
      if (key == null) continue;
      if (!f.hasVerifiedDate && !_secondsByKey.containsKey(key)) continue;

      final current = (f.modifiedAt.isAfter(f.createdAt)
              ? f.modifiedAt
              : f.createdAt)
          .millisecondsSinceEpoch ~/
          1000;
      var best = _secondsByKey[key];

      if (best == null) {
        best = current;
        final fromName = dateFromFilename(f.filename);
        if (fromName != null) {
          final nameSec = fromName.millisecondsSinceEpoch ~/ 1000;
          if (current - nameSec > 86400) best = nameSec;
        }
        _secondsByKey[key] = best;
        changed = true;
      } else if (current > 0 && current < best) {
        best = current;
        _secondsByKey[key] = best;
        changed = true;
      }

      if (best != current) {
        final dt = DateTime.fromMillisecondsSinceEpoch(best * 1000);
        files[i] = f.copyWith(createdAt: dt, modifiedAt: dt);
      }
    }
    if (changed) {
      _dirty = true;
      unawaited(_persistLocal());
    }
    return changed;
  }

  Future<void> _persistLocal() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, jsonEncode(_secondsByKey));
    } catch (_) {}
  }

  /// Merges the cloud mirror once per session (earliest date wins).
  Future<void> mergeFromCloud({
    required String repoId,
    required String token,
  }) async {
    if (_cloudMerged || repoId.isEmpty || token.isEmpty) return;
    _cloudMerged = true;
    try {
      final res = await http
          .get(
            Uri.parse(
                '${HfService.baseUrl}/datasets/$repoId/resolve/main/$cloudPath'),
            headers: {'Authorization': 'Bearer ${token.trim()}'},
          )
          .timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) return;
      final decoded = jsonDecode(res.body);
      if (decoded is! Map) return;
      var grew = false;
      decoded.forEach((k, v) {
        if (v is! num) return;
        final key = k.toString();
        final sec = v.toInt();
        final existing = _secondsByKey[key];
        if (existing == null || sec < existing) {
          _secondsByKey[key] = sec;
          grew = true;
        }
      });
      if (grew) await _persistLocal();
    } catch (e) {
      debugPrint('[FileDateLedger] cloud merge skipped: $e');
    }
  }

  /// Debounced mirror upload so a burst of refreshes commits only once.
  void scheduleCloudUpload({required String repoId, required String token}) {
    if (!_dirty || repoId.isEmpty || token.isEmpty) return;
    _uploadTimer?.cancel();
    _uploadTimer = Timer(const Duration(seconds: 25), () async {
      if (!_dirty) return;
      final ok = await HfService.uploadTextContent(
        repoId: repoId,
        token: token,
        targetPath: cloudPath,
        content: jsonEncode(_secondsByKey),
        commitMessage: 'Sync file dates',
      );
      if (ok) _dirty = false;
    });
  }
}
