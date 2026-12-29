import 'dart:async';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/quiz_learning_model.dart';
import 'account_service.dart';
import 'backend_gateway_service.dart';
import 'btx_package_service.dart';

/// Centralized CloudeX Learn Engine & State Service (Tasks 3–13).
/// Manages courses, chapters, study notes progress, video resume timestamps,
/// interactive quiz sessions, gamification (XP, streaks, badges), role-based
/// access control (Student, Instructor, Admin), course lifecycle (Active,
/// Hidden, Archived, Recently Deleted), and General Storage Dataset cloud sync.
class LearnService extends ChangeNotifier {
  static final LearnService instance = LearnService._internal();
  factory LearnService() => instance;
  LearnService._internal();

  static const _statePrefsKey = 'cloudex_learn_full_state_v2';
  static const _coursesPrefsKey = 'cloudex_learn_courses_catalog_v2';
  static const _syncHashPrefsKey = 'cloudex_learn_last_sync_hash_v2';
  static const _serverSyncedIdsPrefsKey = 'cloudex_learn_server_synced_ids_v1';
  static const _serverUpdatedAtPrefsKey = 'cloudex_learn_server_updated_at_v1';
  static const _deletedCoursesPrefsKey = 'cloudex_learn_deleted_course_ids_v1';
  static const _sem1SeedVersionKey = 'cloudex_sem1_seed_version_v1';
  static const _currentSem1SeedVersion = '2026_12_sem1_v4';
  static const List<String> _sem1CoreIds = [
    'emk11003_c_programming',
    'emk11103_eng_science',
    'imq11103_eng_math1',
    'emk18003_cad',
    'emk18103_eng_skills1',
  ];
  static const Set<String> _legacyDefaultCourseIds = {
    'eng_science_101',
    'eng_circuit_201',
    'eng_electronics_202',
    'eng_math_102',
    'cs_prog_105',
    'topic_1',
    'topic_2',
    'topic_3',
  };

  bool _initialized = false;
  bool _isSyncing = false;
  String? _lastError;
  Timer? _autoSyncTimer;

  // User Role & Retention Settings
  LearnUserRole _currentRole = LearnUserRole.admin;
  int _deletedRetentionDays = 30;
  int _dailyXpGoal = 100;

  // Courses Catalog (populated from Sem 1 bundle, BTX packages, and user-created courses)
  List<LearningTopic> _allCourses = [];
  final Set<String> _deletedCourseIds = {};
  List<String> _customCategories = [
    'Engineering',
    'Computer Science & Cloud',
    'Mathematics',
    'Cybersecurity',
    'UI/UX & Education Tech',
  ];

  // Learner Progress & Gamification
  final Set<String> _enrolledCourseIds = {'eng_science_101', 'eng_circuit_201', 'topic_1'};
  final Set<String> _completedCourseIds = {};
  final Set<String> _completedChapterIds = {};
  final Set<String> _completedLessonIds = {};
  final Set<String> _bookmarkedChapterIds = {};
  final List<String> _recentlyAccessedCourseIds = ['eng_science_101', 'eng_circuit_201', 'topic_1'];
  final Map<String, double> _chapterReadingProgress = {}; // chapterId -> 0.0..1.0
  final Map<String, int> _videoResumeSeconds = {}; // videoId -> seconds
  final Map<String, int> _bestQuizScorePercent = {}; // assessmentId -> 0..100

  String? _lastAccessedCourseId = 'eng_science_101';
  String? _lastAccessedChapterId = 'eng_sci_y1s1_ch1';
  String? _lastAccessedActivityType = 'notes'; // 'notes', 'video', 'quiz'

  int _totalXp = 0;
  int _todayXp = 0;
  int _streakDays = 0;
  String _lastStudyDateIso = '';
  int _totalTimeSpentSeconds = 0;

  final List<QuizAttemptRecord> _quizAttempts = [];
  final List<SubjectiveSubmission> _subjectiveQueue = [];
  InterruptedQuizSession? _interruptedSession;

  // Preferences, Mistakes, Quests & Offline Courses
  bool _soundEnabled = true;
  bool _heartsEnabled = true;
  bool _notificationsEnabled = true;
  bool _hasSeenLearnIntro = false;
  LearnLanguage _preferredLanguage = LearnLanguage.en;
  LearnExplanationLevel _explanationLevel = LearnExplanationLevel.simple;
  LearnTextScalePreset _textScalePreset = LearnTextScalePreset.standard;
  final Set<String> _mistakeQuestionIds = {};
  final Set<String> _offlineCourseIds = {'eng_science_101'};
  final Set<String> _claimedQuestIds = {};

  // Getters
  bool get isInitialized => _initialized;
  bool get isSyncing => _isSyncing;
  String? get lastError => _lastError;
  LearnUserRole get currentRole => _currentRole;
  int get deletedRetentionDays => _deletedRetentionDays;
  int get dailyXpGoal => _dailyXpGoal;
  bool get soundEnabled => _soundEnabled;
  bool get heartsEnabled => _heartsEnabled;
  bool get notificationsEnabled => _notificationsEnabled;
  bool get hasSeenLearnIntro => _hasSeenLearnIntro;
  LearnLanguage get preferredLanguage => _preferredLanguage;
  String get langCode => _preferredLanguage.name;
  LearnExplanationLevel get explanationLevel => _explanationLevel;
  LearnTextScalePreset get textScalePreset => _textScalePreset;
  double get textScaleMultiplier {
    switch (_textScalePreset) {
      case LearnTextScalePreset.small:
        return 0.90;
      case LearnTextScalePreset.standard:
        return 1.0;
      case LearnTextScalePreset.large:
        return 1.18;
    }
  }
  Set<String> get mistakeQuestionIds => Set.unmodifiable(_mistakeQuestionIds);
  Set<String> get offlineCourseIds => Set.unmodifiable(_offlineCourseIds);
  LearnLevelInfo get levelInfo => LearnLevelInfo.fromTotalXp(_totalXp);

  String greetingForCurrentTime() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
  }

  List<LearnQuest> get dailyQuests => [
        LearnQuest(
          id: 'quest_daily_lesson',
          title: 'Learn 1 lesson',
          subtitle: 'Complete any study note or video lesson today',
          current: _completedLessonIds.isEmpty ? 0 : 1,
          target: 1,
          rewardXp: 50,
          claimed: _claimedQuestIds.contains('quest_daily_lesson'),
        ),
        LearnQuest(
          id: 'quest_daily_quiz',
          title: 'Do 1 quiz',
          subtitle: 'Finish any interactive quiz or chapter test',
          current: _quizAttempts.isEmpty ? 0 : 1,
          target: 1,
          rewardXp: 50,
          claimed: _claimedQuestIds.contains('quest_daily_quiz'),
        ),
        LearnQuest(
          id: 'quest_daily_xp',
          title: 'Earn $_dailyXpGoal XP today',
          subtitle: 'Stay consistent with your daily learning goal',
          current: _todayXp.clamp(0, _dailyXpGoal),
          target: _dailyXpGoal,
          rewardXp: 30,
          claimed: _claimedQuestIds.contains('quest_daily_xp'),
        ),
      ];

  List<LearnQuest> get weeklyQuests => [
        LearnQuest(
          id: 'quest_weekly_chapters',
          title: 'Complete 3 chapters',
          subtitle: 'Master three chapters across any subject',
          current: _completedChapterIds.length.clamp(0, 3),
          target: 3,
          rewardXp: 120,
          isWeekly: true,
          claimed: _claimedQuestIds.contains('quest_weekly_chapters'),
        ),
        LearnQuest(
          id: 'quest_weekly_accuracy',
          title: 'Score 80%+ on 2 quizzes',
          subtitle: 'Demonstrate strong understanding in assessments',
          current: _quizAttempts
              .where((a) => a.scorePercent >= 80)
              .length
              .clamp(0, 2),
          target: 2,
          rewardXp: 100,
          isWeekly: true,
          claimed: _claimedQuestIds.contains('quest_weekly_accuracy'),
        ),
      ];

  int get totalXp => _totalXp;
  int get todayXp => _todayXp;
  int get streakDays => _streakDays;
  int get totalTimeSpentSeconds => _totalTimeSpentSeconds;
  int get totalTimeSpentMinutes => (_totalTimeSpentSeconds / 60).round();

  Set<String> get enrolledCourseIds => Set.unmodifiable(_enrolledCourseIds);
  Set<String> get completedCourseIds => Set.unmodifiable(_completedCourseIds);
  Set<String> get completedChapterIds => Set.unmodifiable(_completedChapterIds);
  Set<String> get completedLessonIds => Set.unmodifiable(_completedLessonIds);
  Set<String> get bookmarkedChapterIds => Set.unmodifiable(_bookmarkedChapterIds);
  List<QuizAttemptRecord> get quizAttempts => List.unmodifiable(_quizAttempts);
  List<SubjectiveSubmission> get subjectiveQueue =>
      List.unmodifiable(_subjectiveQueue);
  InterruptedQuizSession? get interruptedSession => _interruptedSession;

  String? get lastAccessedCourseId => _lastAccessedCourseId;
  String? get lastAccessedChapterId => _lastAccessedChapterId;
  String? get lastAccessedActivityType => _lastAccessedActivityType;

  /// Visible active courses for learners.
  List<LearningTopic> get activeCourses => _allCourses
      .where((c) => c.visibility == LearnCourseVisibility.active)
      .toList();

  List<LearningTopic> get hiddenCourses => _allCourses
      .where((c) => c.visibility == LearnCourseVisibility.hidden)
      .toList();

  List<LearningTopic> get archivedCourses => _allCourses
      .where((c) => c.visibility == LearnCourseVisibility.archived)
      .toList();

  List<LearningTopic> get recentlyDeletedCourses => _allCourses
      .where((c) => c.visibility == LearnCourseVisibility.recentlyDeleted)
      .toList();

  List<LearningTopic> get myCourses => activeCourses
      .where((c) => _enrolledCourseIds.contains(c.id))
      .toList();

  List<LearningTopic> get recentlyAccessedCourses {
    final result = <LearningTopic>[];
    for (final id in _recentlyAccessedCourseIds) {
      final match = activeCourses.where((c) => c.id == id);
      if (match.isNotEmpty) result.add(match.first);
    }
    if (result.isEmpty && activeCourses.isNotEmpty) {
      return activeCourses.take(3).toList();
    }
    return result;
  }

  List<String> get categories {
    final set = <String>{..._customCategories};
    for (final c in activeCourses) {
      if (c.category.trim().isNotEmpty) set.add(c.category.trim());
    }
    return set.toList();
  }

  LearningTopic? getCourseById(String? courseId) {
    if (courseId == null) return null;
    for (final c in _allCourses) {
      if (c.id == courseId) return c;
    }
    return null;
  }

  LearnChapter? getChapterById(String courseId, String? chapterId) {
    final course = getCourseById(courseId);
    if (course == null) return null;
    final chs = course.effectiveChapters;
    if (chs.isEmpty) return null;
    if (chapterId == null) return chs.first;
    for (final ch in chs) {
      if (ch.id == chapterId) return ch;
    }
    return chs.first;
  }

  /// Bookmarked chapter items paired with their parent course.
  List<({LearningTopic course, LearnChapter chapter})> get bookmarkedLessons {
    final items = <({LearningTopic course, LearnChapter chapter})>[];
    for (final course in activeCourses) {
      for (final ch in course.effectiveChapters) {
        if (_bookmarkedChapterIds.contains(ch.id)) {
          items.add((course: course, chapter: ch));
        }
      }
    }
    return items;
  }

  double courseProgress(String courseId) {
    final course = getCourseById(courseId);
    if (course == null) return 0.0;
    if (_completedCourseIds.contains(courseId)) return 1.0;
    final chapters = course.effectiveChapters;
    if (chapters.isEmpty) return 0.0;
    int done = 0;
    double partial = 0.0;
    for (final ch in chapters) {
      if (_completedChapterIds.contains(ch.id)) {
        done++;
      } else {
        partial += (_chapterReadingProgress[ch.id] ?? 0.0) * 0.5;
      }
    }
    return ((done + partial) / chapters.length).clamp(0.0, 1.0);
  }

  double get overallProgress {
    final list = myCourses.isNotEmpty ? myCourses : activeCourses;
    if (list.isEmpty) return 0.0;
    double sum = 0.0;
    for (final c in list) {
      sum += courseProgress(c.id);
    }
    return (sum / list.length).clamp(0.0, 1.0);
  }

  int bestScoreForAssessment(String assessmentId) =>
      _bestQuizScorePercent[assessmentId] ?? 0;

  double readingProgressForChapter(String chapterId) =>
      _chapterReadingProgress[chapterId] ?? 0.0;

  int videoResumePosition(String videoId) => _videoResumeSeconds[videoId] ?? 0;

  bool isChapterBookmarked(String chapterId) =>
      _bookmarkedChapterIds.contains(chapterId);

  bool isChapterCompleted(String chapterId) =>
      _completedChapterIds.contains(chapterId);

  bool isLessonCompleted(String lessonId) =>
      _completedLessonIds.contains(lessonId);

  /// Computed Achievement Badges (Section 6 & 12).
  List<LearnAchievement> get achievements => [
        LearnAchievement(
          id: 'ach_first_step',
          title: 'First Steps',
          description: 'Complete your first chapter or interactive lesson.',
          iconName: 'flag',
          unlocked: _completedChapterIds.isNotEmpty ||
              _completedLessonIds.isNotEmpty ||
              _quizAttempts.isNotEmpty,
        ),
        LearnAchievement(
          id: 'ach_quiz_master',
          title: 'Quiz Scholar',
          description: 'Score 80% or higher on an interactive assessment.',
          iconName: 'bolt',
          unlocked: _quizAttempts.any((a) => a.scorePercent >= 80) ||
              _bestQuizScorePercent.values.any((s) => s >= 80),
        ),
        LearnAchievement(
          id: 'ach_streak_3',
          title: 'Consistent Learner',
          description: 'Maintain a 3-day or longer daily learning streak.',
          iconName: 'flame',
          unlocked: _streakDays >= 3,
        ),
        LearnAchievement(
          id: 'ach_xp_500',
          title: '500 XP Milestone',
          description: 'Earn 500 or more total Experience Points (XP).',
          iconName: 'star',
          unlocked: _totalXp >= 500,
        ),
        LearnAchievement(
          id: 'ach_perfect_100',
          title: 'Flawless Mastery',
          description: 'Achieve 100% accuracy on any quiz or chapter test.',
          iconName: 'rosette',
          unlocked: _quizAttempts.any((a) => a.scorePercent == 100),
        ),
        LearnAchievement(
          id: 'ach_course_complete',
          title: 'Subject Graduate',
          description: 'Complete all chapters in a course.',
          iconName: 'graduationcap',
          unlocked: _completedCourseIds.isNotEmpty,
        ),
      ];

  Future<void> ensureInitialized() async {
    if (_initialized) return;
    await _loadFromLocalPrefs();
    _purgeExpiredDeletedCourses();
    _initialized = true;
    notifyListeners();
    unawaited(syncWebPortalCourses());
    unawaited(_autoSyncIfSignedIn());
  }

  void _scheduleAutoCloudSync() {
    _autoSyncTimer?.cancel();
    _autoSyncTimer = Timer(const Duration(seconds: 15), () {
      unawaited(_autoSyncIfSignedIn());
    });
  }

  Future<void> _autoSyncIfSignedIn() async {
    if (_isSyncing) return;
    try {
      final cid = AccountService.instance.account.cloudexId.trim();
      if (cid.isEmpty) return;
      await syncProgressWithCloud();
    } catch (_) {}
  }

  Future<void> _loadFromLocalPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedDeleted =
          prefs.getStringList(_deletedCoursesPrefsKey) ?? const [];
      _deletedCourseIds
        ..clear()
        ..addAll(savedDeleted.map((e) => e.trim()).where((e) => e.isNotEmpty));

      final installedBtx = await BtxPackageService.getInstalledCourses();

      final rawCourses = prefs.getString(_coursesPrefsKey);
      final loadedCourses = <LearningTopic>[];
      if (rawCourses != null && rawCourses.isNotEmpty) {
        final decoded = jsonDecode(rawCourses) as List<dynamic>;
        for (final item in decoded) {
          final parsed = LearningTopic.fromJson(item as Map<String, dynamic>);
          if (!_deletedCourseIds.contains(parsed.id)) {
            loadedCourses.add(parsed);
          }
        }
      }

      // Merge installed BTX courses & saved courses (exclude built-in legacy dummy courses)
      final btxIds = installedBtx
          .where((b) => !_deletedCourseIds.contains(b.id))
          .map((b) => b.id)
          .toSet();
      final merged = <LearningTopic>[...loadedCourses];
      for (final btx in installedBtx) {
        if (_deletedCourseIds.contains(btx.id)) continue;
        final idx = merged.indexWhere((c) => c.id == btx.id);
        if (idx >= 0) {
          merged[idx] = btx;
        } else {
          merged.insert(0, btx);
        }
      }

      final seedVer = prefs.getString(_sem1SeedVersionKey);
      final shouldUpgradeSeed = seedVer != _currentSem1SeedVersion;
      final beforeCount = merged.length;
      merged.removeWhere((c) {
        if (_deletedCourseIds.contains(c.id)) return true;
        if (_legacyDefaultCourseIds.contains(c.id)) return true;
        if (shouldUpgradeSeed &&
            !_sem1CoreIds.contains(c.id) &&
            !btxIds.contains(c.id)) {
          return true;
        }
        return false;
      });
      final purgedLegacy = merged.length != beforeCount;

      // Load bundled UniMAP Sem 1 Curriculum as offline fallback / one-time seed
      // (once the device has synced with the Hugging Face server, server is authoritative).
      final hasSyncedFromServer =
          (prefs.getStringList(_serverSyncedIdsPrefsKey) ?? const []).isNotEmpty;
      final hasAllSem1 = _sem1CoreIds.every(
        (id) => _deletedCourseIds.contains(id) || merged.any((c) => c.id == id),
      );
      var updatedCatalog = purgedLegacy;
      if (shouldUpgradeSeed || (!hasSyncedFromServer && !hasAllSem1)) {
        try {
          final rawSem1 =
              await rootBundle.loadString('assets/learn/sem1/sem1_courses.json');
          final decodedSem1 = await compute(jsonDecode, rawSem1);
          if (decodedSem1 is Map && decodedSem1['courses'] is List) {
            for (final rawC in (decodedSem1['courses'] as List)) {
              if (rawC is! Map) continue;
              final parsed = BtxPackageService.parseWebCourseJson(
                Map<String, dynamic>.from(rawC),
              );
              if (_deletedCourseIds.contains(parsed.id)) continue;
              final existingIdx = merged.indexWhere((c) => c.id == parsed.id);
              if (existingIdx < 0) {
                merged.insert(0, parsed);
              } else if (shouldUpgradeSeed) {
                merged[existingIdx] = parsed;
              }
            }
            updatedCatalog = true;
            if (shouldUpgradeSeed) {
              await prefs.setString(_sem1SeedVersionKey, _currentSem1SeedVersion);
            }
          }
        } catch (_) {}
      }

      if (updatedCatalog) {
        await prefs.setString(
          _coursesPrefsKey,
          jsonEncode(merged.map((c) => c.toJson()).toList()),
        );
      }

      _allCourses = merged;

      // Load legacy completed topics if present
      final legacyCompleted =
          prefs.getStringList('cloudex_learn_completed_topics_v1') ?? const [];
      _completedCourseIds.addAll(legacyCompleted);

      final rawState = prefs.getString(_statePrefsKey);
      if (rawState != null && rawState.isNotEmpty) {
        _applyStateJson(jsonDecode(rawState) as Map<String, dynamic>);
      }
    } catch (_) {}
  }

  void _applyStateJson(Map<String, dynamic> data) {
    final roleStr = data['currentRole']?.toString();
    if (roleStr != null) {
      _currentRole = LearnUserRole.values.firstWhere(
        (r) => r.name == roleStr,
        orElse: () => LearnUserRole.admin,
      );
    }
    _deletedRetentionDays =
        (data['deletedRetentionDays'] as num?)?.toInt() ?? 30;
    _dailyXpGoal = (data['dailyXpGoal'] as num?)?.toInt() ?? 100;

    final langStr = data['preferredLanguage']?.toString();
    if (langStr != null) {
      _preferredLanguage = LearnLanguage.values.firstWhere(
        (l) => l.name == langStr,
        orElse: () => LearnLanguage.en,
      );
    }
    final expStr = data['explanationLevel']?.toString();
    if (expStr != null) {
      _explanationLevel = LearnExplanationLevel.values.firstWhere(
        (e) => e.name == expStr,
        orElse: () => LearnExplanationLevel.simple,
      );
    }
    final scaleStr = data['textScalePreset']?.toString();
    if (scaleStr != null) {
      _textScalePreset = LearnTextScalePreset.values.firstWhere(
        (s) => s.name == scaleStr,
        orElse: () => LearnTextScalePreset.standard,
      );
    }

    if (data['customCategories'] is List) {
      final cats = (data['customCategories'] as List)
          .map((e) => e.toString())
          .toList();
      if (cats.isNotEmpty) _customCategories = cats;
    }

    if (data['enrolledCourseIds'] is List) {
      _enrolledCourseIds
        ..clear()
        ..addAll((data['enrolledCourseIds'] as List).map((e) => e.toString()));
    }
    if (data['completedCourseIds'] is List) {
      _completedCourseIds
        ..clear()
        ..addAll((data['completedCourseIds'] as List).map((e) => e.toString()));
    }
    if (data['completedChapterIds'] is List) {
      _completedChapterIds
        ..clear()
        ..addAll(
            (data['completedChapterIds'] as List).map((e) => e.toString()));
    }
    if (data['completedLessonIds'] is List) {
      _completedLessonIds
        ..clear()
        ..addAll((data['completedLessonIds'] as List).map((e) => e.toString()));
    }
    if (data['bookmarkedChapterIds'] is List) {
      _bookmarkedChapterIds
        ..clear()
        ..addAll(
            (data['bookmarkedChapterIds'] as List).map((e) => e.toString()));
    }
    if (data['recentlyAccessedCourseIds'] is List) {
      _recentlyAccessedCourseIds
        ..clear()
        ..addAll((data['recentlyAccessedCourseIds'] as List)
            .map((e) => e.toString()));
    }

    if (data['chapterReadingProgress'] is Map) {
      _chapterReadingProgress.clear();
      (data['chapterReadingProgress'] as Map).forEach((k, v) {
        _chapterReadingProgress[k.toString()] = (v as num).toDouble();
      });
    }
    if (data['videoResumeSeconds'] is Map) {
      _videoResumeSeconds.clear();
      (data['videoResumeSeconds'] as Map).forEach((k, v) {
        _videoResumeSeconds[k.toString()] = (v as num).toInt();
      });
    }
    if (data['bestQuizScorePercent'] is Map) {
      _bestQuizScorePercent.clear();
      (data['bestQuizScorePercent'] as Map).forEach((k, v) {
        _bestQuizScorePercent[k.toString()] = (v as num).toInt();
      });
    }

    _lastAccessedCourseId =
        data['lastAccessedCourseId']?.toString() ?? _lastAccessedCourseId;
    _lastAccessedChapterId =
        data['lastAccessedChapterId']?.toString() ?? _lastAccessedChapterId;
    _lastAccessedActivityType =
        data['lastAccessedActivityType']?.toString() ??
            _lastAccessedActivityType;

    _totalXp = (data['totalXp'] as num?)?.toInt() ?? _totalXp;
    _todayXp = (data['todayXp'] as num?)?.toInt() ?? _todayXp;
    _streakDays = (data['streakDays'] as num?)?.toInt() ?? _streakDays;
    _lastStudyDateIso = data['lastStudyDateIso']?.toString() ?? '';
    _totalTimeSpentSeconds = (data['totalTimeSpentSeconds'] as num?)?.toInt() ??
        _totalTimeSpentSeconds;

    if (data['quizAttempts'] is List) {
      _quizAttempts
        ..clear()
        ..addAll((data['quizAttempts'] as List)
            .map((e) => QuizAttemptRecord.fromJson(e as Map<String, dynamic>)));
    }
    if (data['subjectiveQueue'] is List) {
      _subjectiveQueue
        ..clear()
        ..addAll((data['subjectiveQueue'] as List).map(
            (e) => SubjectiveSubmission.fromJson(e as Map<String, dynamic>)));
    }
    if (data['interruptedSession'] is Map<String, dynamic>) {
      _interruptedSession = InterruptedQuizSession.fromJson(
          data['interruptedSession'] as Map<String, dynamic>);
    } else {
      _interruptedSession = null;
    }

    _soundEnabled = data['soundEnabled'] as bool? ?? true;
    _heartsEnabled = data['heartsEnabled'] as bool? ?? true;
    _notificationsEnabled = data['notificationsEnabled'] as bool? ?? true;
    _hasSeenLearnIntro = data['hasSeenLearnIntro'] as bool? ?? false;
    if (data['mistakeQuestionIds'] is List) {
      _mistakeQuestionIds
        ..clear()
        ..addAll((data['mistakeQuestionIds'] as List).map((e) => e.toString()));
    }
    if (data['offlineCourseIds'] is List) {
      _offlineCourseIds
        ..clear()
        ..addAll((data['offlineCourseIds'] as List).map((e) => e.toString()));
    }
    if (data['claimedQuestIds'] is List) {
      _claimedQuestIds
        ..clear()
        ..addAll((data['claimedQuestIds'] as List).map((e) => e.toString()));
    }
  }

  Map<String, dynamic> _toStateJson() => {
        'currentRole': _currentRole.name,
        'deletedRetentionDays': _deletedRetentionDays,
        'dailyXpGoal': _dailyXpGoal,
        'soundEnabled': _soundEnabled,
        'heartsEnabled': _heartsEnabled,
        'notificationsEnabled': _notificationsEnabled,
        'hasSeenLearnIntro': _hasSeenLearnIntro,
        'preferredLanguage': _preferredLanguage.name,
        'explanationLevel': _explanationLevel.name,
        'textScalePreset': _textScalePreset.name,
        'mistakeQuestionIds': _mistakeQuestionIds.toList(),
        'offlineCourseIds': _offlineCourseIds.toList(),
        'claimedQuestIds': _claimedQuestIds.toList(),
        'customCategories': _customCategories,
        'enrolledCourseIds': _enrolledCourseIds.toList(),
        'completedCourseIds': _completedCourseIds.toList(),
        'completedChapterIds': _completedChapterIds.toList(),
        'completedLessonIds': _completedLessonIds.toList(),
        'bookmarkedChapterIds': _bookmarkedChapterIds.toList(),
        'recentlyAccessedCourseIds': _recentlyAccessedCourseIds,
        'chapterReadingProgress': _chapterReadingProgress,
        'videoResumeSeconds': _videoResumeSeconds,
        'bestQuizScorePercent': _bestQuizScorePercent,
        'lastAccessedCourseId': _lastAccessedCourseId,
        'lastAccessedChapterId': _lastAccessedChapterId,
        'lastAccessedActivityType': _lastAccessedActivityType,
        'totalXp': _totalXp,
        'todayXp': _todayXp,
        'streakDays': _streakDays,
        'lastStudyDateIso': _lastStudyDateIso,
        'totalTimeSpentSeconds': _totalTimeSpentSeconds,
        'quizAttempts': _quizAttempts.map((a) => a.toJson()).toList(),
        'subjectiveQueue': _subjectiveQueue.map((s) => s.toJson()).toList(),
        'interruptedSession': _interruptedSession?.toJson(),
      };

  Future<void> _persistState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_statePrefsKey, jsonEncode(_toStateJson()));
      await prefs.setString(
        _coursesPrefsKey,
        jsonEncode(_allCourses.map((c) => c.toJson()).toList()),
      );
      await prefs.setStringList(
        'cloudex_learn_completed_topics_v1',
        _completedCourseIds.toList(),
      );
      if (_initialized && !_isSyncing) {
        _scheduleAutoCloudSync();
      }
    } catch (_) {}
  }

  void _purgeExpiredDeletedCourses() {
    final now = DateTime.now();
    _allCourses.removeWhere((course) {
      if (course.visibility != LearnCourseVisibility.recentlyDeleted) {
        return false;
      }
      final deletedAt = course.deletedAt;
      if (deletedAt == null) return false;
      return now.difference(deletedAt).inDays >= _deletedRetentionDays;
    });
  }

  // ── Role & Permission Enforcement (Section 11) ──

  void _requireManagePermission(String actionName) {
    if (!_currentRole.canManageCourses) {
      throw StateError(
        'Permission denied: Current role (${_currentRole.label}) cannot $actionName. Switch to Instructor or Administrator role.',
      );
    }
  }

  Future<void> setUserRole(LearnUserRole role) async {
    _currentRole = role;
    await _persistState();
    notifyListeners();
  }

  Future<void> setDeletedRetentionDays(int days) async {
    _requireManagePermission('change retention settings');
    _deletedRetentionDays = days.clamp(1, 365);
    _purgeExpiredDeletedCourses();
    await _persistState();
    notifyListeners();
  }

  Future<void> setDailyXpGoal(int goal) async {
    _dailyXpGoal = goal.clamp(20, 1000);
    await _persistState();
    notifyListeners();
  }

  // ── Learner Activity & Progress Tracking (Section 12) ──

  Future<void> recordCourseAccess(
    String courseId, {
    String? chapterId,
    String activityType = 'notes',
  }) async {
    _enrolledCourseIds.add(courseId);
    _lastAccessedCourseId = courseId;
    if (chapterId != null) {
      _lastAccessedChapterId = chapterId;
    } else {
      final course = getCourseById(courseId);
      if (course != null && course.effectiveChapters.isNotEmpty) {
        _lastAccessedChapterId = course.effectiveChapters.first.id;
      }
    }
    _lastAccessedActivityType = activityType;

    _recentlyAccessedCourseIds.remove(courseId);
    _recentlyAccessedCourseIds.insert(0, courseId);
    if (_recentlyAccessedCourseIds.length > 10) {
      _recentlyAccessedCourseIds.removeRange(
          10, _recentlyAccessedCourseIds.length);
    }
    _touchStudyStreak();
    await _persistState();
    notifyListeners();
  }

  Future<void> toggleEnrollment(String courseId) async {
    if (_enrolledCourseIds.contains(courseId)) {
      _enrolledCourseIds.remove(courseId);
    } else {
      _enrolledCourseIds.add(courseId);
    }
    await _persistState();
    notifyListeners();
  }

  Future<void> toggleBookmarkChapter(String chapterId) async {
    if (_bookmarkedChapterIds.contains(chapterId)) {
      _bookmarkedChapterIds.remove(chapterId);
    } else {
      _bookmarkedChapterIds.add(chapterId);
    }
    await _persistState();
    notifyListeners();
  }

  Future<void> updateChapterReadingProgress(
    String courseId,
    String chapterId,
    double progress,
  ) async {
    final clamped = progress.clamp(0.0, 1.0);
    final prev = _chapterReadingProgress[chapterId] ?? 0.0;
    if (clamped > prev) {
      _chapterReadingProgress[chapterId] = clamped;
    }
    if (clamped >= 0.9) {
      _completedLessonIds.add('notes_$chapterId');
      if (!_completedChapterIds.contains(chapterId)) {
        _completedChapterIds.add(chapterId);
        _awardXp(20);
      }
      _checkCourseCompletion(courseId);
    }
    _touchStudyStreak();
    await _persistState();
    notifyListeners();
  }

  Future<void> updateVideoProgress(
    String courseId,
    String chapterId,
    String videoId, {
    required int positionSeconds,
    required int durationSeconds,
  }) async {
    _videoResumeSeconds[videoId] = positionSeconds;
    if (durationSeconds > 0 && positionSeconds / durationSeconds >= 0.85) {
      if (_completedLessonIds.add(videoId)) {
        _awardXp(25);
      }
      _completedChapterIds.add(chapterId);
      _checkCourseCompletion(courseId);
    }
    _touchStudyStreak();
    await _persistState();
    notifyListeners();
  }

  Future<void> addStudyTimeSeconds(int seconds) async {
    if (seconds <= 0) return;
    _totalTimeSpentSeconds += seconds;
    _touchStudyStreak();
    await _persistState();
    notifyListeners();
  }

  void _touchStudyStreak() {
    final today = DateTime.now().toIso8601String().split('T').first;
    if (_lastStudyDateIso == today) return;
    if (_lastStudyDateIso.isNotEmpty) {
      final prev = DateTime.tryParse(_lastStudyDateIso);
      if (prev != null) {
        final diff = DateTime.now().difference(prev).inDays;
        if (diff == 1) {
          _streakDays++;
        } else if (diff > 1) {
          _streakDays = 1;
        }
      }
      _todayXp = 0;
    } else {
      if (_streakDays <= 0) _streakDays = 1;
    }
    _lastStudyDateIso = today;
  }

  void _awardXp(int xp) {
    if (xp <= 0) return;
    _touchStudyStreak();
    _totalXp += xp;
    _todayXp += xp;
  }

  void _checkCourseCompletion(String courseId) {
    final course = getCourseById(courseId);
    if (course == null) return;
    final chs = course.effectiveChapters;
    if (chs.isNotEmpty &&
        chs.every((ch) => _completedChapterIds.contains(ch.id))) {
      _completedCourseIds.add(courseId);
    }
  }

  // ── Quiz Engine Session Persistence & Scoring (Sections 6 & 16) ──

  Future<void> saveInterruptedQuizSession(InterruptedQuizSession? session) async {
    _interruptedSession = session;
    await _persistState();
    notifyListeners();
  }

  Future<QuizAttemptRecord> recordQuizCompletion({
    String? attemptId,
    required String courseId,
    required String chapterId,
    required String assessmentId,
    required String assessmentTitle,
    required int correctCount,
    required int totalQuestions,
    required int durationSeconds,
    required GamificationConfig config,
    bool markChapterCompleted = true,
  }) async {
    final resolvedAttemptId =
        attemptId ?? 'att_${DateTime.now().millisecondsSinceEpoch}';
    final existingIdx =
        _quizAttempts.indexWhere((a) => a.attemptId == resolvedAttemptId);
    if (existingIdx >= 0) {
      return _quizAttempts[existingIdx];
    }

    final safeTotal = totalQuestions <= 0 ? 1 : totalQuestions;
    final scorePercent = ((correctCount / safeTotal) * 100).round().clamp(0, 100);
    final earnedXp = config.enableXp
        ? (correctCount * config.xpPerCorrectAnswer) +
            (scorePercent >= config.passingPercentage
                ? config.completionBonusXp
                : 10)
        : 0;

    if (earnedXp > 0) {
      _awardXp(earnedXp);
    }
    _totalTimeSpentSeconds += durationSeconds;

    final prevBest = _bestQuizScorePercent[assessmentId] ?? 0;
    if (scorePercent > prevBest) {
      _bestQuizScorePercent[assessmentId] = scorePercent;
    }

    if (scorePercent >= config.passingPercentage) {
      _completedLessonIds.add(assessmentId);
      if (markChapterCompleted) {
        _completedChapterIds.add(chapterId);
        _checkCourseCompletion(courseId);
      }
    }

    final record = QuizAttemptRecord(
      attemptId: resolvedAttemptId,
      courseId: courseId,
      chapterId: chapterId,
      assessmentId: assessmentId,
      assessmentTitle: assessmentTitle,
      correctCount: correctCount,
      totalQuestions: totalQuestions,
      scorePercent: scorePercent,
      xpEarned: earnedXp,
      durationSeconds: durationSeconds,
      completedAt: DateTime.now(),
    );

    _quizAttempts.insert(0, record);
    if (_quizAttempts.length > 50) {
      _quizAttempts.removeRange(50, _quizAttempts.length);
    }

    _interruptedSession = null;
    await _persistState();
    notifyListeners();
    return record;
  }

  Future<void> submitSubjectiveForReview({
    required String courseId,
    required String assessmentId,
    required QuizQuestion question,
    required String learnerAnswer,
  }) async {
    if (learnerAnswer.trim().isEmpty) return;
    final learnerName = AccountService.instance.account.displayName;
    final sub = SubjectiveSubmission(
      id: 'sub_${DateTime.now().millisecondsSinceEpoch}_${question.id}',
      courseId: courseId,
      assessmentId: assessmentId,
      questionId: question.id,
      questionText: question.question,
      learnerName: learnerName,
      learnerAnswer: learnerAnswer.trim(),
      sampleAnswer: question.sampleAnswer,
      submittedAt: DateTime.now(),
    );
    _subjectiveQueue.insert(0, sub);
    await _persistState();
    notifyListeners();
  }

  Future<void> gradeSubjectiveSubmission({
    required String submissionId,
    required bool approved,
    required int awardedPoints,
    String? feedback,
  }) async {
    _requireManagePermission('grade subjective answers');
    final idx = _subjectiveQueue.indexWhere((s) => s.id == submissionId);
    if (idx < 0) return;
    _subjectiveQueue[idx] = _subjectiveQueue[idx].copyWith(
      status: approved ? 'approved' : 'needs_revision',
      awardedPoints: awardedPoints,
      instructorFeedback: feedback,
    );
    if (approved && awardedPoints > 0) {
      _awardXp(awardedPoints);
    }
    await _persistState();
    notifyListeners();
  }

  // ── Course & Content Management (Section 10) ──

  Future<void> createOrUpdateCourse(LearningTopic course) async {
    _requireManagePermission('create or edit courses');
    await upsertCourse(course);
  }

  /// Registers or updates a course from BTX Studio / Importer (available to all learners).
  Future<void> upsertCourse(LearningTopic course) async {
    if (_deletedCourseIds.remove(course.id)) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setStringList(
          _deletedCoursesPrefsKey,
          _deletedCourseIds.toList(),
        );
      } catch (_) {}
    }
    final idx = _allCourses.indexWhere((c) => c.id == course.id);
    if (idx >= 0) {
      _allCourses[idx] = course;
    } else {
      _allCourses.insert(0, course);
      _enrolledCourseIds.add(course.id);
    }
    if (course.category.trim().isNotEmpty &&
        !_customCategories.contains(course.category.trim())) {
      _customCategories.add(course.category.trim());
    }
    await BtxPackageService.saveInstalledCourse(course);
    await _persistState();
    notifyListeners();
  }

  /// Merges [incoming] chapters & questions into an existing course with
  /// [targetCourseId] (when manually chosen by the user) or matching
  /// `courseCode` / `id`, or inserts it as a new course if no match exists.
  Future<LearningTopic> mergeOrUpsertCourse(
    LearningTopic incoming, {
    String? targetCourseId,
  }) async {
    String normCode(String s) =>
        s.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    String normTitle(String s) => s
        .toLowerCase()
        .replaceAll(RegExp(r'\b(chapter|bab|lecture|part|topic)\s*\d+\b'), '')
        .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
        .trim();

    final inCode = normCode(incoming.courseCode);
    final inTitle = normTitle(incoming.title);
    final existingIdx = targetCourseId != null
        ? _allCourses.indexWhere((c) => c.id == targetCourseId)
        : _allCourses.indexWhere((c) {
            if (c.id == incoming.id) return true;
            final cCode = normCode(c.courseCode);
            if (inCode.isNotEmpty &&
                inCode != 'BTX101' &&
                cCode.isNotEmpty &&
                cCode == inCode) {
              return true;
            }
            final cTitle = normTitle(c.title);
            if (inTitle.length >= 6 && cTitle.isNotEmpty && cTitle == inTitle) {
              return true;
            }
            return false;
          });

    if (existingIdx < 0) {
      await upsertCourse(incoming);
      return incoming;
    }

    final existing = _allCourses[existingIdx];
    final mergedChapters = List<LearnChapter>.from(existing.effectiveChapters);
    for (final newCh in incoming.effectiveChapters) {
      final matchIdx = mergedChapters.indexWhere(
        (ch) => ch.id == newCh.id || ch.number == newCh.number,
      );
      if (matchIdx >= 0) {
        final oldCh = mergedChapters[matchIdx];
        final isSameTitle = oldCh.title.trim().toLowerCase() ==
            newCh.title.trim().toLowerCase();
        if (!isSameTitle) {
          // Different chapter content colliding on chapterNumber (e.g. Chapter 2 PDF
          // mistakenly numbered as 1): append as next chapter instead of overwriting!
          final nextNum = mergedChapters.isEmpty
              ? 1
              : (mergedChapters
                      .map((c) => c.number)
                      .reduce((a, b) => a > b ? a : b) +
                  1);
          mergedChapters.add(newCh.copyWith(
            id: '${newCh.id}_ch$nextNum',
            number: nextNum,
          ));
          continue;
        }
        // Merge assessments & notes if same chapter, keeping existing + new
        final mergedAssessments = <LearnQuizAssessment>[
          ...oldCh.assessments,
        ];
        for (final a in newCh.assessments) {
          final aIdx = mergedAssessments.indexWhere((x) => x.id == a.id);
          if (aIdx >= 0) {
            mergedAssessments[aIdx] = a;
          } else {
            mergedAssessments.add(a);
          }
        }
        mergedChapters[matchIdx] = newCh.copyWith(
          assessments: mergedAssessments,
          noteBlocks: newCh.noteBlocks.isNotEmpty
              ? newCh.noteBlocks
              : oldCh.noteBlocks,
          cheatsheet: newCh.cheatsheet.isNotEmpty
              ? newCh.cheatsheet
              : oldCh.cheatsheet,
          subtopics:
              newCh.subtopics.isNotEmpty ? newCh.subtopics : oldCh.subtopics,
        );
      } else {
        mergedChapters.add(newCh);
      }
    }
    mergedChapters.sort((a, b) => a.number.compareTo(b.number));

    final mergedQuestions = <QuizQuestion>[...existing.questions];
    final seenQIds = mergedQuestions.map((q) => q.id).toSet();
    for (final q in incoming.questions) {
      if (seenQIds.add(q.id)) {
        mergedQuestions.add(q);
      }
    }

    final mergedKeyNotes = <String>[...existing.keyNotes];
    for (final n in incoming.keyNotes) {
      if (!mergedKeyNotes.contains(n)) mergedKeyNotes.add(n);
    }

    final mergedSources = <LearnResourceItem>[...existing.sourceMaterials];
    final seenSrcIds = mergedSources.map((s) => s.id).toSet();
    for (final s in incoming.sourceMaterials) {
      if (seenSrcIds.add(s.id)) mergedSources.add(s);
    }

    final merged = existing.copyWithMeta(
      chapters: mergedChapters,
      questions: mergedQuestions,
      keyNotes: mergedKeyNotes,
      sourceMaterials: mergedSources,
    );
    await upsertCourse(merged);
    return merged;
  }

  /// Attaches original lecture files (Slides, PDFs, Images, Docs) to a subject
  /// so both learners and lecturers can view/manage reference materials anytime.
  Future<LearningTopic?> attachSourceMaterials(
    String courseId,
    List<LearnResourceItem> newItems,
  ) async {
    final course = getCourseById(courseId);
    if (course == null || newItems.isEmpty) return course;
    final updatedList = [...course.sourceMaterials, ...newItems];
    final updated = course.copyWithMeta(sourceMaterials: updatedList);
    await upsertCourse(updated);
    return updated;
  }

  /// Removes an attached original file from a subject's source library.
  Future<LearningTopic?> removeSourceMaterial(
    String courseId,
    String resourceId,
  ) async {
    final course = getCourseById(courseId);
    if (course == null) return null;
    final updatedList =
        course.sourceMaterials.where((m) => m.id != resourceId).toList();
    final updated = course.copyWithMeta(sourceMaterials: updatedList);
    await upsertCourse(updated);
    return updated;
  }

  Future<LearningTopic> duplicateCourse(String courseId) async {
    _requireManagePermission('duplicate courses');
    final orig = getCourseById(courseId);
    if (orig == null) {
      throw StateError('Course not found: $courseId');
    }
    final copyId = '${orig.id}_copy_${DateTime.now().millisecondsSinceEpoch}';
    final duplicated = orig.copyWithMeta(
      id: copyId,
      title: '${orig.title} (Copy)',
      visibility: LearnCourseVisibility.active,
      clearDeletedAt: true,
    );
    _allCourses.insert(0, duplicated);
    await _persistState();
    notifyListeners();
    return duplicated;
  }

  Future<void> setCourseVisibility(
    String courseId,
    LearnCourseVisibility visibility,
  ) async {
    _requireManagePermission('change course visibility');
    final idx = _allCourses.indexWhere((c) => c.id == courseId);
    if (idx < 0) return;
    _allCourses[idx] = _allCourses[idx].copyWithMeta(
      visibility: visibility,
      deletedAt: visibility == LearnCourseVisibility.recentlyDeleted
          ? DateTime.now()
          : null,
      clearDeletedAt: visibility != LearnCourseVisibility.recentlyDeleted,
    );
    await _persistState();
    notifyListeners();
  }

  Future<void> moveCourseToCategory(String courseId, String newCategory) async {
    _requireManagePermission('move courses');
    final idx = _allCourses.indexWhere((c) => c.id == courseId);
    if (idx < 0) return;
    final cleanCat = newCategory.trim();
    if (cleanCat.isEmpty) return;
    if (!_customCategories.contains(cleanCat)) {
      _customCategories.add(cleanCat);
    }
    _allCourses[idx] = _allCourses[idx].copyWithMeta(category: cleanCat);
    await _persistState();
    notifyListeners();
  }

  Future<void> permanentlyDeleteCourse(
    String courseId, {
    bool allowUserOwnedBtx = false,
  }) async {
    if (!allowUserOwnedBtx && !_currentRole.canDeleteOrRestore) {
      throw StateError(
        'Permission denied: Only Instructors or Administrators can permanently delete courses.',
      );
    }
    _deletedCourseIds.add(courseId);
    _allCourses.removeWhere((c) => c.id == courseId);
    _enrolledCourseIds.remove(courseId);
    _recentlyAccessedCourseIds.remove(courseId);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _deletedCoursesPrefsKey,
        _deletedCourseIds.toList(),
      );
    } catch (_) {}
    await _persistState();
    notifyListeners();
  }

  Future<void> addCategory(String categoryName) async {
    _requireManagePermission('manage categories');
    final trimmed = categoryName.trim();
    if (trimmed.isEmpty || _customCategories.contains(trimmed)) return;
    _customCategories.add(trimmed);
    await _persistState();
    notifyListeners();
  }

  Future<void> addOrUpdateChapter(String courseId, LearnChapter chapter) async {
    _requireManagePermission('manage chapters');
    final course = getCourseById(courseId);
    if (course == null) return;
    final chapters = List<LearnChapter>.from(course.effectiveChapters);
    final idx = chapters.indexWhere((ch) => ch.id == chapter.id);
    if (idx >= 0) {
      chapters[idx] = chapter;
    } else {
      chapters.add(chapter);
    }
    await createOrUpdateCourse(course.copyWithMeta(chapters: chapters));
  }

  Future<void> reorderChapters(
      String courseId, int oldIndex, int newIndex) async {
    _requireManagePermission('reorder chapters');
    final course = getCourseById(courseId);
    if (course == null) return;
    final chapters = List<LearnChapter>.from(course.effectiveChapters);
    if (oldIndex < 0 || oldIndex >= chapters.length) return;
    if (newIndex > oldIndex) newIndex -= 1;
    final moved = chapters.removeAt(oldIndex);
    chapters.insert(newIndex.clamp(0, chapters.length), moved);
    final renumbered = <LearnChapter>[];
    for (int i = 0; i < chapters.length; i++) {
      renumbered.add(chapters[i].copyWith(number: i + 1));
    }
    await createOrUpdateCourse(course.copyWithMeta(chapters: renumbered));
  }

  Future<void> duplicateChapter(String courseId, String chapterId) async {
    _requireManagePermission('duplicate chapters');
    final course = getCourseById(courseId);
    if (course == null) return;
    final chapters = List<LearnChapter>.from(course.effectiveChapters);
    final idx = chapters.indexWhere((c) => c.id == chapterId);
    if (idx < 0) return;
    final orig = chapters[idx];
    final copy = orig.copyWith(
      id: '${orig.id}_copy_${DateTime.now().millisecondsSinceEpoch}',
      number: chapters.length + 1,
      title: '${orig.title} (Copy)',
    );
    chapters.add(copy);
    await createOrUpdateCourse(course.copyWithMeta(chapters: chapters));
  }

  Future<void> deleteChapter(String courseId, String chapterId) async {
    _requireManagePermission('delete chapters');
    final course = getCourseById(courseId);
    if (course == null) return;
    final chapters = List<LearnChapter>.from(course.effectiveChapters)
      ..removeWhere((c) => c.id == chapterId);
    await createOrUpdateCourse(course.copyWithMeta(chapters: chapters));
  }

  Future<void> reloadCoursesFromStorage() async {
    await _loadFromLocalPrefs();
    notifyListeners();
  }

  Future<void> setSoundEnabled(bool value) async {
    _soundEnabled = value;
    await _persistState();
    notifyListeners();
  }

  Future<void> setHeartsEnabled(bool value) async {
    _heartsEnabled = value;
    await _persistState();
    notifyListeners();
  }

  Future<void> setNotificationsEnabled(bool value) async {
    _notificationsEnabled = value;
    await _persistState();
    notifyListeners();
  }

  Future<void> setPreferredLanguage(LearnLanguage lang) async {
    if (_preferredLanguage == lang) return;
    _preferredLanguage = lang;
    await _persistState();
    notifyListeners();
  }

  Future<void> setExplanationLevel(LearnExplanationLevel level) async {
    if (_explanationLevel == level) return;
    _explanationLevel = level;
    await _persistState();
    notifyListeners();
  }

  Future<void> setTextScalePreset(LearnTextScalePreset preset) async {
    if (_textScalePreset == preset) return;
    _textScalePreset = preset;
    await _persistState();
    notifyListeners();
  }

  Future<void> markLearnIntroSeen() async {
    if (_hasSeenLearnIntro) return;
    _hasSeenLearnIntro = true;
    await _persistState();
    notifyListeners();
  }

  Future<void> recordMistake(String questionId) async {
    _mistakeQuestionIds.add(questionId);
    await _persistState();
    notifyListeners();
  }

  Future<void> clearMistake(String questionId) async {
    if (_mistakeQuestionIds.remove(questionId)) {
      await _persistState();
      notifyListeners();
    }
  }

  List<QuizQuestion> getMistakeQuestions() {
    final result = <QuizQuestion>[];
    final seen = <String>{};
    for (final course in activeCourses) {
      for (final q in course.questions) {
        if (_mistakeQuestionIds.contains(q.id) && seen.add(q.id)) {
          result.add(q);
        }
      }
      for (final ch in course.effectiveChapters) {
        for (final a in ch.assessments) {
          for (final q in a.questions) {
            if (_mistakeQuestionIds.contains(q.id) && seen.add(q.id)) {
              result.add(q);
            }
          }
        }
      }
    }
    return result;
  }

  Future<void> toggleOfflineCourse(String courseId) async {
    if (_offlineCourseIds.contains(courseId)) {
      _offlineCourseIds.remove(courseId);
    } else {
      _offlineCourseIds.add(courseId);
    }
    await _persistState();
    notifyListeners();
  }

  Future<bool> claimQuestReward(String questId, int rewardXp) async {
    if (_claimedQuestIds.contains(questId)) return false;
    _claimedQuestIds.add(questId);
    _awardXp(rewardXp);
    await _persistState();
    notifyListeners();
    return true;
  }

  // ── Cloud Sync via Dedicated eLearning Cloudflare Gateway (`6002-30-90/5193048276`) ──
  // Completely independent of user's personal CloudeX Cloud storage & HF token.

  Future<bool> syncProgressWithCloud({
    String generalRepoId = '',
    String hfToken = '',
  }) async {
    final cloudexId = AccountService.instance.account.cloudexId.trim();
    if (cloudexId.isEmpty) {
      return false;
    }
    _isSyncing = true;
    _lastError = null;
    notifyListeners();

    try {
      final gw = BackendGatewayService.instance;
      await gw.ensureInitialized();
      final base = gw.cloudflareWorkerUrl.replaceAll(RegExp(r'/+$'), '');
      final headers = <String, String>{
        'Content-Type': 'application/json',
        'X-CloudeX-Id': cloudexId,
      };
      final idToken = gw.firebaseIdToken;
      if (idToken != null && idToken.isNotEmpty) {
        headers['Authorization'] = 'Bearer $idToken';
      }

      final statePayload = jsonEncode({
        'cloudexId': cloudexId,
        'updatedAt': DateTime.now().toIso8601String(),
        'state': _toStateJson(),
      });
      final payloadHash = sha256.convert(utf8.encode(statePayload)).toString();

      final prefs = await SharedPreferences.getInstance();
      final lastHash = prefs.getString(_syncHashPrefsKey);

      if (lastHash == payloadHash) {
        _isSyncing = false;
        notifyListeners();
        return true;
      }

      // Check if remote eLearning progress has higher XP/streak first
      try {
        final getRes = await http
            .get(
              Uri.parse(
                  '$base/api/learn/progress?userId=${Uri.encodeQueryComponent(cloudexId)}'),
              headers: headers,
            )
            .timeout(const Duration(seconds: 12));
        if (getRes.statusCode == 200) {
          final remoteBody = jsonDecode(getRes.body);
          final remoteData =
              remoteBody is Map ? remoteBody['data'] : null;
          final remoteState =
              remoteData is Map ? remoteData['state'] : null;
          if (remoteState is Map) {
            final stateMap = Map<String, dynamic>.from(remoteState);
            final remoteXp = (stateMap['totalXp'] as num?)?.toInt() ?? 0;
            final remoteStreak = (stateMap['streakDays'] as num?)?.toInt() ?? 0;
            final localIsFresh =
                _totalXp == 0 && _quizAttempts.isEmpty && _streakDays == 0;
            if (remoteXp > _totalXp ||
                (localIsFresh && (remoteXp > 0 || remoteStreak > 0))) {
              _applyStateJson(stateMap);
            }
          }
        }
      } catch (_) {}

      final mergedState = _toStateJson();
      final mergedPayload = jsonEncode({
        'userId': cloudexId,
        'updatedAt': DateTime.now().toIso8601String(),
        'state': mergedState,
      });

      final postRes = await http
          .post(
            Uri.parse('$base/api/learn/progress'),
            headers: headers,
            body: mergedPayload,
          )
          .timeout(const Duration(seconds: 15));
      final ok = postRes.statusCode == 200;
      if (ok) {
        final newHash = sha256.convert(utf8.encode(jsonEncode({
          'cloudexId': cloudexId,
          'updatedAt': DateTime.now().toIso8601String(),
          'state': mergedState,
        }))).toString();
        await prefs.setString(_syncHashPrefsKey, newHash);
      }
      await _persistState();
      _isSyncing = false;
      notifyListeners();
      return ok;
    } catch (e) {
      _lastError = e.toString();
      _isSyncing = false;
      notifyListeners();
      return false;
    }
  }

  // ── Web Portal Course & Shared Quiz Sync (bytex.work / cloudex.bytex.work) ──

  /// Fetches courses from the CloudeX Server / Hugging Face Learn dataset and
  /// treats the server catalog as authoritative: adds/updates changed courses
  /// and automatically removes server-managed courses that were deleted remotely.
  Future<int> syncWebPortalCourses() async {
    try {
      const baseUrl = BackendGatewayService.defaultWorkerUrl;
      final indexResp = await http
          .get(Uri.parse('$baseUrl/api/learn/courses'))
          .timeout(const Duration(seconds: 10));
      if (indexResp.statusCode != 200) return 0;

      final indexJson = jsonDecode(indexResp.body) as Map<String, dynamic>;
      if (indexJson['ok'] != true) return 0;
      final entries = indexJson['courses'] as List<dynamic>? ?? const [];

      final prefs = await SharedPreferences.getInstance();
      final prevServerIds =
          (prefs.getStringList(_serverSyncedIdsPrefsKey) ?? const []).toSet();
      final rawUpdated = prefs.getString(_serverUpdatedAtPrefsKey);
      final updatedAtMap = <String, String>{};
      if (rawUpdated != null && rawUpdated.isNotEmpty) {
        try {
          final decoded = jsonDecode(rawUpdated);
          if (decoded is Map) {
            decoded.forEach((k, v) {
              updatedAtMap[k.toString()] = v?.toString() ?? '';
            });
          }
        } catch (_) {}
      }

      final remoteIds = <String>{};
      int syncedCount = 0;
      for (final item in entries) {
        if (item is! Map) continue;
        final id = (item['id'] ?? '').toString().trim();
        if (id.isEmpty) continue;
        remoteIds.add(id);
        if (_deletedCourseIds.contains(id)) continue;

        final remoteUpdatedAt = (item['updatedAt'] ?? '').toString().trim();
        final existsLocally = getCourseById(id) != null;
        if (existsLocally &&
            remoteUpdatedAt.isNotEmpty &&
            updatedAtMap[id] == remoteUpdatedAt) {
          continue;
        }

        try {
          final courseResp = await http
              .get(Uri.parse(
                  '$baseUrl/api/learn/course?id=${Uri.encodeQueryComponent(id)}'))
              .timeout(const Duration(seconds: 12));
          if (courseResp.statusCode != 200) continue;
          final body = jsonDecode(courseResp.body) as Map<String, dynamic>;
          final rawCourse = body['course'];
          if (rawCourse is! Map<String, dynamic>) continue;

          final parsed = BtxPackageService.parseWebCourseJson(rawCourse);
          await upsertCourse(parsed);
          if (remoteUpdatedAt.isNotEmpty) {
            updatedAtMap[id] = remoteUpdatedAt;
          }
          syncedCount++;
        } catch (_) {}
      }

      // Reconcile deletions: if a server-managed course was removed from
      // Hugging Face / Web Portal, remove it locally too (keep local .btx packages).
      final installedBtxIds = (await BtxPackageService.getInstalledCourses())
          .map((c) => c.id)
          .toSet();
      final managedSet = <String>{...prevServerIds, ..._sem1CoreIds};
      final beforeLen = _allCourses.length;
      _allCourses.removeWhere(
        (c) =>
            managedSet.contains(c.id) &&
            !remoteIds.contains(c.id) &&
            !installedBtxIds.contains(c.id),
      );
      final removedAny = _allCourses.length != beforeLen;

      await prefs.setStringList(_serverSyncedIdsPrefsKey, remoteIds.toList());
      await prefs.setString(_serverUpdatedAtPrefsKey, jsonEncode(updatedAtMap));
      if (removedAny) {
        await _persistState();
        notifyListeners();
      }

      return syncedCount;
    } catch (_) {
      return 0;
    }
  }

  /// Fetches a shared quiz created on the CloudeX Web Portal (`bytex.work/quiz/<id>`)
  /// so learners can take it directly inside the native app quiz engine.
  Future<({LearningTopic course, LearnChapter chapter, LearnQuizAssessment quiz})?>
      fetchSharedWebQuiz(String shareIdOrUrl) async {
    final trimmed = shareIdOrUrl.trim();
    if (trimmed.isEmpty) return null;
    final match = RegExp(r'([a-zA-Z0-9_-]+)$').firstMatch(trimmed);
    final shareId = match?.group(1) ?? trimmed;

    final baseUrl = BackendGatewayService.defaultWorkerUrl;
    final resp = await http
        .get(Uri.parse(
            '$baseUrl/api/learn/share-quiz?id=${Uri.encodeQueryComponent(shareId)}'))
        .timeout(const Duration(seconds: 12));
    if (resp.statusCode != 200) return null;
    final body = jsonDecode(resp.body) as Map<String, dynamic>;
    if (body['ok'] != true || body['quiz'] is! Map<String, dynamic>) {
      return null;
    }
    final quizMap = body['quiz'] as Map<String, dynamic>;
    final title = quizMap['title'] ?? 'Shared CloudeX Quiz';
    final questions = quizMap['questions'] as List<dynamic>? ?? const [];

    final syntheticCourse = BtxPackageService.parseWebCourseJson({
      'id': 'web_shared_$shareId',
      'courseCode': 'WEB-QUIZ',
      'title': title,
      'description': quizMap['courseTitle'] ?? 'Shared Web Quiz',
      'category': 'Shared Quiz',
      'chapters': [
        {
          'id': 'ch_shared_$shareId',
          'number': 1,
          'title': title,
          'quizzes': [
            {
              'id': 'qz_$shareId',
              'title': title,
              'questions': questions,
            }
          ],
        }
      ],
    });
    if (syntheticCourse.chapters.isEmpty ||
        syntheticCourse.chapters.first.assessments.isEmpty) {
      return null;
    }
    final chapter = syntheticCourse.chapters.first;
    final quiz = chapter.assessments.first;
    return (course: syntheticCourse, chapter: chapter, quiz: quiz);
  }

  // ── ADAPTIVE PRACTICE ENGINE & LECTURER CLOUD DIAGNOSTICS ─────────────────
  static const String _weakTopicsStorageKey = 'cloudex_learn_weak_topics_v1';

  /// Records student weak subtopics, confidence ratings, confusion notes, or
  /// peer reviews locally (driving adaptive quiz ordering) AND syncs them to
  /// the CloudeX Cloud Lecturer Diagnostics endpoint.
  Future<void> recordStudentDiagnostics({
    required String courseId,
    required String chapterId,
    required String questionType,
    List<String> weakSubtopics = const [],
    Map<String, int>? confidenceRatings,
    int? confidenceLevel,
    String? confusionNote,
    Map<String, dynamic>? peerReview,
    String? studentId,
    String? studentEmail,
  }) async {
    // 1. Update local adaptive weights in SharedPreferences
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_weakTopicsStorageKey);
      final Map<String, dynamic> all =
          raw != null && raw.isNotEmpty ? jsonDecode(raw) as Map<String, dynamic> : {};
      final courseMap = Map<String, dynamic>.from(
        (all[courseId] as Map?)?.map((k, v) => MapEntry(k.toString(), v)) ?? {},
      );
      for (final topic in weakSubtopics) {
        final key = topic.trim();
        if (key.isEmpty) continue;
        final prev = (courseMap[key] as num?)?.toInt() ?? 0;
        courseMap[key] = (prev + 2).clamp(1, 20);
      }
      if (confidenceRatings != null) {
        for (final entry in confidenceRatings.entries) {
          final key = entry.key.trim();
          if (key.isEmpty) continue;
          if (entry.value <= 2) {
            final prev = (courseMap[key] as num?)?.toInt() ?? 0;
            courseMap[key] = (prev + (3 - entry.value)).clamp(1, 20);
          } else if (entry.value >= 4 && courseMap.containsKey(key)) {
            final prev = (courseMap[key] as num?)?.toInt() ?? 0;
            if (prev <= 1) {
              courseMap.remove(key);
            } else {
              courseMap[key] = prev - 1;
            }
          }
        }
      }
      all[courseId] = courseMap;
      await prefs.setString(_weakTopicsStorageKey, jsonEncode(all));
    } catch (_) {}

    // 2. Sync diagnostics to CloudeX Cloud for Lecturer Dashboard
    try {
      final baseUrl = BackendGatewayService.defaultWorkerUrl;
      await http
          .post(
            Uri.parse('$baseUrl/api/learn/student-diagnostics'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'courseId': courseId,
              'chapterId': chapterId,
              'questionType': questionType,
              'weakSubtopics': weakSubtopics,
              if (confidenceRatings != null)
                'confidenceRatings': confidenceRatings,
              if (confidenceLevel != null) 'confidenceLevel': confidenceLevel,
              if (confusionNote != null && confusionNote.trim().isNotEmpty)
                'confusionNote': confusionNote.trim(),
              if (peerReview != null) 'peerReview': peerReview,
              if (studentId != null && studentId.isNotEmpty)
                'studentId': studentId,
              if (studentEmail != null && studentEmail.isNotEmpty)
                'studentEmail': studentEmail,
              'timestamp': DateTime.now().toIso8601String(),
            }),
          )
          .timeout(const Duration(seconds: 8));
    } catch (_) {
      // Offline-safe: local adaptive profile is already saved.
    }
  }

  /// Returns weak subtopic weights for [courseId] (`subtopic -> priority weight`).
  Future<Map<String, int>> getWeakSubtopicsForCourse(String courseId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_weakTopicsStorageKey);
      if (raw == null || raw.isEmpty) return const {};
      final all = jsonDecode(raw) as Map<String, dynamic>;
      final rawCourse = all[courseId];
      if (rawCourse is! Map) return const {};
      return rawCourse.map(
        (k, v) => MapEntry(k.toString(), (v as num?)?.toInt() ?? 1),
      );
    } catch (_) {
      return const {};
    }
  }

  /// Reorders [questions] so questions matching the student's flagged weak
  /// subtopics appear first (adaptive prioritization).
  Future<List<QuizQuestion>> buildAdaptiveQuestionOrder(
    String courseId,
    List<QuizQuestion> questions,
  ) async {
    if (questions.length <= 1) return questions;
    final weakMap = await getWeakSubtopicsForCourse(courseId);
    if (weakMap.isEmpty) return questions;

    int scoreQuestion(QuizQuestion q) {
      final haystack =
          '${q.question} ${q.displayTitle ?? ""} ${q.explanation}'.toLowerCase();
      int score = 0;
      for (final entry in weakMap.entries) {
        final tokens = entry.key
            .toLowerCase()
            .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
            .split(RegExp(r'\s+'))
            .where((t) => t.length >= 4);
        for (final tok in tokens) {
          if (haystack.contains(tok)) {
            score += entry.value;
            break;
          }
        }
      }
      return score;
    }

    final indexed = questions.asMap().entries.toList();
    indexed.sort((a, b) {
      final sa = scoreQuestion(a.value);
      final sb = scoreQuestion(b.value);
      if (sb != sa) return sb.compareTo(sa);
      return a.key.compareTo(b.key);
    });
    return indexed.map((e) => e.value).toList();
  }

  /// Conflict-free max-merge between local and cloud eLearning mastery states
  /// so XP, streaks, and completed lessons/quizzes never regress across devices.
  @visibleForTesting
  static Map<String, dynamic> mergeMasteryPayloads(
    Map<String, dynamic> local,
    Map<String, dynamic> remote,
  ) {
    List<String> unionStrings(dynamic a, dynamic b) {
      final set = <String>{};
      if (a is Iterable) {
        for (final x in a) {
          final s = x.toString().trim();
          if (s.isNotEmpty) set.add(s);
        }
      }
      if (b is Iterable) {
        for (final x in b) {
          final s = x.toString().trim();
          if (s.isNotEmpty) set.add(s);
        }
      }
      return set.toList();
    }

    final localXp = (local['xp'] as num?)?.toInt() ?? 0;
    final remoteXp = (remote['xp'] as num?)?.toInt() ?? 0;
    final localStreak = (local['streakDays'] as num?)?.toInt() ?? 0;
    final remoteStreak = (remote['streakDays'] as num?)?.toInt() ?? 0;
    final localDate = (local['lastStudyDate'] ?? '').toString();
    final remoteDate = (remote['lastStudyDate'] ?? '').toString();

    return {
      'xp': localXp >= remoteXp ? localXp : remoteXp,
      'streakDays': localStreak >= remoteStreak ? localStreak : remoteStreak,
      'lastStudyDate':
          localDate.compareTo(remoteDate) >= 0 ? localDate : remoteDate,
      'completedLessonIds': unionStrings(
        local['completedLessonIds'],
        remote['completedLessonIds'],
      ),
      'completedQuizIds': unionStrings(
        local['completedQuizIds'],
        remote['completedQuizIds'],
      ),
      'mistakeQuestionIds': (local['mistakeQuestionIds'] is Iterable)
          ? (local['mistakeQuestionIds'] as Iterable)
              .map((e) => e.toString())
              .toList()
          : ((remote['mistakeQuestionIds'] is Iterable)
              ? (remote['mistakeQuestionIds'] as Iterable)
                  .map((e) => e.toString())
                  .toList()
              : <String>[]),
    };
  }

  /// Syncs per-user sharded mastery progress (`/api/learn/mastery/sync`) across devices.
  Future<bool> syncMasteryWithCloud() async {
    final account = AccountService.instance.account;
    if (!account.isSignedIn || account.cloudexId.isEmpty) return false;
    try {
      final headers = await BackendGatewayService.instance
          .authorizedHeaders(account.cloudexId);
      final baseUrl = BackendGatewayService.instance.cloudflareWorkerUrl;
      final localPayload = <String, dynamic>{
        'xp': _totalXp,
        'streakDays': _streakDays,
        'lastStudyDate': _lastStudyDateIso,
        'completedLessonIds': _completedLessonIds.toList(),
        'completedQuizIds': _bestQuizScorePercent.keys.toList(),
        'mistakeQuestionIds': _mistakeQuestionIds.toList(),
      };
      final res = await http
          .post(
            Uri.parse('$baseUrl/api/learn/mastery/sync'),
            headers: headers,
            body: jsonEncode(localPayload),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return false;
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final remote = body['mastery'];
      if (remote is! Map<String, dynamic>) return false;
      final merged = mergeMasteryPayloads(localPayload, remote);
      var changed = false;
      final nextXp = (merged['xp'] as int?) ?? _totalXp;
      if (nextXp > _totalXp) {
        _totalXp = nextXp;
        changed = true;
      }
      final nextStreak = (merged['streakDays'] as int?) ?? _streakDays;
      if (nextStreak > _streakDays) {
        _streakDays = nextStreak;
        changed = true;
      }
      for (final lid
          in (merged['completedLessonIds'] as List<String>? ?? const [])) {
        if (_completedLessonIds.add(lid)) changed = true;
      }
      if (changed) {
        await _persistState();
        notifyListeners();
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Fetches lecturer-published targeted or public remedial quizzes for this student.
  Future<List<LearnQuizAssessment>> fetchTargetedQuizzes({
    required String studentId,
    String? studentEmail,
    String? courseId,
  }) async {
    try {
      final baseUrl = BackendGatewayService.defaultWorkerUrl;
      final qp = <String, String>{
        'studentId': studentId,
        if (studentEmail != null && studentEmail.isNotEmpty)
          'email': studentEmail,
        if (courseId != null && courseId.isNotEmpty) 'courseId': courseId,
      };
      final uri = Uri.parse('$baseUrl/api/learn/targeted-quizzes')
          .replace(queryParameters: qp);
      final resp = await http.get(uri).timeout(const Duration(seconds: 10));
      if (resp.statusCode != 200) return const [];
      final body = jsonDecode(resp.body) as Map<String, dynamic>;
      if (body['ok'] != true) return const [];
      final list = body['quizzes'] as List<dynamic>? ?? const [];
      return list
          .whereType<Map<String, dynamic>>()
          .map(LearnQuizAssessment.fromJson)
          .where((q) => q.isVisibleToStudent(studentId, email: studentEmail))
          .toList();
    } catch (_) {
      return const [];
    }
  }
}

