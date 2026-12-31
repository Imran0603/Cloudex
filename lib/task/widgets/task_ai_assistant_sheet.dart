import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../screens/ai_core_settings_screen.dart';
import '../../services/system_notice_service.dart';
import '../../theme/app_tokens.dart';
import '../engines/task_ai_assistant.dart';
import '../services/task_store.dart';

/// AI Task Assistant powered strictly by CloudeX AI Core.
/// Supports: Draft Tasks, Auto-Project Builder, Plan My Day, Reschedule Overdue,
/// and Workload Risk Analysis — all with selectable approval before mutating data.
class TaskAiAssistantSheet extends StatefulWidget {
  final String ownerId;

  const TaskAiAssistantSheet({super.key, required this.ownerId});

  static Future<void> show(BuildContext context, {required String ownerId}) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => TaskAiAssistantSheet(ownerId: ownerId),
    );
  }

  @override
  State<TaskAiAssistantSheet> createState() => _TaskAiAssistantSheetState();
}

enum _AiTaskMode {
  draftTasks,
  autoProject,
  planDay,
  rescheduleOverdue,
  workloadRisks,
}

class _TaskAiAssistantSheetState extends State<TaskAiAssistantSheet> {
  final TextEditingController _promptCtrl = TextEditingController();
  final TaskAiAssistant _assistant = TaskAiAssistant();
  final CloudeXTaskStore _store = CloudeXTaskStore.instance;

  _AiTaskMode _mode = _AiTaskMode.draftTasks;
  bool _loading = false;
  String? _error;
  AiTaskProposal? _proposal;
  final Set<String> _selectedDraftIds = {};

  static const _quickPrompts = [
    'Study plan for exams in 7 days',
    'Launch my side project MVP in 2 weeks',
    'Weekly workout & meal prep routine',
    'Prepare presentation slides and demo',
  ];

  @override
  void dispose() {
    _promptCtrl.dispose();
    super.dispose();
  }

  bool get _needsTextInput =>
      _mode == _AiTaskMode.draftTasks || _mode == _AiTaskMode.autoProject;

  Future<void> _runActiveMode() async {
    if (_loading) return;
    if (_needsTextInput && _promptCtrl.text.trim().isEmpty) {
      SystemNoticeService.instance.show(
        'Enter a goal, notes, or tap a quick prompt first.',
        type: SystemNoticeType.warning,
      );
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
      _proposal = null;
      _selectedDraftIds.clear();
    });

    try {
      final AiTaskProposal prop;
      switch (_mode) {
        case _AiTaskMode.draftTasks:
          prop = await _assistant.draftTasksFromNaturalLanguage(
            input: _promptCtrl.text.trim(),
            ownerId: widget.ownerId,
          );
          break;
        case _AiTaskMode.autoProject:
          prop = await _assistant.createAutoProjectWithSubtasks(
            goal: _promptCtrl.text.trim(),
            ownerId: widget.ownerId,
          );
          break;
        case _AiTaskMode.planDay:
          prop = await _assistant.planMyDay(
            activeTasks: _store.activeTasks,
          );
          break;
        case _AiTaskMode.rescheduleOverdue:
          prop = await _assistant.rescheduleOverdueTasks(
            overdueTasks: _store.activeTasks.where((t) => t.isOverdue).toList(),
          );
          break;
        case _AiTaskMode.workloadRisks:
          prop = await _assistant.analyzeWorkloadAndRisks(
            activeTasks: _store.activeTasks,
          );
          break;
      }

      if (mounted) {
        setState(() {
          _proposal = prop;
          _selectedDraftIds
            ..clear()
            ..addAll(prop.draftTasks.map((t) => t.id));
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.toString();
        });
      }
    }
  }

  Future<void> _approveProposal() async {
    final prop = _proposal;
    if (prop == null) return;

    if (prop.proposedDueDateUpdates.isNotEmpty) {
      int updated = 0;
      for (final entry in prop.proposedDueDateUpdates.entries) {
        final existing =
            _store.activeTasks.where((t) => t.id == entry.key).firstOrNull;
        if (existing != null) {
          await _store.updateTask(
            existing.copyWith(dueDate: entry.value, updatedAt: DateTime.now()),
          );
          updated++;
        }
      }
      if (!mounted) return;
      Navigator.pop(context);
      SystemNoticeService.instance.show(
        'Rescheduled $updated overdue task(s).',
        type: SystemNoticeType.success,
      );
      return;
    }

    final chosen = prop.draftTasks
        .where((t) => _selectedDraftIds.contains(t.id))
        .toList();
    if (chosen.isEmpty) return;

    if (prop.draftProject != null) {
      await _store.addProject(prop.draftProject!);
    }
    for (final draft in chosen) {
      await _store.addTask(draft);
    }
    if (!mounted) return;
    Navigator.pop(context);
    SystemNoticeService.instance.show(
      prop.draftProject != null
          ? 'Created project "${prop.draftProject!.name}" with ${chosen.length} task(s).'
          : 'Added ${chosen.length} AI-drafted task(s).',
      type: SystemNoticeType.success,
    );
  }

  String _modeLabel(_AiTaskMode mode) {
    switch (mode) {
      case _AiTaskMode.draftTasks:
        return 'Draft Tasks';
      case _AiTaskMode.autoProject:
        return 'Auto-Project';
      case _AiTaskMode.planDay:
        return 'Plan My Day';
      case _AiTaskMode.rescheduleOverdue:
        return 'Fix Overdue';
      case _AiTaskMode.workloadRisks:
        return 'Workload Risks';
    }
  }

  IconData _modeIcon(_AiTaskMode mode) {
    switch (mode) {
      case _AiTaskMode.draftTasks:
        return CupertinoIcons.sparkles;
      case _AiTaskMode.autoProject:
        return CupertinoIcons.folder_badge_plus;
      case _AiTaskMode.planDay:
        return CupertinoIcons.sun_max_fill;
      case _AiTaskMode.rescheduleOverdue:
        return CupertinoIcons.calendar_badge_plus;
      case _AiTaskMode.workloadRisks:
        return CupertinoIcons.shield_lefthalf_fill;
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final accent = palette.primaryAccent;
    final overdueCount = _store.activeTasks.where((t) => t.isOverdue).length;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.88,
        ),
        decoration: BoxDecoration(
          color: palette.primarySurface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: SafeArea(
          top: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: palette.border,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(CupertinoIcons.sparkles, color: accent, size: 18),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'AI Task Assistant',
                          style: TextStyle(
                            color: palette.primaryText,
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          'Powered by CloudeX AI Core (Cloud or Offline Local AI)',
                          style: TextStyle(
                            color: palette.mutedText,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      Navigator.pop(context);
                      Navigator.of(context).push(
                        CupertinoPageRoute(
                          builder: (_) => const AiCoreSettingsScreen(),
                        ),
                      );
                    },
                    child: const Text('AI Settings'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final mode in _AiTaskMode.values) ...[
                      ChoiceChip(
                        avatar: Icon(
                          _modeIcon(mode),
                          size: 14,
                          color: _mode == mode ? Colors.white : palette.secondaryText,
                        ),
                        label: Text(
                          mode == _AiTaskMode.rescheduleOverdue && overdueCount > 0
                              ? '${_modeLabel(mode)} ($overdueCount)'
                              : _modeLabel(mode),
                        ),
                        selected: _mode == mode,
                        selectedColor: accent,
                        labelStyle: TextStyle(
                          color: _mode == mode ? Colors.white : palette.primaryText,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                        onSelected: (sel) {
                          if (!sel) return;
                          setState(() {
                            _mode = mode;
                            _error = null;
                            _proposal = null;
                          });
                        },
                      ),
                      const SizedBox(width: 8),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (_needsTextInput) ...[
                TextField(
                  controller: _promptCtrl,
                  maxLines: 3,
                  decoration: InputDecoration(
                    hintText: _mode == _AiTaskMode.autoProject
                        ? 'Describe your goal (e.g. Build & launch a portfolio site in 10 days)...'
                        : 'Paste meeting notes, voice transcript, or tasks to extract...',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final q in _quickPrompts)
                      ActionChip(
                        label: Text(
                          q,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: palette.secondaryText,
                          ),
                        ),
                        onPressed: () {
                          _promptCtrl.text = q;
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 10),
              ] else ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: palette.elevatedSurface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: palette.border),
                  ),
                  child: Text(
                    switch (_mode) {
                      _AiTaskMode.planDay =>
                        'Reads your ${_store.activeTasks.length} active task(s) and creates a realistic time-blocked plan for today.',
                      _AiTaskMode.rescheduleOverdue =>
                        overdueCount > 0
                            ? 'Spreads your $overdueCount overdue task(s) realistically across upcoming days so you can approve in 1 tap.'
                            : 'You have 0 overdue tasks right now — everything is on track.',
                      _AiTaskMode.workloadRisks =>
                        'Analyzes your ${_store.activeTasks.length} active task(s) for deadline bottlenecks and priority risks.',
                      _ => '',
                    },
                    style: TextStyle(
                      color: palette.secondaryText,
                      fontSize: 12.5,
                      height: 1.35,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: _loading ? null : _runActiveMode,
                  icon: Icon(_modeIcon(_mode), size: 16),
                  label: Text(
                    'Run ${_modeLabel(_mode)}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(child: CupertinoActivityIndicator()),
                ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppSemanticColors.error.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _error!,
                    style: const TextStyle(
                      color: AppSemanticColors.error,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              ],
              if (_proposal != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: palette.secondarySurface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: palette.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'AI DRAFT · ${_proposal!.modelUsed}',
                        style: TextStyle(
                          color: palette.mutedText,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.4,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _proposal!.summary,
                        style: TextStyle(
                          color: palette.primaryText,
                          fontWeight: FontWeight.w800,
                          fontSize: 14.5,
                        ),
                      ),
                      if (_proposal!.draftProject != null) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            children: [
                              Icon(CupertinoIcons.folder_fill,
                                  size: 14, color: accent),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  'New Project: ${_proposal!.draftProject!.name}',
                                  style: TextStyle(
                                    color: accent,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      if (_proposal!.draftTasks.isNotEmpty) ...[
                        for (final t in _proposal!.draftTasks)
                          CheckboxListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                            value: _selectedDraftIds.contains(t.id),
                            onChanged: (checked) {
                              setState(() {
                                if (checked == true) {
                                  _selectedDraftIds.add(t.id);
                                } else {
                                  _selectedDraftIds.remove(t.id);
                                }
                              });
                            },
                            title: Text(
                              t.title,
                              style: TextStyle(
                                color: palette.primaryText,
                                fontWeight: FontWeight.w600,
                                fontSize: 13.5,
                              ),
                            ),
                            subtitle: Text(
                              '${t.priority.name.toUpperCase()} · ${t.estimatedMinutes}m${t.subtasks.isNotEmpty ? ' · ${t.subtasks.length} subtasks' : ''}',
                              style: TextStyle(
                                color: palette.secondaryText,
                                fontSize: 11.5,
                              ),
                            ),
                          ),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: _selectedDraftIds.isEmpty
                                ? null
                                : _approveProposal,
                            child: Text(
                              _proposal!.draftProject != null
                                  ? 'Approve Project & ${_selectedDraftIds.length} Task(s)'
                                  : 'Approve & Add ${_selectedDraftIds.length} Task(s)',
                            ),
                          ),
                        ),
                      ] else if (_proposal!.proposedDueDateUpdates.isNotEmpty) ...[
                        if (_proposal!.narrativeAnalysis != null)
                          Text(
                            _proposal!.narrativeAnalysis!,
                            style: TextStyle(
                              color: palette.secondaryText,
                              fontSize: 13,
                              height: 1.45,
                            ),
                          ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: _approveProposal,
                            child: Text(
                              'Apply ${_proposal!.proposedDueDateUpdates.length} New Due Date(s)',
                            ),
                          ),
                        ),
                      ] else if (_proposal!.narrativeAnalysis != null) ...[
                        Text(
                          _proposal!.narrativeAnalysis!,
                          style: TextStyle(
                            color: palette.secondaryText,
                            fontSize: 13.5,
                            height: 1.45,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
