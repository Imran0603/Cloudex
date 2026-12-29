import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'account_service.dart';
import 'backend_gateway_service.dart';
import 'friends_sharing_service.dart';
import 'learn_service.dart';
import 'messenger_service.dart';

class StudyGroupMember {
  final String userId;
  final String displayName;
  final String role; // owner | member
  final int xp;
  final int focusMinutes;
  final int quizzesCompleted;
  final DateTime joinedAt;

  const StudyGroupMember({
    required this.userId,
    required this.displayName,
    this.role = 'member',
    this.xp = 0,
    this.focusMinutes = 0,
    this.quizzesCompleted = 0,
    required this.joinedAt,
  });

  StudyGroupMember copyWith({
    String? displayName,
    String? role,
    int? xp,
    int? focusMinutes,
    int? quizzesCompleted,
  }) =>
      StudyGroupMember(
        userId: userId,
        displayName: displayName ?? this.displayName,
        role: role ?? this.role,
        xp: xp ?? this.xp,
        focusMinutes: focusMinutes ?? this.focusMinutes,
        quizzesCompleted: quizzesCompleted ?? this.quizzesCompleted,
        joinedAt: joinedAt,
      );

  Map<String, dynamic> toJson() => {
        'userId': userId,
        'displayName': displayName,
        'role': role,
        'xp': xp,
        'focusMinutes': focusMinutes,
        'quizzesCompleted': quizzesCompleted,
        'joinedAt': joinedAt.toIso8601String(),
      };

  factory StudyGroupMember.fromJson(Map<String, dynamic> json) =>
      StudyGroupMember(
        userId: json['userId']?.toString() ?? '',
        displayName: json['displayName']?.toString() ?? 'Student',
        role: json['role']?.toString() ?? 'member',
        xp: (json['xp'] as num?)?.toInt() ?? 0,
        focusMinutes: (json['focusMinutes'] as num?)?.toInt() ?? 0,
        quizzesCompleted: (json['quizzesCompleted'] as num?)?.toInt() ?? 0,
        joinedAt: DateTime.tryParse(json['joinedAt']?.toString() ?? '') ??
            DateTime.now(),
      );
}

class StudyGroupReply {
  final String id;
  final String authorId;
  final String authorName;
  final String content;
  final bool isAcceptedAnswer;
  final DateTime createdAt;

  const StudyGroupReply({
    required this.id,
    required this.authorId,
    required this.authorName,
    required this.content,
    this.isAcceptedAnswer = false,
    required this.createdAt,
  });

  StudyGroupReply copyWith({bool? isAcceptedAnswer}) => StudyGroupReply(
        id: id,
        authorId: authorId,
        authorName: authorName,
        content: content,
        isAcceptedAnswer: isAcceptedAnswer ?? this.isAcceptedAnswer,
        createdAt: createdAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'authorId': authorId,
        'authorName': authorName,
        'content': content,
        'isAcceptedAnswer': isAcceptedAnswer,
        'createdAt': createdAt.toIso8601String(),
      };

  factory StudyGroupReply.fromJson(Map<String, dynamic> json) =>
      StudyGroupReply(
        id: json['id']?.toString() ?? '',
        authorId: json['authorId']?.toString() ?? '',
        authorName: json['authorName']?.toString() ?? 'Student',
        content: json['content']?.toString() ?? '',
        isAcceptedAnswer: json['isAcceptedAnswer'] == true,
        createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? '') ??
            DateTime.now(),
      );
}

class StudyGroupPost {
  final String id;
  final String authorId;
  final String authorName;
  final String kind; // note | question | quiz | session | resource
  final String chapterRef;
  final String content;
  final String courseId;
  final String courseTitle;
  final String cloudGrantId;
  final String resourceTitle;
  final bool pinned;
  final bool resolved;
  final DateTime createdAt;
  final List<StudyGroupReply> replies;

  const StudyGroupPost({
    required this.id,
    required this.authorId,
    required this.authorName,
    required this.kind,
    this.chapterRef = '',
    required this.content,
    this.courseId = '',
    this.courseTitle = '',
    this.cloudGrantId = '',
    this.resourceTitle = '',
    this.pinned = false,
    this.resolved = false,
    required this.createdAt,
    this.replies = const [],
  });

  StudyGroupPost copyWith({
    bool? pinned,
    bool? resolved,
    List<StudyGroupReply>? replies,
  }) =>
      StudyGroupPost(
        id: id,
        authorId: authorId,
        authorName: authorName,
        kind: kind,
        chapterRef: chapterRef,
        content: content,
        courseId: courseId,
        courseTitle: courseTitle,
        cloudGrantId: cloudGrantId,
        resourceTitle: resourceTitle,
        pinned: pinned ?? this.pinned,
        resolved: resolved ?? this.resolved,
        createdAt: createdAt,
        replies: replies ?? this.replies,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'authorId': authorId,
        'authorName': authorName,
        'kind': kind,
        'chapterRef': chapterRef,
        'content': content,
        'courseId': courseId,
        'courseTitle': courseTitle,
        'cloudGrantId': cloudGrantId,
        'resourceTitle': resourceTitle,
        'pinned': pinned,
        'resolved': resolved,
        'createdAt': createdAt.toIso8601String(),
        'replies': replies.map((r) => r.toJson()).toList(),
      };

  factory StudyGroupPost.fromJson(Map<String, dynamic> json) => StudyGroupPost(
        id: json['id']?.toString() ?? '',
        authorId: json['authorId']?.toString() ?? '',
        authorName: json['authorName']?.toString() ?? 'Student',
        kind: json['kind']?.toString() ?? 'note',
        chapterRef: json['chapterRef']?.toString() ?? '',
        content: json['content']?.toString() ?? '',
        courseId: json['courseId']?.toString() ?? '',
        courseTitle: json['courseTitle']?.toString() ?? '',
        cloudGrantId: json['cloudGrantId']?.toString() ?? '',
        resourceTitle: json['resourceTitle']?.toString() ?? '',
        pinned: json['pinned'] == true,
        resolved: json['resolved'] == true,
        createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? '') ??
            DateTime.now(),
        replies: (json['replies'] as List<dynamic>?)
                ?.whereType<Map>()
                .map((e) => StudyGroupReply.fromJson(Map<String, dynamic>.from(e)))
                .toList() ??
            const [],
      );
}

/// Complete Study Group Workspace model scoped strictly to CloudeX eLearning.
class LearnStudyGroup {
  final String id;
  final String name;
  final String joinCode;
  final String subjectCode;
  final String subjectTitle;
  final String description;
  final String studyGoal;
  final String creatorId;
  final List<String> memberNames;
  final List<StudyGroupMember> members;
  final List<StudyGroupPost> posts;
  final List<String> sharedCourseIds;
  final int totalFocusMinutes;
  final DateTime createdAt;

  const LearnStudyGroup({
    required this.id,
    required this.name,
    required this.joinCode,
    required this.subjectCode,
    required this.subjectTitle,
    this.description = '',
    this.studyGoal = '',
    this.creatorId = '',
    required this.memberNames,
    this.members = const [],
    this.posts = const [],
    this.sharedCourseIds = const [],
    this.totalFocusMinutes = 0,
    required this.createdAt,
  });

  List<StudyGroupMember> get effectiveMembers {
    if (members.isNotEmpty) return members;
    return memberNames
        .map(
          (n) => StudyGroupMember(
            userId: n,
            displayName: n,
            role: 'member',
            joinedAt: createdAt,
          ),
        )
        .toList();
  }

  LearnStudyGroup copyWith({
    String? name,
    String? description,
    String? studyGoal,
    List<String>? memberNames,
    List<StudyGroupMember>? members,
    List<StudyGroupPost>? posts,
    List<String>? sharedCourseIds,
    int? totalFocusMinutes,
  }) {
    final nextMembers = members ?? this.members;
    final nextNames = memberNames ??
        (nextMembers.isNotEmpty
            ? nextMembers.map((m) => m.displayName).toList()
            : this.memberNames);
    return LearnStudyGroup(
      id: id,
      name: name ?? this.name,
      joinCode: joinCode,
      subjectCode: subjectCode,
      subjectTitle: subjectTitle,
      description: description ?? this.description,
      studyGoal: studyGoal ?? this.studyGoal,
      creatorId: creatorId,
      memberNames: nextNames,
      members: nextMembers,
      posts: posts ?? this.posts,
      sharedCourseIds: sharedCourseIds ?? this.sharedCourseIds,
      totalFocusMinutes: totalFocusMinutes ?? this.totalFocusMinutes,
      createdAt: createdAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'joinCode': joinCode,
        'subjectCode': subjectCode,
        'subjectTitle': subjectTitle,
        'description': description,
        'studyGoal': studyGoal,
        'creatorId': creatorId,
        'memberNames': effectiveMembers.map((m) => m.displayName).toList(),
        'members': effectiveMembers.map((m) => m.toJson()).toList(),
        'posts': posts.map((p) => p.toJson()).toList(),
        'sharedCourseIds': sharedCourseIds,
        'totalFocusMinutes': totalFocusMinutes,
        'createdAt': createdAt.toIso8601String(),
      };

  factory LearnStudyGroup.fromJson(Map<String, dynamic> json) {
    final createdAt =
        DateTime.tryParse(json['createdAt']?.toString() ?? '') ??
            DateTime.now();
    final rawMembers = json['members'];
    final parsedMembers = rawMembers is List
        ? rawMembers
            .whereType<Map>()
            .map((e) => StudyGroupMember.fromJson(Map<String, dynamic>.from(e)))
            .toList()
        : <StudyGroupMember>[];

    final rawNames = json['memberNames'];
    final parsedNames = rawNames is List
        ? rawNames.map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
        : parsedMembers.map((m) => m.displayName).toList();

    final membersFinal = parsedMembers.isNotEmpty
        ? parsedMembers
        : parsedNames
            .map(
              (n) => StudyGroupMember(
                userId: n,
                displayName: n,
                role: 'owner',
                joinedAt: createdAt,
              ),
            )
            .toList();

    final rawPosts = json['posts'];
    final parsedPosts = rawPosts is List
        ? rawPosts
            .whereType<Map>()
            .map((e) => StudyGroupPost.fromJson(Map<String, dynamic>.from(e)))
            .toList()
        : <StudyGroupPost>[];

    final rawCourseIds = json['sharedCourseIds'];
    final parsedCourseIds = rawCourseIds is List
        ? rawCourseIds
            .map((e) => e.toString())
            .where((e) => e.isNotEmpty)
            .toList()
        : <String>[];

    return LearnStudyGroup(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Study Group',
      joinCode: json['joinCode']?.toString() ?? 'CLX000',
      subjectCode: json['subjectCode']?.toString() ?? 'ALL',
      subjectTitle: json['subjectTitle']?.toString() ?? 'General Study',
      description: json['description']?.toString() ?? '',
      studyGoal: json['studyGoal']?.toString() ?? '',
      creatorId: json['creatorId']?.toString() ?? '',
      memberNames: membersFinal.map((m) => m.displayName).toList(),
      members: membersFinal,
      posts: parsedPosts,
      sharedCourseIds: parsedCourseIds,
      totalFocusMinutes: (json['totalFocusMinutes'] as num?)?.toInt() ?? 0,
      createdAt: createdAt,
    );
  }
}

/// Real leaderboard entry computed from local account + connected friends.
class LearnLeaderboardEntry {
  final String id;
  final String displayName;
  final String handle;
  final int xp;
  final int streakDays;
  final int level;
  final bool isCurrentUser;
  final bool isSyncedScore;

  const LearnLeaderboardEntry({
    required this.id,
    required this.displayName,
    required this.handle,
    required this.xp,
    required this.streakDays,
    required this.level,
    required this.isCurrentUser,
    this.isSyncedScore = true,
  });
}

/// Persisted social & Study Group workspace service strictly for CloudeX eLearning.
class LearnSocialService extends ChangeNotifier {
  static final LearnSocialService instance = LearnSocialService._internal();
  factory LearnSocialService() => instance;
  LearnSocialService._internal();

  static const String _groupsKey = 'learn_study_groups_v1';
  static const String _extraFollowingKey = 'learn_extra_following_v1';

  final List<LearnStudyGroup> _groups = [];
  final Set<String> _extraFollowingIds = {};
  bool _initialized = false;
  bool _isSyncing = false;
  String? _lastError;

  List<LearnStudyGroup> get groups => List.unmodifiable(_groups);
  bool get isSyncing => _isSyncing;
  String? get lastError => _lastError;

  LearnStudyGroup? groupById(String id) {
    for (final g in _groups) {
      if (g.id == id) return g;
    }
    return null;
  }

  List<FriendContact> get following {
    final fs = FriendsSharingService.instance;
    final map = <String, FriendContact>{};
    for (final f in fs.acceptedFriends) {
      map[f.cloudexId] = f;
    }
    for (final f in fs.outgoingRequests) {
      map[f.cloudexId] = f;
    }
    return map.values.toList();
  }

  List<FriendContact> get followers {
    final fs = FriendsSharingService.instance;
    final map = <String, FriendContact>{};
    for (final f in fs.acceptedFriends) {
      map[f.cloudexId] = f;
    }
    for (final f in fs.incomingRequests) {
      map[f.cloudexId] = f;
    }
    return map.values.toList();
  }

  int get followingCount => following.length;
  int get followersCount => followers.length;

  Future<void> ensureInitialized() async {
    await FriendsSharingService.instance.ensureInitialized();
    if (_initialized) return;
    final prefs = await SharedPreferences.getInstance();

    final rawGroups = prefs.getString(_groupsKey);
    if (rawGroups != null && rawGroups.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawGroups) as List<dynamic>;
        _groups
          ..clear()
          ..addAll(
            decoded.map(
              (e) => LearnStudyGroup.fromJson(e as Map<String, dynamic>),
            ),
          );
      } catch (_) {}
    }

    final rawFollowing = prefs.getStringList(_extraFollowingKey);
    if (rawFollowing != null) {
      _extraFollowingIds
        ..clear()
        ..addAll(rawFollowing);
    }

    _initialized = true;
    notifyListeners();
  }

  Future<void> _persistGroups() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _groupsKey,
      jsonEncode(_groups.map((g) => g.toJson()).toList()),
    );
  }

  String _currentUserId() {
    final cid = AccountService.instance.account.cloudexId.trim();
    return cid.isEmpty ? 'local_student' : cid;
  }

  String _currentDisplayName() {
    final name = AccountService.instance.account.displayName.trim();
    return name.isEmpty ? 'Student' : name;
  }

  Future<Map<String, dynamic>?> _learnPost(
    String path,
    Map<String, dynamic> payload,
  ) async {
    try {
      final gw = BackendGatewayService.instance;
      await gw.ensureInitialized();
      if (!gw.isCloudflareConfigured) return null;
      final base = gw.cloudflareWorkerUrl.replaceAll(RegExp(r'/+$'), '');
      final headers = <String, String>{
        'Content-Type': 'application/json',
        if (gw.firebaseIdToken?.isNotEmpty == true)
          'Authorization': 'Bearer ${gw.firebaseIdToken}',
        if (AccountService.instance.account.cloudexId.isNotEmpty)
          'X-CloudeX-Id': AccountService.instance.account.cloudexId,
      };
      final res = await http
          .post(Uri.parse('$base$path'),
              headers: headers, body: jsonEncode(payload))
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) return decoded;
      }
    } catch (_) {}
    return null;
  }

  void _upsertLocalGroup(LearnStudyGroup group) {
    final idx = _groups.indexWhere((g) => g.id == group.id);
    if (idx >= 0) {
      _groups[idx] = group;
    } else {
      _groups.insert(0, group);
    }
  }

  Future<void> syncGroupsFromServer({bool quiet = false}) async {
    await ensureInitialized();
    final cid = AccountService.instance.account.cloudexId.trim();
    if (cid.isEmpty) return;

    if (!quiet) {
      _isSyncing = true;
      _lastError = null;
      notifyListeners();
    }

    try {
      final gw = BackendGatewayService.instance;
      await gw.ensureInitialized();
      if (!gw.isCloudflareConfigured) {
        _isSyncing = false;
        if (!quiet) notifyListeners();
        return;
      }
      final base = gw.cloudflareWorkerUrl.replaceAll(RegExp(r'/+$'), '');
      final uri = Uri.parse('$base/api/learn/study-groups')
          .replace(queryParameters: {'userId': cid});
      final headers = <String, String>{
        if (gw.firebaseIdToken?.isNotEmpty == true)
          'Authorization': 'Bearer ${gw.firebaseIdToken}',
        'X-CloudeX-Id': cid,
      };
      final res = await http
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final rawList = data['groups'] as List<dynamic>? ?? const [];
        for (final item in rawList) {
          if (item is Map) {
            _upsertLocalGroup(
                LearnStudyGroup.fromJson(Map<String, dynamic>.from(item)));
          }
        }
        await _persistGroups();
      } else if (!quiet) {
        _lastError = 'Unable to sync study groups (${res.statusCode}).';
      }
    } catch (_) {
      if (!quiet) {
        _lastError = 'Offline mode: showing cached study groups.';
      }
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }

  String _generateJoinCode() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rng = math.Random();
    final buf = StringBuffer('CLX');
    for (int i = 0; i < 4; i++) {
      buf.write(chars[rng.nextInt(chars.length)]);
    }
    return buf.toString();
  }

  Future<LearnStudyGroup> createGroup({
    required String name,
    required String subjectCode,
    required String subjectTitle,
    String description = '',
    String studyGoal = '',
    List<String> sharedCourseIds = const [],
  }) async {
    await ensureInitialized();
    final now = DateTime.now();
    final uid = _currentUserId();
    final ownerName = _currentDisplayName();

    var group = LearnStudyGroup(
      id: 'grp_${now.millisecondsSinceEpoch}',
      name: name.trim(),
      joinCode: _generateJoinCode(),
      subjectCode: subjectCode.trim().isEmpty ? 'ALL' : subjectCode.trim(),
      subjectTitle:
          subjectTitle.trim().isEmpty ? 'All Subjects' : subjectTitle.trim(),
      description: description.trim(),
      studyGoal: studyGoal.trim(),
      creatorId: uid,
      memberNames: [ownerName],
      members: [
        StudyGroupMember(
          userId: uid,
          displayName: ownerName,
          role: 'owner',
          joinedAt: now,
        ),
      ],
      sharedCourseIds: sharedCourseIds,
      createdAt: now,
    );

    _groups.insert(0, group);
    await _persistGroups();
    notifyListeners();

    final remote = await _learnPost('/api/learn/study-groups/create', {
      ...group.toJson(),
      'creatorName': ownerName,
    });
    if (remote?['group'] is Map) {
      group = LearnStudyGroup.fromJson(
          Map<String, dynamic>.from(remote!['group'] as Map));
      _upsertLocalGroup(group);
      await _persistGroups();
      notifyListeners();
    }
    return group;
  }

  LearnStudyGroup? findGroupByCode(String rawCode) {
    final normalized =
        rawCode.trim().toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (normalized.isEmpty) return null;
    for (final g in _groups) {
      final code = g.joinCode.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
      if (code == normalized) return g;
    }
    return null;
  }

  Future<LearnStudyGroup> joinOrSaveGroupByCode(String rawCode) async {
    await ensureInitialized();
    final existing = findGroupByCode(rawCode);
    if (existing != null) return existing;

    final normalized =
        rawCode.trim().toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    final uid = _currentUserId();
    final memberName = _currentDisplayName();

    final remote = await _learnPost('/api/learn/study-groups/join', {
      'joinCode': normalized,
      'userId': uid,
      'displayName': memberName,
    });

    if (remote?['group'] is Map) {
      final joined = LearnStudyGroup.fromJson(
          Map<String, dynamic>.from(remote!['group'] as Map));
      _upsertLocalGroup(joined);
      await _persistGroups();
      notifyListeners();
      return joined;
    }

    final now = DateTime.now();
    final joined = LearnStudyGroup(
      id: 'grp_${now.millisecondsSinceEpoch}',
      name: 'Study Group $normalized',
      joinCode: normalized,
      subjectCode: 'ALL',
      subjectTitle: 'Shared Study Room',
      creatorId: uid,
      memberNames: [memberName],
      members: [
        StudyGroupMember(
          userId: uid,
          displayName: memberName,
          role: 'member',
          joinedAt: now,
        ),
      ],
      createdAt: now,
    );
    _groups.insert(0, joined);
    await _persistGroups();
    notifyListeners();
    return joined;
  }

  Future<void> updateGroupDetails(
    String groupId, {
    String? name,
    String? description,
    String? studyGoal,
  }) async {
    await ensureInitialized();
    final idx = _groups.indexWhere((g) => g.id == groupId);
    if (idx < 0) return;
    _groups[idx] = _groups[idx].copyWith(
      name: name,
      description: description,
      studyGoal: studyGoal,
    );
    await _persistGroups();
    notifyListeners();

    await _learnPost('/api/learn/study-groups/update', {
      'groupId': groupId,
      if (name != null) 'name': name,
      if (description != null) 'description': description,
      if (studyGoal != null) 'studyGoal': studyGoal,
    });
  }

  Future<void> addGroupPost({
    required String groupId,
    required String kind,
    required String content,
    String? courseId,
    String? courseTitle,
  }) async {
    await ensureInitialized();
    final trimmed = content.trim();
    if (trimmed.isEmpty) return;
    final idx = _groups.indexWhere((g) => g.id == groupId);
    if (idx < 0) return;

    final now = DateTime.now();
    final post = StudyGroupPost(
      id: 'pst_${now.millisecondsSinceEpoch}_${math.Random().nextInt(999)}',
      authorId: _currentUserId(),
      authorName: _currentDisplayName(),
      kind: kind,
      content: trimmed,
      courseId: courseId ?? '',
      courseTitle: courseTitle ?? '',
      createdAt: now,
    );

    _groups[idx] = _groups[idx].copyWith(
      posts: [post, ..._groups[idx].posts],
    );
    await _persistGroups();
    notifyListeners();

    await _learnPost('/api/learn/study-groups/post', {
      'groupId': groupId,
      'action': 'add',
      'postId': post.id,
      'authorId': post.authorId,
      'authorName': post.authorName,
      'kind': post.kind,
      'content': post.content,
      'courseId': post.courseId,
      'courseTitle': post.courseTitle,
      'createdAt': post.createdAt.toIso8601String(),
    });
  }

  String roleForCurrentUser(LearnStudyGroup group) {
    final uid = _currentUserId();
    if (group.creatorId.isNotEmpty && group.creatorId == uid) return 'owner';
    for (final m in group.effectiveMembers) {
      if (m.userId == uid) return m.role;
    }
    return 'member';
  }

  bool canModerate(LearnStudyGroup group) {
    final role = roleForCurrentUser(group);
    return role == 'owner' || role == 'moderator';
  }

  bool canAcceptAnswer(LearnStudyGroup group, StudyGroupPost post) {
    return canModerate(group) || post.authorId == _currentUserId();
  }

  Future<void> acceptAnswer({
    required String groupId,
    required String postId,
    required String replyId,
  }) async {
    await ensureInitialized();
    final idx = _groups.indexWhere((g) => g.id == groupId);
    if (idx < 0) return;
    final group = _groups[idx];
    final targetPost = group.posts.where((p) => p.id == postId).firstOrNull;
    if (targetPost == null || !canAcceptAnswer(group, targetPost)) return;

    _groups[idx] = group.copyWith(
      posts: group.posts.map((p) {
        if (p.id != postId) return p;
        final updatedReplies = p.replies
            .map((r) => r.copyWith(
                isAcceptedAnswer: r.id == replyId ? !r.isAcceptedAnswer : false))
            .toList();
        final resolved = updatedReplies.any((r) => r.isAcceptedAnswer);
        return p.copyWith(replies: updatedReplies, resolved: resolved);
      }).toList(),
    );
    await _persistGroups();
    notifyListeners();

    await _learnPost('/api/learn/study-groups/post', {
      'groupId': groupId,
      'action': 'accept_answer',
      'postId': postId,
      'replyId': replyId,
    });
  }

  Future<bool> updateMemberRole({
    required String groupId,
    required String targetUserId,
    required String role,
  }) async {
    await ensureInitialized();
    final idx = _groups.indexWhere((g) => g.id == groupId);
    if (idx < 0) return false;
    final group = _groups[idx];
    if (roleForCurrentUser(group) != 'owner') return false;

    final nextMembers = role == 'remove'
        ? group.effectiveMembers.where((m) => m.userId != targetUserId).toList()
        : group.effectiveMembers
            .map((m) => m.userId == targetUserId ? m.copyWith(role: role) : m)
            .toList();
    _groups[idx] = group.copyWith(members: nextMembers);
    await _persistGroups();
    notifyListeners();

    final remote = await _learnPost('/api/learn/study-groups/role', {
      'groupId': groupId,
      'targetUserId': targetUserId,
      'role': role,
    });
    return remote?['ok'] == true;
  }

  /// Cross-module bridge: creates a real `study_group` SmartInviteLink and sends an
  /// invitation card to an iMessage thread in CloudeX Cloud without embedding chat into Learn.
  Future<bool> shareGroupInviteToMessenger({
    required LearnStudyGroup group,
    required String threadId,
  }) async {
    final messenger = MessengerService.instance;
    final invite = await messenger.createSmartInvite(
      kind: 'study_group',
      targetId: group.id,
      title: group.name,
      payload: {
        'joinCode': group.joinCode,
        'subjectCode': group.subjectCode,
        'subjectTitle': group.subjectTitle,
      },
    );
    final inviteUrl = invite != null
        ? 'https://cloudex.bytex.work/invite/${invite.code}'
        : 'https://cloudex.bytex.work/invite/${group.joinCode}';
    final body =
        '[Study Group Invite] ${group.name} (${group.subjectCode}) · Code: ${group.joinCode}\n$inviteUrl';
    return messenger.sendTextToThread(
      threadId: threadId,
      body: body,
    );
  }

  Future<void> togglePinPost(String groupId, String postId) async {
    await ensureInitialized();
    final idx = _groups.indexWhere((g) => g.id == groupId);
    if (idx < 0) return;
    _groups[idx] = _groups[idx].copyWith(
      posts: _groups[idx].posts.map((p) {
        if (p.id != postId) return p;
        return p.copyWith(pinned: !p.pinned);
      }).toList(),
    );
    await _persistGroups();
    notifyListeners();

    await _learnPost('/api/learn/study-groups/post', {
      'groupId': groupId,
      'action': 'pin',
      'postId': postId,
    });
  }

  Future<void> deleteGroupPost(String groupId, String postId) async {
    await ensureInitialized();
    final idx = _groups.indexWhere((g) => g.id == groupId);
    if (idx < 0) return;
    _groups[idx] = _groups[idx].copyWith(
      posts: _groups[idx].posts.where((p) => p.id != postId).toList(),
    );
    await _persistGroups();
    notifyListeners();

    await _learnPost('/api/learn/study-groups/post', {
      'groupId': groupId,
      'action': 'delete',
      'postId': postId,
    });
  }

  Future<void> addPostReply({
    required String groupId,
    required String postId,
    required String content,
  }) async {
    await ensureInitialized();
    final trimmed = content.trim();
    if (trimmed.isEmpty) return;
    final idx = _groups.indexWhere((g) => g.id == groupId);
    if (idx < 0) return;

    final now = DateTime.now();
    final reply = StudyGroupReply(
      id: 'rpl_${now.millisecondsSinceEpoch}_${math.Random().nextInt(999)}',
      authorId: _currentUserId(),
      authorName: _currentDisplayName(),
      content: trimmed,
      createdAt: now,
    );

    _groups[idx] = _groups[idx].copyWith(
      posts: _groups[idx].posts.map((p) {
        if (p.id != postId) return p;
        return p.copyWith(replies: [...p.replies, reply]);
      }).toList(),
    );
    await _persistGroups();
    notifyListeners();

    await _learnPost('/api/learn/study-groups/reply', {
      'groupId': groupId,
      'postId': postId,
      'replyId': reply.id,
      'authorId': reply.authorId,
      'authorName': reply.authorName,
      'content': reply.content,
      'createdAt': reply.createdAt.toIso8601String(),
    });
  }

  Future<void> attachCourseToGroup(String groupId, String courseId) async {
    await ensureInitialized();
    final idx = _groups.indexWhere((g) => g.id == groupId);
    if (idx < 0) return;
    final current = List<String>.from(_groups[idx].sharedCourseIds);
    if (!current.contains(courseId)) {
      current.add(courseId);
      _groups[idx] = _groups[idx].copyWith(sharedCourseIds: current);
      await _persistGroups();
      notifyListeners();
      await _learnPost('/api/learn/study-groups/update', {
        'groupId': groupId,
        'sharedCourseIds': current,
      });
    }
  }

  Future<void> removeCourseFromGroup(String groupId, String courseId) async {
    await ensureInitialized();
    final idx = _groups.indexWhere((g) => g.id == groupId);
    if (idx < 0) return;
    final next =
        _groups[idx].sharedCourseIds.where((id) => id != courseId).toList();
    _groups[idx] = _groups[idx].copyWith(sharedCourseIds: next);
    await _persistGroups();
    notifyListeners();
    await _learnPost('/api/learn/study-groups/update', {
      'groupId': groupId,
      'sharedCourseIds': next,
    });
  }

  Future<void> logFocusSession({
    required String groupId,
    required int minutes,
    int? earnedXp,
  }) async {
    await ensureInitialized();
    final idx = _groups.indexWhere((g) => g.id == groupId);
    if (idx < 0 || minutes <= 0) return;

    final uid = _currentUserId();
    final displayName = _currentDisplayName();
    final xp = earnedXp ?? (minutes * 2);
    final summaryText = 'Completed $minutes min focus session (+$xp XP)';
    final now = DateTime.now();

    final members = List<StudyGroupMember>.from(_groups[idx].effectiveMembers);
    final mIdx = members.indexWhere(
        (m) => m.userId == uid || m.displayName == displayName);
    if (mIdx >= 0) {
      members[mIdx] = members[mIdx].copyWith(
        focusMinutes: members[mIdx].focusMinutes + minutes,
        xp: members[mIdx].xp + xp,
      );
    } else {
      members.add(StudyGroupMember(
        userId: uid,
        displayName: displayName,
        xp: xp,
        focusMinutes: minutes,
        joinedAt: now,
      ));
    }

    final post = StudyGroupPost(
      id: 'pst_${now.millisecondsSinceEpoch}',
      authorId: uid,
      authorName: displayName,
      kind: 'session',
      content: summaryText,
      createdAt: now,
    );

    _groups[idx] = _groups[idx].copyWith(
      members: members,
      posts: [post, ..._groups[idx].posts],
      totalFocusMinutes: _groups[idx].totalFocusMinutes + minutes,
    );
    await _persistGroups();
    notifyListeners();

    await _learnPost('/api/learn/study-groups/session', {
      'groupId': groupId,
      'userId': uid,
      'displayName': displayName,
      'minutes': minutes,
      'xpEarned': xp,
      'summaryPost': summaryText,
    });
  }

  Future<void> recordGroupQuizPractice({
    required String groupId,
    required String courseId,
    required String courseTitle,
  }) async {
    await ensureInitialized();
    final idx = _groups.indexWhere((g) => g.id == groupId);
    if (idx < 0) return;
    final uid = _currentUserId();
    final displayName = _currentDisplayName();
    final now = DateTime.now();

    final members = List<StudyGroupMember>.from(_groups[idx].effectiveMembers);
    final mIdx = members.indexWhere(
        (m) => m.userId == uid || m.displayName == displayName);
    if (mIdx >= 0) {
      members[mIdx] = members[mIdx].copyWith(
        quizzesCompleted: members[mIdx].quizzesCompleted + 1,
        xp: members[mIdx].xp + 20,
      );
    }
    final post = StudyGroupPost(
      id: 'pst_${now.millisecondsSinceEpoch}',
      authorId: uid,
      authorName: displayName,
      kind: 'quiz',
      content: 'Practiced $courseTitle quiz with the group',
      courseId: courseId,
      courseTitle: courseTitle,
      createdAt: now,
    );
    _groups[idx] = _groups[idx].copyWith(
      members: members,
      posts: [post, ..._groups[idx].posts],
    );
    await _persistGroups();
    notifyListeners();

    await _learnPost('/api/learn/study-groups/session', {
      'groupId': groupId,
      'userId': uid,
      'displayName': displayName,
      'minutes': 1,
      'xpEarned': 20,
      'quizzesCompleted': 1,
      'courseId': courseId,
      'courseTitle': courseTitle,
      'summaryPost': post.content,
    });
  }

  Future<void> leaveGroup(String groupId) async {
    await ensureInitialized();
    _groups.removeWhere((g) => g.id == groupId);
    await _persistGroups();
    notifyListeners();

    await _learnPost('/api/learn/study-groups/leave', {
      'groupId': groupId,
      'userId': _currentUserId(),
    });
  }

  /// Builds real leaderboard entries from the current user's actual XP/streak
  /// and connected accepted friends.
  List<LearnLeaderboardEntry> buildLeaderboard({bool weeklyOnly = false}) {
    final account = AccountService.instance.account;
    final learn = LearnService.instance;
    final displayName = account.displayName.trim().isEmpty
        ? 'Student'
        : account.displayName.trim();
    final handle = account.username.trim().isEmpty
        ? 'student'
        : account.username.trim().toLowerCase();

    final entries = <LearnLeaderboardEntry>[
      LearnLeaderboardEntry(
        id: account.cloudexId.isEmpty ? 'current_user' : account.cloudexId,
        displayName: displayName,
        handle: handle,
        xp: weeklyOnly ? learn.todayXp : learn.totalXp,
        streakDays: learn.streakDays,
        level: learn.levelInfo.level,
        isCurrentUser: true,
        isSyncedScore: true,
      ),
    ];

    for (final friend in FriendsSharingService.instance.acceptedFriends) {
      entries.add(
        LearnLeaderboardEntry(
          id: friend.cloudexId,
          displayName: friend.displayName,
          handle: friend.username,
          xp: 0,
          streakDays: 0,
          level: 1,
          isCurrentUser: false,
          isSyncedScore: false,
        ),
      );
    }

    entries.sort((a, b) {
      final xpDiff = b.xp.compareTo(a.xp);
      if (xpDiff != 0) return xpDiff;
      if (a.isCurrentUser != b.isCurrentUser) {
        return a.isCurrentUser ? -1 : 1;
      }
      return a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
    });
    return entries;
  }
}
