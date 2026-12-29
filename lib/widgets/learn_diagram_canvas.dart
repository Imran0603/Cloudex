import 'dart:math' as math;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../models/quiz_learning_model.dart';
import '../theme/learn_design_system.dart';

/// Custom Engineering & Scientific Diagram Renderer with interactive hotspot
/// support for Study Notes (`StudyNoteBlockType.diagram`) and Interactive Quizzes
/// (`QuizQuestionType.diagramQuestion` & `QuizQuestionType.imageQuestion`).
///
/// Supports:
/// - Legacy engineering diagrams (`ohm_circuit`, `stress_strain`, `logic_gate`, etc.)
/// - `ee_symbol:<id>` for any of 42 IEEE/IEC electrical & electronic symbols
/// - `ee_circuit:<preset>` for standard electronic schematics
/// - Dynamic JSON `schematicData` (`{components: [...], wires: [...]}`) for AI BTX
class LearnDiagramCanvas extends StatelessWidget {
  final String diagramType;
  final List<DiagramHotspot> hotspots;
  final String? selectedHotspotId;
  final String? correctHotspotId;
  final bool showValidation;
  final ValueChanged<DiagramHotspot>? onSelectHotspot;
  final String? caption;
  final Map<String, dynamic>? schematicData;

  const LearnDiagramCanvas({
    super.key,
    required this.diagramType,
    this.hotspots = const [],
    this.selectedHotspotId,
    this.correctHotspotId,
    this.showValidation = false,
    this.onSelectHotspot,
    this.caption,
    this.schematicData,
  });

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          height: 220,
          width: double.infinity,
          decoration: BoxDecoration(
            color: c.surfaceSecondary,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: c.border, width: 0.9),
          ),
          clipBehavior: Clip.antiAlias,
          child: LayoutBuilder(
            builder: (context, constraints) {
              return Stack(
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _EngineeringDiagramPainter(
                        diagramType: diagramType,
                        colors: c,
                        schematicData: schematicData,
                      ),
                    ),
                  ),
                  for (final hs in hotspots)
                    Positioned(
                      left: (hs.normalizedX * constraints.maxWidth) - 18,
                      top: (hs.normalizedY * constraints.maxHeight) - 18,
                      child: _buildHotspotPin(hs, c),
                    ),
                ],
              );
            },
          ),
        ),
        if (caption != null && caption!.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            caption!,
            style: LearnTypography.caption(c).copyWith(
              fontStyle: FontStyle.italic,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildHotspotPin(DiagramHotspot hs, LearnColors c) {
    final isSelected = selectedHotspotId == hs.id;
    final isCorrect = correctHotspotId == hs.id;

    Color bg = c.surface;
    Color border = c.accent;
    Color text = c.textPrimary;

    if (showValidation) {
      if (isCorrect) {
        bg = c.success;
        border = c.success;
        text = Colors.white;
      } else if (isSelected && !isCorrect) {
        bg = c.danger;
        border = c.danger;
        text = Colors.white;
      }
    } else if (isSelected) {
      bg = c.accent;
      border = c.accent;
      text = Colors.white;
    }

    return GestureDetector(
      onTap: onSelectHotspot != null ? () => onSelectHotspot!(hs) : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: border, width: 1.5),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.18),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isSelected
                  ? CupertinoIcons.smallcircle_fill_circle_fill
                  : CupertinoIcons.circle,
              size: 13,
              color: text,
            ),
            const SizedBox(width: 5),
            Text(
              hs.label,
              style: TextStyle(
                color: text,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EngineeringDiagramPainter extends CustomPainter {
  final String diagramType;
  final LearnColors colors;
  final Map<String, dynamic>? schematicData;

  const _EngineeringDiagramPainter({
    required this.diagramType,
    required this.colors,
    this.schematicData,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Subtle blueprint grid lines
    final gridPaint = Paint()
      ..color = colors.border.withValues(alpha: 0.35)
      ..strokeWidth = 0.6;
    const step = 28.0;
    for (double x = 0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double y = 0; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final axisPaint = Paint()
      ..color = colors.textMuted
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke;

    final curvePaint = Paint()
      ..color = colors.accent
      ..strokeWidth = 2.8
      ..style = PaintingStyle.stroke;

    if (schematicData != null && schematicData!.isNotEmpty) {
      ElectricalSchematicEngine.paintSchematic(
        canvas,
        size,
        schematicData!,
        colors,
      );
      return;
    }

    if (diagramType.startsWith('ee_symbol:')) {
      final symId = diagramType.substring('ee_symbol:'.length).trim();
      ElectricalSymbolPainter.paintCenteredSymbol(
        canvas,
        size,
        symId,
        colors,
      );
      return;
    }

    if (diagramType.startsWith('ee_circuit:')) {
      final preset = diagramType.substring('ee_circuit:'.length).trim();
      final presetData = ElectricalSchematicEngine.presetSchematic(preset);
      ElectricalSchematicEngine.paintSchematic(
        canvas,
        size,
        presetData,
        colors,
      );
      return;
    }

    switch (diagramType) {
      case 'stress_strain':
        _paintStressStrain(canvas, size, axisPaint, curvePaint);
        break;
      case 'ohm_circuit':
        _paintOhmCircuit(canvas, size, axisPaint, curvePaint);
        break;
      case 'cantilever_beam':
        _paintCantileverBeam(canvas, size, axisPaint, curvePaint);
        break;
      case 'logic_gate':
        _paintLogicGate(canvas, size, axisPaint, curvePaint);
        break;
      case 'cpu_architecture':
        _paintCpuArchitecture(canvas, size, axisPaint, curvePaint);
        break;
      case 'flowchart_selection':
        _paintFlowchartSelection(canvas, size, axisPaint, curvePaint);
        break;
      case 'vector_resultant':
        _paintVectorResultant(canvas, size, axisPaint, curvePaint);
        break;
      default:
        _paintStressStrain(canvas, size, axisPaint, curvePaint);
    }
  }

  void _paintStressStrain(
    Canvas canvas,
    Size size,
    Paint axisPaint,
    Paint curvePaint,
  ) {
    final left = size.width * 0.12;
    final bottom = size.height * 0.84;
    final top = size.height * 0.12;
    final right = size.width * 0.90;

    // Axes
    canvas.drawLine(Offset(left, top), Offset(left, bottom), axisPaint);
    canvas.drawLine(Offset(left, bottom), Offset(right, bottom), axisPaint);

    // Stress-strain curve
    final path = Path()
      ..moveTo(left, bottom)
      ..lineTo(size.width * 0.32, size.height * 0.38) // Linear elastic
      ..quadraticBezierTo(
        size.width * 0.48,
        size.height * 0.16,
        size.width * 0.64,
        size.height * 0.18, // UTS Peak
      )
      ..quadraticBezierTo(
        size.width * 0.78,
        size.height * 0.20,
        size.width * 0.86,
        size.height * 0.34, // Fracture
      );
    canvas.drawPath(path, curvePaint);

    _drawLabel(canvas, 'Stress (σ)', Offset(left + 8, top + 2));
    _drawLabel(canvas, 'Strain (ε)', Offset(right - 64, bottom - 20));
  }

  void _paintOhmCircuit(
    Canvas canvas,
    Size size,
    Paint axisPaint,
    Paint curvePaint,
  ) {
    final left = size.width * 0.16;
    final right = size.width * 0.80;
    final top = size.height * 0.24;
    final bottom = size.height * 0.80;
    final midX = size.width * 0.52;

    final wirePaint = Paint()
      ..color = colors.textSecondary
      ..strokeWidth = 2.2
      ..style = PaintingStyle.stroke;

    // Main outer loop + middle branch
    canvas.drawRect(Rect.fromLTRB(left, top, right, bottom), wirePaint);
    canvas.drawLine(Offset(midX, top), Offset(midX, bottom), wirePaint);

    // Highlight junction node A
    final nodePaint = Paint()
      ..color = colors.accent
      ..style = PaintingStyle.fill;
    canvas.drawCircle(Offset(midX, top), 5.5, nodePaint);
    canvas.drawCircle(Offset(midX, bottom), 5.5, nodePaint);

    _drawLabel(canvas, 'R1 = 4 Ω', Offset(size.width * 0.30, top - 18));
    _drawLabel(canvas, 'I_total →', Offset(size.width * 0.22, top + 8));
  }

  void _paintCantileverBeam(
    Canvas canvas,
    Size size,
    Paint axisPaint,
    Paint curvePaint,
  ) {
    final wallX = size.width * 0.16;
    final beamY = size.height * 0.46;
    final beamRight = size.width * 0.82;

    // Fixed wall support hatching
    canvas.drawLine(
      Offset(wallX, size.height * 0.20),
      Offset(wallX, size.height * 0.76),
      axisPaint..strokeWidth = 3.0,
    );

    // Beam body
    final beamRect = Rect.fromLTRB(wallX, beamY - 12, beamRight, beamY + 12);
    canvas.drawRect(
      beamRect,
      Paint()
        ..color = colors.accentSoft
        ..style = PaintingStyle.fill,
    );
    canvas.drawRect(beamRect, curvePaint);

    // Point load arrow at right tip
    final arrowPaint = Paint()
      ..color = colors.danger
      ..strokeWidth = 2.8;
    canvas.drawLine(
      Offset(beamRight, beamY - 52),
      Offset(beamRight, beamY - 14),
      arrowPaint,
    );
    _drawLabel(canvas, 'Fixed Support (Max Moment M = P·L)',
        Offset(wallX + 8, size.height * 0.72));
    _drawLabel(canvas, 'Load P ↓', Offset(beamRight - 28, beamY - 72));
  }

  void _paintLogicGate(
    Canvas canvas,
    Size size,
    Paint axisPaint,
    Paint curvePaint,
  ) {
    final cx = size.width * 0.50;
    final cy = size.height * 0.50;

    // Input wires
    canvas.drawLine(Offset(cx - 110, cy - 18), Offset(cx - 40, cy - 18), axisPaint);
    canvas.drawLine(Offset(cx - 110, cy + 18), Offset(cx - 40, cy + 18), axisPaint);

    // AND gate D-shape
    final path = Path()
      ..moveTo(cx - 40, cy - 34)
      ..lineTo(cx, cy - 34)
      ..arcToPoint(
        Offset(cx, cy + 34),
        radius: const Radius.circular(34),
        clockwise: true,
      )
      ..lineTo(cx - 40, cy + 34)
      ..close();
    canvas.drawPath(path, curvePaint);

    // Output wire
    canvas.drawLine(Offset(cx + 34, cy), Offset(cx + 110, cy), axisPaint);

    _drawLabel(canvas, 'Input A (1)', Offset(cx - 115, cy - 38));
    _drawLabel(canvas, 'Input B (1)', Offset(cx - 115, cy + 24));
    _drawLabel(canvas, 'Y = A · B (1)', Offset(cx + 42, cy - 22));
  }

  void _paintCpuArchitecture(
    Canvas canvas,
    Size size,
    Paint axisPaint,
    Paint accentPaint,
  ) {
    final fillBox = Paint()
      ..color = colors.surface
      ..style = PaintingStyle.fill;
    final boxBorder = Paint()
      ..color = colors.border
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke;
    final accentFill = Paint()
      ..color = colors.primarySoft
      ..style = PaintingStyle.fill;

    void drawBox(Rect r, String label, {bool highlighted = false}) {
      final rr = RRect.fromRectAndRadius(r, const Radius.circular(8));
      canvas.drawRRect(rr, highlighted ? accentFill : fillBox);
      canvas.drawRRect(rr, highlighted ? accentPaint : boxBorder);
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            color: highlighted ? colors.primary : colors.textPrimary,
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: r.width - 6);
      tp.paint(
        canvas,
        Offset(r.center.dx - tp.width / 2, r.center.dy - tp.height / 2),
      );
    }

    void drawArrow(Offset a, Offset b, Paint p) {
      canvas.drawLine(a, b, p);
      final dir = (b - a);
      final len = dir.distance;
      if (len < 1) return;
      final ux = dir.dx / len;
      final uy = dir.dy / len;
      final head = Path()
        ..moveTo(b.dx, b.dy)
        ..lineTo(b.dx - ux * 7 - uy * 4, b.dy - uy * 7 + ux * 4)
        ..lineTo(b.dx - ux * 7 + uy * 4, b.dy - uy * 7 - ux * 4)
        ..close();
      canvas.drawPath(head, Paint()..color = p.color);
    }

    final w = size.width;
    final h = size.height;

    // Input (left)
    final inputR = Rect.fromLTWH(14, h * 0.34, w * 0.18, 42);
    drawBox(inputR, 'INPUT\nKeyboard');

    // CPU outer frame (center-top)
    final cpuR = Rect.fromLTWH(w * 0.30, 18, w * 0.40, 112);
    final cpuRR = RRect.fromRectAndRadius(cpuR, const Radius.circular(11));
    canvas.drawRRect(cpuRR, fillBox);
    canvas.drawRRect(cpuRR, accentPaint);
    _drawLabel(canvas, 'CPU', Offset(cpuR.left + 8, cpuR.top + 5));

    drawBox(
      Rect.fromLTWH(cpuR.left + 8, cpuR.top + 24, cpuR.width - 16, 26),
      'Control Unit (CU)',
      highlighted: true,
    );
    drawBox(
      Rect.fromLTWH(cpuR.left + 8, cpuR.top + 56, (cpuR.width - 22) / 2, 44),
      'ALU\n(+ - * /)',
    );
    drawBox(
      Rect.fromLTWH(
        cpuR.left + 14 + (cpuR.width - 22) / 2,
        cpuR.top + 56,
        (cpuR.width - 22) / 2,
        44,
      ),
      'Registers\n(PC, IR)',
    );

    // RAM (bottom center)
    final ramR = Rect.fromLTWH(w * 0.30, h - 54, w * 0.40, 38);
    drawBox(ramR, 'Main Memory (RAM)');

    // Output (right)
    final outR = Rect.fromLTWH(w * 0.78, h * 0.34, w * 0.18, 42);
    drawBox(outR, 'OUTPUT\nDisplay');

    // Arrows
    drawArrow(
      Offset(inputR.right, inputR.center.dy),
      Offset(cpuR.left, inputR.center.dy),
      axisPaint,
    );
    drawArrow(
      Offset(cpuR.right, outR.center.dy),
      Offset(outR.left, outR.center.dy),
      axisPaint,
    );
    // Bidirectional bus CPU <-> RAM
    drawArrow(
      Offset(cpuR.center.dx - 16, cpuR.bottom),
      Offset(ramR.center.dx - 16, ramR.top),
      axisPaint,
    );
    drawArrow(
      Offset(ramR.center.dx + 16, ramR.top),
      Offset(cpuR.center.dx + 16, cpuR.bottom),
      axisPaint,
    );
    _drawLabel(canvas, 'System Bus', Offset(cpuR.center.dx + 24, cpuR.bottom + 8));
  }

  void _paintFlowchartSelection(
    Canvas canvas,
    Size size,
    Paint axisPaint,
    Paint accentPaint,
  ) {
    final fillBox = Paint()
      ..color = colors.surface
      ..style = PaintingStyle.fill;
    final boxBorder = Paint()
      ..color = colors.border
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke;
    final accentFill = Paint()
      ..color = colors.primarySoft
      ..style = PaintingStyle.fill;

    void drawCenteredText(Offset c, String text, {bool accent = false, double fs = 9.8}) {
      final tp = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            color: accent ? colors.primary : colors.textPrimary,
            fontSize: fs,
            fontWeight: FontWeight.w700,
          ),
        ),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(c.dx - tp.width / 2, c.dy - tp.height / 2));
    }

    void drawArrow(Offset a, Offset b) {
      canvas.drawLine(a, b, axisPaint);
      final d = b - a;
      final len = d.distance;
      if (len < 1) return;
      final ux = d.dx / len;
      final uy = d.dy / len;
      final head = Path()
        ..moveTo(b.dx, b.dy)
        ..lineTo(b.dx - ux * 6 - uy * 3.5, b.dy - uy * 6 + ux * 3.5)
        ..lineTo(b.dx - ux * 6 + uy * 3.5, b.dy - uy * 6 - ux * 3.5)
        ..close();
      canvas.drawPath(head, Paint()..color = axisPaint.color);
    }

    final cx = size.width * 0.48;

    // 1. START (Oval)
    final startR = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(cx, 22), width: 76, height: 24),
      const Radius.circular(14),
    );
    canvas.drawRRect(startR, accentFill);
    canvas.drawRRect(startR, accentPaint);
    drawCenteredText(Offset(cx, 22), 'START', accent: true);

    // 2. READ (Parallelogram)
    final readY = 60.0;
    final para = Path()
      ..moveTo(cx - 56, readY - 12)
      ..lineTo(cx + 66, readY - 12)
      ..lineTo(cx + 56, readY + 12)
      ..lineTo(cx - 66, readY + 12)
      ..close();
    canvas.drawPath(para, fillBox);
    canvas.drawPath(para, boxBorder);
    drawCenteredText(Offset(cx, readY), 'READ L, W');
    drawArrow(Offset(cx, 34), Offset(cx, readY - 12));

    // 3. Process (Rectangle)
    final procY = 98.0;
    final procR = Rect.fromCenter(center: Offset(cx, procY), width: 112, height: 24);
    canvas.drawRect(procR, fillBox);
    canvas.drawRect(procR, boxBorder);
    drawCenteredText(Offset(cx, procY), 'area = L * W');
    drawArrow(Offset(cx, readY + 12), Offset(cx, procY - 12));

    // 4. Decision (Diamond)
    final decY = 146.0;
    final dia = Path()
      ..moveTo(cx, decY - 22)
      ..lineTo(cx + 52, decY)
      ..lineTo(cx, decY + 22)
      ..lineTo(cx - 52, decY)
      ..close();
    canvas.drawPath(dia, accentFill);
    canvas.drawPath(dia, accentPaint);
    drawCenteredText(Offset(cx, decY), 'area ≥ 100?', accent: true, fs: 9.2);
    drawArrow(Offset(cx, procY + 12), Offset(cx, decY - 22));

    // Left YES branch
    final leftX = cx - 96;
    final leftBox = Rect.fromCenter(center: Offset(leftX, decY), width: 70, height: 26);
    canvas.drawRect(leftBox, fillBox);
    canvas.drawRect(leftBox, boxBorder);
    drawCenteredText(Offset(leftX, decY), 'PRINT "Big"', fs: 9.0);
    drawArrow(Offset(cx - 52, decY), Offset(leftBox.right, decY));
    _drawLabel(canvas, 'YES', Offset(cx - 64, decY - 16));

    // Right NO branch
    final rightX = cx + 96;
    final rightBox = Rect.fromCenter(center: Offset(rightX, decY), width: 72, height: 26);
    canvas.drawRect(rightBox, fillBox);
    canvas.drawRect(rightBox, boxBorder);
    drawCenteredText(Offset(rightX, decY), 'PRINT "Std"', fs: 9.0);
    drawArrow(Offset(cx + 52, decY), Offset(rightBox.left, decY));
    _drawLabel(canvas, 'NO', Offset(cx + 50, decY - 16));

    // 5. END (Oval)
    final endY = 196.0;
    final endR = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(cx, endY), width: 72, height: 24),
      const Radius.circular(14),
    );
    canvas.drawRRect(endR, fillBox);
    canvas.drawRRect(endR, boxBorder);
    drawCenteredText(Offset(cx, endY), 'END');

    // Join branches to END
    canvas.drawLine(Offset(leftX, leftBox.bottom), Offset(leftX, endY), axisPaint);
    drawArrow(Offset(leftX, endY), Offset(cx - 36, endY));
    canvas.drawLine(Offset(rightX, rightBox.bottom), Offset(rightX, endY), axisPaint);
    drawArrow(Offset(rightX, endY), Offset(cx + 36, endY));
  }

  void _paintVectorResultant(
    Canvas canvas,
    Size size,
    Paint axisPaint,
    Paint accentPaint,
  ) {
    final origin = Offset(48, size.height - 36);
    final f1End = Offset(origin.dx + 140, origin.dy);
    final f2End = Offset(origin.dx + 68, origin.dy - 92);
    final resEnd = Offset(f1End.dx + 68, f2End.dy);

    // Axes
    canvas.drawLine(origin, Offset(size.width - 24, origin.dy), axisPaint);
    canvas.drawLine(origin, Offset(origin.dx, 20), axisPaint);

    // Vectors F1, F2, Resultant R
    final bluePaint = Paint()
      ..color = colors.secondaryBlue
      ..strokeWidth = 2.4;
    canvas.drawLine(origin, f1End, bluePaint);
    canvas.drawLine(origin, f2End, bluePaint);
    canvas.drawLine(origin, resEnd, accentPaint);

    // Parallelogram guide lines
    final guide = Paint()
      ..color = colors.textMuted.withValues(alpha: 0.45)
      ..strokeWidth = 1.1;
    canvas.drawLine(f1End, resEnd, guide);
    canvas.drawLine(f2End, resEnd, guide);

    _drawLabel(canvas, 'F₁ = 8 N', Offset(origin.dx + 58, origin.dy + 6));
    _drawLabel(canvas, 'F₂ = 6 N', Offset(origin.dx + 8, origin.dy - 66));
    _drawLabel(canvas, 'R = F₁ + F₂', Offset(resEnd.dx - 40, resEnd.dy - 18));
    _drawLabel(canvas, 'θ', Offset(origin.dx + 28, origin.dy - 20));
  }

  void _drawLabel(Canvas canvas, String text, Offset offset) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: colors.textSecondary,
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(covariant _EngineeringDiagramPainter oldDelegate) {
    return oldDelegate.diagramType != diagramType ||
        oldDelegate.schematicData != schematicData ||
        oldDelegate.colors.isDark != colors.isDark;
  }
}

/// Complete IEEE/IEC Electrical & Electronic Component Symbol Catalog (42 symbols)
/// available to CloudeX eLearning quizzes, study notes, and BTX AI packages.
class ElectricalSymbolCatalog {
  ElectricalSymbolCatalog._();

  static const Map<String, ({String nameEn, String nameMs, String category})>
      symbols = {
    // Sources & Power
    'dc_source': (nameEn: 'DC Voltage Source / Battery', nameMs: 'Sumber Voltan AT / Bateri', category: 'Power'),
    'ac_source': (nameEn: 'AC Voltage Source', nameMs: 'Sumber Voltan AU', category: 'Power'),
    'current_source': (nameEn: 'Current Source', nameMs: 'Sumber Arus', category: 'Power'),
    'ground': (nameEn: 'Earth Ground (GND)', nameMs: 'Bumi (GND)', category: 'Power'),
    'vcc': (nameEn: 'VCC Power Rail', nameMs: 'Bekalan VCC', category: 'Power'),
    'fuse': (nameEn: 'Fuse', nameMs: 'Fius', category: 'Power'),
    // Passives
    'resistor': (nameEn: 'Resistor', nameMs: 'Perintang', category: 'Passive'),
    'variable_resistor': (nameEn: 'Variable Resistor', nameMs: 'Perintang Boleh Laras', category: 'Passive'),
    'potentiometer': (nameEn: 'Potentiometer', nameMs: 'Meter Upaya', category: 'Passive'),
    'ldr': (nameEn: 'LDR (Photoresistor)', nameMs: 'Perintang Peka Cahaya (LDR)', category: 'Passive'),
    'thermistor': (nameEn: 'Thermistor (NTC/PTC)', nameMs: 'Termistor', category: 'Passive'),
    'capacitor': (nameEn: 'Capacitor', nameMs: 'Kapasitor', category: 'Passive'),
    'polarized_capacitor': (nameEn: 'Polarized Electrolytic Capacitor', nameMs: 'Kapasitor Berkutub', category: 'Passive'),
    'inductor': (nameEn: 'Inductor / Coil', nameMs: 'Induktor / Gegelung', category: 'Passive'),
    'transformer': (nameEn: 'Transformer', nameMs: 'Transformer', category: 'Passive'),
    // Switches & Electromechanical
    'switch_spst': (nameEn: 'SPST Switch', nameMs: 'Suis SPST', category: 'Switch'),
    'switch_spdt': (nameEn: 'SPDT Switch', nameMs: 'Suis SPDT', category: 'Switch'),
    'push_button': (nameEn: 'Push Button Switch', nameMs: 'Suis Tekan', category: 'Switch'),
    'relay': (nameEn: 'Electromagnetic Relay', nameMs: 'Geganti Elektromagnet', category: 'Switch'),
    'motor': (nameEn: 'Electric Motor', nameMs: 'Motor Elektrik', category: 'Electromechanical'),
    // Semiconductors & Diodes
    'diode': (nameEn: 'PN Junction Diode', nameMs: 'Diod Simpang PN', category: 'Semiconductor'),
    'led': (nameEn: 'Light Emitting Diode (LED)', nameMs: 'Diod Pemancar Cahaya (LED)', category: 'Semiconductor'),
    'zener_diode': (nameEn: 'Zener Diode', nameMs: 'Diod Zener', category: 'Semiconductor'),
    'photodiode': (nameEn: 'Photodiode', nameMs: 'Fotodiod', category: 'Semiconductor'),
    'schottky_diode': (nameEn: 'Schottky Diode', nameMs: 'Diod Schottky', category: 'Semiconductor'),
    'bjt_npn': (nameEn: 'NPN BJT Transistor', nameMs: 'Transistor BJT NPN', category: 'Semiconductor'),
    'bjt_pnp': (nameEn: 'PNP BJT Transistor', nameMs: 'Transistor BJT PNP', category: 'Semiconductor'),
    'mosfet_n': (nameEn: 'N-Channel MOSFET', nameMs: 'MOSFET Saluran-N', category: 'Semiconductor'),
    'mosfet_p': (nameEn: 'P-Channel MOSFET', nameMs: 'MOSFET Saluran-P', category: 'Semiconductor'),
    // Analog ICs
    'op_amp': (nameEn: 'Operational Amplifier (Op-Amp)', nameMs: 'Penguat Kendalian (Op-Amp)', category: 'Analog IC'),
    'comparator': (nameEn: 'Voltage Comparator', nameMs: 'Pembanding Voltan', category: 'Analog IC'),
    'voltage_regulator': (nameEn: 'Linear Voltage Regulator', nameMs: 'Pengatur Voltan', category: 'Analog IC'),
    // Digital Logic Gates
    'gate_and': (nameEn: 'AND Gate', nameMs: 'Get DAN (AND)', category: 'Logic Gate'),
    'gate_or': (nameEn: 'OR Gate', nameMs: 'Get ATAU (OR)', category: 'Logic Gate'),
    'gate_not': (nameEn: 'NOT Gate (Inverter)', nameMs: 'Get TAK (NOT)', category: 'Logic Gate'),
    'gate_nand': (nameEn: 'NAND Gate', nameMs: 'Get TAK-DAN (NAND)', category: 'Logic Gate'),
    'gate_nor': (nameEn: 'NOR Gate', nameMs: 'Get TAK-ATAU (NOR)', category: 'Logic Gate'),
    'gate_xor': (nameEn: 'XOR Gate', nameMs: 'Get XOR', category: 'Logic Gate'),
    'gate_xnor': (nameEn: 'XNOR Gate', nameMs: 'Get XNOR', category: 'Logic Gate'),
    // Meters & Indicators
    'ammeter': (nameEn: 'Ammeter', nameMs: 'Ammeter', category: 'Meter'),
    'voltmeter': (nameEn: 'Voltmeter', nameMs: 'Voltmeter', category: 'Meter'),
    'ohmmeter': (nameEn: 'Ohmmeter', nameMs: 'Ohmmeter', category: 'Meter'),
    'lamp': (nameEn: 'Lamp / Bulb', nameMs: 'Mentol / Lampu', category: 'Indicator'),
    'buzzer': (nameEn: 'Buzzer / Speaker', nameMs: 'Pembaz / Pembesar Suara', category: 'Indicator'),
  };

  static String normalizeId(String raw) {
    final s = raw.trim().toLowerCase().replaceAll('-', '_').replaceAll(' ', '_');
    const aliases = {
      'battery': 'dc_source',
      'cell': 'dc_source',
      'gnd': 'ground',
      'earth': 'ground',
      'switch': 'switch_spst',
      'bulb': 'lamp',
      'speaker': 'buzzer',
      'npn': 'bjt_npn',
      'pnp': 'bjt_pnp',
      'nmos': 'mosfet_n',
      'pmos': 'mosfet_p',
      'opamp': 'op_amp',
      'and': 'gate_and',
      'or': 'gate_or',
      'not': 'gate_not',
      'inverter': 'gate_not',
      'nand': 'gate_nand',
      'nor': 'gate_nor',
      'xor': 'gate_xor',
      'xnor': 'gate_xnor',
      'zener': 'zener_diode',
      'schottky': 'schottky_diode',
      'electrolytic_capacitor': 'polarized_capacitor',
      'coil': 'inductor',
      'pot': 'potentiometer',
    };
    return aliases[s] ?? s;
  }
}

/// Reusable inline widget to display any of the 42 Electrical/Electronic
/// component symbols cleanly (used in Image Selection cards, Matching, Notes).
class ElectricalSymbolWidget extends StatelessWidget {
  final String symbolId;
  final LearnColors colors;
  final double size;
  final String? label;

  const ElectricalSymbolWidget({
    super.key,
    required this.symbolId,
    required this.colors,
    this.size = 76,
    this.label,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size * 1.4,
      height: size,
      child: CustomPaint(
        painter: _SingleElectricalSymbolCustomPainter(
          symbolId: symbolId,
          colors: colors,
          label: label,
        ),
      ),
    );
  }
}

class _SingleElectricalSymbolCustomPainter extends CustomPainter {
  final String symbolId;
  final LearnColors colors;
  final String? label;

  const _SingleElectricalSymbolCustomPainter({
    required this.symbolId,
    required this.colors,
    this.label,
  });

  @override
  void paint(Canvas canvas, Size size) {
    ElectricalSymbolPainter.paintCenteredSymbol(
      canvas,
      size,
      symbolId,
      colors,
      labelOverride: label,
    );
  }

  @override
  bool shouldRepaint(covariant _SingleElectricalSymbolCustomPainter old) =>
      old.symbolId != symbolId ||
      old.colors.isDark != colors.isDark ||
      old.label != label;
}

/// Core IEEE/IEC vector painter for all 42 Electrical & Electronic symbols.
/// Draws each component centered at `(0, 0)` within a nominal `[-36, 36] x [-22, 22]`
/// bounding box so it scales and rotates seamlessly in schematics or standalone cards.
class ElectricalSymbolPainter {
  ElectricalSymbolPainter._();

  static void paintCenteredSymbol(
    Canvas canvas,
    Size size,
    String rawSymbolId,
    LearnColors colors, {
    String? labelOverride,
  }) {
    final id = ElectricalSymbolCatalog.normalizeId(rawSymbolId);
    final scale = math.min(size.width / 100, size.height / 76).clamp(0.75, 2.2);
    canvas.save();
    canvas.translate(size.width / 2, size.height * 0.46);
    canvas.scale(scale, scale);
    drawComponent(canvas, id, colors);
    canvas.restore();

    final info = ElectricalSymbolCatalog.symbols[id];
    final caption = labelOverride ?? info?.nameEn;
    if (caption != null && caption.isNotEmpty && size.height >= 90) {
      final tp = TextPainter(
        text: TextSpan(
          text: caption,
          style: TextStyle(
            color: colors.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: size.width - 16);
      tp.paint(
        canvas,
        Offset((size.width - tp.width) / 2, size.height - tp.height - 10),
      );
    }
  }

  static void drawComponent(
    Canvas canvas,
    String rawId,
    LearnColors colors, {
    Color? strokeOverride,
  }) {
    final id = ElectricalSymbolCatalog.normalizeId(rawId);
    final stroke = Paint()
      ..color = strokeOverride ?? colors.textPrimary
      ..strokeWidth = 2.2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final accent = Paint()
      ..color = colors.secondaryBlue
      ..strokeWidth = 2.2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()
      ..color = strokeOverride ?? colors.textPrimary
      ..style = PaintingStyle.fill;

    switch (id) {
      case 'resistor':
        _drawLeads(canvas, stroke, -34, -18, 18, 34);
        final p = Path()..moveTo(-18, 0);
        const xs = [-15.0, -9.0, -3.0, 3.0, 9.0, 15.0];
        for (int i = 0; i < xs.length; i++) {
          p.lineTo(xs[i], i.isEven ? -8 : 8);
        }
        p.lineTo(18, 0);
        canvas.drawPath(p, stroke);
        break;

      case 'variable_resistor':
      case 'potentiometer':
        drawComponent(canvas, 'resistor', colors, strokeOverride: strokeOverride);
        if (id == 'potentiometer') {
          canvas.drawLine(const Offset(0, -22), const Offset(0, -10), accent);
          _drawArrowHead(canvas, const Offset(0, -10), math.pi / 2, accent);
        } else {
          canvas.drawLine(const Offset(-14, 15), const Offset(14, -15), accent);
          _drawArrowHead(canvas, const Offset(14, -15), -math.pi / 4, accent);
        }
        break;

      case 'ldr':
        canvas.drawCircle(Offset.zero, 20, stroke..strokeWidth = 1.5);
        stroke.strokeWidth = 2.2;
        drawComponent(canvas, 'resistor', colors, strokeOverride: strokeOverride);
        _drawLightArrows(canvas, accent, incoming: true);
        break;

      case 'thermistor':
        drawComponent(canvas, 'resistor', colors, strokeOverride: strokeOverride);
        canvas.drawLine(const Offset(-14, 14), const Offset(-8, 14), accent);
        canvas.drawLine(const Offset(-8, 14), const Offset(12, -14), accent);
        break;

      case 'capacitor':
        _drawLeads(canvas, stroke, -34, -4, 4, 34);
        canvas.drawLine(const Offset(-4, -14), const Offset(-4, 14), stroke);
        canvas.drawLine(const Offset(4, -14), const Offset(4, 14), stroke);
        break;

      case 'polarized_capacitor':
        _drawLeads(canvas, stroke, -34, -4, 4, 34);
        canvas.drawLine(const Offset(-4, -14), const Offset(-4, 14), stroke);
        final arc = Path()
          ..moveTo(6, -14)
          ..quadraticBezierTo(1, 0, 6, 14);
        canvas.drawPath(arc, stroke);
        _drawMiniText(canvas, '+', const Offset(-14, -17), colors.secondaryBlue);
        break;

      case 'inductor':
        _drawLeads(canvas, stroke, -34, -20, 20, 34);
        for (int i = 0; i < 4; i++) {
          final cx = -15.0 + i * 10.0;
          canvas.drawArc(
            Rect.fromCenter(center: Offset(cx, 0), width: 10, height: 16),
            math.pi,
            math.pi,
            false,
            stroke,
          );
        }
        break;

      case 'transformer':
        // Left coil + core lines + right coil
        for (int i = 0; i < 3; i++) {
          final cy = -10.0 + i * 10.0;
          canvas.drawArc(
            Rect.fromCenter(center: Offset(-12, cy), width: 14, height: 10),
            -math.pi / 2,
            math.pi,
            false,
            stroke,
          );
          canvas.drawArc(
            Rect.fromCenter(center: Offset(12, cy), width: 14, height: 10),
            math.pi / 2,
            math.pi,
            false,
            stroke,
          );
        }
        canvas.drawLine(const Offset(-2, -16), const Offset(-2, 16), accent);
        canvas.drawLine(const Offset(2, -16), const Offset(2, 16), accent);
        break;

      case 'dc_source':
        _drawLeads(canvas, stroke, -34, -5, 5, 34);
        canvas.drawLine(const Offset(-5, -16), const Offset(-5, 16), stroke);
        canvas.drawLine(
          const Offset(5, -9),
          const Offset(5, 9),
          stroke..strokeWidth = 3.6,
        );
        _drawMiniText(canvas, '+', const Offset(-16, -18), colors.secondaryBlue);
        _drawMiniText(canvas, '−', const Offset(9, -18), colors.textMuted);
        break;

      case 'ac_source':
        _drawLeads(canvas, stroke, -34, -16, 16, 34);
        canvas.drawCircle(Offset.zero, 16, stroke);
        final wave = Path()
          ..moveTo(-9, 0)
          ..quadraticBezierTo(-4.5, -10, 0, 0)
          ..quadraticBezierTo(4.5, 10, 9, 0);
        canvas.drawPath(wave, accent);
        break;

      case 'current_source':
        _drawLeads(canvas, stroke, -34, -16, 16, 34);
        canvas.drawCircle(Offset.zero, 16, stroke);
        canvas.drawLine(const Offset(-9, 0), const Offset(9, 0), accent);
        _drawArrowHead(canvas, const Offset(9, 0), 0, accent);
        break;

      case 'ground':
        canvas.drawLine(const Offset(0, -18), const Offset(0, 0), stroke);
        canvas.drawLine(const Offset(-14, 0), const Offset(14, 0), stroke);
        canvas.drawLine(const Offset(-9, 6), const Offset(9, 6), stroke);
        canvas.drawLine(const Offset(-4, 12), const Offset(4, 12), stroke);
        break;

      case 'vcc':
        canvas.drawLine(const Offset(0, 16), const Offset(0, -4), stroke);
        final tri = Path()
          ..moveTo(-10, -4)
          ..lineTo(10, -4)
          ..lineTo(0, -16)
          ..close();
        canvas.drawPath(tri, accent);
        break;

      case 'fuse':
        _drawLeads(canvas, stroke, -34, -16, 16, 34);
        canvas.drawRect(
          Rect.fromCenter(center: Offset.zero, width: 32, height: 14),
          stroke,
        );
        canvas.drawLine(const Offset(-16, 0), const Offset(16, 0), accent);
        break;

      case 'switch_spst':
        _drawLeads(canvas, stroke, -34, -14, 14, 34);
        canvas.drawCircle(const Offset(-14, 0), 3, fill);
        canvas.drawCircle(const Offset(14, 0), 3, fill);
        canvas.drawLine(const Offset(-12, -2), const Offset(12, -13), accent);
        break;

      case 'switch_spdt':
        canvas.drawLine(const Offset(-34, 0), const Offset(-14, 0), stroke);
        canvas.drawLine(const Offset(14, -10), const Offset(34, -10), stroke);
        canvas.drawLine(const Offset(14, 10), const Offset(34, 10), stroke);
        canvas.drawCircle(const Offset(-14, 0), 3, fill);
        canvas.drawCircle(const Offset(14, -10), 3, fill);
        canvas.drawCircle(const Offset(14, 10), 3, fill);
        canvas.drawLine(const Offset(-11, -1), const Offset(12, -10), accent);
        break;

      case 'push_button':
        _drawLeads(canvas, stroke, -34, -14, 14, 34);
        canvas.drawCircle(const Offset(-14, 0), 3, fill);
        canvas.drawCircle(const Offset(14, 0), 3, fill);
        canvas.drawLine(const Offset(-14, -9), const Offset(14, -9), accent);
        canvas.drawLine(const Offset(0, -9), const Offset(0, -18), accent);
        break;

      case 'relay':
        canvas.drawRect(const Rect.fromLTWH(-22, -14, 16, 28), stroke);
        canvas.drawLine(const Offset(-22, -8), const Offset(-6, 8), stroke);
        canvas.drawLine(const Offset(6, -12), const Offset(20, -12), stroke);
        canvas.drawLine(const Offset(6, 12), const Offset(20, 12), stroke);
        canvas.drawLine(const Offset(8, 10), const Offset(16, -8), accent);
        break;

      case 'diode':
      case 'led':
      case 'zener_diode':
      case 'photodiode':
      case 'schottky_diode':
        _drawLeads(canvas, stroke, -34, -10, 10, 34);
        final tri = Path()
          ..moveTo(-10, -12)
          ..lineTo(-10, 12)
          ..lineTo(10, 0)
          ..close();
        canvas.drawPath(tri, stroke);
        if (id == 'zener_diode') {
          final z = Path()
            ..moveTo(5, -14)
            ..lineTo(10, -11)
            ..lineTo(10, 11)
            ..lineTo(15, 14);
          canvas.drawPath(z, accent);
        } else if (id == 'schottky_diode') {
          final s = Path()
            ..moveTo(6, -10)
            ..lineTo(6, -13)
            ..lineTo(10, -13)
            ..lineTo(10, 13)
            ..lineTo(14, 13)
            ..lineTo(14, 10);
          canvas.drawPath(s, accent);
        } else {
          canvas.drawLine(const Offset(10, -12), const Offset(10, 12), stroke);
        }
        if (id == 'led') {
          _drawLightArrows(canvas, accent, incoming: false);
        } else if (id == 'photodiode') {
          _drawLightArrows(canvas, accent, incoming: true);
        }
        break;

      case 'bjt_npn':
      case 'bjt_pnp':
        canvas.drawCircle(Offset.zero, 19, stroke..strokeWidth = 1.6);
        stroke.strokeWidth = 2.2;
        canvas.drawLine(const Offset(-32, 0), const Offset(-8, 0), stroke); // Base
        canvas.drawLine(const Offset(-8, -12), const Offset(-8, 12), stroke..strokeWidth = 3.0);
        stroke.strokeWidth = 2.2;
        canvas.drawLine(const Offset(-8, -6), const Offset(10, -18), stroke); // Collector
        canvas.drawLine(const Offset(10, -18), const Offset(10, -24), stroke);
        canvas.drawLine(const Offset(-8, 6), const Offset(10, 18), stroke); // Emitter
        canvas.drawLine(const Offset(10, 18), const Offset(10, 24), stroke);
        if (id == 'bjt_npn') {
          _drawArrowHead(canvas, const Offset(6, 15), 0.6, accent);
        } else {
          _drawArrowHead(canvas, const Offset(-3, 9), 0.6 + math.pi, accent);
        }
        break;

      case 'mosfet_n':
      case 'mosfet_p':
        canvas.drawLine(const Offset(-30, 8), const Offset(-10, 8), stroke); // Gate
        canvas.drawLine(const Offset(-10, -12), const Offset(-10, 12), stroke);
        // Channel segments
        canvas.drawLine(const Offset(-4, -13), const Offset(-4, -5), stroke);
        canvas.drawLine(const Offset(-4, -3), const Offset(-4, 3), stroke);
        canvas.drawLine(const Offset(-4, 5), const Offset(-4, 13), stroke);
        canvas.drawLine(const Offset(-4, -9), const Offset(14, -9), stroke); // Drain
        canvas.drawLine(const Offset(14, -9), const Offset(14, -22), stroke);
        canvas.drawLine(const Offset(-4, 9), const Offset(14, 9), stroke); // Source
        canvas.drawLine(const Offset(14, 9), const Offset(14, 22), stroke);
        canvas.drawLine(const Offset(-4, 0), const Offset(14, 0), accent);
        _drawArrowHead(
          canvas,
          id == 'mosfet_n' ? const Offset(-2, 0) : const Offset(10, 0),
          id == 'mosfet_n' ? math.pi : 0,
          accent,
        );
        break;

      case 'op_amp':
      case 'comparator':
        final op = Path()
          ..moveTo(-18, -20)
          ..lineTo(-18, 20)
          ..lineTo(20, 0)
          ..close();
        canvas.drawPath(op, stroke);
        canvas.drawLine(const Offset(-32, -9), const Offset(-18, -9), stroke);
        canvas.drawLine(const Offset(-32, 9), const Offset(-18, 9), stroke);
        canvas.drawLine(const Offset(20, 0), const Offset(34, 0), stroke);
        _drawMiniText(canvas, '+', const Offset(-14, -15), colors.secondaryBlue);
        _drawMiniText(canvas, '−', const Offset(-14, 2), colors.textMuted);
        break;

      case 'voltage_regulator':
        canvas.drawRect(const Rect.fromLTWH(-18, -14, 36, 28), stroke);
        canvas.drawLine(const Offset(-32, 0), const Offset(-18, 0), stroke);
        canvas.drawLine(const Offset(18, 0), const Offset(32, 0), stroke);
        canvas.drawLine(const Offset(0, 14), const Offset(0, 24), stroke);
        _drawMiniText(canvas, 'REG', const Offset(-12, -6), colors.secondaryBlue);
        break;

      case 'gate_and':
      case 'gate_nand':
        _drawGateInputs(canvas, stroke);
        final andP = Path()
          ..moveTo(-16, -16)
          ..lineTo(0, -16)
          ..arcToPoint(const Offset(0, 16), radius: const Radius.circular(16))
          ..lineTo(-16, 16)
          ..close();
        canvas.drawPath(andP, stroke);
        _drawGateOutput(canvas, stroke, accent, 16, inverted: id == 'gate_nand');
        break;

      case 'gate_or':
      case 'gate_nor':
      case 'gate_xor':
      case 'gate_xnor':
        _drawGateInputs(canvas, stroke);
        final orP = Path()
          ..moveTo(-16, -16)
          ..quadraticBezierTo(-8, 0, -16, 16)
          ..quadraticBezierTo(4, 16, 16, 0)
          ..quadraticBezierTo(4, -16, -16, -16)
          ..close();
        canvas.drawPath(orP, stroke);
        if (id == 'gate_xor' || id == 'gate_xnor') {
          final extra = Path()
            ..moveTo(-21, -15)
            ..quadraticBezierTo(-13, 0, -21, 15);
          canvas.drawPath(extra, accent);
        }
        _drawGateOutput(
          canvas,
          stroke,
          accent,
          16,
          inverted: id == 'gate_nor' || id == 'gate_xnor',
        );
        break;

      case 'gate_not':
        canvas.drawLine(const Offset(-32, 0), const Offset(-16, 0), stroke);
        final notP = Path()
          ..moveTo(-16, -14)
          ..lineTo(-16, 14)
          ..lineTo(12, 0)
          ..close();
        canvas.drawPath(notP, stroke);
        _drawGateOutput(canvas, stroke, accent, 12, inverted: true);
        break;

      case 'ammeter':
      case 'voltmeter':
      case 'ohmmeter':
      case 'motor':
        _drawLeads(canvas, stroke, -34, -16, 16, 34);
        canvas.drawCircle(Offset.zero, 16, stroke);
        final letter = switch (id) {
          'ammeter' => 'A',
          'voltmeter' => 'V',
          'ohmmeter' => 'Ω',
          _ => 'M',
        };
        _drawMiniText(
          canvas,
          letter,
          const Offset(-5, -8),
          colors.secondaryBlue,
          fontSize: 14,
        );
        break;

      case 'lamp':
        _drawLeads(canvas, stroke, -34, -16, 16, 34);
        canvas.drawCircle(Offset.zero, 16, stroke);
        canvas.drawLine(const Offset(-11, -11), const Offset(11, 11), accent);
        canvas.drawLine(const Offset(11, -11), const Offset(-11, 11), accent);
        break;

      case 'buzzer':
        canvas.drawLine(const Offset(-30, -8), const Offset(-14, -8), stroke);
        canvas.drawLine(const Offset(-30, 8), const Offset(-14, 8), stroke);
        final spk = Path()
          ..moveTo(-14, -8)
          ..lineTo(-4, -8)
          ..lineTo(12, -18)
          ..lineTo(12, 18)
          ..lineTo(-4, 8)
          ..lineTo(-14, 8)
          ..close();
        canvas.drawPath(spk, stroke);
        break;

      default:
        // Fallback generic IC block
        canvas.drawRect(const Rect.fromLTWH(-18, -14, 36, 28), stroke);
        _drawMiniText(canvas, id.toUpperCase(), const Offset(-14, -6), colors.textMuted);
    }
  }

  static void _drawLeads(
      Canvas canvas, Paint p, double x1, double x2, double x3, double x4) {
    canvas.drawLine(Offset(x1, 0), Offset(x2, 0), p);
    canvas.drawLine(Offset(x3, 0), Offset(x4, 0), p);
  }

  static void _drawGateInputs(Canvas canvas, Paint p) {
    canvas.drawLine(const Offset(-32, -8), const Offset(-14, -8), p);
    canvas.drawLine(const Offset(-32, 8), const Offset(-14, 8), p);
  }

  static void _drawGateOutput(
    Canvas canvas,
    Paint stroke,
    Paint accent,
    double outX, {
    required bool inverted,
  }) {
    if (inverted) {
      canvas.drawCircle(Offset(outX + 4, 0), 4, accent);
      canvas.drawLine(Offset(outX + 8, 0), const Offset(34, 0), stroke);
    } else {
      canvas.drawLine(Offset(outX, 0), const Offset(34, 0), stroke);
    }
  }

  static void _drawArrowHead(Canvas canvas, Offset tip, double angle, Paint p) {
    const len = 7.0;
    const spread = 0.5;
    canvas.drawLine(
      tip,
      Offset(tip.dx - len * math.cos(angle - spread),
          tip.dy - len * math.sin(angle - spread)),
      p,
    );
    canvas.drawLine(
      tip,
      Offset(tip.dx - len * math.cos(angle + spread),
          tip.dy - len * math.sin(angle + spread)),
      p,
    );
  }

  static void _drawLightArrows(Canvas canvas, Paint p, {required bool incoming}) {
    if (incoming) {
      canvas.drawLine(const Offset(-16, -24), const Offset(-6, -14), p);
      _drawArrowHead(canvas, const Offset(-6, -14), math.pi / 4, p);
      canvas.drawLine(const Offset(-6, -26), const Offset(4, -16), p);
      _drawArrowHead(canvas, const Offset(4, -16), math.pi / 4, p);
    } else {
      canvas.drawLine(const Offset(4, -14), const Offset(14, -24), p);
      _drawArrowHead(canvas, const Offset(14, -24), -math.pi / 4, p);
      canvas.drawLine(const Offset(12, -10), const Offset(22, -20), p);
      _drawArrowHead(canvas, const Offset(22, -20), -math.pi / 4, p);
    }
  }

  static void _drawMiniText(
    Canvas canvas,
    String text,
    Offset pos,
    Color color, {
    double fontSize = 11,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, pos);
  }
}

/// Dynamic JSON-Driven Circuit Schematic Engine for BTX AI.
/// Accepts `{components: [{type, x, y, rotation?, label?, value?}], wires: [[[x1,y1],[x2,y2]]]} `
/// using normalized coordinates `(0.0..1.0)` so circuits scale crisply to any phone or tablet.
class ElectricalSchematicEngine {
  ElectricalSchematicEngine._();

  static void paintSchematic(
    Canvas canvas,
    Size size,
    Map<String, dynamic> data,
    LearnColors colors,
  ) {
    final wirePaint = Paint()
      ..color = colors.textSecondary
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final wires = (data['wires'] as List?) ?? const [];
    for (final rawWire in wires) {
      if (rawWire is! List || rawWire.length < 2) continue;
      final path = Path();
      for (int i = 0; i < rawWire.length; i++) {
        final pt = rawWire[i];
        if (pt is! List || pt.length < 2) continue;
        final x = (pt[0] as num).toDouble() * size.width;
        final y = (pt[1] as num).toDouble() * size.height;
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(path, wirePaint);
    }

    final components = (data['components'] as List?) ?? const [];
    for (final rawComp in components) {
      if (rawComp is! Map) continue;
      final type = rawComp['type']?.toString() ?? 'resistor';
      final nx = (rawComp['x'] as num?)?.toDouble() ?? 0.5;
      final ny = (rawComp['y'] as num?)?.toDouble() ?? 0.5;
      final rotDeg = (rawComp['rotation'] as num?)?.toDouble() ?? 0.0;
      final label = rawComp['label']?.toString() ?? '';
      final value = rawComp['value']?.toString() ?? '';

      final cx = nx * size.width;
      final cy = ny * size.height;

      // Clear wire behind component body
      canvas.save();
      canvas.translate(cx, cy);
      canvas.rotate(rotDeg * math.pi / 180.0);
      canvas.drawRect(
        Rect.fromCenter(center: Offset.zero, width: 42, height: 22),
        Paint()..color = colors.surfaceSecondary,
      );
      ElectricalSymbolPainter.drawComponent(canvas, type, colors);
      canvas.restore();

      final caption = [label, value].where((s) => s.trim().isNotEmpty).join(' ');
      if (caption.isNotEmpty) {
        final tp = TextPainter(
          text: TextSpan(
            text: caption,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(cx - tp.width / 2, cy + 20));
      }
    }
  }

  /// Built-in classic electronic circuit presets (`ee_circuit:<preset>`).
  static Map<String, dynamic> presetSchematic(String preset) {
    switch (preset.trim().toLowerCase()) {
      case 'rc_filter':
        return {
          'wires': [
            [[0.12, 0.35], [0.85, 0.35]],
            [[0.62, 0.35], [0.62, 0.78]],
            [[0.12, 0.78], [0.85, 0.78]],
          ],
          'components': [
            {'type': 'ac_source', 'x': 0.12, 'y': 0.56, 'rotation': 90, 'label': 'Vin'},
            {'type': 'resistor', 'x': 0.38, 'y': 0.35, 'label': 'R', 'value': '1 kΩ'},
            {'type': 'capacitor', 'x': 0.62, 'y': 0.56, 'rotation': 90, 'label': 'C', 'value': '10 µF'},
            {'type': 'ground', 'x': 0.62, 'y': 0.85},
          ],
        };
      case 'led_resistor':
        return {
          'wires': [
            [[0.16, 0.28], [0.84, 0.28], [0.84, 0.74], [0.16, 0.74], [0.16, 0.28]],
          ],
          'components': [
            {'type': 'dc_source', 'x': 0.16, 'y': 0.51, 'rotation': 90, 'label': '9 V'},
            {'type': 'resistor', 'x': 0.50, 'y': 0.28, 'label': 'R', 'value': '330 Ω'},
            {'type': 'led', 'x': 0.84, 'y': 0.51, 'rotation': 90, 'label': 'LED'},
            {'type': 'switch_spst', 'x': 0.50, 'y': 0.74, 'label': 'S1'},
          ],
        };
      case 'voltage_divider':
      default:
        return {
          'wires': [
            [[0.20, 0.22], [0.64, 0.22], [0.64, 0.80], [0.20, 0.80], [0.20, 0.22]],
            [[0.64, 0.51], [0.86, 0.51]],
          ],
          'components': [
            {'type': 'dc_source', 'x': 0.20, 'y': 0.51, 'rotation': 90, 'label': 'Vin', 'value': '12 V'},
            {'type': 'resistor', 'x': 0.64, 'y': 0.36, 'rotation': 90, 'label': 'R1', 'value': '2 kΩ'},
            {'type': 'resistor', 'x': 0.64, 'y': 0.66, 'rotation': 90, 'label': 'R2', 'value': '4 kΩ'},
          ],
        };
    }
  }
}

