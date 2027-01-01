import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/quiz_learning_model.dart';
import '../services/account_service.dart';
import '../services/learn_service.dart';
import '../services/ota_notification_service.dart';
import '../services/system_notice_service.dart';
import '../theme/learn_design_system.dart';
import '../widgets/course_join_sheets.dart';
import 'btx_quiz_demo_lab_screen.dart';
import 'btx_studio_screen.dart';
import 'cloudex_ai_chat_screen.dart';
import 'learn_analytics_screen.dart';
import 'learn_chapter_screen.dart';
import 'learn_management_screen.dart';
import 'learn_play_screen.dart';
import 'learn_profile_screen.dart';
import 'learn_quiz_engine_screen.dart';
import 'learn_social_screens.dart';
import 'learn_subject_screen.dart';

/// CloudeX Learn 4-tab hub upgraded to the Solid Crimson & Dark Design System:
/// 0: Home (Compact profile & XPBadge, Resume banner, ProgressCard, Enrolled Subject strip, 2-col QuizCard grid, Recent Learning Activity)
/// 1: Subject (LearnSearchField, LearnFilterChip strip including Saved bookmarks, consistent CourseCard directory)
/// 2: Play (Solid Crimson practice arena, Mistake Clinic, Arcade, Math Labs & Simulators)
/// 3: Profile (Solid Crimson profile & settings hub)
class LearningHubScreen extends StatefulWidget {
  final int initialTab;
  final bool initialSavedOnly;
  final bool previewCovers;
  const LearningHubScreen({
    super.key,
    this.initialTab = 0,
    this.initialSavedOnly = false,
    this.previewCovers = true,
  });

  @override
  State<LearningHubScreen> createState() => _LearningHubScreenState();
}

class _LearningHubScreenState extends State<LearningHubScreen> {
  final LearnService _learn = LearnService.instance;
  final TextEditingController _searchController = TextEditingController();

  int _currentTab = 0;
  String _selectedCategory = 'All';
  int _subjectSortMode = 0; // 0 = Default, 1 = Enrolled First, 2 = A-Z
  String? _selectedEnrolledCourseId;
  String _searchQuery = '';
  bool _isLoading = true;
  bool _isMorphingEnrolled = false;
  final Map<String, GlobalKey> _enrolledTileKeys = {};

  static const List<LearnBottomNavItemData> _bottomNavItems = [
    LearnBottomNavItemData(
      icon: CupertinoIcons.house,
      activeIcon: CupertinoIcons.house_fill,
      label: 'Home',
      category: LearnCategories.quiz,
    ),
    LearnBottomNavItemData(
      icon: CupertinoIcons.book,
      activeIcon: CupertinoIcons.book_fill,
      label: 'Subject',
      category: LearnCategories.notes,
    ),
    LearnBottomNavItemData(
      icon: CupertinoIcons.play,
      activeIcon: CupertinoIcons.play_fill,
      label: 'Play',
      category: LearnCategories.dailyChallenge,
    ),
    LearnBottomNavItemData(
      icon: CupertinoIcons.person,
      activeIcon: CupertinoIcons.person_fill,
      label: 'Profile',
      category: LearnCategories.profile,
    ),
  ];

  @override
  void initState() {
    super.initState();
    _currentTab = widget.initialTab.clamp(0, 3);
    if (widget.initialSavedOnly) {
      _selectedCategory = 'Saved';
    }
    _learn.addListener(_onServiceUpdated);
    AccountService.instance.addListener(_onServiceUpdated);
    _initLearn();
  }

  @override
  void dispose() {
    _learn.removeListener(_onServiceUpdated);
    AccountService.instance.removeListener(_onServiceUpdated);
    _searchController.dispose();
    super.dispose();
  }

  void _onServiceUpdated() {
    if (mounted) setState(() {});
  }

  Future<void> _initLearn() async {
    await _learn.ensureInitialized();
    if (mounted) {
      setState(() => _isLoading = false);
    }
  }

  void _openSubject(LearningTopic course) {
    HapticFeedback.selectionClick();
    Navigator.of(context)
        .push(LearnMotion.route(LearnSubjectScreen(courseId: course.id)))
        .then((_) {
      if (mounted) {
        setState(() {
          _isMorphingEnrolled = false;
        });
      }
    });
  }

  void _resumeContinueLearning(LearningTopic course, LearnChapter chapter) {
    HapticFeedback.selectionClick();
    Navigator.of(context)
        .push(
          LearnMotion.route(
            LearnChapterScreen(
              course: course,
              initialChapterIndex: (chapter.number - 1)
                  .clamp(0, course.effectiveChapters.length - 1),
            ),
          ),
        )
        .then((_) {
      if (mounted) {
        setState(() {
          _isMorphingEnrolled = false;
        });
      }
    });
  }

  void _resumeInterruptedQuiz(InterruptedQuizSession session) {
    final course = _learn.getCourseById(session.courseId);
    if (course == null) {
      _learn.saveInterruptedQuizSession(null);
      return;
    }
    final chapter = course.effectiveChapters.firstWhere(
      (c) => c.id == session.chapterId,
      orElse: () => course.effectiveChapters.first,
    );
    final assessment = chapter.assessments.firstWhere(
      (a) => a.id == session.assessmentId,
      orElse: () =>
          course.finalAssessment ??
          LearnQuizAssessment(
            id: session.assessmentId,
            title: session.assessmentTitle,
            kind: LearnAssessmentKind.interactiveQuiz,
            questions: course.questions,
          ),
    );
    Navigator.of(context)
        .push(
          LearnMotion.route(
            LearnQuizEngineScreen(
              course: course,
              chapter: chapter,
              assessment: assessment,
              resumeSession: session,
            ),
          ),
        )
        .then((_) {
      if (mounted) {
        setState(() {
          _isMorphingEnrolled = false;
        });
      }
    });
  }

  Future<void> _joinPrivateCourse() async {
    final joined = await showJoinCourseSheet(context);
    if (joined != null && mounted) {
      await _learn.reloadCoursesFromStorage();
      if (mounted) setState(() {});
    }
  }

  Future<void> _importBtxPackage() async {
    await BtxStudioScreen.launchImportFlow(
      context,
      validateOnly: false,
      onImported: () {
        _learn.reloadCoursesFromStorage();
        if (mounted) setState(() {});
      },
    );
  }

  Future<void> _syncWebCourses() async {
    final count = await _learn.syncWebPortalCourses();
    if (!mounted) return;
    _showInfoDialog(
      title: 'Web Portal Sync',
      message: count > 0
          ? 'Synced $count course(s) from bytex.work into CloudeX Learn.'
          : 'All web courses are already up to date.',
    );
  }

  Future<void> _openWebQuizByLink() async {
    final controller = TextEditingController();
    final input = await showCupertinoDialog<String>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Open Web Quiz'),
        content: Padding(
          padding: const EdgeInsets.only(top: 10),
          child: CupertinoTextField(
            controller: controller,
            placeholder: 'Paste bytex.work/quiz/... or code',
            autofocus: true,
          ),
        ),
        actions: [
          CupertinoDialogAction(
            child: const Text('Cancel'),
            onPressed: () => Navigator.of(ctx).pop(),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            child: const Text('Open'),
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
          ),
        ],
      ),
    );
    controller.dispose();
    if (input == null || input.isEmpty) return;

    final result = await _learn.fetchSharedWebQuiz(input);
    if (!mounted) return;
    if (result == null) {
      _showInfoDialog(
        title: 'Quiz Not Found',
        message: 'Could not load that shared web quiz. Check the link or code.',
      );
      return;
    }
    Navigator.of(context).push(
      CupertinoPageRoute(
        builder: (_) => LearnQuizEngineScreen(
          course: result.course,
          chapter: result.chapter,
          assessment: result.quiz,
        ),
      ),
    );
  }

  void _showInfoDialog({required String title, required String message}) {
    showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text(title),
        content: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(message),
        ),
        actions: [
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  void _startMistakeReviewSession(List<QuizQuestion> mistakes) {
    if (mistakes.isEmpty || _learn.activeCourses.isEmpty) return;
    HapticFeedback.selectionClick();
    final anchorCourse =
        _learn.getCourseById(_learn.lastAccessedCourseId) ??
            _learn.activeCourses.first;
    final anchorChapter = anchorCourse.effectiveChapters.isNotEmpty
        ? anchorCourse.effectiveChapters.first
        : LearnChapter(
            id: 'mistake_review_ch',
            number: 1,
            title: 'Mistake Clinic',
            description: 'Targeted mastery review of missed questions.',
            noteBlocks: const [],
          );
    final isMs = _learn.preferredLanguage == LearnLanguage.ms;
    final reviewQuestions = mistakes.take(15).toList();
    Navigator.of(context)
        .push(
          LearnMotion.route(
            LearnQuizEngineScreen(
              course: anchorCourse,
              chapter: anchorChapter,
              markChapterCompletedOnPass: false,
              assessment: LearnQuizAssessment(
                id: 'mistake_clinic_${DateTime.now().millisecondsSinceEpoch}',
                title: isMs
                    ? 'Klinik Kesilapan (${reviewQuestions.length} Soalan)'
                    : 'Mistake Clinic (${reviewQuestions.length} Questions)',
                kind: LearnAssessmentKind.practiceExercise,
                questions: reviewQuestions,
                config: const GamificationConfig(
                  enableXp: true,
                  xpPerCorrectAnswer: 15,
                  completionBonusXp: 35,
                  passingPercentage: 70,
                  randomizeQuestions: false,
                ),
              ),
            ),
          ),
        )
        .then((_) {
      if (mounted) setState(() {});
    });
  }

  void _openQuizDirectly(
    LearningTopic course,
    LearnChapter chapter,
    LearnQuizAssessment assessment,
  ) {
    HapticFeedback.selectionClick();
    Navigator.of(context)
        .push(
          LearnMotion.route(
            LearnQuizEngineScreen(
              course: course,
              chapter: chapter,
              assessment: assessment,
            ),
          ),
        )
        .then((_) {
      if (mounted) {
        setState(() {
          _isMorphingEnrolled = false;
        });
      }
    });
  }

  void _openSubjectMenu() {
    final c = LearnColors.of(context);
    if (c.glassSkeuoDraft) {
      final isMs = _learn.preferredLanguage == LearnLanguage.ms;
      showModalBottomSheet<void>(
        context: context,
        backgroundColor: Colors.transparent,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setModalState) {
            Widget sortPill(int mode, String label) {
              final active = _subjectSortMode == mode;
              return GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _subjectSortMode = mode);
                  setModalState(() {});
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: active ? c.primary : Colors.transparent,
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Text(
                    label,
                    style: TextStyle(
                      color: active ? c.onPrimary : c.textSecondary,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              );
            }

            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                  decoration: BoxDecoration(
                    color: c.surface,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: c.border),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 32,
                        height: 3.5,
                        decoration: BoxDecoration(
                          color: c.border,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      const SizedBox(height: 12),
                      // Row 1: Sort Subjects (Default | Enrolled | A-Z)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            Text(
                              isMs ? 'Susun' : 'Sort',
                              style: TextStyle(
                                color: c.textSecondary,
                                fontSize: 12.8,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const Spacer(),
                            Container(
                              padding: const EdgeInsets.all(2.5),
                              decoration: BoxDecoration(
                                color: c.surfaceSecondary,
                                borderRadius: BorderRadius.circular(9),
                                border: Border.all(
                                  color: c.border.withValues(alpha: 0.7),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  sortPill(0, isMs ? 'Asal' : 'Default'),
                                  sortPill(1, isMs ? 'Daftar' : 'Enrolled'),
                                  sortPill(2, 'A-Z'),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      Divider(color: c.divider, height: 14),
                      // Row 2: Join Shared Quiz Code
                      InkWell(
                        borderRadius: BorderRadius.circular(9),
                        onTap: () {
                          Navigator.of(ctx).pop();
                          _openWebQuizByLink();
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Row(
                            children: [
                              Icon(
                                CupertinoIcons.link,
                                size: 16,
                                color: c.primary,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  isMs ? 'Sertai Kod Kuiz' : 'Join Quiz Code',
                                  style: TextStyle(
                                    color: c.textPrimary,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Icon(
                                CupertinoIcons.chevron_forward,
                                size: 14,
                                color: c.textMuted,
                              ),
                            ],
                          ),
                        ),
                      ),
                      // Row 3: Refresh Subjects
                      InkWell(
                        borderRadius: BorderRadius.circular(9),
                        onTap: () {
                          Navigator.of(ctx).pop();
                          _syncWebCourses();
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Row(
                            children: [
                              Icon(
                                CupertinoIcons.refresh,
                                size: 16,
                                color: c.textSecondary,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  isMs ? 'Muat Semula Subjek' : 'Refresh Subjects',
                                  style: TextStyle(
                                    color: c.textPrimary,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      );
      return;
    }

    showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: const Text('Subject & BTX Actions'),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.of(ctx).pop();
              _joinPrivateCourse();
            },
            child: const Text('Join Course by Code / QR'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.of(ctx).pop();
              _importBtxPackage();
            },
            child: const Text('Import .btx / .zip Package'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.of(ctx).pop();
              _syncWebCourses();
            },
            child: const Text('Sync Courses from Cloud'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.of(ctx).pop();
              _openWebQuizByLink();
            },
            child: const Text('Open Shared Quiz Link / Code'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.of(ctx).pop();
              Navigator.of(context).push(
                CupertinoPageRoute(builder: (_) => const BtxStudioScreen()),
              );
            },
            child: const Text('BTX Studio'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.of(ctx).pop();
              Navigator.of(context).push(
                CupertinoPageRoute(
                    builder: (_) => const BtxQuizDemoLabScreen()),
              );
            },
            child: const Text('Quiz Demo Lab & Playground'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.of(ctx).pop();
              Navigator.of(context).push(
                CupertinoPageRoute(
                  builder: (_) => const Scaffold(
                    body: SafeArea(child: LearnAnalyticsScreen()),
                  ),
                ),
              );
            },
            child: const Text('Learning Analytics'),
          ),
          if (_learn.currentRole.canManageCourses)
            CupertinoActionSheetAction(
              onPressed: () {
                Navigator.of(ctx).pop();
                Navigator.of(context).push(
                  CupertinoPageRoute(
                    builder: (_) => const LearnManagementScreen(),
                  ),
                );
              },
              child: const Text('Course Management'),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Cancel'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);

    return Scaffold(
      backgroundColor: c.background,
      extendBody: c.glassSkeuoDraft,
      body: StitchDotGridBackdrop(
        child: SafeArea(
          bottom: false,
          child: _isLoading
              ? const LearnLoadingState(label: 'Loading CloudeX Learn...')
              : LearnMotion.reduceMotion(context)
                  ? IndexedStack(
                      index: _currentTab,
                      children: [
                        _buildHomeTab(c),
                        _buildSubjectTab(c),
                        const LearnPlayScreen(),
                        const LearnProfileScreen(),
                      ],
                    )
                  : TweenAnimationBuilder<double>(
                      key: ValueKey<int>(_currentTab),
                      tween: Tween<double>(begin: 0.92, end: 1.0),
                      duration: LearnMotion.switchDuration,
                      curve: LearnMotion.standardCurve,
                      builder: (context, opacity, child) {
                        return Opacity(opacity: opacity, child: child);
                      },
                      child: IndexedStack(
                        index: _currentTab,
                        children: [
                          _buildHomeTab(c),
                          _buildSubjectTab(c),
                          const LearnPlayScreen(),
                          const LearnProfileScreen(),
                        ],
                      ),
                    ),
        ),
      ),
      bottomNavigationBar: _isLoading
          ? null
          : LearnBottomNavigationBar(
              currentIndex: _currentTab,
              items: _bottomNavItems,
              onTap: (index) {
                HapticFeedback.selectionClick();
                setState(() => _currentTab = index);
              },
            ),
    );
  }

  String? _draftCoverFor(LearningTopic? course) {
    if (!widget.previewCovers || course == null) return null;
    final locTitles = course.titleLocalized?.values.join(' ') ?? '';
    final hay =
        '${course.courseCode} ${course.category} ${course.title} $locTitles'
            .toLowerCase();
    if (hay.contains('program') ||
        hay.contains('emk') ||
        hay.contains('code') ||
        hay.contains('comp') ||
        hay.contains('cloud')) {
      return 'assets/images/subjects/subj_programming.jpg';
    }
    if (hay.contains('math') ||
        hay.contains('matematik') ||
        hay.contains('calc') ||
        hay.contains('kalkulus') ||
        hay.contains('pembezaan') ||
        hay.contains('pengamiran') ||
        hay.contains('differentiat') ||
        hay.contains('integrat') ||
        hay.contains('mth') ||
        hay.contains('imq') ||
        hay.contains('algebra') ||
        hay.contains('matriks') ||
        hay.contains('vektor') ||
        hay.contains('trigon') ||
        hay.contains('statistik')) {
      return 'assets/images/subjects/subj_math.jpg';
    }
    if (hay.contains('electr') ||
        hay.contains('circuit') ||
        hay.contains('litar') ||
        hay.contains('eee') ||
        hay.contains('ece') ||
        hay.contains('fizik') ||
        hay.contains('phys')) {
      return 'assets/images/subjects/subj_electrical.jpg';
    }
    return 'assets/images/subjects/subj_science.jpg';
  }

  Widget _buildHomeTab(LearnColors c) {
    final account = AccountService.instance.account;
    final displayName = account.displayName.trim().isEmpty
        ? 'Student'
        : account.displayName.trim();
    final level = _learn.levelInfo;
    final lang = _learn.langCode;

    final continueCourse = _learn.getCourseById(_learn.lastAccessedCourseId) ??
        (_learn.activeCourses.isNotEmpty ? _learn.activeCourses.first : null);
    final continueChapter = continueCourse != null
        ? (_learn.getChapterById(
                continueCourse.id, _learn.lastAccessedChapterId) ??
            (continueCourse.effectiveChapters.isNotEmpty
                ? continueCourse.effectiveChapters.first
                : null))
        : null;
    final continueProg = continueCourse != null
        ? _learn.courseProgress(continueCourse.id)
        : 0.0;
    final continuePct = (continueProg * 100).round();

    final enrolledList =
        _learn.myCourses.isNotEmpty ? _learn.myCourses : _learn.activeCourses;

    final selectedEnrolled = _selectedEnrolledCourseId != null
        ? enrolledList
            .where((c) => c.id == _selectedEnrolledCourseId)
            .firstOrNull
        : null;

    final quizSourceCourses = selectedEnrolled != null
        ? [selectedEnrolled]
        : _learn.activeCourses;

    final quizCards = <({
      LearningTopic course,
      LearnChapter chapter,
      int chapterIndex,
      LearnQuizAssessment assessment,
      int assessmentIndexInChapter,
      int bestPct,
    })>[];
    for (final course in quizSourceCourses) {
      final chapters = course.effectiveChapters;
      for (int chIdx = 0; chIdx < chapters.length; chIdx++) {
        final ch = chapters[chIdx];
        final assessList = ch.assessments.isNotEmpty
            ? ch.assessments
            : [
                if (course.finalAssessment != null) course.finalAssessment!,
              ];
        for (int qzIdx = 0; qzIdx < assessList.length; qzIdx++) {
          final qz = assessList[qzIdx];
          quizCards.add((
            course: course,
            chapter: ch,
            chapterIndex: chIdx,
            assessment: qz,
            assessmentIndexInChapter: qzIdx,
            bestPct: _learn.bestScoreForAssessment(qz.id),
          ));
          if (selectedEnrolled == null && quizCards.length >= 8) break;
        }
        if (selectedEnrolled == null && quizCards.length >= 8) break;
      }
      if (selectedEnrolled == null && quizCards.length >= 8) break;
    }

    final recentHistory = _learn.quizAttempts.take(3).toList();

    final hasAvatar = account.avatarPath != null &&
        account.avatarPath!.isNotEmpty &&
        File(account.avatarPath!).existsSync();

    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: LearnResponsive.maxContentWidth(context),
        ),
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.fromLTRB(18, 8, 18, c.glassSkeuoDraft ? 104 : 32),
          children: [
            // 1. Compact Profile & XP Header (Back button removed as requested)
            Row(
              children: [
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    onTap: () => setState(() => _currentTab = 3),
                    behavior: HitTestBehavior.opaque,
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: c.surfaceElevated,
                        shape: BoxShape.circle,
                        border: Border.all(color: c.divider, width: 1.2),
                        image: hasAvatar
                            ? DecorationImage(
                                image: FileImage(File(account.avatarPath!)),
                                fit: BoxFit.cover,
                              )
                            : null,
                      ),
                      alignment: Alignment.center,
                      child: hasAvatar
                          ? null
                          : Icon(
                              CupertinoIcons.person,
                              color: c.textPrimary,
                              size: 21,
                            ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: LearnTypography.title(c),
                      ),
                      const SizedBox(height: 3),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 2.5,
                        ),
                        decoration: BoxDecoration(
                          color: c.surface,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: c.divider, width: 1.0),
                        ),
                        child: Text(
                          'LEVEL ${level.level}',
                          style: TextStyle(
                            color: c.textSecondary,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (c.glassSkeuoDraft)
                  LearnTactileCard(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      LearnJoinCodeSheet.show(context);
                    },
                    pressedScale: 0.94,
                    child: Container(
                      height: 36,
                      padding: const EdgeInsets.symmetric(horizontal: 11),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: c.isDark
                              ? [const Color(0xFF232934), const Color(0xFF171B23)]
                              : [const Color(0xFFFFFFFF), const Color(0xFFF0F3F8)],
                        ),
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(color: c.divider, width: 1.0),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            CupertinoIcons.qrcode_viewfinder,
                            color: c.primary,
                            size: 15,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            'Join Code',
                            style: TextStyle(
                              color: c.textPrimary,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  Tooltip(
                    message: 'Search',
                    child: LearnTactileCard(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        Navigator.of(context).push(
                          LearnMotion.route(const LearnGlobalSearchScreen()),
                        );
                      },
                      pressedScale: 0.94,
                      child: Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: c.surface,
                          shape: BoxShape.circle,
                          border: Border.all(color: c.divider, width: 1.0),
                        ),
                        alignment: Alignment.center,
                        child: Icon(
                          CupertinoIcons.search,
                          color: c.textPrimary,
                          size: 18,
                        ),
                      ),
                    ),
                  ),
                const SizedBox(width: 8),
                XPBadge(
                  xp: _learn.totalXp,
                  suffix: 'XP',
                  onTap: () => setState(() => _currentTab = 3),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // 2. Continue Learning / In-Progress Quiz Console Card (matching sketch)
            if (_learn.interruptedSession != null) ...[
              Builder(builder: (context) {
                final session = _learn.interruptedSession!;
                final sessionCourse = _learn.getCourseById(session.courseId);
                return ProgressCard(
                  headerLabel: 'Continue',
                  subjectTitle: sessionCourse?.localizedTitle(lang) ?? 'Quiz',
                  chapterTitle: session.assessmentTitle,
                  progressRatio: 0.45,
                  statusLabel: 'Almost There',
                  icon: CupertinoIcons.play_arrow_solid,
                  iconAccentColor: LearnCategories.quiz.ink(c.isDark),
                  category: LearnCategories.quiz,
                  imageUrl: _draftCoverFor(sessionCourse),
                  onTap: () => _resumeInterruptedQuiz(session),
                );
              }),
              const SizedBox(height: 18),
            ] else if (continueCourse != null && continueChapter != null) ...[
              Builder(builder: (context) {
                final contPalette = LearnSubjectPalette.forKey(
                  '${continueCourse.category} ${continueCourse.title}',
                  c,
                );
                final statusLabel = continuePct >= 100
                    ? 'Completed'
                    : continuePct >= 50
                        ? 'Almost There'
                        : continuePct > 0
                            ? 'In Progress'
                            : 'Ready to Start';
                return ProgressCard(
                  headerLabel: 'Continue',
                  subjectTitle: continueCourse.localizedTitle(lang),
                  chapterTitle:
                      '${continueCourse.localizedTitle(lang)} Chapter ${continueChapter.number}',
                  progressRatio: continueProg,
                  statusLabel: statusLabel,
                  icon: contPalette.icon,
                  iconAccentColor: contPalette.accentInk,
                  category: LearnCategories.notes,
                  imageUrl: _draftCoverFor(continueCourse),
                  onTap: () =>
                      _resumeContinueLearning(continueCourse, continueChapter),
                );
              }),
              const SizedBox(height: 18),
            ],

            // 3. Smart Mastery Streak & Mistake Clinic Strip (real learner telemetry only)
            Builder(builder: (context) {
              final mistakes = _learn.getMistakeQuestions();
              final streak = _learn.streakDays;
              final isMs = _learn.preferredLanguage == LearnLanguage.ms;
              if (mistakes.isEmpty && streak <= 0) {
                return const SizedBox.shrink();
              }
              return Padding(
                padding: const EdgeInsets.only(bottom: 18),
                child: LearnSurface(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  onTap: mistakes.isNotEmpty
                      ? () => _startMistakeReviewSession(mistakes)
                      : () => setState(() => _currentTab = 2),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: mistakes.isNotEmpty
                              ? c.warning.withValues(alpha: 0.14)
                              : c.primary.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(
                            color: mistakes.isNotEmpty
                                ? c.warning.withValues(alpha: 0.35)
                                : c.primary.withValues(alpha: 0.35),
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Icon(
                          mistakes.isNotEmpty
                              ? CupertinoIcons.arrow_2_circlepath
                              : CupertinoIcons.flame_fill,
                          size: 19,
                          color: mistakes.isNotEmpty ? c.warning : c.primary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              mistakes.isNotEmpty
                                  ? (isMs
                                      ? 'Ulang Kaji ${mistakes.length} Soalan Lemah'
                                      : 'Review ${mistakes.length} Missed ${mistakes.length == 1 ? 'Question' : 'Questions'}')
                                  : (isMs
                                      ? 'Rentak Belajar $streak Hari Aktif'
                                      : '$streak-Day Study Streak Active'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: c.textPrimary,
                                fontSize: 13.8,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              mistakes.isNotEmpty
                                  ? (isMs
                                      ? '${streak > 0 ? 'Streak $streak hari · ' : ''} Selesaikan kesilapan lalu untuk kuasai topik sepenuhnya.'
                                      : '${streak > 0 ? '$streak-day streak · ' : ''} Turn past mistakes into mastery XP.')
                                  : (isMs
                                      ? 'Teruskan latihan harian di Play Center untuk kekalkan penguasaan.'
                                      : 'Complete a quick drill in Play Center to keep your momentum.'),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: LearnTypography.caption(c),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 11, vertical: 6),
                        decoration: BoxDecoration(
                          color: mistakes.isNotEmpty
                              ? c.primary
                              : c.surfaceElevated,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color:
                                mistakes.isNotEmpty ? c.primary : c.divider,
                          ),
                        ),
                        child: Text(
                          mistakes.isNotEmpty
                              ? (isMs ? 'Latih' : 'Practice')
                              : (isMs ? 'Buka' : 'Practice'),
                          style: TextStyle(
                            color: mistakes.isNotEmpty
                                ? c.onPrimary
                                : c.textPrimary,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),

            // 4. Enrolled Subjects Strip (Section 6)
            LearnSectionHeader(
              title: 'Enrolled Subject',
              actionLabel: 'View All',
              padding: const EdgeInsets.only(bottom: 10),
              onAction: () {
                if (c.glassSkeuoDraft) {
                  _openEnrolledSubjectsPage(enrolledList);
                } else {
                  setState(() => _currentTab = 1);
                }
              },
            ),
            if (enrolledList.isEmpty)
              LearnEmptyState(
                icon: CupertinoIcons.book,
                title: 'No subjects enrolled yet.',
                message: 'Browse your subjects or import a .btx course package.',
                actionLabel: 'Browse Subjects',
                onAction: () => setState(() => _currentTab = 1),
              )
            else
              SizedBox(
                height: 106,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  itemCount: enrolledList.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 10),
                  itemBuilder: (context, idx) {
                    final course = enrolledList[idx];
                    final palette = LearnSubjectPalette.forKey(
                      '${course.category} ${course.title}',
                      c,
                    );
                    final isSelected = _selectedEnrolledCourseId == course.id ||
                        (_selectedEnrolledCourseId == null && idx == 0);
                    final coverUrl = _draftCoverFor(course);
                    final tileKey = _enrolledTileKeys.putIfAbsent(
                      course.id,
                      () => GlobalKey(),
                    );
                    return Opacity(
                      opacity: _isMorphingEnrolled ? 0.0 : 1.0,
                      child: SubjectCard(
                        coverKey: tileKey,
                        title: course.localizedTitle(lang),
                        icon: palette.icon,
                        iconAccentColor: palette.accentInk,
                        category: palette.category,
                        imageUrl: coverUrl,
                        isSelected: isSelected,
                        isBookmarked:
                            _learn.offlineCourseIds.contains(course.id),
                        onTap: () {
                          HapticFeedback.selectionClick();
                          if (_selectedEnrolledCourseId == course.id) {
                            _openSubject(course);
                          } else {
                            setState(() {
                              _selectedEnrolledCourseId = course.id;
                            });
                          }
                        },
                      ),
                    );
                  },
                ),
              ),
            const SizedBox(height: 18),

            // 5. Quizzes for Selected Subject (or Recommended Quizzes)
            LearnSectionHeader(
              title: 'Quiz',
              subtitle: selectedEnrolled?.localizedTitle(lang),
              actionLabel: selectedEnrolled != null ? 'Open Subject' : null,
              onAction: selectedEnrolled != null
                  ? () => _openSubject(selectedEnrolled)
                  : null,
              padding: const EdgeInsets.only(bottom: 10),
            ),
            if (quizCards.isEmpty)
              c.glassSkeuoDraft
                  ? LearnEmptyState(
                      icon: CupertinoIcons.doc_text_search,
                      title: 'No quizzes for this subject yet',
                      message: selectedEnrolled != null
                          ? 'Open the subject to read notes or switch to another enrolled subject.'
                          : 'Enroll in a subject to start practicing quizzes.',
                      actionLabel: selectedEnrolled != null
                          ? 'Open Subject'
                          : 'Browse Subjects',
                      onAction: selectedEnrolled != null
                          ? () => _openSubject(selectedEnrolled)
                          : () => setState(() => _currentTab = 1),
                    )
                  : LearnEmptyState(
                      icon: CupertinoIcons.question_circle,
                      title: 'No quizzes available yet.',
                      message:
                          'Import a .btx course package in the Subject tab to start practicing.',
                      actionLabel: 'Import .btx Package',
                      onAction: _importBtxPackage,
                    )
            else
              LayoutBuilder(
                builder: (context, constraints) {
                  final cols = constraints.maxWidth >= 860
                      ? 4
                      : constraints.maxWidth >= 580
                          ? 3
                          : 2;
                  return GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: quizCards.length,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: cols,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                      childAspectRatio: 0.80,
                    ),
                    itemBuilder: (context, idx) {
                      final item = quizCards[idx];
                      final pct = item.bestPct;
                      final isDone = pct >= 80;
                      final qPalette = LearnSubjectPalette.forKey(
                        '${item.course.category} ${item.course.title}',
                        c,
                      );
                      final semLabel = item.chapter.semester ??
                          item.course.semester ??
                          'Sem 1';
                      final yearLabel = item.chapter.academicYear ??
                          item.course.academicYear ??
                          'Year 1';

                      // Draft: show exact Subtopic (1.1, 1.2...) + Chapter + Course + Question count
                      String draftTitle =
                          'Chapter ${item.chapter.number}: ${item.chapter.localizedTitle(lang)}';
                      String draftSub = '$semLabel / $yearLabel';
                      if (c.glassSkeuoDraft) {
                        final chNum = (item.chapterIndex > 0 &&
                                item.chapter.number <= 1)
                            ? item.chapterIndex + 1
                            : (item.chapter.number > 0
                                ? item.chapter.number
                                : item.chapterIndex + 1);
                        final cleanChTitle = item.chapter
                            .localizedTitle(lang)
                            .replaceFirst(
                              RegExp(r'^(Ch|Chapter|Bab)\s*\d+\s*[:\-\.]?\s*',
                                  caseSensitive: false),
                              '',
                            )
                            .trim();
                        final subs = item.chapter.localizedSubtopics(lang);
                        final qzTitle = item.assessment.title.trim();
                        final qzIsGeneric = qzTitle.isEmpty ||
                            qzTitle.toLowerCase() ==
                                item.chapter.title.trim().toLowerCase() ||
                            qzTitle.toLowerCase().contains('final') &&
                                subs.isNotEmpty;

                        if (!qzIsGeneric &&
                            !qzTitle.toLowerCase().startsWith('ch $chNum')) {
                          draftTitle = qzTitle;
                        } else if (subs.isNotEmpty &&
                            item.assessmentIndexInChapter < subs.length) {
                          draftTitle =
                              '$chNum.${item.assessmentIndexInChapter + 1} ${subs[item.assessmentIndexInChapter]}';
                        } else {
                          draftTitle =
                              'Ch $chNum · ${cleanChTitle.isNotEmpty ? cleanChTitle : item.chapter.localizedTitle(lang)}';
                        }

                        final qCount = item.assessment.questions.isNotEmpty
                            ? item.assessment.questions.length
                            : item.course.questions.length;
                        final code = item.course.courseCode.trim().isNotEmpty
                            ? item.course.courseCode.trim()
                            : item.course.localizedTitle(lang);
                        draftSub = 'Ch $chNum · $code · $qCount Qs';
                      }

                      return QuizCard(
                        subjectLabel: item.course.localizedTitle(lang),
                        imageUrl: _draftCoverFor(item.course),
                        chapterTitle: draftTitle,
                        semesterLabel: draftSub,
                        progressRatio: (pct / 100.0).clamp(0.0, 1.0),
                        statusLabel:
                            isDone ? 'COMPLETE' : (pct > 0 ? 'Almost' : 'Ready'),
                        isCompleted: isDone,
                        icon: qPalette.icon,
                        iconAccentColor: qPalette.accentInk,
                        onTap: () => _openQuizDirectly(
                          item.course,
                          item.chapter,
                          item.assessment,
                        ),
                      );
                    },
                  );
                },
              ),

            // 6. Recent Learning Activity (Section 6)
            if (recentHistory.isNotEmpty) ...[
              const LearnSectionHeader(
                title: 'Recent Learning Activity',
                padding: EdgeInsets.only(top: 22, bottom: 10),
              ),
              for (final attempt in recentHistory) ...[
                LearnSurface(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: attempt.scorePercent >= 80
                              ? c.successSoft
                              : c.surfaceElevated,
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(
                            color: attempt.scorePercent >= 80
                                ? c.success.withValues(alpha: 0.45)
                                : c.divider,
                            width: 1.0,
                          ),
                        ),
                        child: Icon(
                          attempt.scorePercent >= 80
                              ? CupertinoIcons.checkmark_seal_fill
                              : CupertinoIcons.clock,
                          size: 19,
                          color: attempt.scorePercent >= 80
                              ? c.success
                              : c.primary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              attempt.assessmentTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: c.textPrimary,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Score: ${attempt.correctCount}/${attempt.totalQuestions} (${attempt.scorePercent}%)',
                              style: LearnTypography.caption(c),
                            ),
                          ],
                        ),
                      ),
                      StatusBadge(
                        label: '+${attempt.xpEarned} XP',
                        kind: attempt.scorePercent >= 80
                            ? LearnStatusKind.completed
                            : LearnStatusKind.inProgress,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSubjectTab(LearnColors c) {
    final all = _learn.activeCourses;
    final lang = _learn.langCode;
    final q = _searchQuery.trim().toLowerCase();
    final isSavedFilter = _selectedCategory == 'Saved';
    final dynamicCats = <String>{
      'All',
      'Saved',
      'MATH',
      'SCIENCE',
      'PROGRAM',
      'FIZIK',
      'KIMIA',
      ..._learn.categories,
    };
    final categories = dynamicCats.toList();

    final bookmarkedChapters = _learn.bookmarkedLessons.where((b) {
      if (q.isEmpty) return true;
      return b.chapter.title.toLowerCase().contains(q) ||
          b.course.title.toLowerCase().contains(q) ||
          b.course.courseCode.toLowerCase().contains(q);
    }).toList();

    final filtered = all.where((course) {
      if (isSavedFilter) {
        if (!_learn.offlineCourseIds.contains(course.id)) return false;
      } else if (_selectedCategory != 'All') {
        final sel = _selectedCategory.toLowerCase();
        final hay =
            '${course.category} ${course.title} ${course.courseCode}'.toLowerCase();
        if (!hay.contains(sel)) return false;
      }
      if (q.isNotEmpty) {
        return course.title.toLowerCase().contains(q) ||
            course.courseCode.toLowerCase().contains(q) ||
            course.category.toLowerCase().contains(q) ||
            (course.author ?? '').toLowerCase().contains(q);
      }
      return true;
    }).toList();

    if (c.glassSkeuoDraft) {
      if (_subjectSortMode == 1) {
        final myIds = _learn.myCourses.map((x) => x.id).toSet();
        filtered.sort((a, b) {
          final ae = myIds.contains(a.id) ? 0 : 1;
          final be = myIds.contains(b.id) ? 0 : 1;
          if (ae != be) return ae.compareTo(be);
          return a.title.toLowerCase().compareTo(b.title.toLowerCase());
        });
      } else if (_subjectSortMode == 2) {
        filtered.sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        );
      }
    }

    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: LearnResponsive.maxContentWidth(context),
        ),
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.fromLTRB(18, 8, 18, c.glassSkeuoDraft ? 104 : 32),
          children: [
            // Header: Subject + 3-dots vertical menu button
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Subject',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: LearnTypography.largeTitle(c),
                  ),
                ),
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    onTap: () {
                      HapticFeedback.lightImpact();
                      Navigator.of(context).push(
                        CupertinoPageRoute(
                          builder: (_) => const CloudexAiChatScreen(),
                        ),
                      );
                    },
                    behavior: HitTestBehavior.opaque,
                    child: SizedBox(
                      height: 44,
                      child: Center(
                        child: Container(
                          height: 38,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(
                            color: c.surface,
                            borderRadius: BorderRadius.circular(11),
                            border: Border.all(color: c.divider, width: 1.0),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                CupertinoIcons.sparkles,
                                size: 15,
                                color: c.primary,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                'AI Tutor',
                                style: TextStyle(
                                  color: c.textPrimary,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    onTap: _openSubjectMenu,
                    behavior: HitTestBehavior.opaque,
                    child: SizedBox(
                      width: 44,
                      height: 44,
                      child: Center(
                        child: Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: c.surface,
                            borderRadius: BorderRadius.circular(11),
                            border: Border.all(color: c.divider, width: 1.0),
                          ),
                          child: Icon(
                            CupertinoIcons.ellipsis_vertical,
                            size: 18,
                            color: c.textPrimary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Search Field (Section 5 & 7)
            LearnSearchField(
              controller: _searchController,
              hintText: 'Find Subject or Enter Subject Code',
              onChanged: (v) => setState(() => _searchQuery = v),
              onClear: () => setState(() => _searchQuery = ''),
            ),
            const SizedBox(height: 12),

            // Category Filter Chips (Section 5 & 7)
            SizedBox(
              height: 42,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                itemCount: categories.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (context, idx) {
                  final cat = categories[idx];
                  return LearnFilterChip(
                    label: cat,
                    selected: _selectedCategory == cat,
                    category: LearnCategories.notes,
                    onSelected: () => setState(() => _selectedCategory = cat),
                  );
                },
              ),
            ),
            const SizedBox(height: 14),

            if (isSavedFilter &&
                filtered.isEmpty &&
                bookmarkedChapters.isEmpty)
              LearnEmptyState(
                icon: CupertinoIcons.bookmark,
                title: 'No bookmarked subjects or chapters',
                message:
                    'Tap the bookmark icon on any Subject or Chapter to keep it pinned here for quick revision.',
                actionLabel: 'Browse All Subjects',
                onAction: () {
                  _searchController.clear();
                  setState(() {
                    _selectedCategory = 'All';
                    _searchQuery = '';
                  });
                },
              )
            else if (isSavedFilter) ...[
              if (filtered.isNotEmpty) ...[
                LearnSectionHeader(
                  title: 'Saved Subjects (${filtered.length})',
                  padding: const EdgeInsets.only(bottom: 8),
                ),
                for (int i = 0; i < filtered.length; i++) ...[
                  _buildSolidCourseCard(filtered[i], lang, c),
                  const SizedBox(height: 12),
                ],
              ],
              if (bookmarkedChapters.isNotEmpty) ...[
                LearnSectionHeader(
                  title: 'Bookmarked Chapters (${bookmarkedChapters.length})',
                  padding: const EdgeInsets.only(top: 4, bottom: 8),
                ),
                for (int i = 0; i < bookmarkedChapters.length; i++) ...[
                  Builder(builder: (context) {
                    final item = bookmarkedChapters[i];
                    final chPalette = LearnSubjectPalette.forKey(
                      '${item.course.category} ${item.course.title}',
                      c,
                    );
                    return ChapterCard(
                      orderNumber: item.chapter.number,
                      title:
                          'Chapter ${item.chapter.number}: ${item.chapter.localizedTitle(lang)}',
                      subtitle:
                          '${item.course.localizedTitle(lang)} · ${item.chapter.assessments.length} Assessment',
                      icon: chPalette.icon,
                      iconAccentColor:
                          c.glassSkeuoDraft ? c.primary : chPalette.accentInk,
                      isBookmarked: true,
                      onTap: () =>
                          _resumeContinueLearning(item.course, item.chapter),
                      onToggleBookmark: () async {
                        await _learn.toggleBookmarkChapter(item.chapter.id);
                        if (mounted) setState(() {});
                      },
                    );
                  }),
                  const SizedBox(height: 10),
                ],
              ],
            ] else if (filtered.isEmpty)
              LearnEmptyState(
                icon: CupertinoIcons.book,
                title: 'No matching subjects found',
                message:
                    'Clear your search filter or import a .btx course package.',
                actionLabel: (_selectedCategory != 'All' ||
                        _searchQuery.trim().isNotEmpty)
                    ? 'Reset Filter'
                    : 'Import .btx Package',
                onAction: (_selectedCategory != 'All' ||
                        _searchQuery.trim().isNotEmpty)
                    ? () {
                        _searchController.clear();
                        setState(() {
                          _selectedCategory = 'All';
                          _searchQuery = '';
                        });
                      }
                    : _importBtxPackage,
              )
            else
              for (int i = 0; i < filtered.length; i++) ...[
                _buildSolidCourseCard(filtered[i], lang, c),
                const SizedBox(height: 12),
              ],
          ],
        ),
      ),
    );
  }

  Widget _buildSolidCourseCard(
    LearningTopic course,
    String lang,
    LearnColors c,
  ) {
    final palette = LearnSubjectPalette.forKey(
      '${course.category} ${course.title}',
      c,
    );
    final progress = _learn.courseProgress(course.id);
    final pct = (progress * 100).round();
    final String statusText;
    final LearnStatusKind statusKind;
    if (pct >= 100) {
      statusText = 'COMPLETED';
      statusKind = LearnStatusKind.completed;
    } else if (pct > 0) {
      statusText = 'CONTINUE';
      statusKind = LearnStatusKind.inProgress;
    } else {
      statusText = 'NOT STARTED';
      statusKind = LearnStatusKind.notStarted;
    }

    int totalQuizzes = course.questions.length;
    bool hasNotes = course.keyNotes.isNotEmpty;
    bool hasFormula = false;
    bool hasCheatsheet = false;
    bool hasVideo = course.videoUrl.trim().isNotEmpty;
    bool hasAudio = false;
    for (final ch in course.effectiveChapters) {
      if (ch.noteBlocks.isNotEmpty) hasNotes = true;
      if (ch.effectiveCheatsheet.isNotEmpty) hasCheatsheet = true;
      if (ch.videoLessons.any((v) => v.videoUrl.trim().isNotEmpty)) {
        hasVideo = true;
      }
      if (ch.audioLessons.isNotEmpty) hasAudio = true;
      for (final b in [...ch.effectiveCheatsheet, ...ch.noteBlocks]) {
        if (b.type == StudyNoteBlockType.codeSnippet) continue;
        if (b.type == StudyNoteBlockType.equation ||
            b.localizedContent(lang).contains(r'$')) {
          hasFormula = true;
        }
      }
      for (final a in ch.assessments) {
        totalQuizzes += a.questions.length;
      }
    }

    final availableParts = <String>[
      if (hasNotes) 'Notes',
      if (hasFormula) 'Formula',
      if (hasCheatsheet && !hasNotes) 'Cheatsheet',
      if (hasVideo) 'Video',
      if (hasAudio) 'Audio',
    ];
    final honestAvailabilityLabel = availableParts.isEmpty
        ? 'Quiz only'
        : availableParts.join(' · ');

    final lecturerName =
        (course.author != null && course.author!.trim().isNotEmpty)
            ? course.author!.trim()
            : 'CloudeX Faculty';

    return CourseCard(
      courseCode: course.courseCode.trim().isNotEmpty
          ? course.courseCode.trim()
          : 'COURSE',
      title: course.localizedTitle(lang),
      description: course.localizedSummary(lang),
      statusLabel: widget.previewCovers
          ? (_learn.enrolledCourseIds.contains(course.id)
              ? 'Enrolled'
              : 'Not Enrolled')
          : statusText,
      statusKind: widget.previewCovers
          ? (_learn.enrolledCourseIds.contains(course.id)
              ? LearnStatusKind.completed
              : LearnStatusKind.notStarted)
          : statusKind,
      icon: palette.icon,
      iconAccentColor: palette.accentInk,
      category: palette.category,
      imageUrl: _draftCoverFor(course),
      chapterCount: course.effectiveChapters.length,
      quizCount: totalQuizzes,
      notesLabel: c.glassSkeuoDraft
          ? honestAvailabilityLabel
          : (hasVideo ? 'Video available' : 'Notes available'),
      lecturerLabel: 'Lecturer : $lecturerName',
      isBookmarked: _learn.offlineCourseIds.contains(course.id),
      isEnrolled: _learn.enrolledCourseIds.contains(course.id),
      onTap: () => _openSubject(course),
      onToggleBookmark: () async {
        await _learn.toggleOfflineCourse(course.id);
        final saved = _learn.offlineCourseIds.contains(course.id);
        SystemNoticeService.instance.show(
          saved
              ? 'Saved "${course.localizedTitle(lang)}" to Save tab.'
              : 'Removed "${course.localizedTitle(lang)}" from Save tab.',
          type: saved ? SystemNoticeType.success : SystemNoticeType.info,
        );
        if (mounted) setState(() {});
      },
      onToggleEnroll: () async {
        HapticFeedback.selectionClick();
        await _learn.toggleEnrollment(course.id);
        final enrolled = _learn.enrolledCourseIds.contains(course.id);
        final title = course.localizedTitle(lang);
        SystemNoticeService.instance.show(
          enrolled ? 'Enrolled in $title' : 'Unenrolled from $title',
          type: enrolled ? SystemNoticeType.success : SystemNoticeType.info,
        );
        if (enrolled) {
          OtaNotificationService.showELearningNotification(
            title: 'Subject Enrolled: $title',
            body:
                'You are now enrolled in $title. Quizzes and study updates are ready on your Home tab.',
          );
        }
        if (mounted) setState(() {});
      },
    );
  }

  void _openEnrolledSubjectsPage(List<LearningTopic> enrolledList) {
    HapticFeedback.selectionClick();
    final c = LearnColors.of(context);
    final lang = _learn.langCode;
    final isMs = _learn.preferredLanguage == LearnLanguage.ms;

    // Measure exact start Rect of each enrolled square tile relative to the Navigator box
    final navBox =
        Navigator.of(context).context.findRenderObject() as RenderBox?;
    final navSize = navBox?.size ?? MediaQuery.sizeOf(context);
    final topPad = MediaQuery.paddingOf(context).top;
    const double navBarHeight = 44.7;
    const double cardHeight = 138.0; // Exact match with CourseCard height!
    const double cardGap = 12.0;
    final double cardWidth = (navSize.width - 36.0).clamp(200.0, 640.0);
    final double cardLeft = (navSize.width - cardWidth) / 2;

    final startRects = <Rect>[];
    for (int i = 0; i < enrolledList.length; i++) {
      final key = _enrolledTileKeys[enrolledList[i].id];
      final coverBox = key?.currentContext?.findRenderObject() as RenderBox?;
      if (navBox != null && coverBox != null && coverBox.hasSize) {
        final pos = coverBox.localToGlobal(Offset.zero, ancestor: navBox);
        startRects.add(
          Rect.fromLTWH(
            pos.dx,
            pos.dy,
            coverBox.size.width,
            coverBox.size.height,
          ),
        );
      } else {
        startRects.add(
          Rect.fromLTWH(18.0 + (i * 80.0), navSize.height * 0.46, 58.0, 58.0),
        );
      }
    }

    setState(() => _isMorphingEnrolled = true);

    Navigator.of(context)
        .push(
          PageRouteBuilder<void>(
            opaque: false,
            transitionDuration: const Duration(milliseconds: 620),
            reverseTransitionDuration: const Duration(milliseconds: 520),
            pageBuilder: (ctx, animation, secondaryAnimation) {
              return Scaffold(
                backgroundColor: c.background,
                appBar: CupertinoNavigationBar(
                  backgroundColor: c.surface.withValues(alpha: 0.94),
                  border: Border(
                    bottom: BorderSide(color: c.border, width: 0.7),
                  ),
                  leading: CupertinoButton(
                    padding: EdgeInsets.zero,
                    onPressed: () => Navigator.of(ctx).maybePop(),
                    child: Icon(CupertinoIcons.back, color: c.textPrimary),
                  ),
                  middle: Text(
                    isMs ? 'Subjek Didaftar' : 'Enrolled Subjects',
                    style: TextStyle(
                      color: c.textPrimary,
                      fontWeight: FontWeight.w800,
                      fontSize: 15.5,
                    ),
                  ),
                ),
                body: StitchDotGridBackdrop(
                  child: AnimatedBuilder(
                    animation: animation,
                    builder: (_, child) {
                      // Smooth crossfade into the real ListView at 0.80 -> 1.0 (zero pop/jump!)
                      final listAlpha =
                          ((animation.value - 0.80) / 0.20).clamp(0.0, 1.0);
                      return Opacity(opacity: listAlpha, child: child);
                    },
                    child: ListView.separated(
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(18, 16, 18, 36),
                      itemCount: enrolledList.length,
                      separatorBuilder: (_, __) =>
                          const SizedBox(height: cardGap),
                      itemBuilder: (itemCtx, idx) {
                        return _buildSolidCourseCard(enrolledList[idx], lang, c);
                      },
                    ),
                  ),
                ),
              );
            },
            transitionsBuilder: (ctx, animation, secondaryAnimation, child) {
              return AnimatedBuilder(
                animation: animation,
                builder: (_, __) {
                  final rawT = animation.value;
                  final isFlying = rawT > 0.001 && rawT < 0.999;
                  final bgFade = Curves.easeOut.transform(
                    (rawT / 0.38).clamp(0.0, 1.0),
                  );
                  final overlayAlpha =
                      1.0 - ((rawT - 0.82) / 0.18).clamp(0.0, 1.0);

                  // 2-stage smooth morph matching user sketch:
                  // Stage 1 (0.0 -> 0.42): square grows 72 -> 118 while gliding upward to row Y
                  // Stage 2 (0.42 -> 1.0): expands horizontally 118 -> full cardWidth + reveals text!
                  final moveT = Curves.easeInOutCubic.transform(rawT);
                  final widthT = Curves.easeInOutCubic.transform(
                    ((rawT - 0.28) / 0.72).clamp(0.0, 1.0),
                  );
                  final textAlpha = Curves.easeOut.transform(
                    ((rawT - 0.45) / 0.45).clamp(0.0, 1.0),
                  );

                  return Stack(
                    children: [
                      Opacity(opacity: bgFade, child: child),
                      if (isFlying && overlayAlpha > 0.01)
                        IgnorePointer(
                          child: Opacity(
                            opacity: overlayAlpha,
                            child: Stack(
                              children: [
                                for (int i = 0; i < enrolledList.length; i++)
                                  () {
                                    final course = enrolledList[i];
                                    final start = startRects[i];
                                    final endY = topPad +
                                        navBarHeight +
                                        16.0 +
                                        i * (cardHeight + cardGap);
                                    final curLeft = start.left +
                                        (cardLeft - start.left) * moveT;
                                    final curTop =
                                        start.top + (endY - start.top) * moveT;
                                    final curHeight = start.height +
                                        (cardHeight - start.height) * moveT;
                                    // Grows first to 118px cover width, then stretches smoothly to full cardWidth!
                                    final baseW = start.width +
                                        (118.0 - start.width) * moveT;
                                    final curWidth = baseW +
                                        (cardWidth - baseW) * widthT;

                                    final coverUrl = _draftCoverFor(course);
                                    final palette = LearnSubjectPalette.forKey(
                                      '${course.category} ${course.title}',
                                      c,
                                    );
                                    final innerW = (curWidth - 2.0).clamp(0.0, curWidth);
                                    final innerH = (curHeight - 2.0).clamp(0.0, curHeight);
                                    final imgW = baseW.clamp(0.0, innerW);
                                    final startR = start.width >= 70.0 ? 16.0 : 13.0;
                                    final curR = startR + (17.0 - startR) * moveT;

                                    return Positioned(
                                      left: curLeft,
                                      top: curTop,
                                      width: curWidth,
                                      height: curHeight,
                                      child: Material(
                                        type: MaterialType.transparency,
                                        child: Container(
                                          decoration: BoxDecoration(
                                            gradient: LinearGradient(
                                              begin: Alignment.topCenter,
                                              end: Alignment.bottomCenter,
                                              colors: c.isDark
                                                  ? [
                                                      const Color(0xFF232934),
                                                      const Color(0xFF171B23),
                                                    ]
                                                  : [
                                                      const Color(0xFFFFFFFF),
                                                      const Color(0xFFF0F3F8),
                                                    ],
                                            ),
                                            borderRadius:
                                                BorderRadius.circular(curR),
                                            border: Border.all(
                                              color: c.divider,
                                              width: 1.0,
                                            ),
                                            boxShadow: [
                                              BoxShadow(
                                                color: Colors.black.withValues(
                                                  alpha: c.isDark ? 0.36 : 0.12,
                                                ),
                                                blurRadius: 14,
                                                offset: const Offset(0, 6),
                                              ),
                                            ],
                                          ),
                                          clipBehavior: Clip.antiAlias,
                                          child: Row(
                                            children: [
                                              SizedBox(
                                                width: imgW,
                                                height: innerH,
                                                child: coverUrl != null
                                                    ? Image.asset(
                                                        coverUrl,
                                                        fit: BoxFit.cover,
                                                      )
                                                    : Center(
                                                        child: Icon(
                                                          palette.icon,
                                                          color:
                                                              palette.accentInk,
                                                          size: 28,
                                                        ),
                                                      ),
                                              ),
                                              if (innerW - imgW > 48)
                                                Expanded(
                                                  child: Opacity(
                                                    opacity: textAlpha,
                                                    child: Padding(
                                                      padding:
                                                          const EdgeInsets.fromLTRB(
                                                        13,
                                                        10,
                                                        12,
                                                        10,
                                                      ),
                                                      child: Column(
                                                        crossAxisAlignment:
                                                            CrossAxisAlignment
                                                                .start,
                                                        children: [
                                                          Text(
                                                            course
                                                                .localizedTitle(
                                                              lang,
                                                            ),
                                                            maxLines: 1,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                            style: TextStyle(
                                                              color:
                                                                  c.textPrimary,
                                                              fontSize: 14,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w700,
                                                              letterSpacing:
                                                                  -0.25,
                                                            ),
                                                          ),
                                                          const SizedBox(
                                                              height: 3),
                                                          Text(
                                                            course
                                                                .localizedSummary(
                                                              lang,
                                                            ),
                                                            maxLines: 2,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                            style: TextStyle(
                                                              color: c
                                                                  .textSecondary,
                                                              fontSize: 11.5,
                                                              height: 1.32,
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    );
                                  }(),
                              ],
                            ),
                          ),
                        ),
                    ],
                  );
                },
              );
            },
          ),
        )
        .then((_) {
      if (mounted) {
        setState(() {
          _isMorphingEnrolled = false;
        });
      }
    });
  }
}
