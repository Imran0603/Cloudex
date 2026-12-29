import 'dart:math';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/quiz_learning_model.dart';
import '../services/learn_service.dart';
import '../theme/learn_design_system.dart';
import '../studio/studio_subject_path_draft.dart';
import 'learn_cheatsheet_screen.dart';
import 'learn_quiz_engine_screen.dart';
import 'learn_study_notes_screen.dart';
import 'learn_video_lesson_screen.dart';

/// Chapter Navigation & Learning Activity Hub (Task 5 / Section 5).
/// Displays all chapter learning activities:
/// - Study Notes
/// - Video Lessons
/// - Interactive Quizzes
/// - Practice Exercises
/// - Chapter Tests
/// - Additional Resources
class LearnChapterScreen extends StatefulWidget {
  final LearningTopic course;
  final int initialChapterIndex;
  final int initialFormatTab;

  const LearnChapterScreen({
    super.key,
    required this.course,
    required this.initialChapterIndex,
    this.initialFormatTab = 0,
  });

  @override
  State<LearnChapterScreen> createState() => _LearnChapterScreenState();
}

class _LearnChapterScreenState extends State<LearnChapterScreen> {
  late int _chapterIndex;
  late int _draftFormatTab; // 0: Kuiz, 1: Nota, 2: Formula, 3: Cheatsheet, 4: Video, 5: Podcast

  LearningTopic get _course =>
      LearnService.instance.getCourseById(widget.course.id) ?? widget.course;

  List<LearnChapter> get _chapters => _course.effectiveChapters;
  LearnChapter get _chapter =>
      _chapters[_chapterIndex.clamp(0, _chapters.length - 1)];

  @override
  void initState() {
    super.initState();
    _chapterIndex = widget.initialChapterIndex.clamp(0, _chapters.length - 1);
    _draftFormatTab = widget.initialFormatTab.clamp(0, 5);
    LearnService.instance.recordCourseAccess(
      _course.id,
      chapterId: _chapter.id,
    );
  }

  void _openStudyNotes() {
    Navigator.of(context)
        .push(
          CupertinoPageRoute(
            builder: (_) => LearnStudyNotesScreen(
              course: _course,
              initialChapterIndex: _chapterIndex,
            ),
          ),
        )
        .then((_) {
      if (mounted) setState(() {});
    });
  }

  void _openVideoLesson(int videoIndex) {
    Navigator.of(context)
        .push(
          CupertinoPageRoute(
            builder: (_) => LearnVideoLessonScreen(
              course: _course,
              chapter: _chapter,
              initialVideoIndex: videoIndex,
              onNextChapterActivity: () {
                if (_chapter.assessments.isNotEmpty) {
                  _openQuizAssessment(_chapter.assessments.first);
                }
              },
            ),
          ),
        )
        .then((_) {
      if (mounted) setState(() {});
    });
  }

  void _launchQuizAssessment(LearnQuizAssessment assessment) {
    Navigator.of(context)
        .push(
          CupertinoPageRoute(
            builder: (_) => LearnQuizEngineScreen(
              course: _course,
              chapter: _chapter,
              assessment: assessment,
              onContinueNextLesson: () {
                if (_chapterIndex + 1 < _chapters.length && mounted) {
                  setState(() => _chapterIndex++);
                }
              },
            ),
          ),
        )
        .then((_) {
      if (mounted) setState(() {});
    });
  }

  void _openQuizAssessment(LearnQuizAssessment assessment) {
    const chunkSize = 10;
    if (assessment.questions.length <= chunkSize) {
      _launchQuizAssessment(assessment);
      return;
    }

    final c = LearnColors.of(context);
    final isMs = LearnService.instance.preferredLanguage == LearnLanguage.ms;
    final total = assessment.questions.length;
    final setCount = (total / chunkSize).ceil();

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: c.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  isMs
                      ? 'Pilih Sesi Latihan ($total Soalan)'
                      : 'Choose Session ($total Questions)',
                  style: LearnTypography.sectionTitle(c),
                ),
                const SizedBox(height: 6),
                Text(
                  isMs
                      ? 'Dipecahkan kepada set kecil ($chunkSize soalan/sesi) dan diacak supaya tidak perlu jawab semua sekali gus.'
                      : 'Split into bite-sized shuffled sets ($chunkSize questions/session) so you never have to do all $total at once.',
                  style: LearnTypography.subtitle(c),
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    final pool = List<QuizQuestion>.from(assessment.questions)
                      ..shuffle(Random());
                    _launchQuizAssessment(
                      LearnQuizAssessment(
                        id: assessment.id,
                        title: '${assessment.title} (Quick 10)',
                        description: assessment.description,
                        kind: assessment.kind,
                        questions: pool.take(chunkSize).toList(),
                        config: assessment.config.copyWith(randomizeQuestions: true),
                      ),
                    );
                  },
                  icon: const Icon(CupertinoIcons.shuffle),
                  label: Text(
                    isMs
                        ? 'Sesi Pantas: 10 Soalan Rawak'
                        : 'Quick Session: 10 Random Questions',
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (int s = 0; s < setCount; s++)
                      OutlinedButton(
                        onPressed: () {
                          Navigator.pop(ctx);
                          final start = s * chunkSize;
                          final end = min(start + chunkSize, total);
                          _launchQuizAssessment(
                            LearnQuizAssessment(
                              id: '${assessment.id}_set_${s + 1}',
                              title: '${assessment.title} - Set ${s + 1}',
                              description: assessment.description,
                              kind: assessment.kind,
                              questions: assessment.questions.sublist(start, end),
                              config: assessment.config.copyWith(randomizeQuestions: true),
                            ),
                          );
                        },
                        child: Text('Set ${s + 1} (${s * chunkSize + 1}-${min((s + 1) * chunkSize, total)})'),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _launchQuizAssessment(assessment);
                  },
                  child: Text(
                    isMs
                        ? 'Jawab Semua $total Soalan'
                        : 'Take All $total Questions',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openAdditionalResource(LearnResourceItem resource, LearnColors c) {
    showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => Material(
        color: Colors.transparent,
        child: Container(
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius:
                const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border.all(color: c.border),
          ),
          padding: EdgeInsets.fromLTRB(
            20,
            18,
            20,
            MediaQuery.paddingOf(context).bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  LearnPillBadge(label: resource.type, icon: CupertinoIcons.doc_on_doc),
                  const Spacer(),
                  IconButton(
                    onPressed: () => Navigator.pop(ctx),
                    icon: Icon(CupertinoIcons.xmark_circle_fill,
                        color: c.textMuted),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(resource.title, style: LearnTypography.sectionTitle(c)),
              const SizedBox(height: 6),
              Text(resource.description, style: LearnTypography.subtitle(c)),
              if (resource.urlOrContent.isNotEmpty) ...[
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  constraints: const BoxConstraints(maxHeight: 240),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: c.surfaceSecondary,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: c.border),
                  ),
                  child: SingleChildScrollView(
                    child: Text(
                      resource.urlOrContent,
                      style: LearnTypography.bodyReading(c).copyWith(fontSize: 13.5),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final learn = LearnService.instance;
    final readingPct =
        (learn.readingProgressForChapter(_chapter.id) * 100).round();
    final isBookmarked = learn.isChapterBookmarked(_chapter.id);
    final isChapterDone = learn.isChapterCompleted(_chapter.id);

    // Gather this chapter's own question bank first (fallback to course bank only if empty).
    final chapterPool = <QuizQuestion>[
      for (final a in _chapter.assessments) ...a.questions,
    ];
    final effectivePool =
        chapterPool.isNotEmpty ? chapterPool : _course.questions;

    // Partition pool when separate practice/test banks are not explicitly authored
    // so Interactive Quizzes, Practice Exercises, and Chapter Tests are distinct.
    List<QuizQuestion> sliceRotated(int partIndex, int totalParts) {
      if (effectivePool.isEmpty) return const [];
      if (effectivePool.length <= 3) {
        final offset = partIndex % effectivePool.length;
        return [
          ...effectivePool.sublist(offset),
          ...effectivePool.sublist(0, offset),
        ];
      }
      final chunk = (effectivePool.length / totalParts).ceil();
      final start = (partIndex * chunk) % effectivePool.length;
      final out = <QuizQuestion>[];
      for (int i = 0; i < chunk; i++) {
        out.add(effectivePool[(start + i) % effectivePool.length]);
      }
      return out;
    }

    // Ensure every chapter exposes all activity categories cleanly
    final quizzes = _chapter.interactiveQuizzes.isNotEmpty
        ? _chapter.interactiveQuizzes
        : (_chapter.assessments.isNotEmpty
            ? [_chapter.assessments.first]
            : [
                LearnQuizAssessment(
                  id: '${_chapter.id}_quiz',
                  title: '${_chapter.title} - Interactive Quiz',
                  kind: LearnAssessmentKind.interactiveQuiz,
                  questions: sliceRotated(0, 3),
                  config: _course.gamification.copyWith(randomizeQuestions: true),
                ),
              ]);

    final practices = _chapter.practiceExercises.isNotEmpty
        ? _chapter.practiceExercises
        : [
            LearnQuizAssessment(
              id: '${_chapter.id}_practice',
              title: '${_chapter.title} - Practice Exercise',
              description:
                  'Untimed practice session with hints and immediate retries.',
              kind: LearnAssessmentKind.practiceExercise,
              questions: sliceRotated(1, 3),
              config: _course.gamification.copyWith(
                enableHearts: false,
                enableTimer: false,
                allowRetryIncorrect: true,
                randomizeQuestions: true,
              ),
            ),
          ];

    final chapterTests = _chapter.chapterTests.isNotEmpty
        ? _chapter.chapterTests
        : [
            LearnQuizAssessment(
              id: '${_chapter.id}_test',
              title: '${_chapter.title} - Chapter Test',
              description: 'Timed mastery evaluation for Chapter ${_chapter.number}.',
              kind: LearnAssessmentKind.chapterTest,
              questions: effectivePool.length >= 6
                  ? sliceRotated(2, 3)
                  : effectivePool,
              config: _course.gamification.copyWith(
                enableTimer: true,
                timeLimitSeconds: 480,
                passingPercentage: 70,
                randomizeQuestions: true,
              ),
            ),
          ];

    final lang = learn.langCode;
    final isMs = learn.preferredLanguage == LearnLanguage.ms;

    final videos = _chapter.videoLessons
        .where((v) => v.videoUrl.trim().isNotEmpty)
        .toList();
    if (videos.isEmpty && _course.videoUrl.trim().isNotEmpty) {
      videos.add(
        LearnVideoLesson(
          id: '${_chapter.id}_vid_1',
          title: '${_chapter.localizedTitle(lang)} - ${isMs ? 'Kuliah Video' : 'Video Lecture'}',
          description: _chapter.localizedDescription(lang).isNotEmpty
              ? _chapter.localizedDescription(lang)
              : _course.localizedSummary(lang),
          videoUrl: _course.videoUrl,
          durationLabel: _course.videoDuration,
        ),
      );
    }

    final resources = _chapter.additionalResources.isNotEmpty
        ? _chapter.additionalResources
        : [
            LearnResourceItem(
              id: '${_chapter.id}_ref_1',
              title: '${_chapter.localizedTitle(lang)} - ${isMs ? 'Ringkasan Formula & Konsep' : 'Formula & Concept Summary Sheet'}',
              type: isMs ? 'Lembaran Rujukan' : 'Reference Sheet',
              description: isMs
                  ? 'Nota ringkas, definisi utama dan persamaan lengkap.'
                  : 'Condensed study notes, key definitions, and worked equations.',
              urlOrContent: _course.keyNotes.join('\n\n\u2022 '),
            ),
          ];

    if (c.glassSkeuoDraft) {
      return GlassSkeuoChapterPathView(
        course: _course,
        chapters: _chapters,
        chapterIndex: _chapterIndex,
        isBookmarked: isBookmarked,
        isChapterDone: isChapterDone,
        readingPct: readingPct,
        quizzes: quizzes,
        chapterTests: chapterTests,
        videos: videos,
        onSelectChapter: (idx) => setState(() => _chapterIndex = idx),
        onToggleLanguage: () async {
          HapticFeedback.selectionClick();
          await learn.setPreferredLanguage(
            isMs ? LearnLanguage.en : LearnLanguage.ms,
          );
          if (mounted) setState(() {});
        },
        onToggleBookmark: () async {
          HapticFeedback.selectionClick();
          await learn.toggleBookmarkChapter(_chapter.id);
          if (mounted) setState(() {});
        },
        onOpenNotes: _openStudyNotes,
        onOpenCheatsheet: () {
          Navigator.of(context).push(
            CupertinoPageRoute(
              builder: (_) => LearnCheatsheetScreen(
                course: _course,
                chapter: _chapter,
              ),
            ),
          );
        },
        onOpenVideo: () {
          if (videos.isNotEmpty) {
            _openVideoLesson(0);
          } else {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  isMs
                      ? 'Belum ada video untuk Bab ${_chapter.number}.'
                      : 'No video uploaded for Chapter ${_chapter.number} yet.',
                ),
              ),
            );
          }
        },
        onStartQuiz: _openQuizAssessment,
      );
    }

    return Scaffold(
      backgroundColor: c.background,
      appBar: CupertinoNavigationBar(
        backgroundColor: c.surface.withValues(alpha: 0.92),
        border: Border(bottom: BorderSide(color: c.border, width: 0.7)),
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => Navigator.of(context).pop(),
          child: Icon(CupertinoIcons.back, color: c.textPrimary),
        ),
        middle: Text(
          '${isMs ? 'Bab' : 'Chapter'} ${_chapter.number}',
          style: TextStyle(color: c.textPrimary, fontWeight: FontWeight.w600),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              onPressed: () async {
                HapticFeedback.selectionClick();
                await learn.setPreferredLanguage(
                  isMs ? LearnLanguage.en : LearnLanguage.ms,
                );
                if (mounted) setState(() {});
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: c.accentSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  isMs ? 'MS' : 'EN',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: c.accent,
                  ),
                ),
              ),
            ),
            CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: () async {
                HapticFeedback.selectionClick();
                await learn.toggleBookmarkChapter(_chapter.id);
                if (mounted) setState(() {});
              },
              child: Icon(
                isBookmarked
                    ? CupertinoIcons.bookmark_fill
                    : CupertinoIcons.bookmark,
                color: isBookmarked ? c.primary : c.textPrimary,
                size: 20,
              ),
            ),
            CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: () => LearnThemeSelectorSheet.show(context),
              child: Icon(
                c.isDark ? CupertinoIcons.moon_stars : CupertinoIcons.sun_max,
                color: c.textSecondary,
                size: 19,
              ),
            ),
          ],
        ),
      ),
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: LearnResponsive.horizontalPadding(context)
            .copyWith(top: 22, bottom: 90),
        children: [
          // Chapter Header Overview
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              LearnPillBadge(
                label: _course.courseCode,
                icon: CupertinoIcons.tag,
              ),
              if (_chapter.academicYear != null)
                LearnPillBadge(
                  label: _chapter.academicYear!,
                  color: c.textSecondary,
                  backgroundColor: c.surfaceSecondary,
                ),
              if (_chapter.semester != null)
                LearnPillBadge(
                  label: _chapter.semester!,
                  color: c.textSecondary,
                  backgroundColor: c.surfaceSecondary,
                ),
              if (isChapterDone)
                LearnPillBadge(
                  label: 'Completed',
                  icon: CupertinoIcons.checkmark_seal_fill,
                  color: c.success,
                  backgroundColor: c.successSoft,
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            _chapter.localizedTitle(lang),
            style: LearnTypography.largeTitle(c).copyWith(fontSize: 26),
          ),
          if (_chapter.localizedDescription(lang).isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              _chapter.localizedDescription(lang),
              style: LearnTypography.subtitle(c),
            ),
          ],

          // 1. STUDY NOTES
          LearnSectionHeader(
            title: isMs ? '1. Nota Pengajian' : '1. Study Notes',
            subtitle: isMs
                ? 'Nota berstruktur langkah demi langkah, formula & ringkasan'
                : 'Structured step-by-step notes, formulas & key takeaways',
          ),
          _buildActivityRow(
            c: c,
            icon: CupertinoIcons.doc_richtext,
            title:
                '${_chapter.localizedTitle(lang)} - ${isMs ? 'Nota Interaktif' : 'Interactive Notes'}',
            subtitle:
                '${_chapter.noteBlocks.isNotEmpty ? _chapter.noteBlocks.length : _course.keyNotes.length} ${isMs ? 'bahagian' : 'sections'} \u00B7 $readingPct% ${isMs ? 'dibaca' : 'read'}',
            trailingBadge: readingPct >= 90
                ? (isMs ? 'Selesai' : 'Completed')
                : (isMs ? 'Baca Nota' : 'Read Notes'),
            isDone: readingPct >= 90,
            onTap: _openStudyNotes,
          ),
          const SizedBox(height: 10),
          _buildActivityRow(
            c: c,
            icon: CupertinoIcons.bolt_fill,
            title: isMs
                ? 'Cheatsheet & Nota Kilat Bab ${_chapter.number}'
                : 'Chapter ${_chapter.number} Cheatsheet & Quick Notes',
            subtitle: isMs
                ? '${_chapter.effectiveCheatsheet.length} ringkasan formula, definisi & tip pantas'
                : '${_chapter.effectiveCheatsheet.length} key formulas, definitions & quick tips',
            trailingBadge: isMs ? 'Buka' : 'Open',
            isDone: false,
            onTap: () {
              Navigator.of(context).push(
                CupertinoPageRoute(
                  builder: (_) => LearnCheatsheetScreen(
                    course: _course,
                    chapter: _chapter,
                  ),
                ),
              );
            },
          ),
          if (_chapter.localizedSubtopics(lang).isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              isMs ? 'Topik Kecil dalam Bab Ini:' : 'Sub-topics in This Chapter:',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: c.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (int i = 0; i < _chapter.localizedSubtopics(lang).length; i++)
                  ActionChip(
                    avatar: Icon(CupertinoIcons.book, size: 15, color: c.accent),
                    label: Text(
                      '${i + 1}. ${_chapter.localizedSubtopics(lang)[i]}',
                      style: TextStyle(fontSize: 12.5, color: c.textPrimary),
                    ),
                    backgroundColor: c.surface,
                    side: BorderSide(color: c.border),
                    onPressed: _openStudyNotes,
                  ),
              ],
            ),
          ],

          // 2. VIDEO LESSONS (only shown when real playable videos exist)
          if (videos.isNotEmpty) ...[
            LearnSectionHeader(
              title: isMs ? '2. Pelajaran Video' : '2. Video Lessons',
              subtitle: isMs
                  ? 'Tonton kuliah dengan sari kata, kawalan kelajuan & penanda'
                  : 'Stream lectures with subtitles, speed controls & markers',
            ),
            for (int i = 0; i < videos.length; i++) ...[
              _buildActivityRow(
                c: c,
                icon: CupertinoIcons.play_rectangle_fill,
                title: videos[i].title,
                subtitle:
                    '${isMs ? 'Tempoh' : 'Duration'} ${videos[i].durationLabel} \u00B7 ${isMs ? 'Sambung semula disokong' : 'Resume supported'}',
                trailingBadge: learn.isLessonCompleted(videos[i].id)
                    ? (isMs ? 'Ditonton' : 'Watched')
                    : (isMs ? 'Tonton' : 'Watch'),
                isDone: learn.isLessonCompleted(videos[i].id),
                onTap: () => _openVideoLesson(i),
              ),
              if (i + 1 < videos.length) const SizedBox(height: 10),
            ],
          ],

          // 3. INTERACTIVE QUIZZES
          LearnSectionHeader(
            title: isMs ? '3. Kuiz Interaktif' : '3. Interactive Quizzes',
            subtitle: isMs
                ? 'Soalan interaktif langkah demi langkah dengan maklum balas XP'
                : 'Step-by-step interactive questions with instant XP feedback',
          ),
          for (final qz in quizzes) ...[
            _buildActivityRow(
              c: c,
              icon: CupertinoIcons.sparkles,
              title: qz.localizedTitle(lang),
              subtitle:
                  '${qz.questions.length} ${isMs ? 'soalan' : 'questions'} \u00B7 ${isMs ? 'Terbaik' : 'Best'}: ${learn.bestScoreForAssessment(qz.id)}%',
              trailingBadge: learn.bestScoreForAssessment(qz.id) >=
                      qz.config.passingPercentage
                  ? '${learn.bestScoreForAssessment(qz.id)}%'
                  : (isMs ? 'Mula Kuiz' : 'Start Quiz'),
              isDone: learn.bestScoreForAssessment(qz.id) >=
                  qz.config.passingPercentage,
              onTap: () => _openQuizAssessment(qz),
            ),
            const SizedBox(height: 10),
          ],

          // 4. PRACTICE EXERCISES
          LearnSectionHeader(
            title: isMs ? '4. Latihan Praktikal' : '4. Practice Exercises',
            subtitle: isMs
                ? 'Latihan tanpa had masa dengan percubaan tanpa had'
                : 'Untimed problem-solving drills with unlimited retries',
          ),
          for (final ex in practices) ...[
            _buildActivityRow(
              c: c,
              icon: CupertinoIcons.pencil_outline,
              title: ex.localizedTitle(lang),
              subtitle:
                  '${ex.questions.length} ${isMs ? 'latihan' : 'exercises'} \u00B7 ${isMs ? 'Terbaik' : 'Best'}: ${learn.bestScoreForAssessment(ex.id)}%',
              trailingBadge: isMs ? 'Latih' : 'Practice',
              isDone: learn.bestScoreForAssessment(ex.id) >= 60,
              onTap: () => _openQuizAssessment(ex),
            ),
            const SizedBox(height: 10),
          ],

          // 5. CHAPTER TESTS
          LearnSectionHeader(
            title: isMs ? '5. Ujian Bab' : '5. Chapter Tests',
            subtitle: isMs
                ? 'Penilaian penguasaan bermasa untuk bab ini'
                : 'Timed mastery assessment for this chapter',
          ),
          for (final ct in chapterTests) ...[
            _buildActivityRow(
              c: c,
              icon: CupertinoIcons.checkmark_shield_fill,
              title: ct.localizedTitle(lang),
              subtitle:
                  '${ct.questions.length} ${isMs ? 'soalan' : 'questions'} \u00B7 ${isMs ? 'Markah lulus' : 'Passing mark'} ${ct.config.passingPercentage}%',
              trailingBadge: learn.bestScoreForAssessment(ct.id) >=
                      ct.config.passingPercentage
                  ? '${isMs ? 'Lulus' : 'Passed'} (${learn.bestScoreForAssessment(ct.id)}%)'
                  : (isMs ? 'Ambil Ujian' : 'Take Test'),
              isDone: learn.bestScoreForAssessment(ct.id) >=
                  ct.config.passingPercentage,
              onTap: () => _openQuizAssessment(ct),
            ),
            const SizedBox(height: 10),
          ],

          // 6. ADDITIONAL RESOURCES
          const LearnSectionHeader(
            title: '6. Additional Resources',
            subtitle: 'Reference sheets, equations & supplementary materials',
          ),
          for (final res in resources) ...[
            _buildActivityRow(
              c: c,
              icon: CupertinoIcons.folder_badge_plus,
              title: res.title,
              subtitle: '${res.type} \u00B7 ${res.description}',
              trailingBadge: 'Open',
              isDone: false,
              onTap: () => _openAdditionalResource(res, c),
            ),
            const SizedBox(height: 10),
          ],

          const SizedBox(height: 20),

          // Chapter Switcher Footer
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: c.textPrimary,
                    side: BorderSide(color: c.border),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13),
                    ),
                  ),
                  onPressed: _chapterIndex > 0
                      ? () => setState(() => _chapterIndex--)
                      : null,
                  icon: const Icon(CupertinoIcons.chevron_back, size: 16),
                  label: const Text('Previous Chapter'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: c.textPrimary,
                    side: BorderSide(color: c.border),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13),
                    ),
                  ),
                  onPressed: _chapterIndex + 1 < _chapters.length
                      ? () => setState(() => _chapterIndex++)
                      : null,
                  icon: const Icon(CupertinoIcons.chevron_forward, size: 16),
                  label: const Text('Next Chapter'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildActivityRow({
    required LearnColors c,
    required IconData icon,
    required String title,
    required String subtitle,
    required String trailingBadge,
    required bool isDone,
    required VoidCallback onTap,
  }) {
    return LearnSurface(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: isDone ? c.successSoft : c.surfaceElevated,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              icon,
              size: 20,
              color: isDone ? c.success : c.primary,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: LearnTypography.title(c).copyWith(fontSize: 15),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: LearnTypography.caption(c),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          LearnPillBadge(
            label: trailingBadge,
            color: isDone ? c.success : c.onPrimary,
            backgroundColor: isDone ? c.successSoft : c.primary,
          ),
        ],
      ),
    );
  }

}
