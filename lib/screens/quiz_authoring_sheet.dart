import 'package:flutter/material.dart';
import '../models/btx_capability_registry.dart';
import '../models/quiz_evaluation_engine.dart';
import '../models/quiz_learning_model.dart';
import '../theme/learn_design_system.dart';
import '../widgets/quiz_renderers/quiz_renderer_base.dart';
import '../widgets/quiz_renderers/quiz_renderer_dispatcher.dart';

/// Part 12: Question Authoring & Live Preview Sheet.
/// Allows creators to configure question type (all 61 types), EN/MS text,
/// difficulty, instructions, accepted answers, rubric, calculator permission,
/// validate consistency, and test a live learner preview.
class QuizQuestionAuthoringSheet extends StatefulWidget {
  final QuizQuestion? initialQuestion;
  final ValueChanged<QuizQuestion> onSave;

  const QuizQuestionAuthoringSheet({
    super.key,
    this.initialQuestion,
    required this.onSave,
  });

  @override
  State<QuizQuestionAuthoringSheet> createState() =>
      _QuizQuestionAuthoringSheetState();
}

class _QuizQuestionAuthoringSheetState
    extends State<QuizQuestionAuthoringSheet> {
  late String _canonicalTypeId;
  late String _difficulty;
  late String _calcPermission;
  bool _showPreview = false;

  late final TextEditingController _questionEnCtrl;
  late final TextEditingController _questionMsCtrl;
  late final TextEditingController _instructionsCtrl;
  late final TextEditingController _acceptedCtrl;
  late final TextEditingController _explanationCtrl;
  late final TextEditingController _rubricCtrl;

  String? _validationError;

  @override
  void initState() {
    super.initState();
    final q = widget.initialQuestion;
    _canonicalTypeId = q?.effectiveCanonicalTypeId ?? 'multiple_choice';
    _difficulty = q?.difficulty ?? 'Medium';
    _calcPermission =
        q?.interactionData?['calculatorPermission']?.toString() ?? 'allowed';
    _questionEnCtrl = TextEditingController(text: q?.question ?? '');
    _questionMsCtrl =
        TextEditingController(text: q?.questionLocalized?['ms'] ?? '');
    _instructionsCtrl = TextEditingController(text: q?.instructions ?? '');
    _acceptedCtrl =
        TextEditingController(text: q?.acceptableAnswers.join(', ') ?? '');
    _explanationCtrl = TextEditingController(text: q?.explanation ?? '');
    _rubricCtrl = TextEditingController(text: q?.rubric ?? '');
  }

  @override
  void dispose() {
    _questionEnCtrl.dispose();
    _questionMsCtrl.dispose();
    _instructionsCtrl.dispose();
    _acceptedCtrl.dispose();
    _explanationCtrl.dispose();
    _rubricCtrl.dispose();
    super.dispose();
  }

  QuizQuestion _buildDraftQuestion() {
    final cap = BtxCapabilityRegistry.lookup(_canonicalTypeId);
    final accepted = _acceptedCtrl.text
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    return QuizQuestion(
      id: widget.initialQuestion?.id ??
          'auth_${DateTime.now().millisecondsSinceEpoch}',
      question: _questionEnCtrl.text.trim(),
      type: cap?.quizQuestionType ?? QuizQuestionType.multipleChoice,
      canonicalTypeId: _canonicalTypeId,
      difficulty: _difficulty,
      instructions: _instructionsCtrl.text.trim().isEmpty
          ? null
          : _instructionsCtrl.text.trim(),
      options: widget.initialQuestion?.options.isNotEmpty == true
          ? widget.initialQuestion!.options
          : const ['Option A', 'Option B', 'Option C', 'Option D'],
      correctOptionIndex: widget.initialQuestion?.correctOptionIndex ?? 0,
      acceptableAnswers: accepted,
      explanation: _explanationCtrl.text.trim(),
      rubric: _rubricCtrl.text.trim().isEmpty ? null : _rubricCtrl.text.trim(),
      questionLocalized: {
        'en': _questionEnCtrl.text.trim(),
        if (_questionMsCtrl.text.trim().isNotEmpty)
          'ms': _questionMsCtrl.text.trim(),
      },
      interactionData: {
        ...?widget.initialQuestion?.interactionData,
        'calculatorPermission': _calcPermission,
      },
    );
  }

  void _validateAndSave() {
    if (_questionEnCtrl.text.trim().isEmpty) {
      setState(() => _validationError = 'Question prompt (EN) is required.');
      return;
    }
    if (_explanationCtrl.text.trim().isEmpty) {
      setState(() => _validationError =
          'Explanation is required so learners understand why.');
      return;
    }
    setState(() => _validationError = null);
    widget.onSave(_buildDraftQuestion());
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final draft = _buildDraftQuestion();

    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        backgroundColor: c.surface,
        title: Text('Question Authoring',
            style: TextStyle(color: c.textPrimary, fontWeight: FontWeight.w700)),
        actions: [
          TextButton.icon(
            onPressed: () => setState(() => _showPreview = !_showPreview),
            icon: Icon(_showPreview ? Icons.edit_outlined : Icons.visibility_outlined),
            label: Text(_showPreview ? 'Edit' : 'Live Preview'),
          ),
          FilledButton(
            onPressed: _validateAndSave,
            child: const Text('Save'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: _showPreview
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    draft.question.isEmpty ? '(Untitled Question)' : draft.question,
                    style: LearnTypography.title(c),
                  ),
                  const SizedBox(height: 12),
                  QuizRendererDispatcher(
                    props: QuizRendererProps(
                      question: draft,
                      lang: 'en',
                      colors: c,
                      phase: QuizInteractionPhase.initial,
                      response: const {},
                      onResponseChanged: (_) {},
                    ),
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_validationError != null) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: c.dangerSoft,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: c.danger),
                      ),
                      child: Text(_validationError!,
                          style: TextStyle(
                              color: c.danger, fontWeight: FontWeight.w600)),
                    ),
                    const SizedBox(height: 12),
                  ],
                  DropdownButtonFormField<String>(
                    initialValue: _canonicalTypeId,
                    decoration: const InputDecoration(
                      labelText: 'Question Type (61 Types)',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final cap in BtxCapabilityRegistry.allCapabilities)
                        DropdownMenuItem(
                          value: cap.typeId,
                          child: Text('${cap.number}. ${cap.titleEn}'),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _canonicalTypeId = v);
                    },
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _difficulty,
                          decoration: const InputDecoration(
                            labelText: 'Difficulty',
                            border: OutlineInputBorder(),
                          ),
                          items: const ['Easy', 'Medium', 'Hard']
                              .map((d) =>
                                  DropdownMenuItem(value: d, child: Text(d)))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setState(() => _difficulty = v);
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _calcPermission,
                          decoration: const InputDecoration(
                            labelText: 'Calculator',
                            border: OutlineInputBorder(),
                          ),
                          items: const [
                            DropdownMenuItem(
                                value: 'allowed', child: Text('Allowed')),
                            DropdownMenuItem(
                                value: 'not_allowed',
                                child: Text('Not Allowed')),
                            DropdownMenuItem(
                                value: 'selected_sections',
                                child: Text('Selected Sections')),
                          ],
                          onChanged: (v) {
                            if (v != null) setState(() => _calcPermission = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _questionEnCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Question Prompt (English) *',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _questionMsCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Question Prompt (Bahasa Melayu)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _instructionsCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Learner Instructions',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _acceptedCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Accepted Answers / Keywords (comma-separated)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _rubricCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Rubric / Marking Criteria',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _explanationCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Concept Explanation *',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
