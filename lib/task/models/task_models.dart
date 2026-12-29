/// Data models for CloudeX Task (Personal Productivity & Project Management).
/// Kept completely independent from Cloudearn academic models.

enum TaskPriority { low, medium, high, urgent }

enum TaskStatus { todo, inProgress, review, blocked, done }

enum TaskDependencyType { dependsOn, blocks, parent, child, related }

enum RecurrenceFrequency {
  none,
  daily,
  weekly,
  monthly,
  yearly,
  selectedWeekdays,
  customDays,
  onCompletion,
}

enum ProjectRole { owner, editor, viewer }

class TaskSubtask {
  final String id;
  final String title;
  final bool completed;

  const TaskSubtask({
    required this.id,
    required this.title,
    this.completed = false,
  });

  TaskSubtask copyWith({String? title, bool? completed}) => TaskSubtask(
        id: id,
        title: title ?? this.title,
        completed: completed ?? this.completed,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'completed': completed,
      };

  factory TaskSubtask.fromJson(Map<String, dynamic> j) => TaskSubtask(
        id: (j['id'] ?? '').toString(),
        title: (j['title'] ?? '').toString(),
        completed: j['completed'] == true,
      );
}

/// Secure file reference linking a CloudeX Cloud file without duplicating it.
class TaskAttachmentRef {
  final String id;
  final String cloudFileId;
  final String filename;
  final String cloudPath;
  final String mimeType;
  final DateTime linkedAt;

  const TaskAttachmentRef({
    required this.id,
    required this.cloudFileId,
    required this.filename,
    required this.cloudPath,
    required this.mimeType,
    required this.linkedAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'cloudFileId': cloudFileId,
        'filename': filename,
        'cloudPath': cloudPath,
        'mimeType': mimeType,
        'linkedAt': linkedAt.toIso8601String(),
      };

  factory TaskAttachmentRef.fromJson(Map<String, dynamic> j) =>
      TaskAttachmentRef(
        id: (j['id'] ?? '').toString(),
        cloudFileId: (j['cloudFileId'] ?? '').toString(),
        filename: (j['filename'] ?? '').toString(),
        cloudPath: (j['cloudPath'] ?? '').toString(),
        mimeType: (j['mimeType'] ?? 'application/octet-stream').toString(),
        linkedAt: DateTime.tryParse((j['linkedAt'] ?? '').toString()) ??
            DateTime.now(),
      );
}

class TaskComment {
  final String id;
  final String authorId;
  final String authorName;
  final String body;
  final List<String> mentions;
  final DateTime createdAt;

  const TaskComment({
    required this.id,
    required this.authorId,
    required this.authorName,
    required this.body,
    this.mentions = const [],
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'authorId': authorId,
        'authorName': authorName,
        'body': body,
        'mentions': mentions,
        'createdAt': createdAt.toIso8601String(),
      };

  factory TaskComment.fromJson(Map<String, dynamic> j) => TaskComment(
        id: (j['id'] ?? '').toString(),
        authorId: (j['authorId'] ?? '').toString(),
        authorName: (j['authorName'] ?? '').toString(),
        body: (j['body'] ?? '').toString(),
        mentions: ((j['mentions'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList(),
        createdAt: DateTime.tryParse((j['createdAt'] ?? '').toString()) ??
            DateTime.now(),
      );
}

class TaskActivity {
  final DateTime timestamp;
  final String actor;
  final String summary;

  const TaskActivity({
    required this.timestamp,
    required this.actor,
    required this.summary,
  });

  Map<String, dynamic> toJson() => {
        'timestamp': timestamp.toIso8601String(),
        'actor': actor,
        'summary': summary,
      };

  factory TaskActivity.fromJson(Map<String, dynamic> j) => TaskActivity(
        timestamp: DateTime.tryParse((j['timestamp'] ?? '').toString()) ??
            DateTime.now(),
        actor: (j['actor'] ?? 'User').toString(),
        summary: (j['summary'] ?? '').toString(),
      );
}

class TaskDependency {
  final String targetTaskId;
  final TaskDependencyType type;

  const TaskDependency({
    required this.targetTaskId,
    required this.type,
  });

  Map<String, dynamic> toJson() => {
        'targetTaskId': targetTaskId,
        'type': type.name,
      };

  factory TaskDependency.fromJson(Map<String, dynamic> j) => TaskDependency(
        targetTaskId: (j['targetTaskId'] ?? '').toString(),
        type: TaskDependencyType.values.firstWhere(
          (t) => t.name == j['type'],
          orElse: () => TaskDependencyType.dependsOn,
        ),
      );
}

class TaskRecurrence {
  final RecurrenceFrequency frequency;
  final int interval;
  final List<int> weekdays; // 1=Mon .. 7=Sun
  final DateTime? endDate;
  final bool completionBased;

  const TaskRecurrence({
    this.frequency = RecurrenceFrequency.none,
    this.interval = 1,
    this.weekdays = const [],
    this.endDate,
    this.completionBased = false,
  });

  bool get isRecurring => frequency != RecurrenceFrequency.none;

  Map<String, dynamic> toJson() => {
        'frequency': frequency.name,
        'interval': interval,
        'weekdays': weekdays,
        if (endDate != null) 'endDate': endDate!.toIso8601String(),
        'completionBased': completionBased,
      };

  factory TaskRecurrence.fromJson(Map<String, dynamic> j) => TaskRecurrence(
        frequency: RecurrenceFrequency.values.firstWhere(
          (f) => f.name == j['frequency'],
          orElse: () => RecurrenceFrequency.none,
        ),
        interval: ((j['interval'] as num?)?.toInt() ?? 1).clamp(1, 365),
        weekdays: ((j['weekdays'] as List?) ?? const [])
            .whereType<num>()
            .map((e) => e.toInt())
            .toList(),
        endDate: j['endDate'] != null
            ? DateTime.tryParse(j['endDate'].toString())
            : null,
        completionBased: j['completionBased'] == true,
      );
}

class TaskItem {
  final String id;
  final String title;
  final String description;
  final TaskPriority priority;
  final TaskStatus status;
  final DateTime? startDate;
  final DateTime? dueDate;
  final int estimatedMinutes;
  final int actualMinutes;
  final int progressPercent; // 0..100
  final String category;
  final List<String> tags;
  final List<TaskSubtask> subtasks;
  final List<TaskAttachmentRef> attachments;
  final DateTime? reminderAt;
  final TaskRecurrence recurrence;
  final Map<String, String> customFields;
  final List<TaskComment> comments;
  final List<TaskActivity> activityHistory;
  final String ownerId;
  final String? assigneeId;
  final String? projectId;
  final String? goalId;
  final String? milestoneId;
  final List<TaskDependency> dependencies;
  final String? sourceProduct; // cloud | cloudearn | cloudhat | task
  final String? sourceRefId;
  final bool isInbox;
  final bool isArchived;
  final bool isDeleted;
  final DateTime? deletedAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  const TaskItem({
    required this.id,
    required this.title,
    this.description = '',
    this.priority = TaskPriority.medium,
    this.status = TaskStatus.todo,
    this.startDate,
    this.dueDate,
    this.estimatedMinutes = 30,
    this.actualMinutes = 0,
    this.progressPercent = 0,
    this.category = 'General',
    this.tags = const [],
    this.subtasks = const [],
    this.attachments = const [],
    this.reminderAt,
    this.recurrence = const TaskRecurrence(),
    this.customFields = const {},
    this.comments = const [],
    this.activityHistory = const [],
    required this.ownerId,
    this.assigneeId,
    this.projectId,
    this.goalId,
    this.milestoneId,
    this.dependencies = const [],
    this.sourceProduct,
    this.sourceRefId,
    this.isInbox = false,
    this.isArchived = false,
    this.isDeleted = false,
    this.deletedAt,
    required this.createdAt,
    required this.updatedAt,
  });

  bool get isCompleted => status == TaskStatus.done;

  bool get isOverdue =>
      !isCompleted &&
      !isArchived &&
      !isDeleted &&
      dueDate != null &&
      dueDate!.isBefore(DateTime.now());

  TaskItem copyWith({
    String? title,
    String? description,
    TaskPriority? priority,
    TaskStatus? status,
    DateTime? startDate,
    DateTime? dueDate,
    bool clearDueDate = false,
    int? estimatedMinutes,
    int? actualMinutes,
    int? progressPercent,
    String? category,
    List<String>? tags,
    List<TaskSubtask>? subtasks,
    List<TaskAttachmentRef>? attachments,
    DateTime? reminderAt,
    TaskRecurrence? recurrence,
    Map<String, String>? customFields,
    List<TaskComment>? comments,
    List<TaskActivity>? activityHistory,
    String? assigneeId,
    String? projectId,
    bool clearProject = false,
    String? goalId,
    String? milestoneId,
    List<TaskDependency>? dependencies,
    bool? isInbox,
    bool? isArchived,
    bool? isDeleted,
    DateTime? deletedAt,
    DateTime? updatedAt,
  }) {
    return TaskItem(
      id: id,
      title: title ?? this.title,
      description: description ?? this.description,
      priority: priority ?? this.priority,
      status: status ?? this.status,
      startDate: startDate ?? this.startDate,
      dueDate: clearDueDate ? null : (dueDate ?? this.dueDate),
      estimatedMinutes: estimatedMinutes ?? this.estimatedMinutes,
      actualMinutes: actualMinutes ?? this.actualMinutes,
      progressPercent: (progressPercent ?? this.progressPercent).clamp(0, 100),
      category: category ?? this.category,
      tags: tags ?? this.tags,
      subtasks: subtasks ?? this.subtasks,
      attachments: attachments ?? this.attachments,
      reminderAt: reminderAt ?? this.reminderAt,
      recurrence: recurrence ?? this.recurrence,
      customFields: customFields ?? this.customFields,
      comments: comments ?? this.comments,
      activityHistory: activityHistory ?? this.activityHistory,
      ownerId: ownerId,
      assigneeId: assigneeId ?? this.assigneeId,
      projectId: clearProject ? null : (projectId ?? this.projectId),
      goalId: goalId ?? this.goalId,
      milestoneId: milestoneId ?? this.milestoneId,
      dependencies: dependencies ?? this.dependencies,
      sourceProduct: sourceProduct,
      sourceRefId: sourceRefId,
      isInbox: isInbox ?? this.isInbox,
      isArchived: isArchived ?? this.isArchived,
      isDeleted: isDeleted ?? this.isDeleted,
      deletedAt: deletedAt ?? this.deletedAt,
      createdAt: createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'description': description,
        'priority': priority.name,
        'status': status.name,
        if (startDate != null) 'startDate': startDate!.toIso8601String(),
        if (dueDate != null) 'dueDate': dueDate!.toIso8601String(),
        'estimatedMinutes': estimatedMinutes,
        'actualMinutes': actualMinutes,
        'progressPercent': progressPercent,
        'category': category,
        'tags': tags,
        'subtasks': subtasks.map((s) => s.toJson()).toList(),
        'attachments': attachments.map((a) => a.toJson()).toList(),
        if (reminderAt != null) 'reminderAt': reminderAt!.toIso8601String(),
        'recurrence': recurrence.toJson(),
        'customFields': customFields,
        'comments': comments.map((c) => c.toJson()).toList(),
        'activityHistory': activityHistory.take(40).map((a) => a.toJson()).toList(),
        'ownerId': ownerId,
        if (assigneeId != null) 'assigneeId': assigneeId,
        if (projectId != null) 'projectId': projectId,
        if (goalId != null) 'goalId': goalId,
        if (milestoneId != null) 'milestoneId': milestoneId,
        'dependencies': dependencies.map((d) => d.toJson()).toList(),
        if (sourceProduct != null) 'sourceProduct': sourceProduct,
        if (sourceRefId != null) 'sourceRefId': sourceRefId,
        'isInbox': isInbox,
        'isArchived': isArchived,
        'isDeleted': isDeleted,
        if (deletedAt != null) 'deletedAt': deletedAt!.toIso8601String(),
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory TaskItem.fromJson(Map<String, dynamic> j) => TaskItem(
        id: (j['id'] ?? '').toString(),
        title: (j['title'] ?? '').toString(),
        description: (j['description'] ?? '').toString(),
        priority: TaskPriority.values.firstWhere(
          (p) => p.name == j['priority'],
          orElse: () => TaskPriority.medium,
        ),
        status: TaskStatus.values.firstWhere(
          (s) => s.name == j['status'],
          orElse: () => TaskStatus.todo,
        ),
        startDate: j['startDate'] != null
            ? DateTime.tryParse(j['startDate'].toString())
            : null,
        dueDate: j['dueDate'] != null
            ? DateTime.tryParse(j['dueDate'].toString())
            : null,
        estimatedMinutes: (j['estimatedMinutes'] as num?)?.toInt() ?? 30,
        actualMinutes: (j['actualMinutes'] as num?)?.toInt() ?? 0,
        progressPercent: (j['progressPercent'] as num?)?.toInt() ?? 0,
        category: (j['category'] ?? 'General').toString(),
        tags: ((j['tags'] as List?) ?? const []).map((e) => e.toString()).toList(),
        subtasks: ((j['subtasks'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(TaskSubtask.fromJson)
            .toList(),
        attachments: ((j['attachments'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(TaskAttachmentRef.fromJson)
            .toList(),
        reminderAt: j['reminderAt'] != null
            ? DateTime.tryParse(j['reminderAt'].toString())
            : null,
        recurrence: j['recurrence'] is Map<String, dynamic>
            ? TaskRecurrence.fromJson(j['recurrence'] as Map<String, dynamic>)
            : const TaskRecurrence(),
        customFields: (j['customFields'] is Map)
            ? (j['customFields'] as Map)
                .map((k, v) => MapEntry(k.toString(), v.toString()))
            : const {},
        comments: ((j['comments'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(TaskComment.fromJson)
            .toList(),
        activityHistory: ((j['activityHistory'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(TaskActivity.fromJson)
            .toList(),
        ownerId: (j['ownerId'] ?? 'local').toString(),
        assigneeId: j['assigneeId']?.toString(),
        projectId: j['projectId']?.toString(),
        goalId: j['goalId']?.toString(),
        milestoneId: j['milestoneId']?.toString(),
        dependencies: ((j['dependencies'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(TaskDependency.fromJson)
            .toList(),
        sourceProduct: j['sourceProduct']?.toString(),
        sourceRefId: j['sourceRefId']?.toString(),
        isInbox: j['isInbox'] == true,
        isArchived: j['isArchived'] == true,
        isDeleted: j['isDeleted'] == true,
        deletedAt: j['deletedAt'] != null
            ? DateTime.tryParse(j['deletedAt'].toString())
            : null,
        createdAt: DateTime.tryParse((j['createdAt'] ?? '').toString()) ??
            DateTime.now(),
        updatedAt: DateTime.tryParse((j['updatedAt'] ?? '').toString()) ??
            DateTime.now(),
      );
}

class ProjectMember {
  final String userId;
  final String displayName;
  final ProjectRole role;

  const ProjectMember({
    required this.userId,
    required this.displayName,
    required this.role,
  });

  bool get canEdit => role == ProjectRole.owner || role == ProjectRole.editor;

  Map<String, dynamic> toJson() => {
        'userId': userId,
        'displayName': displayName,
        'role': role.name,
      };

  factory ProjectMember.fromJson(Map<String, dynamic> j) => ProjectMember(
        userId: (j['userId'] ?? '').toString(),
        displayName: (j['displayName'] ?? '').toString(),
        role: ProjectRole.values.firstWhere(
          (r) => r.name == j['role'],
          orElse: () => ProjectRole.viewer,
        ),
      );
}

class TaskMilestone {
  final String id;
  final String title;
  final DateTime? targetDate;
  final bool completed;

  const TaskMilestone({
    required this.id,
    required this.title,
    this.targetDate,
    this.completed = false,
  });

  TaskMilestone copyWith({String? title, DateTime? targetDate, bool? completed}) =>
      TaskMilestone(
        id: id,
        title: title ?? this.title,
        targetDate: targetDate ?? this.targetDate,
        completed: completed ?? this.completed,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        if (targetDate != null) 'targetDate': targetDate!.toIso8601String(),
        'completed': completed,
      };

  factory TaskMilestone.fromJson(Map<String, dynamic> j) => TaskMilestone(
        id: (j['id'] ?? '').toString(),
        title: (j['title'] ?? '').toString(),
        targetDate: j['targetDate'] != null
            ? DateTime.tryParse(j['targetDate'].toString())
            : null,
        completed: j['completed'] == true,
      );
}

class TaskProject {
  final String id;
  final String name;
  final String description;
  final int colorValue;
  final List<ProjectMember> members;
  final List<TaskMilestone> milestones;
  final DateTime? deadline;
  final double? budgetUsd;
  final int progressPercent;
  final String? templateName;
  final bool isArchived;
  final DateTime createdAt;

  const TaskProject({
    required this.id,
    required this.name,
    this.description = '',
    this.colorValue = 0xFF3B82F6,
    this.members = const [],
    this.milestones = const [],
    this.deadline,
    this.budgetUsd,
    this.progressPercent = 0,
    this.templateName,
    this.isArchived = false,
    required this.createdAt,
  });

  TaskProject copyWith({
    String? name,
    String? description,
    int? colorValue,
    List<ProjectMember>? members,
    List<TaskMilestone>? milestones,
    DateTime? deadline,
    double? budgetUsd,
    int? progressPercent,
    bool? isArchived,
  }) =>
      TaskProject(
        id: id,
        name: name ?? this.name,
        description: description ?? this.description,
        colorValue: colorValue ?? this.colorValue,
        members: members ?? this.members,
        milestones: milestones ?? this.milestones,
        deadline: deadline ?? this.deadline,
        budgetUsd: budgetUsd ?? this.budgetUsd,
        progressPercent: (progressPercent ?? this.progressPercent).clamp(0, 100),
        templateName: templateName,
        isArchived: isArchived ?? this.isArchived,
        createdAt: createdAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'description': description,
        'colorValue': colorValue,
        'members': members.map((m) => m.toJson()).toList(),
        'milestones': milestones.map((m) => m.toJson()).toList(),
        if (deadline != null) 'deadline': deadline!.toIso8601String(),
        if (budgetUsd != null) 'budgetUsd': budgetUsd,
        'progressPercent': progressPercent,
        if (templateName != null) 'templateName': templateName,
        'isArchived': isArchived,
        'createdAt': createdAt.toIso8601String(),
      };

  factory TaskProject.fromJson(Map<String, dynamic> j) => TaskProject(
        id: (j['id'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
        description: (j['description'] ?? '').toString(),
        colorValue: (j['colorValue'] as num?)?.toInt() ?? 0xFF3B82F6,
        members: ((j['members'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(ProjectMember.fromJson)
            .toList(),
        milestones: ((j['milestones'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(TaskMilestone.fromJson)
            .toList(),
        deadline: j['deadline'] != null
            ? DateTime.tryParse(j['deadline'].toString())
            : null,
        budgetUsd: (j['budgetUsd'] as num?)?.toDouble(),
        progressPercent: (j['progressPercent'] as num?)?.toInt() ?? 0,
        templateName: j['templateName']?.toString(),
        isArchived: j['isArchived'] == true,
        createdAt: DateTime.tryParse((j['createdAt'] ?? '').toString()) ??
            DateTime.now(),
      );
}

class TaskGoal {
  final String id;
  final String title;
  final String description;
  final bool isLongTerm;
  final DateTime? targetDate;
  final List<TaskMilestone> milestones;
  final String? projectId;
  final DateTime createdAt;

  const TaskGoal({
    required this.id,
    required this.title,
    this.description = '',
    this.isLongTerm = false,
    this.targetDate,
    this.milestones = const [],
    this.projectId,
    required this.createdAt,
  });

  TaskGoal copyWith({
    String? title,
    String? description,
    bool? isLongTerm,
    DateTime? targetDate,
    List<TaskMilestone>? milestones,
  }) =>
      TaskGoal(
        id: id,
        title: title ?? this.title,
        description: description ?? this.description,
        isLongTerm: isLongTerm ?? this.isLongTerm,
        targetDate: targetDate ?? this.targetDate,
        milestones: milestones ?? this.milestones,
        projectId: projectId,
        createdAt: createdAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'description': description,
        'isLongTerm': isLongTerm,
        if (targetDate != null) 'targetDate': targetDate!.toIso8601String(),
        'milestones': milestones.map((m) => m.toJson()).toList(),
        if (projectId != null) 'projectId': projectId,
        'createdAt': createdAt.toIso8601String(),
      };

  factory TaskGoal.fromJson(Map<String, dynamic> j) => TaskGoal(
        id: (j['id'] ?? '').toString(),
        title: (j['title'] ?? '').toString(),
        description: (j['description'] ?? '').toString(),
        isLongTerm: j['isLongTerm'] == true,
        targetDate: j['targetDate'] != null
            ? DateTime.tryParse(j['targetDate'].toString())
            : null,
        milestones: ((j['milestones'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(TaskMilestone.fromJson)
            .toList(),
        projectId: j['projectId']?.toString(),
        createdAt: DateTime.tryParse((j['createdAt'] ?? '').toString()) ??
            DateTime.now(),
      );
}

class FocusSession {
  final String id;
  final String? taskId;
  final String? projectId;
  final String label;
  final int durationMinutes;
  final bool isBreak;
  final DateTime startedAt;
  final DateTime completedAt;

  const FocusSession({
    required this.id,
    this.taskId,
    this.projectId,
    required this.label,
    required this.durationMinutes,
    this.isBreak = false,
    required this.startedAt,
    required this.completedAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        if (taskId != null) 'taskId': taskId,
        if (projectId != null) 'projectId': projectId,
        'label': label,
        'durationMinutes': durationMinutes,
        'isBreak': isBreak,
        'startedAt': startedAt.toIso8601String(),
        'completedAt': completedAt.toIso8601String(),
      };

  factory FocusSession.fromJson(Map<String, dynamic> j) => FocusSession(
        id: (j['id'] ?? '').toString(),
        taskId: j['taskId']?.toString(),
        projectId: j['projectId']?.toString(),
        label: (j['label'] ?? 'Focus Session').toString(),
        durationMinutes: (j['durationMinutes'] as num?)?.toInt() ?? 25,
        isBreak: j['isBreak'] == true,
        startedAt: DateTime.tryParse((j['startedAt'] ?? '').toString()) ??
            DateTime.now(),
        completedAt: DateTime.tryParse((j['completedAt'] ?? '').toString()) ??
            DateTime.now(),
      );
}

class TaskAutomationRule {
  final String id;
  final String name;
  final String triggerType; // task_completed | recurring_completed | task_overdue | milestone_completed
  final String actionType; // update_project_progress | spawn_next_occurrence | flag_high_priority | log_reminder
  final bool enabled;

  const TaskAutomationRule({
    required this.id,
    required this.name,
    required this.triggerType,
    required this.actionType,
    this.enabled = true,
  });

  TaskAutomationRule copyWith({bool? enabled}) => TaskAutomationRule(
        id: id,
        name: name,
        triggerType: triggerType,
        actionType: actionType,
        enabled: enabled ?? this.enabled,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'triggerType': triggerType,
        'actionType': actionType,
        'enabled': enabled,
      };

  factory TaskAutomationRule.fromJson(Map<String, dynamic> j) =>
      TaskAutomationRule(
        id: (j['id'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
        triggerType: (j['triggerType'] ?? '').toString(),
        actionType: (j['actionType'] ?? '').toString(),
        enabled: j['enabled'] != false,
      );
}

class AutomationExecutionLog {
  final DateTime timestamp;
  final String ruleName;
  final String outcome;
  final bool success;

  const AutomationExecutionLog({
    required this.timestamp,
    required this.ruleName,
    required this.outcome,
    this.success = true,
  });

  Map<String, dynamic> toJson() => {
        'timestamp': timestamp.toIso8601String(),
        'ruleName': ruleName,
        'outcome': outcome,
        'success': success,
      };

  factory AutomationExecutionLog.fromJson(Map<String, dynamic> j) =>
      AutomationExecutionLog(
        timestamp: DateTime.tryParse((j['timestamp'] ?? '').toString()) ??
            DateTime.now(),
        ruleName: (j['ruleName'] ?? '').toString(),
        outcome: (j['outcome'] ?? '').toString(),
        success: j['success'] != false,
      );
}
