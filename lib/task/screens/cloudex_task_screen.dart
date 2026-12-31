import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../screens/ai_core_settings_screen.dart';
import '../../services/account_service.dart';
import '../../services/cloud_state.dart';
import '../../services/ota_notification_service.dart';
import '../../services/system_notice_service.dart';
import '../../theme/app_tokens.dart';
import '../engines/task_ai_assistant.dart';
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
  calendar,
  projects,
  focus,
  inbox,
  goals,
  routines,
  automation,
  analytics,
  archive,
  settings,
}

enum _TaskViewMode { list, kanban, matrix, timeline }

enum _QuickDueOption { today, tomorrow, nextWeek, none }

enum _OverviewFilter { upNext, today, overdue, completed }

class _CloudeXTaskScreenState extends State<CloudeXTaskScreen> {
  static const List<_TaskSection> _primaryTabs = [
    _TaskSection.overview,
    _TaskSection.myTasks,
    _TaskSection.calendar,
    _TaskSection.projects,
    _TaskSection.focus,
  ];

  final CloudeXTaskStore _store = CloudeXTaskStore.instance;
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _quickAddCtrl = TextEditingController();
  final TextEditingController _inboxCaptureCtrl = TextEditingController();

  _TaskSection _section = _TaskSection.overview;
  _TaskViewMode _viewMode = _TaskViewMode.list;
  String _searchQuery = '';
  TaskPriority? _priorityFilter;
  TaskPriority _quickAddPriority = TaskPriority.medium;
  _QuickDueOption _quickDueOption = _QuickDueOption.today;
  _OverviewFilter _overviewFilter = _OverviewFilter.upNext;

  // Interactive Monthly Calendar state
  DateTime _calendarMonth = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime _selectedCalendarDay =
      DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);

  // Unified Projects / Goals / Routines sub-tab & expanded project drill-down
  int _projectsSubTab = 0; // 0: Projects, 1: Goals, 2: Routines
  String? _expandedProjectId;

  // Inline subtask expansion & 1-tap AI breakdown loading state
  final Set<String> _expandedSubtaskTaskIds = {};
  String? _breakingDownTaskId;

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

  DateTime? _resolveQuickDueDate(_QuickDueOption opt, DateTime now) {
    return switch (opt) {
      _QuickDueOption.today => DateTime(now.year, now.month, now.day, 23, 59),
      _QuickDueOption.tomorrow =>
        DateTime(now.year, now.month, now.day + 1, 23, 59),
      _QuickDueOption.nextWeek =>
        DateTime(now.year, now.month, now.day + 7, 23, 59),
      _QuickDueOption.none => null,
    };
  }

  Future<void> _submitQuickTask() async {
    var raw = _quickAddCtrl.text.trim();
    if (raw.isEmpty) return;
    HapticFeedback.lightImpact();

    final now = DateTime.now();
    var priority = _quickAddPriority;
    var dueOption = _quickDueOption;
    var category = 'General';
    final tags = <String>[];

    // Lightweight natural shorthand: !urgent / !high / !low, #tag, @tomorrow / @nextweek
    final tokens = raw.split(RegExp(r'\s+'));
    final kept = <String>[];
    for (final tok in tokens) {
      final lower = tok.toLowerCase();
      if (lower == '!urgent' || lower == '!u') {
        priority = TaskPriority.urgent;
      } else if (lower == '!high' || lower == '!h') {
        priority = TaskPriority.high;
      } else if (lower == '!med' || lower == '!medium') {
        priority = TaskPriority.medium;
      } else if (lower == '!low' || lower == '!l') {
        priority = TaskPriority.low;
      } else if (lower == '@today') {
        dueOption = _QuickDueOption.today;
      } else if (lower == '@tomorrow' || lower == '@tmr') {
        dueOption = _QuickDueOption.tomorrow;
      } else if (lower == '@nextweek' || lower == '@week') {
        dueOption = _QuickDueOption.nextWeek;
      } else if (tok.startsWith('#') && tok.length > 1) {
        final cleanTag = tok.substring(1).replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '');
        if (cleanTag.isNotEmpty) {
          if (category == 'General') {
            category = cleanTag[0].toUpperCase() + cleanTag.substring(1);
          }
          tags.add(cleanTag.toLowerCase());
        }
      } else {
        kept.add(tok);
      }
    }

    final title = kept.join(' ').trim();
    if (title.isEmpty) return;
    final dueDate = _resolveQuickDueDate(dueOption, now);

    await _store.addTask(TaskItem(
      id: 'task_${now.microsecondsSinceEpoch}',
      title: title,
      priority: priority,
      category: category,
      tags: tags,
      ownerId: _ownerId,
      dueDate: dueDate,
      createdAt: now,
      updatedAt: now,
    ));
    _quickAddCtrl.clear();
    final dueLabel = switch (dueOption) {
      _QuickDueOption.today => 'for today',
      _QuickDueOption.tomorrow => 'for tomorrow',
      _QuickDueOption.nextWeek => 'for next week',
      _QuickDueOption.none => '',
    };
    SystemNoticeService.instance.show(
      dueLabel.isEmpty ? 'Task added.' : 'Task added $dueLabel.',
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
        _TaskSection.overview => 'Today',
        _TaskSection.myTasks => 'Tasks',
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
        _TaskSection.overview => CupertinoIcons.sun_max_fill,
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

  Future<void> _applyStarterTemplate(String templateId) async {
    HapticFeedback.mediumImpact();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day, 23, 59);
    if (templateId == 'study') {
      final projId = 'proj_${now.microsecondsSinceEpoch}';
      await _store.addProject(TaskProject(
        id: projId,
        name: 'Assignment / Study Sprint',
        description: 'Structured plan from research to final submission.',
        members: [
          ProjectMember(
              userId: _ownerId, displayName: 'You', role: ProjectRole.owner),
        ],
        createdAt: now,
      ));
      final items = [
        ('Gather lecture notes & references', TaskPriority.high, 0, 30),
        ('Draft outline & key points', TaskPriority.high, 1, 45),
        ('Complete main write-up / exercises', TaskPriority.urgent, 2, 60),
        ('Proofread & submit before deadline', TaskPriority.medium, 3, 25),
      ];
      for (var i = 0; i < items.length; i++) {
        final it = items[i];
        await _store.addTask(TaskItem(
          id: 'task_${now.microsecondsSinceEpoch}_s$i',
          title: it.$1,
          priority: it.$2,
          category: 'Study',
          projectId: projId,
          estimatedMinutes: it.$4,
          dueDate: today.add(Duration(days: it.$3)),
          ownerId: _ownerId,
          createdAt: now,
          updatedAt: now,
        ));
      }
      SystemNoticeService.instance.show(
        'Study Sprint template created (1 project + 4 tasks).',
        type: SystemNoticeType.success,
      );
    } else if (templateId == 'routine') {
      final items = [
        ('Plan top 3 priorities for today', TaskPriority.high, 10),
        ('Deep work / study focus block', TaskPriority.medium, 45),
        ('Evening review & clear inbox', TaskPriority.low, 15),
      ];
      for (var i = 0; i < items.length; i++) {
        final it = items[i];
        await _store.addTask(TaskItem(
          id: 'task_${now.microsecondsSinceEpoch}_r$i',
          title: it.$1,
          priority: it.$2,
          category: 'Routine',
          estimatedMinutes: it.$3,
          dueDate: today,
          recurrence: const TaskRecurrence(frequency: RecurrenceFrequency.daily),
          ownerId: _ownerId,
          createdAt: now,
          updatedAt: now,
        ));
      }
      SystemNoticeService.instance.show(
        'Daily Habit Routine created (3 recurring tasks).',
        type: SystemNoticeType.success,
      );
    } else if (templateId == 'launch') {
      final projId = 'proj_${now.microsecondsSinceEpoch}';
      await _store.addProject(TaskProject(
        id: projId,
        name: 'Project Launch Plan',
        description: 'End-to-end checklist to ship cleanly on time.',
        members: [
          ProjectMember(
              userId: _ownerId, displayName: 'You', role: ProjectRole.owner),
        ],
        createdAt: now,
      ));
      final items = [
        ('Define core scope & deliverables', TaskPriority.high, 0, 30),
        ('Build core prototype / draft', TaskPriority.urgent, 1, 60),
        ('Test edge cases & polish details', TaskPriority.high, 2, 45),
        ('Final release & share update', TaskPriority.medium, 4, 25),
      ];
      for (var i = 0; i < items.length; i++) {
        final it = items[i];
        await _store.addTask(TaskItem(
          id: 'task_${now.microsecondsSinceEpoch}_l$i',
          title: it.$1,
          priority: it.$2,
          category: 'Project',
          projectId: projId,
          estimatedMinutes: it.$4,
          dueDate: today.add(Duration(days: it.$3)),
          ownerId: _ownerId,
          createdAt: now,
          updatedAt: now,
        ));
      }
      SystemNoticeService.instance.show(
        'Project Launch Plan created (1 project + 4 tasks).',
        type: SystemNoticeType.success,
      );
    }
  }

  void _showWorkspaceToolsSheet(AppPalette palette, Color accent) {
    final inboxCount = _store.inboxTasks.length;
    final archiveCount = _store.archivedTasks.length + _store.deletedTasks.length;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          color: palette.primarySurface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border(top: BorderSide(color: palette.border)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: palette.border,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Workspace Tools',
                  style: TextStyle(
                    color: palette.primaryText,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                _toolsSheetTile(
                  palette,
                  icon: CupertinoIcons.tray_fill,
                  color: accent,
                  title: 'Quick Capture Inbox',
                  subtitle: inboxCount > 0
                      ? '$inboxCount untriaged item(s)'
                      : 'Dump ideas & notes to organize later',
                  onTap: () {
                    Navigator.pop(ctx);
                    setState(() => _section = _TaskSection.inbox);
                  },
                ),
                _toolsSheetTile(
                  palette,
                  icon: CupertinoIcons.bolt_fill,
                  color: const Color(0xFFF59E0B),
                  title: 'Automation Rules',
                  subtitle: 'Auto-progress projects, recurrences & overdue flags',
                  onTap: () {
                    Navigator.pop(ctx);
                    setState(() => _section = _TaskSection.automation);
                  },
                ),
                _toolsSheetTile(
                  palette,
                  icon: CupertinoIcons.archivebox_fill,
                  color: const Color(0xFF8B5CF6),
                  title: 'Archive & Trash',
                  subtitle: archiveCount > 0
                      ? '$archiveCount archived / recoverable item(s)'
                      : 'Restore archived or deleted tasks',
                  onTap: () {
                    Navigator.pop(ctx);
                    setState(() => _section = _TaskSection.archive);
                  },
                ),
                _toolsSheetTile(
                  palette,
                  icon: CupertinoIcons.cloud_upload_fill,
                  color: const Color(0xFF10B981),
                  title: 'Cloud Sync & AI Core Settings',
                  subtitle: 'Backup tasks to CloudeX Cloud & configure AI',
                  onTap: () {
                    Navigator.pop(ctx);
                    setState(() => _section = _TaskSection.settings);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _toolsSheetTile(
    AppPalette palette, {
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      leading: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(11),
        ),
        child: Icon(icon, color: color, size: 19),
      ),
      title: Text(
        title,
        style: TextStyle(
          color: palette.primaryText,
          fontSize: 14.5,
          fontWeight: FontWeight.w700,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(color: palette.mutedText, fontSize: 12),
      ),
      trailing:
          Icon(CupertinoIcons.chevron_right, color: palette.mutedText, size: 16),
      onTap: onTap,
    );
  }

  String _greetingText() {
    final h = DateTime.now().hour;
    if (h < 12) return 'Good morning';
    if (h < 18) return 'Good afternoon';
    return 'Good evening';
  }

  String _formattedTodayDate() {
    const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    final now = DateTime.now();
    return '${weekdays[now.weekday - 1]}, ${now.day} ${months[now.month - 1]}';
  }

  String _formatFriendlyDue(DateTime due, bool isCompleted) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(due.year, due.month, due.day);
    final diff = target.difference(today).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Tomorrow';
    if (diff == -1) return isCompleted ? 'Yesterday' : 'Overdue · 1d';
    if (diff < -1) return isCompleted ? '${due.day}/${due.month}' : 'Overdue · ${-diff}d';
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return '${due.day} ${months[due.month - 1]}';
  }

  Widget _buildLiveFocusBanner(AppPalette palette, Color accent) {
    if (!_focusRunning || _section == _TaskSection.focus) {
      return const SizedBox.shrink();
    }
    final mins = (_focusRemainingSeconds ~/ 60).toString().padLeft(2, '0');
    final secs = (_focusRemainingSeconds % 60).toString().padLeft(2, '0');
    final linked = _focusLinkedTaskId == null
        ? null
        : _store.allTasks.where((t) => t.id == _focusLinkedTaskId).firstOrNull;
    final tint = _focusIsBreak ? const Color(0xFF10B981) : accent;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => setState(() => _section = _TaskSection.focus),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: tint.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: tint.withValues(alpha: 0.35)),
          ),
          child: Row(
            children: [
              Icon(CupertinoIcons.timer_fill, color: tint, size: 17),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  linked != null
                      ? '${_focusIsBreak ? "Break" : "Focusing"} · ${linked.title}'
                      : (_focusIsBreak ? 'Break timer running' : 'Focus session running'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.primaryText,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '$mins:$secs',
                style: TextStyle(
                  color: tint,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 8),
              GestureDetector(
                onTap: _toggleFocusTimer,
                child: Icon(
                  CupertinoIcons.pause_circle_fill,
                  color: tint,
                  size: 22,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    // Deliberate, high-contrast CloudeX Task brand blue (avoids washed-out grey in OLED dark mode)
    final accent =
        palette.isDark ? const Color(0xFF3B82F6) : const Color(0xFF2563EB);

    return AnimatedBuilder(
      animation: _store,
      builder: (context, _) {
        final isSecondarySection = !_primaryTabs.contains(_section);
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
                  isSecondarySection
                      ? 'Tools · ${_sectionLabel(_section)}'
                      : 'Personal Planner & Focus',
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
                    HapticFeedback.selectionClick();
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
                      const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: accent.withValues(alpha: 0.38)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(CupertinoIcons.sparkles, color: accent, size: 14),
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
              IconButton(
                tooltip: 'Workspace Tools',
                icon: Icon(CupertinoIcons.slider_horizontal_3,
                    color: isSecondarySection ? accent : palette.secondaryText,
                    size: 20),
                onPressed: () => _showWorkspaceToolsSheet(palette, accent),
              ),
              IconButton(
                tooltip: 'New Task',
                icon: Icon(CupertinoIcons.add_circled_solid,
                    color: accent, size: 26),
                onPressed: () => TaskEditorSheet.show(
                  context,
                  ownerId: _ownerId,
                  defaultInbox: _section == _TaskSection.inbox,
                ),
              ),
              const SizedBox(width: 2),
            ],
          ),
          body: Column(
            children: [
              // Clean 5-Tab Primary Workspace Bar (no more 12-tab clutter!)
              SizedBox(
                height: 44,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: _primaryTabs.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, idx) {
                    final sec = _primaryTabs[idx];
                    final selected = _section == sec;
                    final badge = _sectionBadge(sec);
                    return GestureDetector(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() => _section = sec);
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 13, vertical: 8),
                        decoration: BoxDecoration(
                          color: selected ? accent : palette.primarySurface,
                          borderRadius: BorderRadius.circular(12),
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
                                    horizontal: 5.5, vertical: 1),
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
              _buildLiveFocusBanner(palette, accent),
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
    final streak = _store.completionStreakDays;
    final dueToday = _store.dueTodayCount;
    final conflicts =
        TaskScheduleEngine.detectTimeBlockConflicts(_store.activeTasks);

    final now = DateTime.now();
    final filteredOverview = switch (_overviewFilter) {
      _OverviewFilter.upNext =>
        _store.activeTasks.where((t) => !t.isCompleted).take(8).toList(),
      _OverviewFilter.today => _store.activeTasks.where((t) {
          if (t.isCompleted || t.dueDate == null) return false;
          final d = t.dueDate!.toLocal();
          return d.year == now.year && d.month == now.month && d.day == now.day;
        }).toList(),
      _OverviewFilter.overdue =>
        _store.activeTasks.where((t) => !t.isCompleted && t.isOverdue).toList(),
      _OverviewFilter.completed =>
        _store.activeTasks.where((t) => t.isCompleted).take(8).toList(),
    };

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 36),
      children: [
        // Hero Daily Command Card
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: palette.primarySurface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: palette.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${_greetingText()} · ${_formattedTodayDate()}',
                          style: TextStyle(
                            color: palette.mutedText,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          total == 0
                              ? 'Ready to plan your day'
                              : '${stats.pendingCount} left · ${stats.completedCount} done',
                          style: TextStyle(
                            color: palette.primaryText,
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (streak > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF59E0B).withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(
                          color: const Color(0xFFF59E0B).withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(CupertinoIcons.flame_fill,
                              color: Color(0xFFF59E0B), size: 13),
                          const SizedBox(width: 4),
                          Text(
                            '${streak}d',
                            style: const TextStyle(
                              color: Color(0xFFF59E0B),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  SizedBox(
                    width: 72,
                    height: 72,
                    child: CustomPaint(
                      painter: _RingProgressPainter(
                        progress: progress,
                        trackColor: palette.border,
                        progressColor: accent,
                        strokeWidth: 7,
                      ),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${(progress * 100).round()}%',
                              style: TextStyle(
                                color: palette.primaryText,
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              'Done',
                              style: TextStyle(
                                color: palette.mutedText,
                                fontSize: 10,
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
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _miniStatBadge(
                          palette,
                          label: 'Today $dueToday',
                          color: accent,
                          onTap: () => setState(
                              () => _overviewFilter = _OverviewFilter.today),
                        ),
                        _miniStatBadge(
                          palette,
                          label: 'Overdue ${stats.overdueCount}',
                          color: stats.overdueCount > 0
                              ? AppSemanticColors.error
                              : palette.mutedText,
                          onTap: () => setState(
                              () => _overviewFilter = _OverviewFilter.overdue),
                        ),
                        _miniStatBadge(
                          palette,
                          label: 'Focus ${stats.totalFocusMinutes}m',
                          color: const Color(0xFF10B981),
                          onTap: () =>
                              setState(() => _section = _TaskSection.focus),
                        ),
                        _miniStatBadge(
                          palette,
                          label: 'Projects ${_store.projects.length}',
                          color: const Color(0xFF8B5CF6),
                          onTap: () =>
                              setState(() => _section = _TaskSection.projects),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Inline Smart Quick Capture Card (with priority flag + due-date pills + shorthand)
        Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 10, 10),
          decoration: BoxDecoration(
            color: palette.primarySurface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: palette.border),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  GestureDetector(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      final vals = TaskPriority.values;
                      setState(() {
                        _quickAddPriority = vals[
                            (vals.indexOf(_quickAddPriority) + 1) % vals.length];
                      });
                    },
                    child: Tooltip(
                      message: 'Priority: ${_quickAddPriority.name}',
                      child: Container(
                        width: 30,
                        height: 30,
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
                        hintText: 'Add a task... (try !high #work)',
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
                      padding: const EdgeInsets.symmetric(
                          horizontal: 15, vertical: 9),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: _submitQuickTask,
                    child: const Text('Add',
                        style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  for (final opt in _QuickDueOption.values) ...[
                    _quickDueChip(palette, accent, opt),
                    const SizedBox(width: 6),
                  ],
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Flagship AI Planner Banner (full-width so subtitle never truncates)
        InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => TaskAiAssistantSheet.show(context, ownerId: _ownerId),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            decoration: BoxDecoration(
              color: palette.primarySurface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: accent.withValues(alpha: 0.32)),
            ),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(CupertinoIcons.sparkles, color: accent, size: 19),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'AI Goal Planner',
                        style: TextStyle(
                          color: palette.primaryText,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Turn any project or deadline into step-by-step tasks',
                        style: TextStyle(
                          color: palette.mutedText,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(CupertinoIcons.chevron_right,
                    color: palette.mutedText, size: 16),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),

        // Compact 2-Column Supporting Workspace Launchers
        Row(
          children: [
            _quickToolTile(
              palette,
              icon: CupertinoIcons.timer_fill,
              color: const Color(0xFF10B981),
              title: 'Focus Timer',
              subtitle: _focusRunning ? 'Session active' : '25m Pomodoro',
              onTap: () => setState(() => _section = _TaskSection.focus),
            ),
            const SizedBox(width: 8),
            _quickToolTile(
              palette,
              icon: CupertinoIcons.rectangle_split_3x1_fill,
              color: const Color(0xFF8B5CF6),
              title: 'Kanban Board',
              subtitle: 'Status columns',
              onTap: () => setState(() {
                _section = _TaskSection.myTasks;
                _viewMode = _TaskViewMode.kanban;
              }),
            ),
          ],
        ),
        const SizedBox(height: 16),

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
              'Tasks',
              style: TextStyle(
                color: palette.primaryText,
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
            TextButton(
              onPressed: () => setState(() => _section = _TaskSection.myTasks),
              style: TextButton.styleFrom(foregroundColor: accent),
              child: const Text('See All',
                  style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ],
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _overviewFilterChip(
                  palette, accent, _OverviewFilter.upNext, 'Up Next'),
              const SizedBox(width: 6),
              _overviewFilterChip(
                  palette, accent, _OverviewFilter.today, 'Today ($dueToday)'),
              const SizedBox(width: 6),
              _overviewFilterChip(palette, accent, _OverviewFilter.overdue,
                  'Overdue (${stats.overdueCount})'),
              const SizedBox(width: 6),
              _overviewFilterChip(palette, accent, _OverviewFilter.completed,
                  'Done (${stats.completedCount})'),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (filteredOverview.isEmpty) ...[
          _emptyBox(
            palette,
            accent: accent,
            title: _overviewFilter == _OverviewFilter.overdue
                ? 'No overdue tasks'
                : _overviewFilter == _OverviewFilter.completed
                    ? 'No completed tasks yet'
                    : 'Start your day in seconds',
            subtitle: _overviewFilter == _OverviewFilter.overdue
                ? 'Everything is on track.'
                : 'CloudeX Task helps you plan daily tasks, track deadlines on a calendar, organize projects, and stay focused with Pomodoro. Pick a template below or add your own task above.',
            actionLabel: _overviewFilter == _OverviewFilter.upNext
                ? 'Open AI Planner'
                : null,
            onAction: _overviewFilter == _OverviewFilter.upNext
                ? () => TaskAiAssistantSheet.show(context, ownerId: _ownerId)
                : null,
          ),
          if (_overviewFilter == _OverviewFilter.upNext &&
              _store.activeTasks.length < 3) ...[
            const SizedBox(height: 14),
            Text(
              'Instant Templates',
              style: TextStyle(
                color: palette.primaryText,
                fontSize: 14.5,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            _starterTemplateCard(
              palette,
              icon: CupertinoIcons.book_fill,
              color: const Color(0xFF3B82F6),
              title: 'Assignment / Study Sprint',
              subtitle: '1 project + 4 deadline-scheduled study tasks',
              onTap: () => _applyStarterTemplate('study'),
            ),
            const SizedBox(height: 8),
            _starterTemplateCard(
              palette,
              icon: CupertinoIcons.repeat,
              color: const Color(0xFF10B981),
              title: 'Daily Habit Routine',
              subtitle: '3 auto-repeating daily tasks (Morning, Focus, Review)',
              onTap: () => _applyStarterTemplate('routine'),
            ),
            const SizedBox(height: 8),
            _starterTemplateCard(
              palette,
              icon: CupertinoIcons.rocket_fill,
              color: const Color(0xFF8B5CF6),
              title: 'Project Launch Plan',
              subtitle: '1 project + 4 milestone steps from scope to ship',
              onTap: () => _applyStarterTemplate('launch'),
            ),
          ],
        ] else
          for (final t in filteredOverview) _taskCard(palette, accent, t),
      ],
    );
  }

  Widget _starterTemplateCard(
    AppPalette palette, {
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(15),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: palette.primarySurface,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: palette.border),
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: color, size: 18),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: palette.primaryText,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(color: palette.mutedText, fontSize: 11.5),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'Use',
                style: TextStyle(
                  color: color,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _quickDueChip(
      AppPalette palette, Color accent, _QuickDueOption opt) {
    final selected = _quickDueOption == opt;
    final label = switch (opt) {
      _QuickDueOption.today => 'Today',
      _QuickDueOption.tomorrow => 'Tomorrow',
      _QuickDueOption.nextWeek => 'Next Week',
      _QuickDueOption.none => 'No Date',
    };
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() => _quickDueOption = opt);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: selected
              ? accent.withValues(alpha: 0.16)
              : palette.secondarySurface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? accent.withValues(alpha: 0.45) : palette.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? accent : palette.mutedText,
            fontSize: 11,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _overviewFilterChip(
    AppPalette palette,
    Color accent,
    _OverviewFilter filter,
    String label,
  ) {
    final selected = _overviewFilter == filter;
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() => _overviewFilter = filter);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? accent : palette.primarySurface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: selected ? accent : palette.border),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : palette.secondaryText,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _miniStatBadge(
    AppPalette palette, {
    required String label,
    required Color color,
    VoidCallback? onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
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
        borderRadius: BorderRadius.circular(15),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            color: palette.primarySurface,
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: palette.border),
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: color, size: 17),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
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
                _TaskViewMode.matrix:
                    Text('Matrix', style: TextStyle(fontSize: 12)),
                _TaskViewMode.timeline:
                    Text('Timeline', style: TextStyle(fontSize: 12)),
              },
              onValueChanged: (v) {
                if (v != null) {
                  HapticFeedback.selectionClick();
                  setState(() => _viewMode = v);
                }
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
                      accent: accent,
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
                  _TaskViewMode.matrix =>
                    _buildPriorityMatrix(palette, accent, tasks),
                  _TaskViewMode.timeline =>
                    _buildTimelineView(palette, accent, tasks),
                },
        ),
      ],
    );
  }

  Widget _buildPriorityMatrix(
    AppPalette palette,
    Color accent,
    List<TaskItem> tasks,
  ) {
    final open = tasks.where((t) => !t.isCompleted).toList();
    final doFirst = open
        .where((t) =>
            t.priority == TaskPriority.urgent ||
            t.priority == TaskPriority.high ||
            t.isOverdue)
        .toList();
    final schedule = open
        .where((t) => t.priority == TaskPriority.medium && !t.isOverdue)
        .toList();
    final quickWins = open
        .where((t) => t.priority == TaskPriority.low && !t.isOverdue)
        .toList();
    final completed = tasks.where((t) => t.isCompleted).toList();

    Widget quadrant({
      required String title,
      required String subtitle,
      required Color color,
      required List<TaskItem> items,
    }) {
      return Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: palette.primarySurface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          color: palette.primaryText,
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        subtitle,
                        style:
                            TextStyle(color: palette.mutedText, fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    '${items.length}',
                    style: TextStyle(
                      color: color,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            if (items.isNotEmpty) ...[
              const SizedBox(height: 10),
              for (final t in items.take(5)) _taskCard(palette, accent, t),
            ],
          ],
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      children: [
        quadrant(
          title: 'Do First',
          subtitle: 'Urgent, High Priority & Overdue',
          color: const Color(0xFFEF4444),
          items: doFirst,
        ),
        quadrant(
          title: 'Schedule & Plan',
          subtitle: 'Important Medium-Priority work',
          color: accent,
          items: schedule,
        ),
        quadrant(
          title: 'Quick Wins / Later',
          subtitle: 'Low-priority & flexible tasks',
          color: const Color(0xFF64748B),
          items: quickWins,
        ),
        if (completed.isNotEmpty)
          quadrant(
            title: 'Completed',
            subtitle: 'Finished tasks',
            color: const Color(0xFF10B981),
            items: completed,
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
  // 3. PROJECTS HUB (Projects + Goals + Recurring Routines Unified)
  // ---------------------------------------------------------------------------
  Widget _buildProjects(AppPalette palette, Color accent) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: SizedBox(
            width: double.infinity,
            child: CupertinoSlidingSegmentedControl<int>(
              groupValue: _projectsSubTab,
              children: const {
                0: Text('Projects', style: TextStyle(fontSize: 12.5)),
                1: Text('Goals', style: TextStyle(fontSize: 12.5)),
                2: Text('Routines', style: TextStyle(fontSize: 12.5)),
              },
              onValueChanged: (v) {
                if (v != null) {
                  HapticFeedback.selectionClick();
                  setState(() => _projectsSubTab = v);
                }
              },
            ),
          ),
        ),
        Expanded(
          child: switch (_projectsSubTab) {
            1 => _buildGoals(palette, accent),
            2 => _buildRoutines(palette, accent),
            _ => _buildProjectsList(palette, accent),
          },
        ),
      ],
    );
  }

  Widget _buildProjectsList(AppPalette palette, Color accent) {
    final projects = _store.projects;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      children: [
        _sectionHeader(
          palette,
          title: 'Project Workspaces',
          subtitle: 'Tap any project to inspect or add tasks inside it.',
          actionLabel: 'New Project',
          onAction: _showCreateProjectDialog,
        ),
        const SizedBox(height: 12),
        if (projects.isEmpty)
          _emptyBox(
            palette,
            accent: accent,
            title: 'No projects yet',
            subtitle:
                'Group multi-step assignments, launches, or goals into a project workspace and track progress automatically.',
            actionLabel: 'Create First Project',
            onAction: _showCreateProjectDialog,
          )
        else
          for (final p in projects) ...[
            Builder(builder: (_) {
              final projTasks =
                  _store.activeTasks.where((t) => t.projectId == p.id).toList();
              final doneCount = projTasks.where((t) => t.isCompleted).length;
              final pct = projTasks.isEmpty
                  ? p.progressPercent
                  : ((doneCount / projTasks.length) * 100).round();
              final isExpanded = _expandedProjectId == p.id;
              return Container(
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: palette.primarySurface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: isExpanded
                        ? accent.withValues(alpha: 0.45)
                        : palette.border,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    InkWell(
                      borderRadius: BorderRadius.circular(18),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() {
                          _expandedProjectId = isExpanded ? null : p.id;
                        });
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(16),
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
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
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
                                        '$doneCount/${projTasks.length} completed',
                                        style: TextStyle(
                                            color: palette.mutedText,
                                            fontSize: 12),
                                      ),
                                    ],
                                  ),
                                ),
                                Text(
                                  '$pct%',
                                  style: TextStyle(
                                    color: accent,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 15,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Icon(
                                  isExpanded
                                      ? CupertinoIcons.chevron_up
                                      : CupertinoIcons.chevron_down,
                                  size: 15,
                                  color: palette.mutedText,
                                ),
                              ],
                            ),
                            if (p.description.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Text(p.description,
                                  style: TextStyle(
                                      color: palette.secondaryText,
                                      fontSize: 13)),
                            ],
                            const SizedBox(height: 12),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(99),
                              child: LinearProgressIndicator(
                                value: (pct / 100.0).clamp(0.0, 1.0),
                                minHeight: 6,
                                backgroundColor: palette.border,
                                color: pct == 100
                                    ? const Color(0xFF10B981)
                                    : accent,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (isExpanded)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Divider(height: 1),
                            const SizedBox(height: 10),
                            if (projTasks.isEmpty)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 4, vertical: 6),
                                child: Text(
                                  'No tasks in this project yet.',
                                  style: TextStyle(
                                      color: palette.mutedText, fontSize: 12.5),
                                ),
                              )
                            else
                              for (final t in projTasks)
                                _taskCard(palette, accent, t),
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton.icon(
                                onPressed: () => TaskEditorSheet.show(
                                  context,
                                  ownerId: _ownerId,
                                  defaultProjectId: p.id,
                                ),
                                icon: Icon(CupertinoIcons.add,
                                    size: 15, color: accent),
                                label: Text(
                                  'Add Task to Project',
                                  style: TextStyle(
                                      color: accent,
                                      fontWeight: FontWeight.w700),
                                ),
                              ),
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

  // ---------------------------------------------------------------------------
  // 4. INTERACTIVE MONTHLY CALENDAR
  // ---------------------------------------------------------------------------
  Widget _buildCalendarSection(AppPalette palette, Color accent) {
    const monthNames = [
      'January', 'February', 'March', 'April', 'May', 'June',
      'July', 'August', 'September', 'October', 'November', 'December',
    ];
    const dayHeaders = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final now = DateTime.now();
    final todayKey = DateTime(now.year, now.month, now.day);

    final firstOfMonth = DateTime(_calendarMonth.year, _calendarMonth.month, 1);
    final daysInMonth =
        DateTime(_calendarMonth.year, _calendarMonth.month + 1, 0).day;
    final leadingBlanks = firstOfMonth.weekday - 1; // Mon = 0 .. Sun = 6

    // Index active tasks by local date
    final tasksByDay = <String, List<TaskItem>>{};
    for (final t in _store.activeTasks) {
      if (t.dueDate == null) continue;
      final d = t.dueDate!.toLocal();
      final k = '${d.year}-${d.month}-${d.day}';
      tasksByDay.putIfAbsent(k, () => []).add(t);
    }

    final selKey =
        '${_selectedCalendarDay.year}-${_selectedCalendarDay.month}-${_selectedCalendarDay.day}';
    final selectedTasks = tasksByDay[selKey] ?? const <TaskItem>[];
    final overdue = _store.activeTasks
        .where((t) => !t.isCompleted && t.isOverdue)
        .toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 36),
      children: [
        // Interactive Month Grid Card
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: palette.primarySurface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: palette.border),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  IconButton(
                    icon: Icon(CupertinoIcons.chevron_left,
                        color: palette.primaryText, size: 18),
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      setState(() {
                        _calendarMonth = DateTime(
                            _calendarMonth.year, _calendarMonth.month - 1);
                      });
                    },
                  ),
                  Expanded(
                    child: Center(
                      child: Text(
                        '${monthNames[_calendarMonth.month - 1]} ${_calendarMonth.year}',
                        style: TextStyle(
                          color: palette.primaryText,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      setState(() {
                        _calendarMonth = DateTime(now.year, now.month);
                        _selectedCalendarDay = todayKey;
                      });
                    },
                    child: Text('Today',
                        style: TextStyle(
                            color: accent,
                            fontSize: 12,
                            fontWeight: FontWeight.w700)),
                  ),
                  IconButton(
                    icon: Icon(CupertinoIcons.chevron_right,
                        color: palette.primaryText, size: 18),
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      setState(() {
                        _calendarMonth = DateTime(
                            _calendarMonth.year, _calendarMonth.month + 1);
                      });
                    },
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  for (final h in dayHeaders)
                    Expanded(
                      child: Center(
                        child: Text(
                          h,
                          style: TextStyle(
                            color: palette.mutedText,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 7,
                  mainAxisSpacing: 4,
                  crossAxisSpacing: 4,
                  childAspectRatio: 1.05,
                ),
                itemCount: leadingBlanks + daysInMonth,
                itemBuilder: (_, index) {
                  if (index < leadingBlanks) return const SizedBox.shrink();
                  final dayNum = index - leadingBlanks + 1;
                  final cellDate = DateTime(
                      _calendarMonth.year, _calendarMonth.month, dayNum);
                  final isToday = cellDate == todayKey;
                  final isSelected = cellDate == _selectedCalendarDay;
                  final cellKey =
                      '${cellDate.year}-${cellDate.month}-${cellDate.day}';
                  final dayTasks = tasksByDay[cellKey] ?? const <TaskItem>[];
                  final hasOverdue =
                      dayTasks.any((t) => !t.isCompleted && t.isOverdue);
                  final hasOpen = dayTasks.any((t) => !t.isCompleted);
                  final hasDone = dayTasks.any((t) => t.isCompleted);

                  return GestureDetector(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => _selectedCalendarDay = cellDate);
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 140),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? accent
                            : (isToday
                                ? accent.withValues(alpha: 0.14)
                                : Colors.transparent),
                        borderRadius: BorderRadius.circular(11),
                        border: isToday && !isSelected
                            ? Border.all(color: accent.withValues(alpha: 0.45))
                            : null,
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            '$dayNum',
                            style: TextStyle(
                              color: isSelected
                                  ? Colors.white
                                  : (isToday ? accent : palette.primaryText),
                              fontSize: 13,
                              fontWeight: (isSelected || isToday)
                                  ? FontWeight.w800
                                  : FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              if (hasOverdue)
                                _calDot(isSelected
                                    ? Colors.white
                                    : AppSemanticColors.error),
                              if (hasOpen && !hasOverdue)
                                _calDot(isSelected ? Colors.white : accent),
                              if (hasDone && !hasOpen)
                                _calDot(isSelected
                                    ? Colors.white
                                    : const Color(0xFF10B981)),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              '${_selectedCalendarDay.day} ${monthNames[_selectedCalendarDay.month - 1]} (${selectedTasks.length})',
              style: TextStyle(
                color: palette.primaryText,
                fontSize: 15,
                fontWeight: FontWeight.w800,
              ),
            ),
            TextButton.icon(
              onPressed: () {
                final targetDue = DateTime(
                  _selectedCalendarDay.year,
                  _selectedCalendarDay.month,
                  _selectedCalendarDay.day,
                  23,
                  59,
                );
                _showScheduleForDateDialog(targetDue);
              },
              icon: Icon(CupertinoIcons.add, size: 15, color: accent),
              label: Text(
                'Schedule Task',
                style: TextStyle(color: accent, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        if (selectedTasks.isEmpty)
          _emptyBox(
            palette,
            accent: accent,
            title: 'No tasks on this date',
            subtitle:
                'Tap "Schedule Task" above to plan something for this day.',
          )
        else
          for (final t in selectedTasks) _taskCard(palette, accent, t),
        if (overdue.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(
            'OVERDUE (${overdue.length})',
            style: const TextStyle(
              color: AppSemanticColors.error,
              fontWeight: FontWeight.w800,
              fontSize: 12,
              letterSpacing: 0.6,
            ),
          ),
          const SizedBox(height: 8),
          for (final t in overdue) _taskCard(palette, accent, t),
        ],
      ],
    );
  }

  Widget _calDot(Color color) {
    return Container(
      width: 5,
      height: 5,
      margin: const EdgeInsets.symmetric(horizontal: 1),
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }

  Future<void> _showScheduleForDateDialog(DateTime dueDate) async {
    final ctrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Schedule Task'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Task Title',
            hintText: 'What needs to be done on this day?',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              final title = ctrl.text.trim();
              if (title.isEmpty) return;
              final now = DateTime.now();
              await _store.addTask(TaskItem(
                id: 'task_${now.microsecondsSinceEpoch}',
                title: title,
                priority: TaskPriority.medium,
                dueDate: dueDate,
                ownerId: _ownerId,
                createdAt: now,
                updatedAt: now,
              ));
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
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
        _buildWeeklyActivityChart(palette, accent),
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

  Widget _buildWeeklyActivityChart(AppPalette palette, Color accent) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    const dayLetters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    final stats = _store.analytics;

    final counts = List<int>.filled(7, 0);
    final labels = <String>[];
    for (var i = 6; i >= 0; i--) {
      final d = today.subtract(Duration(days: i));
      labels.add(dayLetters[d.weekday - 1]);
      final idx = 6 - i;
      int score = 0;
      for (final t in _store.allTasks) {
        if (t.isCompleted && !t.isDeleted) {
          final u = t.updatedAt.toLocal();
          if (u.year == d.year && u.month == d.month && u.day == d.day) {
            score++;
          }
        }
      }
      for (final s in _store.focusSessions) {
        if (!s.isBreak) {
          final c = s.completedAt.toLocal();
          if (c.year == d.year && c.month == d.month && c.day == d.day) {
            score++;
          }
        }
      }
      counts[idx] = score;
    }
    final maxVal = counts.reduce(math.max).clamp(1, 999);

    return Container(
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
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '7-Day Activity',
                style: TextStyle(
                  color: palette.primaryText,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                '${stats.totalFocusMinutes}m · ${stats.completionRatePercent.round()}% done',
                style: TextStyle(
                  color: accent,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 82,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 0; i < 7; i++)
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (counts[i] > 0)
                          Text(
                            '${counts[i]}',
                            style: TextStyle(
                              color: i == 6 ? accent : palette.mutedText,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        const SizedBox(height: 3),
                        Container(
                          width: 18,
                          height: counts[i] == 0
                              ? 6.0
                              : (14.0 + (counts[i] / maxVal) * 40.0),
                          decoration: BoxDecoration(
                            color: counts[i] == 0
                                ? palette.border
                                : (i == 6
                                    ? accent
                                    : accent.withValues(alpha: 0.45)),
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          labels[i],
                          style: TextStyle(
                            color: i == 6 ? accent : palette.mutedText,
                            fontSize: 11,
                            fontWeight:
                                i == 6 ? FontWeight.w800 : FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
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
  // SHARED TACTILE TASK CARD (Swipe-to-Complete / Swipe-to-Archive + Quick Menu)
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

    return Dismissible(
      key: ValueKey('task_card_${t.id}_${t.isCompleted}'),
      background: Container(
        margin: const EdgeInsets.only(bottom: 9),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        decoration: BoxDecoration(
          color: const Color(0xFF10B981).withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: const Color(0xFF10B981).withValues(alpha: 0.4),
          ),
        ),
        alignment: Alignment.centerLeft,
        child: Row(
          children: [
            const Icon(CupertinoIcons.checkmark_circle_fill,
                color: Color(0xFF10B981), size: 20),
            const SizedBox(width: 8),
            Text(
              t.isCompleted ? 'Reopen' : 'Complete',
              style: const TextStyle(
                color: Color(0xFF10B981),
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
          ],
        ),
      ),
      secondaryBackground: Container(
        margin: const EdgeInsets.only(bottom: 9),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        decoration: BoxDecoration(
          color: AppSemanticColors.warning.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: AppSemanticColors.warning.withValues(alpha: 0.4),
          ),
        ),
        alignment: Alignment.centerRight,
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Archive',
              style: TextStyle(
                color: AppSemanticColors.warning,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
            SizedBox(width: 8),
            Icon(CupertinoIcons.archivebox_fill,
                color: AppSemanticColors.warning, size: 19),
          ],
        ),
      ),
      confirmDismiss: (direction) async {
        HapticFeedback.lightImpact();
        if (direction == DismissDirection.startToEnd) {
          await _store.toggleTaskCompleted(t.id);
          SystemNoticeService.instance.show(
            t.isCompleted ? 'Task reopened.' : 'Task completed.',
            type: SystemNoticeType.success,
          );
          return false;
        } else {
          await _store.archiveTask(t.id);
          SystemNoticeService.instance.show(
            'Task archived. Tap Undo to restore.',
            type: SystemNoticeType.info,
          );
          return true;
        }
      },
      child: Container(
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
                    onTap: () {
                      HapticFeedback.lightImpact();
                      _store.toggleTaskCompleted(t.id);
                    },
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
                                _formatFriendlyDue(t.dueDate!, t.isCompleted),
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
                        if (t.subtasks.isNotEmpty) ...[
                          const SizedBox(height: 7),
                          InkWell(
                            borderRadius: BorderRadius.circular(6),
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setState(() {
                                if (!_expandedSubtaskTaskIds.add(t.id)) {
                                  _expandedSubtaskTaskIds.remove(t.id);
                                }
                              });
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(99),
                                      child: LinearProgressIndicator(
                                        value: doneSub / t.subtasks.length,
                                        minHeight: 4,
                                        backgroundColor: palette.border,
                                        valueColor: AlwaysStoppedAnimation<Color>(
                                          doneSub == t.subtasks.length
                                              ? const Color(0xFF10B981)
                                              : accent,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Icon(
                                    _expandedSubtaskTaskIds.contains(t.id)
                                        ? CupertinoIcons.chevron_up
                                        : CupertinoIcons.chevron_down,
                                    size: 12,
                                    color: palette.mutedText,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (_expandedSubtaskTaskIds.contains(t.id)) ...[
                            const SizedBox(height: 6),
                            for (final sub in t.subtasks)
                              InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: () async {
                                  HapticFeedback.selectionClick();
                                  final updatedSubs = t.subtasks
                                      .map((s) => s.id == sub.id
                                          ? s.copyWith(completed: !s.completed)
                                          : s)
                                      .toList();
                                  final doneCount = updatedSubs
                                      .where((s) => s.completed)
                                      .length;
                                  final pct = updatedSubs.isEmpty
                                      ? t.progressPercent
                                      : ((doneCount / updatedSubs.length) * 100)
                                          .round();
                                  await _store.updateTask(t.copyWith(
                                    subtasks: updatedSubs,
                                    progressPercent: pct,
                                    updatedAt: DateTime.now(),
                                  ));
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 3.5,
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        sub.completed
                                            ? CupertinoIcons.checkmark_square_fill
                                            : CupertinoIcons.square,
                                        size: 15,
                                        color: sub.completed
                                            ? const Color(0xFF10B981)
                                            : palette.mutedText,
                                      ),
                                      const SizedBox(width: 7),
                                      Expanded(
                                        child: Text(
                                          sub.title,
                                          style: TextStyle(
                                            color: sub.completed
                                                ? palette.mutedText
                                                : palette.secondaryText,
                                            fontSize: 12,
                                            decoration: sub.completed
                                                ? TextDecoration.lineThrough
                                                : null,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ],
                      ],
                    ),
                  ),
                ),
                if (_breakingDownTaskId == t.id)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12),
                    child: CupertinoActivityIndicator(radius: 9),
                  )
                else if (showQuickAdvance)
                  IconButton(
                    tooltip: 'Advance Status',
                    icon: Icon(CupertinoIcons.arrow_right_circle_fill,
                        color: accent, size: 22),
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      final next = _nextStatus(t.status);
                      _store.updateTask(t.copyWith(
                        status: next,
                        progressPercent: next == TaskStatus.done
                            ? 100
                            : (next == TaskStatus.inProgress
                                ? 50
                                : t.progressPercent),
                        updatedAt: DateTime.now(),
                      ));
                    },
                  )
                else
                  PopupMenuButton<String>(
                    tooltip: 'Quick actions',
                    icon: Icon(CupertinoIcons.ellipsis_vertical,
                        color: palette.mutedText, size: 18),
                    onSelected: (action) async {
                      HapticFeedback.selectionClick();
                      switch (action) {
                        case 'ai_breakdown':
                          await _breakDownTaskWithAi(t);
                          break;
                        case 'remind':
                          final dueText = t.dueDate != null
                              ? 'Due ${t.dueDate!.day}/${t.dueDate!.month}'
                              : 'Active task';
                          await OtaNotificationService
                              .showTaskReminderNotification(
                            taskId: t.id,
                            title: 'Task Reminder: ${t.title}',
                            body:
                                '${t.priority.name.toUpperCase()} · $dueText · ${t.estimatedMinutes}m',
                          );
                          SystemNoticeService.instance.show(
                            'Reminder sent to notification bar.',
                            type: SystemNoticeType.success,
                          );
                          break;
                        case 'focus':
                          _startFocusForTask(t);
                          break;
                        case 'tomorrow':
                          final now = DateTime.now();
                          await _store.updateTask(t.copyWith(
                            dueDate: DateTime(
                                now.year, now.month, now.day + 1, 23, 59),
                            updatedAt: now,
                          ));
                          SystemNoticeService.instance.show(
                            'Rescheduled to tomorrow.',
                            type: SystemNoticeType.info,
                          );
                          break;
                        case 'duplicate':
                          await _store.duplicateTask(t.id);
                          SystemNoticeService.instance.show(
                            'Task duplicated.',
                            type: SystemNoticeType.success,
                          );
                          break;
                        case 'archive':
                          await _store.archiveTask(t.id);
                          SystemNoticeService.instance.show(
                            'Task archived.',
                            type: SystemNoticeType.info,
                          );
                          break;
                        case 'delete':
                          await _store.softDeleteTask(t.id);
                          SystemNoticeService.instance.show(
                            'Task moved to Trash.',
                            type: SystemNoticeType.info,
                          );
                          break;
                      }
                    },
                    itemBuilder: (_) => [
                      if (!t.isCompleted)
                        const PopupMenuItem(
                          value: 'ai_breakdown',
                          child: Text('✨ Break Down with AI'),
                        ),
                      if (!t.isCompleted)
                        const PopupMenuItem(
                          value: 'remind',
                          child: Text('🔔 Send Reminder Alert'),
                        ),
                      if (!t.isCompleted)
                        const PopupMenuItem(
                          value: 'focus',
                          child: Text('Start Focus Session'),
                        ),
                      if (!t.isCompleted)
                        const PopupMenuItem(
                          value: 'tomorrow',
                          child: Text('Move to Tomorrow'),
                        ),
                      const PopupMenuItem(
                        value: 'duplicate',
                        child: Text('Duplicate Task'),
                      ),
                      const PopupMenuItem(
                        value: 'archive',
                        child: Text('Archive'),
                      ),
                      const PopupMenuItem(
                        value: 'delete',
                        child: Text('Delete',
                            style: TextStyle(color: AppSemanticColors.error)),
                      ),
                    ],
                  ),
                const SizedBox(width: 2),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _breakDownTaskWithAi(TaskItem task) async {
    if (_breakingDownTaskId != null) return;
    setState(() => _breakingDownTaskId = task.id);
    try {
      final generated =
          await TaskAiAssistant().generateSubtasksForTask(task: task);
      if (generated.isEmpty) {
        SystemNoticeService.instance.show(
          'AI could not generate subtasks for this task.',
          type: SystemNoticeType.warning,
        );
        return;
      }
      await _store.updateTask(task.copyWith(
        subtasks: [...task.subtasks, ...generated],
        updatedAt: DateTime.now(),
      ));
      if (mounted) {
        setState(() => _expandedSubtaskTaskIds.add(task.id));
      }
      SystemNoticeService.instance.show(
        'Added ${generated.length} AI subtasks to "${task.title}".',
        type: SystemNoticeType.success,
      );
    } catch (e) {
      SystemNoticeService.instance.show(
        'AI Breakdown failed: $e',
        type: SystemNoticeType.error,
      );
    } finally {
      if (mounted) setState(() => _breakingDownTaskId = null);
    }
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
    final accent =
        palette.isDark ? const Color(0xFF3B82F6) : const Color(0xFF2563EB);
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
            style: FilledButton.styleFrom(
              backgroundColor: accent,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(11),
              ),
            ),
            onPressed: onAction,
            child: Text(actionLabel,
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ],
    );
  }

  Widget _emptyBox(
    AppPalette palette, {
    Color? accent,
    required String title,
    required String subtitle,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    final ctaColor = accent ??
        (palette.isDark ? const Color(0xFF3B82F6) : const Color(0xFF2563EB));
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
            const SizedBox(height: 14),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: ctaColor,
                foregroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(11),
                ),
              ),
              onPressed: onAction,
              child: Text(actionLabel,
                  style: const TextStyle(fontWeight: FontWeight.w700)),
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
