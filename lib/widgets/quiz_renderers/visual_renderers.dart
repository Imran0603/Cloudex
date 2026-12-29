import 'dart:io';
import 'package:flutter/material.dart';
import '../../services/btx_package_service.dart';
import '../../theme/learn_design_system.dart';
import '../learn_diagram_canvas.dart';
import '../safe_svg_renderer.dart';
import 'quiz_renderer_base.dart';

/// Category D (22-28): Visual, Image, Graph & Diagram Renderers.
/// Types: image_identification, image_selection, image_labelling,
/// hotspot_identification, find_difference, graph_interpretation,
/// diagram_comparison.
class VisualQuestionRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const VisualQuestionRenderer({super.key, required this.props});

  @override
  Widget build(BuildContext context) {
    final typeId = props.question.effectiveCanonicalTypeId;
    switch (typeId) {
      case 'image_selection':
        return _ImageSelectionRenderer(props: props);
      case 'image_labelling':
      case 'image_labelling_type':
        return _ImageLabellingRenderer(props: props);
      case 'hotspot_identification':
        return _HotspotIdentificationRenderer(props: props);
      case 'find_difference':
        return _FindDifferenceRenderer(props: props);
      case 'graph_interpretation':
        return _GraphInterpretationRenderer(props: props);
      case 'diagram_comparison':
        return _DiagramComparisonRenderer(props: props);
      case 'image_identification':
      default:
        return _ImageIdentificationRenderer(props: props);
    }
  }
}

class _ImageIdentificationRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _ImageIdentificationRenderer({required this.props});

  @override
  Widget build(BuildContext context) {
    final opts = props.question.localizedOptions(props.lang);
    final selected = props.response['selectedIndex'] as int?;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ZoomableVisualFrame(props: props),
        const SizedBox(height: 12),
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

class _ZoomableVisualFrame extends StatelessWidget {
  final QuizRendererProps props;
  const _ZoomableVisualFrame({required this.props});

  @override
  Widget build(BuildContext context) {
    final c = props.colors;
    final url = props.question.imageUrl;
    final diagType = props.question.diagramType;
    final schematic = props.question.interactionData?['schematic'];
    if (schematic is Map) {
      return LearnDiagramCanvas(
        diagramType: diagType ?? 'ee_schematic',
        schematicData: Map<String, dynamic>.from(schematic),
      );
    }
    final eeKey = (url != null &&
            (url.startsWith('ee_symbol:') || url.startsWith('ee_circuit:')))
        ? url
        : (diagType != null &&
                (diagType.startsWith('ee_symbol:') ||
                    diagType.startsWith('ee_circuit:')))
            ? diagType
            : null;
    if (eeKey != null) {
      return LearnDiagramCanvas(diagramType: eeKey);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Container(
        height: 180,
        decoration: BoxDecoration(
          color: c.surfaceSecondary,
          border: Border.all(color: c.border),
          borderRadius: BorderRadius.circular(14),
        ),
        child: InteractiveViewer(
          minScale: 1.0,
          maxScale: 3.0,
          child: (url != null && url.startsWith('http'))
              ? Image.network(url, fit: BoxFit.contain)
              : (url != null && url.startsWith('assets/'))
                  ? Image.asset(url, fit: BoxFit.contain)
                  : (url != null && url.trim().isNotEmpty && !url.startsWith('http'))
                  ? FutureBuilder<File?>(
                      future: BtxPackageService.resolveLocalMediaFile(
                        packageId: props.packageId ?? '',
                        relativePath: url.trim().replaceAll('\\', '/'),
                      ),
                      builder: (context, snap) {
                        final file = snap.data;
                        if (file != null && file.existsSync()) {
                          if (file.path.toLowerCase().endsWith('.svg')) {
                            return SafeSvgRenderer.file(
                              file,
                              fit: BoxFit.contain,
                              fallbackColor: c.textMuted,
                            );
                          }
                          return Image.file(file, fit: BoxFit.contain);
                        }
                        return CustomPaint(
                          size: const Size(double.infinity, 180),
                          painter: _VectorVisualPlaceholderPainter(
                            accent: c.accent,
                            secondary: c.specialPurple,
                            textColor: c.textPrimary,
                            label: url,
                          ),
                        );
                      },
                    )
                  : CustomPaint(
                      size: const Size(double.infinity, 180),
                      painter: _VectorVisualPlaceholderPainter(
                        accent: c.accent,
                        secondary: c.specialPurple,
                        textColor: c.textPrimary,
                        label: url ??
                            props.question.diagramType ??
                            props.tr('Pinch to zoom diagram', 'Cubit untuk zum'),
                      ),
                    ),
        ),
      ),
    );
  }
}

class _ImageSelectionRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _ImageSelectionRenderer({required this.props});

  @override
  Widget build(BuildContext context) {
    final c = props.colors;
    final isDark = c.isDark;
    final imgs = props.question.optionImages;
    final opts = props.question.localizedOptions(props.lang);
    final count = imgs.isNotEmpty ? imgs.length : opts.length;
    final selected = props.response['selectedIndex'] as int?;

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: count,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
        childAspectRatio: 0.92,
      ),
      itemBuilder: (context, i) {
        final isSel = selected == i;
        final isCorrect = i == props.question.correctOptionIndex;

        Color border = c.border;
        Color cardBg = c.surface;
        Color captionFg = c.textPrimary;
        Color? lipColor;
        double borderWidth = 1.1;
        double opacity = 1.0;
        IconData? badgeIcon;
        Color? badgeColor;

        if (props.isLocked) {
          if (isSel && isCorrect) {
            border = c.success;
            cardBg = c.success;
            captionFg = Colors.white;
            lipColor = const Color(0xFF1A8A4E);
            borderWidth = 1.5;
            badgeIcon = Icons.check_rounded;
            badgeColor = c.success;
          } else if (isSel && !isCorrect) {
            border = c.danger;
            cardBg = c.danger;
            captionFg = Colors.white;
            lipColor = const Color(0xFFA82B20);
            borderWidth = 1.5;
            badgeIcon = Icons.close_rounded;
            badgeColor = c.danger;
          } else if (!isSel && isCorrect) {
            border = c.success;
            cardBg = c.surface;
            captionFg = c.success;
            borderWidth = 2.5;
            badgeIcon = Icons.check_rounded;
            badgeColor = c.success;
          } else {
            opacity = 0.42;
          }
        } else if (isSel) {
          border = c.secondaryBlue;
          cardBg = c.secondaryBlue;
          captionFg = Colors.white;
          lipColor = isDark ? const Color(0xFF2171BD) : const Color(0xFF154E85);
          borderWidth = 1.5;
        }

        final caption = i < opts.length ? opts[i] : 'Option ${i + 1}';
        final img = i < imgs.length ? imgs[i] : null;
        final letter = String.fromCharCode(65 + i);

        Widget imageWidget;
        if (img != null && img.startsWith('ee_symbol:')) {
          imageWidget = Center(
            child: ElectricalSymbolWidget(
              symbolId: img.substring('ee_symbol:'.length).trim(),
              colors: c,
              size: 76,
              label: '',
            ),
          );
        } else if (img != null && img.startsWith('ee_circuit:')) {
          imageWidget = LearnDiagramCanvas(diagramType: img);
        } else if (img != null && img.startsWith('http')) {
          imageWidget = Image.network(
            img,
            fit: BoxFit.cover,
            width: double.infinity,
            height: double.infinity,
          );
        } else if (img != null && img.isNotEmpty) {
          imageWidget = Image.asset(
            img,
            fit: BoxFit.cover,
            width: double.infinity,
            height: double.infinity,
          );
        } else {
          imageWidget = Center(
            child: Icon(Icons.image_outlined, size: 36, color: c.textMuted),
          );
        }

        return AnimatedOpacity(
          duration: const Duration(milliseconds: 140),
          opacity: opacity,
          child: GestureDetector(
            onTap: props.isLocked
                ? null
                : () => props.onResponseChanged({
                      ...props.response,
                      'selectedIndex': i,
                    }),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              padding: const EdgeInsets.fromLTRB(7, 7, 7, 9),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: border, width: borderWidth),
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
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Container(
                            color: isDark
                                ? const Color(0xFF12161E)
                                : const Color(0xFFE5EAF2),
                            child: imageWidget,
                          ),
                          Positioned(
                            top: 7,
                            left: 7,
                            child: Container(
                              width: 24,
                              height: 24,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: badgeColor ??
                                    Colors.black.withValues(alpha: 0.58),
                                shape: BoxShape.circle,
                              ),
                              child: badgeIcon != null
                                  ? Icon(
                                      badgeIcon,
                                      size: 14,
                                      color: Colors.white,
                                    )
                                  : Text(
                                      letter,
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w800,
                                        color: Colors.white,
                                      ),
                                    ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      caption,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: captionFg,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ImageLabellingRenderer extends StatefulWidget {
  final QuizRendererProps props;
  const _ImageLabellingRenderer({required this.props});

  @override
  State<_ImageLabellingRenderer> createState() =>
      _ImageLabellingRendererState();
}

class _ImageLabellingRendererState extends State<_ImageLabellingRenderer> {
  int _activePin = 0;
  List<TextEditingController>? _controllers;
  List<FocusNode>? _focusNodes;

  void _ensureTypeInputs(List<String> pins, Map<String, String> pairs) {
    final ctrls = _controllers ??= [];
    final nodes = _focusNodes ??= [];
    while (ctrls.length < pins.length) {
      final idx = ctrls.length;
      ctrls.add(TextEditingController(text: pairs[pins[idx]] ?? ''));
      final fn = FocusNode();
      fn.addListener(() {
        if (fn.hasFocus && mounted && _activePin != idx) {
          setState(() => _activePin = idx);
        }
      });
      nodes.add(fn);
    }
    for (int i = 0; i < pins.length; i++) {
      final target = pairs[pins[i]] ?? '';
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

  @override
  Widget build(BuildContext context) {
    final props = widget.props;
    final c = props.colors;
    final isDark = c.isDark;
    final pins = props.question.matchingPairs.keys.toList();
    final isTypeMode =
        props.question.effectiveCanonicalTypeId == 'image_labelling_type' ||
            props.question.interactionData?['inputMode'] == 'type';
    final rawPinOptions = props.question.interactionData?['pinOptions'];
    final fallbackBank = props.question.options.isNotEmpty
        ? props.question.options
        : (props.question.matchingPairs.values.toList()..sort());
    final hotspots = props.question.diagramHotspots;
    final pairs = Map<String, String>.from(
      (props.response['pairs'] as Map?)?.map(
            (k, v) => MapEntry(k.toString(), v.toString()),
          ) ??
          {},
    );

    if (pins.isNotEmpty && _activePin >= pins.length) _activePin = 0;
    if (isTypeMode) {
      _ensureTypeInputs(pins, pairs);
    }

    List<String> optionsForPin(int idx) {
      if (idx >= 0 && idx < pins.length && rawPinOptions is Map) {
        final list = rawPinOptions[pins[idx]];
        if (list is List && list.isNotEmpty) {
          return list.map((e) => e.toString()).toList();
        }
      }
      return fallbackBank;
    }

    final hasPerPinOptions = rawPinOptions is Map && rawPinOptions.isNotEmpty;
    final activeChoices = optionsForPin(_activePin);
    final activePinKey =
        (_activePin >= 0 && _activePin < pins.length) ? pins[_activePin] : '';
    final activeAssigned = pairs[activePinKey] ?? '';

    final canvasBg = isDark ? const Color(0xFF141820) : const Color(0xFFE7ECF4);
    final canvasBorder =
        isDark ? const Color(0xFF252D3B) : const Color(0xFFCFD8E6);

    void assignLabel(int pinIndex, String value) {
      if (pinIndex < 0 || pinIndex >= pins.length) return;
      final next = Map<String, String>.from(pairs);
      if (value.isEmpty) {
        next.remove(pins[pinIndex]);
      } else {
        if (!hasPerPinOptions) {
          // Shared word bank: remove value from other pins if reused
          next.removeWhere((_, v) => v == value);
        }
        next[pins[pinIndex]] = value;
      }
      props.onResponseChanged({
        ...props.response,
        'pairs': next,
      });
      if (value.isNotEmpty) {
        for (int s = 1; s <= pins.length; s++) {
          final cand = (pinIndex + s) % pins.length;
          if ((next[pins[cand]] ?? '').isEmpty) {
            setState(() => _activePin = cand);
            return;
          }
        }
      }
    }

    final usedLabels = pairs.values.toSet();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 2D Technical Diagram with interactive numbered pins
        LayoutBuilder(
          builder: (context, constraints) {
            const height = 196.0;
            final width = constraints.maxWidth;
            final imgUrl = props.question.imageUrl;
            return Container(
              height: height,
              width: width,
              decoration: BoxDecoration(
                color: canvasBg,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: canvasBorder, width: 1.2),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(15),
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: (imgUrl != null && imgUrl.startsWith('http'))
                          ? Image.network(imgUrl, fit: BoxFit.cover)
                          : (imgUrl != null && imgUrl.isNotEmpty)
                              ? Image.asset(imgUrl, fit: BoxFit.cover)
                              : CustomPaint(
                                  painter: _DcCircuit2DPainter(
                                    isDark: isDark,
                                    lineColor: isDark
                                        ? const Color(0xFF8B99B0)
                                        : const Color(0xFF334155),
                                    accentColor: c.secondaryBlue,
                                  ),
                                ),
                    ),
                    for (int i = 0; i < pins.length; i++)
                      Builder(builder: (context) {
                        final hx = i < hotspots.length
                            ? hotspots[i].normalizedX
                            : (0.2 + 0.3 * i).clamp(0.15, 0.85);
                        final hy = i < hotspots.length
                            ? hotspots[i].normalizedY
                            : 0.5;
                        final assigned = pairs[pins[i]] ?? '';
                        final isSelected = !props.isLocked && _activePin == i;
                        final expected =
                            (props.question.matchingPairs[pins[i]] ?? '')
                                .trim()
                                .toLowerCase();
                        final isCorrect = props.isLocked &&
                            assigned.trim().toLowerCase() == expected;

                        Color pinBg = isDark
                            ? const Color(0xFF1F2735)
                            : Colors.white;
                        Color pinBorder = c.border;
                        Color pinFg = c.textPrimary;

                        if (props.isLocked) {
                          pinBg = isCorrect ? c.success : c.danger;
                          pinBorder = Colors.white;
                          pinFg = Colors.white;
                        } else if (isSelected) {
                          pinBg = c.secondaryBlue;
                          pinBorder = Colors.white;
                          pinFg = Colors.white;
                        } else if (assigned.isNotEmpty) {
                          pinBg = c.secondaryBlue;
                          pinBorder = c.secondaryBlue;
                          pinFg = Colors.white;
                        }

                        return Positioned(
                          left: (hx * width - 18).clamp(4.0, width - 40.0),
                          top: (hy * height - 18).clamp(4.0, height - 40.0),
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: props.isLocked
                                ? null
                                : () {
                                    setState(() => _activePin = i);
                                    if (isTypeMode &&
                                        _focusNodes != null &&
                                        i < _focusNodes!.length) {
                                      _focusNodes![i].requestFocus();
                                    }
                                  },
                            child: SizedBox(
                              width: 36,
                              height: 36,
                              child: Center(
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 130),
                                  width: 22,
                                  height: 22,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: pinBg,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: pinBorder,
                                      width: isSelected ? 2.0 : 1.3,
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color:
                                            Colors.black.withValues(alpha: 0.3),
                                        blurRadius: 4,
                                        offset: const Offset(0, 1.5),
                                      ),
                                    ],
                                  ),
                                  child: Text(
                                    '${i + 1}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: pinFg,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      }),
                  ],
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 12),
        if (isTypeMode) ...[
          // Free-type numbered input boxes synced with diagram pins
          for (int i = 0; i < pins.length; i++)
            Builder(builder: (context) {
              final assigned = pairs[pins[i]] ?? '';
              final isFocused = !props.isLocked && _activePin == i;
              final expected = props.question.matchingPairs[pins[i]] ?? '';
              final isCorrect = props.isLocked &&
                  assigned.trim().toLowerCase() ==
                      expected.trim().toLowerCase();

              Color borderCol = isFocused ? c.secondaryBlue : c.border;
              Color badgeBg = isFocused ? c.secondaryBlue : c.surfaceElevated;
              Color badgeFg = isFocused ? Colors.white : c.textSecondary;
              IconData? statusIcon;
              Color? statusCol;

              if (props.isLocked) {
                borderCol = isCorrect ? c.success : c.danger;
                badgeBg = isCorrect ? c.success : c.danger;
                badgeFg = Colors.white;
                statusIcon =
                    isCorrect ? Icons.check_rounded : Icons.close_rounded;
                statusCol = isCorrect ? c.success : c.danger;
              }

              return Padding(
                padding: EdgeInsets.only(bottom: i < pins.length - 1 ? 10 : 0),
                child: Container(
                  decoration: BoxDecoration(
                    color: c.surface,
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(
                      color: borderCol,
                      width: (isFocused || props.isLocked) ? 1.8 : 1.1,
                    ),
                  ),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                  child: Row(
                    children: [
                      Container(
                        width: 26,
                        height: 26,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: badgeBg,
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          '${i + 1}',
                          style: TextStyle(
                            fontSize: 12,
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
                          textInputAction: i + 1 < pins.length
                              ? TextInputAction.next
                              : TextInputAction.done,
                          onChanged: (v) {
                            final next = Map<String, String>.from(pairs);
                            if (v.trim().isEmpty) {
                              next.remove(pins[i]);
                            } else {
                              next[pins[i]] = v;
                            }
                            props.onResponseChanged({
                              ...props.response,
                              'pairs': next,
                            });
                          },
                          onSubmitted: (_) {
                            if (i + 1 < pins.length) {
                              _focusNodes![i + 1].requestFocus();
                            }
                          },
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                          ),
                          decoration: InputDecoration(
                            hintText: props.tr(
                              'Type label for Pin ${i + 1}...',
                              'Taip label untuk Pin ${i + 1}...',
                            ),
                            hintStyle: TextStyle(
                              color: c.textMuted,
                              fontWeight: FontWeight.w500,
                            ),
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding:
                                const EdgeInsets.symmetric(vertical: 11),
                          ),
                        ),
                      ),
                      if (props.isLocked && !isCorrect && expected.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: c.success, width: 1.6),
                          ),
                          child: Text(
                            expected,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: c.success,
                            ),
                          ),
                        )
                      else if (statusIcon != null) ...[
                        const SizedBox(width: 6),
                        Icon(statusIcon, size: 18, color: statusCol),
                      ],
                    ],
                  ),
                ),
              );
            }),
        ] else ...[
        // Numbered label slots
        for (int i = 0; i < pins.length; i++)
          Builder(builder: (context) {
            final assigned = pairs[pins[i]] ?? '';
            final isFocused = !props.isLocked && _activePin == i;
            final expected = props.question.matchingPairs[pins[i]] ?? '';
            final isCorrect = props.isLocked && assigned == expected;

            Color borderCol = isFocused ? c.secondaryBlue : c.border;
            Color badgeBg = isFocused || assigned.isNotEmpty
                ? c.secondaryBlue
                : c.surfaceElevated;
            Color badgeFg = (isFocused || assigned.isNotEmpty)
                ? Colors.white
                : c.textSecondary;

            if (props.isLocked) {
              borderCol = isCorrect ? c.success : c.danger;
              badgeBg = isCorrect ? c.success : c.danger;
              badgeFg = Colors.white;
            }

            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: GestureDetector(
                onTap: props.isLocked
                    ? null
                    : () {
                        if (assigned.isNotEmpty && _activePin == i) {
                          assignLabel(i, '');
                        } else {
                          setState(() => _activePin = i);
                        }
                      },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 130),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: c.surface,
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(
                      color: borderCol,
                      width: (isFocused || props.isLocked) ? 1.8 : 1.1,
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 26,
                        height: 26,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: badgeBg,
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          '${i + 1}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: badgeFg,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          assigned.isNotEmpty
                              ? assigned
                              : props.tr(
                                  'Tap a label below for Pin ${i + 1}',
                                  'Ketik label di bawah untuk Pin ${i + 1}',
                                ),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: assigned.isNotEmpty
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: assigned.isNotEmpty
                                ? c.textPrimary
                                : c.textMuted,
                          ),
                        ),
                      ),
                      if (props.isLocked && !isCorrect && expected.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: c.success, width: 1.6),
                          ),
                          child: Text(
                            expected,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: c.success,
                            ),
                          ),
                        )
                      else if (!props.isLocked && assigned.isNotEmpty)
                        Icon(Icons.close_rounded,
                            size: 17, color: c.textMuted),
                    ],
                  ),
                ),
              ),
            );
          }),
        const SizedBox(height: 6),
        if (pins.isNotEmpty) ...[
          Text(
            props.tr(
              'Choices for Pin ${_activePin + 1}',
              'Pilihan untuk Pin ${_activePin + 1}',
            ),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: c.textMuted,
            ),
          ),
          const SizedBox(height: 8),
        ],
        // 2x2 uniform choice grid for the currently active pin
        for (int r = 0; r < (activeChoices.length / 2).ceil(); r++) ...[
          if (r > 0) const SizedBox(height: 8),
          Row(
            children: [
              for (int col = 0; col < 2; col++) ...[
                if (col > 0) const SizedBox(width: 8),
                Expanded(
                  child: (r * 2 + col) < activeChoices.length
                      ? Builder(builder: (context) {
                          final lbl = activeChoices[r * 2 + col];
                          final isChosenForActive = activeAssigned == lbl;
                          final isUsedElsewhere =
                              !hasPerPinOptions && usedLabels.contains(lbl);
                          final expectedForActive =
                              props.question.matchingPairs[activePinKey] ?? '';
                          final isCorrectChoice = lbl == expectedForActive;

                          Color chipBg =
                              isUsedElsewhere ? canvasBg : c.surface;
                          Color chipBorder =
                              isUsedElsewhere ? canvasBorder : c.border;
                          Color chipFg = isUsedElsewhere
                              ? c.textMuted.withValues(alpha: 0.35)
                              : c.textPrimary;
                          Color? lip = isUsedElsewhere
                              ? null
                              : (isDark
                                  ? const Color(0xFF0E1218)
                                  : const Color(0xFFCBD5E1));
                          double bw = 1.2;

                          if (props.isLocked) {
                            if (isChosenForActive && isCorrectChoice) {
                              chipBg = c.success;
                              chipBorder = c.success;
                              chipFg = Colors.white;
                              lip = const Color(0xFF1A8A4E);
                            } else if (isChosenForActive && !isCorrectChoice) {
                              chipBg = c.danger;
                              chipBorder = c.danger;
                              chipFg = Colors.white;
                              lip = const Color(0xFFA82B20);
                            } else if (!isChosenForActive && isCorrectChoice) {
                              chipBg = c.surface;
                              chipBorder = c.success;
                              chipFg = c.success;
                              bw = 2.2;
                              lip = null;
                            } else {
                              chipFg = c.textMuted.withValues(alpha: 0.4);
                              lip = null;
                            }
                          } else if (isChosenForActive) {
                            chipBg = c.secondaryBlue;
                            chipBorder = c.secondaryBlue;
                            chipFg = Colors.white;
                            lip = isDark
                                ? const Color(0xFF2171BD)
                                : const Color(0xFF154E85);
                          }

                          return GestureDetector(
                            onTap: (props.isLocked || isUsedElsewhere)
                                ? null
                                : () => assignLabel(_activePin, lbl),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 130),
                              height: 44,
                              alignment: Alignment.center,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 10),
                              decoration: BoxDecoration(
                                color: chipBg,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: chipBorder,
                                  width: bw,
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
                                lbl,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: chipFg,
                                ),
                              ),
                            ),
                          );
                        })
                      : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
        ],
        ],
      ],
    );
  }
}

class _HotspotIdentificationRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _HotspotIdentificationRenderer({required this.props});

  @override
  Widget build(BuildContext context) {
    final c = props.colors;
    final isDark = c.isDark;
    final x = (props.response['x'] as num?)?.toDouble();
    final y = (props.response['y'] as num?)?.toDouble();
    final selectedHotspotId = props.response['hotspotId']?.toString();
    final targetId = (props.question.targetHotspotId != null &&
            props.question.targetHotspotId!.trim().isNotEmpty)
        ? props.question.targetHotspotId!.trim()
        : props.question.sampleAnswer.trim();

    double? targetX;
    double? targetY;
    for (final h in props.question.diagramHotspots) {
      if (h.id == targetId) {
        targetX = h.normalizedX;
        targetY = h.normalizedY;
        break;
      }
    }

    final isCorrect = props.isLocked &&
        selectedHotspotId != null &&
        selectedHotspotId == targetId;
    final canvasBg = isDark ? const Color(0xFF141820) : const Color(0xFFE7ECF4);
    final canvasBorder =
        isDark ? const Color(0xFF252D3B) : const Color(0xFFCFD8E6);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RendererBadge(
          label: props.tr('Tap directly on the target region in the diagram',
              'Ketik terus pada kawasan sasaran dalam rajah'),
          color: c.textMuted,
          icon: Icons.touch_app_rounded,
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            const height = 200.0;
            final width = constraints.maxWidth;
            final imgUrl = props.question.imageUrl;
            return GestureDetector(
              onTapDown: props.isLocked
                  ? null
                  : (details) {
                      final nx =
                          (details.localPosition.dx / width).clamp(0.0, 1.0);
                      final ny =
                          (details.localPosition.dy / height).clamp(0.0, 1.0);
                      String? matchedHotspot;
                      for (final h in props.question.diagramHotspots) {
                        final dx = nx - h.normalizedX;
                        final dy = ny - h.normalizedY;
                        if ((dx * dx + dy * dy) <= 0.025) {
                          matchedHotspot = h.id;
                          break;
                        }
                      }
                      props.onResponseChanged({
                        ...props.response,
                        'x': nx,
                        'y': ny,
                        'hotspotId': matchedHotspot,
                      });
                    },
              child: Container(
                height: height,
                width: width,
                decoration: BoxDecoration(
                  color: canvasBg,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: canvasBorder, width: 1.2),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(15),
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: (imgUrl != null && imgUrl.startsWith('http'))
                            ? Image.network(imgUrl, fit: BoxFit.cover)
                            : (imgUrl != null && imgUrl.isNotEmpty)
                                ? Image.asset(imgUrl, fit: BoxFit.cover)
                                : CustomPaint(
                                    painter: props.question.diagramType ==
                                            'dc_circuit_hotspot'
                                        ? _DcCircuit2DPainter(
                                            isDark: isDark,
                                            lineColor: isDark
                                                ? const Color(0xFF8B99B0)
                                                : const Color(0xFF334155),
                                            accentColor: c.secondaryBlue,
                                            showLeaders: false,
                                          )
                                        : _SystemFlow2DPainter(
                                            isDark: isDark,
                                            textColor: c.textPrimary,
                                            mutedColor: c.textMuted,
                                            borderColor: c.border,
                                          ),
                                  ),
                      ),
                      // Reveal correct target zone with thick green outline if user missed
                      if (props.isLocked &&
                          !isCorrect &&
                          targetX != null &&
                          targetY != null)
                        Positioned(
                          left: (targetX * width - 24)
                              .clamp(4.0, width - 52.0),
                          top: (targetY * height - 24)
                              .clamp(4.0, height - 52.0),
                          child: Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(color: c.success, width: 2.6),
                            ),
                            child: Icon(Icons.check_rounded,
                                size: 22, color: c.success),
                          ),
                        ),
                      // User's dropped target crosshair pin
                      if (x != null && y != null)
                        Positioned(
                          left: (x * width - 16).clamp(4.0, width - 36.0),
                          top: (y * height - 16).clamp(4.0, height - 36.0),
                          child: Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              color: props.isLocked
                                  ? (isCorrect ? c.success : c.danger)
                                  : c.secondaryBlue,
                              shape: BoxShape.circle,
                              border:
                                  Border.all(color: Colors.white, width: 2.2),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.35),
                                  blurRadius: 6,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Icon(
                              props.isLocked
                                  ? (isCorrect
                                      ? Icons.check_rounded
                                      : Icons.close_rounded)
                                  : Icons.my_location_rounded,
                              size: 16,
                              color: Colors.white,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

/// Clean 2D DC Circuit technical vector diagram (Battery + Resistor + LED + Switch).
class _DcCircuit2DPainter extends CustomPainter {
  final bool isDark;
  final Color lineColor;
  final Color accentColor;
  final bool showLeaders;

  const _DcCircuit2DPainter({
    required this.isDark,
    required this.lineColor,
    required this.accentColor,
    this.showLeaders = true,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final wire = Paint()
      ..color = lineColor
      ..strokeWidth = 2.4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final left = size.width * 0.16;
    final right = size.width * 0.84;
    final top = size.height * 0.22;
    final bottom = size.height * 0.78;
    final midX = size.width * 0.50;
    final midY = size.height * 0.50;

    // Subtle blueprint grid dots
    final dotPaint = Paint()
      ..color = lineColor.withValues(alpha: 0.14);
    for (double gx = 20; gx < size.width; gx += 24) {
      for (double gy = 20; gy < size.height; gy += 24) {
        canvas.drawCircle(Offset(gx, gy), 1.1, dotPaint);
      }
    }

    // Outer loop wires leaving gaps for Battery (left), Resistor (top), LED (right)
    canvas.drawLine(Offset(left, top), Offset(midX - 38, top), wire);
    canvas.drawLine(Offset(midX + 38, top), Offset(right, top), wire);
    canvas.drawLine(Offset(right, top), Offset(right, midY - 22), wire);
    canvas.drawLine(Offset(right, midY + 22), Offset(right, bottom), wire);
    canvas.drawLine(Offset(right, bottom), Offset(left, bottom), wire);
    canvas.drawLine(Offset(left, bottom), Offset(left, midY + 18), wire);
    canvas.drawLine(Offset(left, midY - 18), Offset(left, top), wire);

    // 1. Battery symbol (left)
    final batLong = Paint()
      ..color = const Color(0xFFF0A52B)
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
        Offset(left - 16, midY - 10), Offset(left + 16, midY - 10), batLong);
    canvas.drawLine(
        Offset(left - 9, midY + 10), Offset(left + 9, midY + 10), wire);

    // 2. Resistor zigzag (top)
    final resPaint = Paint()
      ..color = accentColor
      ..strokeWidth = 2.6
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round;
    final zig = Path()..moveTo(midX - 38, top);
    const segs = 6;
    final step = 76 / segs;
    for (int i = 0; i < segs; i++) {
      final sx = midX - 38 + step * (i + 0.5);
      final sy = top + (i.isEven ? -11 : 11);
      zig.lineTo(sx, sy);
    }
    zig.lineTo(midX + 38, top);
    canvas.drawPath(zig, resPaint);

    // 3. LED triangle + bar + light arrows (right)
    final ledPaint = Paint()
      ..color = const Color(0xFF27B86A)
      ..strokeWidth = 2.4
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round;
    final tri = Path()
      ..moveTo(right - 13, midY - 13)
      ..lineTo(right + 13, midY - 13)
      ..lineTo(right, midY + 10)
      ..close();
    canvas.drawPath(tri, ledPaint);
    canvas.drawLine(
        Offset(right - 13, midY + 12), Offset(right + 13, midY + 12), ledPaint);

    if (showLeaders) {
      // Subtle pointer leader lines from each component to its offset pin badge
      final leader = Paint()
        ..color = lineColor.withValues(alpha: 0.45)
        ..strokeWidth = 1.4
        ..style = PaintingStyle.stroke;
      // Pin 1 -> Battery (left)
      canvas.drawLine(
          Offset(left + 20, midY), Offset(size.width * 0.26, midY), leader);
      // Pin 2 -> Resistor (top)
      canvas.drawLine(
          Offset(midX, top + 14), Offset(midX, size.height * 0.36), leader);
      // Pin 3 -> LED (right)
      canvas.drawLine(
          Offset(right - 18, midY), Offset(size.width * 0.74, midY), leader);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Clean 2D System Block Diagram (Stage A -> Stage B -> Stage C) for Hotspot Identification.
class _SystemFlow2DPainter extends CustomPainter {
  final bool isDark;
  final Color textColor;
  final Color mutedColor;
  final Color borderColor;

  const _SystemFlow2DPainter({
    required this.isDark,
    required this.textColor,
    required this.mutedColor,
    required this.borderColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final boxFill = Paint()
      ..color = isDark ? const Color(0xFF1D2432) : Colors.white;
    final boxStroke = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    final arrowPaint = Paint()
      ..color = mutedColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;

    final boxW = size.width * 0.22;
    final boxH = 66.0;
    final cy = size.height * 0.50;
    final centers = [size.width * 0.18, size.width * 0.50, size.width * 0.82];
    const tags = ['STAGE 1', 'STAGE 2', 'STAGE 3'];

    for (int i = 0; i < 3; i++) {
      final rect = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(centers[i], cy), width: boxW, height: boxH),
        const Radius.circular(12),
      );
      canvas.drawRRect(rect, boxFill);
      canvas.drawRRect(rect, boxStroke);

      final tp = TextPainter(
        text: TextSpan(
          text: tags[i],
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.6,
            color: textColor,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset(centers[i] - tp.width / 2, cy - tp.height / 2),
      );

      if (i < 2) {
        final startX = centers[i] + boxW / 2 + 6;
        final endX = centers[i + 1] - boxW / 2 - 6;
        canvas.drawLine(Offset(startX, cy), Offset(endX, cy), arrowPaint);
        canvas.drawLine(
            Offset(endX - 6, cy - 5), Offset(endX, cy), arrowPaint);
        canvas.drawLine(
            Offset(endX - 6, cy + 5), Offset(endX, cy), arrowPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _FindDifferenceRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _FindDifferenceRenderer({required this.props});

  Widget _buildPane({
    required LearnColors c,
    required String badge,
    required String title,
    required String? source,
    required bool isSeriesFallback,
  }) {
    final isDark = c.isDark;
    final sheetBg = isDark ? const Color(0xFF10141B) : const Color(0xFFE6ECF4);
    final sheetBorder =
        isDark ? const Color(0xFF1E2532) : const Color(0xFFCFD8E6);

    Widget visual;
    if (source != null && source.startsWith('http')) {
      visual = Image.network(source, fit: BoxFit.contain);
    } else if (source != null && source.startsWith('assets/')) {
      visual = Image.asset(source, fit: BoxFit.contain);
    } else {
      final isSeries = source == 'series_circuit_2d' ||
          (source == null && isSeriesFallback);
      visual = CustomPaint(
        painter: _CompareCircuit2DPainter(
          isSeries: isSeries,
          wireColor:
              isDark ? const Color(0xFF8B99B0) : const Color(0xFF334155),
          accentColor:
              isSeries ? const Color(0xFF3898EC) : const Color(0xFF27B86A),
        ),
      );
    }

    return Container(
      height: 138,
      decoration: BoxDecoration(
        color: sheetBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: sheetBorder, width: 1.1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(9, 7, 9, 2),
            child: Row(
              children: [
                Container(
                  width: 19,
                  height: 19,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF232B3A)
                        : const Color(0xFFD5DCE8),
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    badge,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: c.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: c.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 2, 8, 8),
              child: visual,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = props.colors;
    final opts = props.question.localizedOptions(props.lang);
    final selected = ((props.response['selectedIndices'] as List?) ?? const [])
        .whereType<num>()
        .map((e) => e.toInt())
        .toSet();
    final data = props.question.interactionData;
    final labelA = data?['labelA']?.toString() ??
        props.tr('Circuit A', 'Litar A');
    final labelB = data?['labelB']?.toString() ??
        props.tr('Circuit B', 'Litar B');
    final srcA = data?['imageA']?.toString() ?? data?['visualA']?.toString();
    final srcB = data?['imageB']?.toString() ?? data?['visualB']?.toString();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: _buildPane(
                c: c,
                badge: 'A',
                title: labelA,
                source: srcA,
                isSeriesFallback: true,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _buildPane(
                c: c,
                badge: 'B',
                title: labelB,
                source: srcB,
                isSeriesFallback: false,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        for (int i = 0; i < opts.length; i++)
          SelectableOptionTile(
            colors: c,
            badgeText: '${i + 1}',
            text: opts[i],
            selected: selected.contains(i),
            isLocked: props.isLocked,
            multiSelect: true,
            isCorrectHighlight: props.isLocked
                ? props.question.correctOptionIndices.contains(i)
                : null,
            onTap: () {
              final next = Set<int>.from(selected);
              next.contains(i) ? next.remove(i) : next.add(i);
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

class _GraphInterpretationRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _GraphInterpretationRenderer({required this.props});

  @override
  Widget build(BuildContext context) {
    final c = props.colors;
    final isDark = c.isDark;
    final opts = props.question.localizedOptions(props.lang);
    final selected = props.response['selectedIndex'] as int?;
    final data = props.question.interactionData;
    final yValues = (data?['points'] as List?)
            ?.whereType<num>()
            .map((e) => e.toDouble())
            .toList() ??
        const [0.0, 2.0, 4.0, 6.0, 8.0];
    final xValues = (data?['xValues'] as List?)
            ?.whereType<num>()
            .map((e) => e.toDouble())
            .toList() ??
        const [0.0, 0.5, 1.0, 1.5, 2.0];
    final xLabel = data?['xLabel']?.toString() ?? 'Current I (A)';
    final yLabel = data?['yLabel']?.toString() ?? 'Voltage V (V)';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 204,
          padding: const EdgeInsets.fromLTRB(12, 12, 14, 10),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF0E121A) : Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isDark ? const Color(0xFF232B3A) : const Color(0xFFCFD8E6),
            ),
          ),
          child: CustomPaint(
            painter: _InteractivePlotPainter(
              accent: const Color(0xFF3898EC),
              gridColor:
                  isDark ? const Color(0xFF1B2332) : const Color(0xFFE5ECF4),
              axisColor:
                  isDark ? const Color(0xFF4B5870) : const Color(0xFF64748B),
              labelColor: c.textMuted,
              values: yValues,
              xValues: xValues,
              xLabel: xLabel,
              yLabel: yLabel,
            ),
          ),
        ),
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
}

class _DiagramComparisonRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _DiagramComparisonRenderer({required this.props});

  Widget _buildDiagramPane({
    required LearnColors c,
    required String badge,
    required String title,
    required String? imagePath,
    required String? visualType,
    required bool isSeriesFallback,
  }) {
    final isDark = c.isDark;
    final sheetBg = isDark ? const Color(0xFF10141B) : const Color(0xFFE6ECF4);
    final sheetBorder =
        isDark ? const Color(0xFF1E2532) : const Color(0xFFCFD8E6);

    Widget visual;
    if (imagePath != null && imagePath.startsWith('http')) {
      visual = Image.network(imagePath, fit: BoxFit.cover);
    } else if (imagePath != null && imagePath.isNotEmpty) {
      visual = Image.asset(imagePath, fit: BoxFit.cover);
    } else {
      final isSeries = visualType == 'series_circuit_2d' ||
          (visualType == null && isSeriesFallback);
      visual = CustomPaint(
        painter: _CompareCircuit2DPainter(
          isSeries: isSeries,
          wireColor:
              isDark ? const Color(0xFF8B99B0) : const Color(0xFF334155),
          accentColor:
              isSeries ? c.secondaryBlue : const Color(0xFF27B86A),
        ),
      );
    }

    return Container(
      height: 146,
      decoration: BoxDecoration(
        color: sheetBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: sheetBorder, width: 1.1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
            child: Row(
              children: [
                Container(
                  width: 20,
                  height: 20,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF232B3A)
                        : const Color(0xFFD5DCE8),
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    badge,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: c.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: c.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius: const BorderRadius.vertical(
                bottom: Radius.circular(13),
              ),
              child: visual,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = props.colors;
    final data = props.question.interactionData ?? const {};
    final pairs = props.question.matchingPairs;
    final opts = props.question.localizedOptions(props.lang);
    final selected = props.response['selectedIndex'] as int?;

    final labelA = data['diagramA']?.toString() ?? 'Diagram A';
    final labelB = data['diagramB']?.toString() ?? 'Diagram B';
    final imageA = data['imageA']?.toString();
    final imageB = data['imageB']?.toString();
    final visualA = data['visualA']?.toString();
    final visualB = data['visualB']?.toString();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: _buildDiagramPane(
                c: c,
                badge: 'A',
                title: labelA,
                imagePath: imageA,
                visualType: visualA,
                isSeriesFallback: true,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _buildDiagramPane(
                c: c,
                badge: 'B',
                title: labelB,
                imagePath: imageB,
                visualType: visualB,
                isSeriesFallback: false,
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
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
          for (final entry in pairs.entries)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: RendererCard(
                colors: c,
                child: Text('${entry.key}: ${entry.value}',
                    style: TextStyle(color: c.textPrimary)),
              ),
            ),
      ],
    );
  }
}

class _CompareCircuit2DPainter extends CustomPainter {
  final bool isSeries;
  final Color wireColor;
  final Color accentColor;

  const _CompareCircuit2DPainter({
    required this.isSeries,
    required this.wireColor,
    required this.accentColor,
  });

  void _drawZigzag(Canvas canvas, double x1, double x2, double y, Paint paint) {
    final path = Path()..moveTo(x1, y);
    const segs = 4;
    final step = (x2 - x1) / segs;
    for (int i = 0; i < segs; i++) {
      path.lineTo(x1 + step * (i + 0.5), y + (i.isEven ? -6.5 : 6.5));
    }
    path.lineTo(x2, y);
    canvas.drawPath(path, paint);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final wire = Paint()
      ..color = wireColor
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final res = Paint()
      ..color = accentColor
      ..strokeWidth = 2.2
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round;

    final bat = Paint()
      ..color = const Color(0xFFF0A52B)
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;

    final l = size.width * 0.16;
    final r = size.width * 0.84;
    final t = size.height * 0.24;
    final b = size.height * 0.78;
    final midY = (t + b) / 2;

    // Left battery
    canvas.drawLine(Offset(l, t), Offset(l, midY - 8), wire);
    canvas.drawLine(Offset(l, midY + 8), Offset(l, b), wire);
    canvas.drawLine(Offset(l - 10, midY - 5), Offset(l + 10, midY - 5), bat);
    canvas.drawLine(Offset(l - 5, midY + 5), Offset(l + 5, midY + 5), wire);

    // Bottom & right wires
    canvas.drawLine(Offset(l, b), Offset(r, b), wire);
    canvas.drawLine(Offset(r, t), Offset(r, b), wire);

    if (isSeries) {
      // Two resistors in series along top wire
      final w = r - l;
      final r1a = l + w * 0.14;
      final r1b = l + w * 0.44;
      final r2a = l + w * 0.56;
      final r2b = l + w * 0.86;
      canvas.drawLine(Offset(l, t), Offset(r1a, t), wire);
      _drawZigzag(canvas, r1a, r1b, t, res);
      canvas.drawLine(Offset(r1b, t), Offset(r2a, t), wire);
      _drawZigzag(canvas, r2a, r2b, t, res);
      canvas.drawLine(Offset(r2b, t), Offset(r, t), wire);
    } else {
      // Two resistors on parallel branches (top & middle)
      final w = r - l;
      final ra = l + w * 0.26;
      final rb = l + w * 0.74;
      // Top branch
      canvas.drawLine(Offset(l, t), Offset(ra, t), wire);
      _drawZigzag(canvas, ra, rb, t, res);
      canvas.drawLine(Offset(rb, t), Offset(r, t), wire);
      // Middle parallel branch
      final m = t + (b - t) * 0.52;
      canvas.drawLine(Offset(l + w * 0.14, t), Offset(l + w * 0.14, m), wire);
      canvas.drawLine(Offset(l + w * 0.14, m), Offset(ra, m), wire);
      _drawZigzag(canvas, ra, rb, m, res);
      canvas.drawLine(Offset(rb, m), Offset(r - w * 0.14, m), wire);
      canvas.drawLine(Offset(r - w * 0.14, t), Offset(r - w * 0.14, m), wire);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _VectorVisualPlaceholderPainter extends CustomPainter {
  final Color accent;
  final Color secondary;
  final Color textColor;
  final String label;

  _VectorVisualPlaceholderPainter({
    required this.accent,
    required this.secondary,
    required this.textColor,
    required this.label,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = accent.withValues(alpha: 0.16)
      ..style = PaintingStyle.fill;
    final stroke = Paint()
      ..color = accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;

    final center = Offset(size.width / 2, size.height / 2 - 8);
    canvas.drawCircle(center, 46, p);
    canvas.drawCircle(center, 46, stroke);
    canvas.drawCircle(Offset(center.dx + 46, center.dy), 12,
        Paint()..color = secondary.withValues(alpha: 0.35));

    final tp = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
            fontSize: 12.5, fontWeight: FontWeight.w600, color: textColor),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: size.width - 24);
    tp.paint(canvas, Offset(size.width / 2 - tp.width / 2, size.height - 26));
  }

  @override
  bool shouldRepaint(covariant _VectorVisualPlaceholderPainter oldDelegate) =>
      false;
}

class _InteractivePlotPainter extends CustomPainter {
  final Color accent;
  final Color gridColor;
  final Color axisColor;
  final Color labelColor;
  final List<double> values;
  final List<double> xValues;
  final String xLabel;
  final String yLabel;

  _InteractivePlotPainter({
    required this.accent,
    required this.gridColor,
    required this.axisColor,
    required this.labelColor,
    required this.values,
    required this.xValues,
    required this.xLabel,
    required this.yLabel,
  });

  String _fmtNum(double v) =>
      v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1);

  void _paintText(
    Canvas canvas,
    String text,
    Offset pos,
    TextStyle style, {
    bool centerX = false,
    bool rightAlign = false,
    bool centerY = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    var dx = pos.dx;
    var dy = pos.dy;
    if (centerX) dx -= tp.width / 2;
    if (rightAlign) dx -= tp.width;
    if (centerY) dy -= tp.height / 2;
    tp.paint(canvas, Offset(dx, dy));
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;

    const double leftPad = 34;
    const double rightPad = 10;
    const double topPad = 18;
    const double bottomPad = 34;

    final plotW = (size.width - leftPad - rightPad).clamp(40.0, size.width);
    final plotH = (size.height - topPad - bottomPad).clamp(40.0, size.height);
    final origin = Offset(leftPad, topPad + plotH);

    final maxY = values.reduce((a, b) => a > b ? a : b).clamp(1.0, 99999.0);
    final tickStyle = TextStyle(
      fontFamily: 'Roboto Mono',
      fontSize: 10,
      color: labelColor,
    );
    final axisTitleStyle = TextStyle(
      fontSize: 10.5,
      fontWeight: FontWeight.w700,
      color: labelColor,
    );

    // Y-axis title at top-left
    _paintText(canvas, yLabel, const Offset(2, 0), axisTitleStyle);

    // Gridlines + Y-axis ticks
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    const ySteps = 4;
    for (int i = 0; i <= ySteps; i++) {
      final frac = i / ySteps;
      final y = origin.dy - frac * plotH;
      canvas.drawLine(Offset(leftPad, y), Offset(leftPad + plotW, y), gridPaint);
      _paintText(
        canvas,
        _fmtNum(maxY * frac),
        Offset(leftPad - 6, y),
        tickStyle,
        rightAlign: true,
        centerY: true,
      );
    }

    // X-axis gridlines + ticks
    final xCount = values.length;
    for (int i = 0; i < xCount; i++) {
      final frac = xCount == 1 ? 0.5 : i / (xCount - 1);
      final x = leftPad + frac * plotW;
      canvas.drawLine(Offset(x, topPad), Offset(x, origin.dy), gridPaint);
      final xv = i < xValues.length ? xValues[i] : i.toDouble();
      _paintText(
        canvas,
        _fmtNum(xv),
        Offset(x, origin.dy + 5),
        tickStyle,
        centerX: true,
      );
    }

    // Main X & Y axis lines
    final axisPaint = Paint()
      ..color = axisColor
      ..strokeWidth = 1.4;
    canvas.drawLine(Offset(leftPad, topPad), origin, axisPaint);
    canvas.drawLine(origin, Offset(leftPad + plotW, origin.dy), axisPaint);

    // X-axis title centered at bottom
    _paintText(
      canvas,
      xLabel,
      Offset(leftPad + plotW / 2, size.height - 13),
      axisTitleStyle,
      centerX: true,
    );

    // Plotted data curve + points
    final path = Path();
    final linePaint = Paint()
      ..color = accent
      ..strokeWidth = 2.4
      ..style = PaintingStyle.stroke;
    final dotFill = Paint()..color = accent;
    final dotRing = Paint()
      ..color = Colors.white
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke;

    final pts = <Offset>[];
    for (int i = 0; i < xCount; i++) {
      final fracX = xCount == 1 ? 0.5 : i / (xCount - 1);
      final fracY = (values[i] / maxY).clamp(0.0, 1.0);
      final p = Offset(leftPad + fracX * plotW, origin.dy - fracY * plotH);
      pts.add(p);
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    canvas.drawPath(path, linePaint);
    for (final p in pts) {
      canvas.drawCircle(p, 4.0, dotFill);
      canvas.drawCircle(p, 4.0, dotRing);
    }
  }

  @override
  bool shouldRepaint(covariant _InteractivePlotPainter oldDelegate) =>
      oldDelegate.values != values ||
      oldDelegate.xValues != xValues ||
      oldDelegate.xLabel != xLabel ||
      oldDelegate.yLabel != yLabel;
}

