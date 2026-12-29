import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/codelab_engine.dart';
import '../models/flowchart_model.dart';
import '../models/pseudocode_engine.dart';
import '../theme/learn_design_system.dart';

/// Dedicated Interactive Pseudocode Editor (Section 9).
/// Supports monospaced editing, line numbers, keyword quick-insert chips,
/// indentation, insert/delete lines, undo/redo, copy/paste, clear,
/// real-time syntax validation, and Pseudocode -> Flowchart generation.
class PseudocodeEditorWidget extends StatefulWidget {
  final String initialCode;
  final List<String> expectedPseudocode;
  final ValueChanged<String>? onChanged;
  final ValueChanged<FlowchartGraph>? onGenerateFlowchart;
  final String lang;
  final bool readOnly;

  const PseudocodeEditorWidget({
    super.key,
    this.initialCode = 'START\n  \nEND',
    this.expectedPseudocode = const [],
    this.onChanged,
    this.onGenerateFlowchart,
    this.lang = 'en',
    this.readOnly = false,
  });

  @override
  State<PseudocodeEditorWidget> createState() => _PseudocodeEditorWidgetState();
}

class _PseudocodeEditorWidgetState extends State<PseudocodeEditorWidget> {
  late TextEditingController _controller;
  final TextEditingController _findCtrl = TextEditingController();
  final TextEditingController _replaceCtrl = TextEditingController();
  final List<String> _undoStack = [];
  final List<String> _redoStack = [];
  String _lastCommitted = '';
  PseudocodeParseResult? _validationResult;
  bool _showHighlightedPreview = false;
  bool _showFindReplace = false;
  CodeLabRunResult? _traceResult;

  static const List<String> _keywords = [
    'START',
    'END',
    'INPUT',
    'OUTPUT',
    'SET',
    'IF  THEN',
    'ELSE',
    'ENDIF',
    'WHILE  DO',
    'ENDWHILE',
    'FOR  TO ',
    'ENDFOR',
    'REPEAT',
    'UNTIL ',
    'AND',
    'OR',
    'NOT',
    'CALL',
    'RETURN',
  ];

  bool get _isMs => widget.lang == 'ms';

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialCode);
    _lastCommitted = widget.initialCode;
  }

  @override
  void didUpdateWidget(covariant PseudocodeEditorWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialCode != widget.initialCode &&
        widget.initialCode != _controller.text) {
      _controller.text = widget.initialCode;
      _lastCommitted = widget.initialCode;
      _validationResult = null;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _findCtrl.dispose();
    _replaceCtrl.dispose();
    super.dispose();
  }

  void _runTrace() {
    final res = CodeLabSandboxEngine.execute(
      language: CodeLabLanguage.pseudocode,
      source: _controller.text,
    );
    setState(() => _traceResult = res);
  }

  void _replaceAllOccurrences() {
    final query = _findCtrl.text;
    if (query.isEmpty || widget.readOnly) return;
    final next = _controller.text.replaceAll(query, _replaceCtrl.text);
    _recordTextChange(next);
    _controller.text = next;
  }

  void _recordTextChange(String next, {bool recordUndo = true}) {
    if (recordUndo && next != _lastCommitted) {
      _undoStack.add(_lastCommitted);
      if (_undoStack.length > 40) _undoStack.removeAt(0);
      _redoStack.clear();
    }
    _lastCommitted = next;
    widget.onChanged?.call(next);
  }

  void _applyEdit(String next, {int? cursorOffset}) {
    _recordTextChange(next);
    _controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(
        offset: (cursorOffset ?? next.length).clamp(0, next.length),
      ),
    );
    setState(() {});
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    HapticFeedback.selectionClick();
    _redoStack.add(_controller.text);
    final prev = _undoStack.removeLast();
    _lastCommitted = prev;
    _controller.text = prev;
    widget.onChanged?.call(prev);
    setState(() {});
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    HapticFeedback.selectionClick();
    _undoStack.add(_controller.text);
    final next = _redoStack.removeLast();
    _lastCommitted = next;
    _controller.text = next;
    widget.onChanged?.call(next);
    setState(() {});
  }

  void _insertToken(String token) {
    if (widget.readOnly) return;
    HapticFeedback.selectionClick();
    final sel = _controller.selection;
    final text = _controller.text;
    final start = sel.isValid ? sel.start : text.length;
    final end = sel.isValid ? sel.end : text.length;
    final prefix = (start > 0 && text[start - 1] != '\n' && text[start - 1] != ' ')
        ? ' '
        : '';
    final inserted = '$prefix$token';
    final next = text.replaceRange(start, end, inserted);
    _applyEdit(next, cursorOffset: start + inserted.length);
  }

  void _indentCurrentLine({bool outdent = false}) {
    if (widget.readOnly) return;
    final text = _controller.text;
    final pos = _controller.selection.isValid
        ? _controller.selection.baseOffset
        : text.length;
    final lineStart = text.lastIndexOf('\n', pos > 0 ? pos - 1 : 0) + 1;
    if (!outdent) {
      final next = text.replaceRange(lineStart, lineStart, '  ');
      _applyEdit(next, cursorOffset: pos + 2);
    } else if (text.substring(lineStart).startsWith('  ')) {
      final next = text.replaceRange(lineStart, lineStart + 2, '');
      _applyEdit(next, cursorOffset: (pos - 2).clamp(lineStart, next.length));
    }
  }

  void _insertBlankLine() {
    if (widget.readOnly) return;
    final text = _controller.text;
    final pos = _controller.selection.isValid
        ? _controller.selection.baseOffset
        : text.length;
    final lineEnd = text.indexOf('\n', pos);
    final insertAt = lineEnd == -1 ? text.length : lineEnd;
    final next = text.replaceRange(insertAt, insertAt, '\n  ');
    _applyEdit(next, cursorOffset: insertAt + 3);
  }

  void _deleteCurrentLine() {
    if (widget.readOnly) return;
    final text = _controller.text;
    final lines = text.split('\n');
    if (lines.length <= 1) {
      _applyEdit('');
      return;
    }
    final pos = _controller.selection.isValid
        ? _controller.selection.baseOffset
        : text.length;
    final before = text.substring(0, pos.clamp(0, text.length));
    final lineIdx = '\n'.allMatches(before).length.clamp(0, lines.length - 1);
    lines.removeAt(lineIdx);
    _applyEdit(lines.join('\n'));
  }

  Future<void> _copyAll() async {
    await Clipboard.setData(ClipboardData(text: _controller.text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(_isMs ? 'Pseudokod disalin.' : 'Pseudocode copied.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _pasteAtCursor() async {
    if (widget.readOnly) return;
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final clip = data?.text;
    if (clip == null || clip.isEmpty) return;
    _insertToken(clip);
  }

  void _clearEditor() {
    if (widget.readOnly) return;
    HapticFeedback.mediumImpact();
    _applyEdit('START\n  \nEND', cursorOffset: 8);
    setState(() => _validationResult = null);
  }

  void _runValidation() {
    HapticFeedback.selectionClick();
    setState(() {
      _validationResult = PseudocodeParser.parse(_controller.text);
    });
  }

  List<TextSpan> _buildHighlightedSpans(String text, LearnColors c) {
    final kwRegex = RegExp(
      r'\b(START|BEGIN|END|STOP|INPUT|READ|OUTPUT|PRINT|DISPLAY|SET|IF|THEN|ELSE IF|ELSEIF|ELSE|ENDIF|WHILE|DO|ENDWHILE|FOR|TO|ENDFOR|REPEAT|UNTIL|AND|OR|NOT|CALL|RETURN)\b',
      caseSensitive: false,
    );
    final spans = <TextSpan>[];
    int last = 0;
    for (final match in kwRegex.allMatches(text)) {
      if (match.start > last) {
        spans.add(TextSpan(
          text: text.substring(last, match.start),
          style: TextStyle(color: c.textPrimary),
        ));
      }
      spans.add(TextSpan(
        text: match.group(0),
        style: TextStyle(
          color: c.accent,
          fontWeight: FontWeight.w700,
        ),
      ));
      last = match.end;
    }
    if (last < text.length) {
      spans.add(TextSpan(
        text: text.substring(last),
        style: TextStyle(color: c.textPrimary),
      ));
    }
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final lines = _controller.text.split('\n');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Pure #000000 Terminal Pseudocode Editor (matching global Linux/Arduino code style)
        Container(
          decoration: BoxDecoration(
            color: const Color(0xFF000000),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFF1E242E)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Slim icon-only action strip
              if (!widget.readOnly)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: const BoxDecoration(
                    color: Color(0xFF0A0D12),
                    border:
                        Border(bottom: BorderSide(color: Color(0xFF1A1F28))),
                  ),
                  child: Row(
                    children: [
                      const Text(
                        'PSEUDOCODE',
                        style: TextStyle(
                          fontFamily: 'Roboto Mono',
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                          color: Color(0xFF6A737D),
                        ),
                      ),
                      const Spacer(),
                      _IconMiniBtn(
                        icon: CupertinoIcons.arrow_uturn_left,
                        enabled: _undoStack.isNotEmpty,
                        onTap: _undo,
                      ),
                      const SizedBox(width: 6),
                      _IconMiniBtn(
                        icon: CupertinoIcons.arrow_uturn_right,
                        enabled: _redoStack.isNotEmpty,
                        onTap: _redo,
                      ),
                      const SizedBox(width: 6),
                      _IconMiniBtn(
                        icon: CupertinoIcons.increase_indent,
                        enabled: true,
                        onTap: () => _indentCurrentLine(outdent: false),
                      ),
                      const SizedBox(width: 6),
                      _IconMiniBtn(
                        icon: CupertinoIcons.decrease_indent,
                        enabled: true,
                        onTap: () => _indentCurrentLine(outdent: true),
                      ),
                      const SizedBox(width: 6),
                      _IconMiniBtn(
                        icon: CupertinoIcons.trash,
                        enabled: true,
                        onTap: _clearEditor,
                      ),
                    ],
                  ),
                ),
              // Editor body with line numbers
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 10, 12, 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 1, right: 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          for (int i = 0; i < lines.length; i++)
                            SizedBox(
                              height: 19.5,
                              child: Text(
                                '${i + 1}',
                                style: const TextStyle(
                                  fontFamily: 'Roboto Mono',
                                  fontSize: 13,
                                  height: 1.45,
                                  color: Color(0xFFB3B3B3),
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: TextField(
                        controller: _controller,
                        readOnly: widget.readOnly,
                        maxLines: null,
                        minLines: 6,
                        keyboardType: TextInputType.multiline,
                        style: const TextStyle(
                          fontFamily: 'Roboto Mono',
                          fontSize: 13.5,
                          height: 1.45,
                          color: Color(0xFFCCCCCC),
                        ),
                        decoration: const InputDecoration(
                          isDense: true,
                          contentPadding: EdgeInsets.zero,
                          border: InputBorder.none,
                          hintText: 'START\n  INPUT name\n  OUTPUT name\nEND',
                          hintStyle: TextStyle(
                            fontFamily: 'Roboto Mono',
                            color: Color(0xFF4B5563),
                          ),
                        ),
                        onChanged: (val) {
                          _recordTextChange(val);
                          setState(() {});
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (!widget.readOnly) ...[
          const SizedBox(height: 10),
          // Clean monochrome keyword quick-insert bar
          SizedBox(
            height: 30,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _keywords.length,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (ctx, i) {
                final kw = _keywords[i];
                return GestureDetector(
                  onTap: () => _insertToken(kw),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: c.isDark
                          ? const Color(0xFF181F2C)
                          : const Color(0xFFE6ECF4),
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(
                        color: c.isDark
                            ? const Color(0xFF2B3445)
                            : const Color(0xFFCBD5E1),
                      ),
                    ),
                    child: Text(
                      kw.trim(),
                      style: TextStyle(
                        fontFamily: 'Roboto Mono',
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
        if (widget.onGenerateFlowchart != null) ...[
          const SizedBox(height: 10),
          _ActionPill(
            icon: CupertinoIcons.arrow_branch,
            label: _isMs ? 'Jana Carta Alir' : 'Generate Flowchart',
            c: c,
            onTap: () {
              HapticFeedback.mediumImpact();
              final graph =
                  PseudocodeFlowchartConverter.toFlowchart(_controller.text);
              widget.onGenerateFlowchart!(graph);
            },
          ),
        ],

        // Validation Diagnostics
        if (_validationResult != null) ...[
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _validationResult!.isValidSyntax
                  ? c.successSoft
                  : c.dangerSoft,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: (_validationResult!.isValidSyntax ? c.success : c.danger)
                    .withValues(alpha: 0.35),
              ),
            ),
            child: _validationResult!.isValidSyntax
                ? Row(
                    children: [
                      Icon(CupertinoIcons.check_mark_circled_solid,
                          color: c.success, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _isMs
                              ? 'Sintaks pseudokod sah! Pemboleh ubah: ${_validationResult!.variables.join(", ")}'
                              : 'Syntax valid! Variables: ${_validationResult!.variables.isEmpty ? "none" : _validationResult!.variables.join(", ")}',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: c.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final diag in _validationResult!.errors) ...[
                        Text(
                          diag.format(widget.lang),
                          style: TextStyle(
                            fontSize: 12.5,
                            color: c.textPrimary,
                            height: 1.38,
                          ),
                        ),
                        if (diag != _validationResult!.errors.last)
                          const Divider(height: 12),
                      ],
                    ],
                  ),
          ),
        ],
      ],
    );
  }
}

class _ToolBtn extends StatelessWidget {
  final IconData icon;
  final String label;
  final LearnColors c;
  final bool enabled;
  final VoidCallback onTap;

  const _ToolBtn({
    required this.icon,
    required this.label,
    required this.c,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: enabled ? onTap : null,
      child: Opacity(
        opacity: enabled ? 1.0 : 0.4,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: c.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 13, color: c.textPrimary),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: c.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final LearnColors c;
  final bool highlighted;
  final VoidCallback onTap;

  const _ActionPill({
    required this.icon,
    required this.label,
    required this.c,
    this.highlighted = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: highlighted ? c.accent : c.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: highlighted ? c.accent : c.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color: highlighted ? Colors.white : c.accent,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: highlighted ? Colors.white : c.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _IconMiniBtn extends StatelessWidget {
  final IconData icon;
  final bool enabled;
  final VoidCallback onTap;

  const _IconMiniBtn({
    required this.icon,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: enabled ? onTap : null,
      child: Opacity(
        opacity: enabled ? 1.0 : 0.3,
        child: Container(
          width: 26,
          height: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: const Color(0xFF161B24),
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: const Color(0xFF262E3D)),
          ),
          child: Icon(icon, size: 13.5, color: const Color(0xFFCCCCCC)),
        ),
      ),
    );
  }
}
