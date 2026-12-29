import 'package:flutter/material.dart';
import '../models/codelab_engine.dart';
import '../theme/learn_design_system.dart';

/// Part 9: CodeLab Interactive Programming Workspace.
/// Provides language selection, line-numbered monospaced editor, Input/Output
/// consoles, Run & Reset controls, Test Case results, and Execution Time.
class CodeLabWorkspaceWidget extends StatefulWidget {
  final CodeLabLanguage initialLanguage;
  final CodeLabActivityType activityType;
  final String starterCode;
  final List<CodeLabTestCase> testCases;
  final LearnColors colors;
  final bool readOnly;
  final ValueChanged<String>? onCodeChanged;
  final ValueChanged<CodeLabRunResult>? onRunCompleted;

  const CodeLabWorkspaceWidget({
    super.key,
    this.initialLanguage = CodeLabLanguage.python,
    this.activityType = CodeLabActivityType.codeEditor,
    this.starterCode = 'x = 4\ny = x * 3\nprint(y)',
    this.testCases = const [],
    required this.colors,
    this.readOnly = false,
    this.onCodeChanged,
    this.onRunCompleted,
  });

  @override
  State<CodeLabWorkspaceWidget> createState() => _CodeLabWorkspaceWidgetState();
}

class _CodeLabWorkspaceWidgetState extends State<CodeLabWorkspaceWidget> {
  late CodeLabLanguage _language;
  late TextEditingController _codeCtrl;
  late TextEditingController _stdinCtrl;
  CodeLabRunResult? _lastRun;

  @override
  void initState() {
    super.initState();
    _language = widget.initialLanguage;
    _codeCtrl = TextEditingController(text: widget.starterCode);
    _stdinCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    _stdinCtrl.dispose();
    super.dispose();
  }

  void _runCode() {
    final res = CodeLabSandboxEngine.execute(
      language: _language,
      source: _codeCtrl.text,
      stdin: _stdinCtrl.text,
      testCases: widget.testCases,
    );
    setState(() => _lastRun = res);
    widget.onRunCompleted?.call(res);
  }

  void _resetCode() {
    setState(() {
      _codeCtrl.text = widget.starterCode;
      _lastRun = null;
    });
    widget.onCodeChanged?.call(widget.starterCode);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final lineCount = _codeCtrl.text.split('\n').length.clamp(1, 50);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Header: Activity Badge + Language Selector + Run/Reset
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: c.accentSoft,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                widget.activityType.title,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: c.accent,
                ),
              ),
            ),
            DropdownButton<CodeLabLanguage>(
              value: _language,
              underline: const SizedBox.shrink(),
              items: [
                for (final lang in CodeLabLanguage.values)
                  DropdownMenuItem(
                    value: lang,
                    child: Text(lang.label,
                        style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: c.textPrimary)),
                  ),
              ],
              onChanged: widget.readOnly
                  ? null
                  : (v) {
                      if (v != null) setState(() => _language = v);
                    },
            ),
          ],
        ),
        if (!_language.supportsOfflineSandbox) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: c.warningSoft,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: c.warning),
            ),
            child: Text(
              '${_language.label} requires an online sandboxed compiler to execute. Offline mode checks structure only.',
              style: TextStyle(fontSize: 12.5, color: c.textPrimary),
            ),
          ),
        ],
        const SizedBox(height: 8),
        // Line-numbered monospaced editor
        Container(
          decoration: BoxDecoration(
            color: c.isDark ? const Color(0xFF0D1117) : const Color(0xFF182235),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: c.border),
          ),
          padding: const EdgeInsets.all(10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (int i = 1; i <= lineCount; i++)
                    Text(
                      '$i',
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 13,
                        height: 1.48,
                        color: Colors.white38,
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _codeCtrl,
                  enabled: !widget.readOnly,
                  maxLines: null,
                  minLines: 5,
                  onChanged: (v) {
                    widget.onCodeChanged?.call(v);
                    setState(() {});
                  },
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 13.5,
                    height: 1.48,
                    color: Color(0xFFE6EDF3),
                  ),
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        // Stdin & Action Bar
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _stdinCtrl,
                enabled: !widget.readOnly,
                decoration: InputDecoration(
                  hintText: 'Input console (comma/newline separated)',
                  isDense: true,
                  filled: true,
                  fillColor: c.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: widget.readOnly ? null : _resetCode,
              icon: const Icon(Icons.refresh_rounded, size: 17),
              label: const Text('Reset'),
            ),
            const SizedBox(width: 6),
            FilledButton.icon(
              onPressed: _runCode,
              icon: const Icon(Icons.play_arrow_rounded, size: 18),
              label: const Text('Run'),
            ),
          ],
        ),
        if (_lastRun != null) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _lastRun!.success ? c.successSoft : c.dangerSoft,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: _lastRun!.success ? c.success : c.danger,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      _lastRun!.success ? 'Output Console' : 'Execution Notice',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: c.textPrimary,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${_lastRun!.executionTimeMs} ms',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11.5,
                        color: c.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                SelectableText(
                  _lastRun!.errorMessage ??
                      (_lastRun!.stdout.isEmpty
                          ? '(no output)'
                          : _lastRun!.stdout),
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 13,
                    color: c.textPrimary,
                  ),
                ),
                if (_lastRun!.testResults.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final tr in _lastRun!.testResults)
                        Chip(
                          avatar: Icon(
                            tr.passed
                                ? Icons.check_circle_rounded
                                : Icons.cancel_rounded,
                            size: 16,
                            color: tr.passed ? c.success : c.danger,
                          ),
                          label: Text(
                            tr.isHidden ? '${tr.name} (Hidden)' : tr.name,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

