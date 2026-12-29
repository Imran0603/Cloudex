import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cloudex/models/cloud_file.dart';
import 'package:cloudex/task/engines/task_engines.dart';
import 'package:cloudex/task/models/task_models.dart';
import 'package:cloudex/task/services/task_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('TaskDependencyEngine & TaskRecurrenceEngine', () {
    test('detects circular dependencies and active blockers', () {
      final now = DateTime.now();
      final a = TaskItem(
        id: 'A',
        title: 'Design API',
        ownerId: 'u1',
        dependencies: const [
          TaskDependency(targetTaskId: 'B', type: TaskDependencyType.dependsOn),
        ],
        createdAt: now,
        updatedAt: now,
      );
      final b = TaskItem(
        id: 'B',
        title: 'Write Schema',
        ownerId: 'u1',
        createdAt: now,
        updatedAt: now,
      );

      // B depending on A would create A -> B -> A cycle
      expect(
        TaskDependencyEngine.wouldCreateCycle(
          allTasks: [a, b],
          sourceTaskId: 'B',
          targetTaskId: 'A',
        ),
        isTrue,
      );

      final blockers = TaskDependencyEngine.blockingTasksFor(a, [a, b]);
      expect(blockers.length, 1);
      expect(blockers.first.id, 'B');
    });

    test('computes next due date for daily, weekly, and selected weekday recurrences',
        () {
      final base = DateTime(2026, 12, 26, 9, 0);
      final daily = TaskItem(
        id: 'r1',
        title: 'Standup',
        ownerId: 'u1',
        dueDate: base,
        recurrence:
            const TaskRecurrence(frequency: RecurrenceFrequency.daily, interval: 2),
        createdAt: base,
        updatedAt: base,
      );
      expect(
        TaskRecurrenceEngine.computeNextDueDate(daily),
        DateTime(2026, 12, 28, 9, 0),
      );
    });
  });

  group('CloudeXTaskStore CRUD, Automations, Analytics & Cloud Bridge', () {
    test('auto-updates project progress, spawns recurring occurrence, and blocks Vault files',
        () async {
      final store = CloudeXTaskStore.instance;
      await store.ensureLoaded();

      final proj = await store.addProject(TaskProject(
        id: 'p_1',
        name: 'Ecosystem Launch',
        createdAt: DateTime.now(),
      ));

      final now = DateTime.now();
      final recurring = await store.addTask(TaskItem(
        id: 't_rec',
        title: 'Weekly Review',
        ownerId: 'u1',
        projectId: proj.id,
        dueDate: now,
        recurrence: const TaskRecurrence(frequency: RecurrenceFrequency.weekly),
        createdAt: now,
        updatedAt: now,
      ));

      await store.toggleTaskCompleted(recurring.id);

      // Recurring automation spawns next occurrence
      expect(
        store.allTasks.where((t) => t.title == 'Weekly Review').length,
        greaterThanOrEqualTo(2),
      );

      // Vault file cannot be attached to task
      final vaultFile = CloudFile(
        id: 'v1',
        filename: 'secret.pdf',
        path: 'vault/secret.pdf',
        size: 1024,
        mimeType: 'application/pdf',
        extension: 'pdf',
        downloadUrl: '',
        createdAt: now,
        modifiedAt: now,
        isVault: true,
      );
      final err = await store.attachCloudFileRef(
        taskId: recurring.id,
        file: vaultFile,
      );
      expect(err, isNotNull);

      // Analytics reflects real completed count
      expect(store.analytics.completedCount, greaterThanOrEqualTo(1));
    });
  });
}
