import 'package:flutter/material.dart';
import '../../theme/learn_design_system.dart';
import '../formatted_study_text.dart';
import 'quiz_renderer_base.dart';

/// Category A (1-8): Selection & Choice Renderers.
/// Types: multiple_choice, multiple_select, true_false, choose_best_sentence,
/// odd_one_out, identify_incorrect_statement, scenario_based, assertion_reason.
class SelectionQuestionRenderer extends StatelessWidget {
  final QuizRendererProps props;

  const SelectionQuestionRenderer({super.key, required this.props});

  @override
  Widget build(BuildContext context) {
    final typeId = props.question.effectiveCanonicalTypeId;
    switch (typeId) {
      case 'multiple_select':
        return _MultipleSelectRenderer(props: props);
      case 'true_false':
        return _TrueFalseRenderer(props: props);
      case 'choose_best_sentence':
        return _ChooseBestSentenceRenderer(props: props);
      case 'odd_one_out':
        return _OddOneOutRenderer(props: props);
      case 'identify_incorrect_statement':
        return _IdentifyIncorrectStatementRenderer(props: props);
      case 'scenario_based':
        return _ScenarioBasedRenderer(props: props);
      case 'assertion_reason':
        return _AssertionReasonRenderer(props: props);
      case 'assertion_reason_mcq':
        return _AssertionReasonMcqRenderer(props: props);
      case 'multiple_choice':
      default:
        return _MultipleChoiceRenderer(props: props);
    }
  }
}

class _MultipleChoiceRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _MultipleChoiceRenderer({required this.props});

  @override
  Widget build(BuildContext context) {
    final opts = props.question.localizedOptions(props.lang);
    final selected = props.response['selectedIndex'] as int?;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (int i = 0; i < opts.length; i++)
          SelectableOptionTile(
            colors: props.colors,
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
}

class _MultipleSelectRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _MultipleSelectRenderer({required this.props});

  @override
  Widget build(BuildContext context) {
    final opts = props.question.localizedOptions(props.lang);
    final selected = ((props.response['selectedIndices'] as List?) ?? const [])
        .whereType<num>()
        .map((e) => e.toInt())
        .toSet();
    final expected = props.question.correctOptionIndices.toSet();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Align(
            alignment: Alignment.centerLeft,
            child: RendererBadge(
              label: props.tr(
                'Select all that apply (${selected.length} selected)',
                'Pilih semua yang berkenaan (${selected.length} dipilih)',
              ),
              color: props.colors.accent,
              icon: Icons.checklist_rounded,
            ),
          ),
        ),
        for (int i = 0; i < opts.length; i++)
          SelectableOptionTile(
            colors: props.colors,
            badgeText: String.fromCharCode(65 + i),
            text: opts[i],
            selected: selected.contains(i),
            isLocked: props.isLocked,
            multiSelect: true,
            isCorrectHighlight:
                props.isLocked ? expected.contains(i) : null,
            onTap: () {
              final next = Set<int>.from(selected);
              if (next.contains(i)) {
                next.remove(i);
              } else {
                next.add(i);
              }
              props.onResponseChanged({
                ...props.response,
                'selectedIndices': next.toList()..sort(),
              });
            },
          ),
      ],
    );
  }
}

class _TrueFalseRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _TrueFalseRenderer({required this.props});

  @override
  Widget build(BuildContext context) {
    final opts = props.question.localizedOptions(props.lang);
    final labels = opts.length >= 2
        ? opts.take(2).toList()
        : [props.tr('True', 'Benar'), props.tr('False', 'Palsu')];
    final selected = props.response['selectedIndex'] as int?;

    return Row(
      children: [
        for (int i = 0; i < 2; i++) ...[
          if (i == 1) const SizedBox(width: 12),
          Expanded(
            child: _TrueFalseCard(
              colors: props.colors,
              label: labels[i],
              isTrueCard: i == 0,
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
          ),
        ],
      ],
    );
  }
}

class _TrueFalseCard extends StatelessWidget {
  final LearnColors colors;
  final String label;
  final bool isTrueCard;
  final bool selected;
  final bool isLocked;
  final bool? isCorrectHighlight;
  final VoidCallback onTap;

  const _TrueFalseCard({
    required this.colors,
    required this.label,
    required this.isTrueCard,
    required this.selected,
    required this.isLocked,
    required this.isCorrectHighlight,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = colors.isDark;
    Color border = colors.border;
    Color bg = colors.surface;
    Color fg = colors.textPrimary;
    Color iconColor = colors.textSecondary;
    Color? lipColor;
    double borderWidth = 1.1;
    double cardOpacity = 1.0;

    if (isLocked && isCorrectHighlight != null) {
      if (selected && isCorrectHighlight == true) {
        border = colors.success;
        bg = colors.success;
        lipColor = const Color(0xFF1A8A4E);
        borderWidth = 1.5;
        fg = Colors.white;
        iconColor = Colors.white;
      } else if (selected && isCorrectHighlight == false) {
        border = colors.danger;
        bg = colors.danger;
        lipColor = const Color(0xFFA82B20);
        borderWidth = 1.5;
        fg = Colors.white;
        iconColor = Colors.white;
      } else if (!selected && isCorrectHighlight == true) {
        border = colors.success;
        bg = colors.surface;
        borderWidth = 2.4;
        fg = colors.success;
        iconColor = colors.success;
      } else {
        cardOpacity = 0.42;
      }
    } else if (selected) {
      border = colors.secondaryBlue;
      bg = colors.secondaryBlue;
      lipColor = isDark ? const Color(0xFF2171BD) : const Color(0xFF154E85);
      borderWidth = 1.5;
      fg = Colors.white;
      iconColor = Colors.white;
    }

    return AnimatedOpacity(
      duration: const Duration(milliseconds: 140),
      opacity: cardOpacity,
      child: GestureDetector(
        onTap: isLocked ? null : onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOut,
          constraints: const BoxConstraints(minHeight: 108),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: border,
              width: borderWidth,
            ),
            boxShadow: lipColor != null
                ? [
                    BoxShadow(
                      color: lipColor,
                      offset: const Offset(0, 3.5),
                      blurRadius: 0,
                    ),
                  ]
                : null,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                isTrueCard
                    ? Icons.check_circle_outline_rounded
                    : Icons.cancel_outlined,
                size: 32,
                color: iconColor,
              ),
              const SizedBox(height: 8),
              Text(
                label,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChooseBestSentenceRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _ChooseBestSentenceRenderer({required this.props});

  @override
  Widget build(BuildContext context) {
    final opts = props.question.localizedOptions(props.lang);
    final selected = props.response['selectedIndex'] as int?;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: RendererBadge(
            label: props.tr(
              'Compare clarity, grammar & meaning',
              'Bandingkan kejelasan, tatabahasa & maksud',
            ),
            color: props.colors.specialPurple,
            icon: Icons.format_quote_rounded,
          ),
        ),
        for (int i = 0; i < opts.length; i++)
          SelectableOptionTile(
            colors: props.colors,
            badgeText: '${i + 1}',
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
}

class _OddOneOutRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _OddOneOutRenderer({required this.props});

  @override
  Widget build(BuildContext context) {
    final c = props.colors;
    final isDark = c.isDark;
    final opts = props.question.localizedOptions(props.lang);
    final selected = props.response['selectedIndex'] as int?;
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: opts.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 2.0,
      ),
      itemBuilder: (context, i) {
        final isSelected = selected == i;
        final isCorrect = i == props.question.correctOptionIndex;

        Color bg = isDark ? const Color(0xFF1D2432) : Colors.white;
        Color border =
            isDark ? const Color(0xFF2E384A) : const Color(0xFFCBD5E1);
        Color lip =
            isDark ? const Color(0xFF0E131B) : const Color(0xFFD2DAE6);
        Color fg = c.textPrimary;

        if (props.isLocked) {
          if (isCorrect) {
            bg = c.success;
            border = c.success;
            lip = const Color(0xFF1A8A4E);
            fg = Colors.white;
          } else if (isSelected) {
            bg = c.danger;
            border = c.danger;
            lip = const Color(0xFFA82B20);
            fg = Colors.white;
          }
        } else if (isSelected) {
          bg = c.secondaryBlue;
          border = c.secondaryBlue;
          lip = const Color(0xFF1D4ED8);
          fg = Colors.white;
        }

        return GestureDetector(
          onTap: props.isLocked
              ? null
              : () => props.onResponseChanged({
                    ...props.response,
                    'selectedIndex': i,
                  }),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: border,
                width: isSelected ? 1.6 : 1.1,
              ),
              boxShadow: [
                BoxShadow(
                  color: lip,
                  offset: const Offset(0, 2.5),
                  blurRadius: 0,
                ),
              ],
            ),
            child: FormattedStudyText(
              text: opts[i],
              colors: c,
              baseStyle: TextStyle(
                fontSize: 14.5,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                color: fg,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _IdentifyIncorrectStatementRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _IdentifyIncorrectStatementRenderer({required this.props});

  @override
  Widget build(BuildContext context) {
    final opts = props.question.localizedOptions(props.lang);
    final selected = props.response['selectedIndex'] as int?;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: RendererBadge(
            label: props.tr(
              'Flag the FALSE / incorrect statement',
              'Tandakan pernyataan yang SALAH',
            ),
            color: props.colors.danger,
            icon: Icons.flag_outlined,
          ),
        ),
        for (int i = 0; i < opts.length; i++)
          SelectableOptionTile(
            colors: props.colors,
            badgeText: String.fromCharCode(65 + i),
            text: opts[i],
            selected: selected == i,
            isLocked: props.isLocked,
            isCorrectHighlight: props.isLocked
                ? (i == props.question.correctOptionIndex)
                : null,
            trailing: Icon(
              selected == i ? Icons.flag_rounded : Icons.outlined_flag_rounded,
              color: selected == i
                  ? props.colors.danger
                  : props.colors.textMuted,
              size: 20,
            ),
            onTap: () => props.onResponseChanged({
              ...props.response,
              'selectedIndex': i,
            }),
          ),
      ],
    );
  }
}

class _ScenarioBasedRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _ScenarioBasedRenderer({required this.props});

  @override
  Widget build(BuildContext context) {
    final scenario = props.question.interactionData?['scenario']?.toString() ??
        props.question.localizedInstructions(props.lang);
    final opts = props.question.localizedOptions(props.lang);
    final selected = props.response['selectedIndex'] as int?;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (scenario.trim().isNotEmpty) ...[
          RendererCard(
            colors: props.colors,
            backgroundColor: props.colors.accentSoft,
            borderColor: props.colors.accent.withValues(alpha: 0.35),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.menu_book_rounded,
                        size: 16, color: props.colors.accent),
                    const SizedBox(width: 6),
                    Text(
                      props.tr('Scenario Context', 'Konteks Senario'),
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: props.colors.accent,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  scenario,
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.45,
                    color: props.colors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        for (int i = 0; i < opts.length; i++)
          SelectableOptionTile(
            colors: props.colors,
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
}

class _AssertionReasonRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _AssertionReasonRenderer({required this.props});

  Widget _togglePill({
    required LearnColors c,
    required String label,
    required bool selected,
    required bool locked,
    bool? isCorrectHighlight,
    required VoidCallback onTap,
  }) {
    Color bg = c.surfaceElevated;
    Color fg = c.textSecondary;
    Color border = c.border;
    Color? lip;
    double borderWidth = 1.1;
    double opacity = 1.0;

    if (locked && isCorrectHighlight != null) {
      if (selected && isCorrectHighlight == true) {
        bg = c.success;
        border = c.success;
        lip = const Color(0xFF1A8A4E);
        borderWidth = 1.5;
        fg = Colors.white;
      } else if (selected && isCorrectHighlight == false) {
        bg = c.danger;
        border = c.danger;
        lip = const Color(0xFFA82B20);
        borderWidth = 1.5;
        fg = Colors.white;
      } else if (!selected && isCorrectHighlight == true) {
        bg = c.surfaceElevated;
        border = c.success;
        borderWidth = 2.2;
        fg = c.success;
      } else {
        opacity = 0.42;
      }
    } else if (selected) {
      bg = c.secondaryBlue;
      border = c.secondaryBlue;
      lip = c.isDark ? const Color(0xFF2171BD) : const Color(0xFF154E85);
      borderWidth = 1.5;
      fg = Colors.white;
    }

    return Expanded(
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 130),
        opacity: opacity,
        child: GestureDetector(
          onTap: locked ? null : onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 130),
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(
                color: border,
                width: borderWidth,
              ),
              boxShadow: lip != null
                  ? [
                      BoxShadow(
                        color: lip,
                        offset: const Offset(0, 2.5),
                        blurRadius: 0,
                      ),
                    ]
                  : null,
            ),
            child: Text(
              label,
              style: TextStyle(
                color: fg,
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }

  ({bool a, bool r, bool explains})? _parseConclusion(String raw) {
    final s = raw.toLowerCase();
    if ((s.contains('both') || s.contains('kedua')) &&
        (s.contains('false') || s.contains('palsu') || s.contains('salah'))) {
      return (a: false, r: false, explains: false);
    }
    if ((s.contains('both') || s.contains('kedua')) &&
        (s.contains('true') || s.contains('benar') || s.contains('betul'))) {
      final notExplain = s.contains('not explain') ||
          s.contains("doesn't explain") ||
          s.contains('does not') ||
          s.contains('tidak menerangkan');
      return (a: true, r: true, explains: !notExplain);
    }
    if (s.contains('assertion is true') ||
        s.contains('assertion true') ||
        s.contains('pernyataan benar') ||
        s.contains('pernyataan adalah benar')) {
      return (a: true, r: false, explains: false);
    }
    if (s.contains('assertion is false') ||
        s.contains('assertion false') ||
        s.contains('pernyataan palsu') ||
        s.contains('pernyataan adalah palsu')) {
      return (a: false, r: true, explains: false);
    }
    return null;
  }

  ({bool a, bool r, bool explains}) _resolveExpected() {
    final data = props.question.interactionData ?? const {};
    if (data['expectedAssertionTrue'] is bool &&
        data['expectedReasonTrue'] is bool) {
      return (
        a: data['expectedAssertionTrue'] as bool,
        r: data['expectedReasonTrue'] as bool,
        explains: (data['expectedReasonExplains'] as bool?) ?? true,
      );
    }
    final opts = props.question.options;
    final idx = props.question.correctOptionIndex;
    if (idx >= 0 && idx < opts.length) {
      final parsed = _parseConclusion(opts[idx]);
      if (parsed != null) return parsed;
    }
    return (
      a: idx == 0 || idx == 1,
      r: idx == 0 || idx == 2,
      explains: idx == 0,
    );
  }

  void _updateState({
    bool? assertionTrue,
    bool? reasonTrue,
    bool? reasonExplains,
  }) {
    final a = assertionTrue ?? props.response['assertionTrue'] as bool?;
    final r = reasonTrue ?? props.response['reasonTrue'] as bool?;
    final e = (a == true && r == true)
        ? (reasonExplains ?? props.response['reasonExplains'] as bool?)
        : null;

    int? mappedIdx;
    final opts = props.question.options;
    if (a != null && r != null && (!(a && r) || e != null)) {
      final targetExplains = (a && r) ? (e ?? false) : false;
      for (int i = 0; i < opts.length; i++) {
        final p = _parseConclusion(opts[i]);
        if (p != null &&
            p.a == a &&
            p.r == r &&
            (!(a && r) || p.explains == targetExplains)) {
          mappedIdx = i;
          break;
        }
      }
      if (mappedIdx == null) {
        if (a && r) {
          mappedIdx = (e == true) ? 0 : 1;
        } else if (a && !r) {
          mappedIdx = 1;
        } else if (!a && r) {
          mappedIdx = 2;
        } else {
          mappedIdx = 3;
        }
      }
    }

    final next = Map<String, dynamic>.from(props.response);
    if (a != null) next['assertionTrue'] = a;
    if (r != null) next['reasonTrue'] = r;
    if (e != null) {
      next['reasonExplains'] = e;
    } else {
      next.remove('reasonExplains');
    }
    if (mappedIdx != null) {
      next['selectedIndex'] = mappedIdx;
    } else {
      next.remove('selectedIndex');
    }
    props.onResponseChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final c = props.colors;
    final data = props.question.interactionData ?? const {};
    final assertion = (data['assertion']?.toString() ?? '').trim().isNotEmpty
        ? data['assertion'].toString().trim()
        : props.question.localizedQuestion(props.lang);
    final reason = (data['reason']?.toString() ?? '').trim();

    final aVal = props.response['assertionTrue'] as bool?;
    final rVal = props.response['reasonTrue'] as bool?;
    final eVal = props.response['reasonExplains'] as bool?;
    final showExplainStep = aVal == true && rVal == true;

    final expected = _resolveExpected();
    final expectedA = expected.a;
    final expectedR = expected.r;
    final expectedExplain = expected.explains;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Step 1: Assertion
        RendererCard(
          colors: c,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                props.tr('Assertion', 'Pernyataan'),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: c.textMuted,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                assertion,
                style: TextStyle(
                  fontSize: 15,
                  height: 1.4,
                  fontWeight: FontWeight.w600,
                  color: c.textPrimary,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  _togglePill(
                    c: c,
                    label: props.tr('True', 'Benar'),
                    selected: aVal == true,
                    locked: props.isLocked,
                    isCorrectHighlight: props.isLocked ? expectedA : null,
                    onTap: () => _updateState(assertionTrue: true),
                  ),
                  const SizedBox(width: 10),
                  _togglePill(
                    c: c,
                    label: props.tr('False', 'Palsu'),
                    selected: aVal == false,
                    locked: props.isLocked,
                    isCorrectHighlight: props.isLocked ? !expectedA : null,
                    onTap: () => _updateState(assertionTrue: false),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (reason.isNotEmpty) ...[
          const SizedBox(height: 12),
          // Step 2: Reason
          RendererCard(
            colors: c,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  props.tr('Reason', 'Sebab'),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: c.textMuted,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  reason,
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.4,
                    fontWeight: FontWeight.w600,
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    _togglePill(
                      c: c,
                      label: props.tr('True', 'Benar'),
                      selected: rVal == true,
                      locked: props.isLocked,
                      isCorrectHighlight: props.isLocked ? expectedR : null,
                      onTap: () => _updateState(reasonTrue: true),
                    ),
                    const SizedBox(width: 10),
                    _togglePill(
                      c: c,
                      label: props.tr('False', 'Palsu'),
                      selected: rVal == false,
                      locked: props.isLocked,
                      isCorrectHighlight: props.isLocked ? !expectedR : null,
                      onTap: () => _updateState(reasonTrue: false),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
        if (showExplainStep) ...[
          const SizedBox(height: 12),
          // Step 3 (only when both are True): Does Reason explain Assertion?
          RendererCard(
            colors: c,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  props.tr(
                    'Does the Reason explain the Assertion?',
                    'Adakah Sebab ini menerangkan Pernyataan di atas?',
                  ),
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    _togglePill(
                      c: c,
                      label: props.tr('Yes, explains', 'Ya, menerangkan'),
                      selected: eVal == true,
                      locked: props.isLocked,
                      isCorrectHighlight:
                          props.isLocked ? expectedExplain : null,
                      onTap: () => _updateState(reasonExplains: true),
                    ),
                    const SizedBox(width: 10),
                    _togglePill(
                      c: c,
                      label: props.tr('No, unrelated', 'Tidak berkait'),
                      selected: eVal == false,
                      locked: props.isLocked,
                      isCorrectHighlight:
                          props.isLocked ? !expectedExplain : null,
                      onTap: () => _updateState(reasonExplains: false),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// Quiz Type #63: Assertion & Reason with 4 selectable conclusion choices (A–D).
class _AssertionReasonMcqRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _AssertionReasonMcqRenderer({required this.props});

  @override
  Widget build(BuildContext context) {
    final c = props.colors;
    final data = props.question.interactionData ?? const {};
    final assertion = (data['assertion']?.toString() ?? '').trim();
    final reason = (data['reason']?.toString() ?? '').trim();
    final opts = props.question.localizedOptions(props.lang);
    final effectiveOpts = opts.isNotEmpty
        ? opts
        : [
            props.tr('Both true, Reason explains Assertion',
                'Kedua-dua benar, Sebab menerangkan Pernyataan'),
            props.tr('Assertion is true, Reason is false',
                'Pernyataan benar, Sebab palsu'),
            props.tr('Assertion is false, Reason is true',
                'Pernyataan palsu, Sebab benar'),
            props.tr('Both Assertion and Reason are false',
                'Kedua-dua Pernyataan dan Sebab palsu'),
          ];
    final selected = props.response['selectedIndex'] as int?;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (assertion.isNotEmpty || reason.isNotEmpty) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
            decoration: BoxDecoration(
              color: c.inputBackground,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: c.border.withValues(alpha: 0.7),
                width: 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (assertion.isNotEmpty) ...[
                  Text(
                    props.tr('Assertion', 'Pernyataan'),
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: c.textMuted,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    assertion,
                    style: TextStyle(
                      fontSize: 14.5,
                      height: 1.4,
                      fontWeight: FontWeight.w500,
                      color: c.textPrimary,
                    ),
                  ),
                ],
                if (assertion.isNotEmpty && reason.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    child: Divider(height: 1, thickness: 1, color: c.border),
                  ),
                if (reason.isNotEmpty) ...[
                  Text(
                    props.tr('Reason', 'Sebab'),
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: c.textMuted,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    reason,
                    style: TextStyle(
                      fontSize: 14.5,
                      height: 1.4,
                      fontWeight: FontWeight.w500,
                      color: c.textPrimary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 18),
        ],
        for (int i = 0; i < effectiveOpts.length; i++)
          SelectableOptionTile(
            colors: c,
            badgeText: String.fromCharCode(65 + i),
            text: effectiveOpts[i],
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
}
