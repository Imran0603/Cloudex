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

/// Phase 3 Dedicated Exam Simulator (Section 6.6):
/// Supports custom exam duration, marks allocation, question navigator drawer/sheet,
/// Mark for Review flags, pre-submission summary, confirm dialog, and final report.
class PlayExamSimulatorScreen extends StatefulWidget {
  final ExamSimulatorConfig config;

  const PlayExamSimulatorScreen({super.key, required this.config});

  @override
  State<PlayExamSimulatorScreen> createState() =>
      _PlayExamSimulatorScreenState();
}

class _PlayExamSimulatorScreenState extends State<PlayExamSimulatorScreen> {
  final LearnService _learn = LearnService.instance;
  final PlayEngineService _play = PlayEngineService.instance;
  late final List<PlayScopedQuestion> _items;
  final Map<int, int?> _selectedOptionByIdx = {};
  final Map<int, String> _textAnswerByIdx = {};
  final Set<int> _markedForReview = {};
  final TextEditingController _textCtrl = TextEditingController();

  int _current = 0;
  late int _secondsLeft;
  int _elapsedSeconds = 0;
  Timer? _timer;
  bool _submitted = false;
  int _earnedMarks = 0;
  int _totalMarks = 0;
  int _correctCount = 0;

  @override
  void initState() {
    super.initState();
    _items = PlayQuestionBank(_learn).queryScopedQuestions(
      scopeId: widget.config.courseId,
      shuffle: true,
      limit: widget.config.questionCount,
    );
    _secondsLeft = widget.config.durationMinutes * 60;
    if (_items.isNotEmpty) {
      _startTimer();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _textCtrl.dispose();
    super.dispose();
  }

  void _startTimer() {
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || _submitted) {
        t.cancel();
        return;
      }
      setState(() {
        _elapsedSeconds++;
        if (_secondsLeft <= 1) {
          _secondsLeft = 0;
          _finalizeSubmission();
        } else {
          _secondsLeft--;
        }
      });
    });
  }

  bool _isAnswered(int idx) {
    final q = _items[idx].question;
    if (q.options.isNotEmpty) return _selectedOptionByIdx[idx] != null;
    return (_textAnswerByIdx[idx]?.trim().isNotEmpty ?? false);
  }

  void _jumpTo(int idx) {
    if (idx < 0 || idx >= _items.length) return;
    setState(() {
      _current = idx;
      _textCtrl.text = _textAnswerByIdx[idx] ?? '';
    });
  }

  Future<void> _confirmAndSubmit() async {
    final c = LearnColors.of(context);
    final answeredCount =
        List.generate(_items.length, (i) => i).where(_isAnswered).length;
    final unanswered = _items.length - answeredCount;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.surface,
        title: Text('Submit Examination?',
            style: TextStyle(color: c.textPrimary, fontWeight: FontWeight.w700)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Answered: $answeredCount / ${_items.length}',
                style: TextStyle(color: c.textPrimary)),
            const SizedBox(height: 4),
            Text('Unanswered: $unanswered',
                style: TextStyle(
                    color: unanswered > 0 ? c.warning : c.textSecondary)),
            const SizedBox(height: 4),
            Text('Marked for Review: ${_markedForReview.length}',
                style: TextStyle(color: c.textSecondary)),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('Keep Reviewing', style: TextStyle(color: c.textSecondary)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: c.primary),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text('Submit Exam', style: TextStyle(color: c.onPrimary)),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _finalizeSubmission();
    }
  }

  bool _isQuestionCorrect(int idx) {
    final q = _items[idx].question;
    if (q.options.isNotEmpty) {
      return _selectedOptionByIdx[idx] == q.correctOptionIndex;
    }
    final typed = (_textAnswerByIdx[idx] ?? '').trim().toLowerCase();
    final acceptable = {
      if (q.sampleAnswer.trim().isNotEmpty) q.sampleAnswer.trim().toLowerCase(),
      ...q.acceptableAnswers.map((a) => a.trim().toLowerCase()),
    };
    return typed.isNotEmpty && acceptable.contains(typed);
  }

  Future<void> _finalizeSubmission() async {
    _timer?.cancel();
    if (_submitted || _items.isEmpty) return;

    int earned = 0;
    int total = 0;
    int correct = 0;

    for (int i = 0; i < _items.length; i++) {
      final q = _items[i].question;
      final marks = q.points <= 0 ? 10 : q.points;
      total += marks;
      if (_isQuestionCorrect(i)) {
        correct++;
        earned += marks;
      } else {
        await _play.incrementMistakeCount(q.id);
      }
    }

    final first = _items.first;
    final record = await _learn.recordQuizCompletion(
      courseId: first.course.id,
      chapterId: first.chapter.id,
      assessmentId: 'exam_${DateTime.now().millisecondsSinceEpoch}',
      assessmentTitle: 'Exam Simulator (${widget.config.durationMinutes}m)',
      correctCount: correct,
      totalQuestions: _items.length,
      durationSeconds: _elapsedSeconds,
      markChapterCompleted: false,
      config: GamificationConfig(
        enableXp: true,
        xpPerCorrectAnswer: 20,
        completionBonusXp: 80,
        passingPercentage: widget.config.passingPercentage,
      ),
    );
    await _play.recordModeCompletion(
      mode: PlayGameMode.examSimulator,
      record: record,
    );

    if (!mounted) return;
    setState(() {
      _submitted = true;
      _earnedMarks = earned;
      _totalMarks = total;
      _correctCount = correct;
    });
  }

  void _openNavigatorSheet() {
    final c = LearnColors.of(context);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: c.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Question Navigator', style: LearnTypography.sectionTitle(c)),
            const SizedBox(height: 6),
            Text(
              'Tap a number to jump. Red border indicates Marked for Review.',
              style: LearnTypography.caption(c),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (int i = 0; i < _items.length; i++)
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      _jumpTo(i);
                    },
                    child: Container(
                      width: 44,
                      height: 44,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: i == _current
                            ? c.primary
                            : _isAnswered(i)
                                ? c.successSoft
                                : c.surfaceElevated,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: _markedForReview.contains(i)
                              ? c.warning
                              : (i == _current ? c.primary : c.border),
                          width: _markedForReview.contains(i) ? 2.0 : 1.0,
                        ),
                      ),
                      child: Text(
                        '${i + 1}',
                        style: TextStyle(
                          color: i == _current ? c.onPrimary : c.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    if (_items.isEmpty) {
      return Scaffold(
        backgroundColor: c.background,
        appBar: AppBar(
          backgroundColor: c.background,
          elevation: 0,
          title: Text('Exam Simulator', style: TextStyle(color: c.textPrimary)),
        ),
        body: Padding(
          padding: const EdgeInsets.all(20),
          child: LearnEmptyState(
            icon: CupertinoIcons.doc_text,
            title: 'No Exam Questions',
            message: 'Select a populated subject before starting Exam Simulator.',
            actionLabel: 'Back',
            onAction: () => Navigator.of(context).pop(),
          ),
        ),
      );
    }

    if (_submitted) return _buildExamReport(c);

    final item = _items[_current];
    final q = item.question;
    final mins = (_secondsLeft ~/ 60).toString().padLeft(2, '0');
    final secs = (_secondsLeft % 60).toString().padLeft(2, '0');
    final isFlagged = _markedForReview.contains(_current);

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
          'Exam · $mins:$secs',
          style: TextStyle(
            color: _secondsLeft < 60 ? c.danger : c.textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: _openNavigatorSheet,
            icon: Icon(CupertinoIcons.square_grid_2x2, size: 17, color: c.primary),
            label: Text(
              '${_current + 1}/${_items.length}',
              style: TextStyle(color: c.textPrimary, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(18),
                physics: const BouncingScrollPhysics(),
                children: [
                  Row(
                    children: [
                      StatusBadge(
                        label: '${q.points <= 0 ? 10 : q.points} Marks',
                        kind: LearnStatusKind.info,
                      ),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          setState(() {
                            if (isFlagged) {
                              _markedForReview.remove(_current);
                            } else {
                              _markedForReview.add(_current);
                            }
                          });
                        },
                        icon: Icon(
                          isFlagged
                              ? CupertinoIcons.bookmark_fill
                              : CupertinoIcons.bookmark,
                          size: 16,
                          color: isFlagged ? c.warning : c.textSecondary,
                        ),
                        label: Text(
                          isFlagged ? 'Marked' : 'Mark Review',
                          style: TextStyle(
                            color: isFlagged ? c.warning : c.textSecondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  LearnSurface(
                    padding: const EdgeInsets.all(18),
                    child: FormattedStudyText(
                      text: q.question,
                      baseStyle: TextStyle(
                        color: c.textPrimary,
                        fontSize: 16,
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
                        child: Material(
                          color: _selectedOptionByIdx[_current] == i
                              ? c.surfaceElevated
                              : c.surface,
                          borderRadius: BorderRadius.circular(13),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(13),
                            onTap: () => setState(
                              () => _selectedOptionByIdx[_current] = i,
                            ),
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 50),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(13),
                                border: Border.all(
                                  color: _selectedOptionByIdx[_current] == i
                                      ? c.primary
                                      : c.border,
                                  width: _selectedOptionByIdx[_current] == i
                                      ? 1.5
                                      : 1.0,
                                ),
                              ),
                              child: FormattedStudyText(
                                text: q.options[i],
                                baseStyle: TextStyle(
                                  color: c.textPrimary,
                                  fontSize: 14.5,
                                ),
                                colors: c,
                              ),
                            ),
                          ),
                        ),
                      )
                  else
                    LearnSurface(
                      padding: const EdgeInsets.all(14),
                      child: TextField(
                        controller: _textCtrl,
                        style: TextStyle(color: c.textPrimary),
                        onChanged: (v) => _textAnswerByIdx[_current] = v,
                        decoration: InputDecoration(
                          hintText: 'Enter written response...',
                          hintStyle: TextStyle(color: c.textMuted),
                          border: InputBorder.none,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 6, 18, 16),
              child: Row(
                children: [
                  if (_current > 0) ...[
                    Expanded(
                      child: CloudeXSecondaryButton(
                        label: 'Previous',
                        onPressed: () => _jumpTo(_current - 1),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: _current + 1 < _items.length
                        ? CloudeXPrimaryButton(
                            label: 'Next Question',
                            onPressed: () => _jumpTo(_current + 1),
                          )
                        : CloudeXPrimaryButton(
                            label: 'Review & Submit',
                            onPressed: _confirmAndSubmit,
                          ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildExamReport(LearnColors c) {
    final pct = _totalMarks <= 0
        ? 0
        : ((_earnedMarks / _totalMarks) * 100).round();
    final passed = pct >= widget.config.passingPercentage;

    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        backgroundColor: c.background,
        elevation: 0,
        leading: IconButton(
          icon: Icon(CupertinoIcons.xmark, color: c.textPrimary),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text('Examination Report',
            style: TextStyle(color: c.textPrimary)),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            LearnSurface(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  StatusBadge(
                    label: passed ? 'PASSED' : 'NEEDS REVISION',
                    kind: passed
                        ? LearnStatusKind.completed
                        : LearnStatusKind.error,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '$_earnedMarks / $_totalMarks Marks ($pct%)',
                    style: TextStyle(
                      color: c.textPrimary,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '$_correctCount of ${_items.length} questions correct · ${_elapsedSeconds}s elapsed',
                    style: LearnTypography.caption(c),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Text('Answer Breakdown', style: LearnTypography.sectionTitle(c)),
            const SizedBox(height: 10),
            for (int i = 0; i < _items.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: LearnSurface(
                  borderColor:
                      _isQuestionCorrect(i) ? c.success : c.danger,
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            'Q${i + 1}',
                            style: TextStyle(
                              color: c.textPrimary,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(width: 8),
                          StatusBadge(
                            label: _isQuestionCorrect(i) ? 'Correct' : 'Wrong',
                            kind: _isQuestionCorrect(i)
                                ? LearnStatusKind.completed
                                : LearnStatusKind.error,
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      FormattedStudyText(
                        text: _items[i].question.question,
                        baseStyle: TextStyle(color: c.textPrimary, fontSize: 13.5),
                        colors: c,
                      ),
                      if (_items[i].question.explanation.trim().isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          _items[i].question.explanation.trim(),
                          style: LearnTypography.caption(c),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 12),
            CloudeXPrimaryButton(
              label: 'Finish Review',
              expand: true,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    );
  }
}
