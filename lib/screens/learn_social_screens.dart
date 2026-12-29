import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import '../models/quiz_learning_model.dart';
import '../services/account_service.dart';
import '../services/friends_sharing_service.dart';
import '../services/learn_service.dart';
import '../services/learn_social_service.dart';
import '../services/messenger_service.dart';
import '../theme/learn_design_system.dart';
import 'friends_sharing_screen.dart';
import 'learn_quiz_engine_screen.dart';
import 'learn_subject_screen.dart';

LearnCategoryColor _categoryForSubject(String raw) {
  final lower = raw.toLowerCase();
  if (lower.contains('math')) return LearnCategories.formula;
  if (lower.contains('program') || lower.contains('comp')) {
    return LearnCategories.programming;
  }
  if (lower.contains('science') || lower.contains('eng')) {
    return LearnCategories.notes;
  }
  return LearnCategories.video;
}

TextStyle _cardTitleStyle(LearnColors c) => TextStyle(
      color: c.textPrimary,
      fontSize: 14.5,
      fontWeight: FontWeight.w700,
    );

TextStyle _bodyStyle(LearnColors c) => TextStyle(
      color: c.textSecondary,
      fontSize: 13,
      height: 1.4,
    );

/// Unified Global Search across Subjects, Quizzes, Study Groups, and People/Friends.
class LearnGlobalSearchScreen extends StatefulWidget {
  const LearnGlobalSearchScreen({super.key});

  @override
  State<LearnGlobalSearchScreen> createState() =>
      _LearnGlobalSearchScreenState();
}

class _LearnGlobalSearchScreenState extends State<LearnGlobalSearchScreen> {
  final TextEditingController _controller = TextEditingController();
  final LearnService _learn = LearnService.instance;
  final LearnSocialService _social = LearnSocialService.instance;
  final FriendsSharingService _friends = FriendsSharingService.instance;

  String _query = '';
  int _scope = 0; // 0 = All, 1 = Subjects, 2 = Quizzes, 3 = Groups, 4 = People

  @override
  void initState() {
    super.initState();
    _social.ensureInitialized().then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final q = _query.trim().toLowerCase();
    final lang = _learn.langCode;

    final subjectMatches = _learn.activeCourses.where((course) {
      if (q.isEmpty) return true;
      return course.localizedTitle(lang).toLowerCase().contains(q) ||
          course.courseCode.toLowerCase().contains(q) ||
          course.category.toLowerCase().contains(q) ||
          course.summary.toLowerCase().contains(q);
    }).toList();

    final quizMatches = <({
      LearningTopic course,
      LearnChapter chapter,
      LearnQuizAssessment assessment,
    })>[];
    for (final course in _learn.activeCourses) {
      for (final ch in course.effectiveChapters) {
        final assessList = ch.assessments.isNotEmpty
            ? ch.assessments
            : [if (course.finalAssessment != null) course.finalAssessment!];
        for (final quiz in assessList) {
          if (q.isEmpty ||
              quiz.title.toLowerCase().contains(q) ||
              course.localizedTitle(lang).toLowerCase().contains(q) ||
              course.courseCode.toLowerCase().contains(q) ||
              ch.localizedTitle(lang).toLowerCase().contains(q)) {
            quizMatches.add((course: course, chapter: ch, assessment: quiz));
          }
          if (q.isEmpty && quizMatches.length >= 6) break;
        }
        if (q.isEmpty && quizMatches.length >= 6) break;
      }
      if (q.isEmpty && quizMatches.length >= 6) break;
    }

    final groupMatches = _social.groups.where((g) {
      if (q.isEmpty) return true;
      return g.name.toLowerCase().contains(q) ||
          g.joinCode.toLowerCase().contains(q) ||
          g.subjectTitle.toLowerCase().contains(q);
    }).toList();

    final peopleMatches = q.isEmpty
        ? _friends.acceptedFriends
        : _friends.searchDirectory(_query);

    final showSubjects = _scope == 0 || _scope == 1;
    final showQuizzes = _scope == 0 || _scope == 2;
    final showGroups = _scope == 0 || _scope == 3;
    final showPeople = _scope == 0 || _scope == 4;

    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        backgroundColor: c.background,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        title: Text('Search CloudeX Learn', style: LearnTypography.title(c)),
        iconTheme: IconThemeData(color: c.textPrimary),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: LearnResponsive.maxContentWidth(context),
          ),
          child: ListView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(18, 6, 18, 28),
            children: [
              LearnSearchField(
                controller: _controller,
                hintText: 'Search subjects, quizzes, groups, or @username...',
                onChanged: (v) => setState(() => _query = v),
                onClear: () => setState(() => _query = ''),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 38,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  children: [
                    LearnFilterChip(
                      label: 'All',
                      selected: _scope == 0,
                      category: LearnCategories.quiz,
                      onSelected: () => setState(() => _scope = 0),
                    ),
                    const SizedBox(width: 8),
                    LearnFilterChip(
                      label: 'Subjects',
                      selected: _scope == 1,
                      category: LearnCategories.notes,
                      onSelected: () => setState(() => _scope = 1),
                    ),
                    const SizedBox(width: 8),
                    LearnFilterChip(
                      label: 'Quizzes',
                      selected: _scope == 2,
                      category: LearnCategories.dailyChallenge,
                      onSelected: () => setState(() => _scope = 2),
                    ),
                    const SizedBox(width: 8),
                    LearnFilterChip(
                      label: 'Groups',
                      selected: _scope == 3,
                      category: LearnCategories.progress,
                      onSelected: () => setState(() => _scope = 3),
                    ),
                    const SizedBox(width: 8),
                    LearnFilterChip(
                      label: 'People',
                      selected: _scope == 4,
                      category: LearnCategories.video,
                      onSelected: () => setState(() => _scope = 4),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              if (showSubjects && subjectMatches.isNotEmpty) ...[
                Text('Subjects', style: LearnTypography.sectionTitle(c)),
                const SizedBox(height: 8),
                ...subjectMatches.take(_scope == 1 ? 20 : 4).map(
                      (course) => Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _SearchResultTile(
                          c: c,
                          category: _categoryForSubject(course.category),
                          icon: CupertinoIcons.book_fill,
                          title: course.localizedTitle(lang),
                          subtitle:
                              '${course.courseCode.isNotEmpty ? course.courseCode : course.category} - ${course.effectiveChapters.length} chapters',
                          onTap: () {
                            Navigator.of(context).push(
                              LearnMotion.route(
                                LearnSubjectScreen(courseId: course.id),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                const SizedBox(height: 10),
              ],

              if (showQuizzes && quizMatches.isNotEmpty) ...[
                Text('Quizzes', style: LearnTypography.sectionTitle(c)),
                const SizedBox(height: 8),
                ...quizMatches.take(_scope == 2 ? 20 : 4).map(
                      (item) => Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _SearchResultTile(
                          c: c,
                          category: LearnCategories.quiz,
                          icon: CupertinoIcons.bolt_fill,
                          title: item.assessment.title,
                          subtitle:
                              '${item.course.localizedTitle(lang)} - ${item.assessment.questions.length} Qs',
                          onTap: () {
                            Navigator.of(context).push(
                              LearnMotion.route(
                                LearnQuizEngineScreen(
                                  course: item.course,
                                  chapter: item.chapter,
                                  assessment: item.assessment,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                const SizedBox(height: 10),
              ],

              if (showGroups) ...[
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Study Groups',
                        style: LearnTypography.sectionTitle(c),
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        Navigator.of(context)
                            .push(
                              LearnMotion.route(const LearnStudyGroupsScreen()),
                            )
                            .then((_) {
                          if (mounted) setState(() {});
                        });
                      },
                      child: const Text('Manage'),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                if (groupMatches.isEmpty)
                  _InlineEmptyCard(
                    c: c,
                    icon: CupertinoIcons.person_3_fill,
                    message: q.isEmpty
                        ? 'No study groups yet. Create or join one with a code.'
                        : 'No study group matches "$q".',
                  )
                else
                  ...groupMatches.map(
                    (g) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _SearchResultTile(
                        c: c,
                        category: LearnCategories.notes,
                        icon: CupertinoIcons.person_3_fill,
                        title: g.name,
                        subtitle:
                            'Code: ${g.joinCode} - ${g.memberNames.length} member(s)',
                        onTap: () {
                          Navigator.of(context).push(
                            LearnMotion.route(const LearnStudyGroupsScreen()),
                          );
                        },
                      ),
                    ),
                  ),
                const SizedBox(height: 10),
              ],

              if (showPeople) ...[
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'People & Friends',
                        style: LearnTypography.sectionTitle(c),
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        Navigator.of(context)
                            .push(
                              LearnMotion.route(
                                const LearnSocialConnectionsScreen(
                                  initialTab: 2,
                                ),
                              ),
                            )
                            .then((_) {
                          if (mounted) setState(() {});
                        });
                      },
                      child: const Text('Add Friend'),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                if (peopleMatches.isEmpty)
                  _InlineEmptyCard(
                    c: c,
                    icon: CupertinoIcons.person_add_solid,
                    message:
                        'Type a username or BYTEX-XXXXX ID to find and add friends.',
                  )
                else
                  ...peopleMatches.take(8).map((person) {
                    final isAccepted = _friends.acceptedFriends
                        .any((f) => f.cloudexId == person.cloudexId);
                    final isOutgoing = _friends.outgoingRequests
                        .any((f) => f.cloudexId == person.cloudexId);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: c.surface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: c.divider, width: 1.0),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: LearnCategories.video
                                    .soft(c.isDark),
                                shape: BoxShape.circle,
                              ),
                              alignment: Alignment.center,
                              child: Icon(
                                CupertinoIcons.person_fill,
                                size: 18,
                                color: LearnCategories.video.ink(c.isDark),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    person.displayName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: _cardTitleStyle(c),
                                  ),
                                  Text(
                                    '@${person.username} - ${person.cloudexId}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: LearnTypography.caption(c),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            if (isAccepted)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: LearnCategories.progress
                                      .soft(c.isDark),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  'Following',
                                  style: TextStyle(
                                    color:
                                        LearnCategories.progress.ink(c.isDark),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              )
                            else if (isOutgoing)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: c.surfaceElevated,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  'Requested',
                                  style: TextStyle(
                                    color: c.textSecondary,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              )
                            else
                              GestureDetector(
                                onTap: () async {
                                  HapticFeedback.selectionClick();
                                  await _friends.sendFriendRequest(person);
                                  if (mounted) setState(() {});
                                },
                                child: Container(
                                  constraints: const BoxConstraints(
                                    minHeight: 36,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: LearnCategories.video.solid,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    'Add',
                                    style: TextStyle(
                                      color: LearnCategories.video.onSolid,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  }),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Join a Quiz, Game Room, or Study Group by entering a code or bytex.work link.
class LearnJoinCodeSheet extends StatefulWidget {
  const LearnJoinCodeSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const LearnJoinCodeSheet(),
    );
  }

  @override
  State<LearnJoinCodeSheet> createState() => _LearnJoinCodeSheetState();
}

class _LearnJoinCodeSheetState extends State<LearnJoinCodeSheet> {
  final TextEditingController _codeController = TextEditingController();
  bool _loading = false;
  String? _statusError;

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _submitCode() async {
    final raw = _codeController.text.trim();
    if (raw.isEmpty) {
      setState(() => _statusError = 'Enter a quiz code, link, or group code.');
      return;
    }

    setState(() {
      _loading = true;
      _statusError = null;
    });

    final learn = LearnService.instance;
    final social = LearnSocialService.instance;
    await social.ensureInitialized();

    // 1. Check if it matches an existing Study Group code (CLX...)
    final normalized =
        raw.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    final existingGroup = social.findGroupByCode(raw);
    if (existingGroup != null || normalized.startsWith('CLX')) {
      await social.joinOrSaveGroupByCode(raw);
      if (!mounted) return;
      final nav = Navigator.of(context);
      nav.pop();
      nav.push(LearnMotion.route(const LearnStudyGroupsScreen()));
      return;
    }

    // 2. Check if it matches a local subject courseCode (e.g. EE101)
    for (final course in learn.activeCourses) {
      final cc =
          course.courseCode.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
      if (cc.isNotEmpty && cc == normalized) {
        final chapter = course.effectiveChapters.first;
        final assessment = chapter.assessments.isNotEmpty
            ? chapter.assessments.first
            : (course.finalAssessment ??
                LearnQuizAssessment(
                  id: 'code_${course.id}',
                  title: '${course.courseCode} Quick Quiz',
                  kind: LearnAssessmentKind.interactiveQuiz,
                  questions: course.questions,
                ));
        if (!mounted) return;
        final nav = Navigator.of(context);
        nav.pop();
        nav.push(
          LearnMotion.route(
            LearnQuizEngineScreen(
              course: course,
              chapter: chapter,
              assessment: assessment,
            ),
          ),
        );
        return;
      }
    }

    // 3. Try fetching a shared bytex.work web quiz by code or URL
    final shared = await learn.fetchSharedWebQuiz(raw);
    if (!mounted) return;
    if (shared != null) {
      final nav = Navigator.of(context);
      nav.pop();
      nav.push(
        LearnMotion.route(
          LearnQuizEngineScreen(
            course: shared.course,
            chapter: shared.chapter,
            assessment: shared.quiz,
          ),
        ),
      );
      return;
    }

    setState(() {
      _loading = false;
      _statusError =
          'No quiz or room found for "$raw". Try a bytex.work quiz code, subject code, or CLX group code.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      padding: EdgeInsets.fromLTRB(20, 14, 20, 22 + bottomInset),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
        border: Border.all(color: c.divider, width: 1.0),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: c.divider,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: c.glassSkeuoDraft
                        ? c.primarySoft
                        : LearnCategories.quiz.solid,
                    borderRadius: BorderRadius.circular(11),
                    border: c.glassSkeuoDraft
                        ? Border.all(color: c.primary.withValues(alpha: 0.35))
                        : null,
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    CupertinoIcons.qrcode_viewfinder,
                    color: c.glassSkeuoDraft
                        ? c.primary
                        : LearnCategories.quiz.onSolid,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Join with Code', style: LearnTypography.title(c)),
                      Text(
                        'Enter a quiz code, bytex.work link, or CLX group code',
                        style: LearnTypography.caption(c),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _codeController,
              autofocus: true,
              textCapitalization: TextCapitalization.characters,
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
              decoration: InputDecoration(
                hintText: 'e.g. BYTEX-QZ12, EE101, or CLX4829',
                hintStyle: TextStyle(color: c.textMuted, fontSize: 14),
                filled: true,
                fillColor: c.inputBackground,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 14,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: c.divider),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: c.divider),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(
                    color: c.glassSkeuoDraft
                        ? c.primary
                        : LearnCategories.quiz.solid,
                    width: 1.5,
                  ),
                ),
              ),
              onSubmitted: (_) => _submitCode(),
            ),
            if (_statusError != null) ...[
              const SizedBox(height: 10),
              Text(
                _statusError!,
                style: TextStyle(
                  color: c.danger,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
            const SizedBox(height: 16),
            CloudeXPrimaryButton(
              label: _loading ? 'Checking Code...' : 'Join Game / Quiz',
              icon: CupertinoIcons.arrow_right_circle_fill,
              backgroundColor: c.glassSkeuoDraft
                  ? c.primary
                  : LearnCategories.quiz.solid,
              foregroundColor: c.glassSkeuoDraft
                  ? c.onPrimary
                  : LearnCategories.quiz.onSolid,
              expand: true,
              onPressed: _loading ? null : _submitCode,
            ),
          ],
        ),
      ),
    );
  }
}

/// Study Groups directory (strictly inside eLearning): Create, Join by CLX code, and open Workspace.
class LearnStudyGroupsScreen extends StatefulWidget {
  const LearnStudyGroupsScreen({super.key});

  @override
  State<LearnStudyGroupsScreen> createState() => _LearnStudyGroupsScreenState();
}

class _LearnStudyGroupsScreenState extends State<LearnStudyGroupsScreen> {
  final LearnSocialService _social = LearnSocialService.instance;
  final LearnService _learn = LearnService.instance;

  @override
  void initState() {
    super.initState();
    _social.addListener(_refresh);
    _social.ensureInitialized().then((_) {
      _social.syncGroupsFromServer(quiet: true);
    });
  }

  @override
  void dispose() {
    _social.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _openCreateGroupDialog() async {
    final nameCtrl = TextEditingController();
    final goalCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final courses = _learn.activeCourses;
    String selectedCourseId = courses.isNotEmpty ? courses.first.id : 'all';

    final created = await showModalBottomSheet<LearnStudyGroup?>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final c = LearnColors.of(ctx);
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final inset = MediaQuery.of(ctx).viewInsets.bottom;
            return Container(
              padding: EdgeInsets.fromLTRB(20, 16, 20, 22 + inset),
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(22)),
                border: Border.all(color: c.divider),
              ),
              child: SafeArea(
                top: false,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Create Study Group', style: LearnTypography.title(c)),
                      const SizedBox(height: 12),
                      TextField(
                        controller: nameCtrl,
                        autofocus: true,
                        style: TextStyle(color: c.textPrimary),
                        decoration: InputDecoration(
                          labelText: 'Group Name',
                          labelStyle: TextStyle(color: c.textSecondary),
                          hintText: 'e.g. Circuit Lab Revision',
                          hintStyle: TextStyle(color: c.textMuted),
                          filled: true,
                          fillColor: c.inputBackground,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: c.divider),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: goalCtrl,
                        style: TextStyle(color: c.textPrimary),
                        decoration: InputDecoration(
                          labelText: 'Study Goal (Optional)',
                          labelStyle: TextStyle(color: c.textSecondary),
                          hintText: 'e.g. Complete Chapter 1 to 3 before Friday',
                          hintStyle: TextStyle(color: c.textMuted),
                          filled: true,
                          fillColor: c.inputBackground,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: c.divider),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: descCtrl,
                        maxLines: 2,
                        style: TextStyle(color: c.textPrimary),
                        decoration: InputDecoration(
                          labelText: 'Notes or Schedule (Optional)',
                          labelStyle: TextStyle(color: c.textSecondary),
                          hintText: 'Topics, exam date, or focus plan',
                          hintStyle: TextStyle(color: c.textMuted),
                          filled: true,
                          fillColor: c.inputBackground,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: c.divider),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text('Primary Subject', style: LearnTypography.caption(c)),
                      const SizedBox(height: 6),
                      SizedBox(
                        height: 36,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          children: [
                            LearnFilterChip(
                              label: 'All Subjects',
                              selected: selectedCourseId == 'all',
                              category: LearnCategories.notes,
                              onSelected: () =>
                                  setModalState(() => selectedCourseId = 'all'),
                            ),
                            ...courses.map(
                              (course) => Padding(
                                padding: const EdgeInsets.only(left: 8),
                                child: LearnFilterChip(
                                  label: course.courseCode.isNotEmpty
                                      ? course.courseCode
                                      : course.localizedTitle(_learn.langCode),
                                  selected: selectedCourseId == course.id,
                                  category: LearnCategories.notes,
                                  onSelected: () => setModalState(
                                      () => selectedCourseId = course.id),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      CloudeXPrimaryButton(
                        label: 'Create Group & Open Room',
                        backgroundColor: LearnCategories.notes.solid,
                        foregroundColor: LearnCategories.notes.onSolid,
                        expand: true,
                        onPressed: () async {
                          final name = nameCtrl.text.trim();
                          if (name.isEmpty) return;
                          final course = _learn.getCourseById(selectedCourseId);
                          final group = await _social.createGroup(
                            name: name,
                            subjectCode: course?.courseCode ?? 'ALL',
                            subjectTitle: course != null
                                ? course.localizedTitle(_learn.langCode)
                                : 'All Subjects',
                            studyGoal: goalCtrl.text.trim(),
                            description: descCtrl.text.trim(),
                            sharedCourseIds: course != null ? [course.id] : const [],
                          );
                          if (ctx.mounted) Navigator.of(ctx).pop(group);
                        },
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
    nameCtrl.dispose();
    goalCtrl.dispose();
    descCtrl.dispose();
    if (created != null && mounted) {
      Navigator.of(context).push(
        LearnMotion.route(LearnStudyGroupDetailScreen(groupId: created.id)),
      );
    }
  }

  void _openRoom(LearnStudyGroup group) {
    Navigator.of(context).push(
      LearnMotion.route(LearnStudyGroupDetailScreen(groupId: group.id)),
    );
  }

  void _launchGroupPractice(LearnStudyGroup group) {
    final courses = _learn.activeCourses;
    if (courses.isEmpty) return;
    final course = courses.firstWhere(
      (c) =>
          c.courseCode.toUpperCase() == group.subjectCode.toUpperCase() ||
          group.sharedCourseIds.contains(c.id) ||
          c.localizedTitle(_learn.langCode).toLowerCase() ==
              group.subjectTitle.toLowerCase(),
      orElse: () => courses.first,
    );
    final chapter = course.effectiveChapters.first;
    final questions = course.questions.isNotEmpty
        ? course.questions
        : chapter.assessments.expand((a) => a.questions).toList();
    if (questions.isEmpty) return;

    _social.recordGroupQuizPractice(
      groupId: group.id,
      courseId: course.id,
      courseTitle: course.localizedTitle(_learn.langCode),
    );

    Navigator.of(context).push(
      LearnMotion.route(
        LearnQuizEngineScreen(
          course: course,
          chapter: chapter,
          assessment: LearnQuizAssessment(
            id: 'group_${group.id}_${DateTime.now().millisecondsSinceEpoch}',
            title: '${group.name} Practice',
            kind: LearnAssessmentKind.practiceExercise,
            questions: questions.take(6).toList(),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final groups = _social.groups;

    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        backgroundColor: c.background,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        title: Text('Study Groups', style: LearnTypography.title(c)),
        iconTheme: IconThemeData(color: c.textPrimary),
        actions: [
          IconButton(
            tooltip: 'Sync study groups',
            onPressed: _social.isSyncing
                ? null
                : () => _social.syncGroupsFromServer(),
            icon: _social.isSyncing
                ? const CupertinoActivityIndicator(radius: 9)
                : Icon(
                    CupertinoIcons.arrow_clockwise,
                    size: 19,
                    color: c.textSecondary,
                  ),
          ),
          TextButton.icon(
            onPressed: () => LearnJoinCodeSheet.show(context),
            icon: Icon(
              CupertinoIcons.qrcode_viewfinder,
              size: 16,
              color: LearnCategories.notes.ink(c.isDark),
            ),
            label: Text(
              'Join',
              style: TextStyle(
                color: LearnCategories.notes.ink(c.isDark),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: LearnResponsive.maxContentWidth(context),
          ),
          child: ListView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
            children: [
              if (_social.lastError != null) ...[
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 12, vertical: 10),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: c.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: c.divider),
                  ),
                  child: Row(
                    children: [
                      Icon(CupertinoIcons.wifi_exclamationmark,
                          size: 16, color: c.textSecondary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(_social.lastError!,
                            style: LearnTypography.caption(c)),
                      ),
                      TextButton(
                        onPressed: () => _social.syncGroupsFromServer(),
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              ],
              Row(
                children: [
                  Expanded(
                    child: CloudeXPrimaryButton(
                      label: 'Create Study Group',
                      icon: CupertinoIcons.add_circled_solid,
                      backgroundColor: LearnCategories.notes.solid,
                      foregroundColor: LearnCategories.notes.onSolid,
                      expand: true,
                      onPressed: _openCreateGroupDialog,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (groups.isEmpty)
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: c.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: c.divider),
                  ),
                  child: Column(
                    children: [
                      Icon(
                        CupertinoIcons.person_3_fill,
                        size: 36,
                        color: LearnCategories.notes.ink(c.isDark),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'No Study Groups Yet',
                        style: _cardTitleStyle(c),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Create an eLearning study room for group Q&A notes, pinned subjects, shared practice quizzes, and Pomodoro focus sessions.',
                        textAlign: TextAlign.center,
                        style: _bodyStyle(c),
                      ),
                    ],
                  ),
                )
              else
                ...groups.map(
                  (g) => Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => _openRoom(g),
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: c.surface,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: c.divider),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 40,
                                  height: 40,
                                  decoration: BoxDecoration(
                                    color:
                                        LearnCategories.notes.soft(c.isDark),
                                    borderRadius: BorderRadius.circular(11),
                                  ),
                                  alignment: Alignment.center,
                                  child: Icon(
                                    CupertinoIcons.book_fill,
                                    color:
                                        LearnCategories.notes.ink(c.isDark),
                                    size: 19,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        g.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: _cardTitleStyle(c),
                                      ),
                                      Text(
                                        '${g.subjectTitle} · ${g.effectiveMembers.length} member(s) · ${g.posts.length} post(s) · ${g.totalFocusMinutes}m focus',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: LearnTypography.caption(c),
                                      ),
                                    ],
                                  ),
                                ),
                                InkWell(
                                  borderRadius: BorderRadius.circular(10),
                                  onTap: () {
                                    Clipboard.setData(
                                        ClipboardData(text: g.joinCode));
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                            'Copied group code ${g.joinCode}'),
                                      ),
                                    );
                                  },
                                  child: Container(
                                    constraints: const BoxConstraints(
                                        minHeight: 44),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: c.surfaceElevated,
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: c.divider),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          g.joinCode,
                                          style: TextStyle(
                                            color: c.textPrimary,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        Icon(
                                          CupertinoIcons.doc_on_doc,
                                          size: 13,
                                          color: c.textSecondary,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (g.studyGoal.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 7),
                                decoration: BoxDecoration(
                                  color: c.surfaceElevated,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  'Goal: ${g.studyGoal}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: LearnTypography.caption(c),
                                ),
                              ),
                            ],
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: CloudeXPrimaryButton(
                                    label: 'Open Workspace',
                                    icon: CupertinoIcons
                                        .arrow_right_circle_fill,
                                    backgroundColor:
                                        LearnCategories.notes.solid,
                                    foregroundColor:
                                        LearnCategories.notes.onSolid,
                                    expand: true,
                                    onPressed: () => _openRoom(g),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                SecondaryButton(
                                  icon: CupertinoIcons.play_fill,
                                  label: 'Quiz',
                                  useBlueAccent: true,
                                  onPressed: () => _launchGroupPractice(g),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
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

/// Complete Study Group Workspace screen strictly inside eLearning:
/// Discussion/Q&A Feed, Pinned Quizzes & Notes, Interactive Pomodoro Focus Timer, and Member Ranking.
class LearnStudyGroupDetailScreen extends StatefulWidget {
  final String groupId;

  const LearnStudyGroupDetailScreen({
    super.key,
    required this.groupId,
  });

  @override
  State<LearnStudyGroupDetailScreen> createState() =>
      _LearnStudyGroupDetailScreenState();
}

class _LearnStudyGroupDetailScreenState
    extends State<LearnStudyGroupDetailScreen> {
  final LearnSocialService _social = LearnSocialService.instance;
  final LearnService _learn = LearnService.instance;
  final TextEditingController _postCtrl = TextEditingController();

  int _tab = 0; // 0 = Feed & Q&A, 1 = Quizzes & Notes, 2 = Focus Timer, 3 = Members
  String _feedFilter = 'all'; // all | question | note | session | quiz
  String _composerKind = 'note'; // note | question

  // Interactive Pomodoro Focus Timer state
  int _selectedPresetMin = 25;
  int _remainingSeconds = 25 * 60;
  bool _timerRunning = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _social.addListener(_onSocialChanged);
    _social.ensureInitialized();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _social.removeListener(_onSocialChanged);
    _postCtrl.dispose();
    super.dispose();
  }

  void _onSocialChanged() {
    if (mounted) setState(() {});
  }

  void _selectPresetMinutes(int mins) {
    _timer?.cancel();
    setState(() {
      _timerRunning = false;
      _selectedPresetMin = mins;
      _remainingSeconds = mins * 60;
    });
  }

  void _toggleTimer(LearnStudyGroup group) {
    if (_timerRunning) {
      _timer?.cancel();
      setState(() => _timerRunning = false);
      return;
    }
    setState(() => _timerRunning = true);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_remainingSeconds <= 1) {
        t.cancel();
        setState(() {
          _timerRunning = false;
          _remainingSeconds = 0;
        });
        _completeFocusSession(group, _selectedPresetMin);
      } else {
        setState(() => _remainingSeconds--);
      }
    });
  }

  void _resetTimer() {
    _timer?.cancel();
    setState(() {
      _timerRunning = false;
      _remainingSeconds = _selectedPresetMin * 60;
    });
  }

  Future<void> _completeFocusSession(
      LearnStudyGroup group, int minutesOverride) async {
    _timer?.cancel();
    final elapsedSec = (_selectedPresetMin * 60) - _remainingSeconds;
    final studiedMin = minutesOverride > 0
        ? minutesOverride
        : (elapsedSec / 60).round().clamp(1, _selectedPresetMin);
    await _social.logFocusSession(
      groupId: group.id,
      minutes: studiedMin,
    );
    if (!mounted) return;
    setState(() {
      _timerRunning = false;
      _remainingSeconds = _selectedPresetMin * 60;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
            'Logged $studiedMin min focus session (+${studiedMin * 2} XP).'),
      ),
    );
  }

  String _formatClock(int totalSeconds) {
    final m = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final s = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Future<void> _submitPost(LearnStudyGroup group) async {
    final text = _postCtrl.text.trim();
    if (text.isEmpty) return;
    _postCtrl.clear();
    await _social.addGroupPost(
      groupId: group.id,
      kind: _composerKind,
      content: text,
      courseTitle: group.subjectTitle,
    );
  }

  Future<void> _openRepliesSheet(
    LearnStudyGroup group,
    StudyGroupPost post,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _StudyGroupRepliesModal(
        groupId: group.id,
        initialPost: post,
      ),
    );
  }

  Future<void> _openPinSubjectPicker(LearnStudyGroup group) async {
    final courses = _learn.activeCourses;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final c = LearnColors.of(ctx);
        return Material(
          color: c.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          clipBehavior: Clip.antiAlias,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Pin Subject to Study Group',
                      style: LearnTypography.title(c)),
                  const SizedBox(height: 10),
                  if (courses.isEmpty)
                    Text('No subjects available in your library yet.',
                        style: _bodyStyle(c))
                  else
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 320),
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: courses.length,
                        itemBuilder: (_, idx) {
                          final course = courses[idx];
                          final alreadyPinned =
                              group.sharedCourseIds.contains(course.id);
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              course.localizedTitle(_learn.langCode),
                              style: _cardTitleStyle(c),
                            ),
                            subtitle: Text(
                              '${course.courseCode} · ${course.effectiveChapters.length} chapters',
                              style: LearnTypography.caption(c),
                            ),
                            trailing: Icon(
                              alreadyPinned
                                  ? CupertinoIcons.checkmark_circle_fill
                                  : CupertinoIcons.plus_circle,
                              color: LearnCategories.notes.ink(c.isDark),
                            ),
                            onTap: () async {
                              if (alreadyPinned) {
                                await _social.removeCourseFromGroup(
                                    group.id, course.id);
                              } else {
                                await _social.attachCourseToGroup(
                                    group.id, course.id);
                              }
                              if (ctx.mounted) Navigator.pop(ctx);
                            },
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _editStudyGoal(LearnStudyGroup group) async {
    final goalCtrl = TextEditingController(text: group.studyGoal);
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final c = LearnColors.of(ctx);
        return AlertDialog(
          backgroundColor: c.surface,
          title: Text('Edit Study Goal', style: _cardTitleStyle(c)),
          content: TextField(
            controller: goalCtrl,
            autofocus: true,
            style: TextStyle(color: c.textPrimary),
            decoration: InputDecoration(
              hintText: 'Enter study milestone or exam target',
              hintStyle: TextStyle(color: c.textMuted),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
    if (saved == true) {
      await _social.updateGroupDetails(group.id,
          studyGoal: goalCtrl.text.trim());
    }
    goalCtrl.dispose();
  }

  Future<void> _openShareToMessengerSheet(LearnStudyGroup group) async {
    final c = LearnColors.of(context);
    final messenger = MessengerService.instance;
    final threads = messenger.threads.where((t) => !t.isArchived).toList();

    final selectedThreadId = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: c.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Send Study Group Invite via iMessage',
                style: _cardTitleStyle(c),
              ),
              const SizedBox(height: 4),
              Text(
                'Shares invite code ${group.joinCode} to a CloudeX Cloud conversation.',
                style: LearnTypography.caption(c),
              ),
              const SizedBox(height: 12),
              if (threads.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    'No active iMessage chats found yet. Add a friend in CloudeX Cloud first, or copy code ${group.joinCode}.',
                    style: TextStyle(color: c.textSecondary, fontSize: 13),
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 280),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: threads.length,
                    separatorBuilder: (_, __) => Divider(color: c.divider, height: 1),
                    itemBuilder: (_, idx) {
                      final t = threads[idx];
                      final title = t.isGroup
                          ? (t.groupName.isNotEmpty ? t.groupName : 'Group Chat')
                          : t.peer.displayName;
                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                        leading: CircleAvatar(
                          backgroundColor: c.primarySoft,
                          child: Icon(
                            t.isGroup ? CupertinoIcons.person_3_fill : CupertinoIcons.person_fill,
                            color: c.primary,
                            size: 18,
                          ),
                        ),
                        title: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: c.textPrimary, fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          t.isGroup ? '${t.memberCount} members' : '@${t.peer.username}',
                          style: LearnTypography.caption(c),
                        ),
                        trailing: Icon(CupertinoIcons.paperplane_fill, color: c.primary, size: 17),
                        onTap: () => Navigator.pop(ctx, t.threadId),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );

    if (selectedThreadId == null || !mounted) return;
    final ok = await _social.shareGroupInviteToMessenger(
      group: group,
      threadId: selectedThreadId,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Study Group invite sent to iMessage.'
              : 'Could not send invite right now. Check connection and try again.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final group = _social.groupById(widget.groupId);

    if (group == null) {
      return Scaffold(
        backgroundColor: c.background,
        appBar: AppBar(
          backgroundColor: c.background,
          elevation: 0,
          iconTheme: IconThemeData(color: c.textPrimary),
          title: Text('Study Room', style: LearnTypography.title(c)),
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Study group not found or left.',
                    style: _cardTitleStyle(c)),
                const SizedBox(height: 12),
                CloudeXPrimaryButton(
                  label: 'Back to Study Groups',
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        backgroundColor: c.background,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        iconTheme: IconThemeData(color: c.textPrimary),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              group.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: LearnTypography.title(c).copyWith(fontSize: 17),
            ),
            Text(
              '${group.subjectTitle} · ${group.joinCode}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: LearnTypography.caption(c),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Send invite via iMessage',
            visualDensity: VisualDensity.compact,
            onPressed: () => _openShareToMessengerSheet(group),
            icon: Icon(CupertinoIcons.paperplane,
                size: 18, color: c.primary),
          ),
          IconButton(
            tooltip: 'Copy invite code',
            visualDensity: VisualDensity.compact,
            onPressed: () {
              Clipboard.setData(ClipboardData(text: group.joinCode));
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Copied code ${group.joinCode}')),
              );
            },
            icon: Icon(CupertinoIcons.doc_on_doc,
                size: 18, color: LearnCategories.notes.ink(c.isDark)),
          ),
          IconButton(
            tooltip: 'Share group code',
            visualDensity: VisualDensity.compact,
            onPressed: () {
              SharePlus.instance.share(
                ShareParams(
                  text:
                      'Join my CloudeX eLearning Study Group "${group.name}" with code: ${group.joinCode}',
                ),
              );
            },
            icon: Icon(CupertinoIcons.share,
                size: 18, color: LearnCategories.notes.ink(c.isDark)),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_social.lastError != null && _social.lastError!.isNotEmpty)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: c.warningSoft,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: c.warning.withValues(alpha: 0.4)),
              ),
              child: Row(
                children: [
                  Icon(CupertinoIcons.wifi_slash, size: 15, color: c.warning),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _social.lastError!,
                      style: TextStyle(color: c.textPrimary, fontSize: 12),
                    ),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(44, 32),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: () => _social.syncGroupsFromServer(),
                    child: Text('Retry', style: TextStyle(color: c.primary, fontSize: 12, fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
            ),
          // Goal bar & Tab switcher
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _editStudyGoal(group),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 9),
                    decoration: BoxDecoration(
                      color: c.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: c.divider),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          CupertinoIcons.flag_fill,
                          size: 15,
                          color: LearnCategories.notes.ink(c.isDark),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            group.studyGoal.isNotEmpty
                                ? group.studyGoal
                                : 'Tap to set a shared study goal for this group',
                            style: group.studyGoal.isNotEmpty
                                ? TextStyle(
                                    color: c.textPrimary,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                  )
                                : LearnTypography.caption(c),
                          ),
                        ),
                        Icon(CupertinoIcons.pencil,
                            size: 14, color: c.textMuted),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _detailTabChip(c, 0, 'Feed & Q&A'),
                      const SizedBox(width: 8),
                      _detailTabChip(c, 1, 'Quizzes & Notes'),
                      const SizedBox(width: 8),
                      _detailTabChip(c, 2, 'Focus Timer'),
                      const SizedBox(width: 8),
                      _detailTabChip(c, 3, 'Members'),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Divider(color: c.divider, height: 1),
          Expanded(
            child: _tab == 0
                ? _buildFeedTab(c, group)
                : (_tab == 1
                    ? _buildQuizzesAndNotesTab(c, group)
                    : (_tab == 2
                        ? _buildFocusTimerTab(c, group)
                        : _buildMembersTab(c, group))),
          ),
        ],
      ),
    );
  }

  Widget _detailTabChip(LearnColors c, int idx, String label) {
    return LearnFilterChip(
      label: label,
      selected: _tab == idx,
      category: LearnCategories.notes,
      onSelected: () => setState(() => _tab = idx),
    );
  }

  Widget _buildFeedTab(LearnColors c, LearnStudyGroup group) {
    final myId = AccountService.instance.account.cloudexId;
    final filtered = group.posts.where((p) {
      if (_feedFilter == 'all') return true;
      return p.kind == _feedFilter;
    }).toList();
    final pinned = filtered.where((p) => p.pinned).toList();
    final regular = filtered.where((p) => !p.pinned).toList();
    final ordered = [...pinned, ...regular];

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final pair in const [
                  ('all', 'All'),
                  ('question', 'Questions'),
                  ('note', 'Notes'),
                  ('session', 'Focus Logs'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: LearnFilterChip(
                      label: pair.$2,
                      selected: _feedFilter == pair.$1,
                      category: LearnCategories.quiz,
                      onSelected: () => setState(() => _feedFilter = pair.$1),
                    ),
                  ),
              ],
            ),
          ),
        ),
        Expanded(
          child: ordered.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          CupertinoIcons.chat_bubble_text,
                          size: 36,
                          color: c.textMuted,
                        ),
                        const SizedBox(height: 10),
                        Text('No Notes or Questions Yet',
                            style: _cardTitleStyle(c)),
                        const SizedBox(height: 4),
                        Text(
                          'Share formula summaries, ask your study group a question, or log a focus session.',
                          textAlign: TextAlign.center,
                          style: _bodyStyle(c),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
                  itemCount: ordered.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (_, idx) {
                    final post = ordered[idx];
                    final kindLabel = switch (post.kind) {
                      'question' => 'Question',
                      'quiz' => 'Quiz Practice',
                      'session' => 'Focus Session',
                      _ => 'Study Note',
                    };
                    final canDelete =
                        post.authorId == myId || group.creatorId == myId || post.authorId.isEmpty;
                    return Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: c.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: post.pinned
                              ? LearnCategories.notes.ink(c.isDark)
                              : c.divider,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: LearnCategories.notes.soft(c.isDark),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  kindLabel,
                                  style: TextStyle(
                                    color: LearnCategories.notes.ink(c.isDark),
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              if (post.pinned) ...[
                                const SizedBox(width: 6),
                                Icon(CupertinoIcons.pin_fill,
                                    size: 13,
                                    color:
                                        LearnCategories.notes.ink(c.isDark)),
                              ],
                              const Spacer(),
                              Text(
                                post.authorName,
                                style: LearnTypography.caption(c),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(post.content, style: _bodyStyle(c)),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 2,
                            runSpacing: 2,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              TextButton.icon(
                                style: TextButton.styleFrom(
                                  minimumSize: const Size(44, 44),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8),
                                ),
                                onPressed: () =>
                                    _openRepliesSheet(group, post),
                                icon: Icon(CupertinoIcons.chat_bubble,
                                    size: 15, color: c.textSecondary),
                                label: Text(
                                  post.replies.isEmpty
                                      ? 'Reply'
                                      : '${post.replies.length} Repl${post.replies.length == 1 ? "y" : "ies"}',
                                  style: TextStyle(
                                      color: c.textSecondary, fontSize: 12.5),
                                ),
                              ),
                              if (post.resolved)
                                Container(
                                  margin: const EdgeInsets.only(right: 6),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: c.successSoft,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    'Solved',
                                    style: TextStyle(
                                      color: c.success,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              if (_social.canModerate(group))
                                IconButton(
                                  tooltip: post.pinned ? 'Unpin' : 'Pin post',
                                  onPressed: () =>
                                      _social.togglePinPost(group.id, post.id),
                                  icon: Icon(
                                    post.pinned
                                        ? CupertinoIcons.pin_slash
                                        : CupertinoIcons.pin,
                                    size: 16,
                                    color: c.textSecondary,
                                  ),
                                ),
                              if (canDelete)
                                IconButton(
                                  tooltip: 'Delete post',
                                  onPressed: () =>
                                      _social.deleteGroupPost(group.id, post.id),
                                  icon: Icon(
                                    CupertinoIcons.trash,
                                    size: 16,
                                    color: c.textSecondary,
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
        SafeArea(
          top: false,
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            decoration: BoxDecoration(
              color: c.surface,
              border: Border(top: BorderSide(color: c.divider)),
            ),
            child: Row(
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () {
                    setState(() {
                      _composerKind =
                          _composerKind == 'note' ? 'question' : 'note';
                    });
                  },
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 44),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: LearnCategories.notes.soft(c.isDark),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Center(
                      child: Text(
                        _composerKind == 'note' ? 'Note' : 'Q&A',
                        style: TextStyle(
                          color: LearnCategories.notes.ink(c.isDark),
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _postCtrl,
                    style: TextStyle(color: c.textPrimary, fontSize: 14),
                    decoration: InputDecoration(
                      hintText: _composerKind == 'note'
                          ? 'Share a summary note...'
                          : 'Ask a study question...',
                      hintStyle: TextStyle(color: c.textMuted, fontSize: 13.5),
                      filled: true,
                      fillColor: c.inputBackground,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: c.divider),
                      ),
                    ),
                    onSubmitted: (_) => _submitPost(group),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 44,
                  height: 44,
                  child: IconButton(
                    tooltip: 'Post to study group',
                    style: IconButton.styleFrom(
                      backgroundColor: LearnCategories.notes.solid,
                      foregroundColor: LearnCategories.notes.onSolid,
                    ),
                    onPressed: () => _submitPost(group),
                    icon: const Icon(CupertinoIcons.arrow_up, size: 18),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildQuizzesAndNotesTab(LearnColors c, LearnStudyGroup group) {
    final allCourses = _learn.activeCourses;
    final pinned = allCourses.where((course) {
      if (group.sharedCourseIds.contains(course.id)) return true;
      if (group.subjectCode != 'ALL' &&
          course.courseCode.toUpperCase() == group.subjectCode.toUpperCase()) {
        return true;
      }
      return false;
    }).toList();
    final subjectsToShow = pinned.isNotEmpty
        ? pinned
        : (allCourses.isNotEmpty ? [allCourses.first] : <LearningTopic>[]);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        Row(
          children: [
            Expanded(
              child: Text('Shared Subjects & Decks',
                  style: LearnTypography.sectionTitle(c)),
            ),
            TextButton.icon(
              onPressed: () => _openPinSubjectPicker(group),
              icon: Icon(CupertinoIcons.plus_circle,
                  size: 16, color: LearnCategories.notes.ink(c.isDark)),
              label: Text(
                'Pin Subject',
                style: TextStyle(
                  color: LearnCategories.notes.ink(c.isDark),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (subjectsToShow.isEmpty)
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: c.divider),
            ),
            child: Text(
              'No subjects available in your eLearning library yet. Install or select a course first.',
              style: _bodyStyle(c),
            ),
          )
        else
          ...subjectsToShow.map((course) {
            final title = course.localizedTitle(_learn.langCode);
            final chapters = course.effectiveChapters;
            final chapter = chapters.first;
            final qPool = course.questions.isNotEmpty
                ? course.questions
                : chapter.assessments.expand((a) => a.questions).toList();
            return Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: c.divider),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: _cardTitleStyle(c)),
                  const SizedBox(height: 3),
                  Text(
                    '${course.courseCode} · ${chapters.length} chapter(s) · ${qPool.length} question(s)',
                    style: LearnTypography.caption(c),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      if (qPool.isNotEmpty)
                        Expanded(
                          child: CloudeXPrimaryButton(
                            label: 'Practice Quiz',
                            icon: CupertinoIcons.play_fill,
                            backgroundColor: LearnCategories.quiz.solid,
                            foregroundColor: LearnCategories.quiz.onSolid,
                            expand: true,
                            onPressed: () {
                              _social.recordGroupQuizPractice(
                                groupId: group.id,
                                courseId: course.id,
                                courseTitle: title,
                              );
                              Navigator.of(context).push(
                                LearnMotion.route(
                                  LearnQuizEngineScreen(
                                    course: course,
                                    chapter: chapter,
                                    assessment: LearnQuizAssessment(
                                      id: 'grp_${group.id}_${course.id}',
                                      title: '$title Practice',
                                      kind:
                                          LearnAssessmentKind.practiceExercise,
                                      questions: qPool.take(8).toList(),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      if (qPool.isNotEmpty) const SizedBox(width: 10),
                      Expanded(
                        child: SecondaryButton(
                          icon: CupertinoIcons.book_fill,
                          label: 'Open Notes',
                          useBlueAccent: true,
                          expand: true,
                          onPressed: () {
                            Navigator.of(context).push(
                              LearnMotion.route(
                                  LearnSubjectScreen(courseId: course.id)),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          }),
      ],
    );
  }

  Widget _buildFocusTimerTab(LearnColors c, LearnStudyGroup group) {
    final totalPresetSec = math.max(1, _selectedPresetMin * 60);
    final progress = 1.0 - (_remainingSeconds / totalPresetSec).clamp(0.0, 1.0);
    final accentInk = LearnCategories.notes.ink(c.isDark);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: c.divider),
          ),
          child: Column(
            children: [
              Text('Group Pomodoro Timer', style: LearnTypography.title(c)),
              const SizedBox(height: 6),
              Text(
                'Total logged by group: ${group.totalFocusMinutes} min',
                style: LearnTypography.caption(c),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  for (final preset in const [
                    (15, '15m Sprint'),
                    (25, '25m Focus'),
                    (50, '50m Deep'),
                    (5, '5m Break'),
                  ])
                    LearnFilterChip(
                      label: preset.$2,
                      selected: _selectedPresetMin == preset.$1,
                      category: LearnCategories.notes,
                      onSelected: () => _selectPresetMinutes(preset.$1),
                    ),
                ],
              ),
              const SizedBox(height: 22),
              Text(
                _formatClock(_remainingSeconds),
                style: TextStyle(
                  color: c.textPrimary,
                  fontSize: 48,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -1.0,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 8,
                  backgroundColor: c.divider,
                  valueColor: AlwaysStoppedAnimation<Color>(accentInk),
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: CloudeXPrimaryButton(
                      label: _timerRunning ? 'Pause' : 'Start Focus',
                      icon: _timerRunning
                          ? CupertinoIcons.pause_fill
                          : CupertinoIcons.play_fill,
                      backgroundColor: LearnCategories.notes.solid,
                      foregroundColor: LearnCategories.notes.onSolid,
                      expand: true,
                      onPressed: () => _toggleTimer(group),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SecondaryButton(
                    icon: CupertinoIcons.refresh,
                    label: 'Reset',
                    onPressed: _resetTimer,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                  onPressed: () =>
                      _completeFocusSession(group, _selectedPresetMin),
                  child: Text(
                    'Complete & Log $_selectedPresetMin min (+${_selectedPresetMin * 2} XP)',
                    style: TextStyle(
                      color: accentInk,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMembersTab(LearnColors c, LearnStudyGroup group) {
    final members = List<StudyGroupMember>.from(group.effectiveMembers)
      ..sort((a, b) {
        final xpDiff = b.xp.compareTo(a.xp);
        if (xpDiff != 0) return xpDiff;
        return b.focusMinutes.compareTo(a.focusMinutes);
      });

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: c.divider),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Study Group Invite Code',
                        style: LearnTypography.caption(c)),
                    const SizedBox(height: 2),
                    Text(
                      group.joinCode,
                      style: TextStyle(
                        color: c.textPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.0,
                      ),
                    ),
                  ],
                ),
              ),
              SecondaryButton(
                icon: CupertinoIcons.doc_on_doc,
                label: 'Copy',
                useBlueAccent: true,
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: group.joinCode));
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Copied ${group.joinCode}')),
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'Member Contributions (${members.length})',
          style: LearnTypography.sectionTitle(c),
        ),
        const SizedBox(height: 8),
        ...members.asMap().entries.map((entry) {
          final rank = entry.key + 1;
          final m = entry.value;
          return Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: c.divider),
            ),
            child: Row(
              children: [
                Text(
                  '#$rank',
                  style: TextStyle(
                    color: rank == 1
                        ? LearnCategories.notes.ink(c.isDark)
                        : c.textSecondary,
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(m.displayName, style: _cardTitleStyle(c)),
                      Text(
                        '${m.focusMinutes}m focus · ${m.quizzesCompleted} quiz · ${m.role}',
                        style: LearnTypography.caption(c),
                      ),
                    ],
                  ),
                ),
                Text(
                  '${m.xp} XP',
                  style: TextStyle(
                    color: c.textPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                  ),
                ),
              ],
            ),
          );
        }),
        const SizedBox(height: 16),
        SecondaryButton(
          icon: CupertinoIcons.trash,
          label: 'Leave Study Group',
          onPressed: () async {
            await _social.leaveGroup(group.id);
            if (mounted) Navigator.pop(context);
          },
        ),
      ],
    );
  }
}

/// Real-data Leaderboard showing your XP, streak, level, and connected friends.
class LearnLeaderboardScreen extends StatefulWidget {
  const LearnLeaderboardScreen({super.key});

  @override
  State<LearnLeaderboardScreen> createState() => _LearnLeaderboardScreenState();
}

class _LearnLeaderboardScreenState extends State<LearnLeaderboardScreen> {
  final LearnSocialService _social = LearnSocialService.instance;
  int _tab = 0; // 0 = Overall, 1 = Weekly, 2 = Friends

  @override
  void initState() {
    super.initState();
    _social.ensureInitialized().then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final entries = _social.buildLeaderboard(weeklyOnly: _tab == 1);
    final myIndex = entries.indexWhere((e) => e.isCurrentUser);
    final myRank = myIndex >= 0 ? myIndex + 1 : 1;
    final me = myIndex >= 0 ? entries[myIndex] : entries.first;

    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        backgroundColor: c.background,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        title: Text('Leaderboard', style: LearnTypography.title(c)),
        iconTheme: IconThemeData(color: c.textPrimary),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: LearnResponsive.maxContentWidth(context),
          ),
          child: ListView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
            children: [
              // Filter tabs
              Row(
                children: [
                  LearnFilterChip(
                    label: 'Overall',
                    selected: _tab == 0,
                    category: LearnCategories.formula,
                    onSelected: () => setState(() => _tab = 0),
                  ),
                  const SizedBox(width: 8),
                  LearnFilterChip(
                    label: 'Today / Weekly',
                    selected: _tab == 1,
                    category: LearnCategories.dailyChallenge,
                    onSelected: () => setState(() => _tab = 1),
                  ),
                  const SizedBox(width: 8),
                  LearnFilterChip(
                    label: 'Friends',
                    selected: _tab == 2,
                    category: LearnCategories.progress,
                    onSelected: () => setState(() => _tab = 2),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Your Rank Highlight Card
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: LearnCategories.formula.soft(c.isDark),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: LearnCategories.formula.solid.withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: LearnCategories.formula.solid,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        '#$myRank',
                        style: TextStyle(
                          color: LearnCategories.formula.onSolid,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            me.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _cardTitleStyle(c),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Level ${me.level} - ${me.streakDays}d streak',
                            style: LearnTypography.caption(c),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      '${me.xp} XP',
                      style: TextStyle(
                        color: LearnCategories.formula.ink(c.isDark),
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              Text('Rankings', style: LearnTypography.sectionTitle(c)),
              const SizedBox(height: 8),
              ...entries.asMap().entries.map((entry) {
                final rank = entry.key + 1;
                final item = entry.value;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: item.isCurrentUser ? c.surfaceElevated : c.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: item.isCurrentUser
                            ? LearnCategories.formula.solid
                            : c.divider,
                      ),
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 28,
                          child: Text(
                            '#$rank',
                            style: TextStyle(
                              color: rank == 1
                                  ? LearnCategories.formula.ink(c.isDark)
                                  : c.textSecondary,
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.isCurrentUser
                                    ? '${item.displayName} (You)'
                                    : item.displayName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: _cardTitleStyle(c),
                              ),
                              Text(
                                '@${item.handle}',
                                style: LearnTypography.caption(c),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          item.isSyncedScore ? '${item.xp} XP' : 'Connected',
                          style: TextStyle(
                            color: item.isSyncedScore
                                ? c.textPrimary
                                : c.textMuted,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),

              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: c.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: c.divider),
                ),
                child: Row(
                  children: [
                    Icon(
                      CupertinoIcons.person_add_solid,
                      color: LearnCategories.video.ink(c.isDark),
                      size: 20,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Add more friends to compete together on your leaderboard.',
                        style: _bodyStyle(c),
                      ),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: () {
                        Navigator.of(context)
                            .push(
                              LearnMotion.route(
                                const LearnSocialConnectionsScreen(
                                  initialTab: 2,
                                ),
                              ),
                            )
                            .then((_) {
                          if (mounted) setState(() {});
                        });
                      },
                      child: const Text('Add Friend'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Profile Social Connections screen: Following, Followers, and Add Friend.
class LearnSocialConnectionsScreen extends StatefulWidget {
  final int initialTab; // 0 = Following, 1 = Followers, 2 = Add Friend

  const LearnSocialConnectionsScreen({
    super.key,
    this.initialTab = 0,
  });

  @override
  State<LearnSocialConnectionsScreen> createState() =>
      _LearnSocialConnectionsScreenState();
}

class _LearnSocialConnectionsScreenState
    extends State<LearnSocialConnectionsScreen> {
  final FriendsSharingService _friends = FriendsSharingService.instance;
  final LearnSocialService _social = LearnSocialService.instance;
  final TextEditingController _searchCtrl = TextEditingController();
  late int _tab;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab.clamp(0, 2);
    _friends.addListener(_refresh);
    _social.ensureInitialized();
  }

  @override
  void dispose() {
    _friends.removeListener(_refresh);
    _searchCtrl.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final account = AccountService.instance.account;
    final following = _social.following;
    final followers = _social.followers;
    final searchResults =
        _query.trim().isEmpty ? <FriendContact>[] : _friends.searchDirectory(_query);

    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        backgroundColor: c.background,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        title: Text('Friends & Community', style: LearnTypography.title(c)),
        iconTheme: IconThemeData(color: c.textPrimary),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(context).push(
                LearnMotion.route(const FriendsSharingScreen()),
              );
            },
            child: const Text('Cloud Share'),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: LearnResponsive.maxContentWidth(context),
          ),
          child: ListView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
            children: [
              Row(
                children: [
                  LearnFilterChip(
                    label: 'Following (${following.length})',
                    selected: _tab == 0,
                    category: LearnCategories.video,
                    onSelected: () => setState(() => _tab = 0),
                  ),
                  const SizedBox(width: 8),
                  LearnFilterChip(
                    label: 'Followers (${followers.length})',
                    selected: _tab == 1,
                    category: LearnCategories.notes,
                    onSelected: () => setState(() => _tab = 1),
                  ),
                  const SizedBox(width: 8),
                  LearnFilterChip(
                    label: 'Add Friend',
                    selected: _tab == 2,
                    category: LearnCategories.quiz,
                    onSelected: () => setState(() => _tab = 2),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              if (_tab == 0) ...[
                if (following.isEmpty)
                  _InlineEmptyCard(
                    c: c,
                    icon: CupertinoIcons.person_2_fill,
                    message:
                        'You are not following anyone yet. Open Add Friend to connect.',
                  )
                else
                  ...following.map(
                    (f) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _FriendRowCard(
                        c: c,
                        contact: f,
                        actionLabel: f.status == FriendStatus.accepted
                            ? 'Unfollow'
                            : 'Cancel',
                        isPrimaryAction: false,
                        onAction: () => _friends.removeFriend(f.cloudexId),
                      ),
                    ),
                  ),
              ] else if (_tab == 1) ...[
                if (followers.isEmpty)
                  _InlineEmptyCard(
                    c: c,
                    icon: CupertinoIcons.person_crop_circle,
                    message:
                        'No followers yet. Share your CloudeX ID so friends can find you.',
                  )
                else
                  ...followers.map(
                    (f) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _FriendRowCard(
                        c: c,
                        contact: f,
                        actionLabel: f.status == FriendStatus.incomingPending
                            ? 'Accept'
                            : 'Mutual',
                        isPrimaryAction:
                            f.status == FriendStatus.incomingPending,
                        onAction: f.status == FriendStatus.incomingPending
                            ? () => _friends.acceptFriendRequest(f.cloudexId)
                            : null,
                      ),
                    ),
                  ),
              ] else ...[
                // Shareable ID Card
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: c.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: c.divider),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Your CloudeX ID',
                              style: LearnTypography.caption(c),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              account.cloudexId.isEmpty
                                  ? 'BYTEX-LOCAL'
                                  : account.cloudexId,
                              style: _cardTitleStyle(c),
                            ),
                          ],
                        ),
                      ),
                      SecondaryButton(
                        icon: CupertinoIcons.doc_on_doc,
                        label: 'Copy ID',
                        onPressed: () {
                          final id = account.cloudexId.isEmpty
                              ? 'BYTEX-LOCAL'
                              : account.cloudexId;
                          Clipboard.setData(ClipboardData(text: id));
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Copied $id')),
                          );
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                LearnSearchField(
                  controller: _searchCtrl,
                  hintText: 'Search username or BYTEX-XXXXX ID...',
                  onChanged: (v) => setState(() => _query = v),
                  onClear: () => setState(() => _query = ''),
                ),
                const SizedBox(height: 12),
                if (_query.trim().isEmpty)
                  _InlineEmptyCard(
                    c: c,
                    icon: CupertinoIcons.search,
                    message:
                        'Enter a friend\'s username or BYTEX ID above to send a friend request.',
                  )
                else
                  ...searchResults.map((candidate) {
                    final isAccepted = _friends.acceptedFriends
                        .any((f) => f.cloudexId == candidate.cloudexId);
                    final isOutgoing = _friends.outgoingRequests
                        .any((f) => f.cloudexId == candidate.cloudexId);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _FriendRowCard(
                        c: c,
                        contact: candidate,
                        actionLabel: isAccepted
                            ? 'Following'
                            : isOutgoing
                                ? 'Requested'
                                : 'Add Friend',
                        isPrimaryAction: !isAccepted && !isOutgoing,
                        onAction: (!isAccepted && !isOutgoing)
                            ? () => _friends.sendFriendRequest(candidate)
                            : null,
                      ),
                    );
                  }),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SearchResultTile extends StatelessWidget {
  final LearnColors c;
  final LearnCategoryColor category;
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _SearchResultTile({
    required this.c,
    required this.category,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return LearnTactileCard(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: c.divider, width: 1.0),
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: category.soft(c.isDark),
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: Icon(icon, size: 17, color: category.ink(c.isDark)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _cardTitleStyle(c),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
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
    );
  }
}

class _FriendRowCard extends StatelessWidget {
  final LearnColors c;
  final FriendContact contact;
  final String actionLabel;
  final bool isPrimaryAction;
  final VoidCallback? onAction;

  const _FriendRowCard({
    required this.c,
    required this.contact,
    required this.actionLabel,
    required this.isPrimaryAction,
    required this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.divider),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: LearnCategories.profile.soft(c.isDark),
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Icon(
              CupertinoIcons.person_fill,
              size: 18,
              color: LearnCategories.profile.ink(c.isDark),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  contact.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _cardTitleStyle(c),
                ),
                Text(
                  '@${contact.username} - ${contact.cloudexId}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: LearnTypography.caption(c),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: onAction,
            child: Container(
              constraints: const BoxConstraints(minHeight: 36),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: isPrimaryAction
                    ? LearnCategories.quiz.solid
                    : c.surfaceElevated,
                borderRadius: BorderRadius.circular(10),
                border: isPrimaryAction ? null : Border.all(color: c.divider),
              ),
              alignment: Alignment.center,
              child: Text(
                actionLabel,
                style: TextStyle(
                  color: isPrimaryAction
                      ? LearnCategories.quiz.onSolid
                      : c.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _InlineEmptyCard extends StatelessWidget {
  final LearnColors c;
  final IconData icon;
  final String message;

  const _InlineEmptyCard({
    required this.c,
    required this.icon,
    required this.message,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.divider),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: c.textMuted),
          const SizedBox(width: 10),
          Expanded(
            child: Text(message, style: LearnTypography.caption(c)),
          ),
        ],
      ),
    );
  }
}

class _StudyGroupRepliesModal extends StatefulWidget {
  final String groupId;
  final StudyGroupPost initialPost;

  const _StudyGroupRepliesModal({
    required this.groupId,
    required this.initialPost,
  });

  @override
  State<_StudyGroupRepliesModal> createState() =>
      _StudyGroupRepliesModalState();
}

class _StudyGroupRepliesModalState extends State<_StudyGroupRepliesModal> {
  final LearnSocialService _social = LearnSocialService.instance;
  final TextEditingController _replyCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _social.addListener(_onChanged);
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _social.removeListener(_onChanged);
    _replyCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final currentGroup = _social.groupById(widget.groupId);
    final currentPost = currentGroup?.posts.firstWhere(
          (p) => p.id == widget.initialPost.id,
          orElse: () => widget.initialPost,
        ) ??
        widget.initialPost;
    final inset = MediaQuery.of(context).viewInsets.bottom;
    final sheetHeight = math.min(
      MediaQuery.of(context).size.height * 0.72,
      460.0 + inset,
    );

    return Container(
      height: sheetHeight,
      padding: EdgeInsets.fromLTRB(18, 14, 18, 16 + inset),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        border: Border.all(color: c.divider),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Thread · ${currentPost.authorName}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: LearnTypography.title(c),
                  ),
                ),
                IconButton(
                  tooltip: 'Close thread',
                  onPressed: () => Navigator.pop(context),
                  icon:
                      Icon(CupertinoIcons.xmark, size: 18, color: c.textSecondary),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              currentPost.content,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: c.textPrimary, fontSize: 13.5, height: 1.4),
            ),
            const SizedBox(height: 10),
            Divider(color: c.divider, height: 1),
            const SizedBox(height: 10),
            Expanded(
              child: currentPost.replies.isEmpty
                  ? Align(
                      alignment: Alignment.topLeft,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          'No replies yet. Add an explanation or answer below.',
                          style: LearnTypography.caption(c),
                        ),
                      ),
                    )
                  : ListView.separated(
                      itemCount: currentPost.replies.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, idx) {
                        final r = currentPost.replies[idx];
                        final canAccept = currentGroup != null &&
                            _social.canAcceptAnswer(currentGroup, currentPost);
                        return Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: r.isAcceptedAnswer
                                ? c.successSoft
                                : c.surfaceElevated,
                            borderRadius: BorderRadius.circular(10),
                            border: r.isAcceptedAnswer
                                ? Border.all(
                                    color: c.success.withValues(alpha: 0.55),
                                  )
                                : null,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      r.authorName,
                                      style: TextStyle(
                                        color: c.textPrimary,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  if (r.isAcceptedAnswer)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: c.success,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: const Text(
                                        'Accepted Answer',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  if (canAccept)
                                    TextButton(
                                      style: TextButton.styleFrom(
                                        minimumSize: const Size(44, 30),
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8),
                                      ),
                                      onPressed: () => _social.acceptAnswer(
                                        groupId: widget.groupId,
                                        postId: currentPost.id,
                                        replyId: r.id,
                                      ),
                                      child: Text(
                                        r.isAcceptedAnswer ? 'Unmark' : 'Accept',
                                        style: TextStyle(
                                          color: r.isAcceptedAnswer
                                              ? c.textSecondary
                                              : c.primary,
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                r.content,
                                style: TextStyle(
                                  color: c.textPrimary,
                                  fontSize: 13.5,
                                  height: 1.38,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _replyCtrl,
                    style: TextStyle(color: c.textPrimary),
                    decoration: InputDecoration(
                      hintText: 'Write a reply...',
                      hintStyle: TextStyle(color: c.textMuted),
                      filled: true,
                      fillColor: c.inputBackground,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: c.divider),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  height: 44,
                  width: 44,
                  child: IconButton(
                    tooltip: 'Send reply',
                    style: IconButton.styleFrom(
                      backgroundColor: LearnCategories.notes.solid,
                      foregroundColor: LearnCategories.notes.onSolid,
                    ),
                    onPressed: () async {
                      final txt = _replyCtrl.text.trim();
                      if (txt.isEmpty) return;
                      _replyCtrl.clear();
                      await _social.addPostReply(
                        groupId: widget.groupId,
                        postId: currentPost.id,
                        content: txt,
                      );
                    },
                    icon: const Icon(CupertinoIcons.arrow_up, size: 18),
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
