import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../screens/ai_core_settings_screen.dart';
import '../../services/account_service.dart';
import '../../services/cloud_state.dart';
import '../../services/system_notice_service.dart';
import '../../theme/app_tokens.dart';
import '../engines/task_engines.dart';
import '../models/task_models.dart';
import '../services/task_store.dart';
import '../widgets/task_ai_assistant_sheet.dart';
import '../widgets/task_editor_sheet.dart';

/// CloudeX Task: Dedicated Personal Productivity & Project Management Platform.
/// Consumes shared CloudeX AI Core for AI planning and task breakdown.
class CloudeXTaskScreen extends StatefulWidget {
  const CloudeXTaskScreen({super.key});

  @override
  State<CloudeXTaskScreen> createState() => _CloudeXTaskScreenState();
}

enum _TaskSection {
  overview,
  myTasks,
  projects,
  calendar,
  inbox,
  focus,
  goals,
  routines,
  automation,
  analytics,
  archive,
  settings,
}

enum _TaskViewMode { list, kanban, timeline, table, workload }

class _CloudeXTaskScreenState extends State<CloudeXTaskScreen> {
  final CloudeXTaskStore _store = CloudeXTaskStore.instance;
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _quickAddCtrl = TextEditingController();
  final TextEditingController _inboxCaptureCtrl = TextEditingController();

  _TaskSection _section = _TaskSection.overview;
  _TaskViewMode _viewMode = _TaskViewMode.list;
  String _searchQuery = '';
  TaskPriority? _priorityFilter;
  TaskPriority _quickAddPriority = TaskPriority.medium;

  // Focus / Pomodoro timer state
  Timer? _focusTimer;
  int _focusTargetMinutes = 25;
  int _focusRemainingSeconds = 25 * 60;
  bool _focusRunning = false;
  bool _focusIsBreak = false;
  String? _focusLinkedTaskId;
  DateTime? _focusStartedAt;

  String get _ownerId => AccountService().account.cloudexId;

  @override
  void initState() {
    super.initState();
    _store.ensureLoaded().then((_) {
      _store.runOverdueAutomationCheck();
    });
  }

  @override
  void dispose() {
    _focusTimer?.cancel();
    _searchCtrl.dispose();
    _quickAddCtrl.dispose();
    _inboxCaptureCtrl.dispose();
    super.dispose();
  }

  Color _priorityColor(TaskPriority p) => switch (p) {
        TaskPriority.urgent => const Color(0xFFEF4444),
        TaskPriority.high => const Color(0xFFF59E0B),
        TaskPriority.medium => const Color(0xFF3B82F6),
        TaskPriority.low => const Color(0xFF64748B),
      };

  Color _statusColor(TaskStatus s) => switch (s) {
        TaskStatus.todo => const Color(0xFF64748B),
        TaskStatus.inProgress => const Color(0xFF3B82F6),
        TaskStatus.review => const Color(0xFF8B5CF6),
        TaskStatus.done => const Color(0xFF10B981),
        TaskStatus.blocked => const Color(0xFFEF4444),
      };

  TaskStatus _nextStatus(TaskStatus current) => switch (current) {
        TaskStatus.todo => TaskStatus.inProgress,
        TaskStatus.inProgress => TaskStatus.review,
        TaskStatus.review => TaskStatus.done,
        TaskStatus.blocked => TaskStatus.inProgress,
        TaskStatus.done => TaskStatus.todo,
      };

  Future<void> _submitQuickTask() async {
    final title = _quickAddCtrl.text.trim();
    if (title.isEmpty) return;
    final now = DateTime.now();
    await _store.addTask(TaskItem(
      id: 'task_${now.microsecondsSinceEpoch}',
      title: title,
      priority: _quickAddPriority,
      ownerId: _ownerId,
      dueDate: DateTime(now.year, now.month, now.day, 23, 59),
      createdAt: now,
      updatedAt: now,
    ));
    _quickAddCtrl.clear();
    SystemNoticeService.instance.show(
      'Task added for today.',
      type: SystemNoticeType.success,
    );
  }

  void _startFocusForTask(TaskItem task) {
    _focusTimer?.cancel();
    setState(() {
      _focusLinkedTaskId = task.id;
      _focusIsBreak = false;
      _focusTargetMinutes = task.estimatedMinutes.clamp(15, 60);
      _focusRemainingSeconds = _focusTargetMinutes * 60;
      _focusRunning = false;
      _focusStartedAt = null;
      _section = _TaskSection.focus;
    });
  }

  void _toggleFocusTimer() {
    if (_focusRunning) {
      _focusTimer?.cancel();
      setState(() => _focusRunning = false);
      return;
    }
    _focusStartedAt ??= DateTime.now();
    setState(() => _focusRunning = true);
    _focusTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_focusRemainingSeconds <= 1) {
        t.cancel();
        final ended = DateTime.now();
        final started = _focusStartedAt ??
            ended.subtract(Duration(minutes: _focusTargetMinutes));
        _store.recordFocusSession(FocusSession(
          id: 'focus_${ended.microsecondsSinceEpoch}',
          taskId: _focusLinkedTaskId,
          label: _focusIsBreak ? 'Break' : 'Focus Session',
          durationMinutes: _focusTargetMinutes,
          isBreak: _focusIsBreak,
          startedAt: started,
          completedAt: ended,
        ));
        setState(() {
          _focusRunning = false;
          _focusStartedAt = null;
          _focusRemainingSeconds = _focusTargetMinutes * 60;
        });
        SystemNoticeService.instance.show(
          '${_focusIsBreak ? "Break" : "Focus session"} ($_focusTargetMinutes min) logged.',
          type: SystemNoticeType.success,
        );
      } else {
        setState(() => _focusRemainingSeconds--);
      }
    });
  }

  void _setFocusPreset(int minutes, {bool isBreak = false}) {
    _focusTimer?.cancel();
    setState(() {
      _focusRunning = false;
      _focusIsBreak = isBreak;
      _focusTargetMinutes = minutes;
      _focusRemainingSeconds = minutes * 60;
      _focusStartedAt = null;
    });
  }

  Future<void> _showCreateProjectDialog() async {
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New Project'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Project Name',
                hintText: 'e.g. Website Launch, FYP Semester 2',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: descCtrl,
              decoration: const InputDecoration(
                labelText: 'Description',
                hintText: 'What is the main outcome?',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              if (nameCtrl.text.trim().isEmpty) return;
              await _store.addProject(TaskProject(
                id: 'proj_${DateTime.now().microsecondsSinceEpoch}',
                name: nameCtrl.text.trim(),
                description: descCtrl.text.trim(),
                members: [
                  ProjectMember(
                    userId: _ownerId,
                    displayName: 'You',
                    role: ProjectRole.owner,
                  ),
                ],
                createdAt: DateTime.now(),
              ));
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
  }

  Future<void> _showCreateGoalDialog() async {
    final titleCtrl = TextEditingController();
    final msCtrl = TextEditingController();
    bool longTerm = false;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('New Goal'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: titleCtrl,
                decoration: const InputDecoration(
                  labelText: 'Goal Objective',
                  hintText: 'e.g. Finish Mobile App v2',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: msCtrl,
                decoration: const InputDecoration(
                  labelText: 'First Milestone (Optional)',
                  hintText: 'e.g. Complete UI prototype',
                ),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Long-Term Goal'),
                value: longTerm,
                onChanged: (v) => setDlg(() => longTerm = v ?? false),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                if (titleCtrl.text.trim().isEmpty) return;
                final now = DateTime.now();
                await _store.addGoal(TaskGoal(
                  id: 'goal_${now.microsecondsSinceEpoch}',
                  title: titleCtrl.text.trim(),
                  isLongTerm: longTerm,
                  milestones: msCtrl.text.trim().isEmpty
                      ? const []
                      : [
                          TaskMilestone(
                            id: 'ms_${now.microsecondsSinceEpoch}',
                            title: msCtrl.text.trim(),
                          ),
                        ],
                  createdAt: now,
                ));
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  List<TaskItem> _filteredTasks() {
    return _store.activeTasks.where((t) {
      if (_priorityFilter != null && t.priority != _priorityFilter) {
        return false;
      }
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final hay =
            '${t.title} ${t.description} ${t.category} ${t.tags.join(" ")}'
                .toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();
  }

  String _sectionLabel(_TaskSection s) => switch (s) {
        _TaskSection.overview => 'Overview',
        _TaskSection.myTasks => 'My Tasks',
        _TaskSection.projects => 'Projects',
        _TaskSection.calendar => 'Calendar',
        _TaskSection.inbox => 'Inbox',
        _TaskSection.focus => 'Focus',
        _TaskSection.goals => 'Goals',
        _TaskSection.routines => 'Routines',
        _TaskSection.automation => 'Automation',
        _TaskSection.analytics => 'Analytics',
        _TaskSection.archive => 'Archive',
        _TaskSection.settings => 'Settings',
      };

  IconData _sectionIcon(_TaskSection s) => switch (s) {
        _TaskSection.overview => CupertinoIcons.square_grid_2x2_fill,
        _TaskSection.myTasks => CupertinoIcons.checkmark_alt_circle_fill,
        _TaskSection.projects => CupertinoIcons.folder_fill,
        _TaskSection.calendar => CupertinoIcons.calendar,
        _TaskSection.inbox => CupertinoIcons.tray_fill,
        _TaskSection.focus => CupertinoIcons.timer_fill,
        _TaskSection.goals => CupertinoIcons.flag_fill,
        _TaskSection.routines => CupertinoIcons.repeat,
        _TaskSection.automation => CupertinoIcons.bolt_fill,
        _TaskSection.analytics => CupertinoIcons.chart_bar_fill,
        _TaskSection.archive => CupertinoIcons.archivebox_fill,
        _TaskSection.settings => CupertinoIcons.slider_horizontal_3,
      };

  int? _sectionBadge(_TaskSection s) => switch (s) {
        _TaskSection.myTasks =>
          _store.activeTasks.where((t) => !t.isCompleted).length,
        _TaskSection.inbox => _store.inboxTasks.length,
        _TaskSection.projects => _store.projects.length,
        _ => null,
      };

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final accent = palette.primaryAccent;

    return AnimatedBuilder(
      animation: _store,
      builder: (context, _) {
        return Scaffold(
          backgroundColor: palette.background,
          appBar: AppBar(
            backgroundColor: palette.background,
            elevation: 0,
            scrolledUnderElevation: 0,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'CloudeX Task',
                  style: TextStyle(
                    color: palette.primaryText,
                    fontWeight: FontWeight.w800,
                    fontSize: 19,
                    letterSpacing: -0.4,
                  ),
                ),
                Text(
                  _sectionLabel(_section),
                  style: TextStyle(
                    color: palette.mutedText,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
            actions: [
              if (_store.canUndo)
                IconButton(
                  tooltip: 'Undo',
                  icon: Icon(CupertinoIcons.arrow_uturn_left,
                      color: palette.primaryText, size: 19),
                  onPressed: () async {
                    await _store.undoLastChange();
                    SystemNoticeService.instance.show(
                      'Undid last change.',
                      type: SystemNoticeType.info,
                    );
                  },
                ),
              InkWell(
                borderRadius: BorderRadius.circular(11),
                onTap: () =>
                    TaskAiAssistantSheet.show(context, ownerId: _ownerId),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: accent.withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(CupertinoIcons.sparkles, color: accent, size: 15),
                      const SizedBox(width: 5),
                      Text(
                        'AI Plan',
                        style: TextStyle(
                          color: accent,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                tooltip: 'New Task',
                icon: Icon(CupertinoIcons.add_circled_solid,
                    color: palette.primaryText, size: 24),
                onPressed: () => TaskEditorSheet.show(
                  context,
                  ownerId: _ownerId,
                  defaultInbox: _section == _TaskSection.inbox,
                ),
              ),
              const SizedBox(width: 4),
            ],
          ),
          body: Column(
            children: [
              // Refined Icon + Badge Workspace Navigation Rail
              SizedBox(
                height: 46,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: _TaskSection.values.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, idx) {
                    final sec = _TaskSection.values[idx];
                    final selected = _section == sec;
                    final badge = _sectionBadge(sec);
                    return GestureDetector(
                      onTap: () => setState(() => _section = sec),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: selected
                              ? accent
                              : palette.primarySurface,
                          borderRadius: BorderRadius.circular(13),
                          border: Border.all(
                            color: selected ? accent : palette.border,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _sectionIcon(sec),
                              size: 14,
                              color: selected
                                  ? Colors.white
                                  : palette.secondaryText,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              _sectionLabel(sec),
                              style: TextStyle(
                                color: selected
                                    ? Colors.white
                                    : palette.primaryText,
                                fontWeight: selected
                                    ? FontWeight.w700
                                    : FontWeight.w600,
                                fontSize: 12.5,
                              ),
                            ),
                            if (badge != null && badge > 0) ...[
                              const SizedBox(width: 5),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 5, vertical: 1),
                                decoration: BoxDecoration(
                                  color: selected
                                      ? Colors.white.withValues(alpha: 0.25)
                                      : palette.secondarySurface,
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: Text(
                                  '$badge',
                                  style: TextStyle(
                                    color: selected
                                        ? Colors.white
                                        : palette.secondaryText,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 10),
              Expanded(child: _buildActiveSection(palette, accent)),
            ],
          ),
        );
      },
    );
  }

  Widget _buildActiveSection(AppPalette palette, Color accent) {
    return switch (_section) {
      _TaskSection.overview => _buildOverview(palette, accent),
      _TaskSection.myTasks => _buildMyTasks(palette, accent),
      _TaskSection.projects => _buildProjects(palette, accent),
      _TaskSection.calendar => _buildCalendarSection(palette, accent),
      _TaskSection.inbox => _buildInbox(palette, accent),
      _TaskSection.focus => _buildFocus(palette, accent),
      _TaskSection.goals => _buildGoals(palette, accent),
      _TaskSection.routines => _buildRoutines(palette, accent),
      _TaskSection.automation => _buildAutomation(palette, accent),
      _TaskSection.analytics => _buildAnalytics(palette, accent),
      _TaskSection.archive => _buildArchive(palette, accent),
      _TaskSection.settings => _buildSettings(palette, accent),
    };
  }

  // ---------------------------------------------------------------------------
  // 1. OVERVIEW (Command Dashboard)
  // ---------------------------------------------------------------------------
  Widget _buildOverview(AppPalette palette, Color accent) {
    final stats = _store.analytics;
    final total = stats.pendingCount + stats.completedCount;
    final progress = total > 0 ? stats.completedCount / total : 0.0;
    final conflicts =
        TaskScheduleEngine.detectTimeBlockConflicts(_store.activeTasks);
    final upcoming =
        _store.activeTasks.where((t) => !t.isCompleted).take(6).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 32),
      children: [
        // Hero Progress Card with Circular Ring
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: palette.primarySurface,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: palette.border),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 84,
                height: 84,
                child: CustomPaint(
                  painter: _RingProgressPainter(
                    progress: progress,
                    trackColor: palette.border,
                    progressColor: accent,
                    strokeWidth: 8,
                  ),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${(progress * 100).round()}%',
                          style: TextStyle(
                            color: palette.primaryText,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          'Done',
                          style: TextStyle(
                            color: palette.mutedText,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      total == 0
                          ? 'Ready to plan your day'
                          : '${stats.pendingCount} pending · ${stats.completedCount} completed',
                      style: TextStyle(
                        color: palette.primaryText,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        _miniStatBadge(
                          palette,
                          label: 'Overdue ${stats.overdueCount}',
                          color: stats.overdueCount > 0
                              ? AppSemanticColors.error
                              : palette.mutedText,
                        ),
                        _miniStatBadge(
                          palette,
                          label: 'Focus ${stats.totalFocusMinutes}m',
                          color: accent,
                        ),
                        _miniStatBadge(
                          palette,
                          label: 'Projects ${_store.projects.length}',
                          color: const Color(0xFF10B981),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Inline Quick Capture Bar
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: palette.primarySurface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: palette.border),
          ),
          child: Row(
            children: [
              GestureDetector(
                onTap: () {
                  final vals = TaskPriority.values;
                  setState(() {
                    _quickAddPriority = vals[
                        (vals.indexOf(_quickAddPriority) + 1) % vals.length];
                  });
                },
                child: Tooltip(
                  message: 'Tap to change priority',
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: _priorityColor(_quickAddPriority)
                          .withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      CupertinoIcons.flag_fill,
                      size: 14,
                      color: _priorityColor(_quickAddPriority),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _quickAddCtrl,
                  style: TextStyle(color: palette.primaryText, fontSize: 14),
                  decoration: InputDecoration(
                    hintText: 'Quick add a task for today...',
                    hintStyle:
                        TextStyle(color: palette.mutedText, fontSize: 13.5),
                    border: InputBorder.none,
                    isDense: true,
                  ),
                  onSubmitted: (_) => _submitQuickTask(),
                ),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(11),
                  ),
                ),
                onPressed: _submitQuickTask,
                child: const Text('Add',
                    style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Quick Workspace Launchers (Makes all capabilities immediately clear)
        Row(
          children: [
            _quickToolTile(
              palette,
              icon: CupertinoIcons.sparkles,
              color: accent,
              title: 'AI Planner',
              subtitle: 'Break down goals',
              onTap: () =>
                  TaskAiAssistantSheet.show(context, ownerId: _ownerId),
            ),
            const SizedBox(width: 8),
            _quickToolTile(
              palette,
              icon: CupertinoIcons.timer_fill,
              color: const Color(0xFF10B981),
              title: 'Focus Mode',
              subtitle: '25m Pomodoro',
              onTap: () => setState(() => _section = _TaskSection.focus),
            ),
            const SizedBox(width: 8),
            _quickToolTile(
              palette,
              icon: CupertinoIcons.rectangle_split_3x1_fill,
              color: const Color(0xFF8B5CF6),
              title: 'Kanban',
              subtitle: 'Board view',
              onTap: () => setState(() {
                _section = _TaskSection.myTasks;
                _viewMode = _TaskViewMode.kanban;
              }),
            ),
          ],
        ),
        const SizedBox(height: 14),

        if (conflicts.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppSemanticColors.warning.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                  color: AppSemanticColors.warning.withValues(alpha: 0.35)),
            ),
            child: Row(
              children: [
                const Icon(CupertinoIcons.exclamationmark_triangle_fill,
                    color: AppSemanticColors.warning, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Schedule Conflict: ${conflicts.length} overlapping time block(s) detected.',
                    style: const TextStyle(
                      color: AppSemanticColors.warning,
                      fontWeight: FontWeight.w600,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              ],
            ),
          ),

        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Up Next',
              style: TextStyle(
                color: palette.primaryText,
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
            TextButton(
              onPressed: () => setState(() => _section = _TaskSection.myTasks),
              child: const Text('See All'),
            ),
          ],
        ),
        const SizedBox(height: 4),
        if (upcoming.isEmpty)
          _emptyBox(
            palette,
            title: 'Your workspace is clear',
            subtitle:
                'Type a task above, tap + for full details (deadlines, subtasks, recurrence), or let AI Plan break a project into tasks.',
            actionLabel: 'Open AI Planner',
            onAction: () =>
                TaskAiAssistantSheet.show(context, ownerId: _ownerId),
          )
        else
          for (final t in upcoming) _taskCard(palette, accent, t),
      ],
    );
  }

  Widget _miniStatBadge(
    AppPalette palette, {
    required String label,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _quickToolTile(
    AppPalette palette, {
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: palette.primarySurface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: palette.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: color, size: 17),
              ),
              const SizedBox(height: 8),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: palette.primaryText,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: palette.mutedText, fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 2. MY TASKS (Multi-View Engine: List, Kanban, Timeline, Table, Workload)
  // ---------------------------------------------------------------------------
  Widget _buildMyTasks(AppPalette palette, Color accent) {
    final tasks = _filteredTasks();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: CupertinoSearchTextField(
            controller: _searchCtrl,
            placeholder: 'Search tasks, tags, categories...',
            onChanged: (v) => setState(() => _searchQuery = v.trim()),
          ),
        ),
        // View Switcher + Priority Filter
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: SizedBox(
            width: double.infinity,
            child: CupertinoSlidingSegmentedControl<_TaskViewMode>(
              groupValue: _viewMode,
              children: const {
                _TaskViewMode.list: Text('List', style: TextStyle(fontSize: 12)),
                _TaskViewMode.kanban:
                    Text('Board', style: TextStyle(fontSize: 12)),
                _TaskViewMode.timeline:
                    Text('Timeline', style: TextStyle(fontSize: 12)),
                _TaskViewMode.table:
                    Text('Table', style: TextStyle(fontSize: 12)),
                _TaskViewMode.workload:
                    Text('Load', style: TextStyle(fontSize: 12)),
              },
              onValueChanged: (v) {
                if (v != null) setState(() => _viewMode = v);
              },
            ),
          ),
        ),
        SizedBox(
          height: 32,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              _filterPill(palette, accent, 'All Priorities',
                  _priorityFilter == null, () {
                setState(() => _priorityFilter = null);
              }),
              for (final p in TaskPriority.values)
                _filterPill(
                  palette,
                  _priorityColor(p),
                  p.name[0].toUpperCase() + p.name.substring(1),
                  _priorityFilter == p,
                  () => setState(() => _priorityFilter = p),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: tasks.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: _emptyBox(
                      palette,
                      title: 'No matching tasks',
                      subtitle:
                          'Create a new task or clear your search/priority filter.',
                      actionLabel: '+ New Task',
                      onAction: () =>
                          TaskEditorSheet.show(context, ownerId: _ownerId),
                    ),
                  ),
                )
              : switch (_viewMode) {
                  _TaskViewMode.list => ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 2, 16, 32),
                      itemCount: tasks.length,
                      itemBuilder: (_, i) =>
                          _taskCard(palette, accent, tasks[i]),
                    ),
                  _TaskViewMode.kanban => _buildKanbanBoard(palette, accent, tasks),
                  _TaskViewMode.table => SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(16),
                        child: DataTable(
                          columns: const [
                            DataColumn(label: Text('Task')),
                            DataColumn(label: Text('Status')),
                            DataColumn(label: Text('Priority')),
                            DataColumn(label: Text('Due')),
                            DataColumn(label: Text('Est/Act')),
                          ],
                          rows: [
                            for (final t in tasks)
                              DataRow(cells: [
                                DataCell(
                                  Text(t.title,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w600)),
                                  onTap: () => TaskEditorSheet.show(context,
                                      existing: t, ownerId: _ownerId),
                                ),
                                DataCell(Text(t.status.name)),
                                DataCell(Text(t.priority.name)),
                                DataCell(Text(t.dueDate
                                        ?.toIso8601String()
                                        .split('T')
                                        .first ??
                                    '-')),
                                DataCell(Text(
                                    '${t.estimatedMinutes}m / ${t.actualMinutes}m')),
                              ]),
                          ],
                        ),
                      ),
                    ),
                  _TaskViewMode.workload =>
                    _buildWorkloadView(palette, accent, tasks),
                  _TaskViewMode.timeline =>
                    _buildTimelineView(palette, accent, tasks),
                },
        ),
      ],
    );
  }

  Widget _filterPill(
    AppPalette palette,
    Color color,
    String label,
    bool active,
    VoidCallback onTap,
  ) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
          decoration: BoxDecoration(
            color: active ? color.withValues(alpha: 0.16) : palette.primarySurface,
            borderRadius: BorderRadius.circular(99),
            border: Border.all(
              color: active ? color : palette.border,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: active ? color : palette.secondaryText,
              fontSize: 11.5,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildKanbanBoard(
    AppPalette palette,
    Color accent,
    List<TaskItem> tasks,
  ) {
    return ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      children: [
        for (final st in TaskStatus.values) ...[
          Builder(builder: (_) {
            final colTasks = tasks.where((t) => t.status == st).toList();
            final stColor = _statusColor(st);
            return Container(
              width: 278,
              margin: const EdgeInsets.only(right: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: palette.primarySurface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: palette.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 9,
                        height: 9,
                        decoration: BoxDecoration(
                          color: stColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          st.name.toUpperCase(),
                          style: TextStyle(
                            color: palette.primaryText,
                            fontWeight: FontWeight.w800,
                            fontSize: 12.5,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: stColor.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          '${colTasks.length}',
                          style: TextStyle(
                            color: stColor,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: colTasks.isEmpty
                        ? Center(
                            child: Text(
                              'No tasks in ${st.name}',
                              style: TextStyle(
                                color: palette.mutedText,
                                fontSize: 12,
                              ),
                            ),
                          )
                        : ListView(
                            children: [
                              for (final t in colTasks)
                                _taskCard(
                                  palette,
                                  accent,
                                  t,
                                  showQuickAdvance: true,
                                ),
                            ],
                          ),
                  ),
                ],
              ),
            );
          }),
        ],
      ],
    );
  }

  Widget _buildWorkloadView(
      AppPalette palette, Color accent, List<TaskItem> tasks) {
    final byCat = <String, int>{};
    for (final t in tasks) {
      byCat[t.category] = (byCat[t.category] ?? 0) + t.estimatedMinutes;
    }
    final maxMin = byCat.values.isEmpty
        ? 1
        : byCat.values.reduce((a, b) => a > b ? a : b).clamp(1, 100000);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (final e in byCat.entries)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: palette.primarySurface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: palette.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(e.key,
                        style: TextStyle(
                            color: palette.primaryText,
                            fontWeight: FontWeight.w700)),
                    Text('${e.value} min planned',
                        style: TextStyle(
                            color: accent,
                            fontWeight: FontWeight.w700,
                            fontSize: 12.5)),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: (e.value / maxMin).clamp(0.05, 1.0),
                    minHeight: 7,
                    backgroundColor: palette.border,
                    color: accent,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildTimelineView(
    AppPalette palette,
    Color accent,
    List<TaskItem> tasks,
  ) {
    final sorted = List<TaskItem>.from(tasks)
      ..sort((a, b) => (a.dueDate ?? DateTime(2099))
          .compareTo(b.dueDate ?? DateTime(2099)));
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
      itemCount: sorted.length,
      itemBuilder: (_, i) {
        final t = sorted[i];
        final dateStr =
            t.dueDate?.toIso8601String().split('T').first ?? 'No Date';
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 82,
                child: Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    dateStr,
                    style: TextStyle(
                      color: t.isOverdue
                          ? AppSemanticColors.error
                          : palette.mutedText,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              Expanded(child: _taskCard(palette, accent, t)),
            ],
          ),
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // 3. PROJECTS
  // ---------------------------------------------------------------------------
  Widget _buildProjects(AppPalette palette, Color accent) {
    final projects = _store.projects;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      children: [
        _sectionHeader(
          palette,
          title: 'Project Workspaces',
          subtitle: 'Group related tasks, milestones, and team members.',
          actionLabel: 'New Project',
          onAction: _showCreateProjectDialog,
        ),
        const SizedBox(height: 12),
        if (projects.isEmpty)
          _emptyBox(
            palette,
            title: 'No projects yet',
            subtitle:
                'Create a project to organize multi-step work and track overall progress automatically.',
            actionLabel: 'Create First Project',
            onAction: _showCreateProjectDialog,
          )
        else
          for (final p in projects)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: palette.primarySurface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: palette.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: Icon(CupertinoIcons.folder_fill,
                            color: accent, size: 18),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              p.name,
                              style: TextStyle(
                                color: palette.primaryText,
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              '${p.members.length} member · ${_store.activeTasks.where((t) => t.projectId == p.id).length} tasks',
                              style: TextStyle(
                                  color: palette.mutedText, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        '${p.progressPercent}%',
                        style: TextStyle(
                          color: accent,
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                    ],
                  ),
                  if (p.description.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(p.description,
                        style: TextStyle(
                            color: palette.secondaryText, fontSize: 13)),
                  ],
                  const SizedBox(height: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: p.progressPercent / 100.0,
                      minHeight: 6,
                      backgroundColor: palette.border,
                      color: accent,
                    ),
                  ),
                ],
              ),
            ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 4. CALENDAR
  // ---------------------------------------------------------------------------
  Widget _buildCalendarSection(AppPalette palette, Color accent) {
    final overdue = _store.activeTasks.where((t) => t.isOverdue).toList();
    final upcoming = _store.activeTasks
        .where((t) => !t.isCompleted && !t.isOverdue && t.dueDate != null)
        .toList()
      ..sort((a, b) => a.dueDate!.compareTo(b.dueDate!));

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      children: [
        Text('OVERDUE (${overdue.length})',
            style: const TextStyle(
                color: AppSemanticColors.error,
                fontWeight: FontWeight.w800,
                fontSize: 12,
                letterSpacing: 0.6)),
        const SizedBox(height: 8),
        if (overdue.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Text('No overdue tasks. Everything is on track.',
                style: TextStyle(color: palette.mutedText, fontSize: 13)),
          )
        else
          for (final t in overdue) _taskCard(palette, accent, t),
        const SizedBox(height: 14),
        Text('UPCOMING DEADLINES (${upcoming.length})',
            style: TextStyle(
                color: palette.primaryText,
                fontWeight: FontWeight.w800,
                fontSize: 12,
                letterSpacing: 0.6)),
        const SizedBox(height: 8),
        if (upcoming.isEmpty)
          _emptyBox(
            palette,
            title: 'No scheduled deadlines',
            subtitle: 'Add due dates to tasks to see your schedule here.',
          )
        else
          for (final t in upcoming) _taskCard(palette, accent, t),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 5. INBOX
  // ---------------------------------------------------------------------------
  Widget _buildInbox(AppPalette palette, Color accent) {
    final inbox = _store.inboxTasks;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      children: [
        _sectionHeader(
          palette,
          title: 'Quick Capture Inbox',
          subtitle:
              'Dump ideas, notes, or tasks from Chat/eLearning here, then organize them when ready.',
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: palette.primarySurface,
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: palette.border),
          ),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _inboxCaptureCtrl,
                  decoration: const InputDecoration(
                    hintText: 'Capture an idea or quick task...',
                    border: InputBorder.none,
                  ),
                ),
              ),
              FilledButton(
                onPressed: () async {
                  final text = _inboxCaptureCtrl.text.trim();
                  if (text.isEmpty) return;
                  final now = DateTime.now();
                  await _store.addTask(TaskItem(
                    id: 'inbox_${now.microsecondsSinceEpoch}',
                    title: text,
                    ownerId: _ownerId,
                    isInbox: true,
                    createdAt: now,
                    updatedAt: now,
                  ));
                  _inboxCaptureCtrl.clear();
                },
                child: const Text('Capture'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (inbox.isEmpty)
          _emptyBox(
            palette,
            title: 'Inbox zero',
            subtitle: 'Everything captured has been triaged into your tasks.',
          )
        else
          for (final t in inbox)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: palette.primarySurface,
                borderRadius: BorderRadius.circular(15),
                border: Border.all(color: palette.border),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(t.title,
                            style: TextStyle(
                                color: palette.primaryText,
                                fontWeight: FontWeight.w600)),
                        if (t.sourceProduct != null)
                          Text('From ${t.sourceProduct}',
                              style: TextStyle(
                                  color: palette.mutedText, fontSize: 11.5)),
                      ],
                    ),
                  ),
                  FilledButton.tonal(
                    onPressed: () => _store.organizeInboxTask(t.id),
                    child: const Text('Move to Tasks'),
                  ),
                ],
              ),
            ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 6. FOCUS (Tactile Circular Pomodoro Studio)
  // ---------------------------------------------------------------------------
  Widget _buildFocus(AppPalette palette, Color accent) {
    final mins = (_focusRemainingSeconds ~/ 60).toString().padLeft(2, '0');
    final secs = (_focusRemainingSeconds % 60).toString().padLeft(2, '0');
    final totalSecs = (_focusTargetMinutes * 60).clamp(1, 7200);
    final progress = 1.0 - (_focusRemainingSeconds / totalSecs).clamp(0.0, 1.0);
    final ringColor = _focusIsBreak ? const Color(0xFF10B981) : accent;
    final active = _store.activeTasks.where((t) => !t.isCompleted).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      children: [
        Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: palette.primarySurface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: palette.border),
          ),
          child: Column(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(
                  color: ringColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  _focusIsBreak ? 'SHORT BREAK' : 'DEEP FOCUS SESSION',
                  style: TextStyle(
                    color: ringColor,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.9,
                  ),
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: 210,
                height: 210,
                child: CustomPaint(
                  painter: _RingProgressPainter(
                    progress: progress,
                    trackColor: palette.border,
                    progressColor: ringColor,
                    strokeWidth: 11,
                  ),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '$mins:$secs',
                          style: TextStyle(
                            color: palette.primaryText,
                            fontSize: 44,
                            fontWeight: FontWeight.w800,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        Text(
                          _focusRunning ? 'In progress' : 'Ready',
                          style: TextStyle(
                            color: palette.mutedText,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Wrap(
                spacing: 8,
                children: [
                  _filterPill(palette, accent, '25m Focus',
                      !_focusIsBreak && _focusTargetMinutes == 25, () {
                    _setFocusPreset(25);
                  }),
                  _filterPill(palette, accent, '50m Deep',
                      !_focusIsBreak && _focusTargetMinutes == 50, () {
                    _setFocusPreset(50);
                  }),
                  _filterPill(palette, const Color(0xFF10B981), '5m Break',
                      _focusIsBreak, () {
                    _setFocusPreset(5, isBreak: true);
                  }),
                ],
              ),
              const SizedBox(height: 16),
              if (active.isNotEmpty)
                DropdownButtonFormField<String?>(
                  initialValue: active.any((t) => t.id == _focusLinkedTaskId)
                      ? _focusLinkedTaskId
                      : null,
                  decoration: const InputDecoration(
                    labelText: 'Link Session to Task (logs actual time)',
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('General Focus'),
                    ),
                    for (final t in active)
                      DropdownMenuItem<String?>(
                        value: t.id,
                        child: Text(t.title, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) => setState(() => _focusLinkedTaskId = v),
                ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: ringColor,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: _toggleFocusTimer,
                      icon: Icon(_focusRunning
                          ? CupertinoIcons.pause_fill
                          : CupertinoIcons.play_fill),
                      label: Text(
                        _focusRunning ? 'Pause Timer' : 'Start Focus',
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 15),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  IconButton.outlined(
                    tooltip: 'Reset',
                    onPressed: () => _setFocusPreset(
                      _focusTargetMinutes,
                      isBreak: _focusIsBreak,
                    ),
                    icon: const Icon(CupertinoIcons.refresh),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Text(
          'Recent Sessions (${_store.focusSessions.length})',
          style: TextStyle(
              color: palette.primaryText,
              fontWeight: FontWeight.w800,
              fontSize: 15),
        ),
        const SizedBox(height: 8),
        if (_store.focusSessions.isEmpty)
          Text(
            'Completed focus sessions will appear here and automatically add minutes to linked tasks.',
            style: TextStyle(color: palette.mutedText, fontSize: 12.5),
          )
        else
          for (final s in _store.focusSessions.take(8))
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: BoxDecoration(
                color: palette.primarySurface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: palette.border),
              ),
              child: Row(
                children: [
                  Icon(
                    s.isBreak
                        ? Icons.coffee_rounded
                        : CupertinoIcons.flame_fill,
                    size: 18,
                    color: s.isBreak ? const Color(0xFF10B981) : accent,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(s.label,
                        style: TextStyle(
                            color: palette.primaryText,
                            fontWeight: FontWeight.w600)),
                  ),
                  Text(
                    '${s.durationMinutes} min',
                    style: TextStyle(
                        color: accent,
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5),
                  ),
                ],
              ),
            ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 7. GOALS
  // ---------------------------------------------------------------------------
  Widget _buildGoals(AppPalette palette, Color accent) {
    final goals = _store.goals;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      children: [
        _sectionHeader(
          palette,
          title: 'Goals & Milestones',
          subtitle: 'Track bigger personal or project objectives step by step.',
          actionLabel: 'New Goal',
          onAction: _showCreateGoalDialog,
        ),
        const SizedBox(height: 12),
        if (goals.isEmpty)
          _emptyBox(
            palette,
            title: 'No goals defined yet',
            subtitle:
                'Set a clear target with milestones to measure long-term progress.',
            actionLabel: 'Create First Goal',
            onAction: _showCreateGoalDialog,
          )
        else
          for (final g in goals)
            Builder(builder: (_) {
              final doneMs = g.milestones.where((m) => m.completed).length;
              final ratio = g.milestones.isEmpty
                  ? 0.0
                  : doneMs / g.milestones.length;
              return Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(15),
                decoration: BoxDecoration(
                  color: palette.primarySurface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: palette.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            g.title,
                            style: TextStyle(
                              color: palette.primaryText,
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        _miniStatBadge(
                          palette,
                          label: g.isLongTerm ? 'Long-Term' : 'Short-Term',
                          color: accent,
                        ),
                      ],
                    ),
                    if (g.milestones.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: LinearProgressIndicator(
                          value: ratio,
                          minHeight: 5,
                          backgroundColor: palette.border,
                          color: const Color(0xFF10B981),
                        ),
                      ),
                    ],
                    for (final ms in g.milestones)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        value: ms.completed,
                        title: Text(ms.title,
                            style: TextStyle(
                              color: palette.primaryText,
                              decoration: ms.completed
                                  ? TextDecoration.lineThrough
                                  : null,
                            )),
                        onChanged: (_) =>
                            _store.toggleGoalMilestone(g.id, ms.id),
                      ),
                  ],
                ),
              );
            }),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 8. ROUTINES, 9. AUTOMATION, 10. ANALYTICS, 11. ARCHIVE, 12. SETTINGS
  // ---------------------------------------------------------------------------
  Widget _buildRoutines(AppPalette palette, Color accent) {
    final recs = _store.recurringTasks;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      children: [
        _sectionHeader(
          palette,
          title: 'Recurring Routines',
          subtitle: 'Tasks that automatically regenerate when completed.',
        ),
        const SizedBox(height: 12),
        if (recs.isEmpty)
          _emptyBox(
            palette,
            title: 'No routines yet',
            subtitle:
                'Create any task and set Repeat to Daily, Weekly, or Monthly to build a routine.',
            actionLabel: '+ New Routine Task',
            onAction: () => TaskEditorSheet.show(context, ownerId: _ownerId),
          )
        else
          for (final t in recs) _taskCard(palette, accent, t),
      ],
    );
  }

  Widget _buildAutomation(AppPalette palette, Color accent) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      children: [
        _sectionHeader(
          palette,
          title: 'Smart Automation Rules',
          subtitle:
              'Automatically update project progress, generate recurring occurrences, and flag overdue items.',
        ),
        const SizedBox(height: 10),
        for (final rule in _store.automationRules)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: palette.primarySurface,
              borderRadius: BorderRadius.circular(15),
              border: Border.all(color: palette.border),
            ),
            child: SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: Text(rule.name,
                  style: TextStyle(
                      color: palette.primaryText,
                      fontWeight: FontWeight.w700,
                      fontSize: 14)),
              subtitle: Text('${rule.triggerType} -> ${rule.actionType}',
                  style: TextStyle(color: palette.mutedText, fontSize: 12)),
              value: rule.enabled,
              onChanged: (v) => _store.toggleAutomationRule(rule.id, v),
            ),
          ),
        const SizedBox(height: 12),
        Text(
          'Execution Log (${_store.automationLogs.length})',
          style: TextStyle(
              color: palette.primaryText,
              fontWeight: FontWeight.w800,
              fontSize: 14.5),
        ),
        const SizedBox(height: 8),
        if (_store.automationLogs.isEmpty)
          Text('No rule executions yet.',
              style: TextStyle(color: palette.mutedText, fontSize: 12.5))
        else
          for (final log in _store.automationLogs.take(15))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(
                '${log.ruleName}: ${log.outcome}',
                style: TextStyle(color: palette.secondaryText, fontSize: 12.5),
              ),
            ),
      ],
    );
  }

  Widget _buildAnalytics(AppPalette palette, Color accent) {
    final a = _store.analytics;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: palette.primarySurface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: palette.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Real Productivity Report',
                style: TextStyle(
                    color: palette.primaryText,
                    fontSize: 16,
                    fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              _kv(palette, 'Completed Tasks', '${a.completedCount}'),
              _kv(palette, 'Pending Tasks', '${a.pendingCount}'),
              _kv(palette, 'Overdue Tasks', '${a.overdueCount}'),
              _kv(palette, 'Completion Rate',
                  '${a.completionRatePercent.toStringAsFixed(1)}%'),
              _kv(palette, 'Estimated vs Actual Duration',
                  '${a.totalEstimatedMinutes}m vs ${a.totalActualMinutes}m'),
              _kv(palette, 'Focus Sessions Logged',
                  '${a.focusSessionCount} (${a.totalFocusMinutes}m)'),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildArchive(AppPalette palette, Color accent) {
    final archived = _store.archivedTasks;
    final deleted = _store.deletedTasks;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      children: [
        Text('ARCHIVED TASKS (${archived.length})',
            style: TextStyle(
                color: palette.primaryText,
                fontWeight: FontWeight.w800,
                fontSize: 12,
                letterSpacing: 0.6)),
        const SizedBox(height: 8),
        if (archived.isEmpty)
          Text('No archived tasks.',
              style: TextStyle(color: palette.mutedText, fontSize: 13))
        else
          for (final t in archived)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(t.title),
              trailing: TextButton(
                onPressed: () => _store.restoreTask(t.id),
                child: const Text('Restore'),
              ),
            ),
        const Divider(height: 28),
        Text('TRASH / RECOVERABLE (${deleted.length})',
            style: const TextStyle(
                color: AppSemanticColors.error,
                fontWeight: FontWeight.w800,
                fontSize: 12,
                letterSpacing: 0.6)),
        const SizedBox(height: 8),
        if (deleted.isEmpty)
          Text('Trash is empty.',
              style: TextStyle(color: palette.mutedText, fontSize: 13))
        else
          for (final t in deleted)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(t.title),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextButton(
                    onPressed: () => _store.restoreTask(t.id),
                    child: const Text('Recover'),
                  ),
                  TextButton(
                    onPressed: () => _store.permanentlyDeleteTask(t.id),
                    child: const Text('Delete',
                        style: TextStyle(color: AppSemanticColors.error)),
                  ),
                ],
              ),
            ),
      ],
    );
  }

  Widget _buildSettings(AppPalette palette, Color accent) {
    final state = Provider.of<CloudState>(context, listen: false);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      children: [
        Container(
          decoration: BoxDecoration(
            color: palette.primarySurface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: palette.border),
          ),
          child: Column(
            children: [
              ListTile(
                leading: Icon(CupertinoIcons.sparkles, color: accent),
                title: const Text('CloudeX AI Core Settings',
                    style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text(
                    'Shared AI keys, live token quotas, routing, and AI Vision'),
                trailing: const Icon(CupertinoIcons.chevron_right, size: 16),
                onTap: () => Navigator.of(context).push(
                  CupertinoPageRoute(
                      builder: (_) => const AiCoreSettingsScreen()),
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: Icon(CupertinoIcons.cloud_upload, color: accent),
                title: const Text('Sync Tasks to CloudeX Cloud',
                    style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(_store.lastSyncedAt == null
                    ? 'Saves to ${CloudeXTaskStore.cloudSyncPath}'
                    : 'Last synced: ${_store.lastSyncedAt!.toLocal().toString().substring(0, 16)}'),
                onTap: () async {
                  final ok = await _store.syncToCloud(
                    repoId: state.repoId,
                    hfToken: state.hfToken,
                  );
                  SystemNoticeService.instance.show(
                    ok
                        ? 'Tasks synced to Cloud.'
                        : 'Connect CloudeX Cloud first.',
                    type: ok
                        ? SystemNoticeType.success
                        : SystemNoticeType.warning,
                  );
                },
              ),
              const Divider(height: 1),
              ListTile(
                leading: Icon(CupertinoIcons.cloud_download, color: accent),
                title: const Text('Restore Tasks from CloudeX Cloud',
                    style: TextStyle(fontWeight: FontWeight.w700)),
                onTap: () async {
                  final ok = await _store.restoreFromCloud(
                    repoId: state.repoId,
                    hfToken: state.hfToken,
                  );
                  SystemNoticeService.instance.show(
                    ok
                        ? 'Task workspace restored.'
                        : 'No cloud task backup found.',
                    type: ok
                        ? SystemNoticeType.success
                        : SystemNoticeType.warning,
                  );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // SHARED TACTILE TASK CARD
  // ---------------------------------------------------------------------------
  Widget _taskCard(
    AppPalette palette,
    Color accent,
    TaskItem t, {
    bool showQuickAdvance = false,
  }) {
    final pColor = _priorityColor(t.priority);
    final blockers = TaskDependencyEngine.blockingTasksFor(t, _store.allTasks);
    final doneSub = t.subtasks.where((s) => s.completed).length;

    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      decoration: BoxDecoration(
        color: palette.primarySurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: t.isOverdue
              ? AppSemanticColors.error.withValues(alpha: 0.45)
              : palette.border,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () =>
            TaskEditorSheet.show(context, existing: t, ownerId: _ownerId),
        child: IntrinsicHeight(
          child: Row(
            children: [
              // Left priority indicator bar
              Container(
                width: 4.5,
                decoration: BoxDecoration(
                  color: t.isCompleted ? const Color(0xFF10B981) : pColor,
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(16),
                    bottomLeft: Radius.circular(16),
                  ),
                ),
              ),
              // Custom circular completion toggle
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
                child: GestureDetector(
                  onTap: () => _store.toggleTaskCompleted(t.id),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: t.isCompleted
                          ? const Color(0xFF10B981)
                          : Colors.transparent,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: t.isCompleted
                            ? const Color(0xFF10B981)
                            : pColor,
                        width: 2,
                      ),
                    ),
                    child: t.isCompleted
                        ? const Icon(CupertinoIcons.checkmark,
                            size: 14, color: Colors.white)
                        : null,
                  ),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: t.isCompleted
                              ? palette.mutedText
                              : palette.primaryText,
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                          decoration: t.isCompleted
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          _cardChip(
                            pColor,
                            t.priority.name.toUpperCase(),
                          ),
                          _cardChip(
                            palette.mutedText,
                            t.category,
                          ),
                          if (t.dueDate != null)
                            _cardChip(
                              t.isOverdue
                                  ? AppSemanticColors.error
                                  : accent,
                              t.dueDate!.toIso8601String().split('T').first,
                            ),
                          if (t.subtasks.isNotEmpty)
                            _cardChip(
                              const Color(0xFF8B5CF6),
                              '$doneSub/${t.subtasks.length} steps',
                            ),
                          if (t.recurrence.frequency !=
                              RecurrenceFrequency.none)
                            _cardChip(
                              const Color(0xFF0EA5E9),
                              t.recurrence.frequency.name,
                            ),
                          if (blockers.isNotEmpty)
                            _cardChip(
                              AppSemanticColors.warning,
                              'Blocked (${blockers.length})',
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              if (showQuickAdvance)
                IconButton(
                  tooltip: 'Advance Status',
                  icon: Icon(CupertinoIcons.arrow_right_circle_fill,
                      color: accent, size: 22),
                  onPressed: () {
                    final next = _nextStatus(t.status);
                    _store.updateTask(t.copyWith(
                      status: next,
                      progressPercent: next == TaskStatus.done
                          ? 100
                          : (next == TaskStatus.inProgress ? 50 : t.progressPercent),
                      updatedAt: DateTime.now(),
                    ));
                  },
                )
              else if (!t.isCompleted)
                IconButton(
                  tooltip: 'Focus on this task',
                  icon: Icon(CupertinoIcons.timer,
                      color: palette.mutedText, size: 19),
                  onPressed: () => _startFocusForTask(t),
                ),
              const SizedBox(width: 4),
            ],
          ),
        ),
      ),
    );
  }

  Widget _cardChip(Color color, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _sectionHeader(
    AppPalette palette, {
    required String title,
    required String subtitle,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: palette.primaryText,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                subtitle,
                style: TextStyle(
                  color: palette.secondaryText,
                  fontSize: 12.5,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
        if (actionLabel != null && onAction != null) ...[
          const SizedBox(width: 10),
          FilledButton(
            onPressed: onAction,
            child: Text(actionLabel),
          ),
        ],
      ],
    );
  }

  Widget _emptyBox(
    AppPalette palette, {
    required String title,
    required String subtitle,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: palette.primarySurface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              color: palette.primaryText,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            subtitle,
            style: TextStyle(
              color: palette.secondaryText,
              fontSize: 13,
              height: 1.4,
            ),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 12),
            FilledButton.tonal(
              onPressed: onAction,
              child: Text(actionLabel),
            ),
          ],
        ],
      ),
    );
  }

  Widget _kv(AppPalette palette, String k, String v) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(k, style: TextStyle(color: palette.secondaryText, fontSize: 13)),
          Text(v,
              style: TextStyle(
                  color: palette.primaryText,
                  fontWeight: FontWeight.w700,
                  fontSize: 13)),
        ],
      ),
    );
  }
}

class _RingProgressPainter extends CustomPainter {
  final double progress;
  final Color trackColor;
  final Color progressColor;
  final double strokeWidth;

  const _RingProgressPainter({
    required this.progress,
    required this.trackColor,
    required this.progressColor,
    required this.strokeWidth,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - strokeWidth) / 2;

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawCircle(center, radius, trackPaint);

    final sweep = (progress.clamp(0.0, 1.0)) * 2 * math.pi;
    if (sweep > 0.001) {
      final fgPaint = Paint()
        ..color = progressColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        sweep,
        false,
        fgPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RingProgressPainter old) =>
      old.progress != progress ||
      old.trackColor != trackColor ||
      old.progressColor != progressColor;
}
