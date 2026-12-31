import 'package:cloudex_ai_core/cloudex_ai_core.dart';
import '../../services/cloudex_ai_hub.dart';
import '../models/task_models.dart';

/// Draft proposal produced by CloudeX AI Core for CloudeX Task.
/// Always clearly distinguished from confirmed user data and requires explicit
/// user approval before mutating any tasks or schedules.
class AiTaskProposal {
  final String proposalType; // create_tasks | auto_project | plan_day | reschedule_overdue | breakdown | risk_report
  final String summary;
  final String providerUsed;
  final String modelUsed;
  final String routingReason;
  final TaskProject? draftProject;
  final List<TaskItem> draftTasks;
  final Map<String, DateTime> proposedDueDateUpdates;
  final String? narrativeAnalysis;

  const AiTaskProposal({
    required this.proposalType,
    required this.summary,
    required this.providerUsed,
    required this.modelUsed,
    required this.routingReason,
    this.draftProject,
    this.draftTasks = const [],
    this.proposedDueDateUpdates = const {},
    this.narrativeAnalysis,
  });
}

/// CloudeX Task AI Assistant.
/// Consumes ONLY the shared [CloudexAiCore] SDK via [CloudexAiHub] and NEVER
/// implements provider-specific HTTP calls or API key management.
class TaskAiAssistant {
  static const String productId = 'cloudex_task';

  final CloudexAiCore _ai;

  TaskAiAssistant({CloudexAiCore? aiCore})
      : _ai = aiCore ?? CloudexAiHub.instance.core;

  TaskPriority _parsePriority(String? raw) {
    switch ((raw ?? '').toLowerCase().trim()) {
      case 'urgent':
        return TaskPriority.urgent;
      case 'high':
        return TaskPriority.high;
      case 'low':
        return TaskPriority.low;
      default:
        return TaskPriority.medium;
    }
  }

  List<TaskSubtask> _parseSubtasks(dynamic raw, DateTime now, int taskIdx) {
    if (raw is! List) return const [];
    final list = <TaskSubtask>[];
    for (int j = 0; j < raw.length; j++) {
      final entry = raw[j];
      final title = entry is Map
          ? (entry['title'] ?? '').toString().trim()
          : entry.toString().trim();
      if (title.isEmpty) continue;
      list.add(TaskSubtask(
        id: 'ai_sub_${now.microsecondsSinceEpoch}_${taskIdx}_$j',
        title: title,
      ));
    }
    return list;
  }

  /// Natural-language task creation or meeting-notes-to-tasks conversion.
  Future<AiTaskProposal> draftTasksFromNaturalLanguage({
    required String input,
    required String ownerId,
    String? projectId,
  }) async {
    final res = await _ai.generateStructuredData(
      productId: productId,
      taskId: 'nl_task_capture',
      prompt:
          'Convert the following notes or request into actionable tasks with optional short subtasks:\n$input',
      schemaHint:
          '{"summary":"string","tasks":[{"title":"string","description":"string","priority":"low|medium|high|urgent","estimatedMinutes":30,"category":"string","dueInDays":2,"subtasks":["step 1","step 2"]}]}',
      quality: AiQualityTier.balanced,
    );

    final now = DateTime.now();
    final data = res.structuredData ?? const <String, dynamic>{};
    final rawTasks = (data['tasks'] as List?) ?? const [];
    final drafts = <TaskItem>[];

    for (int i = 0; i < rawTasks.length; i++) {
      final item = rawTasks[i];
      if (item is! Map) continue;
      final title = (item['title'] ?? '').toString().trim();
      if (title.isEmpty) continue;
      final dueDays = (item['dueInDays'] as num?)?.toInt();
      drafts.add(TaskItem(
        id: 'ai_draft_${now.microsecondsSinceEpoch}_$i',
        title: title,
        description: (item['description'] ?? '').toString().trim(),
        priority: _parsePriority(item['priority']?.toString()),
        estimatedMinutes:
            ((item['estimatedMinutes'] as num?)?.toInt() ?? 30).clamp(5, 480),
        category: (item['category'] ?? 'AI Planned').toString().trim(),
        dueDate: dueDays != null ? now.add(Duration(days: dueDays)) : null,
        subtasks: _parseSubtasks(item['subtasks'], now, i),
        ownerId: ownerId,
        projectId: projectId,
        sourceProduct: 'cloudex_ai_core',
        createdAt: now,
        updatedAt: now,
      ));
    }

    return AiTaskProposal(
      proposalType: 'create_tasks',
      summary: (data['summary'] ?? 'Proposed ${drafts.length} task(s) for review')
          .toString(),
      providerUsed: res.providerId,
      modelUsed: res.modelId,
      routingReason: res.routingReason,
      draftTasks: drafts,
      narrativeAnalysis: drafts.isEmpty ? res.text : null,
    );
  }

  /// Auto-Project Builder: turns 1 high-level goal into a structured Project +
  /// 4-6 sequenced tasks with subtasks and staggered deadlines.
  Future<AiTaskProposal> createAutoProjectWithSubtasks({
    required String goal,
    required String ownerId,
  }) async {
    final res = await _ai.generateStructuredData(
      productId: productId,
      taskId: 'auto_project_builder',
      prompt:
          'Create a complete actionable project plan with 4 to 6 sequenced tasks (each with 2-4 concrete subtasks and staggered dueInDays) for this goal:\n$goal',
      schemaHint:
          '{"projectName":"string","projectDescription":"string","deadlineInDays":14,"summary":"string","tasks":[{"title":"string","description":"string","priority":"low|medium|high|urgent","estimatedMinutes":45,"category":"string","dueInDays":2,"subtasks":["step 1","step 2"]}]}',
      quality: AiQualityTier.balanced,
    );

    final now = DateTime.now();
    final data = res.structuredData ?? const <String, dynamic>{};
    final projectId = 'proj_ai_${now.microsecondsSinceEpoch}';
    final deadlineDays = (data['deadlineInDays'] as num?)?.toInt() ?? 14;
    final project = TaskProject(
      id: projectId,
      name: (data['projectName'] ?? goal).toString().trim(),
      description: (data['projectDescription'] ?? '').toString().trim(),
      colorValue: 0xFF6366F1,
      deadline: now.add(Duration(days: deadlineDays.clamp(1, 365))),
      createdAt: now,
    );

    final rawTasks = (data['tasks'] as List?) ?? const [];
    final drafts = <TaskItem>[];
    for (int i = 0; i < rawTasks.length; i++) {
      final item = rawTasks[i];
      if (item is! Map) continue;
      final title = (item['title'] ?? '').toString().trim();
      if (title.isEmpty) continue;
      final dueDays = (item['dueInDays'] as num?)?.toInt() ?? (i + 1) * 2;
      drafts.add(TaskItem(
        id: 'ai_proj_task_${now.microsecondsSinceEpoch}_$i',
        title: title,
        description: (item['description'] ?? '').toString().trim(),
        priority: _parsePriority(item['priority']?.toString()),
        estimatedMinutes:
            ((item['estimatedMinutes'] as num?)?.toInt() ?? 45).clamp(10, 480),
        category: (item['category'] ?? project.name).toString().trim(),
        dueDate: now.add(Duration(days: dueDays.clamp(0, 365))),
        subtasks: _parseSubtasks(item['subtasks'], now, i),
        ownerId: ownerId,
        projectId: projectId,
        sourceProduct: 'cloudex_ai_core',
        createdAt: now,
        updatedAt: now,
      ));
    }

    return AiTaskProposal(
      proposalType: 'auto_project',
      summary: (data['summary'] ??
              'Project "${project.name}" with ${drafts.length} task(s)')
          .toString(),
      providerUsed: res.providerId,
      modelUsed: res.modelId,
      routingReason: res.routingReason,
      draftProject: drafts.isNotEmpty ? project : null,
      draftTasks: drafts,
      narrativeAnalysis: drafts.isEmpty ? res.text : null,
    );
  }

  /// Generates 3 to 6 concrete subtasks directly for an existing task.
  Future<List<TaskSubtask>> generateSubtasksForTask({
    required TaskItem task,
  }) async {
    final res = await _ai.generateStructuredData(
      productId: productId,
      taskId: 'task_subtask_breakdown',
      prompt:
          'Break down this task into 3 to 6 concise, actionable subtasks:\nTitle: ${task.title}\nDescription: ${task.description}',
      schemaHint: '{"subtasks":["subtask 1","subtask 2","subtask 3"]}',
      quality: AiQualityTier.efficient,
    );
    final now = DateTime.now();
    final data = res.structuredData ?? const <String, dynamic>{};
    final subs = _parseSubtasks(data['subtasks'], now, 0);
    if (subs.isNotEmpty) return subs;

    // Fallback: parse numbered/bulleted lines if model returned plain text
    final lines = res.text
        .split('\n')
        .map((l) => l.replaceFirst(RegExp(r'^\s*[-*•\d.)]+\s*'), '').trim())
        .where((l) => l.length >= 3 && l.length <= 120)
        .take(6)
        .toList();
    return [
      for (int i = 0; i < lines.length; i++)
        TaskSubtask(
          id: 'ai_sub_${now.microsecondsSinceEpoch}_$i',
          title: lines[i],
        ),
    ];
  }

  /// AI Plan My Day: builds a realistic time-blocked daily schedule from active tasks.
  Future<AiTaskProposal> planMyDay({
    required List<TaskItem> activeTasks,
  }) async {
    final now = DateTime.now();
    final compact = activeTasks.take(25).map((t) {
      final due = t.dueDate?.toIso8601String().split('T').first ?? 'no due date';
      final overdueTag = t.isOverdue ? ' [OVERDUE]' : '';
      return '- [${t.priority.name.toUpperCase()}]$overdueTag ${t.title} (est=${t.estimatedMinutes}m, due=$due)';
    }).join('\n');

    final res = await _ai.reason(
      productId: productId,
      taskId: 'plan_my_day',
      systemPrompt:
          'You are an executive productivity coach. Build a realistic, energy-aware time-blocked schedule for today starting from the current hour (${now.hour}:00). Highlight the Top 3 Must-Do tasks first, group quick wins together, and include short breaks. Keep it crisp and scannable.',
      prompt: activeTasks.isEmpty
          ? 'The user has no active tasks yet. Give a concise 3-step template for planning a high-focus day.'
          : 'Plan today for these active tasks:\n$compact',
    );

    return AiTaskProposal(
      proposalType: 'plan_day',
      summary: 'AI Time-Blocked Plan for Today',
      providerUsed: res.providerId,
      modelUsed: res.modelId,
      routingReason: res.routingReason,
      narrativeAnalysis: res.text,
    );
  }

  /// AI Reschedule Overdue: spreads overdue tasks across realistic upcoming days.
  Future<AiTaskProposal> rescheduleOverdueTasks({
    required List<TaskItem> overdueTasks,
  }) async {
    if (overdueTasks.isEmpty) {
      return const AiTaskProposal(
        proposalType: 'reschedule_overdue',
        summary: 'No overdue tasks to reschedule',
        providerUsed: 'local',
        modelUsed: 'none',
        routingReason: 'Zero overdue tasks',
        narrativeAnalysis: 'All your active tasks are currently on schedule.',
      );
    }

    final compact = overdueTasks.take(15).map((t) {
      return '- id="${t.id}" | [${t.priority.name}] ${t.title} (est=${t.estimatedMinutes}m)';
    }).join('\n');

    final res = await _ai.generateStructuredData(
      productId: productId,
      taskId: 'reschedule_overdue',
      prompt:
          'Spread these overdue tasks realistically across the next 1 to 7 days based on priority and duration. Return exact task IDs with daysFromToday (0=today, 1=tomorrow, etc.):\n$compact',
      schemaHint:
          '{"summary":"string","updates":[{"taskId":"string","daysFromToday":1,"reason":"string"}]}',
      quality: AiQualityTier.efficient,
    );

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day, 18, 0);
    final data = res.structuredData ?? const <String, dynamic>{};
    final rawUpdates = (data['updates'] as List?) ?? const [];
    final validIds = {for (final t in overdueTasks) t.id};
    final updates = <String, DateTime>{};
    final reasons = <String>[];

    for (final item in rawUpdates) {
      if (item is! Map) continue;
      final id = (item['taskId'] ?? '').toString().trim();
      if (!validIds.contains(id)) continue;
      final days = ((item['daysFromToday'] as num?)?.toInt() ?? 1).clamp(0, 14);
      final targetDate = today.add(Duration(days: days));
      updates[id] = targetDate;
      final taskTitle = overdueTasks.firstWhere((t) => t.id == id).title;
      final reason = (item['reason'] ?? '').toString().trim();
      final dayLabel = days == 0
          ? 'Today'
          : (days == 1 ? 'Tomorrow' : 'In $days days');
      reasons.add('• $taskTitle → $dayLabel${reason.isNotEmpty ? ' ($reason)' : ''}');
    }

    return AiTaskProposal(
      proposalType: 'reschedule_overdue',
      summary: (data['summary'] ??
              'Reschedule ${updates.length} overdue task(s)')
          .toString(),
      providerUsed: res.providerId,
      modelUsed: res.modelId,
      routingReason: res.routingReason,
      proposedDueDateUpdates: updates,
      narrativeAnalysis: reasons.isNotEmpty ? reasons.join('\n') : res.text,
    );
  }

  /// Breaks down a complex goal or task into sequenced subtasks.
  Future<AiTaskProposal> breakdownTask({
    required TaskItem task,
    required String ownerId,
  }) async {
    return draftTasksFromNaturalLanguage(
      input:
          'Break down this task into 3 to 6 concrete subtasks:\nTitle: ${task.title}\nDescription: ${task.description}',
      ownerId: ownerId,
      projectId: task.projectId,
    );
  }

  /// Analyzes current workload, deadline risks, and schedule recommendations.
  Future<AiTaskProposal> analyzeWorkloadAndRisks({
    required List<TaskItem> activeTasks,
  }) async {
    final compact = activeTasks.take(25).map((t) {
      final due = t.dueDate?.toIso8601String().split('T').first ?? 'no due date';
      return '- [${t.priority.name}] ${t.title} (status=${t.status.name}, due=$due, est=${t.estimatedMinutes}m)';
    }).join('\n');

    final res = await _ai.reason(
      productId: productId,
      taskId: 'workload_risk_analysis',
      systemPrompt:
          'You are a concise project planning assistant. Identify deadline risks, priority order, and concrete schedule suggestions. Never fabricate metrics.',
      prompt: 'Analyze these active tasks:\n$compact',
    );

    return AiTaskProposal(
      proposalType: 'risk_report',
      summary: 'Deadline Risk & Workload Analysis',
      providerUsed: res.providerId,
      modelUsed: res.modelId,
      routingReason: res.routingReason,
      narrativeAnalysis: res.text,
    );
  }
}
