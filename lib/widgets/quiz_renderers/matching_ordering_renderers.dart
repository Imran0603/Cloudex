import 'package:flutter/material.dart';
import '../../models/matching_interaction_controller.dart';
import '../../theme/learn_design_system.dart';
import '../formatted_study_text.dart';
import 'quiz_renderer_base.dart';

/// Category B (9-15): Matching, Ordering & Categorization Renderers.
/// Types: matching, drag_to_match, sentence_ordering, paragraph_ordering,
/// process_sequencing, ranking, categorization.
class MatchingOrderingRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const MatchingOrderingRenderer({super.key, required this.props});

  @override
  Widget build(BuildContext context) {
    final typeId = props.question.effectiveCanonicalTypeId;
    switch (typeId) {
      case 'sentence_ordering':
        return _OrderingRenderer(
          props: props,
          badgeLabel: props.tr(
            'Reorder sentences into a coherent flow',
            'Susun ayat mengikut urutan yang betul',
          ),
          icon: Icons.short_text_rounded,
          numberedPrefix: false,
        );
      case 'paragraph_ordering':
        return _OrderingRenderer(
          props: props,
          badgeLabel: props.tr(
            'Arrange paragraphs into logical structure',
            'Susun perenggan mengikut struktur logik',
          ),
          icon: Icons.article_outlined,
          numberedPrefix: true,
          isParagraph: true,
        );
      case 'process_sequencing':
        return _OrderingRenderer(
          props: props,
          badgeLabel: props.tr(
            'Sequence process steps from Step 1 to end',
            'Susun langkah proses dari Langkah 1 hingga akhir',
          ),
          icon: Icons.timeline_rounded,
          numberedPrefix: true,
          showStepConnectors: true,
        );
      case 'ranking':
        return _OrderingRenderer(
          props: props,
          badgeLabel: props.tr(
            'Rank items from #1 (highest) to lowest',
            'Susun kedudukan dari #1 (tertinggi) ke terendah',
          ),
          icon: Icons.leaderboard_rounded,
          numberedPrefix: true,
          rankMode: true,
        );
      case 'categorization':
        return _CategorizationRenderer(props: props);
      case 'drag_to_match':
        return _DragToMatchSlotsRenderer(props: props);
      case 'matching':
      default:
        return _UnifiedMatchingRenderer(props: props);
    }
  }
}

class _UnifiedMatchingRenderer extends StatefulWidget {
  final QuizRendererProps props;
  const _UnifiedMatchingRenderer({required this.props});

  @override
  State<_UnifiedMatchingRenderer> createState() =>
      _UnifiedMatchingRendererState();
}

class _UnifiedMatchingRendererState extends State<_UnifiedMatchingRenderer> {
  String? _activeLeft;
  String? _activeRight;
  int? _draggingFromLeftIdx;
  int? _draggingFromRightIdx;
  Offset? _dragPointerLocal;

  static const double _minCardHeight = 58.0;
  static const double _rowGap = 12.0;
  static const double _connectorGap = 52.0;

  Map<String, String> _buildLocalizedMap({required bool isLeft}) {
    final locList =
        widget.props.question.interactionData?['matchingPairsLocalized'];
    final map = <String, String>{};
    if (locList is! List) return map;
    final isMs = widget.props.lang == 'ms';
    for (final item in locList) {
      if (item is Map) {
        final canonical = (item[isLeft ? 'left' : 'right'] ?? '').toString();
        if (canonical.isEmpty) continue;
        final translated = (item[isLeft
                    ? (isMs ? 'leftMs' : 'leftEn')
                    : (isMs ? 'rightMs' : 'rightEn')] ??
                canonical)
            .toString();
        map[canonical] = translated;
      }
    }
    return map;
  }

  double _measureTextHeight(String text, double maxTextWidth) {
    if (maxTextWidth <= 20) return _minCardHeight;
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(
          fontSize: 13.5,
          height: 1.3,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: maxTextWidth);
    return (tp.height + 24.0).clamp(_minCardHeight, 180.0);
  }

  int? _hitTestDynamicRow(double dy, List<double> heights) {
    double y = 0;
    for (int i = 0; i < heights.length; i++) {
      if (dy >= y - 4 && dy <= y + heights[i] + 4) return i;
      y += heights[i] + _rowGap;
    }
    return null;
  }

  Widget _buildNodeCard({
    required LearnColors c,
    required String label,
    required double height,
    required bool isLeftSide,
    required bool isActive,
    required bool isConnected,
    required bool? isCorrect,
    required VoidCallback? onTap,
  }) {
    final isDark = c.isDark;
    Color bg = c.surface;
    Color border = c.border;
    Color fg = c.textPrimary;
    Color? lip;
    Color dotFill = c.surfaceElevated;
    Color dotBorder = c.border;

    if (isCorrect == true) {
      bg = c.success;
      border = c.success;
      lip = const Color(0xFF1A8A4E);
      fg = Colors.white;
      dotFill = Colors.white;
      dotBorder = c.success;
    } else if (isCorrect == false) {
      bg = c.danger;
      border = c.danger;
      lip = const Color(0xFFA82B20);
      fg = Colors.white;
      dotFill = Colors.white;
      dotBorder = c.danger;
    } else if (isActive) {
      bg = c.secondaryBlue;
      border = c.secondaryBlue;
      lip = isDark ? const Color(0xFF2171BD) : const Color(0xFF154E85);
      fg = Colors.white;
      dotFill = Colors.white;
      dotBorder = c.secondaryBlue;
    } else if (isConnected) {
      bg = c.surfaceElevated;
      border = c.secondaryBlue;
      dotFill = c.secondaryBlue;
      dotBorder = c.secondaryBlue;
    }

    final dot = Container(
      width: 11,
      height: 11,
      decoration: BoxDecoration(
        color: dotFill,
        shape: BoxShape.circle,
        border: Border.all(color: dotBorder, width: 2),
      ),
    );

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 130),
        curve: Curves.easeOut,
        height: height,
        padding: EdgeInsets.only(
          left: isLeftSide ? 12 : 10,
          right: isLeftSide ? 10 : 12,
          top: 10,
          bottom: 10,
        ),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: border,
            width: (isActive || isConnected || isCorrect != null) ? 1.5 : 1.1,
          ),
          boxShadow: lip != null
              ? [
                  BoxShadow(
                    color: lip,
                    offset: const Offset(0, 3),
                    blurRadius: 0,
                  ),
                ]
              : null,
        ),
        child: Row(
          children: [
            if (!isLeftSide) ...[
              dot,
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Text(
                label,
                softWrap: true,
                textAlign: isLeftSide ? TextAlign.left : TextAlign.right,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.3,
                  fontWeight: FontWeight.w700,
                  color: fg,
                ),
              ),
            ),
            if (isLeftSide) ...[
              const SizedBox(width: 8),
              dot,
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final props = widget.props;
    final c = props.colors;
    final ctrl = MatchingInteractionController.fromQuestion(props.question);
    final leftItems = ctrl.resolveLeftItems(props.question.matchingPairs);
    final rightItems = ctrl.resolveRightItems(props.question.matchingPairs);
    final leftLabels = _buildLocalizedMap(isLeft: true);
    final rightLabels = _buildLocalizedMap(isLeft: false);
    String displayLeft(String k) => leftLabels[k] ?? k;
    String displayRight(String v) => rightLabels[v] ?? v;

    final pairs = Map<String, String>.from(
      (props.response['pairs'] as Map?)?.map(
            (k, v) => MapEntry(k.toString(), v.toString()),
          ) ??
          {},
    );

    void updatePairs(Map<String, String> next) {
      props.onResponseChanged({
        ...props.response,
        'pairs': next,
      });
    }

    final rowCount = leftItems.length > rightItems.length
        ? leftItems.length
        : rightItems.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                props.tr(
                  'Drag or tap to connect matching pairs',
                  'Seret atau ketik untuk sambung pasangan',
                ),
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: c.textMuted,
                ),
              ),
            ),
            Text(
              '${pairs.length}/${leftItems.length}',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: c.textMuted,
              ),
            ),
            if (!props.isLocked && ctrl.allowResetPairs && pairs.isNotEmpty) ...[
              const SizedBox(width: 6),
              GestureDetector(
                onTap: () {
                  setState(() {
                    _activeLeft = null;
                    _activeRight = null;
                  });
                  updatePairs(ctrl.resetPairs());
                },
                child: Icon(Icons.refresh_rounded,
                    size: 17, color: c.textMuted),
              ),
            ],
          ],
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, constraints) {
            final totalW = constraints.maxWidth;
            final colW = (totalW - _connectorGap) / 2;
            final maxTextW = colW - 44; // padding + dot + gap
            final leftEdgeX = colW;
            final rightEdgeX = colW + _connectorGap;

            // Dynamically measure each row so long definitions never clip
            final leftHeights = <double>[];
            final rightHeights = <double>[];
            for (int i = 0; i < leftItems.length; i++) {
              leftHeights
                  .add(_measureTextHeight(displayLeft(leftItems[i]), maxTextW));
            }
            for (int i = 0; i < rightItems.length; i++) {
              rightHeights.add(
                  _measureTextHeight(displayRight(rightItems[i]), maxTextW));
            }
            final rowHeights = <double>[];
            for (int i = 0; i < rowCount; i++) {
              final lh = i < leftHeights.length ? leftHeights[i] : _minCardHeight;
              final rh =
                  i < rightHeights.length ? rightHeights[i] : _minCardHeight;
              rowHeights.add(lh > rh ? lh : rh);
            }

            final centerYs = <double>[];
            double accY = 0;
            for (int i = 0; i < rowHeights.length; i++) {
              centerYs.add(accY + rowHeights[i] / 2);
              accY += rowHeights[i] + _rowGap;
            }
            final boardHeight =
                rowHeights.isEmpty ? 0.0 : accY - _rowGap;

            final lines = <_MatchCurveLine>[];
            for (int li = 0; li < leftItems.length; li++) {
              final left = leftItems[li];
              final assignedRight = pairs[left];
              if (assignedRight == null) continue;
              final ri = rightItems.indexOf(assignedRight);
              if (ri < 0 || li >= centerYs.length || ri >= centerYs.length) {
                continue;
              }
              Color lineColor = c.secondaryBlue;
              if (props.isLocked) {
                lineColor = assignedRight == props.question.matchingPairs[left]
                    ? c.success
                    : c.danger;
              }
              lines.add(_MatchCurveLine(
                leftY: centerYs[li],
                rightY: centerYs[ri],
                color: lineColor,
              ));
            }

            Offset? dragStart;
            if (_draggingFromLeftIdx != null &&
                _draggingFromLeftIdx! < centerYs.length) {
              dragStart = Offset(leftEdgeX, centerYs[_draggingFromLeftIdx!]);
            } else if (_draggingFromRightIdx != null &&
                _draggingFromRightIdx! < centerYs.length) {
              dragStart = Offset(rightEdgeX, centerYs[_draggingFromRightIdx!]);
            }

            return GestureDetector(
              behavior: HitTestBehavior.translucent,
              onPanStart: props.isLocked
                  ? null
                  : (details) {
                      final pos = details.localPosition;
                      if (pos.dx <= colW + 16) {
                        final idx = _hitTestDynamicRow(pos.dy, rowHeights);
                        if (idx != null && idx < leftItems.length) {
                          setState(() {
                            _draggingFromLeftIdx = idx;
                            _draggingFromRightIdx = null;
                            _activeLeft = leftItems[idx];
                            _activeRight = null;
                            _dragPointerLocal = pos;
                          });
                        }
                      } else if (pos.dx >= rightEdgeX - 16) {
                        final idx = _hitTestDynamicRow(pos.dy, rowHeights);
                        if (idx != null && idx < rightItems.length) {
                          setState(() {
                            _draggingFromRightIdx = idx;
                            _draggingFromLeftIdx = null;
                            _activeRight = rightItems[idx];
                            _activeLeft = null;
                            _dragPointerLocal = pos;
                          });
                        }
                      }
                    },
              onPanUpdate: props.isLocked
                  ? null
                  : (details) {
                      if (_draggingFromLeftIdx != null ||
                          _draggingFromRightIdx != null) {
                        setState(() => _dragPointerLocal = details.localPosition);
                      }
                    },
              onPanEnd: props.isLocked
                  ? null
                  : (_) {
                      final endPos = _dragPointerLocal;
                      if (endPos != null) {
                        if (_draggingFromLeftIdx != null &&
                            endPos.dx >= rightEdgeX - 24) {
                          final rIdx = _hitTestDynamicRow(endPos.dy, rowHeights);
                          if (rIdx != null && rIdx < rightItems.length) {
                            final next = ctrl.assignPair(
                              pairs,
                              leftItems[_draggingFromLeftIdx!],
                              rightItems[rIdx],
                            );
                            updatePairs(next);
                          }
                        } else if (_draggingFromRightIdx != null &&
                            endPos.dx <= colW + 24) {
                          final lIdx = _hitTestDynamicRow(endPos.dy, rowHeights);
                          if (lIdx != null && lIdx < leftItems.length) {
                            final next = ctrl.assignPair(
                              pairs,
                              leftItems[lIdx],
                              rightItems[_draggingFromRightIdx!],
                            );
                            updatePairs(next);
                          }
                        }
                      }
                      setState(() {
                        _draggingFromLeftIdx = null;
                        _draggingFromRightIdx = null;
                        _dragPointerLocal = null;
                        _activeLeft = null;
                        _activeRight = null;
                      });
                    },
              child: SizedBox(
                height: boardHeight,
                width: totalW,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    // Curved Bezier connector lines
                    Positioned.fill(
                      child: IgnorePointer(
                        child: CustomPaint(
                          painter: _MatchingBezierPainter(
                            lines: lines,
                            leftEdgeX: leftEdgeX,
                            rightEdgeX: rightEdgeX,
                            liveStart: dragStart,
                            liveEnd: _dragPointerLocal,
                            liveColor: c.secondaryBlue,
                          ),
                        ),
                      ),
                    ),
                    // Left & Right columns
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: colW,
                          child: Column(
                            children: [
                              for (int i = 0; i < leftItems.length; i++) ...[
                                if (i > 0) const SizedBox(height: _rowGap),
                                Builder(builder: (_) {
                                  final left = leftItems[i];
                                  final assigned = pairs[left];
                                  final isCorrect = props.isLocked
                                      ? (assigned != null &&
                                          assigned ==
                                              props.question.matchingPairs[left])
                                      : null;
                                  return _buildNodeCard(
                                    c: c,
                                    label: displayLeft(left),
                                    height: rowHeights[i],
                                    isLeftSide: true,
                                    isActive: _activeLeft == left,
                                    isConnected: assigned != null,
                                    isCorrect: isCorrect,
                                    onTap: props.isLocked
                                        ? null
                                        : () {
                                            if (_activeRight != null) {
                                              final next = ctrl.assignPair(
                                                  pairs, left, _activeRight!);
                                              setState(() {
                                                _activeLeft = null;
                                                _activeRight = null;
                                              });
                                              updatePairs(next);
                                            } else if (assigned != null &&
                                                _activeLeft == null) {
                                              updatePairs(
                                                  ctrl.removePair(pairs, left));
                                            } else {
                                              setState(() {
                                                _activeLeft =
                                                    _activeLeft == left
                                                        ? null
                                                        : left;
                                              });
                                            }
                                          },
                                  );
                                }),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: _connectorGap),
                        SizedBox(
                          width: colW,
                          child: Column(
                            children: [
                              for (int i = 0; i < rightItems.length; i++) ...[
                                if (i > 0) const SizedBox(height: _rowGap),
                                Builder(builder: (_) {
                                  final right = rightItems[i];
                                  String? ownerLeft;
                                  pairs.forEach((k, v) {
                                    if (v == right) ownerLeft = k;
                                  });
                                  final isCorrect = props.isLocked &&
                                          ownerLeft != null
                                      ? (right ==
                                          props
                                              .question.matchingPairs[ownerLeft])
                                      : null;
                                  return _buildNodeCard(
                                    c: c,
                                    label: displayRight(right),
                                    height: rowHeights[i],
                                    isLeftSide: false,
                                    isActive: _activeRight == right,
                                    isConnected: ownerLeft != null,
                                    isCorrect: isCorrect,
                                    onTap: props.isLocked
                                        ? null
                                        : () {
                                            if (_activeLeft != null) {
                                              final next = ctrl.assignPair(
                                                  pairs, _activeLeft!, right);
                                              setState(() {
                                                _activeLeft = null;
                                                _activeRight = null;
                                              });
                                              updatePairs(next);
                                            } else if (ownerLeft != null &&
                                                _activeRight == null) {
                                              updatePairs(ctrl.removePair(
                                                  pairs, ownerLeft!));
                                            } else {
                                              setState(() {
                                                _activeRight =
                                                    _activeRight == right
                                                        ? null
                                                        : right;
                                              });
                                            }
                                          },
                                  );
                                }),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _MatchCurveLine {
  final double leftY;
  final double rightY;
  final Color color;

  const _MatchCurveLine({
    required this.leftY,
    required this.rightY,
    required this.color,
  });
}

class _MatchingBezierPainter extends CustomPainter {
  final List<_MatchCurveLine> lines;
  final double leftEdgeX;
  final double rightEdgeX;
  final Offset? liveStart;
  final Offset? liveEnd;
  final Color liveColor;

  const _MatchingBezierPainter({
    required this.lines,
    required this.leftEdgeX,
    required this.rightEdgeX,
    this.liveStart,
    this.liveEnd,
    required this.liveColor,
  });

  void _drawCurve(Canvas canvas, Offset a, Offset b, Color color,
      {double strokeWidth = 2.6}) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    final dx = (b.dx - a.dx).abs() * 0.55;
    final c1 = Offset(a.dx + (b.dx >= a.dx ? dx : -dx), a.dy);
    final c2 = Offset(b.dx - (b.dx >= a.dx ? dx : -dx), b.dy);
    final path = Path()
      ..moveTo(a.dx, a.dy)
      ..cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, b.dx, b.dy);
    canvas.drawPath(path, paint);
  }

  @override
  void paint(Canvas canvas, Size size) {
    for (final line in lines) {
      _drawCurve(
        canvas,
        Offset(leftEdgeX, line.leftY),
        Offset(rightEdgeX, line.rightY),
        line.color,
      );
    }
    if (liveStart != null && liveEnd != null) {
      _drawCurve(
        canvas,
        liveStart!,
        liveEnd!,
        liveColor,
        strokeWidth: 3.0,
      );
      canvas.drawCircle(liveEnd!, 4.5, Paint()..color = liveColor);
    }
  }

  @override
  bool shouldRepaint(covariant _MatchingBezierPainter oldDelegate) => true;
}

class _OrderingRenderer extends StatelessWidget {
  final QuizRendererProps props;
  final String badgeLabel;
  final IconData icon;
  final bool numberedPrefix;
  final bool isParagraph;
  final bool showStepConnectors;
  final bool rankMode;

  const _OrderingRenderer({
    required this.props,
    required this.badgeLabel,
    required this.icon,
    this.numberedPrefix = false,
    this.isParagraph = false,
    this.showStepConnectors = false,
    this.rankMode = false,
  });

  List<String> _currentItems() {
    final saved = (props.response['sequence'] as List?)
        ?.map((e) => e.toString())
        .toList();
    if (saved != null && saved.isNotEmpty) return saved;
    return List<String>.from(props.question.localizedOptions(props.lang));
  }

  void _updateOrder(List<String> next) {
    props.onResponseChanged({
      ...props.response,
      'sequence': next,
    });
  }

  @override
  Widget build(BuildContext context) {
    final items = _currentItems();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: RendererBadge(
            label: badgeLabel,
            color: props.colors.accent,
            icon: icon,
          ),
        ),
        ReorderableListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          itemCount: items.length,
          onReorder: props.isLocked
              ? (_, __) {}
              : (oldIndex, newIndex) {
                  final list = List<String>.from(items);
                  if (newIndex > oldIndex) newIndex -= 1;
                  final item = list.removeAt(oldIndex);
                  list.insert(newIndex, item);
                  _updateOrder(list);
                },
          itemBuilder: (context, i) {
            final prefix = rankMode
                ? '#${i + 1}'
                : (numberedPrefix ? '${i + 1}' : '•');
            return Container(
              key: ValueKey('order_${i}_${items[i]}'),
              margin: const EdgeInsets.only(bottom: 8),
              padding: EdgeInsets.symmetric(
                horizontal: 12,
                vertical: isParagraph ? 14 : 10,
              ),
              decoration: BoxDecoration(
                color: props.colors.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: props.colors.border),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: showStepConnectors
                          ? props.colors.accentSoft
                          : props.colors.surfaceSecondary,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      prefix,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: props.colors.accent,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      items[i],
                      style: TextStyle(
                        fontSize: isParagraph ? 14.5 : 15,
                        height: 1.4,
                        color: props.colors.textPrimary,
                      ),
                    ),
                  ),
                  if (!props.isLocked) ...[
                    IconButton(
                      icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                      tooltip: 'Move up',
                      onPressed: i == 0
                          ? null
                          : () {
                              final list = List<String>.from(items);
                              final tmp = list[i - 1];
                              list[i - 1] = list[i];
                              list[i] = tmp;
                              _updateOrder(list);
                            },
                    ),
                    IconButton(
                      icon: const Icon(Icons.arrow_downward_rounded, size: 18),
                      tooltip: 'Move down',
                      onPressed: i == items.length - 1
                          ? null
                          : () {
                              final list = List<String>.from(items);
                              final tmp = list[i + 1];
                              list[i + 1] = list[i];
                              list[i] = tmp;
                              _updateOrder(list);
                            },
                    ),
                    ReorderableDragStartListener(
                      index: i,
                      child: Padding(
                        padding: const EdgeInsets.only(left: 4),
                        child: Icon(
                          Icons.drag_indicator_rounded,
                          color: props.colors.textMuted,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}

class _CategorizationRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _CategorizationRenderer({required this.props});

  @override
  Widget build(BuildContext context) {
    final pairs = props.question.matchingPairs;
    final items = pairs.keys.toList();
    final categories = pairs.values.toSet().toList()..sort();
    final assigned = Map<String, String>.from(
      (props.response['pairs'] as Map?)?.map(
            (k, v) => MapEntry(k.toString(), v.toString()),
          ) ??
          {},
    );
    final unassigned = items.where((i) => !assigned.containsKey(i)).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: RendererBadge(
            label: props.tr(
              'Drag each item into its matching category bin',
              'Seret setiap item ke dalam kategori yang sepadan',
            ),
            color: props.colors.specialPurple,
            icon: Icons.category_rounded,
          ),
        ),
        if (unassigned.isNotEmpty) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final item in unassigned)
                Draggable<String>(
                  data: item,
                  feedback: Material(
                    color: Colors.transparent,
                    child: Chip(
                      label: FormattedStudyText(
                        text: item,
                        colors: props.colors,
                        baseStyle: const TextStyle(color: Colors.white),
                      ),
                      backgroundColor: props.colors.accent,
                    ),
                  ),
                  child: Chip(
                    label: FormattedStudyText(
                      text: item,
                      colors: props.colors,
                      baseStyle: TextStyle(color: props.colors.textPrimary),
                    ),
                    backgroundColor: props.colors.surfaceSecondary,
                    side: BorderSide(color: props.colors.border),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        for (final cat in categories)
          DragTarget<String>(
            onAcceptWithDetails: props.isLocked
                ? null
                : (details) {
                    final next = Map<String, String>.from(assigned);
                    next[details.data] = cat;
                    props.onResponseChanged({
                      ...props.response,
                      'pairs': next,
                    });
                  },
            builder: (context, candidate, _) {
              final binItems = assigned.entries
                  .where((e) => e.value == cat)
                  .map((e) => e.key)
                  .toList();
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: candidate.isNotEmpty
                      ? props.colors.accentSoft
                      : props.colors.surfaceSecondary,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: candidate.isNotEmpty
                        ? props.colors.accent
                        : props.colors.border,
                    width: candidate.isNotEmpty ? 2 : 1,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      cat,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: props.colors.accent,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (binItems.isEmpty)
                      Text(
                        props.tr('Drop items here', 'Letak item di sini'),
                        style: TextStyle(
                          fontSize: 12.5,
                          color: props.colors.textMuted,
                        ),
                      )
                    else
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final item in binItems)
                            InputChip(
                              label: FormattedStudyText(
                                text: item,
                                colors: props.colors,
                                baseStyle: TextStyle(color: props.colors.textPrimary),
                              ),
                              onDeleted: props.isLocked
                                  ? null
                                  : () {
                                      final next =
                                          Map<String, String>.from(assigned)
                                            ..remove(item);
                                      props.onResponseChanged({
                                        ...props.response,
                                        'pairs': next,
                                      });
                                    },
                            ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
      ],
    );
  }
}

/// Distinct Drag-to-Match interaction: drag solid answer tiles from the bank
/// into target drop-slots (also supports one-tap quick placement into the next
/// open slot for mobile ergonomics).
class _DragToMatchSlotsRenderer extends StatelessWidget {
  final QuizRendererProps props;
  const _DragToMatchSlotsRenderer({required this.props});

  @override
  Widget build(BuildContext context) {
    final c = props.colors;
    final isDark = c.isDark;
    final expectedPairs = props.question.matchingPairs;
    final leftKeys = expectedPairs.keys.toList();

    // Deterministic shuffled answer bank
    final allAnswers = expectedPairs.values.toList()
      ..sort((a, b) => a.hashCode.compareTo(b.hashCode));

    final assigned = Map<String, String>.from(
      (props.response['pairs'] as Map?)?.map(
            (k, v) => MapEntry(k.toString(), v.toString()),
          ) ??
          const <String, String>{},
    );
    final usedValues = assigned.values.toSet();
    final availableAnswers =
        allAnswers.where((v) => !usedValues.contains(v)).toList();

    void assignPair(String leftKey, String answerVal) {
      if (props.isLocked) return;
      final next = Map<String, String>.from(assigned);
      // Remove answerVal from any previous slot so each card is placed once
      next.removeWhere((_, v) => v == answerVal);
      next[leftKey] = answerVal;
      props.onResponseChanged({...props.response, 'pairs': next});
    }

    void removePair(String leftKey) {
      if (props.isLocked) return;
      final next = Map<String, String>.from(assigned)..remove(leftKey);
      props.onResponseChanged({...props.response, 'pairs': next});
    }

    void quickPlace(String answerVal) {
      if (props.isLocked) return;
      for (final k in leftKeys) {
        if (!assigned.containsKey(k)) {
          assignPair(k, answerVal);
          return;
        }
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Target drop-slot rows
        for (final leftKey in leftKeys) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: DragTarget<String>(
              onWillAcceptWithDetails: (_) => !props.isLocked,
              onAcceptWithDetails: (d) => assignPair(leftKey, d.data),
              builder: (context, candidates, _) {
                final hovering = candidates.isNotEmpty;
                final placed = assigned[leftKey];
                final isCorrect =
                    placed != null && expectedPairs[leftKey] == placed;

                Color slotBg =
                    isDark ? const Color(0xFF10141B) : const Color(0xFFE6ECF4);
                Color slotBorder = hovering
                    ? c.secondaryBlue
                    : (isDark
                        ? const Color(0xFF242D3D)
                        : const Color(0xFFCFD8E6));
                Color placedTextColor = c.textPrimary;

                if (placed != null) {
                  if (props.isLocked) {
                    slotBg = isCorrect ? c.success : c.danger;
                    slotBorder = slotBg;
                    placedTextColor = Colors.white;
                  } else {
                    slotBg = isDark ? const Color(0xFF1D2432) : Colors.white;
                    slotBorder = c.secondaryBlue;
                  }
                }

                return Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF141923) : Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: hovering
                          ? c.secondaryBlue
                          : (isDark
                              ? const Color(0xFF232B3A)
                              : const Color(0xFFD0D9E6)),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 5,
                        child: FormattedStudyText(
                          text: leftKey,
                          colors: c,
                          baseStyle: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: c.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 6,
                        child: GestureDetector(
                          onTap: placed != null ? () => removePair(leftKey) : null,
                          child: Container(
                            constraints: const BoxConstraints(minHeight: 38),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 7),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: slotBg,
                              borderRadius: BorderRadius.circular(9),
                              border: Border.all(
                                color: slotBorder,
                                width: hovering || placed != null ? 1.5 : 1.0,
                              ),
                            ),
                            child: placed == null
                                ? Text(
                                    props.tr('Drop here', 'Letak di sini'),
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: hovering
                                          ? c.secondaryBlue
                                          : c.textMuted,
                                    ),
                                  )
                                : Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Expanded(
                                        child: FormattedStudyText(
                                          text: placed,
                                          colors: c,
                                          baseStyle: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            color: placedTextColor,
                                          ),
                                        ),
                                      ),
                                      if (!props.isLocked) ...[
                                        const SizedBox(width: 4),
                                        Icon(
                                          Icons.close_rounded,
                                          size: 15,
                                          color: c.textMuted,
                                        ),
                                      ],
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
          ),
        ],
        if (availableAnswers.isNotEmpty) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final ans in availableAnswers)
                Draggable<String>(
                  data: ans,
                  maxSimultaneousDrags: props.isLocked ? 0 : 1,
                  feedback: Material(
                    color: Colors.transparent,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 13, vertical: 9),
                      decoration: BoxDecoration(
                        color: c.secondaryBlue,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: FormattedStudyText(
                        text: ans,
                        colors: c,
                        baseStyle: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                  childWhenDragging: Opacity(
                    opacity: 0.35,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 9),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF181F2C)
                            : const Color(0xFFE2E8F0),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: FormattedStudyText(
                        text: ans,
                        colors: c,
                        baseStyle: TextStyle(
                          fontSize: 13.5,
                          color: c.textMuted,
                        ),
                      ),
                    ),
                  ),
                  child: GestureDetector(
                    onTap: () => quickPlace(ans),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 9),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF1D2432) : Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: isDark
                              ? const Color(0xFF2E384A)
                              : const Color(0xFFCBD5E1),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: isDark
                                ? const Color(0xFF0E131B)
                                : const Color(0xFFD2DAE6),
                            offset: const Offset(0, 2),
                            blurRadius: 0,
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.drag_indicator_rounded,
                            size: 15,
                            color: c.textMuted,
                          ),
                          const SizedBox(width: 5),
                          FormattedStudyText(
                            text: ans,
                            colors: c,
                            baseStyle: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: c.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

