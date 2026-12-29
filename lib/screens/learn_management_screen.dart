import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/quiz_learning_model.dart';
import '../services/learn_service.dart';
import '../services/subject_source_files_service.dart';
import '../theme/learn_design_system.dart';
import '../widgets/liquid_glass.dart';
import 'quiz_authoring_sheet.dart';

/// Dedicated Course Library & Content Management Screen (Task 11 / Sections 10 & 11).
/// Supports creating, editing, duplicating, moving, hiding, archiving, soft-deleting,
/// restoring, and permanently deleting courses, as well as chapter reordering and
/// question management, protected by Role-Based Access Control.
class LearnManagementScreen extends StatefulWidget {
  final int initialTab; // 0 = Active, 1 = Hidden, 2 = Archived, 3 = Recently Deleted

  const LearnManagementScreen({
    super.key,
    this.initialTab = 0,
  });

  @override
  State<LearnManagementScreen> createState() => _LearnManagementScreenState();
}

class _LearnManagementScreenState extends State<LearnManagementScreen> {
  late int _selectedTab;

  @override
  void initState() {
    super.initState();
    _selectedTab = widget.initialTab.clamp(0, 3);
  }

  List<LearningTopic> _coursesForTab(LearnService learn) {
    switch (_selectedTab) {
      case 0:
        return learn.activeCourses;
      case 1:
        return learn.hiddenCourses;
      case 2:
        return learn.archivedCourses;
      case 3:
        return learn.recentlyDeletedCourses;
      default:
        return learn.activeCourses;
    }
  }

  void _showCourseEditorDialog({LearningTopic? existing}) {
    final c = LearnColors.of(context);
    final learn = LearnService.instance;
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final codeCtrl =
        TextEditingController(text: existing?.courseCode ?? 'ENG-105');
    final categoryCtrl =
        TextEditingController(text: existing?.category ?? 'Engineering');
    final yearCtrl =
        TextEditingController(text: existing?.academicYear ?? 'Year 1');
    final semCtrl =
        TextEditingController(text: existing?.semester ?? 'Semester 1');
    final authorCtrl =
        TextEditingController(text: existing?.author ?? 'BYTEX Faculty');
    final summaryCtrl = TextEditingController(text: existing?.summary ?? '');
    String difficulty = existing?.difficultyLevel ?? 'Intermediate';
    final sourceDraft =
        List<LearnResourceItem>.from(existing?.sourceMaterials ?? const []);

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: c.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                18,
                20,
                MediaQuery.viewInsetsOf(ctx).bottom + 24,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            existing == null ? 'Create Course' : 'Edit Course',
                            style: LearnTypography.sectionTitle(c),
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.pop(ctx),
                          icon: Icon(CupertinoIcons.xmark_circle_fill,
                              color: c.textMuted),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _buildTextField(c, titleCtrl, 'Subject / Course Title'),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: _buildTextField(c, codeCtrl, 'Course Code'),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _buildTextField(c, categoryCtrl, 'Category'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: _buildTextField(
                              c, yearCtrl, 'Academic Year (Optional)'),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _buildTextField(
                              c, semCtrl, 'Semester (Optional)'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _buildTextField(c, authorCtrl, 'Instructor Name'),
                    const SizedBox(height: 10),
                    _buildTextField(c, summaryCtrl, 'Course Description',
                        maxLines: 3),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final diff in [
                          'Beginner',
                          'Intermediate',
                          'Advanced'
                        ])
                          ChoiceChip(
                            label: Text(diff),
                            selected: difficulty == diff,
                            onSelected: (_) =>
                                setModalState(() => difficulty = diff),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Fail Asal Subjek (Slide / PDF / Gambar)',
                      style: LearnTypography.caption(c).copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final item in sourceDraft)
                          InputChip(
                            label: Text(
                              item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onDeleted: () => setModalState(
                              () => sourceDraft.removeWhere((x) => x.id == item.id),
                            ),
                          ),
                        ActionChip(
                          avatar: const Icon(CupertinoIcons.plus_circle, size: 16),
                          label: const Text('Tambah Fail Asal'),
                          onPressed: () async {
                            final tempCourse = (existing ??
                                LearningTopic(
                                  id: existing?.id ??
                                      'course_${DateTime.now().millisecondsSinceEpoch}',
                                  title: titleCtrl.text.trim().isEmpty
                                      ? 'Subjek Baharu'
                                      : titleCtrl.text.trim(),
                                  category: categoryCtrl.text,
                                  summary: summaryCtrl.text,
                                  videoUrl: '',
                                  videoDuration: '',
                                  keyNotes: const [],
                                  questions: const [],
                                ));
                            final picked =
                                await SubjectSourceFilesService.pickAndAttachFiles(
                              ctx,
                              course: tempCourse,
                              persistToLearnService: false,
                            );
                            if (picked.isNotEmpty) {
                              setModalState(() => sourceDraft.addAll(picked));
                            }
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      child: CupertinoButton(
                        color: c.accent,
                        borderRadius: BorderRadius.circular(14),
                        onPressed: () async {
                          final title = titleCtrl.text.trim();
                          if (title.isEmpty) return;
                          final id = existing?.id ??
                              'course_${DateTime.now().millisecondsSinceEpoch}';
                          final yr = yearCtrl.text.trim();
                          final sem = semCtrl.text.trim();
                          final updated = (existing ??
                                  LearningTopic(
                                    id: id,
                                    title: title,
                                    category: categoryCtrl.text.trim().isEmpty
                                        ? 'Engineering'
                                        : categoryCtrl.text.trim(),
                                    summary: summaryCtrl.text.trim().isEmpty
                                        ? 'Structured course on $title.'
                                        : summaryCtrl.text.trim(),
                                    videoUrl:
                                        'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/BigBuckBunny.mp4',
                                    videoDuration: '09:56',
                                    keyNotes: [
                                      'Core foundations and theoretical framework of $title.',
                                      'Practical engineering analysis and worked problem sets.',
                                    ],
                                    questions: [
                                      QuizQuestion(
                                        id: '${id}_q1',
                                        question:
                                            'Which statement best describes the primary focus of $title?',
                                        options: [
                                          summaryCtrl.text.trim().isNotEmpty
                                              ? summaryCtrl.text.trim()
                                              : 'Mastering core principles of $title',
                                          'Unrelated topic',
                                          'None of the above',
                                        ],
                                        correctOptionIndex: 0,
                                        explanation:
                                            'This course focuses on the core principles and applications of $title.',
                                      ),
                                    ],
                                  ))
                              .copyWithMeta(
                            title: title,
                            courseCode: codeCtrl.text.trim().isEmpty
                                ? 'BTX-101'
                                : codeCtrl.text.trim(),
                            category: categoryCtrl.text.trim().isEmpty
                                ? 'Engineering'
                                : categoryCtrl.text.trim(),
                            academicYear: yr.isEmpty ? null : yr,
                            semester: sem.isEmpty ? null : sem,
                            author: authorCtrl.text.trim().isEmpty
                                ? 'BYTEX Faculty'
                                : authorCtrl.text.trim(),
                            summary: summaryCtrl.text.trim(),
                            difficultyLevel: difficulty,
                            sourceMaterials: sourceDraft,
                          );

                          await learn.createOrUpdateCourse(updated);
                          if (ctx.mounted) Navigator.pop(ctx);
                          if (mounted) setState(() {});
                        },
                        child: Text(
                          existing == null ? 'Create Course' : 'Save Changes',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showChaptersManagerModal(LearningTopic course) {
    final c = LearnColors.of(context);
    final learn = LearnService.instance;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: c.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final currentCourse =
                learn.getCourseById(course.id) ?? course;
            final chapters = currentCourse.effectiveChapters;

            return DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.78,
              maxChildSize: 0.94,
              builder: (_, scrollCtrl) {
                return ListView(
                  controller: scrollCtrl,
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 36),
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Manage Chapters • ${currentCourse.title}',
                            style: LearnTypography.sectionTitle(c),
                          ),
                        ),
                        CupertinoButton(
                          padding: EdgeInsets.zero,
                          onPressed: () async {
                            final nextNum = chapters.length + 1;
                            final newCh = LearnChapter(
                              id: '${currentCourse.id}_ch_${DateTime.now().millisecondsSinceEpoch}',
                              number: nextNum,
                              title: 'Chapter $nextNum: New Module',
                              description:
                                  'Study notes, video lesson, and interactive quiz.',
                              academicYear: currentCourse.academicYear,
                              semester: currentCourse.semester,
                            );
                            await learn.addOrUpdateChapter(
                                currentCourse.id, newCh);
                            setModalState(() {});
                            if (mounted) setState(() {});
                          },
                          child: Text(
                            '+ Add Chapter',
                            style: TextStyle(
                              color: c.accent,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    for (int i = 0; i < chapters.length; i++) ...[
                      LearnSurface(
                        padding: const EdgeInsets.all(14),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    chapters[i].title,
                                    style: LearnTypography.title(c)
                                        .copyWith(fontSize: 14.5),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    [
                                      if (chapters[i].academicYear != null)
                                        chapters[i].academicYear!,
                                      if (chapters[i].semester != null)
                                        chapters[i].semester!,
                                      chapters[i].estimatedDuration,
                                    ].join(' • '),
                                    style: LearnTypography.caption(c),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Move Up',
                              onPressed: i > 0
                                  ? () async {
                                      await learn.reorderChapters(
                                          currentCourse.id, i, i - 1);
                                      setModalState(() {});
                                      if (mounted) setState(() {});
                                    }
                                  : null,
                              icon: Icon(CupertinoIcons.chevron_up,
                                  size: 17, color: c.textSecondary),
                            ),
                            IconButton(
                              tooltip: 'Move Down',
                              onPressed: i + 1 < chapters.length
                                  ? () async {
                                      await learn.reorderChapters(
                                          currentCourse.id, i, i + 2);
                                      setModalState(() {});
                                      if (mounted) setState(() {});
                                    }
                                  : null,
                              icon: Icon(CupertinoIcons.chevron_down,
                                  size: 17, color: c.textSecondary),
                            ),
                            IconButton(
                              tooltip: 'Add Question',
                              onPressed: () {
                                showModalBottomSheet<void>(
                                  context: context,
                                  isScrollControlled: true,
                                  backgroundColor: Colors.transparent,
                                  builder: (ctx) => QuizQuestionAuthoringSheet(
                                    onSave: (q) async {
                                      final ch = chapters[i];
                                      final assessments = List<LearnQuizAssessment>.from(ch.assessments);
                                      if (assessments.isEmpty) {
                                        assessments.add(LearnQuizAssessment(
                                          id: '${ch.id}_quiz_1',
                                          title: 'Chapter ${ch.number} Quiz',
                                          questions: [q],
                                        ));
                                      } else {
                                        final first = assessments.first;
                                        assessments[0] = LearnQuizAssessment(
                                          id: first.id,
                                          title: first.title,
                                          description: first.description,
                                          kind: first.kind,
                                          questions: [...first.questions, q],
                                          config: first.config,
                                          titleLocalized: first.titleLocalized,
                                          descriptionLocalized: first.descriptionLocalized,
                                        );
                                      }
                                      final updated = ch.copyWith(assessments: assessments);
                                      await learn.addOrUpdateChapter(
                                          currentCourse.id, updated);
                                      setModalState(() {});
                                      if (mounted) setState(() {});
                                    },
                                  ),
                                );
                              },
                              icon: Icon(CupertinoIcons.plus_bubble,
                                  size: 17, color: c.accent),
                            ),
                            IconButton(
                              tooltip: 'Duplicate Chapter',
                              onPressed: () async {
                                await learn.duplicateChapter(
                                    currentCourse.id, chapters[i].id);
                                setModalState(() {});
                                if (mounted) setState(() {});
                              },
                              icon: Icon(CupertinoIcons.doc_on_doc,
                                  size: 17, color: c.accent),
                            ),
                            if (chapters.length > 1)
                              IconButton(
                                tooltip: 'Remove Chapter',
                                onPressed: () async {
                                  await learn.deleteChapter(
                                      currentCourse.id, chapters[i].id);
                                  setModalState(() {});
                                  if (mounted) setState(() {});
                                },
                                icon: Icon(CupertinoIcons.trash,
                                    size: 17, color: c.danger),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                  ],
                );
              },
            );
          },
        );
      },
    );
  }

  void _showThreeDotMenu(LearningTopic course) {
    final learn = LearnService.instance;
    showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: Text(course.title),
        message: Text(
          'Course Code: ${course.courseCode} • Status: ${course.visibility.name.toUpperCase()}',
        ),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(ctx);
              _showCourseEditorDialog(existing: course);
            },
            child: const Text('Edit Course Info'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(ctx);
              _showChaptersManagerModal(course);
            },
            child: const Text('Manage & Reorder Chapters'),
          ),
          CupertinoActionSheetAction(
            onPressed: () async {
              Navigator.pop(ctx);
              await learn.duplicateCourse(course.id);
              if (mounted) setState(() {});
            },
            child: const Text('Duplicate Course'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(ctx);
              _showMoveCategoryDialog(course);
            },
            child: const Text('Move to Category'),
          ),
          if (course.visibility != LearnCourseVisibility.active)
            CupertinoActionSheetAction(
              onPressed: () async {
                Navigator.pop(ctx);
                await learn.setCourseVisibility(
                    course.id, LearnCourseVisibility.active);
                if (mounted) setState(() {});
              },
              child: const Text('Restore to Active Courses'),
            ),
          if (course.visibility != LearnCourseVisibility.hidden)
            CupertinoActionSheetAction(
              onPressed: () async {
                Navigator.pop(ctx);
                await learn.setCourseVisibility(
                    course.id, LearnCourseVisibility.hidden);
                if (mounted) setState(() {});
              },
              child: const Text('Hide Course'),
            ),
          if (course.visibility != LearnCourseVisibility.archived)
            CupertinoActionSheetAction(
              onPressed: () async {
                Navigator.pop(ctx);
                await learn.setCourseVisibility(
                    course.id, LearnCourseVisibility.archived);
                if (mounted) setState(() {});
              },
              child: const Text('Archive Course'),
            ),
          if (course.visibility != LearnCourseVisibility.recentlyDeleted)
            CupertinoActionSheetAction(
              isDestructiveAction: true,
              onPressed: () {
                Navigator.pop(ctx);
                _confirmSoftDelete(course);
              },
              child: const Text('Delete Course'),
            )
          else
            CupertinoActionSheetAction(
              isDestructiveAction: true,
              onPressed: () {
                Navigator.pop(ctx);
                _confirmPermanentDelete(course);
              },
              child: const Text('Delete Permanently'),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
      ),
    );
  }

  void _showMoveCategoryDialog(LearningTopic course) {
    final learn = LearnService.instance;
    showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: Text('Move "${course.title}"'),
        message: const Text('Select the target subject category:'),
        actions: [
          for (final cat in learn.categories)
            CupertinoActionSheetAction(
              onPressed: () async {
                Navigator.pop(ctx);
                await learn.moveCourseToCategory(course.id, cat);
                if (mounted) setState(() {});
              },
              child: Text(cat),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
      ),
    );
  }

  void _confirmSoftDelete(LearningTopic course) {
    final learn = LearnService.instance;
    showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Move to Recently Deleted?'),
        content: Text(
          '"${course.title}" will be moved to Recently Deleted and retained for ${learn.deletedRetentionDays} days before permanent removal.',
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () async {
              Navigator.pop(ctx);
              await learn.setCourseVisibility(
                  course.id, LearnCourseVisibility.recentlyDeleted);
              if (mounted) setState(() {});
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  void _confirmPermanentDelete(LearningTopic course) {
    final learn = LearnService.instance;
    showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Permanently Delete Course?'),
        content: Text(
          'This action cannot be undone. "${course.title}" will be permanently removed from CloudeX Learn.',
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () async {
              Navigator.pop(ctx);
              await learn.permanentlyDeleteCourse(course.id);
              if (mounted) setState(() {});
            },
            child: const Text('Delete Permanently'),
          ),
        ],
      ),
    );
  }

  Widget _buildTextField(
    LearnColors c,
    TextEditingController ctrl,
    String label, {
    int maxLines = 1,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: c.surfaceSecondary,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.border),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: TextField(
        controller: ctrl,
        maxLines: maxLines,
        style: TextStyle(color: c.textPrimary, fontSize: 14.5),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: TextStyle(color: c.textSecondary, fontSize: 12.5),
          border: InputBorder.none,
          isDense: true,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final learn = LearnService.instance;
    final list = _coursesForTab(learn);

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
          'Course & Content Management',
          style: TextStyle(color: c.textPrimary, fontWeight: FontWeight.w600),
        ),
        trailing: learn.currentRole.canManageCourses
            ? CupertinoButton(
                padding: EdgeInsets.zero,
                onPressed: () => _showCourseEditorDialog(),
                child: Icon(CupertinoIcons.add_circled_solid,
                    color: c.accent, size: 22),
              )
            : null,
      ),
      body: Column(
        children: [
          // Role & Permission Switcher Bar (Section 11)
          Container(
            color: c.surface,
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(CupertinoIcons.shield_lefthalf_fill,
                        size: 16, color: c.accent),
                    const SizedBox(width: 8),
                    Text(
                      'Active Role: ${learn.currentRole.label}',
                      style: LearnTypography.title(c).copyWith(fontSize: 14),
                    ),
                    const Spacer(),
                    LiquidGlassPopupButton<LearnUserRole>(
                      maxWidth: 215,
                      onSelected: (role) async {
                        HapticFeedback.selectionClick();
                        await learn.setUserRole(role);
                        if (mounted) setState(() {});
                      },
                      itemBuilder: (_) => [
                        for (final r in LearnUserRole.values)
                          LiquidGlassPopupItem<LearnUserRole>(
                            value: r,
                            icon: CupertinoIcons.person_2,
                            label: 'Switch to ${r.label}',
                          ),
                      ],
                      child: LearnPillBadge(
                        label: 'Switch Role',
                        icon: CupertinoIcons.person_2,
                        color: c.accent,
                        backgroundColor: c.accentSoft,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Segmented Tabs: Active | Hidden | Archived | Recently Deleted
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _buildTabChip(
                          0, 'Active (${learn.activeCourses.length})', c),
                      const SizedBox(width: 8),
                      _buildTabChip(
                          1, 'Hidden (${learn.hiddenCourses.length})', c),
                      const SizedBox(width: 8),
                      _buildTabChip(
                          2, 'Archived (${learn.archivedCourses.length})', c),
                      const SizedBox(width: 8),
                      _buildTabChip(
                          3,
                          'Recently Deleted (${learn.recentlyDeletedCourses.length})',
                          c),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Divider(color: c.divider, height: 1),

          if (!learn.currentRole.canManageCourses)
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: LearnSurface(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(CupertinoIcons.lock_shield,
                            size: 38, color: c.warning),
                        const SizedBox(height: 12),
                        Text(
                          'Student Role Active',
                          style: LearnTypography.sectionTitle(c),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Course management, hidden courses, archived courses, and deletion controls require Instructor or Administrator permissions. Use "Switch Role" above to test Instructor or Administrator capabilities.',
                          textAlign: TextAlign.center,
                          style: LearnTypography.subtitle(c),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            )
          else
            Expanded(
              child: ListView(
                physics: const BouncingScrollPhysics(),
                padding: LearnResponsive.horizontalPadding(context)
                    .copyWith(top: 18, bottom: 90),
                children: [
                  if (_selectedTab == 3) ...[
                    LearnSurface(
                      backgroundColor: c.surfaceSecondary,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 12),
                      child: Row(
                        children: [
                          Icon(CupertinoIcons.clock,
                              size: 17, color: c.textSecondary),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Retention Period: ${learn.deletedRetentionDays} days before permanent removal.',
                              style: LearnTypography.caption(c),
                            ),
                          ),
                          LiquidGlassPopupButton<int>(
                            maxWidth: 195,
                            onSelected: (days) async {
                              await learn.setDeletedRetentionDays(days);
                              if (mounted) setState(() {});
                            },
                            itemBuilder: (_) => [
                              for (final d in [7, 14, 30, 90])
                                LiquidGlassPopupItem<int>(
                                  value: d,
                                  icon: CupertinoIcons.clock,
                                  label: '$d Days Retention',
                                ),
                            ],
                            child: Text(
                              'Change',
                              style: TextStyle(
                                color: c.accent,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],

                  if (list.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 48),
                      child: Center(
                        child: Text(
                          'No courses in this collection.',
                          style: LearnTypography.subtitle(c),
                        ),
                      ),
                    )
                  else
                    for (final course in list) ...[
                      LearnSurface(
                        padding: const EdgeInsets.all(16),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      LearnPillBadge(label: course.courseCode),
                                      LearnPillBadge(
                                        label: course.category,
                                        color: c.textSecondary,
                                        backgroundColor: c.surfaceSecondary,
                                      ),
                                      if (course.academicYear != null)
                                        LearnPillBadge(
                                          label: course.academicYear!,
                                          color: c.textSecondary,
                                          backgroundColor: c.surfaceSecondary,
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    course.title,
                                    style: LearnTypography.title(c),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${course.effectiveChapters.length} chapters • ${course.questions.length} quiz questions',
                                    style: LearnTypography.caption(c),
                                  ),
                                ],
                              ),
                            ),
                            // Contextual Three-Dot Menu (Section 10 requirement)
                            IconButton(
                              tooltip: 'Course Actions',
                              onPressed: () => _showThreeDotMenu(course),
                              icon: Icon(
                                CupertinoIcons.ellipsis_vertical,
                                color: c.textPrimary,
                                size: 20,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildTabChip(int index, String label, LearnColors c) {
    final selected = _selectedTab == index;
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() => _selectedTab = index);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? c.accent : c.surfaceSecondary,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : c.textSecondary,
            fontSize: 12.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

