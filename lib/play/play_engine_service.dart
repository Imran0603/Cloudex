import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/quiz_learning_model.dart';
import '../services/learn_service.dart';
import 'play_game_models.dart';
import 'play_question_bank.dart';

/// Unified state, achievements, spaced repetition, lab completion,
/// personal records, and admin challenge coordinator for CloudeX Learn Play.
class PlayEngineService extends ChangeNotifier {
  static final PlayEngineService instance = PlayEngineService._internal();
  factory PlayEngineService() => instance;
  PlayEngineService._internal();

  static const _prefsKey = 'cloudex_learn_play_state_v1';

  bool _initialized = false;
  DailyChallengeConfig _dailyConfig = const DailyChallengeConfig();
  PlayPersonalBest _personalBest = const PlayPersonalBest();
  final Map<String, DailyChallengeCompletion> _dailyCompletions = {};
  final Map<String, FlashcardReviewRecord> _flashcardReviews = {};
  final Map<String, int> _mistakeRepeatCounts = {};
  final Set<String> _completedLabChallengeIds = {};
  final List<PlayPublishedChallenge> _adminChallenges = [];
  String _equippedTitle = 'Learner';

  bool get isInitialized => _initialized;
  DailyChallengeConfig get dailyConfig => _dailyConfig;
  PlayPersonalBest get personalBest => _personalBest;
  Set<String> get completedLabChallengeIds =>
      Set.unmodifiable(_completedLabChallengeIds);
  List<PlayPublishedChallenge> get adminChallenges =>
      List.unmodifiable(_adminChallenges);
  String get equippedTitle => _equippedTitle;
  int mistakeRepeatCount(String questionId) =>
      _mistakeRepeatCounts[questionId] ?? 1;

  @visibleForTesting
  void resetForTest() {
    _initialized = false;
    _dailyConfig = const DailyChallengeConfig();
    _personalBest = const PlayPersonalBest();
    _dailyCompletions.clear();
    _flashcardReviews.clear();
    _mistakeRepeatCounts.clear();
    _completedLabChallengeIds.clear();
    _adminChallenges.clear();
    _equippedTitle = 'Learner';
  }

  String todayIsoKey([DateTime? now]) {
    final dt = now ?? DateTime.now();
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '${dt.year}-$m-$d';
  }

  bool get isDailyChallengeCompletedToday =>
      _dailyCompletions.containsKey(todayIsoKey());

  DailyChallengeCompletion? get todayDailyCompletion =>
      _dailyCompletions[todayIsoKey()];

  FlashcardReviewRecord? flashcardRecord(String cardId) =>
      _flashcardReviews[cardId];

  int get flashcardsNeedRevisionCount =>
      _flashcardReviews.values.where((r) => r.needsRevision).length;

  int get flashcardsMasteredCount => _flashcardReviews.values
      .where((r) => !r.needsRevision && r.knownCount > 0)
      .length;

  Future<void> ensureInitialized() async {
    if (_initialized) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw != null && raw.isNotEmpty) {
        final map = jsonDecode(raw) as Map<String, dynamic>;
        if (map['dailyConfig'] is Map<String, dynamic>) {
          _dailyConfig = DailyChallengeConfig.fromJson(
            map['dailyConfig'] as Map<String, dynamic>,
          );
        }
        if (map['personalBest'] is Map<String, dynamic>) {
          _personalBest = PlayPersonalBest.fromJson(
            map['personalBest'] as Map<String, dynamic>,
          );
        }
        if (map['dailyCompletions'] is Map) {
          _dailyCompletions.clear();
          (map['dailyCompletions'] as Map).forEach((k, v) {
            if (v is Map) {
              _dailyCompletions[k.toString()] =
                  DailyChallengeCompletion.fromJson(
                Map<String, dynamic>.from(v),
              );
            }
          });
        }
        if (map['flashcardReviews'] is Map) {
          _flashcardReviews.clear();
          (map['flashcardReviews'] as Map).forEach((k, v) {
            if (v is Map) {
              _flashcardReviews[k.toString()] = FlashcardReviewRecord.fromJson(
                Map<String, dynamic>.from(v),
              );
            }
          });
        }
        if (map['mistakeRepeatCounts'] is Map) {
          _mistakeRepeatCounts.clear();
          (map['mistakeRepeatCounts'] as Map).forEach((k, v) {
            _mistakeRepeatCounts[k.toString()] = (v as num?)?.toInt() ?? 1;
          });
        }
        if (map['completedLabChallengeIds'] is List) {
          _completedLabChallengeIds
            ..clear()
            ..addAll(
              (map['completedLabChallengeIds'] as List)
                  .map((e) => e.toString()),
            );
        }
        if (map['adminChallenges'] is List) {
          _adminChallenges
            ..clear()
            ..addAll(
              (map['adminChallenges'] as List).whereType<Map>().map(
                    (e) => PlayPublishedChallenge.fromJson(
                      Map<String, dynamic>.from(e),
                    ),
                  ),
            );
        }
        _equippedTitle = map['equippedTitle']?.toString() ?? 'Learner';
      }
    } catch (_) {}
    _initialized = true;
    notifyListeners();
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonMap = {
        'dailyConfig': _dailyConfig.toJson(),
        'personalBest': _personalBest.toJson(),
        'dailyCompletions': _dailyCompletions.map(
          (k, v) => MapEntry(k, v.toJson()),
        ),
        'flashcardReviews': _flashcardReviews.map(
          (k, v) => MapEntry(k, v.toJson()),
        ),
        'mistakeRepeatCounts': _mistakeRepeatCounts,
        'completedLabChallengeIds': _completedLabChallengeIds.toList(),
        'adminChallenges': _adminChallenges.map((c) => c.toJson()).toList(),
        'equippedTitle': _equippedTitle,
      };
      await prefs.setString(_prefsKey, jsonEncode(jsonMap));
    } catch (_) {}
  }

  Future<void> updateDailyConfig(DailyChallengeConfig next) async {
    await ensureInitialized();
    _dailyConfig = next;
    await _persist();
    notifyListeners();
  }

  Future<void> incrementMistakeCount(String questionId) async {
    await ensureInitialized();
    _mistakeRepeatCounts[questionId] =
        (_mistakeRepeatCounts[questionId] ?? 0) + 1;
    await LearnService.instance.recordMistake(questionId);
    await _persist();
    notifyListeners();
  }

  Future<void> clearMistakeMastered(String questionId) async {
    await ensureInitialized();
    _mistakeRepeatCounts.remove(questionId);
    await LearnService.instance.clearMistake(questionId);
    await _persist();
    notifyListeners();
  }

  /// Evaluates all Play & Learning achievements cleanly from real records.
  List<PlayAchievementBadge> evaluateAchievements([LearnService? learnSvc]) {
    final learn = learnSvc ?? LearnService.instance;
    final pb = _personalBest;
    final totalQs = pb.totalQuestionsAnswered +
        learn.quizAttempts.fold<int>(0, (s, a) => s + a.totalQuestions);

    return [
      PlayAchievementBadge(
        id: 'ach_first_quiz',
        title: 'First Quiz',
        description: 'Complete your first academic quiz or Play drill.',
        rewardTitle: 'Apprentice',
        unlocked:
            learn.quizAttempts.isNotEmpty || pb.totalPlaySessions > 0,
      ),
      PlayAchievementBadge(
        id: 'ach_perfect_score',
        title: 'Perfect Score',
        description: 'Achieve 100% accuracy in any quiz or exam.',
        rewardTitle: 'Precision Ace',
        unlocked: learn.quizAttempts.any((a) => a.scorePercent == 100),
      ),
      PlayAchievementBadge(
        id: 'ach_100_questions',
        title: '100 Questions Completed',
        description: 'Answer 100 or more questions across Play & Subjects.',
        rewardTitle: 'Scholar Centurion',
        unlocked: totalQs >= 100,
      ),
      PlayAchievementBadge(
        id: 'ach_seven_day_streak',
        title: 'Seven-Day Streak',
        description: 'Maintain an active study streak for 7+ days.',
        rewardTitle: 'Relentless',
        unlocked: learn.streakDays >= 7,
      ),
      PlayAchievementBadge(
        id: 'ach_circuit_master',
        title: 'Circuit Master',
        description: 'Validate and solve hands-on electrical or logic labs.',
        rewardTitle: 'Lab Engineer',
        unlocked: _completedLabChallengeIds.length >= 2,
      ),
      PlayAchievementBadge(
        id: 'ach_speed_champion',
        title: 'Speed Champion',
        description: 'Score 400+ in Speed Battle or 85%+ in Timed Sprint.',
        rewardTitle: 'Speedster',
        unlocked:
            pb.speedBattleBestScore >= 400 || pb.timedSprintBestScore >= 85,
      ),
      PlayAchievementBadge(
        id: 'ach_boss_slayer',
        title: 'Boss Slayer',
        description: 'Defeat all 5 stages of the Boss Challenge.',
        rewardTitle: 'Boss Slayer',
        unlocked: pb.bossSlayerUnlocked,
      ),
      PlayAchievementBadge(
        id: 'ach_tournament_winner',
        title: 'Tournament Winner',
        description: 'Win an official Quiz Duel or Tournament.',
        rewardTitle: 'Grand Champion',
        unlocked: pb.tournamentsWon > 0 || pb.duelsWon > 0,
      ),
    ];
  }

  Future<void> equipTitle(String title) async {
    await ensureInitialized();
    _equippedTitle = title;
    await _persist();
    notifyListeners();
  }

  /// Claims a lab completion reward strictly once per unique lab challenge ID.
  Future<bool> recordLabCompletion(String challengeId, {int xp = 45}) async {
    await ensureInitialized();
    if (_completedLabChallengeIds.contains(challengeId)) {
      return false;
    }
    _completedLabChallengeIds.add(challengeId);
    await LearnService.instance.claimQuestReward('lab_$challengeId', xp);
    await _persist();
    notifyListeners();
    return true;
  }

  Future<bool> recordDailyChallengeResult(
    QuizAttemptRecord record, {
    int configuredBonusXp = 100,
  }) async {
    await ensureInitialized();
    final today = todayIsoKey();
    final alreadyClaimed = _dailyCompletions.containsKey(today);

    int bonusAwarded = 0;
    if (!alreadyClaimed && configuredBonusXp > 0 && record.totalQuestions > 0) {
      final claimed = await LearnService.instance.claimQuestReward(
        'daily_challenge_$today',
        configuredBonusXp,
      );
      if (claimed) {
        bonusAwarded = configuredBonusXp;
      }
    }

    if (!alreadyClaimed) {
      _dailyCompletions[today] = DailyChallengeCompletion(
        dateIso: today,
        scorePercent: record.scorePercent,
        correctCount: record.correctCount,
        totalQuestions: record.totalQuestions,
        bonusXpAwarded: bonusAwarded,
        completedAt: DateTime.now(),
      );
    }

    _personalBest = _personalBest.copyWith(
      totalPlaySessions: _personalBest.totalPlaySessions + 1,
      totalQuestionsAnswered:
          _personalBest.totalQuestionsAnswered + record.totalQuestions,
    );
    await _persist();
    notifyListeners();
    return bonusAwarded > 0;
  }

  Future<void> recordModeCompletion({
    required PlayGameMode mode,
    required QuizAttemptRecord record,
    int? customScore,
    int? comboOrStreak,
    int? bossStageReached,
    bool bossDefeated = false,
  }) async {
    await ensureInitialized();
    var next = _personalBest.copyWith(
      totalPlaySessions: _personalBest.totalPlaySessions + 1,
      totalQuestionsAnswered:
          _personalBest.totalQuestionsAnswered + record.totalQuestions,
    );

    switch (mode) {
      case PlayGameMode.timedSprint:
        if (record.scorePercent > next.timedSprintBestScore ||
            (record.scorePercent == next.timedSprintBestScore &&
                record.xpEarned > next.timedSprintBestXp)) {
          next = next.copyWith(
            timedSprintBestScore: record.scorePercent,
            timedSprintBestXp: record.xpEarned,
            timedSprintBestSeconds: record.durationSeconds,
          );
        }
        break;
      case PlayGameMode.speedBattle:
        final score = customScore ?? record.xpEarned;
        final combo = comboOrStreak ?? record.correctCount;
        next = next.copyWith(
          speedBattleBestScore: score > next.speedBattleBestScore
              ? score
              : next.speedBattleBestScore,
          speedBattleBestCombo: combo > next.speedBattleBestCombo
              ? combo
              : next.speedBattleBestCombo,
        );
        break;
      case PlayGameMode.survival:
        final streak = comboOrStreak ?? record.correctCount;
        final score = customScore ?? record.xpEarned;
        next = next.copyWith(
          survivalBestStreak: streak > next.survivalBestStreak
              ? streak
              : next.survivalBestStreak,
          survivalBestScore:
              score > next.survivalBestScore ? score : next.survivalBestScore,
        );
        break;
      case PlayGameMode.bossChallenge:
        final stage = bossStageReached ?? 0;
        next = next.copyWith(
          bossHighestStage:
              stage > next.bossHighestStage ? stage : next.bossHighestStage,
          bossSlayerUnlocked: next.bossSlayerUnlocked || bossDefeated,
        );
        break;
      case PlayGameMode.examSimulator:
        next = next.copyWith(
          examSessionsCompleted: next.examSessionsCompleted + 1,
        );
        break;
      case PlayGameMode.quickDrill:
      case PlayGameMode.randomChallenge:
        if (record.scorePercent > next.quickDrillBestAccuracy) {
          next = next.copyWith(quickDrillBestAccuracy: record.scorePercent);
        }
        break;
      case PlayGameMode.quizDuel:
        next = next.copyWith(
          duelsPlayed: next.duelsPlayed + 1,
          duelsWon: (customScore ?? 0) > 0 ? next.duelsWon + 1 : next.duelsWon,
        );
        break;
      case PlayGameMode.tournament:
        if ((customScore ?? 0) > 0) {
          next = next.copyWith(tournamentsWon: next.tournamentsWon + 1);
        }
        break;
      case PlayGameMode.dailyChallenge:
      case PlayGameMode.formulaChallenge:
        break;
    }

    _personalBest = next;
    await _persist();
    notifyListeners();
  }

  /// Spaced repetition scheduler (1d -> 3d -> 7d -> 14d for Known; immediate reset for Need Revision).
  Future<void> markFlashcardReview(
    String cardId, {
    required bool known,
  }) async {
    await ensureInitialized();
    final prev = _flashcardReviews[cardId];
    final prevInterval = prev?.intervalDays ?? 1;
    final nextInterval =
        known ? (prevInterval * 2).clamp(1, 30) : 1;
    final now = DateTime.now();
    _flashcardReviews[cardId] = FlashcardReviewRecord(
      cardId: cardId,
      knownCount: (prev?.knownCount ?? 0) + (known ? 1 : 0),
      needRevisionCount: (prev?.needRevisionCount ?? 0) + (known ? 0 : 1),
      needsRevision: !known,
      intervalDays: nextInterval,
      nextReviewAt: known ? now.add(Duration(days: nextInterval)) : now,
      updatedAt: now,
    );
    await _persist();
    notifyListeners();
  }

  List<PlayFlashcardItem> orderFlashcardsForRevision(
    List<PlayFlashcardItem> rawCards,
  ) {
    final items = List<PlayFlashcardItem>.from(rawCards);
    int rank(PlayFlashcardItem item) {
      final rec = _flashcardReviews[item.id];
      if (rec == null) return 1;
      if (rec.needsRevision) return 0;
      if (rec.isDue) return 1;
      return 2;
    }

    items.sort((a, b) => rank(a).compareTo(rank(b)));
    return items;
  }

  /// Authorized Admin / Instructor action to publish validated custom challenges.
  Future<void> publishAdminChallenge(PlayPublishedChallenge challenge) async {
    if (!LearnService.instance.currentRole.canManageCourses) {
      throw StateError(
        'Only Instructor or Administrator roles can publish Play challenges.',
      );
    }
    if (!challenge.validated || challenge.title.trim().isEmpty) {
      throw ArgumentError('Challenge must be validated with a non-empty title.');
    }
    await ensureInitialized();
    _adminChallenges.removeWhere((c) => c.id == challenge.id);
    _adminChallenges.insert(0, challenge);
    await _persist();
    notifyListeners();
  }

  Future<void> deleteAdminChallenge(String id) async {
    if (!LearnService.instance.currentRole.canManageCourses) {
      throw StateError('Permission denied.');
    }
    await ensureInitialized();
    _adminChallenges.removeWhere((c) => c.id == id);
    await _persist();
    notifyListeners();
  }

  /// Transparent weak-topic analysis built solely from real user activity.
  List<WeakTopicRecommendation> buildWeakTopicRecommendations([
    LearnService? learnService,
  ]) {
    final learn = learnService ?? LearnService.instance;
    final bank = PlayQuestionBank(learn);
    final mistakeGroups = bank.groupMistakesBySubject();
    final mistakeByCourse = {
      for (final g in mistakeGroups) g.course.id: g.questions.length,
    };

    final attemptsByCourse = <String, List<QuizAttemptRecord>>{};
    for (final a in learn.quizAttempts) {
      attemptsByCourse.putIfAbsent(a.courseId, () => []).add(a);
    }

    final recs = <WeakTopicRecommendation>[];
    final now = DateTime.now();

    for (final c in learn.activeCourses) {
      final mCount = mistakeByCourse[c.id] ?? 0;
      final courseAttempts = attemptsByCourse[c.id] ?? const [];
      if (mCount == 0 && courseAttempts.isEmpty) continue;

      final avgAcc = courseAttempts.isEmpty
          ? 0
          : (courseAttempts.fold<int>(0, (s, a) => s + a.scorePercent) /
                  courseAttempts.length)
              .round();
      final daysSince = courseAttempts.isEmpty
          ? 0
          : now.difference(courseAttempts.first.completedAt).inDays;

      if (mCount == 0 && avgAcc >= 80 && daysSince < 5) continue;

      final reasons = <String>[];
      if (mCount > 0) reasons.add('$mCount queued mistakes');
      if (courseAttempts.isNotEmpty && avgAcc < 80) {
        reasons.add('$avgAcc% avg accuracy');
      }
      if (daysSince >= 5) reasons.add('${daysSince}d since last review');
      if (reasons.isEmpty) continue;

      recs.add(
        WeakTopicRecommendation(
          courseId: c.id,
          courseCode:
              c.courseCode.trim().isNotEmpty ? c.courseCode.trim() : c.title,
          courseTitle: c.localizedTitle(learn.langCode),
          reason: reasons.join(' · '),
          mistakeCount: mCount,
          avgAccuracyPercent: avgAcc,
          daysSinceLastPractice: daysSince,
        ),
      );
    }

    recs.sort((a, b) {
      final cmpMistake = b.mistakeCount.compareTo(a.mistakeCount);
      if (cmpMistake != 0) return cmpMistake;
      return a.avgAccuracyPercent.compareTo(b.avgAccuracyPercent);
    });
    return recs;
  }
}
