import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/quiz_learning_model.dart';
import 'btx_package_service.dart';
import 'hf_service.dart';
import 'learn_service.dart';

/// Privacy / visibility mode for a user's isolated eLearning BTX course
/// inside the central Cloudflare-hosted CloudeX eLearning dataset.
enum CourseVisibility {
  /// Only the creator can see and open this course.
  privateOnly,
  /// Hidden from global catalog; others can join only via Join Code or QR/Link.
  codeOrLink,
  /// Listed in the Global Subjects catalog so any student can join.
  publicGlobal,
}

class CourseJoinInvite {
  final String code; // e.g. CDX-7K4M-9P2Q
  final String courseId;
  final String courseTitle;
  final String courseCode;
  final String institution; // Optional university / class label
  final String shareRepoId;
  final String sharePath;
  final DateTime createdAt;
  final bool cloudPublished;

  const CourseJoinInvite({
    required this.code,
    required this.courseId,
    required this.courseTitle,
    required this.courseCode,
    this.institution = '',
    required this.shareRepoId,
    required this.sharePath,
    required this.createdAt,
    this.cloudPublished = false,
  });

  /// Compact deep-link / QR payload that any student can scan or paste.
  String get inviteLink {
    final params = <String, String>{
      'code': code,
      if (shareRepoId.isNotEmpty) 'repo': shareRepoId,
      if (sharePath.isNotEmpty) 'path': sharePath,
    };
    return Uri(
      scheme: 'cloudex',
      host: 'join-course',
      queryParameters: params,
    ).toString();
  }

  /// Standard scannable QR image URL encoding [inviteLink].
  String get qrImageUrl =>
      'https://api.qrserver.com/v1/create-qr-code/?size=360x360&margin=12&data=${Uri.encodeComponent(inviteLink)}';

  Map<String, dynamic> toJson() => {
        'code': code,
        'courseId': courseId,
        'courseTitle': courseTitle,
        'courseCode': courseCode,
        'institution': institution,
        'shareRepoId': shareRepoId,
        'sharePath': sharePath,
        'createdAt': createdAt.toIso8601String(),
        'cloudPublished': cloudPublished,
      };

  factory CourseJoinInvite.fromJson(Map<String, dynamic> j) => CourseJoinInvite(
        code: (j['code'] ?? '').toString(),
        courseId: (j['courseId'] ?? '').toString(),
        courseTitle: (j['courseTitle'] ?? '').toString(),
        courseCode: (j['courseCode'] ?? '').toString(),
        institution: (j['institution'] ?? '').toString(),
        shareRepoId: (j['shareRepoId'] ?? '').toString(),
        sharePath: (j['sharePath'] ?? '').toString(),
        createdAt: DateTime.tryParse((j['createdAt'] ?? '').toString()) ??
            DateTime.now(),
        cloudPublished: j['cloudPublished'] == true,
      );
}

class CourseJoinResult {
  final bool ok;
  final LearningTopic? course;
  final String message;

  const CourseJoinResult({
    required this.ok,
    this.course,
    required this.message,
  });
}

/// Private-by-default Course Join Code & QR Service for multi-university CloudeX Learn.
///
/// Courses are NEVER exposed globally — students only access a course when its
/// creator shares an unlisted Join Code (`CDX-XXXX-XXXX`) or QR code.
class CourseJoinService {
  CourseJoinService._();
  static final CourseJoinService instance = CourseJoinService._();

  static const String _invitesPrefKey = 'cdx_course_join_invites_v1';
  static const String _publicShareRepoPrefKey = 'cdx_elearn_share_repo_v1';
  static const String _visibilityPrefKey = 'cdx_course_visibility_v1';
  static const String _codeChars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

  /// Returns the isolated per-user path inside the central Cloudflare-hosted HF dataset
  /// (same shared HF hub architecture as CloudeX Chat, with strict per-user isolation).
  static String userCoursePartitionPath({
    required String ownerUid,
    required String courseId,
  }) {
    final safeUid = ownerUid
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9_-]+'), '_');
    final safeCourse = courseId
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9_-]+'), '_');
    return 'elearning/users/${safeUid.isEmpty ? 'anon' : safeUid}/courses/$safeCourse.btx';
  }

  static Future<Map<String, CourseVisibility>> loadAllVisibilities() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_visibilityPrefKey);
      if (raw == null || raw.isEmpty) return {};
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final out = <String, CourseVisibility>{};
      for (final e in decoded.entries) {
        out[e.key] = CourseVisibility.values.firstWhere(
          (v) => v.name == e.value.toString(),
          orElse: () => CourseVisibility.privateOnly,
        );
      }
      return out;
    } catch (_) {
      return {};
    }
  }

  static Future<void> setCourseVisibility(
    String courseId,
    CourseVisibility visibility,
  ) async {
    final map = await loadAllVisibilities();
    map[courseId] = visibility;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _visibilityPrefKey,
      jsonEncode(map.map((k, v) => MapEntry(k, v.name))),
    );
  }

  static String generateJoinCode() {
    final rng = Random.secure();
    String chunk(int len) => List.generate(
          len,
          (_) => _codeChars[rng.nextInt(_codeChars.length)],
        ).join();
    return 'CDX-${chunk(4)}-${chunk(4)}';
  }

  /// Parses either a raw Join Code (`CDX-7K4M-9P2Q`), a `cloudex://join-course?...`
  /// QR/deep link, or a direct Hugging Face course share URL.
  static ({String code, String repo, String path}) parseInviteInput(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return (code: '', repo: '', path: '');

    if (trimmed.startsWith('cloudex://') ||
        trimmed.startsWith('http://') ||
        trimmed.startsWith('https://')) {
      final uri = Uri.tryParse(trimmed);
      if (uri != null) {
        final code = (uri.queryParameters['code'] ?? '').trim().toUpperCase();
        final repo = (uri.queryParameters['repo'] ?? '').trim();
        final path = (uri.queryParameters['path'] ?? '').trim();
        if (code.isNotEmpty || (repo.isNotEmpty && path.isNotEmpty)) {
          return (code: code, repo: repo, path: path);
        }
      }
    }

    // Extract CDX-XXXX-XXXX from any pasted WhatsApp/Telegram invite message
    final match =
        RegExp(r'CDX-[A-Z0-9]{4}-[A-Z0-9]{4}', caseSensitive: false)
            .firstMatch(trimmed);
    final linkMatch = RegExp(r'cloudex://join-course\?[^\s]+',
            caseSensitive: false)
        .firstMatch(trimmed);
    if (linkMatch != null) {
      return parseInviteInput(linkMatch.group(0)!);
    }
    if (match != null) {
      return (code: match.group(0)!.toUpperCase(), repo: '', path: '');
    }
    return (code: trimmed.toUpperCase(), repo: '', path: '');
  }

  Future<Map<String, CourseJoinInvite>> _loadSavedInvites() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_invitesPrefKey);
      if (raw == null || raw.isEmpty) return {};
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final out = <String, CourseJoinInvite>{};
        decoded.forEach((k, v) {
          if (v is Map) {
            out[k.toString()] =
                CourseJoinInvite.fromJson(Map<String, dynamic>.from(v));
          }
        });
        return out;
      }
    } catch (_) {}
    return {};
  }

  Future<void> _saveInvites(Map<String, CourseJoinInvite> invites) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final map = invites.map((k, v) => MapEntry(k, v.toJson()));
      await prefs.setString(_invitesPrefKey, jsonEncode(map));
    } catch (_) {}
  }

  Future<CourseJoinInvite?> getInviteForCourse(String courseId) async {
    final all = await _loadSavedInvites();
    return all[courseId];
  }

  /// Ensures an unlisted (opaque-named, public-read) Hugging Face dataset exists
  /// for this creator's shared invite codes so students from other universities
  /// can join with ONLY the exact code/QR without needing the creator's token.
  Future<String> _ensureUnlistedShareRepo(String token) async {
    final prefs = await SharedPreferences.getInstance();
    final saved = (prefs.getString(_publicShareRepoPrefKey) ?? '').trim();
    if (saved.isNotEmpty) return saved;
    if (token.trim().isEmpty) return '';
    try {
      final opaque = HfService.generateOpaqueDatasetName();
      final created = await HfService.createDataset(
        token: token.trim(),
        name: opaque,
        isPrivate: false, // Opaque unlisted repo — only reachable via exact share code
      );
      if (created.isNotEmpty) {
        await prefs.setString(_publicShareRepoPrefKey, created);
        return created;
      }
    } catch (_) {}
    return await BtxPackageService.getPersonalElearningDatasetId();
  }

  /// Creates (or regenerates) a private Join Code & QR for [course].
  Future<CourseJoinInvite> createOrRegenerateInvite({
    required LearningTopic course,
    required String hfToken,
    String institution = '',
    bool regenerate = false,
  }) async {
    final existingMap = await _loadSavedInvites();
    final existing = existingMap[course.id];
    if (!regenerate && existing != null && existing.cloudPublished) {
      return existing;
    }

    // Revoke previous code on cloud if regenerating
    if (regenerate && existing != null && existing.shareRepoId.isNotEmpty && hfToken.isNotEmpty) {
      try {
        await HfService.deleteFilesBatch(
          repoId: existing.shareRepoId,
          token: hfToken,
          targetPaths: [existing.sharePath],
          commitMessage: 'Revoke old course invite ${existing.code}',
          purgeGitHistory: false,
        );
      } catch (_) {}
    }

    final code = generateJoinCode();
    final sharePath = 'invites/$code.json';
    String shareRepoId = '';
    bool published = false;

    if (hfToken.trim().isNotEmpty) {
      shareRepoId = await _ensureUnlistedShareRepo(hfToken);
      if (shareRepoId.isNotEmpty) {
        final payload = jsonEncode({
          'schema': 'cloudex-course-invite-v1',
          'code': code,
          'institution': institution.trim(),
          'publishedAt': DateTime.now().toIso8601String(),
          'course': course.toJson(),
        });
        published = await HfService.uploadTextContent(
          repoId: shareRepoId,
          token: hfToken,
          targetPath: sharePath,
          content: payload,
          commitMessage: 'Publish unlisted course invite $code',
        );
      }
    }

    final invite = CourseJoinInvite(
      code: code,
      courseId: course.id,
      courseTitle: course.title,
      courseCode: course.courseCode,
      institution: institution.trim(),
      shareRepoId: shareRepoId,
      sharePath: sharePath,
      createdAt: DateTime.now(),
      cloudPublished: published,
    );
    existingMap[course.id] = invite;
    await _saveInvites(existingMap);
    return invite;
  }

  /// Revokes an active invite code so no new students can join using it.
  Future<void> revokeInvite({
    required String courseId,
    required String hfToken,
  }) async {
    final map = await _loadSavedInvites();
    final existing = map.remove(courseId);
    await _saveInvites(map);
    if (existing != null &&
        existing.shareRepoId.isNotEmpty &&
        existing.sharePath.isNotEmpty &&
        hfToken.trim().isNotEmpty) {
      try {
        await HfService.deleteFilesBatch(
          repoId: existing.shareRepoId,
          token: hfToken,
          targetPaths: [existing.sharePath],
          commitMessage: 'Revoke course invite ${existing.code}',
          purgeGitHistory: false,
        );
      } catch (_) {}
    }
  }

  /// Joins a private course using a Join Code, QR payload, or invite link.
  Future<CourseJoinResult> joinCourseByInput({
    required String rawInput,
    String hfToken = '',
    http.Client? client,
  }) async {
    final parsed = parseInviteInput(rawInput);
    if (parsed.code.isEmpty && parsed.repo.isEmpty) {
      return const CourseJoinResult(
        ok: false,
        message: 'Please enter a valid Course Join Code or Invite Link.',
      );
    }

    // 1. Check if code matches a local invite on this device (quick preview/test)
    if (parsed.repo.isEmpty && parsed.code.isNotEmpty) {
      final localInvites = await _loadSavedInvites();
      for (final inv in localInvites.values) {
        if (inv.code.toUpperCase() == parsed.code.toUpperCase() &&
            inv.shareRepoId.isNotEmpty) {
          return _fetchAndInstallInvite(
            repoId: inv.shareRepoId,
            path: inv.sharePath,
            hfToken: hfToken,
            client: client,
          );
        }
      }
      // Also try user's own personal eLearning dataset if code-only was entered
      final myDataset = await BtxPackageService.getPersonalElearningDatasetId();
      if (myDataset.isNotEmpty) {
        final selfRes = await _fetchAndInstallInvite(
          repoId: myDataset,
          path: 'invites/${parsed.code}.json',
          hfToken: hfToken,
          client: client,
        );
        if (selfRes.ok) return selfRes;
      }
      return const CourseJoinResult(
        ok: false,
        message:
            'Paste the full invite link (cloudex://join-course?...) or scan the creator\'s QR code to join a private university course.',
      );
    }

    final targetPath = parsed.path.isNotEmpty
        ? parsed.path
        : 'invites/${parsed.code}.json';
    return _fetchAndInstallInvite(
      repoId: parsed.repo,
      path: targetPath,
      hfToken: hfToken,
      client: client,
    );
  }

  Future<CourseJoinResult> _fetchAndInstallInvite({
    required String repoId,
    required String path,
    String hfToken = '',
    http.Client? client,
  }) async {
    final c = client ?? http.Client();
    final owns = client == null;
    try {
      final encodedPath = path.split('/').map(Uri.encodeComponent).join('/');
      final url =
          'https://huggingface.co/datasets/$repoId/resolve/main/$encodedPath';
      final headers = <String, String>{
        'Accept': 'application/json',
        if (hfToken.trim().isNotEmpty) 'Authorization': 'Bearer ${hfToken.trim()}',
      };
      final res = await c
          .get(Uri.parse(url), headers: headers)
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) {
        return CourseJoinResult(
          ok: false,
          message: res.statusCode == 404
              ? 'This join code is invalid or has been revoked by the creator.'
              : 'Could not download course (HTTP ${res.statusCode}).',
        );
      }

      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is! Map || decoded['course'] is! Map) {
        return const CourseJoinResult(
          ok: false,
          message: 'Invalid course invite format.',
        );
      }
      final courseMap = Map<String, dynamic>.from(decoded['course'] as Map);
      final course = LearningTopic.fromJson(courseMap);
      await BtxPackageService.saveInstalledCourse(course);
      await LearnService.instance.upsertCourse(course);

      final inst = (decoded['institution'] ?? '').toString().trim();
      return CourseJoinResult(
        ok: true,
        course: course,
        message: inst.isNotEmpty
            ? 'Joined "${course.title}" ($inst)!'
            : 'Joined "${course.title}"!',
      );
    } catch (e) {
      debugPrint('CourseJoinService join error: $e');
      return const CourseJoinResult(
        ok: false,
        message: 'Network error while joining course. Please try again.',
      );
    } finally {
      if (owns) c.close();
    }
  }
}
