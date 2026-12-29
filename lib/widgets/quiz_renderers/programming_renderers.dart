import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../models/codelab_engine.dart';
import '../../models/flowchart_model.dart';
import '../coding_block_puzzle_widget.dart';
import '../flowchart_builder_widget.dart';
import '../formatted_study_text.dart';
import '../pseudocode_editor_widget.dart';
import 'quiz_renderer_base.dart';

/// Category F (36-46): Programming, Pseudocode & Flowchart Renderers.
/// Types: predict_output, find_bug, code_ordering, code_tracing,
/// pseudocode_completion, flowchart_builder, code_to_flowchart,
/// flowchart_to_pseudocode, pseudocode_to_flowchart, flowchart_error_correction,
/// block_based_programming.
class ProgrammingQuestionRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const ProgrammingQuestionRenderer({super.key, required this.props});

  @override
  Widget build(BuildContext context) {
    final typeId = props.question.effectiveCanonicalTypeId;
    switch (typeId) {
      case 'find_bug':
        return _FindBugRenderer(props: props);
      case 'code_ordering':
        return _CodeOrderingRenderer(props: props);
      case 'code_tracing':
        return _CodeTracingRenderer(props: props);
      case 'pseudocode_completion':
      case 'flowchart_to_pseudocode':
        return _PseudocodeRenderer(
          props: props,
          showStarterFlowchart: typeId == 'flowchart_to_pseudocode',
        );
      case 'flowchart_builder':
      case 'code_to_flowchart':
      case 'pseudocode_to_flowchart':
      case 'flowchart_error_correction':
        return _FlowchartRenderer(props: props, typeId: typeId);
      case 'block_based_programming':
        return _BlockBasedProgrammingRenderer(props: props);
      case 'code_write_run':
        return _CodeWriteRunRenderer(props: props);
      case 'predict_output':
      default:
        return _PredictOutputRenderer(props: props);
    }
  }
}

class _PredictOutputRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _PredictOutputRenderer({required this.props});

  @override
  Widget build(BuildContext context) {
    final c = props.colors;
    final code = props.question.codeSnippet ?? 'x = 3\ny = x * 2\nprint(y)';
    final langKey = props.question.interactionData?['language']
        ?.toString()
        .toLowerCase();
    final opts = props.question.localizedOptions(props.lang);
    final selected = props.response['selectedIndex'] as int?;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TerminalCodeBlock(code: code, language: langKey),
        const SizedBox(height: 12),
        if (opts.isNotEmpty)
          for (int i = 0; i < opts.length; i++)
            SelectableOptionTile(
              colors: c,
              badgeText: String.fromCharCode(65 + i),
              text: opts[i],
              selected: selected == i,
              isLocked: props.isLocked,
              isCorrectHighlight: props.isLocked
                  ? (i == props.question.correctOptionIndex)
                  : null,
              onTap: () => props.onResponseChanged({
                ...props.response,
                'selectedIndex': i,
              }),
            )
        else
          TextFormField(
            initialValue: props.response['text']?.toString() ?? '',
            enabled: !props.isLocked,
            onChanged: (v) => props.onResponseChanged({
              ...props.response,
              'text': v,
            }),
            decoration: InputDecoration(
              labelText: props.tr('Expected console output', 'Output konsol'),
              filled: true,
              fillColor: c.surface,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
      ],
    );
  }
}

class _FindBugRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _FindBugRenderer({required this.props});

  @override
  Widget build(BuildContext context) {
    final c = props.colors;
    final code = props.question.codeSnippet ??
        'total = 0\nfor i in range(1, 5):\n  total = total * i\nprint(total)';
    final langKey = props.question.interactionData?['language']
        ?.toString()
        .toLowerCase();
    final opts = props.question.localizedOptions(props.lang);
    final selected = props.response['selectedIndex'] as int?;

    if (opts.isNotEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TerminalCodeBlock(code: code, language: langKey),
          const SizedBox(height: 12),
          for (int i = 0; i < opts.length; i++)
            SelectableOptionTile(
              colors: c,
              badgeText: String.fromCharCode(65 + i),
              text: opts[i],
              selected: selected == i,
              isLocked: props.isLocked,
              isCorrectHighlight: props.isLocked
                  ? (i == props.question.correctOptionIndex)
                  : null,
              onTap: () => props.onResponseChanged({
                ...props.response,
                'selectedIndex': i,
              }),
            ),
        ],
      );
    }

    final lines = code.split('\n');
    final selectedLine = selected;
    final correctLine = props.question.correctOptionIndex >= 0 &&
            props.question.correctOptionIndex < lines.length
        ? props.question.correctOptionIndex
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            children: [
              Text(
                props.tr('Tap the line with the bug', 'Ketik baris yang salah'),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: c.textMuted,
                ),
              ),
              const Spacer(),
              if (selectedLine != null)
                Text(
                  'Line ${selectedLine + 1}',
                  style: TextStyle(
                    fontFamily: 'Roboto Mono',
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: c.secondaryBlue,
                  ),
                ),
            ],
          ),
        ),
        TerminalCodeBlock(
          code: code,
          language: langKey,
          selectedLine: selectedLine,
          correctLine: correctLine,
          isLocked: props.isLocked,
          onTapLine: (i) => props.onResponseChanged({
            ...props.response,
            'selectedIndex': i,
          }),
        ),
      ],
    );
  }
}

class _CodeOrderingRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _CodeOrderingRenderer({required this.props});

  @override
  Widget build(BuildContext context) {
    final c = props.colors;
    final available = props.question.localizedOptions(props.lang);
    final current = (props.response['sequence'] as List?)
            ?.map((e) => e.toString())
            .toList() ??
        const <String>[];

    bool? highlight;
    if (props.isLocked && available.isNotEmpty) {
      final expected = props.question.correctOptionIndices.isNotEmpty
          ? props.question.correctOptionIndices
              .where((i) => i >= 0 && i < available.length)
              .map((i) => available[i])
              .toList()
          : available;
      highlight = current.length == expected.length &&
          List.generate(expected.length, (i) => current[i] == expected[i])
              .every((e) => e);
    }

    return CodingBlockPuzzleWidget(
      availableBlocks: available,
      currentSequence: current,
      colors: c,
      lang: props.lang,
      isLocked: props.isLocked,
      isCorrectHighlight: highlight,
      onSequenceChanged: (seq) => props.onResponseChanged({
        ...props.response,
        'sequence': seq,
      }),
    );
  }
}

class _CodeTracingRenderer extends StatefulWidget {
  final QuizRendererProps props;
  const _CodeTracingRenderer({required this.props});

  @override
  State<_CodeTracingRenderer> createState() => _CodeTracingRendererState();
}

class _CodeTracingRendererState extends State<_CodeTracingRenderer> {
  int _activeStep = 0;

  String _inferVarName(String codeLine, String? labelHint) {
    if (labelHint != null && labelHint.trim().isNotEmpty) {
      final short = labelHint.split('(').first.trim();
      if (short.isNotEmpty && short.length <= 12) return short;
    }
    final m = RegExp(r'^\s*(?:SET\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*[+\-*/]?=')
        .firstMatch(codeLine);
    if (m != null) return m.group(1)!;
    return 'val';
  }

  @override
  Widget build(BuildContext context) {
    final props = widget.props;
    final c = props.colors;
    final code = props.question.codeSnippet ?? 'x = 2\ny = x + 3\nx = y * 2';
    final lines = code.replaceAll('\r\n', '\n').split('\n');
    final expectedTrace =
        (props.question.interactionData?['expectedTrace'] as List?)
            ?.map((e) => e.toString().trim())
            .toList();
    final traceLabels =
        (props.question.interactionData?['traceLabels'] as List?)
            ?.map((e) => e.toString())
            .toList();
    final traceVars =
        (props.question.interactionData?['traceVars'] as List?)
            ?.map((e) => e.toString())
            .toList();
    final stepCount = (expectedTrace != null && expectedTrace.isNotEmpty)
        ? expectedTrace.length
        : lines.length.clamp(1, 6);
    final traceValues = List<String>.generate(
      stepCount,
      (i) {
        final list = props.response['traceValues'] as List?;
        return (list != null && i < list.length) ? list[i].toString() : '';
      },
    );

    final rowCount = lines.length >= stepCount ? lines.length : stepCount;

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: const Color(0xFF000000),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFF1E242E), width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Subtle Column Header inside the Terminal
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: const BoxDecoration(
              color: Color(0xFF0A0D12),
              border: Border(bottom: BorderSide(color: Color(0xFF1A1F28))),
            ),
            child: Row(
              children: [
                const SizedBox(width: 28),
                Expanded(
                  child: Text(
                    props.tr('CODE', 'KOD'),
                    style: const TextStyle(
                      fontFamily: 'Roboto Mono',
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8,
                      color: Color(0xFF6A737D),
                    ),
                  ),
                ),
                SizedBox(
                  width: 112,
                  child: Text(
                    props.tr('WATCH', 'NILAI'),
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                      fontFamily: 'Roboto Mono',
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8,
                      color: Color(0xFF6A737D),
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Unified Line-by-Line Code + Inline Watch Input
          for (int i = 0; i < rowCount; i++)
            Builder(builder: (_) {
              final hasCode = i < lines.length;
              final hasStep = i < stepCount;
              final isFocused = !props.isLocked && hasStep && _activeStep == i;
              final expected = (expectedTrace != null && i < expectedTrace.length)
                  ? expectedTrace[i]
                  : null;
              final isRight = props.isLocked &&
                  hasStep &&
                  expected != null &&
                  traceValues[i].trim().toLowerCase() == expected.toLowerCase();
              final isWrong =
                  props.isLocked && hasStep && expected != null && !isRight;

              final varName = (traceVars != null && i < traceVars.length)
                  ? traceVars[i]
                  : _inferVarName(
                      hasCode ? lines[i] : '',
                      (traceLabels != null && i < traceLabels.length)
                          ? traceLabels[i]
                          : null,
                    );

              Color rowBg = Colors.transparent;
              Color barColor = Colors.transparent;
              if (isRight) {
                rowBg = const Color(0xFF0E261A);
                barColor = const Color(0xFF27B86A);
              } else if (isWrong) {
                rowBg = const Color(0xFF2B1416);
                barColor = const Color(0xFFE24B3C);
              } else if (isFocused) {
                rowBg = const Color(0xFF0F2236);
                barColor = const Color(0xFF3898EC);
              }

              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                decoration: BoxDecoration(
                  color: rowBg,
                  border: Border(
                    left: BorderSide(color: barColor, width: 2.5),
                    bottom: i < rowCount - 1
                        ? const BorderSide(color: Color(0xFF12161E), width: 1)
                        : BorderSide.none,
                  ),
                ),
                child: Row(
                  children: [
                    // Line number
                    SizedBox(
                      width: 20,
                      child: Text(
                        '${i + 1}',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontFamily: 'Roboto Mono',
                          fontSize: 13,
                          fontWeight: FontWeight.w400,
                          color: isFocused
                              ? const Color(0xFF3898EC)
                              : const Color(0xFFB3B3B3),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    // Syntax-highlighted code line
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: RichText(
                          text: TextSpan(
                            style: const TextStyle(
                              fontFamily: 'Roboto Mono',
                              fontSize: 13.5,
                              fontWeight: FontWeight.w400,
                              height: 1.28,
                            ),
                            children: TerminalCodeBlock.highlightLineSpans(
                              hasCode ? lines[i] : '',
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (hasStep) ...[
                      const SizedBox(width: 8),
                      // Inline Watch Slot: x = [  ]
                      Text(
                        '$varName =',
                        style: TextStyle(
                          fontFamily: 'Roboto Mono',
                          fontSize: 12.5,
                          color: isFocused
                              ? const Color(0xFF3898EC)
                              : const Color(0xFF8A9199),
                        ),
                      ),
                      const SizedBox(width: 6),
                      SizedBox(
                        width: 58,
                        child: TextFormField(
                          key: ValueKey('trace_${props.question.id}_$i'),
                          initialValue: traceValues[i],
                          enabled: !props.isLocked,
                          textAlign: TextAlign.center,
                          onTap: () => setState(() => _activeStep = i),
                          onChanged: (v) {
                            final next = List<String>.from(traceValues);
                            next[i] = v;
                            props.onResponseChanged({
                              ...props.response,
                              'traceValues': next,
                            });
                          },
                          style: TextStyle(
                            fontFamily: 'Roboto Mono',
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: isRight
                                ? const Color(0xFF27B86A)
                                : isWrong
                                    ? const Color(0xFFE24B3C)
                                    : const Color(0xFFFFFFFF),
                          ),
                          decoration: InputDecoration(
                            hintText: '?',
                            hintStyle: const TextStyle(
                              fontFamily: 'Roboto Mono',
                              color: Color(0xFF4B5563),
                            ),
                            isDense: true,
                            filled: true,
                            fillColor: const Color(0xFF10141B),
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 6),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(5),
                              borderSide: BorderSide(
                                color: isRight
                                    ? const Color(0xFF27B86A)
                                    : isWrong
                                        ? const Color(0xFFE24B3C)
                                        : const Color(0xFF2A3241),
                              ),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(5),
                              borderSide:
                                  const BorderSide(color: Color(0xFF2A3241)),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(5),
                              borderSide: const BorderSide(
                                color: Color(0xFF3898EC),
                                width: 1.5,
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (isWrong && expected != null) ...[
                        const SizedBox(width: 5),
                        Text(
                          expected,
                          style: const TextStyle(
                            fontFamily: 'Roboto Mono',
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF27B86A),
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }
}

class _DebugNavBtn extends StatelessWidget {
  final IconData icon;
  final bool enabled;
  final VoidCallback onTap;

  const _DebugNavBtn({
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
            color: const Color(0xFF232C3C),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Icon(icon, size: 16, color: Colors.white),
        ),
      ),
    );
  }
}

class _PseudocodeRenderer extends StatelessWidget {
  final QuizRendererProps props;
  final bool showStarterFlowchart;
  const _PseudocodeRenderer({
    required this.props,
    this.showStarterFlowchart = false,
  });

  @override
  Widget build(BuildContext context) {
    final lines = (props.response['pseudocode'] as List?)
            ?.map((e) => e.toString())
            .toList() ??
        props.question.starterPseudocode;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showStarterFlowchart && props.question.starterFlowchart != null) ...[
          FlowchartBuilderWidget(
            initialGraph: props.question.starterFlowchart!,
            readOnly: true,
            lang: props.lang,
            height: 220,
          ),
          const SizedBox(height: 10),
        ],
        PseudocodeEditorWidget(
          initialCode: lines.join('\n'),
          expectedPseudocode: props.question.expectedPseudocode,
          readOnly: props.isLocked,
          lang: props.lang,
          onChanged: (nextSource) => props.onResponseChanged({
            ...props.response,
            'pseudocode': nextSource.split('\n'),
          }),
        ),
      ],
    );
  }
}

class _FlowchartRenderer extends StatelessWidget {
  final QuizRendererProps props;
  final String typeId;
  const _FlowchartRenderer({required this.props, required this.typeId});

  @override
  Widget build(BuildContext context) {
    final c = props.colors;
    final graph = props.response['flowchart'] as FlowchartGraph? ??
        props.question.starterFlowchart ??
        const FlowchartGraph();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (typeId == 'code_to_flowchart' &&
            props.question.codeSnippet != null) ...[
          TerminalCodeBlock(
            code: props.question.codeSnippet!,
            language: props.question.interactionData?['language']
                ?.toString()
                .toLowerCase(),
          ),
          const SizedBox(height: 10),
        ],
        if (typeId == 'pseudocode_to_flowchart' &&
            props.question.starterPseudocode.isNotEmpty) ...[
          TerminalCodeBlock(
            code: props.question.starterPseudocode.join('\n'),
            language: 'pseudocode',
          ),
          const SizedBox(height: 10),
        ],
        if (typeId == 'flowchart_error_correction')
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: RendererBadge(
              label: props.tr('Fix the broken node or connection below',
                  'Betulkan nod atau sambungan yang rosak di bawah'),
              color: c.warning,
              icon: Icons.build_circle_outlined,
            ),
          ),
        FlowchartBuilderWidget(
          initialGraph: graph,
          readOnly: props.isLocked,
          lang: props.lang,
          height: 360,
          onChanged: (nextGraph) => props.onResponseChanged({
            ...props.response,
            'flowchart': nextGraph,
          }),
        ),
      ],
    );
  }
}

class _BlockBasedProgrammingRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _BlockBasedProgrammingRenderer({required this.props});

  @override
  Widget build(BuildContext context) {
    final c = props.colors;
    final palette = props.question.localizedOptions(props.lang).isNotEmpty
        ? props.question.localizedOptions(props.lang)
        : const [
            'start',
            'a = input()',
            'b = input()',
            'sum = a + b',
            'print(sum)',
            'end',
          ];
    final stack = (props.response['sequence'] as List?)
            ?.map((e) => e.toString())
            .toList() ??
        <String>[];

    bool? highlight;
    if (props.isLocked && palette.isNotEmpty) {
      final expected = props.question.correctOptionIndices.isNotEmpty
          ? props.question.correctOptionIndices
              .where((i) => i >= 0 && i < palette.length)
              .map((i) => palette[i])
              .toList()
          : palette;
      highlight = stack.length == expected.length &&
          List.generate(expected.length, (i) => stack[i] == expected[i])
              .every((e) => e);
    }

    return CodingBlockPuzzleWidget(
      availableBlocks: palette,
      currentSequence: stack,
      colors: c,
      lang: props.lang,
      isLocked: props.isLocked,
      isCorrectHighlight: highlight,
      onSequenceChanged: (seq) => props.onResponseChanged({
        ...props.response,
        'sequence': seq,
      }),
    );
  }
}

/// Live per-language syntax-highlighting TextEditingController using the exact
/// global Linux/Arduino palette from [TerminalCodeBlock].
class _SyntaxCodeController extends TextEditingController {
  final String language;
  _SyntaxCodeController({super.text, required this.language});

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final lines = text.replaceAll('\r\n', '\n').split('\n');
    final children = <InlineSpan>[];
    for (int i = 0; i < lines.length; i++) {
      children.addAll(
        TerminalCodeBlock.highlightLineSpans(lines[i], language: language),
      );
      if (i < lines.length - 1) {
        children.add(const TextSpan(text: '\n'));
      }
    }
    return TextSpan(style: style, children: children);
  }
}

/// Quiz Type #66: Write & Run Code (`code_write_run`).
/// Real non-wrapping `#000000` IDE editor with per-language syntax highlighting,
/// pixel-locked line numbers (`StrutStyle`), Tab / `{ }` / `;` quick keys,
/// auto-indent on Enter, Arduino red error-line highlight, and real GCC-style
/// caret diagnostics in the docked `Console (C)` pane.
class _CodeWriteRunRenderer extends StatefulWidget {
  final QuizRendererProps props;
  const _CodeWriteRunRenderer({required this.props});

  @override
  State<_CodeWriteRunRenderer> createState() => _CodeWriteRunRendererState();
}

class _CodeWriteRunRendererState extends State<_CodeWriteRunRenderer> {
  late final _SyntaxCodeController _ctrl;
  String _prevText = '';
  String? _stdout;
  String? _errorMsg;
  int? _errorLine;
  int _exitCode = 0;
  double? _execSec;
  bool _hasRun = false;

  @override
  void initState() {
    super.initState();
    final saved = widget.props.response['text']?.toString();
    final starter = widget.props.question.codeSnippet ?? '';
    final initText = (saved != null && saved.isNotEmpty) ? saved : starter;
    _prevText = initText;
    _ctrl = _SyntaxCodeController(text: initText, language: _langKey);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  String get _langKey =>
      widget.props.question.interactionData?['language']
          ?.toString()
          .toLowerCase() ??
      'c';

  CodeLabLanguage get _language => switch (_langKey) {
        'python' || 'py' => CodeLabLanguage.python,
        'cpp' || 'c++' || 'arduino' => CodeLabLanguage.cpp,
        'js' || 'javascript' => CodeLabLanguage.javascript,
        _ => CodeLabLanguage.c,
      };

  String get _fileName => switch (_language) {
        CodeLabLanguage.python => 'main.py',
        CodeLabLanguage.cpp => 'sketch.ino',
        CodeLabLanguage.javascript => 'index.js',
        _ => 'main.c',
      };

  void _insertCodeToken(String token, {int cursorBack = 0}) {
    if (widget.props.isLocked) return;
    final sel = _ctrl.selection;
    final text = _ctrl.text;
    final start = sel.isValid ? sel.start : text.length;
    final end = sel.isValid ? sel.end : text.length;
    final next = text.replaceRange(start, end, token);
    final pos = (start + token.length - cursorBack).clamp(0, next.length);
    _prevText = next;
    _ctrl.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: pos),
    );
    setState(() => _errorLine = null);
    widget.props.onResponseChanged({
      ...widget.props.response,
      'text': next,
    });
  }

  void _handleTextChanged(String val) {
    // Auto-indent when user presses Enter (preserves indent + adds 2 spaces after '{' or ':')
    if (val.length == _prevText.length + 1 && _ctrl.selection.isCollapsed) {
      final pos = _ctrl.selection.baseOffset;
      if (pos > 0 && val[pos - 1] == '\n') {
        final before = val.substring(0, pos - 1);
        final lastNl = before.lastIndexOf('\n');
        final prevLine = before.substring(lastNl + 1);
        final indentM = RegExp(r'^[ \t]*').firstMatch(prevLine);
        var indent = indentM?.group(0) ?? '';
        final trimmedPrev = prevLine.trimRight();
        if (trimmedPrev.endsWith('{') || trimmedPrev.endsWith(':')) {
          indent += '  ';
        }
        if (indent.isNotEmpty) {
          final next = val.substring(0, pos) + indent + val.substring(pos);
          _prevText = next;
          _ctrl.value = TextEditingValue(
            text: next,
            selection: TextSelection.collapsed(offset: pos + indent.length),
          );
          setState(() => _errorLine = null);
          widget.props.onResponseChanged({
            ...widget.props.response,
            'text': next,
          });
          return;
        }
      }
    }
    _prevText = val;
    if (_errorLine != null) {
      setState(() => _errorLine = null);
    } else {
      setState(() {});
    }
    widget.props.onResponseChanged({
      ...widget.props.response,
      'text': val,
    });
  }

  void _runCode() {
    final res = CodeLabSandboxEngine.execute(
      language: _language,
      source: _ctrl.text,
    );
    setState(() {
      _hasRun = true;
      _execSec = res.executionTimeMs / 1000.0;
      _exitCode = res.exitCode;
      if (res.success) {
        _stdout = res.stdout.trimRight();
        _errorMsg = null;
        _errorLine = null;
      } else {
        _stdout = res.stdout.trimRight().isEmpty ? null : res.stdout.trimRight();
        _errorMsg = res.errorMessage ?? 'Compilation error';
        _errorLine = res.errorLine;
      }
    });
    widget.props.onResponseChanged({
      ...widget.props.response,
      'text': _ctrl.text,
      'stdout': res.success ? res.stdout.trim() : '',
      'compileOk': res.success,
    });
  }

  @override
  Widget build(BuildContext context) {
    final props = widget.props;
    final lines = _ctrl.text.replaceAll('\r\n', '\n').split('\n');
    final maxChars = lines.fold<int>(
      0,
      (prev, l) => l.length > prev ? l.length : prev,
    );
    const double fontSize = 13.5;
    const double lineHeightFactor = 1.45;
    const double lineH = fontSize * lineHeightFactor; // 19.575px exact strut
    const strut = StrutStyle(
      fontFamily: 'Roboto Mono',
      fontSize: fontSize,
      height: lineHeightFactor,
      forceStrutHeight: true,
    );

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF000000),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFF242A35), width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Top IDE Bar: filename + Run button
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: const BoxDecoration(
              color: Color(0xFF14181F),
              border: Border(bottom: BorderSide(color: Color(0xFF242A35))),
            ),
            child: Row(
              children: [
                Text(
                  _fileName,
                  style: const TextStyle(
                    fontFamily: 'Roboto Mono',
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: Color(0xFFCCCCCC),
                  ),
                ),
                const Spacer(),
                GestureDetector(
                  onTap: _runCode,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFF3898EC),
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.play_arrow_rounded,
                            size: 14, color: Colors.white),
                        const SizedBox(width: 3),
                        Text(
                          props.tr('Run', 'Jalan'),
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Mobile Coding Quick-Key Bar (Tab, { }, ;, ( ), " ")
          if (!props.isLocked)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: const BoxDecoration(
                color: Color(0xFF0B0E14),
                border: Border(bottom: BorderSide(color: Color(0xFF1A1F28))),
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final k in const [
                      (';', ';', 0),
                      ('{ }', '{\n  \n}', 2),
                      ('( )', '()', 1),
                      ('" "', '""', 1),
                      ('=', ' = ', 0),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: GestureDetector(
                          onTap: () =>
                              _insertCodeToken(k.$2, cursorBack: k.$3),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 9, vertical: 3.5),
                            decoration: BoxDecoration(
                              color: const Color(0xFF1A202B),
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(color: const Color(0xFF2B3445)),
                            ),
                            child: Text(
                              k.$1,
                              style: const TextStyle(
                                fontFamily: 'Roboto Mono',
                                fontSize: 11.5,
                                color: Color(0xFFCCCCCC),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),

          // Non-Wrapping Code Editor (1 logical line == 1 visual line ALWAYS!)
          LayoutBuilder(
            builder: (context, constraints) {
              final editorMinW = math.max(
                constraints.maxWidth - 42,
                (maxChars * 8.6) + 60.0,
              );
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Fixed Line-Number Gutter (pixel-locked via StrutStyle)
                    Padding(
                      padding: const EdgeInsets.only(left: 10, right: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          for (int i = 0; i < lines.length; i++)
                            SizedBox(
                              height: lineH,
                              child: Text(
                                '${i + 1}',
                                strutStyle: strut,
                                style: TextStyle(
                                  fontFamily: 'Roboto Mono',
                                  fontSize: fontSize,
                                  height: lineHeightFactor,
                                  fontWeight: FontWeight.w400,
                                  color: (_errorLine == i + 1)
                                      ? const Color(0xFFFF5C5C)
                                      : const Color(0xFFB3B3B3),
                                  fontFeatures: const [
                                    FontFeature.tabularFigures()
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    // Horizontally Scrollable Non-Wrapping Code Surface
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: SizedBox(
                          width: editorMinW,
                          child: Stack(
                            children: [
                              if (_errorLine != null &&
                                  _errorLine! >= 1 &&
                                  _errorLine! <= lines.length)
                                Positioned(
                                  top: (_errorLine! - 1) * lineH,
                                  left: 0,
                                  right: 0,
                                  height: lineH,
                                  child: Container(
                                    decoration: const BoxDecoration(
                                      color: Color(0xFF2B1113),
                                      border: Border(
                                        left: BorderSide(
                                          color: Color(0xFFD84A4A),
                                          width: 2.5,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              Padding(
                                padding: const EdgeInsets.only(left: 4, right: 12),
                                child: TextField(
                                  controller: _ctrl,
                                  readOnly: props.isLocked,
                                  maxLines: null,
                                  minLines: 5,
                                  keyboardType: TextInputType.multiline,
                                  cursorColor: const Color(0xFF3898EC),
                                  strutStyle: strut,
                                  style: const TextStyle(
                                    fontFamily: 'Roboto Mono',
                                    fontSize: fontSize,
                                    fontWeight: FontWeight.w400,
                                    height: lineHeightFactor,
                                    color: Color(0xFFCCCCCC),
                                  ),
                                  decoration: const InputDecoration(
                                    isDense: true,
                                    contentPadding: EdgeInsets.zero,
                                    border: InputBorder.none,
                                    hintText: 'Write your C / Arduino code here...',
                                    hintStyle: TextStyle(
                                      fontFamily: 'Roboto Mono',
                                      color: Color(0xFF4B5563),
                                    ),
                                  ),
                                  onChanged: _handleTextChanged,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),

          // Docked Console (C) Output Pane with real GCC/Arduino caret diagnostics
          Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            decoration: const BoxDecoration(
              color: Color(0xFF07090D),
              border: Border(top: BorderSide(color: Color(0xFF242A35))),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.terminal_rounded,
                        size: 14, color: Color(0xFFCCCCCC)),
                    const SizedBox(width: 6),
                    Text(
                      'Console (${_language.label})',
                      style: const TextStyle(
                        fontFamily: 'Roboto Mono',
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFFCCCCCC),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                if (!_hasRun)
                  Text(
                    props.tr(
                      'Press Run to compile & execute...',
                      'Tekan Jalan untuk kompil & laksana...',
                    ),
                    style: const TextStyle(
                      fontFamily: 'Roboto Mono',
                      fontSize: 12,
                      color: Color(0xFF6A737D),
                    ),
                  )
                else ...[
                  if (_stdout != null && _stdout!.isNotEmpty)
                    Text(
                      _stdout!,
                      style: const TextStyle(
                        fontFamily: 'Roboto Mono',
                        fontSize: 13,
                        fontWeight: FontWeight.w400,
                        height: 1.38,
                        color: Color(0xFFCCCCCC),
                      ),
                    ),
                  if (_errorMsg != null) ...[
                    if (_stdout != null && _stdout!.isNotEmpty)
                      const SizedBox(height: 5),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Text(
                        _errorMsg!,
                        style: const TextStyle(
                          fontFamily: 'Roboto Mono',
                          fontFamilyFallback: [
                            'Consolas',
                            'DejaVu Sans Mono',
                            'Courier New',
                            'monospace',
                          ],
                          fontSize: 12,
                          fontWeight: FontWeight.w400,
                          height: 1.38,
                          color: Color(0xFFD84A4A),
                        ),
                      ),
                    ),
                  ] else ...[
                    const SizedBox(height: 8),
                    Text(
                      'Process returned $_exitCode (0x${_exitCode.toRadixString(16)})   execution time : ${(_execSec ?? 0.002).toStringAsFixed(3)} s',
                      style: const TextStyle(
                        fontFamily: 'Roboto Mono',
                        fontSize: 11,
                        color: Color(0xFF808080),
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
