import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/quiz_learning_model.dart';
import '../../screens/learn_quiz_engine_screen.dart';
import '../../services/learn_service.dart';
import '../../theme/learn_design_system.dart';
import '../../widgets/formatted_study_text.dart';
import '../play_engine_service.dart';
import '../play_game_models.dart';
import '../play_question_bank.dart';

/// Phase 3 Study & Revision Hub:
/// Combines Flashcards (with Spaced Repetition), Mistake Clinic (ID-referenced,
/// repeat-count tracked), Weak Topics / Smart Revision, and Formula Challenge.
class PlayRevisionHubScreen extends StatefulWidget {
  final int initialTab; // 0 = Flashcards, 1 = Mistakes, 2 = Weak Topics, 3 = Formulas
  final String scopeId;

  const PlayRevisionHubScreen({
    super.key,
    this.initialTab = 0,
    this.scopeId = 'all',
  });

  @override
  State<PlayRevisionHubScreen> createState() => _PlayRevisionHubScreenState();
}

class _PlayRevisionHubScreenState extends State<PlayRevisionHubScreen> {
  final LearnService _learn = LearnService.instance;
  final PlayEngineService _play = PlayEngineService.instance;
  late final PlayQuestionBank _bank = PlayQuestionBank(_learn);

  late int _tab;
  int _flashIndex = 0;
  bool _flashFlipped = false;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab.clamp(0, 3);
    _play.ensureInitialized().then((_) {
      if (mounted) setState(() {});
    });
  }

  void _launchDrill(
    String title,
    List<PlayScopedQuestion> items,
  ) {
    if (items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No questions available in this section.')),
      );
      return;
    }
    final first = items.first;
    Navigator.of(context)
        .push(
          LearnMotion.route(
            LearnQuizEngineScreen(
              course: first.course,
              chapter: first.chapter,
              markChapterCompletedOnPass: false,
              assessment: LearnQuizAssessment(
                id: 'rev_${DateTime.now().millisecondsSinceEpoch}',
                title: title,
                kind: LearnAssessmentKind.practiceExercise,
                questions: items.map((e) => e.question).toList(),
                config: const GamificationConfig(
                  enableXp: true,
                  xpPerCorrectAnswer: 18,
                  completionBonusXp: 50,
                  enableHearts: false,
                ),
              ),
              onQuizCompleted: (rec) => _play.recordModeCompletion(
                mode: PlayGameMode.randomChallenge,
                record: rec,
              ),
            ),
          ),
        )
        .then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    const tabs = ['Flashcards', 'Mistake Clinic', 'Weak Topics', 'Formulas'];

    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        backgroundColor: c.background,
        elevation: 0,
        leading: IconButton(
          icon: Icon(CupertinoIcons.back, color: c.textPrimary),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          'Study & Revision',
          style: TextStyle(color: c.textPrimary, fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            SizedBox(
              height: 44,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                scrollDirection: Axis.horizontal,
                itemCount: tabs.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (context, idx) {
                  final sel = _tab == idx;
                  return Material(
                    color: sel ? c.primary : c.surface,
                    borderRadius: BorderRadius.circular(11),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(11),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() => _tab = idx);
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 9,
                        ),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(color: sel ? c.primary : c.border),
                        ),
                        child: Text(
                          tabs[idx],
                          style: TextStyle(
                            color: sel ? c.onPrimary : c.textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: switch (_tab) {
                0 => _buildFlashcardsTab(c),
                1 => _buildMistakeClinicTab(c),
                2 => _buildWeakTopicsTab(c),
                _ => _buildFormulaTab(c),
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFlashcardsTab(LearnColors c) {
    final cards = _play.orderFlashcardsForRevision(
      _bank.collectFlashcards(scopeId: widget.scopeId),
    );
    if (cards.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: LearnEmptyState(
          icon: CupertinoIcons.rectangle_stack,
          title: 'No Flashcards Yet',
          message: 'Add courses with formulas or cheatsheets to unlock cards.',
        ),
      );
    }

    final safeIdx = _flashIndex % cards.length;
    final card = cards[safeIdx];
    final rec = _play.flashcardRecord(card.id);

    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Row(
          children: [
            StatusBadge(
              label: 'Known: ${_play.flashcardsMasteredCount}',
              kind: LearnStatusKind.completed,
            ),
            const SizedBox(width: 8),
            StatusBadge(
              label: 'Need Revision: ${_play.flashcardsNeedRevisionCount}',
              kind: LearnStatusKind.inProgress,
            ),
          ],
        ),
        const SizedBox(height: 12),
        LearnFlipCard(
          isFlipped: _flashFlipped,
          onToggle: () => setState(() => _flashFlipped = !_flashFlipped),
          front: LearnSurface(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${card.subject} · ${safeIdx + 1}/${cards.length}',
                  style: LearnTypography.caption(c),
                ),
                const SizedBox(height: 14),
                Text(
                  card.title,
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  rec != null
                      ? 'Next interval: ${rec.intervalDays}d · Tap card to flip'
                      : 'Tap card to reveal formula & explanation',
                  style: LearnTypography.caption(c),
                ),
              ],
            ),
          ),
          back: LearnSurface(
            backgroundColor: c.surfaceElevated,
            borderColor: c.primary,
            padding: const EdgeInsets.all(20),
            child: FormattedStudyText(
              text: card.content,
              baseStyle: LearnTypography.bodyReading(c),
              colors: c,
            ),
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: CloudeXSecondaryButton(
                label: 'Need Revision',
                onPressed: () async {
                  await _play.markFlashcardReview(card.id, known: false);
                  setState(() {
                    _flashIndex = (_flashIndex + 1) % cards.length;
                    _flashFlipped = false;
                  });
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: CloudeXPrimaryButton(
                label: 'Known',
                onPressed: () async {
                  await _play.markFlashcardReview(card.id, known: true);
                  setState(() {
                    _flashIndex = (_flashIndex + 1) % cards.length;
                    _flashFlipped = false;
                  });
                },
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildMistakeClinicTab(LearnColors c) {
    final groups = _bank.groupMistakesBySubject(scopeId: widget.scopeId);
    if (groups.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: LearnEmptyState(
          icon: CupertinoIcons.checkmark_seal_fill,
          title: 'Mistake Clinic Clean',
          message:
              'Wrong answers from any game mode or quiz are grouped here by question ID for targeted practice.',
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        for (final g in groups) ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  '${g.course.courseCode.isNotEmpty ? g.course.courseCode : g.course.title} (${g.questions.length})',
                  style: LearnTypography.sectionTitle(c),
                ),
              ),
              TextButton(
                onPressed: () {
                  final ch = g.course.effectiveChapters.first;
                  _launchDrill(
                    'Mistake Clinic (${g.course.courseCode})',
                    [
                      for (final q in g.questions)
                        PlayScopedQuestion(
                          question: q,
                          course: g.course,
                          chapter: ch,
                        ),
                    ],
                  );
                },
                child: Text('Retry All', style: TextStyle(color: c.primary)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (final q in g.questions)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: LearnSurface(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        StatusBadge(
                          label: 'Repeated ${_play.mistakeRepeatCount(q.id)}x',
                          kind: LearnStatusKind.error,
                        ),
                        const SizedBox(width: 8),
                        StatusBadge(
                          label: q.difficulty,
                          kind: LearnStatusKind.notStarted,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    FormattedStudyText(
                      text: q.question,
                      baseStyle: TextStyle(
                        color: c.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                      colors: c,
                    ),
                    if (q.explanation.trim().isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(q.explanation.trim(),
                          style: LearnTypography.caption(c)),
                    ],
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () async {
                          await _play.clearMistakeMastered(q.id);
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
                    ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }

  Widget _buildWeakTopicsTab(LearnColors c) {
    final recs = _play.buildWeakTopicRecommendations();
    if (recs.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: LearnEmptyState(
          icon: CupertinoIcons.chart_bar_alt_fill,
          title: 'No Weak Topics Detected Yet',
          message:
              'Complete quizzes across your courses so Smart Revision can pinpoint weak topics and schedule reviews.',
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        for (final r in recs)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: LearnSurface(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          r.courseTitle,
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      StatusBadge(
                        label: '${r.avgAccuracyPercent}%',
                        kind: r.avgAccuracyPercent < 60
                            ? LearnStatusKind.error
                            : LearnStatusKind.inProgress,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(r.reason, style: LearnTypography.caption(c)),
                  const SizedBox(height: 10),
                  CloudeXPrimaryButton(
                    label: 'Practise Weak Topic',
                    onPressed: () {
                      final items = _bank.queryScopedQuestions(
                        scopeId: r.courseId,
                        prioritizeWeakAndMistakes: true,
                        limit: 8,
                      );
                      _launchDrill('Smart Revision: ${r.courseCode}', items);
                    },
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildFormulaTab(LearnColors c) {
    final formulaQs = _bank.queryScopedQuestions(
      scopeId: widget.scopeId,
      category: PlayQuestionCategoryFilter.calculation,
      shuffle: false,
      limit: 12,
    );
    final formulaCards = _bank.collectFlashcards(scopeId: widget.scopeId);

    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        LearnSurface(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Formula Challenge', style: LearnTypography.sectionTitle(c)),
              const SizedBox(height: 4),
              Text(
                '${formulaQs.length} calculation & equation questions · ${formulaCards.length} formula reference cards',
                style: LearnTypography.caption(c),
              ),
              const SizedBox(height: 12),
              CloudeXPrimaryButton(
                label: 'Start Formula Practice',
                expand: true,
                onPressed: formulaQs.isEmpty
                    ? null
                    : () => _launchDrill('Formula Challenge', formulaQs),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        for (final card in formulaCards.take(8))
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: LearnSurface(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${card.subject} · ${card.title}',
                      style: TextStyle(
                        color: c.primary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      )),
                  const SizedBox(height: 6),
                  FormattedStudyText(
                    text: card.content,
                    baseStyle: LearnTypography.bodyReading(c),
                    colors: c,
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
