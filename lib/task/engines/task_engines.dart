import '../models/task_models.dart';

/// 1. Dependency Engine: cycle prevention & blocking checks.
class TaskDependencyEngine {
  /// Returns true if adding `sourceTaskId -> targetTaskId` (dependsOn/blocks/parent/child)
  /// would introduce a circular dependency.
  static bool wouldCreateCycle({
    required List<TaskItem> allTasks,
    required String sourceTaskId,
    required String targetTaskId,
  }) {
    if (sourceTaskId == targetTaskId) return true;
    final byId = {for (final t in allTasks) t.id: t};
    final visited = <String>{};

    bool dfs(String current) {
      if (current == sourceTaskId) return true;
      if (!visited.add(current)) return false;
      final task = byId[current];
      if (task == null) return false;
      for (final dep in task.dependencies) {
        if (dep.type == TaskDependencyType.dependsOn ||
            dep.type == TaskDependencyType.parent) {
          if (dfs(dep.targetTaskId)) return true;
        }
      }
      return false;
    }

    return dfs(targetTaskId);
  }

  /// Returns incomplete tasks that currently block [task].
  static List<TaskItem> blockingTasksFor(
    TaskItem task,
    List<TaskItem> allTasks,
  ) {
    final byId = {for (final t in allTasks) t.id: t};
    final blockers = <TaskItem>[];
    for (final dep in task.dependencies) {
      if (dep.type == TaskDependencyType.dependsOn) {
        final target = byId[dep.targetTaskId];
        if (target != null && !target.isCompleted && !target.isDeleted) {
          blockers.add(target);
        }
      }
    }
    return blockers;
  }
}

/// 2. Recurrence Engine: computes next occurrence across all recurrence modes.
class TaskRecurrenceEngine {
  static DateTime? computeNextDueDate(
    TaskItem task, {
    DateTime? completedAt,
  }) {
    final rec = task.recurrence;
    if (!rec.isRecurring) return null;

    final anchor = rec.completionBased || rec.frequency == RecurrenceFrequency.onCompletion
        ? (completedAt ?? DateTime.now())
        : (task.dueDate ?? DateTime.now());
    final step = rec.interval.clamp(1, 365);

    DateTime next;
    switch (rec.frequency) {
      case RecurrenceFrequency.none:
        return null;
      case RecurrenceFrequency.daily:
      case RecurrenceFrequency.customDays:
      case RecurrenceFrequency.onCompletion:
        next = anchor.add(Duration(days: step));
        break;
      case RecurrenceFrequency.weekly:
        next = anchor.add(Duration(days: 7 * step));
        break;
      case RecurrenceFrequency.monthly:
        next = DateTime(
          anchor.year,
          anchor.month + step,
          anchor.day,
          anchor.hour,
          anchor.minute,
        );
        break;
      case RecurrenceFrequency.yearly:
        next = DateTime(
          anchor.year + step,
          anchor.month,
          anchor.day,
          anchor.hour,
          anchor.minute,
        );
        break;
      case RecurrenceFrequency.selectedWeekdays:
        final days = rec.weekdays.isEmpty ? [anchor.weekday] : rec.weekdays;
        next = anchor.add(const Duration(days: 1));
        for (int i = 0; i < 14; i++) {
          if (days.contains(next.weekday)) break;
          next = next.add(const Duration(days: 1));
        }
        break;
    }

    if (rec.endDate != null && next.isAfter(rec.endDate!)) {
      return null;
    }
    return next;
  }
}

/// 3. Schedule & Conflict Detection Engine.
class TaskScheduleEngine {
  /// Returns pairs of active tasks whose scheduled time blocks overlap.
  static List<(TaskItem, TaskItem)> detectTimeBlockConflicts(
    List<TaskItem> tasks,
  ) {
    final scheduled = tasks
        .where((t) =>
            !t.isCompleted &&
            !t.isArchived &&
            !t.isDeleted &&
            t.startDate != null &&
            t.estimatedMinutes > 0)
        .toList()
      ..sort((a, b) => a.startDate!.compareTo(b.startDate!));

    final conflicts = <(TaskItem, TaskItem)>[];
    for (int i = 0; i < scheduled.length; i++) {
      final a = scheduled[i];
      final aEnd = a.startDate!.add(Duration(minutes: a.estimatedMinutes));
      for (int j = i + 1; j < scheduled.length; j++) {
        final b = scheduled[j];
        if (b.startDate!.isBefore(aEnd)) {
          conflicts.add((a, b));
        } else {
          break;
        }
      }
    }
    return conflicts;
  }
}

/// 4. Analytics Engine: strictly computed from real task & focus records.
class TaskAnalyticsSnapshot {
  final int totalActive;
  final int completedCount;
  final int pendingCount;
  final int overdueCount;
  final double completionRatePercent; // (completed / (completed + pending)) * 100
  final int totalEstimatedMinutes;
  final int totalActualMinutes;
  final int totalFocusMinutes;
  final int focusSessionCount;
  final Map<String, int> workloadByCategory;
  final Map<String, int> projectProgressById;

  const TaskAnalyticsSnapshot({
    required this.totalActive,
    required this.completedCount,
    required this.pendingCount,
    required this.overdueCount,
    required this.completionRatePercent,
    required this.totalEstimatedMinutes,
    required this.totalActualMinutes,
    required this.totalFocusMinutes,
    required this.focusSessionCount,
    required this.workloadByCategory,
    required this.projectProgressById,
  });
}

class TaskAnalyticsEngine {
  static TaskAnalyticsSnapshot compute({
    required List<TaskItem> tasks,
    required List<TaskProject> projects,
    required List<FocusSession> focusSessions,
  }) {
    final active = tasks.where((t) => !t.isDeleted).toList();
    final completed = active.where((t) => t.isCompleted).length;
    final pending = active.where((t) => !t.isCompleted && !t.isArchived).length;
    final overdue = active.where((t) => t.isOverdue).length;
    final denom = completed + pending;
    final rate = denom > 0 ? (completed / denom) * 100.0 : 0.0;

    int estMin = 0;
    int actMin = 0;
    final workload = <String, int>{};
    for (final t in active) {
      estMin += t.estimatedMinutes;
      actMin += t.actualMinutes;
      if (!t.isCompleted && !t.isArchived) {
        workload[t.category] = (workload[t.category] ?? 0) + 1;
      }
    }

    int focusMin = 0;
    int focusCount = 0;
    for (final s in focusSessions) {
      if (!s.isBreak) {
        focusMin += s.durationMinutes;
        focusCount++;
      }
    }

    final projProgress = <String, int>{};
    for (final p in projects) {
      final pTasks = active.where((t) => t.projectId == p.id).toList();
      if (pTasks.isEmpty) {
        projProgress[p.id] = p.progressPercent;
      } else {
        final done = pTasks.where((t) => t.isCompleted).length;
        projProgress[p.id] = ((done / pTasks.length) * 100).round();
      }
    }

    return TaskAnalyticsSnapshot(
      totalActive: active.length,
      completedCount: completed,
      pendingCount: pending,
      overdueCount: overdue,
      completionRatePercent: rate,
      totalEstimatedMinutes: estMin,
      totalActualMinutes: actMin,
      totalFocusMinutes: focusMin,
      focusSessionCount: focusCount,
      workloadByCategory: workload,
      projectProgressById: projProgress,
    );
  }
}
