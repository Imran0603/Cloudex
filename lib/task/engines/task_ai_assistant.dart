import 'package:cloudex_ai_core/cloudex_ai_core.dart';
import '../../services/cloudex_ai_hub.dart';
import '../models/task_models.dart';

/// Draft proposal produced by CloudeX AI Core for CloudeX Task.
/// Always clearly distinguished from confirmed user data and requires explicit
/// user approval before mutating any tasks or schedules.
class AiTaskProposal {
  final String proposalType; // create_tasks | breakdown | schedule_advice | risk_report
  final String summary;
  final String providerUsed;
  final String modelUsed;
  final String routingReason;
  final List<TaskItem> draftTasks;
  final String? narrativeAnalysis;

  const AiTaskProposal({
    required this.proposalType,
    required this.summary,
    required this.providerUsed,
    required this.modelUsed,
    required this.routingReason,
    this.draftTasks = const [],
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
          'Convert the following notes or request into actionable tasks:\n$input',
      schemaHint:
          '{"summary":"string","tasks":[{"title":"string","description":"string","priority":"low|medium|high|urgent","estimatedMinutes":30,"category":"string","dueInDays":2}]}',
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
