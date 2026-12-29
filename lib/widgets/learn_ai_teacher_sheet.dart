import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../screens/ai_core_settings_screen.dart';
import '../services/learn_intelligence_engine.dart';
import '../theme/app_tokens.dart';
import '../theme/learn_design_system.dart';
import 'formatted_study_text.dart';

/// CloudeX Learn AI Teacher Assistant Sheet.
/// Powered exclusively by the centralized CloudeX AI Core SDK via
/// [LearnAiTeacherService] (zero duplicate provider integrations).
class LearnAiTeacherSheet extends StatefulWidget {
  final String courseTitle;
  final String chapterTitle;
  final String subtopicTitle;
  final String sourceContext;
  final String langCode;

  const LearnAiTeacherSheet({
    super.key,
    required this.courseTitle,
    required this.chapterTitle,
    required this.subtopicTitle,
    required this.sourceContext,
    this.langCode = 'en',
  });

  static Future<void> show(
    BuildContext context, {
    required String courseTitle,
    required String chapterTitle,
    required String subtopicTitle,
    required String sourceContext,
    String langCode = 'en',
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => LearnAiTeacherSheet(
        courseTitle: courseTitle,
        chapterTitle: chapterTitle,
        subtopicTitle: subtopicTitle,
        sourceContext: sourceContext,
        langCode: langCode,
      ),
    );
  }

  @override
  State<LearnAiTeacherSheet> createState() => _LearnAiTeacherSheetState();
}

class _LearnAiTeacherSheetState extends State<LearnAiTeacherSheet> {
  final TextEditingController _questionCtrl = TextEditingController();
  bool _loading = false;
  String? _answer;
  String? _error;

  @override
  void dispose() {
    _questionCtrl.dispose();
    super.dispose();
  }

  Future<void> _ask(String prompt) async {
    final q = prompt.trim();
    if (q.isEmpty || _loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final reply = await LearnAiTeacherService.explainConcept(
        courseTitle: widget.courseTitle,
        chapterTitle: widget.chapterTitle,
        subtopicOrConcept: widget.subtopicTitle,
        sourceContext: widget.sourceContext,
        studentQuestion: q,
        langCode: widget.langCode,
      );
      if (!mounted) return;
      setState(() {
        _answer = reply;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final accent = palette.primaryAccent;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      margin: EdgeInsets.only(top: 64, bottom: bottomInset),
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
      decoration: BoxDecoration(
        color: palette.background,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border.all(color: palette.border),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: palette.border,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(CupertinoIcons.sparkles, color: accent, size: 20),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'AI Teacher Assistant',
                        style: TextStyle(
                          color: palette.primaryText,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        'Powered by CloudeX AI Core · ${widget.subtopicTitle}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.mutedText,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).push(
                    CupertinoPageRoute(
                        builder: (_) => const AiCoreSettingsScreen()),
                  ),
                  child: const Text('AI Core'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _quickChip(
                  palette,
                  accent,
                  'Explain Simpler',
                  () => _ask(
                    'Explain this subtopic from zero basics using a clear everyday analogy.',
                  ),
                ),
                _quickChip(
                  palette,
                  accent,
                  'Extra Worked Example',
                  () => _ask(
                    'Give me one new step-by-step worked example with verification and common mistakes.',
                  ),
                ),
                _quickChip(
                  palette,
                  accent,
                  'Common Traps',
                  () => _ask(
                    'What are the top 3 mistakes students make in this subtopic and how do I avoid them?',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _questionCtrl,
                    decoration: InputDecoration(
                      hintText: 'Ask anything about this subtopic...',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(13),
                      ),
                      isDense: true,
                    ),
                    onSubmitted: _ask,
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _loading ? null : () => _ask(_questionCtrl.text),
                  child: _loading
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Ask'),
                ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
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
            if (_answer != null) ...[
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: palette.primarySurface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: palette.border),
                ),
                child: FormattedStudyText(
                  text: _answer!,
                  colors: LearnColors.of(context),
                  baseStyle: TextStyle(
                    color: palette.primaryText,
                    fontSize: 13.5,
                    height: 1.5,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _quickChip(
    AppPalette palette,
    Color accent,
    String label,
    VoidCallback onTap,
  ) {
    return InkWell(
      borderRadius: BorderRadius.circular(99),
      onTap: _loading ? null : onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: accent.withValues(alpha: 0.3)),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: accent,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
