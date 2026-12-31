import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../models/cloud_file.dart';
import '../../services/hf_service.dart';
import '../engines/task_engines.dart';
import '../models/task_models.dart';

/// Persistent state & orchestration store for CloudeX Task.
/// Synchronizes cleanly to `system/cloudex_tasks_v1.json` in the user's HF dataset
/// while remaining 100% separate from Cloudearn and Cloudhat data models.
class CloudeXTaskStore extends ChangeNotifier {
  CloudeXTaskStore._();
  static final CloudeXTaskStore instance = CloudeXTaskStore._();

  static const String _prefsKey = 'cloudex_task_workspace_v1';
  static const String cloudSyncPath = 'system/cloudex_tasks_v1.json';

  final List<TaskItem> _tasks = [];
  final List<TaskProject> _projects = [];
  final List<TaskGoal> _goals = [];
  final List<FocusSession> _focusSessions = [];
  final List<TaskAutomationRule> _automationRules = [];
  final List<AutomationExecutionLog> _automationLogs = [];
  final List<String> _undoSnapshots = [];

  bool _loaded = false;
  DateTime? _lastSyncedAt;
  Timer? _cloudSyncDebounce;

  bool get isLoaded => _loaded;
  DateTime? get lastSyncedAt => _lastSyncedAt;
  bool get canUndo => _undoSnapshots.isNotEmpty;

  List<TaskItem> get allTasks => List.unmodifiable(_tasks);
  List<TaskItem> get activeTasks => _tasks
      .where((t) => !t.isArchived && !t.isDeleted && !t.isInbox)
      .toList(growable: false);
  List<TaskItem> get inboxTasks => _tasks
      .where((t) => t.isInbox && !t.isArchived && !t.isDeleted)
      .toList(growable: false);
  List<TaskItem> get archivedTasks =>
      _tasks.where((t) => t.isArchived && !t.isDeleted).toList(growable: false);
  List<TaskItem> get deletedTasks =>
      _tasks.where((t) => t.isDeleted).toList(growable: false);
  List<TaskItem> get recurringTasks => _tasks
      .where((t) => !t.isDeleted && t.recurrence.isRecurring)
      .toList(growable: false);

  List<TaskProject> get projects =>
      _projects.where((p) => !p.isArchived).toList(growable: false);
  List<TaskProject> get archivedProjects =>
      _projects.where((p) => p.isArchived).toList(growable: false);
  List<TaskGoal> get goals => List.unmodifiable(_goals);
  List<FocusSession> get focusSessions => List.unmodifiable(_focusSessions);
  List<TaskAutomationRule> get automationRules =>
      List.unmodifiable(_automationRules);
  List<AutomationExecutionLog> get automationLogs =>
      List.unmodifiable(_automationLogs);

  TaskAnalyticsSnapshot get analytics => TaskAnalyticsEngine.compute(
        tasks: _tasks,
        projects: _projects,
        focusSessions: _focusSessions,
      );

  int get dueTodayCount {
    final now = DateTime.now();
    return activeTasks.where((t) {
      if (t.isCompleted || t.dueDate == null) return false;
      final d = t.dueDate!.toLocal();
      return d.year == now.year && d.month == now.month && d.day == now.day;
    }).length;
  }

  int get completedTodayCount {
    final now = DateTime.now();
    return _tasks.where((t) {
      if (!t.isCompleted || t.isDeleted) return false;
      final d = t.updatedAt.toLocal();
      return d.year == now.year && d.month == now.month && d.day == now.day;
    }).length;
  }

  int get completionStreakDays {
    final activeDays = <String>{};
    for (final t in _tasks) {
      if (t.isCompleted && !t.isDeleted) {
        final d = t.updatedAt.toLocal();
        activeDays.add('${d.year}-${d.month}-${d.day}');
      }
    }
    for (final s in _focusSessions) {
      if (!s.isBreak) {
        final d = s.completedAt.toLocal();
        activeDays.add('${d.year}-${d.month}-${d.day}');
      }
    }
    if (activeDays.isEmpty) return 0;
    var cursor = DateTime.now();
    String key(DateTime dt) => '${dt.year}-${dt.month}-${dt.day}';
    if (!activeDays.contains(key(cursor))) {
      cursor = cursor.subtract(const Duration(days: 1));
      if (!activeDays.contains(key(cursor))) return 0;
    }
    var streak = 0;
    while (activeDays.contains(key(cursor))) {
      streak++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return streak;
  }

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw != null && raw.trim().isNotEmpty) {
        _loadFromJsonMap(jsonDecode(raw) as Map<String, dynamic>);
      }
    } catch (e) {
      debugPrint('CloudeXTaskStore load warning: $e');
    }
    if (_automationRules.isEmpty) {
      _automationRules.addAll(const [
        TaskAutomationRule(
          id: 'auto_project_progress',
          name: 'Update project progress when a task completes',
          triggerType: 'task_completed',
          actionType: 'update_project_progress',
        ),
        TaskAutomationRule(
          id: 'auto_recurring_spawn',
          name: 'Generate next occurrence when a recurring task completes',
          triggerType: 'recurring_completed',
          actionType: 'spawn_next_occurrence',
        ),
        TaskAutomationRule(
          id: 'auto_overdue_flag',
          name: 'Escalate overdue tasks to High priority',
          triggerType: 'task_overdue',
          actionType: 'flag_high_priority',
        ),
      ]);
    }
    notifyListeners();
  }

  void _pushUndoSnapshot() {
    _undoSnapshots.add(jsonEncode(_toJsonMap()));
    if (_undoSnapshots.length > 15) {
      _undoSnapshots.removeAt(0);
    }
  }

  Future<bool> undoLastChange() async {
    if (_undoSnapshots.isEmpty) return false;
    final snap = _undoSnapshots.removeLast();
    _loadFromJsonMap(jsonDecode(snap) as Map<String, dynamic>);
    await _persistLocal();
    return true;
  }

  Map<String, dynamic> _toJsonMap() => {
        'version': 1,
        'tasks': _tasks.map((t) => t.toJson()).toList(),
        'projects': _projects.map((p) => p.toJson()).toList(),
        'goals': _goals.map((g) => g.toJson()).toList(),
        'focusSessions': _focusSessions.map((f) => f.toJson()).toList(),
        'automationRules': _automationRules.map((r) => r.toJson()).toList(),
        'automationLogs':
            _automationLogs.take(80).map((l) => l.toJson()).toList(),
      };

  void _loadFromJsonMap(Map<String, dynamic> map) {
    _tasks
      ..clear()
      ..addAll(((map['tasks'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(TaskItem.fromJson));
    _projects
      ..clear()
      ..addAll(((map['projects'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(TaskProject.fromJson));
    _goals
      ..clear()
      ..addAll(((map['goals'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(TaskGoal.fromJson));
    _focusSessions
      ..clear()
      ..addAll(((map['focusSessions'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(FocusSession.fromJson));
    _automationRules
      ..clear()
      ..addAll(((map['automationRules'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(TaskAutomationRule.fromJson));
    _automationLogs
      ..clear()
      ..addAll(((map['automationLogs'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(AutomationExecutionLog.fromJson));
  }

  Future<void> _persistLocal({String? repoId, String? hfToken}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, jsonEncode(_toJsonMap()));
    } catch (_) {}
    notifyListeners();
    if (repoId != null &&
        repoId.trim().isNotEmpty &&
        hfToken != null &&
        hfToken.trim().isNotEmpty) {
      _cloudSyncDebounce?.cancel();
      _cloudSyncDebounce = Timer(const Duration(seconds: 2), () {
        unawaited(syncToCloud(repoId: repoId, hfToken: hfToken));
      });
    }
  }

  Future<bool> syncToCloud({
    required String repoId,
    required String hfToken,
  }) async {
    if (repoId.trim().isEmpty || hfToken.trim().isEmpty) return false;
    final ok = await HfService.uploadTextContent(
      repoId: repoId.trim(),
      token: hfToken.trim(),
      targetPath: cloudSyncPath,
      content: jsonEncode(_toJsonMap()),
      commitMessage: 'Sync CloudeX Task workspace',
    );
    if (ok) {
      _lastSyncedAt = DateTime.now();
      notifyListeners();
    }
    return ok;
  }

  Future<bool> restoreFromCloud({
    required String repoId,
    required String hfToken,
  }) async {
    if (repoId.trim().isEmpty || hfToken.trim().isEmpty) return false;
    final raw = await HfService.readTextFile(
      repoId: repoId.trim(),
      token: hfToken.trim(),
      path: cloudSyncPath,
    );
    if (raw == null || raw.trim().isEmpty) return false;
    _loadFromJsonMap(jsonDecode(raw) as Map<String, dynamic>);
    _lastSyncedAt = DateTime.now();
    await _persistLocal();
    return true;
  }

  // ---------------------------------------------------------------------------
  // Task CRUD, Dependencies, Recurrence, Automation & Archive
  // ---------------------------------------------------------------------------

  Future<TaskItem> addTask(
    TaskItem task, {
    String? repoId,
    String? hfToken,
  }) async {
    await ensureLoaded();
    _pushUndoSnapshot();
    final withHistory = task.copyWith(
      activityHistory: [
        TaskActivity(
          timestamp: DateTime.now(),
          actor: task.ownerId,
          summary: 'Created task "${task.title}"',
        ),
        ...task.activityHistory,
      ],
    );
    _tasks.insert(0, withHistory);
    _recalculateProjectProgress(task.projectId);
    await _persistLocal(repoId: repoId, hfToken: hfToken);
    return withHistory;
  }

  Future<void> updateTask(
    TaskItem updated, {
    String? actor,
    String? changeSummary,
    String? repoId,
    String? hfToken,
  }) async {
    await ensureLoaded();
    final idx = _tasks.indexWhere((t) => t.id == updated.id);
    if (idx < 0) return;
    _pushUndoSnapshot();
    final prev = _tasks[idx];

    final nextHistory = changeSummary != null
        ? [
            TaskActivity(
              timestamp: DateTime.now(),
              actor: actor ?? updated.ownerId,
              summary: changeSummary,
            ),
            ...updated.activityHistory,
          ]
        : updated.activityHistory;

    _tasks[idx] = updated.copyWith(
      activityHistory: nextHistory,
      updatedAt: DateTime.now(),
    );

    if (!prev.isCompleted && updated.isCompleted) {
      _runTaskCompletedAutomations(_tasks[idx]);
    }
    _recalculateProjectProgress(updated.projectId);
    if (prev.projectId != updated.projectId) {
      _recalculateProjectProgress(prev.projectId);
    }
    await _persistLocal(repoId: repoId, hfToken: hfToken);
  }

  Future<void> toggleTaskCompleted(
    String taskId, {
    String? repoId,
    String? hfToken,
  }) async {
    final idx = _tasks.indexWhere((t) => t.id == taskId);
    if (idx < 0) return;
    final t = _tasks[idx];
    final markingDone = !t.isCompleted;
    await updateTask(
      t.copyWith(
        status: markingDone ? TaskStatus.done : TaskStatus.todo,
        progressPercent: markingDone ? 100 : t.progressPercent,
      ),
      changeSummary: markingDone ? 'Marked completed' : 'Reopened task',
      repoId: repoId,
      hfToken: hfToken,
    );
  }

  Future<String?> addDependency({
    required String taskId,
    required String targetTaskId,
    required TaskDependencyType type,
  }) async {
    if (type == TaskDependencyType.dependsOn ||
        type == TaskDependencyType.parent) {
      final cycle = TaskDependencyEngine.wouldCreateCycle(
        allTasks: _tasks,
        sourceTaskId: taskId,
        targetTaskId: targetTaskId,
      );
      if (cycle) {
        return 'Circular dependency blocked: this link would create a loop.';
      }
    }
    final idx = _tasks.indexWhere((t) => t.id == taskId);
    if (idx < 0) return 'Task not found.';
    final t = _tasks[idx];
    if (t.dependencies
        .any((d) => d.targetTaskId == targetTaskId && d.type == type)) {
      return null;
    }
    await updateTask(
      t.copyWith(
        dependencies: [
          ...t.dependencies,
          TaskDependency(targetTaskId: targetTaskId, type: type),
        ],
      ),
      changeSummary: 'Added ${type.name} dependency',
    );
    return null;
  }

  Future<void> archiveTask(String taskId) async {
    final idx = _tasks.indexWhere((t) => t.id == taskId);
    if (idx < 0) return;
    await updateTask(
      _tasks[idx].copyWith(isArchived: true),
      changeSummary: 'Archived task',
    );
  }

  Future<void> softDeleteTask(String taskId) async {
    final idx = _tasks.indexWhere((t) => t.id == taskId);
    if (idx < 0) return;
    await updateTask(
      _tasks[idx].copyWith(isDeleted: true, deletedAt: DateTime.now()),
      changeSummary: 'Moved task to Trash',
    );
  }

  Future<void> restoreTask(String taskId) async {
    final idx = _tasks.indexWhere((t) => t.id == taskId);
    if (idx < 0) return;
    await updateTask(
      _tasks[idx].copyWith(isArchived: false, isDeleted: false),
      changeSummary: 'Restored task',
    );
  }

  Future<void> permanentlyDeleteTask(String taskId) async {
    _pushUndoSnapshot();
    _tasks.removeWhere((t) => t.id == taskId);
    await _persistLocal();
  }

  Future<TaskItem?> duplicateTask(String taskId) async {
    final idx = _tasks.indexWhere((t) => t.id == taskId);
    if (idx < 0) return null;
    final src = _tasks[idx];
    final now = DateTime.now();
    final copy = TaskItem(
      id: 'task_${now.microsecondsSinceEpoch}',
      title: '${src.title} (Copy)',
      description: src.description,
      priority: src.priority,
      status: TaskStatus.todo,
      category: src.category,
      tags: List<String>.from(src.tags),
      ownerId: src.ownerId,
      projectId: src.projectId,
      goalId: src.goalId,
      dueDate: src.dueDate,
      estimatedMinutes: src.estimatedMinutes,
      recurrence: src.recurrence,
      subtasks: src.subtasks
          .asMap()
          .entries
          .map((e) => TaskSubtask(
                id: 'sub_${now.microsecondsSinceEpoch}_${e.key}',
                title: e.value.title,
                completed: false,
              ))
          .toList(),
      createdAt: now,
      updatedAt: now,
    );
    return addTask(copy);
  }

  Future<void> organizeInboxTask(
    String taskId, {
    String? projectId,
    String? category,
    DateTime? dueDate,
  }) async {
    final idx = _tasks.indexWhere((t) => t.id == taskId);
    if (idx < 0) return;
    await updateTask(
      _tasks[idx].copyWith(
        isInbox: false,
        projectId: projectId,
        category: category,
        dueDate: dueDate,
      ),
      changeSummary: 'Organized from Inbox',
    );
  }

  // ---------------------------------------------------------------------------
  // Projects, Goals, Focus & Automations
  // ---------------------------------------------------------------------------

  Future<TaskProject> addProject(TaskProject project) async {
    await ensureLoaded();
    _pushUndoSnapshot();
    _projects.insert(0, project);
    await _persistLocal();
    return project;
  }

  Future<void> updateProject(TaskProject project) async {
    final idx = _projects.indexWhere((p) => p.id == project.id);
    if (idx < 0) return;
    _projects[idx] = project;
    await _persistLocal();
  }

  bool canUserEditProject(TaskProject project, String userId) {
    if (project.members.isEmpty) return true;
    final member =
        project.members.where((m) => m.userId == userId).firstOrNull;
    return member?.canEdit ?? false;
  }

  Future<TaskGoal> addGoal(TaskGoal goal) async {
    await ensureLoaded();
    _goals.insert(0, goal);
    await _persistLocal();
    return goal;
  }

  Future<void> toggleGoalMilestone(String goalId, String milestoneId) async {
    final idx = _goals.indexWhere((g) => g.id == goalId);
    if (idx < 0) return;
    final g = _goals[idx];
    final updatedMs = g.milestones
        .map((m) =>
            m.id == milestoneId ? m.copyWith(completed: !m.completed) : m)
        .toList();
    _goals[idx] = g.copyWith(milestones: updatedMs);
    await _persistLocal();
  }

  Future<void> recordFocusSession(FocusSession session) async {
    await ensureLoaded();
    _focusSessions.insert(0, session);
    if (!session.isBreak && session.taskId != null) {
      final idx = _tasks.indexWhere((t) => t.id == session.taskId);
      if (idx >= 0) {
        _tasks[idx] = _tasks[idx].copyWith(
          actualMinutes: _tasks[idx].actualMinutes + session.durationMinutes,
        );
      }
    }
    await _persistLocal();
  }

  Future<void> toggleAutomationRule(String ruleId, bool enabled) async {
    final idx = _automationRules.indexWhere((r) => r.id == ruleId);
    if (idx < 0) return;
    _automationRules[idx] = _automationRules[idx].copyWith(enabled: enabled);
    await _persistLocal();
  }

  void runOverdueAutomationCheck() {
    final rule = _automationRules
        .where((r) => r.triggerType == 'task_overdue' && r.enabled)
        .firstOrNull;
    if (rule == null) return;
    int escalated = 0;
    for (int i = 0; i < _tasks.length; i++) {
      final t = _tasks[i];
      if (t.isOverdue &&
          t.priority != TaskPriority.high &&
          t.priority != TaskPriority.urgent) {
        _tasks[i] = t.copyWith(priority: TaskPriority.high);
        escalated++;
      }
    }
    if (escalated > 0) {
      _automationLogs.insert(
        0,
        AutomationExecutionLog(
          timestamp: DateTime.now(),
          ruleName: rule.name,
          outcome: 'Escalated $escalated overdue task(s) to High priority.',
        ),
      );
      unawaited(_persistLocal());
    }
  }

  void _runTaskCompletedAutomations(TaskItem completedTask) {
    final progRule = _automationRules
        .where((r) => r.triggerType == 'task_completed' && r.enabled)
        .firstOrNull;
    if (progRule != null && completedTask.projectId != null) {
      _recalculateProjectProgress(completedTask.projectId);
      _automationLogs.insert(
        0,
        AutomationExecutionLog(
          timestamp: DateTime.now(),
          ruleName: progRule.name,
          outcome: 'Updated project progress after "${completedTask.title}".',
        ),
      );
    }

    final recRule = _automationRules
        .where((r) => r.triggerType == 'recurring_completed' && r.enabled)
        .firstOrNull;
    if (recRule != null && completedTask.recurrence.isRecurring) {
      final nextDue = TaskRecurrenceEngine.computeNextDueDate(
        completedTask,
        completedAt: DateTime.now(),
      );
      if (nextDue != null) {
        final nextTask = TaskItem(
          id: 'task_${DateTime.now().microsecondsSinceEpoch}',
          title: completedTask.title,
          description: completedTask.description,
          priority: completedTask.priority,
          status: TaskStatus.todo,
          dueDate: nextDue,
          estimatedMinutes: completedTask.estimatedMinutes,
          category: completedTask.category,
          tags: completedTask.tags,
          recurrence: completedTask.recurrence,
          ownerId: completedTask.ownerId,
          projectId: completedTask.projectId,
          goalId: completedTask.goalId,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );
        _tasks.insert(0, nextTask);
        _automationLogs.insert(
          0,
          AutomationExecutionLog(
            timestamp: DateTime.now(),
            ruleName: recRule.name,
            outcome:
                'Scheduled next occurrence of "${completedTask.title}" for ${nextDue.toIso8601String().split('T').first}.',
          ),
        );
      }
    }
  }

  void _recalculateProjectProgress(String? projectId) {
    if (projectId == null) return;
    final pIdx = _projects.indexWhere((p) => p.id == projectId);
    if (pIdx < 0) return;
    final pTasks =
        _tasks.where((t) => t.projectId == projectId && !t.isDeleted).toList();
    if (pTasks.isEmpty) return;
    final done = pTasks.where((t) => t.isCompleted).length;
    _projects[pIdx] = _projects[pIdx].copyWith(
      progressPercent: ((done / pTasks.length) * 100).round(),
    );
  }

  // ---------------------------------------------------------------------------
  // Controlled CloudeX Ecosystem Bridges (Respects Product Boundaries)
  // ---------------------------------------------------------------------------

  /// CloudeX Cloud Bridge: attaches a secure file reference (no duplication, blocks Vault files).
  Future<String?> attachCloudFileRef({
    required String taskId,
    required CloudFile file,
  }) async {
    if (file.isVault || file.path.toLowerCase().startsWith('vault/')) {
      return 'Private Vault files cannot be linked directly to tasks.';
    }
    final idx = _tasks.indexWhere((t) => t.id == taskId);
    if (idx < 0) return 'Task not found.';
    final t = _tasks[idx];
    final ref = TaskAttachmentRef(
      id: 'att_${DateTime.now().microsecondsSinceEpoch}',
      cloudFileId: file.id,
      filename: file.filename,
      cloudPath: file.path,
      mimeType: file.mimeType,
      linkedAt: DateTime.now(),
    );
    await updateTask(
      t.copyWith(attachments: [...t.attachments, ref]),
      changeSummary: 'Linked Cloud file "${file.filename}"',
    );
    return null;
  }

  /// Cloudearn Bridge: creates a personal study follow-up task without touching Cloudearn XP/academic data.
  Future<TaskItem> createTaskFromCloudearnActivity({
    required String title,
    required String courseCode,
    required String ownerId,
    DateTime? dueDate,
  }) {
    final now = DateTime.now();
    return addTask(TaskItem(
      id: 'task_learn_${now.microsecondsSinceEpoch}',
      title: title,
      description: 'Personal productivity task linked from Cloudearn ($courseCode).',
      category: 'Study Follow-up',
      tags: [courseCode, 'cloudearn'],
      dueDate: dueDate,
      ownerId: ownerId,
      sourceProduct: 'cloudearn',
      sourceRefId: courseCode,
      isInbox: true,
      createdAt: now,
      updatedAt: now,
    ));
  }

  /// Cloudhat Bridge: converts an authorized message into an inbox task.
  Future<TaskItem> createTaskFromCloudhatMessage({
    required String messageText,
    required String threadId,
    required String senderName,
    required String ownerId,
  }) {
    final now = DateTime.now();
    final cleanTitle = messageText.trim().length > 72
        ? '${messageText.trim().substring(0, 72)}...'
        : messageText.trim();
    return addTask(TaskItem(
      id: 'task_chat_${now.microsecondsSinceEpoch}',
      title: cleanTitle.isEmpty ? 'Follow up with $senderName' : cleanTitle,
      description: 'Captured from Cloudhat message by $senderName:\n$messageText',
      category: 'Messages',
      tags: const ['cloudhat'],
      ownerId: ownerId,
      sourceProduct: 'cloudhat',
      sourceRefId: threadId,
      isInbox: true,
      createdAt: now,
      updatedAt: now,
    ));
  }
}
