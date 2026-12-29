import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/quiz_learning_model.dart';
import '../../screens/learn_all_quiz_sandbox_screen.dart';
import '../../screens/learn_codelab_studio_screen.dart';
import '../../screens/learn_math_labs_screen.dart';
import '../../screens/learn_simulators_screen.dart';
import '../../screens/learn_social_screens.dart';
import '../../services/learn_service.dart';
import '../../theme/learn_design_system.dart';
import '../../widgets/formatted_study_text.dart';
import '../play_engine_service.dart';
import '../play_game_models.dart';
import '../play_question_bank.dart';
import '../labs/circuit_builder_screen.dart';
import '../labs/flowchart_puzzle_screen.dart';
import '../labs/logic_gate_lab_screen.dart';
import '../screens/play_multiplayer_screen.dart';

class _PlaySheetShell extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget child;

  const _PlaySheetShell({
    required this.title,
    this.subtitle,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final bottom = MediaQuery.paddingOf(context).bottom;
    final viewInsets = MediaQuery.viewInsetsOf(context).bottom;
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.88,
      ),
      child: Material(
        color: c.surface,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          side: BorderSide(color: c.border, width: 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            18,
            14,
            18,
            bottom + viewInsets + 18,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: c.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: LearnTypography.sectionTitle(c)),
                        if (subtitle != null && subtitle!.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(subtitle!, style: LearnTypography.caption(c)),
                        ],
                      ],
                    ),
                  ),
                  _SheetCloseButton(onTap: () => Navigator.of(context).pop()),
                ],
              ),
              const SizedBox(height: 14),
              Flexible(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  child: child,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SheetCloseButton extends StatelessWidget {
  final VoidCallback onTap;
  const _SheetCloseButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    return Material(
      color: c.surfaceElevated,
      borderRadius: BorderRadius.circular(11),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(11),
        child: Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: c.border),
          ),
          child: Icon(CupertinoIcons.xmark, size: 17, color: c.textPrimary),
        ),
      ),
    );
  }
}

class _OptionChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _OptionChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    return Material(
      color: selected ? c.primary : c.surfaceElevated,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: selected ? c.primary : c.border),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? c.onPrimary : c.textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

/// Daily Challenge Configurator (question count, subject scope, difficulty, timer).
class DailyChallengeConfigSheet extends StatefulWidget {
  final DailyChallengeConfig initial;
  final void Function(DailyChallengeConfig config) onStart;

  const DailyChallengeConfigSheet({
    super.key,
    required this.initial,
    required this.onStart,
  });

  @override
  State<DailyChallengeConfigSheet> createState() =>
      _DailyChallengeConfigSheetState();
}

class _DailyChallengeConfigSheetState extends State<DailyChallengeConfigSheet> {
  late DailyChallengeConfig _cfg;
  final _learn = LearnService.instance;
  late final _bank = PlayQuestionBank(_learn);

  @override
  void initState() {
    super.initState();
    _cfg = widget.initial;
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final courses = _learn.activeCourses;
    final available = _bank.queryScopedQuestions(
      scopeId: _cfg.courseId,
      difficulty: _cfg.difficulty,
      shuffle: false,
    );
    final completedToday =
        PlayEngineService.instance.isDailyChallengeCompletedToday;

    return _PlaySheetShell(
      title: 'Daily Challenge Setup',
      subtitle: completedToday
          ? 'Bonus XP already claimed today. You can still practise.'
          : 'Finish today\'s drill once to claim +${_cfg.bonusXp} Bonus XP.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Questions', style: LearnTypography.title(c)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final count in [5, 10, 15])
                _OptionChip(
                  label: '$count Questions',
                  selected: _cfg.questionCount == count,
                  onTap: () => setState(
                    () => _cfg = _cfg.copyWith(questionCount: count),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Text('Subject Scope', style: LearnTypography.title(c)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _OptionChip(
                label: 'All Subjects',
                selected: _cfg.courseId == 'all',
                onTap: () => setState(
                  () => _cfg = _cfg.copyWith(courseId: 'all'),
                ),
              ),
              for (final course in courses)
                _OptionChip(
                  label: course.courseCode.trim().isNotEmpty
                      ? course.courseCode.trim()
                      : course.localizedTitle(_learn.langCode),
                  selected: _cfg.courseId == course.id,
                  onTap: () => setState(
                    () => _cfg = _cfg.copyWith(courseId: course.id),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Text('Difficulty', style: LearnTypography.title(c)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final d in PlayDifficultyFilter.values)
                _OptionChip(
                  label: d.label,
                  selected: _cfg.difficulty == d,
                  onTap: () => setState(
                    () => _cfg = _cfg.copyWith(difficulty: d),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            value: _cfg.timed,
            activeTrackColor: c.primary,
            title: Text(
              'Timed Challenge',
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            subtitle: Text(
              'Enable 3-minute countdown during this drill',
              style: LearnTypography.caption(c),
            ),
            onChanged: (v) => setState(() => _cfg = _cfg.copyWith(timed: v)),
          ),
          const SizedBox(height: 10),
          if (available.isEmpty)
            LearnEmptyState(
              icon: CupertinoIcons.tray,
              title: 'No matching questions',
              message:
                  'Try choosing All Subjects or All Levels to load available questions.',
              actionLabel: 'Reset Scope',
              onAction: () => setState(
                () => _cfg = const DailyChallengeConfig(),
              ),
            )
          else
            CloudeXPrimaryButton(
              label:
                  'Start Challenge (${available.length.clamp(1, _cfg.questionCount)} Qs)',
              expand: true,
              onPressed: () {
                PlayEngineService.instance.updateDailyConfig(_cfg);
                Navigator.of(context).pop();
                widget.onStart(_cfg);
              },
            ),
        ],
      ),
    );
  }
}

/// Quick Drill configurator (5/10/20 Qs, subject, topic/chapter, difficulty, timer).
class QuickDrillConfigSheet extends StatefulWidget {
  final String initialCourseId;
  final PlayDifficultyFilter initialDifficulty;
  final void Function(QuickDrillConfig config) onStart;

  const QuickDrillConfigSheet({
    super.key,
    required this.initialCourseId,
    required this.initialDifficulty,
    required this.onStart,
  });

  @override
  State<QuickDrillConfigSheet> createState() => _QuickDrillConfigSheetState();
}

class _QuickDrillConfigSheetState extends State<QuickDrillConfigSheet> {
  final _learn = LearnService.instance;
  late final _bank = PlayQuestionBank(_learn);
  int _count = 5;
  late String _courseId;
  String? _chapterId;
  late PlayDifficultyFilter _difficulty;
  bool _timed = false;

  @override
  void initState() {
    super.initState();
    _courseId = widget.initialCourseId;
    _difficulty = widget.initialDifficulty;
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final courses = _learn.activeCourses;
    final selectedCourse = _courseId != 'all' && _courseId != 'saved'
        ? _learn.getCourseById(_courseId)
        : null;
    final chapters = selectedCourse?.effectiveChapters ?? const <LearnChapter>[];
    final available = _bank.queryScopedQuestions(
      scopeId: _courseId,
      chapterId: _chapterId,
      difficulty: _difficulty,
      shuffle: false,
    );

    return _PlaySheetShell(
      title: 'Quick Drill',
      subtitle: 'Fast academic practice from the unified question bank.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Length', style: LearnTypography.title(c)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final cnt in [5, 10, 20])
                _OptionChip(
                  label: '$cnt Qs',
                  selected: _count == cnt,
                  onTap: () => setState(() => _count = cnt),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Text('Subject', style: LearnTypography.title(c)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _OptionChip(
                label: 'All Subjects',
                selected: _courseId == 'all',
                onTap: () => setState(() {
                  _courseId = 'all';
                  _chapterId = null;
                }),
              ),
              if (_learn.bookmarkedLessons.isNotEmpty)
                _OptionChip(
                  label: 'Saved',
                  selected: _courseId == 'saved',
                  onTap: () => setState(() {
                    _courseId = 'saved';
                    _chapterId = null;
                  }),
                ),
              for (final course in courses)
                _OptionChip(
                  label: course.courseCode.trim().isNotEmpty
                      ? course.courseCode.trim()
                      : course.localizedTitle(_learn.langCode),
                  selected: _courseId == course.id,
                  onTap: () => setState(() {
                    _courseId = course.id;
                    _chapterId = null;
                  }),
                ),
            ],
          ),
          if (chapters.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text('Topic / Chapter', style: LearnTypography.title(c)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _OptionChip(
                  label: 'All Topics',
                  selected: _chapterId == null,
                  onTap: () => setState(() => _chapterId = null),
                ),
                for (final ch in chapters)
                  _OptionChip(
                    label: 'Ch ${ch.number}',
                    selected: _chapterId == ch.id,
                    onTap: () => setState(() => _chapterId = ch.id),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          Text('Difficulty', style: LearnTypography.title(c)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final d in PlayDifficultyFilter.values)
                _OptionChip(
                  label: d.label,
                  selected: _difficulty == d,
                  onTap: () => setState(() => _difficulty = d),
                ),
            ],
          ),
          const SizedBox(height: 8),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            value: _timed,
            activeTrackColor: c.primary,
            title: Text(
              'Timed Mode (3 min)',
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            onChanged: (v) => setState(() => _timed = v),
          ),
          const SizedBox(height: 10),
          if (available.isEmpty)
            LearnEmptyState(
              icon: CupertinoIcons.tray,
              title: 'No questions found',
              message: 'No questions match this subject/difficulty filter.',
              actionLabel: 'Reset Filter',
              onAction: () => setState(() {
                _courseId = 'all';
                _chapterId = null;
                _difficulty = PlayDifficultyFilter.all;
              }),
            )
          else
            CloudeXPrimaryButton(
              label:
                  'Start Quick Drill (${available.length.clamp(1, _count)} Qs)',
              expand: true,
              onPressed: () {
                Navigator.of(context).pop();
                widget.onStart(
                  QuickDrillConfig(
                    questionCount: _count,
                    courseId: _courseId,
                    chapterId: _chapterId,
                    difficulty: _difficulty,
                    timed: _timed,
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

/// Timed Sprint configurator (configurable countdown + personal best tracker).
class TimedSprintConfigSheet extends StatefulWidget {
  final String initialCourseId;
  final PlayDifficultyFilter initialDifficulty;
  final void Function(TimedSprintConfig config) onStart;

  const TimedSprintConfigSheet({
    super.key,
    required this.initialCourseId,
    required this.initialDifficulty,
    required this.onStart,
  });

  @override
  State<TimedSprintConfigSheet> createState() => _TimedSprintConfigSheetState();
}

class _TimedSprintConfigSheetState extends State<TimedSprintConfigSheet> {
  int _seconds = 180;
  int _maxQuestions = 10;

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final pb = PlayEngineService.instance.personalBest;
    final available = PlayQuestionBank(LearnService.instance).queryScopedQuestions(
      scopeId: widget.initialCourseId,
      difficulty: widget.initialDifficulty,
      shuffle: false,
    );

    return _PlaySheetShell(
      title: 'Timed Sprint',
      subtitle: 'Answer accurately before the countdown hits zero.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (pb.timedSprintBestScore > 0) ...[
            LearnSurface(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  Icon(CupertinoIcons.rosette, size: 18, color: c.xpGold),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Personal Best: ${pb.timedSprintBestScore}% accuracy · ${pb.timedSprintBestXp} XP (${pb.timedSprintBestSeconds}s)',
                      style: TextStyle(
                        color: c.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],
          Text('Countdown Timer', style: LearnTypography.title(c)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final sec in [60, 120, 180, 300])
                _OptionChip(
                  label: '${sec ~/ 60} min',
                  selected: _seconds == sec,
                  onTap: () => setState(() => _seconds = sec),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Text('Questions in Sprint', style: LearnTypography.title(c)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final cnt in [8, 10, 15])
                _OptionChip(
                  label: '$cnt Qs',
                  selected: _maxQuestions == cnt,
                  onTap: () => setState(() => _maxQuestions = cnt),
                ),
            ],
          ),
          const SizedBox(height: 16),
          if (available.isEmpty)
            const LearnEmptyState(
              icon: CupertinoIcons.tray,
              title: 'No questions available',
              message: 'Select All Subjects or another difficulty in Play.',
            )
          else
            CloudeXPrimaryButton(
              label:
                  'Start Timed Sprint (${available.length.clamp(1, _maxQuestions)} Qs)',
              expand: true,
              onPressed: () {
                Navigator.of(context).pop();
                widget.onStart(
                  TimedSprintConfig(
                    countdownSeconds: _seconds,
                    maxQuestions: _maxQuestions,
                    courseId: widget.initialCourseId,
                    difficulty: widget.initialDifficulty,
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

/// Exam Simulator configurator (custom duration, question count, pass threshold).
class ExamSimulatorConfigSheet extends StatefulWidget {
  final String initialCourseId;
  final void Function(ExamSimulatorConfig config) onStart;

  const ExamSimulatorConfigSheet({
    super.key,
    required this.initialCourseId,
    required this.onStart,
  });

  @override
  State<ExamSimulatorConfigSheet> createState() =>
      _ExamSimulatorConfigSheetState();
}

class _ExamSimulatorConfigSheetState extends State<ExamSimulatorConfigSheet> {
  final _learn = LearnService.instance;
  late String _courseId;
  int _questionCount = 15;
  int _durationMinutes = 15;
  int _passingPct = 60;

  @override
  void initState() {
    super.initState();
    _courseId = widget.initialCourseId;
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final available = PlayQuestionBank(_learn).queryScopedQuestions(
      scopeId: _courseId,
      shuffle: false,
    );

    return _PlaySheetShell(
      title: 'Exam Simulator',
      subtitle: 'Formal timed environment with final score and pass report.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Exam Scope', style: LearnTypography.title(c)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _OptionChip(
                label: 'All Subjects',
                selected: _courseId == 'all',
                onTap: () => setState(() => _courseId = 'all'),
              ),
              for (final course in _learn.activeCourses)
                _OptionChip(
                  label: course.courseCode.trim().isNotEmpty
                      ? course.courseCode.trim()
                      : course.localizedTitle(_learn.langCode),
                  selected: _courseId == course.id,
                  onTap: () => setState(() => _courseId = course.id),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Text('Questions', style: LearnTypography.title(c)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final q in [10, 15, 25, 40])
                _OptionChip(
                  label: '$q Qs',
                  selected: _questionCount == q,
                  onTap: () => setState(() => _questionCount = q),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Text('Duration', style: LearnTypography.title(c)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final m in [10, 15, 30, 60])
                _OptionChip(
                  label: '$m min',
                  selected: _durationMinutes == m,
                  onTap: () => setState(() => _durationMinutes = m),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Text('Pass Threshold', style: LearnTypography.title(c)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in [50, 60, 75])
                _OptionChip(
                  label: '$p%',
                  selected: _passingPct == p,
                  onTap: () => setState(() => _passingPct = p),
                ),
            ],
          ),
          const SizedBox(height: 16),
          if (available.isEmpty)
            const LearnEmptyState(
              icon: CupertinoIcons.doc_text,
              title: 'No exam questions yet',
              message: 'Add or import a BTX course first to run Exam Simulator.',
            )
          else
            CloudeXPrimaryButton(
              label:
                  'Begin Exam (${available.length.clamp(1, _questionCount)} Qs · ${_durationMinutes}m)',
              expand: true,
              onPressed: () {
                Navigator.of(context).pop();
                widget.onStart(
                  ExamSimulatorConfig(
                    questionCount: _questionCount,
                    durationMinutes: _durationMinutes,
                    passingPercentage: _passingPct,
                    courseId: _courseId,
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

/// Streak, Level, Daily Goal & Quests sheet.
class PlayStreakQuestsSheet extends StatefulWidget {
  const PlayStreakQuestsSheet({super.key});

  @override
  State<PlayStreakQuestsSheet> createState() => _PlayStreakQuestsSheetState();
}

class _PlayStreakQuestsSheetState extends State<PlayStreakQuestsSheet> {
  final _learn = LearnService.instance;
  int _tab = 0; // 0 = Daily, 1 = Weekly

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final level = _learn.levelInfo;
    final quests = _tab == 0 ? _learn.dailyQuests : _learn.weeklyQuests;
    final pb = PlayEngineService.instance.personalBest;

    return _PlaySheetShell(
      title: 'Streak & Quests',
      subtitle:
          'Level ${level.level} · ${level.title} (${_learn.totalXp} Total XP)',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: LearnSurface(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Streak', style: LearnTypography.caption(c)),
                      const SizedBox(height: 4),
                      Text(
                        '${_learn.streakDays} days',
                        style: TextStyle(
                          color: c.streakFlame,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: LearnSurface(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Daily XP', style: LearnTypography.caption(c)),
                      const SizedBox(height: 4),
                      Text(
                        '${_learn.todayXp} / ${_learn.dailyXpGoal}',
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text('Daily XP Target', style: LearnTypography.title(c)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final goal in [50, 100, 150, 200])
                _OptionChip(
                  label: '$goal XP',
                  selected: _learn.dailyXpGoal == goal,
                  onTap: () async {
                    await _learn.setDailyXpGoal(goal);
                    if (mounted) setState(() {});
                  },
                ),
            ],
          ),
          if (pb.totalPlaySessions > 0) ...[
            const SizedBox(height: 14),
            Text('Personal Records', style: LearnTypography.title(c)),
            const SizedBox(height: 8),
            LearnSurface(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Timed Sprint Best: ${pb.timedSprintBestScore}% (${pb.timedSprintBestXp} XP)',
                    style: LearnTypography.bodyReading(c),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Survival Best Streak: ${pb.survivalBestStreak} correct in a row',
                    style: LearnTypography.bodyReading(c),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(child: Text('Missions', style: LearnTypography.title(c))),
              _OptionChip(
                label: 'Daily',
                selected: _tab == 0,
                onTap: () => setState(() => _tab = 0),
              ),
              const SizedBox(width: 6),
              _OptionChip(
                label: 'Weekly',
                selected: _tab == 1,
                onTap: () => setState(() => _tab = 1),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final q in quests)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: LearnSurface(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            q.title,
                            style: TextStyle(
                              color: c.textPrimary,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${q.current}/${q.target} · ${q.subtitle}',
                            style: LearnTypography.caption(c),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (q.isCompleted && !q.claimed)
                      CloudeXPrimaryButton(
                        label: 'Claim +${q.rewardXp}',
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        onPressed: () async {
                          await _learn.claimQuestReward(q.id, q.rewardXp);
                          if (mounted) setState(() {});
                        },
                      )
                    else
                      StatusBadge(
                        label: q.claimed ? 'Claimed' : '+${q.rewardXp} XP',
                        kind: q.claimed
                            ? LearnStatusKind.completed
                            : LearnStatusKind.inProgress,
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Hands-on Lab launcher connecting cleanly to existing real lab workspaces.
class PlayInteractiveLabsSheet extends StatelessWidget {
  const PlayInteractiveLabsSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final labs = [
      (
        icon: CupertinoIcons.bolt_circle_fill,
        title: 'Breadboard Circuit Builder & DMM',
        subtitle: 'Nodal solver, LEDs, resistors, capacitors, diodes & multimeter',
        builder: () => const CircuitBuilderLabScreen(),
      ),
      (
        icon: CupertinoIcons.square_stack_3d_up_fill,
        title: 'Logic Gate Lab',
        subtitle: 'AND, OR, NOT, NAND, NOR, XOR, XNOR + live Truth Table',
        builder: () => const LogicGateLabScreen(),
      ),
      (
        icon: CupertinoIcons.arrow_branch,
        title: 'Flowchart Puzzle Lab',
        subtitle: 'Reorder symbols, step trace variables, validate logic & hints',
        builder: () => const FlowchartPuzzleLabScreen(),
      ),
      (
        icon: CupertinoIcons.waveform_path_ecg,
        title: 'Circuit Builder & Oscilloscope',
        subtitle: 'Signal generator waveforms, Ohm\'s law & projectile physics',
        builder: () => const LearnSimulatorsScreen(initialTab: 2),
      ),
      (
        icon: CupertinoIcons.chevron_left_slash_chevron_right,
        title: 'CodeLab & Flowchart Studio',
        subtitle: 'Code ordering, variable trace, CLI terminal & Big-O lab',
        builder: () => const LearnCodeLabStudioScreen(),
      ),
      (
        icon: CupertinoIcons.function,
        title: 'Mathematics Workspace',
        subtitle: 'Complex numbers, matrices, graph plotting, vectors & units',
        builder: () => const LearnMathLabsScreen(),
      ),
      (
        icon: CupertinoIcons.lab_flask_solid,
        title: '22+ Activity Types Sandbox',
        subtitle: 'Interactive diagrams, hotspot, drag & drop & fault diagnosis',
        builder: () => const LearnAllQuizSandboxScreen(),
      ),
    ];

    return _PlaySheetShell(
      title: 'Hands-on Lab',
      subtitle: 'Interactive technical workspaces connected directly to Learn.',
      child: Column(
        children: [
          for (int i = 0; i < labs.length; i++) ...[
            Material(
              color: c.surfaceElevated,
              borderRadius: BorderRadius.circular(13),
              child: InkWell(
                borderRadius: BorderRadius.circular(13),
                onTap: () {
                  HapticFeedback.selectionClick();
                  Navigator.of(context).pop();
                  Navigator.of(context).push(
                    LearnMotion.route(labs[i].builder()),
                  );
                },
                child: Container(
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(color: c.border),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: c.surface,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: c.border),
                        ),
                        child: Icon(
                          labs[i].icon,
                          size: 19,
                          color: c.primary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              labs[i].title,
                              style: TextStyle(
                                color: c.textPrimary,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              labs[i].subtitle,
                              style: LearnTypography.caption(c),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        CupertinoIcons.chevron_right,
                        size: 16,
                        color: c.textMuted,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (i < labs.length - 1) const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }
}

/// Interactive Flashcards (Known / Need Revision) + Smart Revision Launcher.
class PlayFlashcardsRevisionSheet extends StatefulWidget {
  final String scopeId;
  final VoidCallback onLaunchSmartRevision;

  const PlayFlashcardsRevisionSheet({
    super.key,
    required this.scopeId,
    required this.onLaunchSmartRevision,
  });

  @override
  State<PlayFlashcardsRevisionSheet> createState() =>
      _PlayFlashcardsRevisionSheetState();
}

class _PlayFlashcardsRevisionSheetState
    extends State<PlayFlashcardsRevisionSheet> {
  final _play = PlayEngineService.instance;
  late List<PlayFlashcardItem> _cards;
  int _index = 0;
  bool _revealed = false;

  @override
  void initState() {
    super.initState();
    final raw =
        PlayQuestionBank(LearnService.instance).collectFlashcards(
      scopeId: widget.scopeId,
    );
    _cards = _play.orderFlashcardsForRevision(raw);
  }

  Future<void> _rateCard(bool known) async {
    if (_cards.isEmpty) return;
    HapticFeedback.selectionClick();
    final current = _cards[_index];
    await _play.markFlashcardReview(current.id, known: known);
    if (!mounted) return;
    setState(() {
      _index = (_index + 1) % _cards.length;
      _revealed = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final weakTopics = _play.buildWeakTopicRecommendations();

    return _PlaySheetShell(
      title: 'Flashcards & Smart Revision',
      subtitle:
          '${_cards.length} cards · ${_play.flashcardsMasteredCount} known · ${_play.flashcardsNeedRevisionCount} need revision',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_cards.isEmpty)
            const LearnEmptyState(
              icon: CupertinoIcons.rectangle_stack,
              title: 'No flashcards in this scope',
              message:
                  'Select All Subjects or enroll in a course with key notes.',
            )
          else ...[
            Builder(builder: (context) {
              final card = _cards[_index];
              final status = _play.flashcardRecord(card.id);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LearnFlipCard(
                    isFlipped: _revealed,
                    onToggle: () => setState(() => _revealed = !_revealed),
                    front: LearnSurface(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                '${card.subject} · ${_index + 1}/${_cards.length}',
                                style: LearnTypography.caption(c),
                              ),
                              const Spacer(),
                              if (status != null)
                                StatusBadge(
                                  label: status.needsRevision
                                      ? 'Need Revision'
                                      : 'Known',
                                  kind: status.needsRevision
                                      ? LearnStatusKind.inProgress
                                      : LearnStatusKind.completed,
                                ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          Text(
                            card.title,
                            style: TextStyle(
                              color: c.textPrimary,
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Tap card to reveal answer & formula',
                            style: LearnTypography.caption(c),
                          ),
                        ],
                      ),
                    ),
                    back: LearnSurface(
                      backgroundColor: c.surfaceElevated,
                      borderColor: c.primary,
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${card.subject} · Answer',
                            style: TextStyle(
                              color: c.primary,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 10),
                          FormattedStudyText(
                            text: card.content,
                            baseStyle: LearnTypography.bodyReading(c),
                            colors: c,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: CloudeXSecondaryButton(
                          label: 'Need Revision',
                          onPressed: () => _rateCard(false),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: CloudeXPrimaryButton(
                          label: 'Mark Known',
                          onPressed: () => _rateCard(true),
                        ),
                      ),
                    ],
                  ),
                ],
              );
            }),
          ],
          const SizedBox(height: 18),
          Text('Smart Revision', style: LearnTypography.title(c)),
          const SizedBox(height: 8),
          if (weakTopics.isEmpty)
            LearnSurface(
              padding: const EdgeInsets.all(14),
              child: Text(
                'Complete quizzes or record mistakes to unlock tailored Smart Revision recommendations.',
                style: LearnTypography.caption(c),
              ),
            )
          else ...[
            for (final rec in weakTopics.take(3))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: LearnSurface(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              rec.courseTitle,
                              style: TextStyle(
                                color: c.textPrimary,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(rec.reason, style: LearnTypography.caption(c)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 6),
            CloudeXPrimaryButton(
              label: 'Start Smart Revision Session',
              expand: true,
              onPressed: () {
                Navigator.of(context).pop();
                widget.onLaunchSmartRevision();
              },
            ),
          ],
        ],
      ),
    );
  }
}

/// Mistake Clinic grouped by course using original question IDs without duplication.
class PlayMistakeClinicSheet extends StatefulWidget {
  final String scopeId;
  final void Function(List<QuizQuestion> questions, LearningTopic course)
      onRetryGroup;

  const PlayMistakeClinicSheet({
    super.key,
    required this.scopeId,
    required this.onRetryGroup,
  });

  @override
  State<PlayMistakeClinicSheet> createState() => _PlayMistakeClinicSheetState();
}

class _PlayMistakeClinicSheetState extends State<PlayMistakeClinicSheet> {
  final _learn = LearnService.instance;

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final groups = PlayQuestionBank(_learn).groupMistakesBySubject(
      scopeId: widget.scopeId,
    );

    return _PlaySheetShell(
      title: 'Mistake Clinic',
      subtitle: 'Retry incorrect questions referenced by original question ID.',
      child: groups.isEmpty
          ? const LearnEmptyState(
              icon: CupertinoIcons.checkmark_seal_fill,
              title: 'All clear',
              message:
                  'No wrong answers are currently queued. Incorrect quiz answers appear here automatically.',
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final group in groups) ...[
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${group.course.courseCode.isNotEmpty ? group.course.courseCode : group.course.title} (${group.questions.length})',
                          style: LearnTypography.title(c),
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          Navigator.of(context).pop();
                          widget.onRetryGroup(group.questions, group.course);
                        },
                        child: Text(
                          'Retry Subject',
                          style: TextStyle(
                            color: c.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  for (final q in group.questions)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: LearnSurface(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              q.question,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: c.textPrimary,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (q.explanation.trim().isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Text(
                                q.explanation.trim(),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: LearnTypography.caption(c),
                              ),
                            ],
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                StatusBadge(
                                  label: q.difficulty,
                                  kind: LearnStatusKind.inProgress,
                                ),
                                const Spacer(),
                                TextButton(
                                  onPressed: () async {
                                    await _learn.clearMistake(q.id);
                                    if (mounted) setState(() {});
                                  },
                                  child: Text(
                                    'Mark Mastered',
                                    style: TextStyle(
                                      color: c.success,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(height: 10),
                ],
              ],
            ),
    );
  }
}

/// Quiz Duel & Group Competition bridge (honest Phase 1 study-group entry + Phase 4 roadmap).
class PlayQuizDuelHubSheet extends StatelessWidget {
  const PlayQuizDuelHubSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    return _PlaySheetShell(
      title: 'Quiz Duel & Friend Challenges',
      subtitle: 'Challenge study-group friends or join with a group code.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LearnSurface(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(CupertinoIcons.info_circle, size: 18, color: c.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Compete in real-time 1v1 Quiz Duels with server-verified scoring, join official scheduled Tournaments, or practise with Study Groups.',
                    style: LearnTypography.bodyReading(c),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          CloudeXPrimaryButton(
            label: 'Enter Real-Time Quiz Duel & Tournaments',
            expand: true,
            onPressed: () {
              Navigator.of(context).pop();
              Navigator.of(context).push(
                LearnMotion.route(const PlayMultiplayerScreen(initialTab: 0)),
              );
            },
          ),
          const SizedBox(height: 8),
          CloudeXSecondaryButton(
            label: 'Open Study Groups',
            expand: true,
            onPressed: () {
              Navigator.of(context).pop();
              Navigator.of(context).push(
                LearnMotion.route(const LearnStudyGroupsScreen()),
              );
            },
          ),
          const SizedBox(height: 8),
          CloudeXSecondaryButton(
            label: 'Enter Invite / Room Code',
            expand: true,
            onPressed: () {
              Navigator.of(context).pop();
              LearnJoinCodeSheet.show(context);
            },
          ),
          const SizedBox(height: 8),
          CloudeXSecondaryButton(
            label: 'View Global & Friends Ranking',
            expand: true,
            onPressed: () {
              Navigator.of(context).pop();
              Navigator.of(context).push(
                LearnMotion.route(const LearnLeaderboardScreen()),
              );
            },
          ),
        ],
      ),
    );
  }
}
