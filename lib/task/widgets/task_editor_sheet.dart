import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../services/cloud_state.dart';
import '../../services/system_notice_service.dart';
import '../../theme/app_tokens.dart';
import '../engines/task_engines.dart';
import '../models/task_models.dart';
import '../services/task_store.dart';

/// Full-featured Task Creator & Editor supporting priority, status, project,
/// due date, recurrence, subtasks, Cloud file attachments, dependencies
/// (with circular-dependency prevention), comments, and activity history.
class TaskEditorSheet extends StatefulWidget {
  final TaskItem? existing;
  final String ownerId;
  final bool defaultInbox;
  final String? defaultProjectId;

  const TaskEditorSheet({
    super.key,
    this.existing,
    required this.ownerId,
    this.defaultInbox = false,
    this.defaultProjectId,
  });

  static Future<void> show(
    BuildContext context, {
    TaskItem? existing,
    required String ownerId,
    bool defaultInbox = false,
    String? defaultProjectId,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => TaskEditorSheet(
        existing: existing,
        ownerId: ownerId,
        defaultInbox: defaultInbox,
        defaultProjectId: defaultProjectId,
      ),
    );
  }

  @override
  State<TaskEditorSheet> createState() => _TaskEditorSheetState();
}

class _TaskEditorSheetState extends State<TaskEditorSheet> {
  final CloudeXTaskStore _store = CloudeXTaskStore.instance;
  late final TextEditingController _titleCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _catCtrl;
  late final TextEditingController _subtaskCtrl;
  late final TextEditingController _commentCtrl;

  late TaskPriority _priority;
  late TaskStatus _status;
  late RecurrenceFrequency _recurrence;
  late int _estimatedMin;
  String? _projectId;
  DateTime? _dueDate;
  late List<TaskSubtask> _subtasks;
  late List<TaskComment> _comments;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _titleCtrl = TextEditingController(text: e?.title ?? '');
    _descCtrl = TextEditingController(text: e?.description ?? '');
    _catCtrl = TextEditingController(text: e?.category ?? 'General');
    _subtaskCtrl = TextEditingController();
    _commentCtrl = TextEditingController();
    _priority = e?.priority ?? TaskPriority.medium;
    _status = e?.status ?? TaskStatus.todo;
    _recurrence = e?.recurrence.frequency ?? RecurrenceFrequency.none;
    _estimatedMin = e?.estimatedMinutes ?? 30;
    _projectId = e?.projectId ?? widget.defaultProjectId;
    _dueDate = e?.dueDate;
    _subtasks = List<TaskSubtask>.from(e?.subtasks ?? const []);
    _comments = List<TaskComment>.from(e?.comments ?? const []);
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _catCtrl.dispose();
    _subtaskCtrl.dispose();
    _commentCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) return;
    final state = Provider.of<CloudState>(context, listen: false);
    final now = DateTime.now();
    final doneSubs = _subtasks.where((s) => s.completed).length;
    final autoProgress = _status == TaskStatus.done
        ? 100
        : (_subtasks.isEmpty
            ? (widget.existing?.progressPercent ?? 0)
            : ((doneSubs / _subtasks.length) * 100).round());

    if (widget.existing == null) {
      await _store.addTask(
        TaskItem(
          id: 'task_${now.microsecondsSinceEpoch}',
          title: title,
          description: _descCtrl.text.trim(),
          priority: _priority,
          status: _status,
          dueDate: _dueDate,
          estimatedMinutes: _estimatedMin,
          progressPercent: autoProgress,
          category:
              _catCtrl.text.trim().isEmpty ? 'General' : _catCtrl.text.trim(),
          subtasks: _subtasks,
          comments: _comments,
          recurrence: TaskRecurrence(frequency: _recurrence),
          ownerId: widget.ownerId,
          projectId: _projectId,
          isInbox: widget.defaultInbox,
          createdAt: now,
          updatedAt: now,
        ),
        repoId: state.repoId,
        hfToken: state.hfToken,
      );
    } else {
      await _store.updateTask(
        widget.existing!.copyWith(
          title: title,
          description: _descCtrl.text.trim(),
          priority: _priority,
          status: _status,
          dueDate: _dueDate,
          clearDueDate: _dueDate == null,
          estimatedMinutes: _estimatedMin,
          progressPercent: autoProgress,
          category:
              _catCtrl.text.trim().isEmpty ? 'General' : _catCtrl.text.trim(),
          subtasks: _subtasks,
          comments: _comments,
          recurrence: TaskRecurrence(frequency: _recurrence),
          projectId: _projectId,
          clearProject: _projectId == null,
        ),
        changeSummary: 'Updated task details',
        repoId: state.repoId,
        hfToken: state.hfToken,
      );
    }
    if (mounted) Navigator.pop(context);
  }

  Future<void> _pickCloudAttachment() async {
    final existing = widget.existing;
    if (existing == null) return;
    final state = Provider.of<CloudState>(context, listen: false);
    final files = state.publicActiveFiles.take(30).toList();
    if (files.isEmpty) {
      SystemNoticeService.instance.show(
        'No public Cloud files available to link.',
        type: SystemNoticeType.info,
      );
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => ListView.builder(
        itemCount: files.length,
        itemBuilder: (_, i) {
          final f = files[i];
          return ListTile(
            leading: const Icon(CupertinoIcons.doc_fill),
            title: Text(f.filename, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(f.path, maxLines: 1, overflow: TextOverflow.ellipsis),
            onTap: () async {
              Navigator.pop(ctx);
              final err = await _store.attachCloudFileRef(
                taskId: existing.id,
                file: f,
              );
              if (err != null) {
                SystemNoticeService.instance
                    .show(err, type: SystemNoticeType.error);
              } else {
                SystemNoticeService.instance.show(
                  'Linked "${f.filename}" (reference only).',
                  type: SystemNoticeType.success,
                );
                if (mounted) setState(() {});
              }
            },
          );
        },
      ),
    );
  }

  Future<void> _pickDependency() async {
    final existing = widget.existing;
    if (existing == null) return;
    final candidates = _store.activeTasks
        .where((t) => t.id != existing.id)
        .take(30)
        .toList();
    if (candidates.isEmpty) return;
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => ListView.builder(
        itemCount: candidates.length,
        itemBuilder: (_, i) {
          final target = candidates[i];
          return ListTile(
            title: Text(target.title),
            subtitle: Text('Depends on (${target.status.name})'),
            onTap: () async {
              Navigator.pop(ctx);
              final err = await _store.addDependency(
                taskId: existing.id,
                targetTaskId: target.id,
                type: TaskDependencyType.dependsOn,
              );
              if (err != null) {
                SystemNoticeService.instance
                    .show(err, type: SystemNoticeType.error);
              } else {
                SystemNoticeService.instance.show(
                  'Dependency linked to "${target.title}".',
                  type: SystemNoticeType.success,
                );
                if (mounted) setState(() {});
              }
            },
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final accent = palette.primaryAccent;
    final projects = _store.projects;
    final currentTask = widget.existing != null
        ? _store.allTasks
                .where((t) => t.id == widget.existing!.id)
                .firstOrNull ??
            widget.existing
        : null;
    final blockers = currentTask != null
        ? TaskDependencyEngine.blockingTasksFor(currentTask, _store.allTasks)
        : const <TaskItem>[];

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.90,
        ),
        decoration: BoxDecoration(
          color: palette.primarySurface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SafeArea(
          top: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    widget.existing == null ? 'New Task' : 'Edit Task',
                    style: TextStyle(
                      color: palette.primaryText,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  FilledButton(
                    onPressed: _save,
                    child: const Text('Save'),
                  ),
                ],
              ),
              if (blockers.isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppSemanticColors.warning.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    'Blocked by incomplete task(s): ${blockers.map((b) => b.title).join(", ")}',
                    style: const TextStyle(
                      color: AppSemanticColors.warning,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: _titleCtrl,
                decoration: const InputDecoration(
                  labelText: 'Task Title',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _descCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Description',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<TaskPriority>(
                      initialValue: _priority,
                      decoration: const InputDecoration(labelText: 'Priority'),
                      items: [
                        for (final p in TaskPriority.values)
                          DropdownMenuItem(
                            value: p,
                            child: Text(p.name.toUpperCase()),
                          ),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _priority = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<TaskStatus>(
                      initialValue: _status,
                      decoration: const InputDecoration(labelText: 'Status'),
                      items: [
                        for (final s in TaskStatus.values)
                          DropdownMenuItem(value: s, child: Text(s.name)),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _status = v);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String?>(
                      initialValue: projects.any((p) => p.id == _projectId)
                          ? _projectId
                          : null,
                      decoration: const InputDecoration(labelText: 'Project'),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('No Project'),
                        ),
                        for (final p in projects)
                          DropdownMenuItem<String?>(
                            value: p.id,
                            child: Text(p.name),
                          ),
                      ],
                      onChanged: (v) => setState(() => _projectId = v),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<RecurrenceFrequency>(
                      initialValue: _recurrence,
                      decoration: const InputDecoration(labelText: 'Repeat'),
                      items: [
                        for (final r in RecurrenceFrequency.values)
                          DropdownMenuItem(value: r, child: Text(r.name)),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _recurrence = v);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _catCtrl,
                      decoration: const InputDecoration(labelText: 'Category'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(CupertinoIcons.calendar, size: 16),
                      label: Text(_dueDate == null
                          ? 'Set Due Date'
                          : _dueDate!.toIso8601String().split('T').first),
                      onPressed: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: _dueDate ?? DateTime.now(),
                          firstDate: DateTime(2024),
                          lastDate: DateTime(2035),
                        );
                        if (picked != null) {
                          setState(() => _dueDate = picked);
                        }
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                'Subtasks (${_subtasks.where((s) => s.completed).length}/${_subtasks.length})',
                style: TextStyle(
                  color: palette.primaryText,
                  fontWeight: FontWeight.w700,
                ),
              ),
              for (int i = 0; i < _subtasks.length; i++)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _subtasks[i].completed,
                  title: Text(_subtasks[i].title),
                  onChanged: (v) => setState(() {
                    _subtasks[i] =
                        _subtasks[i].copyWith(completed: v ?? false);
                  }),
                ),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _subtaskCtrl,
                      decoration: const InputDecoration(
                        hintText: 'Add checklist / subtask...',
                      ),
                    ),
                  ),
                  IconButton(
                    icon: Icon(CupertinoIcons.add_circled_solid, color: accent),
                    onPressed: () {
                      final txt = _subtaskCtrl.text.trim();
                      if (txt.isEmpty) return;
                      setState(() {
                        _subtasks.add(TaskSubtask(
                          id: 'sub_${DateTime.now().microsecondsSinceEpoch}',
                          title: txt,
                        ));
                        _subtaskCtrl.clear();
                      });
                    },
                  ),
                ],
              ),
              if (currentTask != null) ...[
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      icon: const Icon(CupertinoIcons.link, size: 15),
                      label: Text(
                          'Link Cloud File (${currentTask.attachments.length})'),
                      onPressed: _pickCloudAttachment,
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(CupertinoIcons.arrow_branch, size: 15),
                      label: Text(
                          'Add Dependency (${currentTask.dependencies.length})'),
                      onPressed: _pickDependency,
                    ),
                    OutlinedButton(
                      onPressed: () async {
                        await _store.archiveTask(currentTask.id);
                        if (mounted) Navigator.pop(context);
                      },
                      child: const Text('Archive'),
                    ),
                    TextButton(
                      onPressed: () async {
                        await _store.softDeleteTask(currentTask.id);
                        if (mounted) Navigator.pop(context);
                      },
                      child: const Text(
                        'Move to Trash',
                        style: TextStyle(color: AppSemanticColors.error),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  'Comments (${_comments.length})',
                  style: TextStyle(
                    color: palette.primaryText,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                for (final c in _comments)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      '${c.authorName}: ${c.body}',
                      style: TextStyle(color: palette.secondaryText, fontSize: 13),
                    ),
                  ),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _commentCtrl,
                        decoration: const InputDecoration(
                          hintText: 'Add comment or @mention...',
                        ),
                      ),
                    ),
                    IconButton(
                      icon: Icon(CupertinoIcons.paperplane_fill, color: accent),
                      onPressed: () {
                        final body = _commentCtrl.text.trim();
                        if (body.isEmpty) return;
                        setState(() {
                          _comments.add(TaskComment(
                            id: 'cmt_${DateTime.now().microsecondsSinceEpoch}',
                            authorId: widget.ownerId,
                            authorName: 'You',
                            body: body,
                            createdAt: DateTime.now(),
                          ));
                          _commentCtrl.clear();
                        });
                      },
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
