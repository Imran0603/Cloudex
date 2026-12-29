import 'package:flutter/foundation.dart';

/// Supported game and learning modes exposed by Play Center.
enum PlayGameMode {
  dailyChallenge,
  quickDrill,
  timedSprint,
  speedBattle,
  survival,
  bossChallenge,
  randomChallenge,
  examSimulator,
  formulaChallenge,
  quizDuel,
  tournament,
}

enum PlayDifficultyFilter {
  all,
  easy,
  medium,
  hard,
}

extension PlayDifficultyFilterX on PlayDifficultyFilter {
  String get label => switch (this) {
        PlayDifficultyFilter.all => 'All Levels',
        PlayDifficultyFilter.easy => 'Easy',
        PlayDifficultyFilter.medium => 'Medium',
        PlayDifficultyFilter.hard => 'Hard',
      };

  bool matches(String rawDifficulty) {
    if (this == PlayDifficultyFilter.all) return true;
    final norm = rawDifficulty.trim().toLowerCase();
    return switch (this) {
      PlayDifficultyFilter.easy => norm == 'easy' || norm == 'basic',
      PlayDifficultyFilter.medium =>
        norm == 'medium' || norm == 'intermediate' || norm.isEmpty,
      PlayDifficultyFilter.hard =>
        norm == 'hard' || norm == 'advanced' || norm == 'expert',
      PlayDifficultyFilter.all => true,
    };
  }
}

enum PlayQuestionCategoryFilter {
  all,
  concept,
  calculation,
  labAndCode,
}

extension PlayQuestionCategoryFilterX on PlayQuestionCategoryFilter {
  String get label => switch (this) {
        PlayQuestionCategoryFilter.all => 'All Types',
        PlayQuestionCategoryFilter.concept => 'Concept',
        PlayQuestionCategoryFilter.calculation => 'Calculation',
        PlayQuestionCategoryFilter.labAndCode => 'Lab & Code',
      };
}

@immutable
class DailyChallengeConfig {
  final int questionCount;
  final String courseId; // 'all' or specific course.id
  final PlayDifficultyFilter difficulty;
  final bool timed;
  final int bonusXp;

  const DailyChallengeConfig({
    this.questionCount = 10,
    this.courseId = 'all',
    this.difficulty = PlayDifficultyFilter.all,
    this.timed = false,
    this.bonusXp = 100,
  });

  DailyChallengeConfig copyWith({
    int? questionCount,
    String? courseId,
    PlayDifficultyFilter? difficulty,
    bool? timed,
    int? bonusXp,
  }) {
    return DailyChallengeConfig(
      questionCount: questionCount ?? this.questionCount,
      courseId: courseId ?? this.courseId,
      difficulty: difficulty ?? this.difficulty,
      timed: timed ?? this.timed,
      bonusXp: bonusXp ?? this.bonusXp,
    );
  }

  Map<String, dynamic> toJson() => {
        'questionCount': questionCount,
        'courseId': courseId,
        'difficulty': difficulty.name,
        'timed': timed,
        'bonusXp': bonusXp,
      };

  factory DailyChallengeConfig.fromJson(Map<String, dynamic> json) {
    return DailyChallengeConfig(
      questionCount: (json['questionCount'] as num?)?.toInt() ?? 10,
      courseId: json['courseId']?.toString() ?? 'all',
      difficulty: PlayDifficultyFilter.values.firstWhere(
        (d) => d.name == json['difficulty']?.toString(),
        orElse: () => PlayDifficultyFilter.all,
      ),
      timed: json['timed'] == true,
      bonusXp: (json['bonusXp'] as num?)?.toInt() ?? 100,
    );
  }
}

@immutable
class DailyChallengeCompletion {
  final String dateIso; // YYYY-MM-DD
  final int scorePercent;
  final int correctCount;
  final int totalQuestions;
  final int bonusXpAwarded;
  final DateTime completedAt;

  const DailyChallengeCompletion({
    required this.dateIso,
    required this.scorePercent,
    required this.correctCount,
    required this.totalQuestions,
    required this.bonusXpAwarded,
    required this.completedAt,
  });

  Map<String, dynamic> toJson() => {
        'dateIso': dateIso,
        'scorePercent': scorePercent,
        'correctCount': correctCount,
        'totalQuestions': totalQuestions,
        'bonusXpAwarded': bonusXpAwarded,
        'completedAt': completedAt.toIso8601String(),
      };

  factory DailyChallengeCompletion.fromJson(Map<String, dynamic> json) {
    return DailyChallengeCompletion(
      dateIso: json['dateIso']?.toString() ?? '',
      scorePercent: (json['scorePercent'] as num?)?.toInt() ?? 0,
      correctCount: (json['correctCount'] as num?)?.toInt() ?? 0,
      totalQuestions: (json['totalQuestions'] as num?)?.toInt() ?? 0,
      bonusXpAwarded: (json['bonusXpAwarded'] as num?)?.toInt() ?? 0,
      completedAt: DateTime.tryParse(json['completedAt']?.toString() ?? '') ??
          DateTime.now(),
    );
  }
}

@immutable
class QuickDrillConfig {
  final int questionCount;
  final String courseId;
  final String? chapterId;
  final PlayDifficultyFilter difficulty;
  final bool timed;
  final int timeLimitSeconds;

  const QuickDrillConfig({
    this.questionCount = 5,
    this.courseId = 'all',
    this.chapterId,
    this.difficulty = PlayDifficultyFilter.all,
    this.timed = false,
    this.timeLimitSeconds = 180,
  });
}

@immutable
class TimedSprintConfig {
  final int countdownSeconds;
  final int maxQuestions;
  final String courseId;
  final PlayDifficultyFilter difficulty;

  const TimedSprintConfig({
    this.countdownSeconds = 180,
    this.maxQuestions = 12,
    this.courseId = 'all',
    this.difficulty = PlayDifficultyFilter.all,
  });
}

@immutable
class ExamSimulatorConfig {
  final int questionCount;
  final int durationMinutes;
  final int passingPercentage;
  final String courseId;

  const ExamSimulatorConfig({
    this.questionCount = 15,
    this.durationMinutes = 15,
    this.passingPercentage = 60,
    this.courseId = 'all',
  });
}

@immutable
class PlayPersonalBest {
  final int timedSprintBestScore;
  final int timedSprintBestXp;
  final int timedSprintBestSeconds;
  final int speedBattleBestScore;
  final int speedBattleBestCombo;
  final int survivalBestStreak;
  final int survivalBestScore;
  final int quickDrillBestAccuracy;
  final int bossHighestStage;
  final bool bossSlayerUnlocked;
  final int totalQuestionsAnswered;
  final int totalPlaySessions;
  final int examSessionsCompleted;
  final int duelsPlayed;
  final int duelsWon;
  final int tournamentsWon;

  const PlayPersonalBest({
    this.timedSprintBestScore = 0,
    this.timedSprintBestXp = 0,
    this.timedSprintBestSeconds = 0,
    this.speedBattleBestScore = 0,
    this.speedBattleBestCombo = 0,
    this.survivalBestStreak = 0,
    this.survivalBestScore = 0,
    this.quickDrillBestAccuracy = 0,
    this.bossHighestStage = 0,
    this.bossSlayerUnlocked = false,
    this.totalQuestionsAnswered = 0,
    this.totalPlaySessions = 0,
    this.examSessionsCompleted = 0,
    this.duelsPlayed = 0,
    this.duelsWon = 0,
    this.tournamentsWon = 0,
  });

  PlayPersonalBest copyWith({
    int? timedSprintBestScore,
    int? timedSprintBestXp,
    int? timedSprintBestSeconds,
    int? speedBattleBestScore,
    int? speedBattleBestCombo,
    int? survivalBestStreak,
    int? survivalBestScore,
    int? quickDrillBestAccuracy,
    int? bossHighestStage,
    bool? bossSlayerUnlocked,
    int? totalQuestionsAnswered,
    int? totalPlaySessions,
    int? examSessionsCompleted,
    int? duelsPlayed,
    int? duelsWon,
    int? tournamentsWon,
  }) {
    return PlayPersonalBest(
      timedSprintBestScore: timedSprintBestScore ?? this.timedSprintBestScore,
      timedSprintBestXp: timedSprintBestXp ?? this.timedSprintBestXp,
      timedSprintBestSeconds:
          timedSprintBestSeconds ?? this.timedSprintBestSeconds,
      speedBattleBestScore: speedBattleBestScore ?? this.speedBattleBestScore,
      speedBattleBestCombo: speedBattleBestCombo ?? this.speedBattleBestCombo,
      survivalBestStreak: survivalBestStreak ?? this.survivalBestStreak,
      survivalBestScore: survivalBestScore ?? this.survivalBestScore,
      quickDrillBestAccuracy:
          quickDrillBestAccuracy ?? this.quickDrillBestAccuracy,
      bossHighestStage: bossHighestStage ?? this.bossHighestStage,
      bossSlayerUnlocked: bossSlayerUnlocked ?? this.bossSlayerUnlocked,
      totalQuestionsAnswered:
          totalQuestionsAnswered ?? this.totalQuestionsAnswered,
      totalPlaySessions: totalPlaySessions ?? this.totalPlaySessions,
      examSessionsCompleted:
          examSessionsCompleted ?? this.examSessionsCompleted,
      duelsPlayed: duelsPlayed ?? this.duelsPlayed,
      duelsWon: duelsWon ?? this.duelsWon,
      tournamentsWon: tournamentsWon ?? this.tournamentsWon,
    );
  }

  Map<String, dynamic> toJson() => {
        'timedSprintBestScore': timedSprintBestScore,
        'timedSprintBestXp': timedSprintBestXp,
        'timedSprintBestSeconds': timedSprintBestSeconds,
        'speedBattleBestScore': speedBattleBestScore,
        'speedBattleBestCombo': speedBattleBestCombo,
        'survivalBestStreak': survivalBestStreak,
        'survivalBestScore': survivalBestScore,
        'quickDrillBestAccuracy': quickDrillBestAccuracy,
        'bossHighestStage': bossHighestStage,
        'bossSlayerUnlocked': bossSlayerUnlocked,
        'totalQuestionsAnswered': totalQuestionsAnswered,
        'totalPlaySessions': totalPlaySessions,
        'examSessionsCompleted': examSessionsCompleted,
        'duelsPlayed': duelsPlayed,
        'duelsWon': duelsWon,
        'tournamentsWon': tournamentsWon,
      };

  factory PlayPersonalBest.fromJson(Map<String, dynamic> json) {
    return PlayPersonalBest(
      timedSprintBestScore:
          (json['timedSprintBestScore'] as num?)?.toInt() ?? 0,
      timedSprintBestXp: (json['timedSprintBestXp'] as num?)?.toInt() ?? 0,
      timedSprintBestSeconds:
          (json['timedSprintBestSeconds'] as num?)?.toInt() ?? 0,
      speedBattleBestScore:
          (json['speedBattleBestScore'] as num?)?.toInt() ?? 0,
      speedBattleBestCombo:
          (json['speedBattleBestCombo'] as num?)?.toInt() ?? 0,
      survivalBestStreak: (json['survivalBestStreak'] as num?)?.toInt() ?? 0,
      survivalBestScore: (json['survivalBestScore'] as num?)?.toInt() ?? 0,
      quickDrillBestAccuracy:
          (json['quickDrillBestAccuracy'] as num?)?.toInt() ?? 0,
      bossHighestStage: (json['bossHighestStage'] as num?)?.toInt() ?? 0,
      bossSlayerUnlocked: json['bossSlayerUnlocked'] == true,
      totalQuestionsAnswered:
          (json['totalQuestionsAnswered'] as num?)?.toInt() ?? 0,
      totalPlaySessions: (json['totalPlaySessions'] as num?)?.toInt() ?? 0,
      examSessionsCompleted:
          (json['examSessionsCompleted'] as num?)?.toInt() ?? 0,
      duelsPlayed: (json['duelsPlayed'] as num?)?.toInt() ?? 0,
      duelsWon: (json['duelsWon'] as num?)?.toInt() ?? 0,
      tournamentsWon: (json['tournamentsWon'] as num?)?.toInt() ?? 0,
    );
  }
}

@immutable
class FlashcardReviewRecord {
  final String cardId;
  final int knownCount;
  final int needRevisionCount;
  final bool needsRevision;
  final int intervalDays;
  final DateTime? nextReviewAt;
  final DateTime updatedAt;

  const FlashcardReviewRecord({
    required this.cardId,
    this.knownCount = 0,
    this.needRevisionCount = 0,
    this.needsRevision = false,
    this.intervalDays = 1,
    this.nextReviewAt,
    required this.updatedAt,
  });

  bool get isDue =>
      needsRevision ||
      nextReviewAt == null ||
      !DateTime.now().isBefore(nextReviewAt!);

  Map<String, dynamic> toJson() => {
        'cardId': cardId,
        'knownCount': knownCount,
        'needRevisionCount': needRevisionCount,
        'needsRevision': needsRevision,
        'intervalDays': intervalDays,
        'nextReviewAt': nextReviewAt?.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory FlashcardReviewRecord.fromJson(Map<String, dynamic> json) {
    return FlashcardReviewRecord(
      cardId: json['cardId']?.toString() ?? '',
      knownCount: (json['knownCount'] as num?)?.toInt() ?? 0,
      needRevisionCount: (json['needRevisionCount'] as num?)?.toInt() ?? 0,
      needsRevision: json['needsRevision'] == true,
      intervalDays: (json['intervalDays'] as num?)?.toInt() ?? 1,
      nextReviewAt: json['nextReviewAt'] != null
          ? DateTime.tryParse(json['nextReviewAt'].toString())
          : null,
      updatedAt: DateTime.tryParse(json['updatedAt']?.toString() ?? '') ??
          DateTime.now(),
    );
  }
}

@immutable
class WeakTopicRecommendation {
  final String courseId;
  final String courseCode;
  final String courseTitle;
  final String reason;
  final int mistakeCount;
  final int avgAccuracyPercent;
  final int daysSinceLastPractice;

  const WeakTopicRecommendation({
    required this.courseId,
    required this.courseCode,
    required this.courseTitle,
    required this.reason,
    required this.mistakeCount,
    required this.avgAccuracyPercent,
    this.daysSinceLastPractice = 0,
  });
}

@immutable
class PlayAchievementBadge {
  final String id;
  final String title;
  final String description;
  final String rewardTitle;
  final bool unlocked;

  const PlayAchievementBadge({
    required this.id,
    required this.title,
    required this.description,
    required this.rewardTitle,
    required this.unlocked,
  });
}

@immutable
class PlayPublishedChallenge {
  final String id;
  final String title;
  final String courseId;
  final PlayDifficultyFilter difficulty;
  final int questionCount;
  final int bonusXp;
  final bool validated;
  final DateTime createdAt;

  const PlayPublishedChallenge({
    required this.id,
    required this.title,
    this.courseId = 'all',
    this.difficulty = PlayDifficultyFilter.all,
    this.questionCount = 10,
    this.bonusXp = 100,
    this.validated = true,
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'courseId': courseId,
        'difficulty': difficulty.name,
        'questionCount': questionCount,
        'bonusXp': bonusXp,
        'validated': validated,
        'createdAt': createdAt.toIso8601String(),
      };

  factory PlayPublishedChallenge.fromJson(Map<String, dynamic> json) {
    return PlayPublishedChallenge(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString() ?? 'Custom Challenge',
      courseId: json['courseId']?.toString() ?? 'all',
      difficulty: PlayDifficultyFilter.values.firstWhere(
        (d) => d.name == json['difficulty']?.toString(),
        orElse: () => PlayDifficultyFilter.all,
      ),
      questionCount: (json['questionCount'] as num?)?.toInt() ?? 10,
      bonusXp: (json['bonusXp'] as num?)?.toInt() ?? 100,
      validated: json['validated'] != false,
      createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? '') ??
          DateTime.now(),
    );
  }
}
