import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/quiz_learning_model.dart';
import '../play/play_engine_service.dart';
import '../play/play_game_models.dart';
import '../play/play_question_bank.dart';
import '../play/screens/play_admin_screen.dart';
import '../play/screens/play_arcade_arena_screen.dart';
import '../play/screens/play_exam_simulator_screen.dart';
import '../play/screens/play_multiplayer_screen.dart';
import '../play/screens/play_performance_screen.dart';
import '../play/screens/play_revision_hub_screen.dart';
import '../play/widgets/play_sheets.dart';
import '../services/learn_service.dart';
import '../theme/learn_design_system.dart';
import '../widgets/scientific_calculator_sheet.dart';
import 'learn_arcade_modes_screen.dart';
import 'learn_quiz_engine_screen.dart';
import 'learn_social_screens.dart';

/// CloudeX Learn — Play Center (Phase 1 Foundation).
/// Preserves existing LearnService question bank, XP, streak, and labs while
/// unifying Daily Challenge, Quick Play modes, Hands-on Lab access,
/// Study & Revision tools, and real-time Performance telemetry.
class LearnPlayScreen extends StatefulWidget {
  const LearnPlayScreen({super.key});

  @override
  State<LearnPlayScreen> createState() => _LearnPlayScreenState();
}

class _LearnPlayScreenState extends State<LearnPlayScreen> {
  final LearnService _learn = LearnService.instance;
  final PlayEngineService _play = PlayEngineService.instance;
  late final PlayQuestionBank _bank = PlayQuestionBank(_learn);

  String _selectedScopeId = 'all';
  PlayDifficultyFilter _difficultyFilter = PlayDifficultyFilter.all;
  PlayQuestionCategoryFilter _categoryFilter = PlayQuestionCategoryFilter.all;

  @override
  void initState() {
    super.initState();
    _play.ensureInitialized().then((_) {
      if (mounted) setState(() {});
    });
    _play.addListener(_onStateChanged);
    _learn.addListener(_onStateChanged);
  }

  @override
  void dispose() {
    _play.removeListener(_onStateChanged);
    _learn.removeListener(_onStateChanged);
    super.dispose();
  }

  void _onStateChanged() {
    if (mounted) setState(() {});
  }

  void _launchPlayAssessment({
    required String title,
    required PlayGameMode mode,
    required List<PlayScopedQuestion> items,
    bool timed = false,
    int timeLimitSeconds = 180,
    bool hearts = false,
    int maxHearts = 3,
    int xpPerCorrect = 15,
    int bonusXp = 40,
    int passingPercentage = 60,
    bool allowQuestionRecycle = true,
    bool preserveQuestionOrder = false,
    Future<void> Function(QuizAttemptRecord record)? onCompleted,
  }) {
    HapticFeedback.selectionClick();
    if (items.isEmpty || _learn.activeCourses.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No questions match this subject or difficulty filter.'),
        ),
      );
      return;
    }

    final first = items.first;
    final questions = items.map((e) => e.question).toList();
    Navigator.of(context)
        .push(
          LearnMotion.route(
            LearnQuizEngineScreen(
              course: first.course,
              chapter: first.chapter,
              markChapterCompletedOnPass: false,
              allowQuestionRecycle: allowQuestionRecycle,
              preserveQuestionOrder: preserveQuestionOrder,
              assessment: LearnQuizAssessment(
                id: 'play_${mode.name}_${DateTime.now().millisecondsSinceEpoch}',
                title: title,
                kind: mode == PlayGameMode.examSimulator
                    ? LearnAssessmentKind.finalExamination
                    : LearnAssessmentKind.practiceExercise,
                questions: questions,
                config: GamificationConfig(
                  enableXp: true,
                  xpPerCorrectAnswer: xpPerCorrect,
                  completionBonusXp: bonusXp,
                  enableHearts: hearts,
                  maxHearts: maxHearts,
                  enableTimer: timed,
                  timeLimitSeconds: timeLimitSeconds,
                  passingPercentage: passingPercentage,
                  randomizeQuestions: !preserveQuestionOrder,
                ),
              ),
              onQuizCompleted: (record) async {
                await _play.recordModeCompletion(mode: mode, record: record);
                if (onCompleted != null) {
                  await onCompleted(record);
                }
              },
            ),
          ),
        )
        .then((_) {
      if (mounted) setState(() {});
    });
  }

  void _startDailyChallenge(DailyChallengeConfig cfg) {
    final items = _bank.queryScopedQuestions(
      scopeId: cfg.courseId,
      difficulty: cfg.difficulty,
      limit: cfg.questionCount,
    );
    final alreadyDone = _play.isDailyChallengeCompletedToday;
    _launchPlayAssessment(
      title: 'Daily Goal Drill',
      mode: PlayGameMode.dailyChallenge,
      items: items,
      timed: cfg.timed,
      timeLimitSeconds: cfg.questionCount * 20,
      xpPerCorrect: 15,
      bonusXp: alreadyDone ? 20 : 0,
      onCompleted: (record) async {
        await _play.recordDailyChallengeResult(
          record,
          configuredBonusXp: cfg.bonusXp,
        );
      },
    );
  }

  void _openDailyConfigSheet() {
    HapticFeedback.selectionClick();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => DailyChallengeConfigSheet(
        initial: _play.dailyConfig,
        onStart: _startDailyChallenge,
      ),
    );
  }

  void _openQuickDrillSheet() {
    HapticFeedback.selectionClick();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => QuickDrillConfigSheet(
        initialCourseId: _selectedScopeId,
        initialDifficulty: _difficultyFilter,
        onStart: (cfg) {
          final items = _bank.queryScopedQuestions(
            scopeId: cfg.courseId,
            chapterId: cfg.chapterId,
            difficulty: cfg.difficulty,
            limit: cfg.questionCount,
          );
          _launchPlayAssessment(
            title: 'Quick Drill (${_bank.scopeLabel(cfg.courseId)})',
            mode: PlayGameMode.quickDrill,
            items: items,
            timed: cfg.timed,
            timeLimitSeconds: cfg.timeLimitSeconds,
            hearts: false,
            xpPerCorrect: 15,
            bonusXp: 35,
          );
        },
      ),
    );
  }

  void _openTimedSprintSheet() {
    HapticFeedback.selectionClick();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => TimedSprintConfigSheet(
        initialCourseId: _selectedScopeId,
        initialDifficulty: _difficultyFilter,
        onStart: (cfg) {
          final items = _bank.queryScopedQuestions(
            scopeId: cfg.courseId,
            difficulty: cfg.difficulty,
            limit: cfg.maxQuestions,
          );
          _launchPlayAssessment(
            title: 'Timed Sprint (${cfg.countdownSeconds ~/ 60}m)',
            mode: PlayGameMode.timedSprint,
            items: items,
            timed: true,
            timeLimitSeconds: cfg.countdownSeconds,
            allowQuestionRecycle: false,
            xpPerCorrect: 20,
            bonusXp: 60,
          );
        },
      ),
    );
  }

  void _startSurvivalMode() {
    HapticFeedback.selectionClick();
    Navigator.of(context)
        .push(
          LearnMotion.route(
            PlayArcadeArenaScreen(
              mode: PlayGameMode.survival,
              scopeId: _selectedScopeId,
              difficultyFilter: _difficultyFilter,
            ),
          ),
        )
        .then((_) {
      if (mounted) setState(() {});
    });
  }

  void _startSpeedBattle() {
    HapticFeedback.selectionClick();
    Navigator.of(context)
        .push(
          LearnMotion.route(
            PlayArcadeArenaScreen(
              mode: PlayGameMode.speedBattle,
              scopeId: _selectedScopeId,
              difficultyFilter: _difficultyFilter,
            ),
          ),
        )
        .then((_) {
      if (mounted) setState(() {});
    });
  }

  void _startBossChallenge() {
    HapticFeedback.selectionClick();
    Navigator.of(context)
        .push(
          LearnMotion.route(
            PlayArcadeArenaScreen(
              mode: PlayGameMode.bossChallenge,
              scopeId: _selectedScopeId,
              difficultyFilter: _difficultyFilter,
            ),
          ),
        )
        .then((_) {
      if (mounted) setState(() {});
    });
  }

  void _startRandomChallenge() {
    final items = _bank.queryScopedQuestions(
      scopeId: _selectedScopeId,
      difficulty: _difficultyFilter,
      category: _categoryFilter,
      shuffle: true,
      prioritizeWeakAndMistakes: true,
      limit: 10,
    );
    _launchPlayAssessment(
      title: 'Random Challenge (${_bank.scopeLabel(_selectedScopeId)})',
      mode: PlayGameMode.randomChallenge,
      items: items,
      xpPerCorrect: 18,
      bonusXp: 50,
    );
  }

  void _openExamSimulatorSheet() {
    HapticFeedback.selectionClick();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ExamSimulatorConfigSheet(
        initialCourseId: _selectedScopeId,
        onStart: (cfg) {
          Navigator.of(context)
              .push(
                LearnMotion.route(PlayExamSimulatorScreen(config: cfg)),
              )
              .then((_) {
            if (mounted) setState(() {});
          });
        },
      ),
    );
  }

  void _openRevisionHub(int tab) {
    HapticFeedback.selectionClick();
    Navigator.of(context)
        .push(
          LearnMotion.route(
            PlayRevisionHubScreen(initialTab: tab, scopeId: _selectedScopeId),
          ),
        )
        .then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final courses = _learn.activeCourses;
    final scopedQuestions = _bank.queryScopedQuestions(
      scopeId: _selectedScopeId,
      difficulty: _difficultyFilter,
      category: _categoryFilter,
      shuffle: false,
    );
    final flashcards = _bank.collectFlashcards(scopeId: _selectedScopeId);
    final mistakeCount = _learn.mistakeQuestionIds.length;
    final pb = _play.personalBest;

    final dailyCfg = _play.dailyConfig;
    final dailyPool = _bank.queryScopedQuestions(
      scopeId: dailyCfg.courseId,
      difficulty: dailyCfg.difficulty,
      shuffle: false,
    );
    final dailyGoal = _learn.dailyXpGoal <= 0 ? 100 : _learn.dailyXpGoal;
    final dailyProg = (_learn.todayXp / dailyGoal).clamp(0.0, 1.0);
    final dailyCompletedToday = _play.isDailyChallengeCompletedToday;

    final attempts = _learn.quizAttempts;
    final avgAccuracy = attempts.isEmpty
        ? null
        : (attempts.fold<int>(0, (s, a) => s + a.scorePercent) /
                attempts.length)
            .round();

    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: LearnResponsive.maxContentWidth(context),
        ),
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            18,
            10,
            18,
            c.glassSkeuoDraft ? 104 : 32,
          ),
          children: [
            // A. Header: Title + XP badge + Calculator / Streak / Ranking tiles
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Text(
                    'Play',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: LearnTypography.largeTitle(c),
                  ),
                ),
                if (_learn.currentRole.canManageCourses) ...[
                  IconButton(
                    tooltip: 'Play Admin Console',
                    icon: Icon(
                      CupertinoIcons.shield_lefthalf_fill,
                      size: 20,
                      color: c.primary,
                    ),
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      Navigator.of(context)
                          .push(LearnMotion.route(const PlayAdminScreen()))
                          .then((_) {
                        if (mounted) setState(() {});
                      });
                    },
                  ),
                ],
                InkWell(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    Navigator.of(context).push(
                      LearnMotion.route(const PlayPerformanceScreen()),
                    );
                  },
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 36),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: c.surface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: c.border),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          CupertinoIcons.bolt_fill,
                          size: 13.5,
                          color: c.primary,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          '${_learn.totalXp} XP · Lv ${_learn.levelInfo.level}',
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // 3 Action Tiles: Calculator · Streak · Ranking
            Row(
              children: [
                Expanded(
                  child: _HeaderShortcutTile(
                    icon: CupertinoIcons.plus_slash_minus,
                    label: 'Calculator',
                    c: c,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      ScientificCalculatorSheet.show(context, colors: c);
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _HeaderShortcutTile(
                    icon: CupertinoIcons.flame,
                    label: _learn.streakDays > 0
                        ? 'Streak (${_learn.streakDays}d)'
                        : 'Streak',
                    c: c,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      showModalBottomSheet<void>(
                        context: context,
                        isScrollControlled: true,
                        backgroundColor: Colors.transparent,
                        builder: (_) => const PlayStreakQuestsSheet(),
                      );
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _HeaderShortcutTile(
                    icon: CupertinoIcons.rosette,
                    label: 'Ranking',
                    c: c,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      Navigator.of(context).push(
                        LearnMotion.route(const LearnLeaderboardScreen()),
                      );
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Subject & Collection Horizontal Filter
            SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                children: [
                  _CompactFilterPill(
                    label: 'All',
                    selected: _selectedScopeId == 'all',
                    c: c,
                    onTap: () => setState(() => _selectedScopeId = 'all'),
                  ),
                  if (_learn.bookmarkedLessons.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    _CompactFilterPill(
                      label: 'Saved (${_learn.bookmarkedLessons.length})',
                      selected: _selectedScopeId == 'saved',
                      c: c,
                      onTap: () => setState(() => _selectedScopeId = 'saved'),
                    ),
                  ],
                  for (final course in courses) ...[
                    const SizedBox(width: 8),
                    _CompactFilterPill(
                      label: course.courseCode.trim().isNotEmpty
                          ? course.courseCode.trim()
                          : course.localizedTitle(_learn.langCode),
                      selected: _selectedScopeId == course.id,
                      c: c,
                      onTap: () => setState(() => _selectedScopeId = course.id),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 8),

            // Difficulty & Category Quick Filter Strip + Live Question Count
            SizedBox(
              height: 34,
              child: ListView(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                children: [
                  for (final d in PlayDifficultyFilter.values) ...[
                    _SubtleChip(
                      label: d.label,
                      selected: _difficultyFilter == d,
                      c: c,
                      onTap: () => setState(() => _difficultyFilter = d),
                    ),
                    const SizedBox(width: 6),
                  ],
                  for (final cat in PlayQuestionCategoryFilter.values)
                    if (cat != PlayQuestionCategoryFilter.all) ...[
                      _SubtleChip(
                        label: cat.label,
                        selected: _categoryFilter == cat,
                        c: c,
                        onTap: () => setState(
                          () => _categoryFilter = _categoryFilter == cat
                              ? PlayQuestionCategoryFilter.all
                              : cat,
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: c.surface,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: c.border),
                    ),
                    child: Text(
                      '${scopedQuestions.length} Qs',
                      style: TextStyle(
                        color: c.textSecondary,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // B. Daily Challenge Featured Card
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: c.border, width: 1.0),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Daily Challenge',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: dailyCompletedToday
                            ? const StatusBadge(
                                label: 'Completed Today',
                                kind: LearnStatusKind.completed,
                              )
                            : StatusBadge(
                                label: '+${dailyCfg.bonusXp} Bonus XP',
                                kind: LearnStatusKind.inProgress,
                              ),
                      ),
                      const SizedBox(width: 8),
                      InkWell(
                        onTap: _openDailyConfigSheet,
                        borderRadius: BorderRadius.circular(9),
                        child: Container(
                          width: 36,
                          height: 36,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: c.surfaceElevated,
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(color: c.border),
                          ),
                          child: Icon(
                            CupertinoIcons.slider_horizontal_3,
                            size: 16,
                            color: c.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Daily Goal Drill',
                    style: TextStyle(
                      color: c.primary,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${dailyPool.length.clamp(0, dailyCfg.questionCount)} questions · ${_bank.scopeLabel(dailyCfg.courseId)} · +${dailyCfg.bonusXp} Bonus XP',
                    style: TextStyle(
                      color: c.textSecondary,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 12),
                  AnimatedProgressBar(
                    value: dailyCompletedToday ? 1.0 : dailyProg,
                    height: 8,
                    color: dailyCompletedToday ? c.success : c.primary,
                    trackColor: c.surfaceElevated,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    dailyCompletedToday
                        ? 'Today\'s bonus claimed (+${_play.todayDailyCompletion?.bonusXpAwarded ?? dailyCfg.bonusXp} XP) · Today: ${_learn.todayXp}/$dailyGoal XP'
                        : 'Today\'s XP: ${_learn.todayXp} / $dailyGoal XP',
                    style: LearnTypography.caption(c),
                  ),
                  const SizedBox(height: 14),
                  if (dailyPool.isEmpty)
                    CloudeXSecondaryButton(
                      label: 'Configure Available Questions',
                      expand: true,
                      onPressed: _openDailyConfigSheet,
                    )
                  else
                    CloudeXPrimaryButton(
                      label: dailyCompletedToday
                          ? 'Practise Daily Drill Again'
                          : 'Start Challenge',
                      backgroundColor: c.primary,
                      foregroundColor: c.onPrimary,
                      expand: true,
                      onPressed: () => _startDailyChallenge(dailyCfg),
                    ),
                ],
              ),
            ),
            if (_play.adminChallenges.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(
                'Featured Instructor Challenges',
                style: LearnTypography.sectionTitle(c),
              ),
              const SizedBox(height: 8),
              for (final ac in _play.adminChallenges.take(3))
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: LearnSurface(
                    onTap: () {
                      final items = _bank.queryScopedQuestions(
                        scopeId: ac.courseId,
                        difficulty: ac.difficulty,
                        limit: ac.questionCount,
                      );
                      _launchPlayAssessment(
                        title: ac.title,
                        mode: PlayGameMode.quickDrill,
                        items: items,
                        timed: true,
                        timeLimitSeconds: ac.questionCount * 25,
                        xpPerCorrect: 18,
                        bonusXp: ac.bonusXp,
                      );
                    },
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          CupertinoIcons.star_fill,
                          size: 16,
                          color: c.xpGold,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                ac.title,
                                style: TextStyle(
                                  color: c.textPrimary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                '${ac.questionCount} Qs · ${ac.difficulty.label} · +${ac.bonusXp} Bonus XP',
                                style: LearnTypography.caption(c),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          CupertinoIcons.play_arrow_solid,
                          size: 16,
                          color: c.primary,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
            const SizedBox(height: 20),

            // C. Quick Play Grid (2x2 on Phone, 4 columns on Wide Tablet)
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Quick Play',
                    style: LearnTypography.sectionTitle(c),
                  ),
                ),
                InkWell(
                  onTap: _startRandomChallenge,
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    child: Text(
                      'Random Mix >',
                      style: TextStyle(
                        color: c.primary,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, constraints) {
                final cols = constraints.maxWidth >= 760 ? 4 : 2;
                final ratio = constraints.maxWidth >= 760 ? 1.35 : 1.48;
                return GridView.count(
                  crossAxisCount: cols,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: ratio,
                  children: [
                    _QuickPlayModeCard(
                      icon: CupertinoIcons.bolt_fill,
                      title: 'Quick Drill',
                      subtitle: '${scopedQuestions.length.clamp(0, 5)} questions · Custom',
                      c: c,
                      onTap: _openQuickDrillSheet,
                    ),
                    _QuickPlayModeCard(
                      icon: CupertinoIcons.timer,
                      title: 'Timed Sprint',
                      subtitle: pb.timedSprintBestScore > 0
                          ? 'Best: ${pb.timedSprintBestScore}%'
                          : 'Beat the clock',
                      c: c,
                      onTap: _openTimedSprintSheet,
                    ),
                    _QuickPlayModeCard(
                      icon: CupertinoIcons.person_2_fill,
                      title: 'Quiz Duel',
                      subtitle: '1v1 Live Arena',
                      c: c,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        Navigator.of(context)
                            .push(
                              LearnMotion.route(
                                PlayMultiplayerScreen(
                                  initialTab: 0,
                                  scopeId: _selectedScopeId,
                                ),
                              ),
                            )
                            .then((_) {
                          if (mounted) setState(() {});
                        });
                      },
                    ),
                    _QuickPlayModeCard(
                      icon: CupertinoIcons.heart_fill,
                      title: 'Survival',
                      subtitle: pb.survivalBestStreak > 0
                          ? 'Best streak: ${pb.survivalBestStreak}'
                          : 'Stay alive',
                      c: c,
                      onTap: _startSurvivalMode,
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _CompactSecondaryModePill(
                    icon: CupertinoIcons.flame_fill,
                    label: 'Speed Battle',
                    c: c,
                    onTap: _startSpeedBattle,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _CompactSecondaryModePill(
                    icon: CupertinoIcons.shield_fill,
                    label: 'Boss Challenge',
                    c: c,
                    onTap: _startBossChallenge,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _CompactSecondaryModePill(
                    icon: CupertinoIcons.flag_fill,
                    label: 'Tournaments',
                    c: c,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      Navigator.of(context).push(
                        LearnMotion.route(
                          PlayMultiplayerScreen(
                            initialTab: 1,
                            scopeId: _selectedScopeId,
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _CompactSecondaryModePill(
                    icon: CupertinoIcons.shuffle,
                    label: 'Random Mix',
                    c: c,
                    onTap: _startRandomChallenge,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _CompactSecondaryModePill(
                    icon: CupertinoIcons.gamecontroller_fill,
                    label: 'Arcade',
                    c: c,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      Navigator.of(context).push(
                        LearnMotion.route(const LearnArcadeModesScreen()),
                      );
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // D. Hands-on Lab
            Text(
              'Hands-on Lab',
              style: LearnTypography.sectionTitle(c),
            ),
            const SizedBox(height: 10),
            LearnSurface(
              onTap: () {
                HapticFeedback.selectionClick();
                showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  backgroundColor: Colors.transparent,
                  builder: (_) => const PlayInteractiveLabsSheet(),
                );
              },
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: c.surfaceElevated,
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(color: c.border),
                    ),
                    child: Icon(
                      CupertinoIcons.gear_alt_fill,
                      size: 19,
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Explore Interactive Labs',
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'Circuit · Logic · Programming · Mathematics · Physics',
                          style: LearnTypography.caption(c),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    CupertinoIcons.chevron_right,
                    size: 16,
                    color: c.textSecondary,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // E. Study & Revision
            Text(
              'Study & Revision',
              style: LearnTypography.sectionTitle(c),
            ),
            const SizedBox(height: 10),
            Container(
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: c.border),
              ),
              child: Column(
                children: [
                  _RevisionListRow(
                    title: 'Flashcards & Smart Revision',
                    badgeText: flashcards.isEmpty
                        ? null
                        : '${flashcards.length} cards',
                    icon: CupertinoIcons.rectangle_stack,
                    c: c,
                    onTap: () => _openRevisionHub(0),
                  ),
                  Divider(height: 1, color: c.divider, indent: 14, endIndent: 14),
                  _RevisionListRow(
                    title: 'Mistake Clinic',
                    badgeText:
                        mistakeCount > 0 ? '$mistakeCount queued' : null,
                    highlightBadge: mistakeCount > 0,
                    icon: CupertinoIcons.arrow_2_circlepath,
                    c: c,
                    onTap: () => _openRevisionHub(1),
                  ),
                  Divider(height: 1, color: c.divider, indent: 14, endIndent: 14),
                  _RevisionListRow(
                    title: 'Weak Topics & Smart Revision',
                    icon: CupertinoIcons.chart_bar_alt_fill,
                    c: c,
                    onTap: () => _openRevisionHub(2),
                  ),
                  Divider(height: 1, color: c.divider, indent: 14, endIndent: 14),
                  _RevisionListRow(
                    title: 'Formula Challenge',
                    icon: CupertinoIcons.function,
                    c: c,
                    onTap: () => _openRevisionHub(3),
                  ),
                  Divider(height: 1, color: c.divider, indent: 14, endIndent: 14),
                  _RevisionListRow(
                    title: 'Exam Simulator',
                    icon: CupertinoIcons.doc_checkmark,
                    c: c,
                    onTap: _openExamSimulatorSheet,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // F. My Performance (strictly real metrics)
            Row(
              children: [
                Expanded(
                  child: Text(
                    'My Performance',
                    style: LearnTypography.sectionTitle(c),
                  ),
                ),
                InkWell(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    Navigator.of(context).push(
                      LearnMotion.route(const PlayPerformanceScreen()),
                    );
                  },
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    child: Text(
                      'Analytics >',
                      style: TextStyle(
                        color: c.primary,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _PerformanceMetricCard(
                    value: '${_learn.totalXp}',
                    label: 'XP',
                    c: c,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _PerformanceMetricCard(
                    value: avgAccuracy == null ? '--' : '$avgAccuracy%',
                    label: 'Accuracy',
                    c: c,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _PerformanceMetricCard(
                    value: '${attempts.length}',
                    label: 'Quizzes',
                    c: c,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _HeaderShortcutTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final LearnColors c;
  final VoidCallback onTap;

  const _HeaderShortcutTile({
    required this.icon,
    required this.label,
    required this.c,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: c.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          constraints: const BoxConstraints(minHeight: 62),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: c.border),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 19, color: c.textPrimary),
              const SizedBox(height: 5),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: c.textPrimary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CompactFilterPill extends StatelessWidget {
  final String label;
  final bool selected;
  final LearnColors c;
  final VoidCallback onTap;

  const _CompactFilterPill({
    required this.label,
    required this.selected,
    required this.c,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? c.primary : c.surface,
      borderRadius: BorderRadius.circular(11),
      child: InkWell(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        borderRadius: BorderRadius.circular(11),
        child: Container(
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: selected ? c.primary : c.border),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: selected ? c.onPrimary : c.textPrimary,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

class _SubtleChip extends StatelessWidget {
  final String label;
  final bool selected;
  final LearnColors c;
  final VoidCallback onTap;

  const _SubtleChip({
    required this.label,
    required this.selected,
    required this.c,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? c.surfaceElevated : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: selected ? c.primary : c.border,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? c.textPrimary : c.textSecondary,
              fontSize: 11.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

class _QuickPlayModeCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final LearnColors c;
  final VoidCallback onTap;

  const _QuickPlayModeCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.c,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: c.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: c.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Icon(icon, size: 20, color: c.textPrimary),
              const SizedBox(height: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: c.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: LearnTypography.caption(c),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CompactSecondaryModePill extends StatelessWidget {
  final IconData icon;
  final String label;
  final LearnColors c;
  final VoidCallback onTap;

  const _CompactSecondaryModePill({
    required this.icon,
    required this.label,
    required this.c,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: c.surface,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: c.border),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 15, color: c.textSecondary),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RevisionListRow extends StatelessWidget {
  final String title;
  final String? badgeText;
  final bool highlightBadge;
  final IconData icon;
  final LearnColors c;
  final VoidCallback onTap;

  const _RevisionListRow({
    required this.title,
    this.badgeText,
    this.highlightBadge = false,
    required this.icon,
    required this.c,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        constraints: const BoxConstraints(minHeight: 54),
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  color: c.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (badgeText != null) ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: highlightBadge ? c.primary : c.surfaceElevated,
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(
                    color: highlightBadge ? c.primary : c.border,
                  ),
                ),
                child: Text(
                  badgeText!,
                  style: TextStyle(
                    color: highlightBadge ? c.onPrimary : c.textSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 10),
            ],
            Icon(icon, size: 18, color: c.textSecondary),
          ],
        ),
      ),
    );
  }
}

class _PerformanceMetricCard extends StatelessWidget {
  final String value;
  final String label;
  final LearnColors c;

  const _PerformanceMetricCard({
    required this.value,
    required this.label,
    required this.c,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 16),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: c.border),
      ),
      child: Column(
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: c.textPrimary,
              fontSize: 22,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: LearnTypography.caption(c),
          ),
        ],
      ),
    );
  }
}
