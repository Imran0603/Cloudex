import 'dart:io';
import 'dart:math';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../models/quiz_learning_model.dart';
import '../services/btx_package_service.dart';
import '../services/learn_service.dart';
import '../theme/learn_design_system.dart';
import '../studio/studio_subject_path_draft.dart';
import '../widgets/subject_source_files_panel.dart';
import 'learn_chapter_screen.dart';
import 'learn_cheatsheet_screen.dart';
import 'learn_quiz_engine_screen.dart';
import 'learn_study_notes_screen.dart';
import 'learn_video_lesson_screen.dart';

/// Dedicated Subject & Course Page (Task 4 / Sections 5 & 9).
/// Displays subject overview, learning objectives, instructor, duration,
/// difficulty level, Academic Year -> Semester filter, chapter hierarchy,
/// overall learning progress, Continue Learning button, and Final Assessment.
class LearnSubjectScreen extends StatefulWidget {
  final String courseId;
  final LearningTopic? previewCourse;

  const LearnSubjectScreen({
    super.key,
    required this.courseId,
    this.previewCourse,
  });

  @override
  State<LearnSubjectScreen> createState() => _LearnSubjectScreenState();
}

class _LearnSubjectScreenState extends State<LearnSubjectScreen> {
  String _selectedYear = 'All';
  String _selectedSemester = 'All';

  LearningTopic? get _course =>
      widget.previewCourse ?? LearnService.instance.getCourseById(widget.courseId);

  @override
  void initState() {
    super.initState();
    LearnService.instance.recordCourseAccess(widget.courseId);
  }

  List<String> _availableYears(List<LearnChapter> chapters) {
    final set = <String>{};
    for (final ch in chapters) {
      if (ch.academicYear != null && ch.academicYear!.trim().isNotEmpty) {
        set.add(ch.academicYear!.trim());
      }
    }
    return set.toList();
  }

  List<String> _availableSemesters(List<LearnChapter> chapters) {
    final set = <String>{};
    for (final ch in chapters) {
      if (ch.semester != null && ch.semester!.trim().isNotEmpty) {
        set.add(ch.semester!.trim());
      }
    }
    return set.toList();
  }

  Future<void> _exportBtx(LearningTopic course) async {
    try {
      final bytes = await BtxPackageService.getOrBuildBtxArchive(course);
      final tempDir = await getTemporaryDirectory();
      final safe = course.title
          .replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_')
          .toLowerCase();
      final outFile = File('${tempDir.path}/$safe.btx');
      await outFile.writeAsBytes(bytes, flush: true);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(outFile.path)],
          text: 'CloudeX Learn BTX Course Package: ${course.title}',
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not export BTX package: $e')),
      );
    }
  }

  void _openChapter(LearningTopic course, int chapterIndex) {
    Navigator.of(context)
        .push(
          CupertinoPageRoute(
            builder: (_) => LearnChapterScreen(
              course: course,
              initialChapterIndex: chapterIndex,
            ),
          ),
        )
        .then((_) {
      if (mounted) setState(() {});
    });
  }

  void _continueLearning(LearningTopic course) {
    final learn = LearnService.instance;
    final chapters = course.effectiveChapters;
    int targetIdx = 0;
    for (int i = 0; i < chapters.length; i++) {
      if (!learn.isChapterCompleted(chapters[i].id)) {
        targetIdx = i;
        break;
      }
    }
    _openChapter(course, targetIdx);
  }

  void _startMixedChaptersQuiz(LearningTopic course) {
    final learn = LearnService.instance;
    final isMs = learn.preferredLanguage == LearnLanguage.ms;
    final allChapterQs = <QuizQuestion>[];
    final seenIds = <String>{};
    for (final ch in course.effectiveChapters) {
      for (final a in ch.assessments) {
        for (final q in a.questions) {
          if (seenIds.add(q.id)) allChapterQs.add(q);
        }
      }
    }
    for (final q in course.questions) {
      if (seenIds.add(q.id)) allChapterQs.add(q);
    }

    if (allChapterQs.isEmpty) return;

    // Mix previously attempted chapters/questions with fresh ones & shuffle.
    final rng = Random();
    final attemptedAssessmentIds =
        learn.quizAttempts.map((a) => a.assessmentId).toSet();
    final reviewPool = <QuizQuestion>[];
    final freshPool = <QuizQuestion>[];
    for (final ch in course.effectiveChapters) {
      for (final a in ch.assessments) {
        if (attemptedAssessmentIds.contains(a.id)) {
          reviewPool.addAll(a.questions);
        } else {
          freshPool.addAll(a.questions);
        }
      }
    }
    reviewPool.shuffle(rng);
    freshPool.shuffle(rng);

    final mixed = <QuizQuestion>[];
    final pickedIds = <String>{};
    // Interleave fresh + previously practiced questions up to 12 per round.
    final maxCount = min(12, allChapterQs.length);
    int r = 0, f = 0;
    while (mixed.length < maxCount &&
        (r < reviewPool.length || f < freshPool.length)) {
      if (f < freshPool.length) {
        final q = freshPool[f++];
        if (pickedIds.add(q.id)) mixed.add(q);
      }
      if (mixed.length < maxCount && r < reviewPool.length) {
        final q = reviewPool[r++];
        if (pickedIds.add(q.id)) mixed.add(q);
      }
    }
    if (mixed.length < maxCount) {
      final rest = List<QuizQuestion>.from(allChapterQs)..shuffle(rng);
      for (final q in rest) {
        if (mixed.length >= maxCount) break;
        if (pickedIds.add(q.id)) mixed.add(q);
      }
    }
    mixed.shuffle(rng);

    final mixedAssessment = LearnQuizAssessment(
      id: '${course.id}_mixed_all_chapters',
      title: isMs
          ? '${course.title} - Kuiz Campuran Semua Bab'
          : '${course.title} - Mixed All-Chapters Quiz',
      description: isMs
          ? 'Gabungan soalan kuiz terdahulu dan soalan baharu merentas semua bab.'
          : 'Blends previously practiced questions with fresh questions across every chapter.',
      kind: LearnAssessmentKind.interactiveQuiz,
      questions: mixed,
      config: course.gamification.copyWith(
        randomizeQuestions: true,
        enableTimer: false,
        passingPercentage: 65,
        completionBonusXp: 60,
      ),
    );

    Navigator.of(context)
        .push(
          CupertinoPageRoute(
            builder: (_) => LearnQuizEngineScreen(
              course: course,
              chapter: course.effectiveChapters.first,
              assessment: mixedAssessment,
            ),
          ),
        )
        .then((_) {
      if (mounted) setState(() {});
    });
  }

  void _startFinalAssessment(LearningTopic course) {
    final pool = <QuizQuestion>[];
    final seen = <String>{};
    void addAllUnique(List<QuizQuestion> list) {
      for (final q in list) {
        if (seen.add(q.id)) pool.add(q);
      }
    }

    if (course.finalAssessment != null) {
      addAllUnique(course.finalAssessment!.questions);
    }
    if (pool.isEmpty) addAllUnique(course.questions);
    if (pool.isEmpty) {
      for (final ch in course.effectiveChapters) {
        for (final a in ch.assessments) {
          addAllUnique(a.questions);
        }
      }
    }

    if (pool.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No final exam questions available for this subject yet.'),
        ),
      );
      return;
    }

    final finalExam = (course.finalAssessment != null &&
            course.finalAssessment!.questions.isNotEmpty)
        ? course.finalAssessment!
        : LearnQuizAssessment(
            id: '${course.id}_final_exam',
            title: '${course.title} - Comprehensive Final Assessment',
            description: 'Final examination covering all chapters in ${course.title}.',
            kind: LearnAssessmentKind.finalExamination,
            questions: pool,
            config: course.gamification.copyWith(
              enableTimer: true,
              timeLimitSeconds: 600,
              passingPercentage: 65,
              completionBonusXp: 80,
            ),
          );

    Navigator.of(context)
        .push(
          CupertinoPageRoute(
            builder: (_) => LearnQuizEngineScreen(
              course: course,
              chapter: course.effectiveChapters.first,
              assessment: finalExam,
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
    final learn = LearnService.instance;
    final course = _course;

    if (course == null) {
      return Scaffold(
        backgroundColor: c.background,
        appBar: CupertinoNavigationBar(
          backgroundColor: c.surface,
          middle: Text('Subject Not Found',
              style: TextStyle(color: c.textPrimary)),
        ),
        body: Center(
          child: Text('This subject is no longer available.',
              style: LearnTypography.subtitle(c)),
        ),
      );
    }

    final allChapters = course.effectiveChapters;
    final years = _availableYears(allChapters);
    final semesters = _availableSemesters(allChapters);

    final filteredChapters = <({int index, LearnChapter chapter})>[];
    for (int i = 0; i < allChapters.length; i++) {
      final ch = allChapters[i];
      if (_selectedYear != 'All' && ch.academicYear != _selectedYear) {
        continue;
      }
      if (_selectedSemester != 'All' && ch.semester != _selectedSemester) {
        continue;
      }
      filteredChapters.add((index: i, chapter: ch));
    }

    final progress = learn.courseProgress(course.id);
    final progressPct = (progress * 100).round();
    final isEnrolled = learn.enrolledCourseIds.contains(course.id);

    if (c.glassSkeuoDraft) {
      return GlassSkeuoSubjectPathView(
        course: course,
        filteredChapters: filteredChapters,
        progress: progress,
        progressPct: progressPct,
        isEnrolled: isEnrolled,
        onToggleEnroll: () async {
          HapticFeedback.selectionClick();
          await learn.toggleEnrollment(course.id);
          if (mounted) setState(() {});
        },
        onExportBtx: () => _exportBtx(course),
        onStartMixedQuiz: () => _startMixedChaptersQuiz(course),
        onStartFinalAssessment: () => _startFinalAssessment(course),
        onOpenChapter: (idx, tab) => _openChapterWithTab(course, idx, formatTab: tab),
        onLanguageChanged: () {
          if (mounted) setState(() {});
        },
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
          course.courseCode,
          style: TextStyle(color: c.textPrimary, fontWeight: FontWeight.w600),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: () => _exportBtx(course),
              child: Icon(CupertinoIcons.share, color: c.accent, size: 19),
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
          // Subject Metadata Pills
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              LearnPillBadge(
                label: course.category,
                icon: CupertinoIcons.square_grid_2x2,
              ),
              LearnPillBadge(
                label: course.difficultyLevel,
                color: c.textSecondary,
                backgroundColor: c.surfaceSecondary,
              ),
              if (course.academicYear != null)
                LearnPillBadge(
                  label: course.academicYear!,
                  color: c.textSecondary,
                  backgroundColor: c.surfaceSecondary,
                ),
              if (course.semester != null)
                LearnPillBadge(
                  label: course.semester!,
                  color: c.textSecondary,
                  backgroundColor: c.surfaceSecondary,
                ),
              LearnPillBadge(
                label: course.estimatedDuration,
                icon: CupertinoIcons.clock,
                color: c.textSecondary,
                backgroundColor: c.surfaceSecondary,
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Subject Title & Description
          Text(
            course.localizedTitle(learn.langCode),
            style: LearnTypography.largeTitle(c),
          ),
          const SizedBox(height: 8),
          Text(
            () {
              final s = course.localizedSummary(learn.langCode);
              if (s.startsWith('{en:') && s.contains('ms:')) {
                final m = RegExp(
                  r'\{en:\s*([\s\S]*?),\s*ms:\s*([\s\S]*?)\}$',
                ).firstMatch(s);
                if (m != null) {
                  return learn.preferredLanguage == LearnLanguage.ms
                      ? m.group(2)!.trim()
                      : m.group(1)!.trim();
                }
              }
              return s;
            }(),
            style: LearnTypography.subtitle(c),
          ),
          const SizedBox(height: 12),

          // Instructor & Course Info Row
          Row(
            children: [
              Icon(CupertinoIcons.person_crop_circle,
                  size: 17, color: c.textSecondary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Instructor: ${course.author ?? "BYTEX Faculty"}',
                  style: LearnTypography.caption(c),
                ),
              ),
              CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: const Size(44, 28),
                onPressed: () async {
                  HapticFeedback.selectionClick();
                  await learn.toggleEnrollment(course.id);
                  if (mounted) setState(() {});
                },
                child: Text(
                  isEnrolled ? 'Enrolled âœ“' : '+ Add to My Courses',
                  style: TextStyle(
                    color: isEnrolled ? c.success : c.accent,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 18),

          // Overall Learning Progress & Continue Learning CTA
          LearnSurface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('Overall Learning Progress',
                        style: LearnTypography.title(c).copyWith(fontSize: 15)),
                    const Spacer(),
                    Text(
                      '$progressPct%',
                      style: TextStyle(
                        color: LearnCategories.progress.ink(c.isDark),
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                AnimatedProgressBar(
                  value: progress,
                  height: 7.5,
                  color: LearnCategories.progress.solid,
                ),
                const SizedBox(height: 16),
                CloudeXPrimaryButton(
                  label: progress > 0 && progress < 1.0
                      ? 'Continue Learning'
                      : (progress >= 1.0
                          ? 'Review Course Chapters'
                          : 'Start Course'),
                  expand: true,
                  backgroundColor: LearnCategories.quiz.solid,
                  foregroundColor: LearnCategories.quiz.onSolid,
                  onPressed: () => _continueLearning(course),
                ),
              ],
            ),
          ),

          // Learning Objectives (if present)
          if (course.learningObjectives.isNotEmpty) ...[
            const LearnSectionHeader(title: 'Learning Objectives'),
            LearnSurface(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final obj in course.learningObjectives)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 9),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(CupertinoIcons.checkmark_alt_circle_fill,
                              size: 16, color: c.accent),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(obj, style: LearnTypography.subtitle(c).copyWith(color: c.textPrimary)),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],

          // Academic Year & Semester Filter (when course uses Academic Hierarchy)
          if (years.isNotEmpty || semesters.isNotEmpty) ...[
            const LearnSectionHeader(
              title: 'Academic Organisation',
              subtitle: 'Filter chapters by Academic Year and Semester',
            ),
            if (years.isNotEmpty)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final yr in ['All', ...years])
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(yr == 'All' ? 'All Years' : yr),
                          selected: _selectedYear == yr,
                          onSelected: (_) => setState(() => _selectedYear = yr),
                        ),
                      ),
                  ],
                ),
              ),
            if (semesters.isNotEmpty) ...[
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final sem in ['All', ...semesters])
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(sem == 'All' ? 'All Semesters' : sem),
                          selected: _selectedSemester == sem,
                          onSelected: (_) =>
                              setState(() => _selectedSemester = sem),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],

          // Available Chapters List
          LearnSectionHeader(
            title: 'Available Chapters (${filteredChapters.length})',
            subtitle:
                'Select any chapter to access Study Notes, Video Lessons & Quizzes',
          ),
          for (final entry in filteredChapters) ...[
            _buildChapterCard(course, entry.index, entry.chapter, c, learn),
            const SizedBox(height: 12),
          ],

          // Original Subject Source Files (Slides / PDFs / Images)
          LearnSectionHeader(
            title: learn.preferredLanguage == LearnLanguage.ms
                ? 'Fail Asal Subjek (Slide / PDF / Gambar)'
                : 'Original Subject Files (Slides / PDF / Images)',
            subtitle: learn.preferredLanguage == LearnLanguage.ms
                ? 'Muat naik atau buka slide, PDF & gambar rujukan subjek ini'
                : 'Upload or view original slides, PDFs & images for this subject',
          ),
          SubjectSourceFilesPanel(
            course: course,
            onChanged: () {
              if (mounted) setState(() {});
            },
          ),

          // Mixed All-Chapters Quiz + Master Cheatsheet
          LearnSectionHeader(
            title: learn.preferredLanguage == LearnLanguage.ms
                ? 'Ulang Kaji & Kuiz Campuran Semua Bab'
                : 'Cross-Chapter Review & Cheatsheet',
            subtitle: learn.preferredLanguage == LearnLanguage.ms
                ? 'Gabungkan semua bab: kuiz campuran rawak & nota kilat lengkap'
                : 'Combine every chapter: randomized mixed quiz & complete cheatsheet',
          ),
          LearnSurface(
            onTap: () => _startMixedChaptersQuiz(course),
            borderColor: c.accent.withValues(alpha: 0.4),
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: c.accentSoft,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(
                    CupertinoIcons.shuffle,
                    color: c.accent,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        learn.preferredLanguage == LearnLanguage.ms
                            ? 'Kuiz Campuran Semua Bab (Rawak)'
                            : 'Mixed All-Chapters Quiz (Shuffled)',
                        style: LearnTypography.title(c).copyWith(fontSize: 15.5),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        learn.preferredLanguage == LearnLanguage.ms
                            ? 'Campur soalan lama & baharu dari semua ${course.effectiveChapters.length} bab'
                            : 'Mixes past & fresh questions across all ${course.effectiveChapters.length} chapters',
                        style: LearnTypography.caption(c),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(CupertinoIcons.chevron_forward,
                    color: c.textMuted, size: 17),
              ],
            ),
          ),
          const SizedBox(height: 12),
          LearnSurface(
            onTap: () {
              Navigator.of(context).push(
                CupertinoPageRoute(
                  builder: (_) => LearnCheatsheetScreen(course: course),
                ),
              );
            },
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: c.accentSoft,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(
                    CupertinoIcons.bolt_fill,
                    color: c.accent,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        learn.preferredLanguage == LearnLanguage.ms
                            ? 'Cheatsheet Lengkap Semua Bab'
                            : 'All-Chapters Master Cheatsheet',
                        style: LearnTypography.title(c).copyWith(fontSize: 15.5),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        learn.preferredLanguage == LearnLanguage.ms
                            ? 'Himpunan formula, definisi & tip penting dari semua bab'
                            : 'All key formulas, definitions & quick tips combined',
                        style: LearnTypography.caption(c),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(CupertinoIcons.chevron_forward,
                    color: c.textMuted, size: 17),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Comprehensive Final Assessment Section (Section 9)
          const LearnSectionHeader(
            title: 'Final Assessment',
            subtitle: 'Comprehensive examination covering the entire subject',
          ),
          LearnSurface(
            onTap: () => _startFinalAssessment(course),
            borderColor: c.accent.withValues(alpha: 0.45),
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: c.accentSoft,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(
                    CupertinoIcons.rosette,
                    color: c.accent,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        course.finalAssessment?.title ??
                            '${course.title} - Final Examination',
                        style: LearnTypography.title(c).copyWith(fontSize: 15.5),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${(course.finalAssessment?.questions ?? course.questions).length} questions \u00B7 Best Score: ${learn.bestScoreForAssessment(course.finalAssessment?.id ?? '${course.id}_final_exam')}%',
                        style: LearnTypography.caption(c),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(CupertinoIcons.chevron_forward,
                    color: c.textMuted, size: 17),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChapterCard(
    LearningTopic course,
    int chapterIndex,
    LearnChapter ch,
    LearnColors c,
    LearnService learn,
  ) {
    final isDone = learn.isChapterCompleted(ch.id);
    final readingPct = (learn.readingProgressForChapter(ch.id) * 100).round();

    return LearnSurface(
      onTap: () => _openChapter(course, chapterIndex),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: isDone ? c.successSoft : c.accentSoft,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Center(
              child: isDone
                  ? Icon(CupertinoIcons.checkmark_alt,
                      color: c.success, size: 18)
                  : Text(
                      '${ch.number}',
                      style: TextStyle(
                        color: c.accent,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (ch.academicYear != null || ch.semester != null) ...[
                  Text(
                    [
                      if (ch.academicYear != null) ch.academicYear!,
                      if (ch.semester != null) ch.semester!,
                    ].join(' \u00B7 '),
                    style: LearnTypography.overline(c).copyWith(color: c.accent),
                  ),
                  const SizedBox(height: 3),
                ],
                Text(ch.title, style: LearnTypography.title(c).copyWith(fontSize: 15.5)),
                if (ch.description.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    ch.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: LearnTypography.caption(c),
                  ),
                ],
                const SizedBox(height: 10),
                Wrap(
                  spacing: 12,
                  runSpacing: 6,
                  children: [
                    _buildMiniMeta(c, CupertinoIcons.doc_text, 'Notes ($readingPct%)'),
                    _buildMiniMeta(c, CupertinoIcons.film, 'Video'),
                    _buildMiniMeta(c, CupertinoIcons.check_mark_circled, 'Quiz & Test'),
                    _buildMiniMeta(
                        c, CupertinoIcons.clock, ch.estimatedDuration),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Icon(CupertinoIcons.chevron_forward,
                color: c.textMuted, size: 16),
          ),
        ],
      ),
    );
  }

  Widget _buildMiniMeta(LearnColors c, IconData icon, String text) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: c.textMuted),
        const SizedBox(width: 4),
        Text(
          text,
          style: TextStyle(
            color: c.textSecondary,
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }

  void _openChapterWithTab(LearningTopic course, int chapterIndex, {int formatTab = 0}) {
    Navigator.of(context)
        .push(
          CupertinoPageRoute(
            builder: (_) => LearnChapterScreen(
              course: course,
              initialChapterIndex: chapterIndex,
              initialFormatTab: formatTab,
            ),
          ),
        )
        .then((_) {
      if (mounted) setState(() {});
    });
  }
}
