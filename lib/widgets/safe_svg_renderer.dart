import 'dart:io';
import 'package:flutter/material.dart';

/// Safe, zero-dependency static SVG validator and renderer.
/// Strictly rejects active/scriptable SVG content (<script>, on*= handlers,
/// javascript: URIs, <foreignObject>, <iframe>, <object>, <embed>).
class SafeSvgRenderer extends StatelessWidget {
  final String? svgContent;
  final File? file;
  final BoxFit fit;
  final Color fallbackColor;

  const SafeSvgRenderer.string(
    String this.svgContent, {
    super.key,
    this.fit = BoxFit.contain,
    this.fallbackColor = const Color(0xFF94A3B8),
  }) : file = null;

  const SafeSvgRenderer.file(
    File this.file, {
    super.key,
    this.fit = BoxFit.contain,
    this.fallbackColor = const Color(0xFF94A3B8),
  }) : svgContent = null;

  static final RegExp _unsafeSvgPattern = RegExp(
    r'<\s*script\b|<\s*foreignObject\b|<\s*iframe\b|<\s*object\b|<\s*embed\b|\bon[a-z]+\s*=|javascript\s*:',
    caseSensitive: false,
  );

  /// Returns true only if [raw] looks like an SVG document and contains zero active content.
  static bool isSafeSvg(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return false;
    final lower = trimmed.toLowerCase();
    if (!lower.contains('<svg')) return false;
    if (_unsafeSvgPattern.hasMatch(trimmed)) return false;
    return true;
  }

  @override
  Widget build(BuildContext context) {
    if (svgContent != null) {
      return _buildFromString(svgContent!);
    }
    return FutureBuilder<String>(
      future: file!.readAsString(),
      builder: (context, snap) {
        if (!snap.hasData) {
          return Center(
            child: Icon(Icons.image_outlined, color: fallbackColor, size: 26),
          );
        }
        return _buildFromString(snap.data!);
      },
    );
  }

  Widget _buildFromString(String raw) {
    if (!isSafeSvg(raw)) {
      return Center(
        child: Icon(Icons.broken_image_outlined, color: fallbackColor, size: 28),
      );
    }
    final parsed = _ParsedSvg.parse(raw);
    return FittedBox(
      fit: fit,
      child: SizedBox(
        width: parsed.width,
        height: parsed.height,
        child: CustomPaint(
          painter: _SafeSvgPainter(parsed),
        ),
      ),
    );
  }
}

class _ParsedSvg {
  final double minX;
  final double minY;
  final double width;
  final double height;
  final List<_SvgElement> elements;

  const _ParsedSvg({
    required this.minX,
    required this.minY,
    required this.width,
    required this.height,
    required this.elements,
  });

  static _ParsedSvg parse(String raw) {
    double minX = 0, minY = 0, width = 300, height = 200;

    final svgTagMatch =
        RegExp(r'<svg\b([^>]*)>', caseSensitive: false).firstMatch(raw);
    if (svgTagMatch != null) {
      final attrs = _parseAttrs(svgTagMatch.group(1) ?? '');
      if (attrs['viewbox'] != null) {
        final parts = attrs['viewbox']!
            .trim()
            .split(RegExp(r'[\s,]+'))
            .map(double.tryParse)
            .whereType<double>()
            .toList();
        if (parts.length == 4 && parts[2] > 0 && parts[3] > 0) {
          minX = parts[0];
          minY = parts[1];
          width = parts[2];
          height = parts[3];
        }
      } else {
        final w = _parseNum(attrs['width']);
        final h = _parseNum(attrs['height']);
        if (w != null && w > 0) width = w;
        if (h != null && h > 0) height = h;
      }
    }

    final elements = <_SvgElement>[];
    final tagRegex = RegExp(
      r'<(rect|circle|ellipse|line|polyline|polygon|path)\b([^>]*)/?>|<(text)\b([^>]*)>(.*?)</text>',
      caseSensitive: false,
      dotAll: true,
    );

    for (final m in tagRegex.allMatches(raw)) {
      final tag = (m.group(1) ?? m.group(3) ?? '').toLowerCase();
      final attrStr = m.group(2) ?? m.group(4) ?? '';
      final attrs = _parseAttrs(attrStr);
      final textBody = m.group(5)?.replaceAll(RegExp(r'<[^>]+>'), '').trim();
      elements.add(_SvgElement(tag: tag, attrs: attrs, text: textBody));
    }

    return _ParsedSvg(
      minX: minX,
      minY: minY,
      width: width,
      height: height,
      elements: elements,
    );
  }

  static Map<String, String> _parseAttrs(String raw) {
    final out = <String, String>{};
    final attrReg = RegExp(r'''([a-zA-Z0-9_:-]+)\s*=\s*(?:"([^"]*)"|'([^']*)')''');
    for (final m in attrReg.allMatches(raw)) {
      final k = (m.group(1) ?? '').toLowerCase();
      final v = m.group(2) ?? m.group(3) ?? '';
      out[k] = v;
    }
    return out;
  }

  static double? _parseNum(String? raw) {
    if (raw == null) return null;
    final cleaned = raw.replaceAll(RegExp(r'[^0-9.+-]'), '');
    return double.tryParse(cleaned);
  }
}

class _SvgElement {
  final String tag;
  final Map<String, String> attrs;
  final String? text;

  const _SvgElement({required this.tag, required this.attrs, this.text});
}

class _SafeSvgPainter extends CustomPainter {
  final _ParsedSvg svg;
  const _SafeSvgPainter(this.svg);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    if (svg.minX != 0 || svg.minY != 0) {
      canvas.translate(-svg.minX, -svg.minY);
    }

    for (final el in svg.elements) {
      final opacity =
          (double.tryParse(el.attrs['opacity'] ?? '1') ?? 1.0).clamp(0.0, 1.0);
      final fillColor = _parseColor(el.attrs['fill'], defaultColor: Colors.black);
      final strokeColor = _parseColor(el.attrs['stroke'], defaultColor: null);
      final strokeWidth =
          double.tryParse(el.attrs['stroke-width'] ?? '1') ?? 1.0;

      Paint? fillPaint;
      if (fillColor != null) {
        fillPaint = Paint()
          ..style = PaintingStyle.fill
          ..color = fillColor.withValues(alpha: fillColor.a * opacity);
      }

      Paint? strokePaint;
      if (strokeColor != null && strokeWidth > 0) {
        strokePaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = strokeColor.withValues(alpha: strokeColor.a * opacity);
      }

      switch (el.tag) {
        case 'rect':
          final x = double.tryParse(el.attrs['x'] ?? '0') ?? 0;
          final y = double.tryParse(el.attrs['y'] ?? '0') ?? 0;
          final w = double.tryParse(el.attrs['width'] ?? '0') ?? 0;
          final h = double.tryParse(el.attrs['height'] ?? '0') ?? 0;
          final rx = double.tryParse(el.attrs['rx'] ?? '0') ?? 0;
          final ry = double.tryParse(el.attrs['ry'] ?? '$rx') ?? rx;
          final rrect = RRect.fromRectAndRadius(
            Rect.fromLTWH(x, y, w, h),
            Radius.elliptical(rx, ry),
          );
          if (fillPaint != null) canvas.drawRRect(rrect, fillPaint);
          if (strokePaint != null) canvas.drawRRect(rrect, strokePaint);
          break;

        case 'circle':
          final cx = double.tryParse(el.attrs['cx'] ?? '0') ?? 0;
          final cy = double.tryParse(el.attrs['cy'] ?? '0') ?? 0;
          final r = double.tryParse(el.attrs['r'] ?? '0') ?? 0;
          if (fillPaint != null) canvas.drawCircle(Offset(cx, cy), r, fillPaint);
          if (strokePaint != null) {
            canvas.drawCircle(Offset(cx, cy), r, strokePaint);
          }
          break;

        case 'ellipse':
          final cx = double.tryParse(el.attrs['cx'] ?? '0') ?? 0;
          final cy = double.tryParse(el.attrs['cy'] ?? '0') ?? 0;
          final rx = double.tryParse(el.attrs['rx'] ?? '0') ?? 0;
          final ry = double.tryParse(el.attrs['ry'] ?? '0') ?? 0;
          final rect = Rect.fromCenter(
              center: Offset(cx, cy), width: rx * 2, height: ry * 2);
          if (fillPaint != null) canvas.drawOval(rect, fillPaint);
          if (strokePaint != null) canvas.drawOval(rect, strokePaint);
          break;

        case 'line':
          final x1 = double.tryParse(el.attrs['x1'] ?? '0') ?? 0;
          final y1 = double.tryParse(el.attrs['y1'] ?? '0') ?? 0;
          final x2 = double.tryParse(el.attrs['x2'] ?? '0') ?? 0;
          final y2 = double.tryParse(el.attrs['y2'] ?? '0') ?? 0;
          if (strokePaint != null) {
            canvas.drawLine(Offset(x1, y1), Offset(x2, y2), strokePaint);
          }
          break;

        case 'polyline':
        case 'polygon':
          final pts = _parsePoints(el.attrs['points'] ?? '');
          if (pts.length >= 2) {
            final path = Path()..moveTo(pts.first.dx, pts.first.dy);
            for (int i = 1; i < pts.length; i++) {
              path.lineTo(pts[i].dx, pts[i].dy);
            }
            if (el.tag == 'polygon') path.close();
            if (fillPaint != null && el.tag == 'polygon') {
              canvas.drawPath(path, fillPaint);
            }
            if (strokePaint != null) canvas.drawPath(path, strokePaint);
          }
          break;

        case 'path':
          final d = el.attrs['d'] ?? '';
          if (d.isNotEmpty) {
            final path = _parseSvgPath(d);
            if (fillPaint != null) canvas.drawPath(path, fillPaint);
            if (strokePaint != null) canvas.drawPath(path, strokePaint);
          }
          break;

        case 'text':
          final txt = el.text ?? '';
          if (txt.isNotEmpty) {
            final x = double.tryParse(el.attrs['x'] ?? '0') ?? 0;
            final y = double.tryParse(el.attrs['y'] ?? '0') ?? 0;
            final fs = double.tryParse(el.attrs['font-size'] ?? '14') ?? 14;
            final anchor = (el.attrs['text-anchor'] ?? 'start').toLowerCase();
            final tp = TextPainter(
              text: TextSpan(
                text: txt,
                style: TextStyle(
                  color: (fillColor ?? Colors.black).withValues(alpha: opacity),
                  fontSize: fs,
                  fontWeight: FontWeight.w600,
                ),
              ),
              textDirection: TextDirection.ltr,
            )..layout();
            final dx = anchor == 'middle'
                ? x - tp.width / 2
                : anchor == 'end'
                    ? x - tp.width
                    : x;
            tp.paint(canvas, Offset(dx, y - fs * 0.85));
          }
          break;
      }
    }
    canvas.restore();
  }

  static List<Offset> _parsePoints(String raw) {
    final nums = RegExp(r'-?\d*\.?\d+')
        .allMatches(raw)
        .map((m) => double.tryParse(m.group(0) ?? ''))
        .whereType<double>()
        .toList();
    final out = <Offset>[];
    for (int i = 0; i + 1 < nums.length; i += 2) {
      out.add(Offset(nums[i], nums[i + 1]));
    }
    return out;
  }

  static Path _parseSvgPath(String d) {
    final path = Path();
    final tokens = RegExp(r'[a-zA-Z]|-?\d*\.?\d+(?:[eE][+-]?\d+)?')
        .allMatches(d)
        .map((m) => m.group(0)!)
        .toList();
    int i = 0;
    String cmd = '';
    double cx = 0, cy = 0;

    double nextNum() =>
        i < tokens.length ? (double.tryParse(tokens[i++]) ?? 0) : 0;

    while (i < tokens.length) {
      if (RegExp(r'^[a-zA-Z]$').hasMatch(tokens[i])) {
        cmd = tokens[i++];
      }
      if (cmd == 'Z' || cmd == 'z') {
        path.close();
        continue;
      }
      if (i >= tokens.length) break;
      switch (cmd) {
        case 'M':
          cx = nextNum();
          cy = nextNum();
          path.moveTo(cx, cy);
          cmd = 'L';
          break;
        case 'm':
          cx += nextNum();
          cy += nextNum();
          path.moveTo(cx, cy);
          cmd = 'l';
          break;
        case 'L':
          cx = nextNum();
          cy = nextNum();
          path.lineTo(cx, cy);
          break;
        case 'l':
          cx += nextNum();
          cy += nextNum();
          path.lineTo(cx, cy);
          break;
        case 'H':
          cx = nextNum();
          path.lineTo(cx, cy);
          break;
        case 'h':
          cx += nextNum();
          path.lineTo(cx, cy);
          break;
        case 'V':
          cy = nextNum();
          path.lineTo(cx, cy);
          break;
        case 'v':
          cy += nextNum();
          path.lineTo(cx, cy);
          break;
        case 'C':
          final x1 = nextNum(), y1 = nextNum();
          final x2 = nextNum(), y2 = nextNum();
          cx = nextNum();
          cy = nextNum();
          path.cubicTo(x1, y1, x2, y2, cx, cy);
          break;
        case 'c':
          final x1 = cx + nextNum(), y1 = cy + nextNum();
          final x2 = cx + nextNum(), y2 = cy + nextNum();
          cx += nextNum();
          cy += nextNum();
          path.cubicTo(x1, y1, x2, y2, cx, cy);
          break;
        case 'Q':
          final x1 = nextNum(), y1 = nextNum();
          cx = nextNum();
          cy = nextNum();
          path.quadraticBezierTo(x1, y1, cx, cy);
          break;
        case 'q':
          final x1 = cx + nextNum(), y1 = cy + nextNum();
          cx += nextNum();
          cy += nextNum();
          path.quadraticBezierTo(x1, y1, cx, cy);
          break;
        default:
          i++;
      }
    }
    return path;
  }

  static Color? _parseColor(String? raw, {Color? defaultColor}) {
    if (raw == null || raw.trim().isEmpty) return defaultColor;
    final c = raw.trim().toLowerCase();
    if (c == 'none' || c == 'transparent') return null;
    if (c.startsWith('#')) {
      var hex = c.substring(1);
      if (hex.length == 3) {
        hex = hex.split('').map((ch) => '$ch$ch').join();
      }
      if (hex.length == 6) hex = 'ff$hex';
      final val = int.tryParse(hex, radix: 16);
      if (val != null) return Color(val);
    }
    switch (c) {
      case 'black':
        return Colors.black;
      case 'white':
        return Colors.white;
      case 'red':
        return Colors.red;
      case 'green':
        return Colors.green;
      case 'blue':
        return Colors.blue;
      case 'yellow':
        return Colors.yellow;
      case 'orange':
        return Colors.orange;
      case 'purple':
        return Colors.purple;
      case 'gray':
      case 'grey':
        return Colors.grey;
      default:
        return defaultColor;
    }
  }

  @override
  bool shouldRepaint(covariant _SafeSvgPainter oldDelegate) => false;
}

