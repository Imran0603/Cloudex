import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../../screens/ai_core_settings_screen.dart';
import '../../services/system_notice_service.dart';
import '../../theme/app_tokens.dart';
import '../engines/task_ai_assistant.dart';
import '../services/task_store.dart';

/// AI Task Assistant powered strictly by CloudeX AI Core.
/// All AI suggestions are displayed as Draft Proposals requiring explicit user
/// approval before modifying tasks, with one-tap Undo support.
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

class _TaskAiAssistantSheetState extends State<TaskAiAssistantSheet> {
  final TextEditingController _promptCtrl = TextEditingController();
  final TaskAiAssistant _assistant = TaskAiAssistant();
  final CloudeXTaskStore _store = CloudeXTaskStore.instance;

  bool _loading = false;
  String? _error;
  AiTaskProposal? _proposal;

  @override
  void dispose() {
    _promptCtrl.dispose();
    super.dispose();
  }

  Future<void> _runDraftFromNotes() async {
    final text = _promptCtrl.text.trim();
    if (text.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
      _proposal = null;
    });
    try {
      final prop = await _assistant.draftTasksFromNaturalLanguage(
        input: text,
        ownerId: widget.ownerId,
      );
      if (mounted) {
        setState(() {
          _proposal = prop;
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

  Future<void> _runRiskAnalysis() async {
    setState(() {
      _loading = true;
      _error = null;
      _proposal = null;
    });
    try {
      final prop = await _assistant.analyzeWorkloadAndRisks(
        activeTasks: _store.activeTasks,
      );
      if (mounted) {
        setState(() {
          _proposal = prop;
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

  Future<void> _approveDraftTasks() async {
    final prop = _proposal;
    if (prop == null || prop.draftTasks.isEmpty) return;
    for (final draft in prop.draftTasks) {
      await _store.addTask(draft);
    }
    if (!mounted) return;
    Navigator.pop(context);
    SystemNoticeService.instance.show(
      'Approved and added ${prop.draftTasks.length} AI-drafted task(s).',
      type: SystemNoticeType.success,
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.85,
        ),
        decoration: BoxDecoration(
          color: palette.primarySurface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SafeArea(
          top: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'AI Task Assistant (AI Core)',
                    style: TextStyle(
                      color: palette.primaryText,
                      fontSize: 17.5,
                      fontWeight: FontWeight.w700,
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
              Text(
                'Powered by your centralized CloudeX AI Core providers. All suggestions appear as drafts requiring your approval.',
                style: TextStyle(color: palette.secondaryText, fontSize: 12.5),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _promptCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  hintText:
                      'Paste meeting notes, a project goal, or natural-language tasks...',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      onPressed: _loading ? null : _runDraftFromNotes,
                      child: const Text('Draft Tasks'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _loading ? null : _runRiskAnalysis,
                      child: const Text('Analyze Workload'),
                    ),
                  ),
                ],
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
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: palette.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'AI DRAFT PROPOSAL · ${_proposal!.modelUsed}',
                        style: TextStyle(
                          color: palette.mutedText,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _proposal!.summary,
                        style: TextStyle(
                          color: palette.primaryText,
                          fontWeight: FontWeight.w700,
                          fontSize: 14.5,
                        ),
                      ),
                      const SizedBox(height: 6),
                      if (_proposal!.draftTasks.isNotEmpty) ...[
                        for (final t in _proposal!.draftTasks)
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(t.title),
                            subtitle: Text(
                                '${t.priority.name.toUpperCase()} · ${t.estimatedMinutes}m · ${t.category}'),
                          ),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: _approveDraftTasks,
                            child: Text(
                                'Approve & Add ${_proposal!.draftTasks.length} Task(s)'),
                          ),
                        ),
                      ] else if (_proposal!.narrativeAnalysis != null) ...[
                        Text(
                          _proposal!.narrativeAnalysis!,
                          style: TextStyle(
                            color: palette.secondaryText,
                            fontSize: 13.5,
                            height: 1.4,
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
