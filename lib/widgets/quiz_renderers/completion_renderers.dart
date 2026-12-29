import 'package:flutter/material.dart';
import '../formatted_study_text.dart';
import '../math_equation_editor.dart';
import 'quiz_renderer_base.dart';

/// Category C (16-21): Completion & Fill-in Renderers.
/// Types: fill_in_blank, cloze_passage, sentence_completion,
/// equation_completion, code_completion, diagram_completion.
class CompletionQuestionRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const CompletionQuestionRenderer({super.key, required this.props});

  @override
  Widget build(BuildContext context) {
    final typeId = props.question.effectiveCanonicalTypeId;
    switch (typeId) {
      case 'cloze_passage':
      case 'cloze_type':
        return _ClozePassageRenderer(props: props);
      case 'sentence_completion':
        return _SentenceCompletionRenderer(props: props);
      case 'equation_completion':
        return _EquationCompletionRenderer(props: props);
      case 'code_completion':
        return _CodeCompletionRenderer(props: props);
      case 'diagram_completion':
        return _DiagramCompletionRenderer(props: props);
      case 'fill_in_blank':
      default:
        return _FillInBlankRenderer(props: props);
    }
  }
}

class _FillInBlankRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _FillInBlankRenderer({required this.props});

  @override
  Widget build(BuildContext context) {
    final c = props.colors;
    final currentText = props.response['text']?.toString() ?? '';
    final isLocked = props.isLocked;
    final eval = props.evaluation;
    final isCorrect = isLocked && eval != null ? eval.isCorrect : null;

    Color borderCol = c.border;
    double borderW = 1.2;
    if (isCorrect == true) {
      borderCol = c.success;
      borderW = 2.0;
    } else if (isCorrect == false) {
      borderCol = c.danger;
      borderW = 2.0;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RendererBadge(
          label: props.tr('Type the missing word or phrase',
              'Taip perkataan atau frasa yang hilang'),
          color: c.textMuted,
          icon: Icons.edit_note_rounded,
        ),
        const SizedBox(height: 12),
        if (props.question.shouldShowMathKeyboard)
          MathEquationEditor(
            key: ValueKey('fib_math_${props.question.id}'),
            initialValue: currentText,
            colors: c,
            readOnly: isLocked,
            lang: props.lang,
            showNumericEvalPreview: false,
            hintText: props.tr('Enter value or formula...',
                'Masukkan nilai atau formula...'),
            onChanged: (v) => props.onResponseChanged({
              ...props.response,
              'text': v,
            }),
          )
        else
          TextFormField(
          key: ValueKey('fib_${props.question.id}'),
          initialValue: currentText,
          enabled: !isLocked,
          onChanged: (v) => props.onResponseChanged({
            ...props.response,
            'text': v,
          }),
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: c.textPrimary,
          ),
          decoration: InputDecoration(
            hintText: props.tr('Enter your answer...', 'Masukkan jawapan...'),
            hintStyle: TextStyle(color: c.textMuted),
            filled: true,
            fillColor: c.surface,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: borderCol, width: borderW),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: borderCol, width: borderW),
            ),
            disabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: borderCol, width: borderW),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: c.secondaryBlue, width: 1.8),
            ),
          ),
        ),
      ],
    );
  }
}

class _ClozePassageRenderer extends StatefulWidget {
  final QuizRendererProps props;
  const _ClozePassageRenderer({required this.props});

  @override
  State<_ClozePassageRenderer> createState() => _ClozePassageRendererState();
}

class _ClozePassageRendererState extends State<_ClozePassageRenderer> {
  int _activeBlank = 0;
  List<TextEditingController>? _controllers;
  List<FocusNode>? _focusNodes;

  void _ensureInputs(int count, List<String> currentBlanks) {
    final ctrls = _controllers ??= [];
    final nodes = _focusNodes ??= [];
    while (ctrls.length < count) {
      final idx = ctrls.length;
      ctrls.add(TextEditingController(
        text: idx < currentBlanks.length ? currentBlanks[idx] : '',
      ));
      final fn = FocusNode();
      fn.addListener(() {
        if (fn.hasFocus && mounted && _activeBlank != idx) {
          setState(() => _activeBlank = idx);
        }
      });
      nodes.add(fn);
    }
    for (int i = 0; i < count; i++) {
      final target = i < currentBlanks.length ? currentBlanks[i] : '';
      if (!nodes[i].hasFocus && ctrls[i].text != target) {
        ctrls[i].text = target;
      }
    }
  }

  @override
  void dispose() {
    for (final c in _controllers ?? const <TextEditingController>[]) {
      c.dispose();
    }
    for (final n in _focusNodes ?? const <FocusNode>[]) {
      n.dispose();
    }
    super.dispose();
  }

  List<String> _expectedBlanks() {
    final raw = widget.props.question.interactionData?['blanks'];
    if (raw is List && raw.isNotEmpty) {
      return raw.map((e) => e.toString().trim()).toList();
    }
    if (widget.props.question.sampleAnswer.trim().isNotEmpty) {
      return [widget.props.question.sampleAnswer.trim()];
    }
    return const [];
  }

  bool _isBlankCorrect(int idx, String userVal, List<String> expected) {
    if (idx < 0 || idx >= expected.length) return false;
    final accepted =
        expected[idx].split('|').map((s) => s.trim().toLowerCase());
    return accepted.contains(userVal.trim().toLowerCase());
  }

  void _setBlankValue(
      List<String> currentBlanks, int index, String value, int blankCount) {
    final next = List<String>.from(currentBlanks);
    next[index] = value;
    widget.props.onResponseChanged({
      ...widget.props.response,
      'blanks': next,
    });
    if (value.trim().isNotEmpty) {
      // Auto-advance to the next empty blank
      for (int step = 1; step <= blankCount; step++) {
        final cand = (index + step) % blankCount;
        if (next[cand].trim().isEmpty) {
          setState(() => _activeBlank = cand);
          return;
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final props = widget.props;
    final c = props.colors;
    final isDark = c.isDark;
    final data = props.question.interactionData ?? const {};
    final passage = (props.lang == 'ms' &&
            (data['passageMs']?.toString().trim().isNotEmpty ?? false))
        ? data['passageMs'].toString().trim()
        : ((data['passage']?.toString().trim().isNotEmpty ?? false)
            ? data['passage'].toString().trim()
            : props.question.localizedQuestion(props.lang));

    final expected = _expectedBlanks();
    final blankPattern = RegExp(r'___+|\{\d+\}');
    final matches = blankPattern.allMatches(passage).toList();
    final blankCount = (matches.isNotEmpty
            ? matches.length
            : (expected.isNotEmpty ? expected.length : 1))
        .clamp(1, 8);

    if (_activeBlank >= blankCount) _activeBlank = 0;

    final currentBlanks = List<String>.generate(
      blankCount,
      (i) {
        final list = props.response['blanks'] as List?;
        return (list != null && i < list.length) ? list[i].toString() : '';
      },
    );

    final wordBank = props.question.localizedOptions(props.lang);
    if (wordBank.isEmpty) {
      _ensureInputs(blankCount, currentBlanks);
    }
    final sheetBg = isDark ? const Color(0xFF141820) : const Color(0xFFE3E7EF);
    final sheetBorder =
        isDark ? const Color(0xFF232936) : const Color(0xFFD0D7E3);

    // Build inline passage spans with interactive blank pills
    final spans = <InlineSpan>[];
    int cursor = 0;
    for (int i = 0; i < matches.length; i++) {
      final m = matches[i];
      if (m.start > cursor) {
        spans.add(TextSpan(text: passage.substring(cursor, m.start)));
      }
      final val = i < currentBlanks.length ? currentBlanks[i].trim() : '';
      final isActive = !props.isLocked && _activeBlank == i;
      final isFilled = val.isNotEmpty;
      final isCorrect =
          props.isLocked ? _isBlankCorrect(i, val, expected) : null;

      Color pillBg = isDark ? const Color(0xFF1E2430) : Colors.white;
      Color pillBorder = isDark ? const Color(0xFF333C4D) : const Color(0xFFCBD5E1);
      Color pillFg = c.textMuted;
      double borderWidth = 1.3;

      if (props.isLocked && isCorrect != null) {
        if (isCorrect) {
          pillBg = c.success;
          pillBorder = c.success;
          pillFg = Colors.white;
        } else {
          pillBg = c.danger;
          pillBorder = c.danger;
          pillFg = Colors.white;
        }
      } else if (isFilled) {
        pillBg = c.secondaryBlue;
        pillBorder = isActive ? Colors.white : c.secondaryBlue;
        pillFg = Colors.white;
        borderWidth = isActive ? 2.0 : 1.4;
      } else if (isActive) {
        pillBg = isDark ? const Color(0xFF1B2738) : const Color(0xFFEAF3FD);
        pillBorder = c.secondaryBlue;
        pillFg = c.secondaryBlue;
        borderWidth = 2.0;
      }

      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: GestureDetector(
            onTap: props.isLocked
                ? null
                : () {
                    if (isFilled && wordBank.isNotEmpty) {
                      // Tap filled blank to clear it and focus it
                      setState(() => _activeBlank = i);
                      _setBlankValue(currentBlanks, i, '', blankCount);
                    } else {
                      setState(() => _activeBlank = i);
                      if (_focusNodes != null && i < _focusNodes!.length) {
                        _focusNodes![i].requestFocus();
                      }
                    }
                  },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 130),
              margin: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              constraints: const BoxConstraints(minWidth: 68),
              decoration: BoxDecoration(
                color: pillBg,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: pillBorder, width: borderWidth),
              ),
              child: Text(
                isFilled ? val : '${i + 1}',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: pillFg,
                ),
              ),
            ),
          ),
        ),
      );

      // If locked & wrong, show green-outlined expected word right beside it
      if (props.isLocked && isCorrect == false && i < expected.length) {
        final correctLabel = expected[i].split('|').first.trim();
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Container(
              margin: const EdgeInsets.only(right: 3, top: 2, bottom: 2),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: c.success, width: 1.8),
              ),
              child: Text(
                correctLabel,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: c.success,
                ),
              ),
            ),
          ),
        );
      }

      cursor = m.end;
    }
    if (cursor < passage.length) {
      spans.add(TextSpan(text: passage.substring(cursor)));
    }

    // Track used words (handles duplicates cleanly by count)
    final usedCounts = <String, int>{};
    for (final b in currentBlanks) {
      final k = b.trim().toLowerCase();
      if (k.isNotEmpty) usedCounts[k] = (usedCounts[k] ?? 0) + 1;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Recessed reading sheet with inline blanks
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: sheetBg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: sheetBorder, width: 1),
          ),
          child: Text.rich(
            TextSpan(
              style: TextStyle(
                fontSize: 15.5,
                height: 1.9,
                fontWeight: FontWeight.w500,
                color: c.textPrimary,
              ),
              children: spans,
            ),
          ),
        ),
        const SizedBox(height: 16),
        if (wordBank.isNotEmpty) ...[
          Text(
            props.tr(
              'Tap a word to fill blank ${_activeBlank + 1}',
              'Ketik perkataan untuk isi ruang ${_activeBlank + 1}',
            ),
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: c.textMuted,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (int wIdx = 0; wIdx < wordBank.length; wIdx++)
                Builder(builder: (context) {
                  final word = wordBank[wIdx];
                  final key = word.trim().toLowerCase();
                  final isUsed = (usedCounts[key] ?? 0) > 0;
                  if (isUsed) {
                    usedCounts[key] = usedCounts[key]! - 1;
                  }
                  return GestureDetector(
                    onTap: (props.isLocked || isUsed)
                        ? null
                        : () => _setBlankValue(
                              currentBlanks,
                              _activeBlank,
                              word,
                              blankCount,
                            ),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 130),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 15,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: isUsed ? sheetBg : c.surface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isUsed ? sheetBorder : c.border,
                          width: 1.2,
                        ),
                        boxShadow: isUsed
                            ? null
                            : [
                                BoxShadow(
                                  color: isDark
                                      ? const Color(0xFF0E1218)
                                      : const Color(0xFFCBD5E1),
                                  offset: const Offset(0, 2.5),
                                  blurRadius: 0,
                                ),
                              ],
                      ),
                      child: Text(
                        word,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: isUsed
                              ? c.textMuted.withValues(alpha: 0.35)
                              : c.textPrimary,
                        ),
                      ),
                    ),
                  );
                }),
            ],
          ),
        ] else ...[
          // All numbered input boxes directly visible and synced with inline blanks
          for (int i = 0; i < blankCount; i++)
            Builder(builder: (context) {
              final val = currentBlanks[i];
              final isFocused = !props.isLocked && _activeBlank == i;
              final isCorrect =
                  props.isLocked ? _isBlankCorrect(i, val, expected) : null;

              Color borderCol = isFocused ? c.secondaryBlue : c.border;
              double borderW = isFocused ? 1.8 : 1.1;
              Color badgeBg = isFocused ? c.secondaryBlue : c.surfaceElevated;
              Color badgeFg = isFocused ? Colors.white : c.textSecondary;
              IconData? statusIcon;
              Color? statusCol;

              if (props.isLocked && isCorrect != null) {
                if (isCorrect) {
                  borderCol = c.success;
                  borderW = 1.8;
                  badgeBg = c.success;
                  badgeFg = Colors.white;
                  statusIcon = Icons.check_rounded;
                  statusCol = c.success;
                } else {
                  borderCol = c.danger;
                  borderW = 1.8;
                  badgeBg = c.danger;
                  badgeFg = Colors.white;
                  statusIcon = Icons.close_rounded;
                  statusCol = c.danger;
                }
              }

              return Padding(
                padding: EdgeInsets.only(bottom: i < blankCount - 1 ? 10 : 0),
                child: Container(
                  decoration: BoxDecoration(
                    color: c.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: borderCol, width: borderW),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                  child: Row(
                    children: [
                      Container(
                        width: 28,
                        height: 28,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: badgeBg,
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          '${i + 1}',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: badgeFg,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _controllers![i],
                          focusNode: _focusNodes![i],
                          enabled: !props.isLocked,
                          textInputAction: i + 1 < blankCount
                              ? TextInputAction.next
                              : TextInputAction.done,
                          onChanged: (v) {
                            final next = List<String>.from(currentBlanks);
                            next[i] = v;
                            props.onResponseChanged({
                              ...props.response,
                              'blanks': next,
                            });
                          },
                          onSubmitted: (_) {
                            if (i + 1 < blankCount) {
                              _focusNodes![i + 1].requestFocus();
                            }
                          },
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                          decoration: InputDecoration(
                            hintText: props.tr(
                              'Type answer ${i + 1}...',
                              'Taip jawapan ${i + 1}...',
                            ),
                            hintStyle: TextStyle(
                              color: c.textMuted,
                              fontWeight: FontWeight.w500,
                            ),
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding:
                                const EdgeInsets.symmetric(vertical: 12),
                          ),
                        ),
                      ),
                      if (statusIcon != null) ...[
                        const SizedBox(width: 6),
                        Icon(statusIcon, size: 19, color: statusCol),
                      ],
                    ],
                  ),
                ),
              );
            }),
        ],
      ],
    );
  }
}

class _SentenceCompletionRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _SentenceCompletionRenderer({required this.props});

  @override
  Widget build(BuildContext context) {
    final bank = props.question.localizedOptions(props.lang);
    final current = props.response['text']?.toString() ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RendererBadge(
          label: props.tr('Tap a word from the bank or type below',
              'Ketik perkataan daripada bank kata atau taip di bawah'),
          color: props.colors.specialPurple,
          icon: Icons.auto_fix_high_rounded,
        ),
        if (bank.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final word in bank)
                ChoiceChip(
                  label: Text(word),
                  selected: current.toLowerCase() == word.toLowerCase(),
                  onSelected: props.isLocked
                      ? null
                      : (_) => props.onResponseChanged({
                            ...props.response,
                            'text': word,
                          }),
                ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        TextFormField(
          key: ValueKey('sc_${props.question.id}_$current'),
          initialValue: current,
          enabled: !props.isLocked,
          onChanged: (v) => props.onResponseChanged({
            ...props.response,
            'text': v,
          }),
          decoration: InputDecoration(
            hintText: props.tr('Completed word/phrase...', 'Lengkapkan ayat...'),
            filled: true,
            fillColor: props.colors.surface,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
      ],
    );
  }
}

class _EquationCompletionRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _EquationCompletionRenderer({required this.props});

  @override
  Widget build(BuildContext context) {
    final c = props.colors;
    final template =
        props.question.interactionData?['equationTemplate']?.toString();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (template != null && template.isNotEmpty) ...[
          RendererCard(
            colors: c,
            child: Center(
              child: Text(
                template,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  fontFamily: 'Roboto Mono',
                  color: c.textPrimary,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
        MathEquationEditor(
          initialValue: props.response['text']?.toString() ?? '',
          readOnly: props.isLocked,
          colors: c,
          lang: props.lang,
          hintText: props.tr(
              'Complete the missing expression...', 'Lengkapkan persamaan...'),
          showNumericEvalPreview: false,
          onChanged: (v) => props.onResponseChanged({
            ...props.response,
            'text': v,
          }),
        ),
      ],
    );
  }
}

class _CodeCompletionRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _CodeCompletionRenderer({required this.props});

  @override
  Widget build(BuildContext context) {
    final c = props.colors;
    final code = props.question.codeSnippet ??
        props.question.interactionData?['codeTemplate']?.toString() ??
        'result = ___';
    final current = props.response['text']?.toString() ?? '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TerminalCodeBlock(code: code),
        const SizedBox(height: 12),
        TextFormField(
          key: ValueKey('code_comp_${props.question.id}'),
          initialValue: current,
          enabled: !props.isLocked,
          onChanged: (v) => props.onResponseChanged({
            ...props.response,
            'text': v,
          }),
          style: TextStyle(
            fontFamily: 'Roboto Mono',
            fontSize: 14.5,
            color: c.textPrimary,
          ),
          decoration: InputDecoration(
            labelText: props.tr('Missing code token / line',
                'Token / baris kod yang hilang'),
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

class _DiagramCompletionRenderer extends StatefulWidget {
  final QuizRendererProps props;
  const _DiagramCompletionRenderer({required this.props});

  @override
  State<_DiagramCompletionRenderer> createState() =>
      _DiagramCompletionRendererState();
}

class _DiagramCompletionRendererState
    extends State<_DiagramCompletionRenderer> {
  int _activeIndex = 0;
  int? _openSlot;

  @override
  Widget build(BuildContext context) {
    final props = widget.props;
    final c = props.colors;
    final isDark = c.isDark;
    final expectedPairs = props.question.matchingPairs;
    final slots = expectedPairs.keys.toList();
    final labels = expectedPairs.values.toList()..sort();
    final rawSlotOptions = props.question.interactionData?['slotOptions'];
    final slotOptionsMap = <String, List<String>>{};
    if (rawSlotOptions is Map) {
      for (final e in rawSlotOptions.entries) {
        if (e.value is List) {
          slotOptionsMap[e.key.toString()] =
              (e.value as List).map((x) => x.toString()).toList();
        }
      }
    }
    final pairs = Map<String, String>.from(
      (props.response['pairs'] as Map?)?.map(
            (k, v) => MapEntry(k.toString(), v.toString()),
          ) ??
          const <String, String>{},
    );
    final usedLabels = pairs.values.toSet();
    final availableLabels =
        labels.where((l) => !usedLabels.contains(l)).toList();

    if (slots.isEmpty) {
      return const SizedBox.shrink();
    }
    final activeIdx = _activeIndex.clamp(0, slots.length - 1);

    void selectLabel(String label) {
      if (props.isLocked) return;
      final targetIdx = !pairs.containsKey(slots[activeIdx])
          ? activeIdx
          : slots.indexWhere((s) => !pairs.containsKey(s));
      final idx = targetIdx >= 0 ? targetIdx : activeIdx;
      final next = Map<String, String>.from(pairs);
      next.removeWhere((_, v) => v == label);
      next[slots[idx]] = label;
      props.onResponseChanged({...props.response, 'pairs': next});
      final nextEmpty = slots.indexWhere((s) => !next.containsKey(s));
      if (nextEmpty >= 0) {
        setState(() => _activeIndex = nextEmpty);
      }
    }

    void tapSlot(int i) {
      if (props.isLocked) return;
      final key = slots[i];
      if (pairs.containsKey(key)) {
        final next = Map<String, String>.from(pairs)..remove(key);
        props.onResponseChanged({...props.response, 'pairs': next});
      }
      setState(() => _activeIndex = i);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Interactive Block Diagram Stage
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 18),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF0E121A) : const Color(0xFFE6ECF4),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isDark ? const Color(0xFF232B3A) : const Color(0xFFCFD8E6),
            ),
          ),
          child: Row(
            children: [
              for (int i = 0; i < slots.length; i++) ...[
                if (i > 0)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Icon(
                      Icons.arrow_forward_rounded,
                      size: 16,
                      color: isDark
                          ? const Color(0xFF64748B)
                          : const Color(0xFF475569),
                    ),
                  ),
                Expanded(
                  child: GestureDetector(
                    onTap: () => tapSlot(i),
                    child: Builder(
                      builder: (_) {
                        final key = slots[i];
                        final filled = pairs[key];
                        final isActive = !props.isLocked && i == activeIdx;
                        final isCorrect =
                            filled != null && expectedPairs[key] == filled;

                        Color bg = isDark
                            ? const Color(0xFF151B26)
                            : Colors.white;
                        Color border = isActive
                            ? c.secondaryBlue
                            : (isDark
                                ? const Color(0xFF2D3748)
                                : const Color(0xFFCBD5E1));
                        Color fg =
                            filled != null ? c.textPrimary : c.textMuted;

                        if (filled != null) {
                          if (props.isLocked) {
                            bg = isCorrect ? c.success : c.danger;
                            border = bg;
                            fg = Colors.white;
                          } else {
                            bg = isDark
                                ? const Color(0xFF1D2636)
                                : Colors.white;
                            border = c.secondaryBlue;
                            fg = c.textPrimary;
                          }
                        }

                        return Container(
                          constraints: const BoxConstraints(minHeight: 62),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 8),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: bg,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: border,
                              width: isActive || filled != null ? 1.6 : 1.1,
                            ),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                key,
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: props.isLocked && filled != null
                                      ? Colors.white70
                                      : c.textMuted,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                filled ?? '—',
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: fg,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        // Clean inline expandable dropdown rows (exact width, never clips or misaligns)
        for (int i = 0; i < slots.length; i++) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Builder(
              builder: (_) {
                final slotKey = slots[i];
                final currentVal = pairs[slotKey];
                final isOpen = !props.isLocked && _openSlot == i;
                final isCorrect =
                    currentVal != null && expectedPairs[slotKey] == currentVal;
                Color rowBorder = isDark
                    ? const Color(0xFF262F40)
                    : const Color(0xFFCFD8E6);
                if (props.isLocked && currentVal != null) {
                  rowBorder = isCorrect ? c.success : c.danger;
                } else if (isOpen || currentVal != null) {
                  rowBorder = c.secondaryBlue;
                }

                return Container(
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF141923) : Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: rowBorder,
                      width: isOpen || currentVal != null ? 1.4 : 1.1,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: props.isLocked
                            ? null
                            : () {
                                setState(() {
                                  _activeIndex = i;
                                  _openSlot = isOpen ? null : i;
                                });
                              },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 12),
                          child: Row(
                            children: [
                              Text(
                                slotKey,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: c.textMuted,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  currentVal ??
                                      props.tr('Select...', 'Pilih...'),
                                  textAlign: TextAlign.right,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: currentVal != null
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: currentVal != null
                                        ? c.textPrimary
                                        : c.textMuted,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Icon(
                                isOpen
                                    ? Icons.keyboard_arrow_up_rounded
                                    : Icons.keyboard_arrow_down_rounded,
                                size: 18,
                                color: isOpen ? c.secondaryBlue : c.textMuted,
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (isOpen) ...[
                        Divider(
                          height: 1,
                          color: isDark
                              ? const Color(0xFF232C3D)
                              : const Color(0xFFE2E8F0),
                        ),
                        ...() {
                          final custom = slotOptionsMap[slotKey];
                          final usedElsewhere = pairs.entries
                              .where((e) => e.key != slotKey)
                              .map((e) => e.value)
                              .toSet();
                          final slotChoices = (custom != null &&
                                  custom.isNotEmpty)
                              ? custom
                              : labels
                                  .where((l) =>
                                      l == currentVal ||
                                      !usedElsewhere.contains(l))
                                  .toList();
                          return [
                            for (int li = 0; li < slotChoices.length; li++) ...[
                              if (li > 0)
                                Divider(
                                  height: 1,
                                  color: isDark
                                      ? const Color(0xFF1C2332)
                                      : const Color(0xFFF1F5F9),
                                ),
                              GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () {
                                  final next = Map<String, String>.from(pairs);
                                  next[slotKey] = slotChoices[li];
                                  props.onResponseChanged({
                                    ...props.response,
                                    'pairs': next,
                                  });
                                  setState(() {
                                    _activeIndex = i;
                                    _openSlot = null;
                                  });
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 14, vertical: 11),
                                  color: currentVal == slotChoices[li]
                                      ? (isDark
                                          ? const Color(0xFF1A263A)
                                          : const Color(0xFFEFF6FF))
                                      : Colors.transparent,
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          slotChoices[li],
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight:
                                                currentVal == slotChoices[li]
                                                    ? FontWeight.w700
                                                    : FontWeight.w500,
                                            color: currentVal == slotChoices[li]
                                                ? c.secondaryBlue
                                                : c.textPrimary,
                                          ),
                                        ),
                                      ),
                                      if (currentVal == slotChoices[li])
                                        Icon(
                                          Icons.check_rounded,
                                          size: 16,
                                          color: c.secondaryBlue,
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ];
                        }(),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ],
    );
  }
}

