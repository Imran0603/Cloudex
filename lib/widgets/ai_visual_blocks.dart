import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import '../services/ai_document_export_service.dart';
import '../services/system_notice_service.dart';
import '../theme/app_tokens.dart';

/// Restrained editorial data-series palette (high contrast in light & dark mode).
const List<Color> _kChartSeriesColors = [
  Color(0xFF2563EB), // Cobalt
  Color(0xFF059669), // Emerald
  Color(0xFFD97706), // Amber
  Color(0xFFDC2626), // Crimson
  Color(0xFF4F46E5), // Indigo
  Color(0xFF0891B2), // Teal
];

Future<Uint8List?> _captureBoundaryPng(GlobalKey key,
    {double pixelRatio = 2.5}) async {
  try {
    final boundary =
        key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return null;
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    return byteData?.buffer.asUint8List();
  } catch (_) {
    return null;
  }
}

Future<void> _exportCapturedVisual({
  required GlobalKey boundaryKey,
  required String title,
  required String format, // 'png' | 'pdf' | 'docx'
  String? extraMarkdown,
}) async {
  SystemNoticeService.instance.show('Menjana ${format.toUpperCase()}...');
  final png = await _captureBoundaryPng(boundaryKey);
  if (png == null || png.isEmpty) {
    SystemNoticeService.instance.show(
      'Gagal merakam visual',
      type: SystemNoticeType.error,
    );
    return;
  }

  final svc = AiDocumentExportService.instance;
  final stem = AiDocumentExportService.sanitizeFileName(
    title,
    fallback: 'cloudex_visual',
  );

  late final AiExportedFile exported;
  if (format == 'png') {
    exported = await svc.saveBytes(
      fileName: '$stem.png',
      bytes: png,
      mimeType: 'image/png',
    );
  } else if (format == 'pdf') {
    exported = await svc.exportToPdf(
      title: title,
      markdownContent: extraMarkdown ?? '',
      images: [
        AiExportEmbeddedImage(
          caption: title,
          pngBytes: png,
          widthPx: 900,
          heightPx: 540,
        ),
      ],
    );
  } else {
    exported = await svc.exportToWordDocx(
      title: title,
      markdownContent: extraMarkdown ?? '',
      images: [
        AiExportEmbeddedImage(
          caption: title,
          pngBytes: png,
          widthPx: 900,
          heightPx: 540,
        ),
      ],
    );
  }

  SystemNoticeService.instance.show(
    'Disimpan: ${exported.fileName}',
    type: SystemNoticeType.info,
  );
  await svc.shareExportedFile(exported);
}

Widget _compactActionChip({
  required String label,
  required IconData icon,
  required AppPalette palette,
  required Color hairline,
  required VoidCallback onTap,
}) {
  return InkWell(
    borderRadius: BorderRadius.circular(8),
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: hairline),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: palette.secondaryText),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: palette.secondaryText,
            ),
          ),
        ],
      ),
    ),
  );
}

// =============================================================================
// 1. INTERACTIVE POLL CARD (Soalan / Jawapan / Undian / Rancangan)
// =============================================================================

class AiInteractivePollCard extends StatefulWidget {
  final String rawContent;
  final AppPalette palette;
  final void Function(String answerText)? onSubmitVote;

  const AiInteractivePollCard({
    super.key,
    required this.rawContent,
    required this.palette,
    this.onSubmitVote,
  });

  @override
  State<AiInteractivePollCard> createState() => _AiInteractivePollCardState();
}

class _AiInteractivePollCardState extends State<AiInteractivePollCard> {
  String _question = 'Pilih satu pilihan';
  String _category = 'Undian';
  bool _multiSelect = false;
  List<String> _options = const [];
  final Set<int> _selected = <int>{};
  bool _submitted = false;

  @override
  void initState() {
    super.initState();
    _parse(widget.rawContent);
  }

  void _parse(String raw) {
    try {
      final decoded = jsonDecode(raw.trim());
      if (decoded is Map) {
        _question = (decoded['question'] ?? decoded['title'] ?? _question)
            .toString()
            .trim();
        _category = (decoded['category'] ?? decoded['type'] ?? 'Undian')
            .toString()
            .trim();
        _multiSelect = decoded['multiSelect'] == true ||
            decoded['multi'] == true ||
            decoded['allowMultiple'] == true;
        final opts = decoded['options'] ?? decoded['choices'] ?? decoded['items'];
        if (opts is List) {
          _options = opts
              .map((e) => e is Map
                  ? (e['label'] ?? e['text'] ?? e['title'] ?? '').toString()
                  : e.toString())
              .where((s) => s.trim().isNotEmpty)
              .toList();
        }
        return;
      }
    } catch (_) {}

    // Fallback plain-text parser (resilient for Local On-Device LLMs)
    final lines = raw
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.isNotEmpty) {
      _question = lines.first.replaceFirst(RegExp(r'^(Q|Soalan)\s*:\s*', caseSensitive: false), '');
      _options = lines
          .skip(1)
          .map((l) => l.replaceFirst(RegExp(r'^([-*•]|\d+[.)]|[A-Ea-e][.)])\s*'), ''))
          .where((l) => l.isNotEmpty)
          .toList();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_options.isEmpty) return const SizedBox.shrink();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = isDark ? const Color(0xFF18191D) : const Color(0xFFF9FAFB);
    final hairline = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : Colors.black.withValues(alpha: 0.08);
    final accent = widget.palette.primaryAccent;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(CupertinoIcons.chart_bar_square, size: 15, color: accent),
              const SizedBox(width: 6),
              Text(
                _category.toUpperCase(),
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                  color: accent,
                ),
              ),
              const Spacer(),
              Text(
                _multiSelect ? 'Pilih pelbagai' : 'Pilih satu',
                style: TextStyle(
                  fontSize: 11,
                  color: widget.palette.mutedText,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            _question,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: widget.palette.primaryText,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 10),
          for (int i = 0; i < _options.length; i++) ...[
            _buildOptionRow(i, isDark, hairline, accent),
            if (i < _options.length - 1) const SizedBox(height: 7),
          ],
          if (_selected.isNotEmpty) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Text(
                  _submitted
                      ? 'Pilihan dihantar'
                      : '${_selected.length} dipilih',
                  style: TextStyle(
                    fontSize: 12,
                    color: widget.palette.mutedText,
                  ),
                ),
                const Spacer(),
                if (widget.onSubmitVote != null)
                  GestureDetector(
                    onTap: () {
                      final chosen = _selected
                          .map((i) => _options[i])
                          .join(', ');
                      setState(() => _submitted = true);
                      widget.onSubmitVote!(
                        'Saya pilih "$chosen" untuk soalan "$_question". Sila teruskan atau ulas pilihan saya.',
                      );
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 7),
                      decoration: BoxDecoration(
                        color: accent,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Text(
                        'Hantar ke AI',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildOptionRow(int idx, bool isDark, Color hairline, Color accent) {
    final selected = _selected.contains(idx);
    final total = _selected.length;
    final pct = total > 0 && selected ? (100 / total).round() : 0;

    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() {
          _submitted = false;
          if (_multiSelect) {
            if (selected) {
              _selected.remove(idx);
            } else {
              _selected.add(idx);
            }
          } else {
            _selected
              ..clear()
              ..add(idx);
          }
        });
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: selected
              ? accent.withValues(alpha: isDark ? 0.18 : 0.10)
              : (isDark ? const Color(0xFF202227) : Colors.white),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? accent : hairline,
            width: selected ? 1.4 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Icon(
              selected
                  ? (_multiSelect
                      ? CupertinoIcons.checkmark_square_fill
                      : CupertinoIcons.checkmark_circle_fill)
                  : (_multiSelect
                      ? CupertinoIcons.square
                      : CupertinoIcons.circle),
              size: 18,
              color: selected ? accent : widget.palette.mutedText,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _options[idx],
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: widget.palette.primaryText,
                ),
              ),
            ),
            if (selected)
              Text(
                '$pct%',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: accent,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// 2. NATIVE CHART & GRAPH CARD (Bar / Line / Area / Pie / Donut) + Export
// =============================================================================

class AiChartVisualCard extends StatefulWidget {
  final String rawContent;
  final AppPalette palette;

  const AiChartVisualCard({
    super.key,
    required this.rawContent,
    required this.palette,
  });

  @override
  State<AiChartVisualCard> createState() => _AiChartVisualCardState();
}

class _AiChartVisualCardState extends State<AiChartVisualCard> {
  final GlobalKey _repaintKey = GlobalKey();
  String _type = 'bar';
  String _title = 'Graf Data';
  String _unit = '';
  List<String> _labels = const [];
  List<double> _values = const [];

  @override
  void initState() {
    super.initState();
    _parse(widget.rawContent);
  }

  void _parse(String raw) {
    try {
      final decoded = jsonDecode(raw.trim());
      if (decoded is Map) {
        _type = (decoded['type'] ?? 'bar').toString().toLowerCase().trim();
        _title = (decoded['title'] ?? 'Graf Data').toString().trim();
        _unit = (decoded['unit'] ?? '').toString().trim();
        final lbls = decoded['labels'];
        final vals = decoded['values'] ?? decoded['data'];
        if (lbls is List && vals is List) {
          final count = math.min(lbls.length, vals.length);
          _labels = [for (int i = 0; i < count; i++) lbls[i].toString()];
          _values = [
            for (int i = 0; i < count; i++)
              (vals[i] is num)
                  ? (vals[i] as num).toDouble()
                  : (double.tryParse(vals[i].toString()) ?? 0.0),
          ];
        } else if (decoded['series'] is List && (decoded['series'] as List).isNotEmpty) {
          final first = (decoded['series'] as List).first;
          if (first is Map && first['data'] is List && lbls is List) {
            final d = first['data'] as List;
            final count = math.min(lbls.length, d.length);
            _labels = [for (int i = 0; i < count; i++) lbls[i].toString()];
            _values = [
              for (int i = 0; i < count; i++)
                (d[i] is num)
                    ? (d[i] as num).toDouble()
                    : (double.tryParse(d[i].toString()) ?? 0.0),
            ];
          }
        }
      }
    } catch (_) {}
  }

  String _asMarkdownTable() {
    final buf = StringBuffer()
      ..writeln('| Label | Nilai${_unit.isNotEmpty ? ' ($_unit)' : ''} |')
      ..writeln('| --- | --- |');
    for (int i = 0; i < _labels.length; i++) {
      buf.writeln('| ${_labels[i]} | ${_values[i].toStringAsFixed(1)} |');
    }
    return buf.toString();
  }

  @override
  Widget build(BuildContext context) {
    if (_labels.isEmpty || _values.isEmpty) return const SizedBox.shrink();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = isDark ? const Color(0xFF18191D) : Colors.white;
    final hairline = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : Colors.black.withValues(alpha: 0.09);

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RepaintBoundary(
            key: _repaintKey,
            child: Container(
              color: surface,
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _title,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: widget.palette.primaryText,
                          ),
                        ),
                      ),
                      if (_unit.isNotEmpty)
                        Text(
                          _unit,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: widget.palette.mutedText,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: (_type == 'pie' || _type == 'donut') ? 190 : 210,
                    width: double.infinity,
                    child: CustomPaint(
                      painter: _AiChartPainter(
                        type: _type,
                        labels: _labels,
                        values: _values,
                        textColor: widget.palette.secondaryText,
                        gridColor: hairline,
                      ),
                    ),
                  ),
                  if (_type == 'pie' || _type == 'donut') ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 10,
                      runSpacing: 6,
                      children: [
                        for (int i = 0; i < _labels.length; i++)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 9,
                                height: 9,
                                decoration: BoxDecoration(
                                  color: _kChartSeriesColors[
                                      i % _kChartSeriesColors.length],
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                              const SizedBox(width: 5),
                              Text(
                                '${_labels[i]} (${_values[i].toStringAsFixed(_values[i] % 1 == 0 ? 0 : 1)})',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: widget.palette.secondaryText,
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          Divider(height: 1, color: hairline),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _compactActionChip(
                  label: 'PNG',
                  icon: CupertinoIcons.photo,
                  palette: widget.palette,
                  hairline: hairline,
                  onTap: () => _exportCapturedVisual(
                    boundaryKey: _repaintKey,
                    title: _title,
                    format: 'png',
                  ),
                ),
                _compactActionChip(
                  label: 'PDF',
                  icon: CupertinoIcons.doc_fill,
                  palette: widget.palette,
                  hairline: hairline,
                  onTap: () => _exportCapturedVisual(
                    boundaryKey: _repaintKey,
                    title: _title,
                    format: 'pdf',
                    extraMarkdown: _asMarkdownTable(),
                  ),
                ),
                _compactActionChip(
                  label: 'Word (.docx)',
                  icon: CupertinoIcons.doc_text_fill,
                  palette: widget.palette,
                  hairline: hairline,
                  onTap: () => _exportCapturedVisual(
                    boundaryKey: _repaintKey,
                    title: _title,
                    format: 'docx',
                    extraMarkdown: _asMarkdownTable(),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AiChartPainter extends CustomPainter {
  final String type;
  final List<String> labels;
  final List<double> values;
  final Color textColor;
  final Color gridColor;

  const _AiChartPainter({
    required this.type,
    required this.labels,
    required this.values,
    required this.textColor,
    required this.gridColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    if (type == 'pie' || type == 'donut') {
      _paintPie(canvas, size, isDonut: type == 'donut');
    } else if (type == 'line' || type == 'area') {
      _paintLine(canvas, size, fillArea: type == 'area');
    } else {
      _paintBar(canvas, size);
    }
  }

  void _paintPie(Canvas canvas, Size size, {required bool isDonut}) {
    final total = values.fold<double>(0, (a, b) => a + b.abs());
    if (total <= 0) return;
    final radius = math.min(size.width, size.height) * 0.42;
    final center = Offset(size.width / 2, size.height / 2);
    final rect = Rect.fromCircle(center: center, radius: radius);
    double startAngle = -math.pi / 2;

    for (int i = 0; i < values.length; i++) {
      final sweep = (values[i].abs() / total) * math.pi * 2;
      final paint = Paint()
        ..color = _kChartSeriesColors[i % _kChartSeriesColors.length]
        ..style = isDonut ? PaintingStyle.stroke : PaintingStyle.fill
        ..strokeWidth = isDonut ? radius * 0.42 : 0;
      if (isDonut) {
        canvas.drawArc(
          Rect.fromCircle(center: center, radius: radius * 0.78),
          startAngle,
          sweep - 0.02,
          false,
          paint,
        );
      } else {
        canvas.drawArc(rect, startAngle, sweep, true, paint);
      }
      startAngle += sweep;
    }
  }

  void _paintBar(Canvas canvas, Size size) {
    const double leftPad = 36;
    const double bottomPad = 28;
    const double topPad = 18;
    final chartW = size.width - leftPad - 8;
    final chartH = size.height - bottomPad - topPad;
    final maxVal = values.fold<double>(1.0, (m, v) => math.max(m, v.abs()));

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 0.8;

    for (int g = 0; g <= 3; g++) {
      final gy = topPad + chartH * (1 - g / 3);
      canvas.drawLine(Offset(leftPad, gy), Offset(size.width - 8, gy), gridPaint);
      _drawText(
        canvas,
        (maxVal * g / 3).toStringAsFixed(maxVal >= 10 ? 0 : 1),
        Offset(2, gy - 6),
        9.5,
      );
    }

    final slotW = chartW / values.length;
    final barW = (slotW * 0.56).clamp(12.0, 42.0);
    for (int i = 0; i < values.length; i++) {
      final frac = (values[i].abs() / maxVal).clamp(0.0, 1.0);
      final h = chartH * frac;
      final x = leftPad + slotW * i + (slotW - barW) / 2;
      final y = topPad + chartH - h;
      final rRect = RRect.fromRectAndCorners(
        Rect.fromLTWH(x, y, barW, h),
        topLeft: const Radius.circular(5),
        topRight: const Radius.circular(5),
      );
      canvas.drawRRect(
        rRect,
        Paint()..color = _kChartSeriesColors[i % _kChartSeriesColors.length],
      );
      _drawText(
        canvas,
        values[i].toStringAsFixed(values[i] % 1 == 0 ? 0 : 1),
        Offset(x, y - 13),
        9.5,
        maxWidth: barW + 14,
      );
      final lbl = labels[i].length > 9 ? '${labels[i].substring(0, 8)}…' : labels[i];
      _drawText(
        canvas,
        lbl,
        Offset(leftPad + slotW * i + 2, topPad + chartH + 6),
        9.5,
        maxWidth: slotW - 4,
      );
    }
  }

  void _paintLine(Canvas canvas, Size size, {required bool fillArea}) {
    const double leftPad = 36;
    const double bottomPad = 28;
    const double topPad = 18;
    final chartW = size.width - leftPad - 12;
    final chartH = size.height - bottomPad - topPad;
    final maxVal = values.fold<double>(1.0, (m, v) => math.max(m, v.abs()));

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 0.8;
    for (int g = 0; g <= 3; g++) {
      final gy = topPad + chartH * (1 - g / 3);
      canvas.drawLine(Offset(leftPad, gy), Offset(size.width - 12, gy), gridPaint);
      _drawText(
        canvas,
        (maxVal * g / 3).toStringAsFixed(maxVal >= 10 ? 0 : 1),
        Offset(2, gy - 6),
        9.5,
      );
    }

    final pts = <Offset>[];
    final stepX = values.length > 1 ? chartW / (values.length - 1) : chartW / 2;
    for (int i = 0; i < values.length; i++) {
      final x = leftPad + stepX * i;
      final y = topPad + chartH * (1 - (values[i].abs() / maxVal).clamp(0.0, 1.0));
      pts.add(Offset(x, y));
    }

    final linePath = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (int i = 1; i < pts.length; i++) {
      linePath.lineTo(pts[i].dx, pts[i].dy);
    }

    if (fillArea) {
      final fillPath = Path.from(linePath)
        ..lineTo(pts.last.dx, topPad + chartH)
        ..lineTo(pts.first.dx, topPad + chartH)
        ..close();
      canvas.drawPath(
        fillPath,
        Paint()..color = _kChartSeriesColors[0].withValues(alpha: 0.14),
      );
    }

    canvas.drawPath(
      linePath,
      Paint()
        ..color = _kChartSeriesColors[0]
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    for (int i = 0; i < pts.length; i++) {
      canvas.drawCircle(pts[i], 3.8, Paint()..color = _kChartSeriesColors[0]);
      final lbl = labels[i].length > 8 ? '${labels[i].substring(0, 7)}…' : labels[i];
      _drawText(
        canvas,
        lbl,
        Offset((pts[i].dx - 16).clamp(leftPad, size.width - 42), topPad + chartH + 6),
        9.5,
      );
    }
  }

  void _drawText(Canvas canvas, String text, Offset offset, double fontSize,
      {double maxWidth = 60}) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(color: textColor, fontSize: fontSize),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: maxWidth);
    tp.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(covariant _AiChartPainter oldDelegate) =>
      oldDelegate.values != values || oldDelegate.type != type;
}

// =============================================================================
// 3. NATIVE FLOWCHART / CARTA ALIR CARD (Mermaid + JSON) + Export
// =============================================================================

class _FlowNode {
  final String id;
  final String label;
  final String shape; // 'start' | 'process' | 'decision'
  const _FlowNode({
    required this.id,
    required this.label,
    this.shape = 'process',
  });
}

class _FlowEdge {
  final String from;
  final String to;
  final String label;
  const _FlowEdge({required this.from, required this.to, this.label = ''});
}

class AiFlowchartVisualCard extends StatefulWidget {
  final String rawContent;
  final AppPalette palette;

  const AiFlowchartVisualCard({
    super.key,
    required this.rawContent,
    required this.palette,
  });

  @override
  State<AiFlowchartVisualCard> createState() => _AiFlowchartVisualCardState();
}

class _AiFlowchartVisualCardState extends State<AiFlowchartVisualCard> {
  final GlobalKey _repaintKey = GlobalKey();
  String _title = 'Carta Alir';
  final List<_FlowNode> _nodes = [];
  final List<_FlowEdge> _edges = [];

  @override
  void initState() {
    super.initState();
    _parse(widget.rawContent);
  }

  void _parse(String raw) {
    // 1. Try JSON format first
    try {
      final decoded = jsonDecode(raw.trim());
      if (decoded is Map) {
        _title = (decoded['title'] ?? 'Carta Alir').toString().trim();
        final nodes = decoded['nodes'];
        final edges = decoded['edges'];
        if (nodes is List) {
          for (final n in nodes.whereType<Map>()) {
            _nodes.add(_FlowNode(
              id: (n['id'] ?? '').toString(),
              label: (n['label'] ?? n['text'] ?? n['id'] ?? '').toString(),
              shape: (n['shape'] ?? n['type'] ?? 'process').toString(),
            ));
          }
        }
        if (edges is List) {
          for (final e in edges.whereType<Map>()) {
            _edges.add(_FlowEdge(
              from: (e['from'] ?? '').toString(),
              to: (e['to'] ?? '').toString(),
              label: (e['label'] ?? '').toString(),
            ));
          }
        }
        if (_nodes.isNotEmpty) return;
      }
    } catch (_) {}

    // 2. Parse Mermaid / arrow syntax: A[Mula] --> B{Semak?} -->|Ya| C[Tamat]
    final nodeMap = <String, _FlowNode>{};
    _FlowNode registerToken(String rawTok) {
      final t = rawTok.trim();
      final m = RegExp(r'^([A-Za-z0-9_]+)\s*(\(\[.*?\]\)|\(\(.*?\)\)|\{.*?\}|\[.*?\]|\(.*?\))?$')
          .firstMatch(t);
      if (m != null) {
        final id = m.group(1)!;
        final bracket = m.group(2);
        if (bracket != null && bracket.length >= 2) {
          String shape = 'process';
          String label = bracket.substring(1, bracket.length - 1).trim();
          if (bracket.startsWith('{')) {
            shape = 'decision';
          } else if (bracket.startsWith('(')) {
            shape = 'start';
            label = label.replaceAll(RegExp(r'^[\[\(]+|[\]\)]+$'), '').trim();
          }
          nodeMap[id] = _FlowNode(id: id, label: label, shape: shape);
        } else {
          nodeMap.putIfAbsent(id, () => _FlowNode(id: id, label: id));
        }
        return nodeMap[id]!;
      }
      final fallbackId = 'n${nodeMap.length + 1}';
      final node = _FlowNode(id: fallbackId, label: t);
      nodeMap[fallbackId] = node;
      return node;
    }

    for (final line in raw.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty ||
          trimmed.startsWith('%%') ||
          RegExp(r'^(graph|flowchart)\s+', caseSensitive: false)
              .hasMatch(trimmed)) {
        continue;
      }
      // Match A --> B or A -->|label| B or A -> B
      final edgeMatch = RegExp(
        r'^(.+?)\s*(?:--+>|==>)\s*(?:\|([^|]+)\|)?\s*(.+)$',
      ).firstMatch(trimmed);
      if (edgeMatch != null) {
        final left = registerToken(edgeMatch.group(1)!);
        final edgeLabel = (edgeMatch.group(2) ?? '').trim();
        final right = registerToken(edgeMatch.group(3)!);
        _edges.add(_FlowEdge(from: left.id, to: right.id, label: edgeLabel));
      }
    }
    _nodes.addAll(nodeMap.values);
  }

  @override
  Widget build(BuildContext context) {
    if (_nodes.isEmpty) return const SizedBox.shrink();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = isDark ? const Color(0xFF18191D) : Colors.white;
    final hairline = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : Colors.black.withValues(alpha: 0.09);

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RepaintBoundary(
            key: _repaintKey,
            child: Container(
              width: double.infinity,
              color: surface,
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _title,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: widget.palette.primaryText,
                    ),
                  ),
                  const SizedBox(height: 12),
                  for (int i = 0; i < _nodes.length; i++) ...[
                    _buildFlowNodeWidget(_nodes[i], isDark, hairline),
                    if (i < _nodes.length - 1) _buildConnector(_nodes[i], _nodes[i + 1]),
                  ],
                ],
              ),
            ),
          ),
          Divider(height: 1, color: hairline),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _compactActionChip(
                  label: 'PNG',
                  icon: CupertinoIcons.photo,
                  palette: widget.palette,
                  hairline: hairline,
                  onTap: () => _exportCapturedVisual(
                    boundaryKey: _repaintKey,
                    title: _title,
                    format: 'png',
                  ),
                ),
                _compactActionChip(
                  label: 'PDF',
                  icon: CupertinoIcons.doc_fill,
                  palette: widget.palette,
                  hairline: hairline,
                  onTap: () => _exportCapturedVisual(
                    boundaryKey: _repaintKey,
                    title: _title,
                    format: 'pdf',
                  ),
                ),
                _compactActionChip(
                  label: 'Word (.docx)',
                  icon: CupertinoIcons.doc_text_fill,
                  palette: widget.palette,
                  hairline: hairline,
                  onTap: () => _exportCapturedVisual(
                    boundaryKey: _repaintKey,
                    title: _title,
                    format: 'docx',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFlowNodeWidget(_FlowNode node, bool isDark, Color hairline) {
    final isStart = node.shape == 'start' || node.shape == 'end';
    final isDecision = node.shape == 'decision';
    final accent = isDecision
        ? const Color(0xFFD97706)
        : (isStart ? const Color(0xFF059669) : widget.palette.primaryAccent);

    return Center(
      child: Container(
        constraints: const BoxConstraints(minWidth: 160, maxWidth: 280),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: isDark ? 0.16 : 0.08),
          borderRadius: BorderRadius.circular(isStart ? 999 : (isDecision ? 4 : 10)),
          border: Border.all(
            color: accent.withValues(alpha: 0.65),
            width: isDecision ? 1.5 : 1.1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (isDecision) ...[
              Icon(CupertinoIcons.arrow_branch, size: 13, color: accent),
              const SizedBox(width: 6),
            ],
            Flexible(
              child: Text(
                node.label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: widget.palette.primaryText,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildConnector(_FlowNode from, _FlowNode to) {
    final matching = _edges.where((e) => e.from == from.id && e.to == to.id);
    final label = matching.isNotEmpty ? matching.first.label : '';
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Column(
          children: [
            if (label.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: widget.palette.mutedText,
                  ),
                ),
              ),
            Icon(
              CupertinoIcons.arrow_down,
              size: 14,
              color: widget.palette.mutedText,
            ),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// 4. DOCUMENT TEMPLATE CARD (Resume / Invoice / Proposal / Schedule / Report)
// =============================================================================

class AiTemplateVisualCard extends StatelessWidget {
  final String rawContent;
  final AppPalette palette;

  const AiTemplateVisualCard({
    super.key,
    required this.rawContent,
    required this.palette,
  });

  @override
  Widget build(BuildContext context) {
    String title = 'Templat Dokumen';
    String category = 'Templat';
    String bodyMarkdown = rawContent.trim();

    try {
      final decoded = jsonDecode(rawContent.trim());
      if (decoded is Map) {
        title = (decoded['title'] ?? title).toString().trim();
        category = (decoded['category'] ?? category).toString().trim();
        final sections = decoded['sections'];
        if (sections is List) {
          final buf = StringBuffer();
          for (final s in sections.whereType<Map>()) {
            final heading = (s['heading'] ?? s['title'] ?? '').toString();
            final content = (s['content'] ?? s['body'] ?? '').toString();
            if (heading.isNotEmpty) buf.writeln('## $heading');
            if (content.isNotEmpty) buf.writeln(content);
            buf.writeln();
          }
          bodyMarkdown = buf.toString().trim();
        } else if (decoded['markdown'] != null) {
          bodyMarkdown = decoded['markdown'].toString().trim();
        }
      }
    } catch (_) {}

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = isDark ? const Color(0xFF18191D) : Colors.white;
    final hairline = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : Colors.black.withValues(alpha: 0.09);

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            child: Row(
              children: [
                Icon(CupertinoIcons.doc_richtext,
                    size: 16, color: palette.primaryAccent),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        category.toUpperCase(),
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                          color: palette.primaryAccent,
                        ),
                      ),
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: palette.primaryText,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: hairline),
          Padding(
            padding: const EdgeInsets.all(14),
            child: SelectableText(
              bodyMarkdown,
              style: TextStyle(
                fontSize: 13.2,
                height: 1.5,
                color: palette.secondaryText,
              ),
            ),
          ),
          Divider(height: 1, color: hairline),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _compactActionChip(
                  label: 'Muat Turun PDF',
                  icon: CupertinoIcons.doc_fill,
                  palette: palette,
                  hairline: hairline,
                  onTap: () async {
                    final f = await AiDocumentExportService.instance.exportToPdf(
                      title: title,
                      markdownContent: bodyMarkdown,
                    );
                    SystemNoticeService.instance.show('Disimpan: ${f.fileName}');
                    await AiDocumentExportService.instance.shareExportedFile(f);
                  },
                ),
                _compactActionChip(
                  label: 'Muat Turun Word',
                  icon: CupertinoIcons.doc_text_fill,
                  palette: palette,
                  hairline: hairline,
                  onTap: () async {
                    final f =
                        await AiDocumentExportService.instance.exportToWordDocx(
                      title: title,
                      markdownContent: bodyMarkdown,
                    );
                    SystemNoticeService.instance.show('Disimpan: ${f.fileName}');
                    await AiDocumentExportService.instance.shareExportedFile(f);
                  },
                ),
                _compactActionChip(
                  label: 'Markdown (.md)',
                  icon: CupertinoIcons.arrow_down_doc,
                  palette: palette,
                  hairline: hairline,
                  onTap: () async {
                    final stem = AiDocumentExportService.sanitizeFileName(title);
                    final f =
                        await AiDocumentExportService.instance.exportTextFile(
                      fileName: '$stem.md',
                      content: '# $title\n\n$bodyMarkdown',
                    );
                    SystemNoticeService.instance.show('Disimpan: ${f.fileName}');
                    await AiDocumentExportService.instance.shareExportedFile(f);
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// 5. UNIVERSAL DOWNLOADABLE FILE CARD (```file:nama.ext ... ```)
// =============================================================================

class AiDownloadableFileCard extends StatefulWidget {
  final String fileName;
  final String content;
  final AppPalette palette;
  final String? fullMessageText;
  final void Function(String fileName, String revisionNote)? onRequestRevision;

  const AiDownloadableFileCard({
    super.key,
    required this.fileName,
    required this.content,
    required this.palette,
    this.fullMessageText,
    this.onRequestRevision,
  });

  @override
  State<AiDownloadableFileCard> createState() => _AiDownloadableFileCardState();
}

class _AiDownloadableFileCardState extends State<AiDownloadableFileCard> {
  bool _downloading = false;

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  /// Renders any ```chart JSON block in the message onto an offscreen canvas PNG
  /// so graphs can be embedded directly inside AI-generated PDF or Word (.docx) files.
  Future<List<AiExportEmbeddedImage>> _renderEmbeddedChartsForDoc() async {
    final source = '${widget.content}\n${widget.fullMessageText ?? ''}';
    final matches = RegExp(
      r'```(?:chart|graph)\s*\n([\s\S]*?)```',
      caseSensitive: false,
    ).allMatches(source);
    final images = <AiExportEmbeddedImage>[];
    for (final m in matches) {
      try {
        final decoded = jsonDecode((m.group(1) ?? '').trim());
        if (decoded is! Map) continue;
        final type = (decoded['type'] ?? 'bar').toString().toLowerCase().trim();
        final title = (decoded['title'] ?? 'Graf Data').toString().trim();
        final lbls = decoded['labels'];
        final vals = decoded['values'] ?? decoded['data'];
        if (lbls is! List || vals is! List) continue;
        final count = math.min(lbls.length, vals.length);
        if (count == 0) continue;
        final labels = [for (int i = 0; i < count; i++) lbls[i].toString()];
        final values = [
          for (int i = 0; i < count; i++)
            (vals[i] is num)
                ? (vals[i] as num).toDouble()
                : (double.tryParse(vals[i].toString()) ?? 0.0),
        ];

        const w = 900;
        const h = 480;
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(
          recorder,
          Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
        );
        canvas.drawRect(
          Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
          Paint()..color = Colors.white,
        );
        final painter = _AiChartPainter(
          type: type,
          labels: labels,
          values: values,
          textColor: const Color(0xFF374151),
          gridColor: const Color(0xFFE5E7EB),
        );
        canvas.save();
        canvas.translate(24, 24);
        painter.paint(canvas, const Size(852, 432));
        canvas.restore();
        final pic = recorder.endRecording();
        final img = await pic.toImage(w, h);
        final bd = await img.toByteData(format: ui.ImageByteFormat.png);
        if (bd != null) {
          images.add(AiExportEmbeddedImage(
            caption: title,
            pngBytes: bd.buffer.asUint8List(),
            widthPx: w,
            heightPx: h,
          ));
        }
      } catch (_) {}
    }
    return images;
  }

  Future<void> _download() async {
    if (_downloading) return;
    setState(() => _downloading = true);
    try {
      final lower = widget.fileName.toLowerCase();
      final svc = AiDocumentExportService.instance;
      late final AiExportedFile exported;
      if (lower.endsWith('.pdf')) {
        final embedded = await _renderEmbeddedChartsForDoc();
        exported = await svc.exportToPdf(
          title: widget.fileName
              .replaceAll(RegExp(r'\.pdf$', caseSensitive: false), ''),
          markdownContent: widget.content,
          images: embedded,
        );
      } else if (lower.endsWith('.docx')) {
        final embedded = await _renderEmbeddedChartsForDoc();
        exported = await svc.exportToWordDocx(
          title: widget.fileName
              .replaceAll(RegExp(r'\.docx$', caseSensitive: false), ''),
          markdownContent: widget.content,
          images: embedded,
        );
      } else if (lower.endsWith('.xlsx')) {
        final rows = widget.content
            .split('\n')
            .map((l) => l.trim())
            .where((l) => l.isNotEmpty)
            .map((l) => l.split(',').map((c) => c.trim()).toList())
            .toList();
        exported = await svc.exportTableToXlsx(
          title: widget.fileName
              .replaceAll(RegExp(r'\.xlsx$', caseSensitive: false), ''),
          rows: rows,
        );
      } else {
        exported = await svc.exportTextFile(
          fileName: widget.fileName,
          content: widget.content,
        );
      }
      SystemNoticeService.instance.show('Disimpan: ${exported.fileName}');
      await svc.shareExportedFile(exported);
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  Future<void> _openRevisionDialog() async {
    if (widget.onRequestRevision == null) return;
    final ctrl = TextEditingController();
    final note = await showCupertinoDialog<String>(
      context: context,
      builder: (dCtx) => CupertinoAlertDialog(
        title: Text('Betulkan ${widget.fileName}'),
        content: Column(
          children: [
            const SizedBox(height: 6),
            const Text(
              'Beritahu AI bahagian mana yang salah atau perlu diubah:',
              style: TextStyle(fontSize: 12.5),
            ),
            const SizedBox(height: 10),
            CupertinoTextField(
              controller: ctrl,
              placeholder: 'Cth: Tukar tajuk, betulkan ejaan, tambah jadual...',
              maxLines: 3,
              minLines: 2,
            ),
          ],
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(dCtx),
            child: const Text('Batal'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(dCtx, ctrl.text.trim()),
            child: const Text('Hantar ke AI'),
          ),
        ],
      ),
    );
    if (note != null && note.isNotEmpty) {
      widget.onRequestRevision!(widget.fileName, note);
    }
  }

  Future<void> _openPreviewSheet() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? const Color(0xFF141519) : Colors.white;
    final hairline = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : Colors.black.withValues(alpha: 0.08);
    final isCode = RegExp(
      r'\.(json|xml|yaml|yml|dart|py|js|ts|html|css|sql|sh)$',
      caseSensitive: false,
    ).hasMatch(widget.fileName);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sCtx) => DraggableScrollableSheet(
        initialChildSize: 0.82,
        minChildSize: 0.45,
        maxChildSize: 0.95,
        builder: (_, scrollCtrl) => Container(
          decoration: BoxDecoration(
            color: sheetBg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
                child: Row(
                  children: [
                    Icon(CupertinoIcons.doc_text_search,
                        size: 18, color: widget.palette.primaryAccent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.fileName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: widget.palette.primaryText,
                            ),
                          ),
                          Text(
                            'Pratonton sebelum muat turun',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: widget.palette.mutedText,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: () => Navigator.pop(sCtx),
                      icon: Icon(CupertinoIcons.xmark,
                          size: 18, color: widget.palette.mutedText),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: hairline),
              Expanded(
                child: SingleChildScrollView(
                  controller: scrollCtrl,
                  padding: const EdgeInsets.all(16),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF1C1E24)
                          : const Color(0xFFF9FAFB),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: hairline),
                    ),
                    child: SelectableText(
                      widget.content,
                      style: TextStyle(
                        fontFamily: isCode ? 'monospace' : null,
                        fontSize: isCode ? 12.5 : 14,
                        height: 1.55,
                        color: widget.palette.primaryText,
                      ),
                    ),
                  ),
                ),
              ),
              Divider(height: 1, color: hairline),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                  child: Row(
                    children: [
                      if (widget.onRequestRevision != null) ...[
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              Navigator.pop(sCtx);
                              _openRevisionDialog();
                            },
                            icon: const Icon(CupertinoIcons.pencil, size: 15),
                            label: const Text('Minta AI Betulkan'),
                          ),
                        ),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () {
                            Navigator.pop(sCtx);
                            _download();
                          },
                          icon: const Icon(CupertinoIcons.arrow_down_to_line,
                              size: 15),
                          label: const Text('Muat Turun'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = isDark ? const Color(0xFF18191D) : const Color(0xFFF9FAFB);
    final hairline = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : Colors.black.withValues(alpha: 0.08);
    final byteLen = utf8.encode(widget.content).length;

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: _openPreviewSheet,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: hairline),
        ),
        child: Row(
          children: [
            Icon(CupertinoIcons.doc_fill,
                size: 17, color: widget.palette.primaryAccent),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.fileName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: widget.palette.primaryText,
                    ),
                  ),
                  Text(
                    '${_formatBytes(byteLen)} · Tekan untuk pratonton',
                    style: TextStyle(
                      fontSize: 11,
                      color: widget.palette.mutedText,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Lihat fail',
              visualDensity: VisualDensity.compact,
              onPressed: _openPreviewSheet,
              icon: Icon(
                CupertinoIcons.eye,
                size: 16,
                color: widget.palette.secondaryText,
              ),
            ),
            if (widget.onRequestRevision != null)
              IconButton(
                tooltip: 'Minta AI betulkan',
                visualDensity: VisualDensity.compact,
                onPressed: _openRevisionDialog,
                icon: Icon(
                  CupertinoIcons.pencil,
                  size: 15,
                  color: widget.palette.secondaryText,
                ),
              ),
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: _downloading ? null : _download,
              child: Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: widget.palette.primaryAccent,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: _downloading
                    ? const Padding(
                        padding: EdgeInsets.all(8),
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(
                        CupertinoIcons.arrow_down_to_line,
                        size: 15,
                        color: Colors.white,
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
