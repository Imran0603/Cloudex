import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/quiz_learning_model.dart';
import '../../services/learn_service.dart';
import '../../theme/learn_design_system.dart';
import '../../widgets/formatted_study_text.dart';
import '../play_engine_service.dart';
import '../play_game_models.dart';
import '../play_question_bank.dart';

/// Dedicated Phase 2 Gameplay Arena supporting:
/// - Speed Battle (short per-question countdown, combo multiplier x1..x3, personal best)
/// - Survival Mode (3 lives, +1 heart recovery every 5 correct streak, escalating difficulty)
/// - Boss Challenge (5 structured academic stages -> unlocks Boss Slayer badge)
class PlayArcadeArenaScreen extends StatefulWidget {
  final PlayGameMode mode; // speedBattle, survival, or bossChallenge
  final String scopeId;
  final PlayDifficultyFilter difficultyFilter;

  const PlayArcadeArenaScreen({
    super.key,
    required this.mode,
    this.scopeId = 'all',
    this.difficultyFilter = PlayDifficultyFilter.all,
  });

  @override
  State<PlayArcadeArenaScreen> createState() => _PlayArcadeArenaScreenState();
}

class _PlayArcadeArenaScreenState extends State<PlayArcadeArenaScreen> {
  final LearnService _learn = LearnService.instance;
  final PlayEngineService _play = PlayEngineService.instance;
  late final PlayQuestionBank _bank = PlayQuestionBank(_learn);

  late List<PlayScopedQuestion> _pool;
  int _index = 0;
  int _correctCount = 0;
  int _answeredCount = 0;
  int _streak = 0;
  int _bestStreakInRun = 0;
  int _score = 0;
  int _hearts = 3;
  int _totalElapsedSeconds = 0;
  int _questionSecondsLeft = 12;
  bool _answeredCurrent = false;
  int? _selectedIndex;
  final TextEditingController _textCtrl = TextEditingController();
  bool _lastCorrect = false;
  bool _finished = false;
  bool _bossDefeated = false;
  bool _newRecord = false;
  String? _statusBanner;

  Timer? _timer;
  final List<({String stage, int correct, int total})> _bossStageBreakdown = [];
  int _stageCorrect = 0;
  int _stageAsked = 0;

  static const _bossStages = [
    'Stage 1 · Basic Knowledge',
    'Stage 2 · Understanding',
    'Stage 3 · Application',
    'Stage 4 · Problem Solving',
    'Stage 5 · Final Boss',
  ];

  @override
  void initState() {
    super.initState();
    _loadPool();
    if (_pool.isNotEmpty) {
      _startQuestionTimer();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _textCtrl.dispose();
    super.dispose();
  }

  void _loadPool() {
    final limit = widget.mode == PlayGameMode.bossChallenge ? 15 : 25;
    _pool = _bank.queryScopedQuestions(
      scopeId: widget.scopeId,
      difficulty: widget.difficultyFilter,
      shuffle: true,
      progressiveDifficulty: true,
      limit: limit,
    );
  }

  int _initialPerQuestionSeconds() {
    if (widget.mode != PlayGameMode.speedBattle) return 30;
    if (_index >= 12) return 7;
    if (_index >= 6) return 9;
    return 12;
  }

  void _startQuestionTimer() {
    _timer?.cancel();
    _questionSecondsLeft = _initialPerQuestionSeconds();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || _finished) {
        t.cancel();
        return;
      }
      setState(() {
        _totalElapsedSeconds++;
        if (!_answeredCurrent) {
          if (_questionSecondsLeft <= 1) {
            _questionSecondsLeft = 0;
            _handleTimeout();
          } else {
            _questionSecondsLeft--;
          }
        }
      });
    });
  }

  int get _currentBossStageIndex {
    if (_pool.isEmpty) return 0;
    final perStage = (_pool.length / 5).ceil().clamp(1, 5);
    return (_index ~/ perStage).clamp(0, 4);
  }

  double get _comboMultiplier {
    if (_streak >= 8) return 3.0;
    if (_streak >= 5) return 2.0;
    if (_streak >= 3) return 1.5;
    return 1.0;
  }

  void _handleTimeout() {
    if (_answeredCurrent || _finished) return;
    _evaluateSubmission(timedOut: true);
  }

  void _submitAnswer() {
    if (_answeredCurrent || _finished || _pool.isEmpty) return;
    _evaluateSubmission(timedOut: false);
  }

  void _evaluateSubmission({required bool timedOut}) {
    final item = _pool[_index];
    final q = item.question;
    bool correct = false;

    if (!timedOut) {
      if (q.options.isNotEmpty && _selectedIndex != null) {
        correct = _selectedIndex == q.correctOptionIndex;
      } else {
        final typed = _textCtrl.text.trim().toLowerCase();
        final acceptable = {
          if (q.sampleAnswer.trim().isNotEmpty) q.sampleAnswer.trim().toLowerCase(),
          ...q.acceptableAnswers.map((a) => a.trim().toLowerCase()),
        };
        correct = typed.isNotEmpty && acceptable.contains(typed);
      }
    }

    HapticFeedback.selectionClick();
    setState(() {
      _answeredCurrent = true;
      _answeredCount++;
      _stageAsked++;
      _lastCorrect = correct;
      _statusBanner = null;

      if (correct) {
        _correctCount++;
        _stageCorrect++;
        _streak++;
        if (_streak > _bestStreakInRun) _bestStreakInRun = _streak;
        final timeBonus = widget.mode == PlayGameMode.speedBattle
            ? (_questionSecondsLeft * 8)
            : (_questionSecondsLeft * 2);
        final pts = ((100 + timeBonus) * _comboMultiplier).round();
        _score += pts;

        // Survival recovery mechanic: recover +1 heart every 5 consecutive correct!
        if (widget.mode == PlayGameMode.survival &&
            _streak > 0 &&
            _streak % 5 == 0 &&
            _hearts < 3) {
          _hearts++;
          _statusBanner = '5 Streak Recovery! +1 Heart restored.';
        }
      } else {
        _streak = 0;
        _learn.recordMistake(q.id);
        _play.incrementMistakeCount(q.id);
        if (widget.mode == PlayGameMode.survival ||
            widget.mode == PlayGameMode.bossChallenge) {
          _hearts--;
        }
      }
    });
  }

  void _nextOrFinish() {
    if (_pool.isEmpty) return;
    HapticFeedback.selectionClick();

    if ((widget.mode == PlayGameMode.survival ||
            widget.mode == PlayGameMode.bossChallenge) &&
        _hearts <= 0) {
      _finishArenaRun();
      return;
    }

    final prevStage = _currentBossStageIndex;
    if (_index + 1 >= _pool.length) {
      if (widget.mode == PlayGameMode.bossChallenge) {
        _bossStageBreakdown.add((
          stage: _bossStages[prevStage],
          correct: _stageCorrect,
          total: _stageAsked,
        ));
      }
      _finishArenaRun();
      return;
    }

    setState(() {
      _index++;
      final nextStage = _currentBossStageIndex;
      if (widget.mode == PlayGameMode.bossChallenge && nextStage != prevStage) {
        _bossStageBreakdown.add((
          stage: _bossStages[prevStage],
          correct: _stageCorrect,
          total: _stageAsked,
        ));
        _stageCorrect = 0;
        _stageAsked = 0;
      }
      _answeredCurrent = false;
      _selectedIndex = null;
      _textCtrl.clear();
      _statusBanner = null;
      _questionSecondsLeft = _initialPerQuestionSeconds();
    });
  }

  Future<void> _finishArenaRun() async {
    _timer?.cancel();
    if (_finished) return;
    final first = _pool.first;
    final accuracyBonusXp = (_correctCount >= 4 && _answeredCount > 0 &&
            (_correctCount / _answeredCount) >= 0.8)
        ? 45
        : 15;
    final xpPerCorrect = widget.mode == PlayGameMode.bossChallenge ? 22 : 18;
    final defeatedBoss = widget.mode == PlayGameMode.bossChallenge &&
        _hearts > 0 &&
        _correctCount >= (_answeredCount * 0.6).ceil();

    final prevPb = _play.personalBest;
    final isPb = switch (widget.mode) {
      PlayGameMode.speedBattle => _score > prevPb.speedBattleBestScore,
      PlayGameMode.survival => _bestStreakInRun > prevPb.survivalBestStreak,
      _ => defeatedBoss && !prevPb.bossSlayerUnlocked,
    };

    final record = await _learn.recordQuizCompletion(
      courseId: first.course.id,
      chapterId: first.chapter.id,
      assessmentId:
          'play_${widget.mode.name}_${DateTime.now().millisecondsSinceEpoch}',
      assessmentTitle: _modeTitle(),
      correctCount: _correctCount,
      totalQuestions: _answeredCount <= 0 ? 1 : _answeredCount,
      durationSeconds: _totalElapsedSeconds,
      markChapterCompleted: false,
      config: GamificationConfig(
        enableXp: true,
        xpPerCorrectAnswer: xpPerCorrect,
        completionBonusXp: defeatedBoss ? 120 : accuracyBonusXp,
      ),
    );

    await _play.recordModeCompletion(
      mode: widget.mode,
      record: record,
      customScore: _score,
      comboOrStreak: _bestStreakInRun,
      bossStageReached: widget.mode == PlayGameMode.bossChallenge
          ? _currentBossStageIndex + 1
          : null,
      bossDefeated: defeatedBoss,
    );

    if (!mounted) return;
    setState(() {
      _finished = true;
      _bossDefeated = defeatedBoss;
      _newRecord = isPb;
    });
  }

  String _modeTitle() => switch (widget.mode) {
        PlayGameMode.speedBattle => 'Speed Battle',
        PlayGameMode.survival => 'Survival Mode',
        PlayGameMode.bossChallenge => 'Boss Challenge',
        _ => 'Play Arena',
      };

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    if (_pool.isEmpty) {
      return Scaffold(
        backgroundColor: c.background,
        appBar: AppBar(
          backgroundColor: c.background,
          elevation: 0,
          title: Text(_modeTitle(), style: TextStyle(color: c.textPrimary)),
        ),
        body: Padding(
          padding: const EdgeInsets.all(20),
          child: LearnEmptyState(
            icon: CupertinoIcons.tray,
            title: 'No Questions Available',
            message:
                'The selected subject or difficulty filter contains no questions yet.',
            actionLabel: 'Go Back',
            onAction: () => Navigator.of(context).pop(),
          ),
        ),
      );
    }

    if (_finished) {
      return _buildSummaryScreen(c);
    }

    final item = _pool[_index];
    final q = item.question;
    final canSubmit = !_answeredCurrent &&
        (q.options.isNotEmpty
            ? _selectedIndex != null
            : _textCtrl.text.trim().isNotEmpty);

    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        backgroundColor: c.background,
        elevation: 0,
        leading: IconButton(
          icon: Icon(CupertinoIcons.xmark, color: c.textPrimary),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          _modeTitle(),
          style: TextStyle(
            color: c.textPrimary,
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          if (widget.mode == PlayGameMode.survival ||
              widget.mode == PlayGameMode.bossChallenge)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Row(
                children: [
                  for (int i = 0; i < 3; i++)
                    Padding(
                      padding: const EdgeInsets.only(left: 3),
                      child: Icon(
                        i < _hearts
                            ? CupertinoIcons.heart_fill
                            : CupertinoIcons.heart,
                        size: 18,
                        color: i < _hearts ? c.primary : c.textMuted,
                      ),
                    ),
                ],
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.only(right: 14),
              child: Center(
                child: StatusBadge(
                  label: '${_questionSecondsLeft}s',
                  kind: _questionSecondsLeft <= 4
                      ? LearnStatusKind.error
                      : LearnStatusKind.inProgress,
                ),
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          widget.mode == PlayGameMode.bossChallenge
                              ? _bossStages[_currentBossStageIndex]
                              : 'Question ${_index + 1} of ${_pool.length}',
                          style: TextStyle(
                            color: widget.mode == PlayGameMode.bossChallenge
                                ? c.primary
                                : c.textSecondary,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Text(
                        'Score: $_score · x${_comboMultiplier.toStringAsFixed(_comboMultiplier == _comboMultiplier.roundToDouble() ? 0 : 1)}',
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  AnimatedProgressBar(
                    value: ((_index + 1) / _pool.length).clamp(0.05, 1.0),
                    height: 7,
                    color: c.primary,
                    trackColor: c.surfaceElevated,
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(18),
                physics: const BouncingScrollPhysics(),
                children: [
                  Row(
                    children: [
                      StatusBadge(
                        label: item.course.courseCode.isNotEmpty
                            ? item.course.courseCode
                            : item.course.title,
                        kind: LearnStatusKind.info,
                      ),
                      const SizedBox(width: 8),
                      StatusBadge(
                        label: q.difficulty,
                        kind: LearnStatusKind.notStarted,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  LearnSurface(
                    padding: const EdgeInsets.all(18),
                    child: FormattedStudyText(
                      text: q.question,
                      baseStyle: TextStyle(
                        color: c.textPrimary,
                        fontSize: 16.5,
                        fontWeight: FontWeight.w600,
                        height: 1.45,
                      ),
                      colors: c,
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (q.options.isNotEmpty)
                    for (int i = 0; i < q.options.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _buildOptionTile(c, q, i),
                      )
                  else
                    LearnSurface(
                      padding: const EdgeInsets.all(14),
                      child: TextField(
                        controller: _textCtrl,
                        enabled: !_answeredCurrent,
                        style: TextStyle(color: c.textPrimary),
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          hintText: 'Type your answer...',
                          hintStyle: TextStyle(color: c.textMuted),
                          border: InputBorder.none,
                        ),
                      ),
                    ),
                  if (_statusBanner != null) ...[
                    const SizedBox(height: 6),
                    LearnSurface(
                      backgroundColor: c.successSoft,
                      borderColor: c.success,
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        _statusBanner!,
                        style: TextStyle(
                          color: c.success,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                  if (_answeredCurrent) ...[
                    const SizedBox(height: 12),
                    LearnSurface(
                      backgroundColor:
                          _lastCorrect ? c.successSoft : c.dangerSoft,
                      borderColor: _lastCorrect ? c.success : c.danger,
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _lastCorrect
                                ? 'Correct! Streak: $_streak'
                                : _questionSecondsLeft == 0
                                    ? 'Time\'s up!'
                                    : 'Incorrect',
                            style: TextStyle(
                              color: _lastCorrect ? c.success : c.danger,
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          if (q.explanation.trim().isNotEmpty) ...[
                            const SizedBox(height: 6),
                            FormattedStudyText(
                              text: q.explanation,
                              baseStyle: LearnTypography.bodyReading(c),
                              colors: c,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 6, 18, 16),
              child: _answeredCurrent
                  ? CloudeXPrimaryButton(
                      label: (_index + 1 >= _pool.length || _hearts <= 0)
                          ? 'View Results'
                          : 'Next Question',
                      expand: true,
                      onPressed: _nextOrFinish,
                    )
                  : CloudeXPrimaryButton(
                      label: 'Lock Answer',
                      expand: true,
                      onPressed: canSubmit ? _submitAnswer : null,
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOptionTile(LearnColors c, QuizQuestion q, int idx) {
    final isSelected = _selectedIndex == idx;
    final isCorrectOption = q.correctOptionIndex == idx;

    Color bg = c.surface;
    Color border = isSelected ? c.primary : c.border;
    if (_answeredCurrent) {
      if (isCorrectOption) {
        bg = c.successSoft;
        border = c.success;
      } else if (isSelected && !isCorrectOption) {
        bg = c.dangerSoft;
        border = c.danger;
      }
    } else if (isSelected) {
      bg = c.surfaceElevated;
    }

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: _answeredCurrent
            ? null
            : () => setState(() => _selectedIndex = idx),
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: border, width: isSelected ? 1.5 : 1.0),
          ),
          child: Row(
            children: [
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: isSelected ? c.primary : c.surfaceElevated,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  String.fromCharCode(65 + idx),
                  style: TextStyle(
                    color: isSelected ? c.onPrimary : c.textPrimary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FormattedStudyText(
                  text: q.options[idx],
                  baseStyle: TextStyle(
                    color: c.textPrimary,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w500,
                  ),
                  colors: c,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSummaryScreen(LearnColors c) {
    final pct = _answeredCount <= 0
        ? 0
        : ((_correctCount / _answeredCount) * 100).round();

    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        backgroundColor: c.background,
        elevation: 0,
        leading: IconButton(
          icon: Icon(CupertinoIcons.xmark, color: c.textPrimary),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text('${_modeTitle()} Results',
            style: TextStyle(color: c.textPrimary)),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            LearnSurface(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Icon(
                    _bossDefeated || pct >= 70
                        ? CupertinoIcons.rosette
                        : CupertinoIcons.bolt_circle_fill,
                    size: 46,
                    color: c.primary,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    widget.mode == PlayGameMode.bossChallenge
                        ? (_bossDefeated
                            ? 'Boss Defeated!'
                            : 'Boss Run Ended')
                        : (_newRecord ? 'New Personal Best!' : 'Run Complete'),
                    style: TextStyle(
                      color: c.textPrimary,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Score: $_score · Accuracy: $pct% · Best Streak: $_bestStreakInRun',
                    textAlign: TextAlign.center,
                    style: LearnTypography.bodyReading(c),
                  ),
                  if (_bossDefeated) ...[
                    const SizedBox(height: 10),
                    const StatusBadge(
                      label: 'Badge Unlocked: Boss Slayer',
                      kind: LearnStatusKind.completed,
                    ),
                  ],
                ],
              ),
            ),
            if (_bossStageBreakdown.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text('Stage Breakdown', style: LearnTypography.sectionTitle(c)),
              const SizedBox(height: 8),
              for (final st in _bossStageBreakdown)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: LearnSurface(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            st.stage,
                            style: TextStyle(
                              color: c.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        StatusBadge(
                          label: '${st.correct}/${st.total}',
                          kind: st.correct == st.total
                              ? LearnStatusKind.completed
                              : LearnStatusKind.info,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
            const SizedBox(height: 20),
            CloudeXPrimaryButton(
              label: 'Done',
              expand: true,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    );
  }
}
