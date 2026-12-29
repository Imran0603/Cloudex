import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Tactile 3D Quiz Design System (rebuilt in pure native Flutter from
/// CloudeX Learn Google Stitch quiz engine designs).
class TactilePalette {
  TactilePalette._();

  // Refined CloudeX Tactile Palette (unified with CloudeX Learn & Web)
  static const Color duoGreen = Color(0xFF10B981);       // Refined Emerald (Correct / Success)
  static const Color duoGreenBorder = Color(0xFF059669);
  static const Color duoGreenLight = Color(0xFFECFDF5);
  static const Color duoGreenDark = Color(0xFF065F46);

  static const Color duoBlue = Color(0xFF6366F1);        // CloudeX Indigo (Primary Active / Selected)
  static const Color duoBlueBorder = Color(0xFF4F46E5);
  static const Color duoBlueLight = Color(0xFFEEF2FF);
  static const Color duoBlueDark = Color(0xFF3730A3);

  static const Color duoOrange = Color(0xFFF59E0B);      // Warm Amber (Streak)
  static const Color duoOrangeInner = Color(0xFFFBBF24);
  static const Color duoOrangeBorder = Color(0xFFD97706);

  static const Color duoRed = Color(0xFFF43F5E);         // Refined Rose (Hearts / Wrong)
  static const Color duoRedBorder = Color(0xFFE11D48);
  static const Color duoRedLight = Color(0xFFFFF1F2);
  static const Color duoRedDark = Color(0xFF9F1239);

  static const Color duoAmberBg = Color(0xFFFEF3C7);
  static const Color duoAmberText = Color(0xFF92400E);
  static const Color duoAmberIcon = Color(0xFFD97706);

  static Color cardBg(bool isDark) =>
      isDark ? const Color(0xFF161E2E) : const Color(0xFFFFFFFF);

  static Color cardBorder(bool isDark) =>
      isDark ? const Color(0xFF283449) : const Color(0xFFE2E8F0);

  static Color cardShadowLip(bool isDark) =>
      isDark ? const Color(0xFF0B101B) : const Color(0xFFCBD5E1);

  static Color trackBg(bool isDark) =>
      isDark ? const Color(0xFF1F2A3E) : const Color(0xFFE2E8F0);

  static Color pillBg(bool isDark) =>
      isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9);

  static Color pillFg(bool isDark) =>
      isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569);

  static Color selectedBg(bool isDark) =>
      isDark ? const Color(0xFF1E2246) : duoBlueLight;

  static Color selectedFg(bool isDark) =>
      isDark ? const Color(0xFFC7D2FE) : duoBlueDark;

  static Color correctBg(bool isDark) =>
      isDark ? const Color(0xFF0D2B22) : duoGreenLight;

  static Color correctFg(bool isDark) =>
      isDark ? const Color(0xFF6EE7B7) : duoGreenDark;

  static Color wrongBg(bool isDark) =>
      isDark ? const Color(0xFF33141E) : duoRedLight;

  static Color wrongFg(bool isDark) =>
      isDark ? const Color(0xFFFDA4AF) : duoRedDark;

  static Color disabledBg(bool isDark) =>
      isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0);

  static Color disabledBorder(bool isDark) =>
      isDark ? const Color(0xFF151E2E) : const Color(0xFFCBD5E1);

  static Color disabledFg(bool isDark) =>
      isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8);
}

/// Glossy green progress bar with top white sheen highlight strip.
class TactileGlossyProgressBar extends StatelessWidget {
  final double value;
  final bool isDark;
  final double height;
  final Color? fillColor;

  const TactileGlossyProgressBar({
    super.key,
    required this.value,
    required this.isDark,
    this.height = 9,
    this.fillColor,
  });

  @override
  Widget build(BuildContext context) {
    final clamped = value.clamp(0.06, 1.0);
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: TactilePalette.trackBg(isDark),
        borderRadius: BorderRadius.circular(999),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final fillWidth = (constraints.maxWidth * clamped).clamp(14.0, constraints.maxWidth);
          return Stack(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 320),
                curve: Curves.easeOutCubic,
                width: fillWidth,
                height: height,
                decoration: BoxDecoration(
                  gradient: fillColor != null
                      ? null
                      : const LinearGradient(
                          colors: [Color(0xFF6366F1), Color(0xFF38BDF8)],
                        ),
                  color: fillColor,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Tactile 3D push button with real press-down depth physics.
class Tactile3DButton extends StatefulWidget {
  final String label;
  final IconData? trailingIcon;
  final VoidCallback? onPressed;
  final Color backgroundColor;
  final Color borderColor;
  final Color textColor;
  final double height;
  final double radius;

  const Tactile3DButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.trailingIcon,
    this.backgroundColor = TactilePalette.duoBlue,
    this.borderColor = TactilePalette.duoBlueBorder,
    this.textColor = Colors.white,
    this.height = 48,
    this.radius = 14,
  });

  @override
  State<Tactile3DButton> createState() => _Tactile3DButtonState();
}

class _Tactile3DButtonState extends State<Tactile3DButton> {
  bool _pressed = false;

  bool get _enabled => widget.onPressed != null;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = _enabled ? widget.backgroundColor : TactilePalette.disabledBg(isDark);
    final lip = _enabled ? widget.borderColor : TactilePalette.disabledBorder(isDark);
    final fg = _enabled ? widget.textColor : TactilePalette.disabledFg(isDark);
    final depth = (_pressed && _enabled) ? 0.5 : 2.5;
    final offsetY = (_pressed && _enabled) ? 2.0 : 0.0;

    return GestureDetector(
      onTapDown: _enabled
          ? (_) {
              setState(() => _pressed = true);
              HapticFeedback.lightImpact();
            }
          : null,
      onTapUp: _enabled
          ? (_) {
              setState(() => _pressed = false);
              widget.onPressed?.call();
            }
          : null,
      onTapCancel: _enabled ? () => setState(() => _pressed = false) : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 90),
        curve: Curves.easeOut,
        height: widget.height,
        transform: Matrix4.translationValues(0, offsetY, 0),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(widget.radius),
          border: Border.all(color: lip, width: 1.5),
          boxShadow: [
            BoxShadow(
              color: lip,
              offset: Offset(0, depth),
              blurRadius: 0,
            ),
          ],
        ),
        child: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.label.toUpperCase(),
                style: TextStyle(
                  color: fg,
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.7,
                ),
              ),
              if (widget.trailingIcon != null) ...[
                const SizedBox(width: 8),
                Icon(widget.trailingIcon, color: fg, size: 19),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Tactile 3D container card with 2px border and 4px bottom depth shadow.
class Tactile3DCard extends StatelessWidget {
  final Widget child;
  final bool isDark;
  final Color? backgroundColor;
  final Color? borderColor;
  final Color? shadowColor;
  final EdgeInsetsGeometry padding;
  final double radius;
  final double depth;

  const Tactile3DCard({
    super.key,
    required this.child,
    required this.isDark,
    this.backgroundColor,
    this.borderColor,
    this.shadowColor,
    this.padding = const EdgeInsets.all(14),
    this.radius = 16,
    this.depth = 3.5,
  });

  @override
  Widget build(BuildContext context) {
    final bg = backgroundColor ?? TactilePalette.cardBg(isDark);
    final border = borderColor ?? TactilePalette.cardBorder(isDark);
    final lip = shadowColor ?? TactilePalette.cardShadowLip(isDark);
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: border, width: 1.8),
        boxShadow: [
          BoxShadow(
            color: lip,
            offset: Offset(0, depth),
            blurRadius: 0,
          ),
        ],
      ),
      child: child,
    );
  }
}

/// Tactile 3D square icon button (e.g. top bar Close X button).
class TactileIconButton3D extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final bool isDark;
  final double size;

  const TactileIconButton3D({
    super.key,
    required this.icon,
    required this.onTap,
    required this.isDark,
    this.size = 38,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: TactilePalette.cardBg(isDark),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: TactilePalette.cardBorder(isDark), width: 1.8),
          boxShadow: [
            BoxShadow(
              color: TactilePalette.cardShadowLip(isDark),
              offset: const Offset(0, 2.5),
              blurRadius: 0,
            ),
          ],
        ),
        child: Icon(
          icon,
          size: 18,
          color: TactilePalette.pillFg(isDark),
        ),
      ),
    );
  }
}

/// Topic category badge + Amber "+XP" badge row from Stitch header banner.
class TactileTopicXpBanner extends StatelessWidget {
  final String topicLabel;
  final int xpAmount;
  final bool isDark;
  final IconData? topicIcon;

  const TactileTopicXpBanner({
    super.key,
    required this.topicLabel,
    required this.xpAmount,
    required this.isDark,
    this.topicIcon,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Flexible(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
            decoration: BoxDecoration(
              color: TactilePalette.pillBg(isDark),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (topicIcon != null) ...[
                  Icon(topicIcon, size: 13, color: TactilePalette.duoGreen),
                  const SizedBox(width: 5),
                ],
                Flexible(
                  child: Text(
                    topicLabel.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.6,
                      color: TactilePalette.pillFg(isDark),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: isDark
                ? const Color(0xFF3A2D0C)
                : TactilePalette.duoAmberBg,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                CupertinoIcons.bolt_fill,
                size: 13,
                color: isDark
                    ? const Color(0xFFFBBF24)
                    : TactilePalette.duoAmberIcon,
              ),
              const SizedBox(width: 4),
              Text(
                '+$xpAmount XP',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w900,
                  color: isDark
                      ? const Color(0xFFFDE68A)
                      : TactilePalette.duoAmberText,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Pure native Flutter CustomPainter for the CloudeX "Cloudy" academic mascot.
class CloudyMascotAvatar extends StatelessWidget {
  final double size;

  const CloudyMascotAvatar({super.key, this.size = 54});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _CloudyMascotPainter()),
    );
  }
}

class _CloudyMascotPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 100.0;
    final sy = size.height / 100.0;
    canvas.save();
    canvas.scale(sx, sy);

    // Tassel string
    final tasselStroke = Paint()
      ..color = TactilePalette.duoOrangeBorder
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.8
      ..strokeCap = StrokeCap.round;
    final tasselPath = Path()
      ..moveTo(50, 14)
      ..lineTo(68, 28)
      ..lineTo(68, 40);
    canvas.drawPath(tasselPath, tasselStroke);
    canvas.drawCircle(
      const Offset(68, 42),
      3.2,
      Paint()..color = TactilePalette.duoOrange,
    );

    // Mortarboard cap shadow & top
    final capShadow = Path()
      ..moveTo(50, 12)
      ..lineTo(78, 22)
      ..lineTo(50, 32)
      ..lineTo(22, 22)
      ..close();
    canvas.drawPath(capShadow, Paint()..color = const Color(0xFF006590));

    final capTop = Path()
      ..moveTo(50, 9)
      ..lineTo(78, 19)
      ..lineTo(50, 29)
      ..lineTo(22, 19)
      ..close();
    canvas.drawPath(capTop, Paint()..color = const Color(0xFF2FB8FF));

    canvas.drawOval(
      Rect.fromCenter(center: const Offset(50, 19), width: 8, height: 4.5),
      Paint()..color = const Color(0xFFC8E6FF),
    );

    // Cloud outer sky outline
    final cloudOuter = Paint()..color = const Color(0xFF2FB8FF);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(16, 42, 70, 30),
        const Radius.circular(16),
      ),
      cloudOuter,
    );
    canvas.drawCircle(const Offset(34, 45), 16, cloudOuter);
    canvas.drawCircle(const Offset(53, 38), 18, cloudOuter);
    canvas.drawCircle(const Offset(71, 46), 14, cloudOuter);

    // Cloud inner white body
    final cloudBody = Paint()..color = Colors.white;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(19, 44, 64, 25),
        const Radius.circular(14),
      ),
      cloudBody,
    );
    canvas.drawCircle(const Offset(35, 46), 13.5, cloudBody);
    canvas.drawCircle(const Offset(53, 40), 15.5, cloudBody);
    canvas.drawCircle(const Offset(70, 47), 12, cloudBody);

    // Rosy cheeks
    final cheek = Paint()..color = const Color(0xFFFFDAD6);
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(34, 57), width: 9, height: 5.5),
      cheek,
    );
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(68, 57), width: 9, height: 5.5),
      cheek,
    );

    // Expressive eyes
    final eye = Paint()..color = const Color(0xFF1B1C1C);
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(41, 50), width: 8.5, height: 12),
      eye,
    );
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(61, 50), width: 8.5, height: 12),
      eye,
    );
    final shine = Paint()..color = Colors.white;
    canvas.drawCircle(const Offset(39.2, 47.2), 2.1, shine);
    canvas.drawCircle(const Offset(59.2, 47.2), 2.1, shine);

    // Friendly smile
    final smilePaint = Paint()
      ..color = const Color(0xFF1B1C1C)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;
    final smile = Path()
      ..moveTo(46, 56)
      ..quadraticBezierTo(51, 62, 56, 56);
    canvas.drawPath(smile, smilePaint);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
