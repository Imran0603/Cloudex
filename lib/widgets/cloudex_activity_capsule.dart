import 'dart:math' as math;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

enum ActivityCapsuleMode {
  upload,
  download,
  completed,
  updateAvailable,
  attention,
}

/// Real-time light state emitted by the Dynamic Island Activity Capsule so
/// nearby Home widgets (Cloud Storage card, Connected pill, Username) receive
/// physically attenuated inverse-square ambient light reflections.
class ActivityCapsuleLightEmitter {
  ActivityCapsuleLightEmitter._();

  static final ValueNotifier<({Color color, double intensity})?> light =
      ValueNotifier<({Color color, double intensity})?>(null);

  /// Physical inverse-square light falloff: closer objects glow brighter,
  /// farther objects fade smoothly to zero.
  static double falloff(double distanceDp, {double halfDistDp = 16.0}) {
    final ratio = distanceDp / halfDistDp;
    return 1.0 / (1.0 + ratio * ratio);
  }
}

/// Jet-black Dynamic Island activity capsule aligned with the Cloud Storage card.
/// The progress beam is tucked cleanly UNDERNEATH the capsule (no leading dot,
/// no harsh visible stroke) so only a soft breathing neon underglow leaks out
/// around the rim and reflects onto nearby Home screen elements.
class CloudexActivityCapsule extends StatefulWidget {
  final ActivityCapsuleMode mode;
  final String title;
  final String? trailingLabel;
  final double progress; // 0.0..1.0 (1.0 = full 360° perimeter complete)
  final bool indeterminate;
  final VoidCallback? onTap;
  final VoidCallback? onDismiss;

  const CloudexActivityCapsule({
    super.key,
    required this.mode,
    required this.title,
    this.trailingLabel,
    this.progress = 0.0,
    this.indeterminate = false,
    this.onTap,
    this.onDismiss,
  });

  @override
  State<CloudexActivityCapsule> createState() => _CloudexActivityCapsuleState();
}

class _CloudexActivityCapsuleState extends State<CloudexActivityCapsule>
    with SingleTickerProviderStateMixin {
  late final AnimationController _cycleCtrl;

  static const List<Color> _neonHues = [
    Color(0xFF38BDF8), // Electric Cyan
    Color(0xFF8B5CF6), // Neon Violet
    Color(0xFFF43F5E), // Neon Rose
    Color(0xFF10B981), // Neon Emerald
  ];

  static int _activeCapsules = 0;

  @override
  void initState() {
    super.initState();
    _activeCapsules++;
    // Slow 12-second full cycle across 4 neon hues (3s per color: dim -> bright -> shift)
    _cycleCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    )
      ..addListener(_publishAmbientLight)
      ..repeat();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _publishAmbientLight();
    });
  }

  ({Color color, double breath}) _resolveBreathingNeon(double cycle) {
    if (widget.mode == ActivityCapsuleMode.completed) {
      final b = 0.65 + 0.35 * (0.5 + 0.5 * math.sin(cycle * math.pi * 4));
      return (color: const Color(0xFF22C55E), breath: b);
    }
    if (widget.mode == ActivityCapsuleMode.attention) {
      final b = 0.60 + 0.40 * (0.5 + 0.5 * math.sin(cycle * math.pi * 4));
      return (color: const Color(0xFFEF4444), breath: b);
    }

    final n = _neonHues.length;
    final scaled = cycle * n;
    final idx = scaled.floor() % n;
    final nextIdx = (idx + 1) % n;
    final localT = scaled - scaled.floor();

    final breath = 0.46 + 0.54 * math.sin(localT * math.pi);
    final blendT = localT > 0.70
        ? Curves.easeInOut.transform((localT - 0.70) / 0.30)
        : 0.0;
    final activeColor = Color.lerp(_neonHues[idx], _neonHues[nextIdx], blendT)!;
    return (color: activeColor, breath: breath);
  }

  void _publishAmbientLight() {
    final neon = _resolveBreathingNeon(_cycleCtrl.value);
    ActivityCapsuleLightEmitter.light.value =
        (color: neon.color, intensity: neon.breath);
  }

  @override
  void dispose() {
    _activeCapsules = math.max(0, _activeCapsules - 1);
    _cycleCtrl.removeListener(_publishAmbientLight);
    _cycleCtrl.dispose();
    if (_activeCapsules == 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_activeCapsules == 0) {
          ActivityCapsuleLightEmitter.light.value = null;
        }
      });
    }
    super.dispose();
  }

  IconData _resolveIcon() {
    switch (widget.mode) {
      case ActivityCapsuleMode.upload:
        return CupertinoIcons.arrow_up;
      case ActivityCapsuleMode.download:
        return CupertinoIcons.arrow_down;
      case ActivityCapsuleMode.completed:
        return CupertinoIcons.checkmark;
      case ActivityCapsuleMode.updateAvailable:
        return CupertinoIcons.arrow_down_to_line;
      case ActivityCapsuleMode.attention:
        return CupertinoIcons.exclamationmark;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isComplete = widget.mode == ActivityCapsuleMode.completed ||
        widget.progress >= 0.995;
    final isUpdate = widget.mode == ActivityCapsuleMode.updateAvailable;
    final displayProgress =
        isComplete || isUpdate ? 1.0 : widget.progress.clamp(0.0, 1.0);

    Widget pill = SizedBox(
      width: double.infinity,
      child: GestureDetector(
        onTap: widget.onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                widget.onTap!();
              },
        child: AnimatedBuilder(
          animation: _cycleCtrl,
          builder: (context, child) {
            final neon = _resolveBreathingNeon(_cycleCtrl.value);
            return CustomPaint(
              // Outer neon glow radiates from underneath the opaque capsule,
              // while the crisp hair-thin solid neon core hugs the perimeter rim.
              painter: _UnderglowNeonIslandPainter(
                progress: displayProgress,
                cycle: _cycleCtrl.value,
                indeterminate:
                    widget.indeterminate && !isComplete && !isUpdate,
                neonColor: neon.color,
                breath: neon.breath,
              ),
              foregroundPainter: _NeonHairlineBorderPainter(
                progress: displayProgress,
                cycle: _cycleCtrl.value,
                indeterminate:
                    widget.indeterminate && !isComplete && !isUpdate,
                neonColor: neon.color,
                breath: neon.breath,
              ),
              child: Container(
                height: 46,
                padding: const EdgeInsets.symmetric(horizontal: 18),
                decoration: BoxDecoration(
                  color: const Color(0xFF06070A),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.08),
                    width: 0.6,
                  ),
                ),
                child: child,
              ),
            );
          },
          child: Row(
            children: [
              Icon(
                _resolveIcon(),
                size: 15,
                color: widget.mode == ActivityCapsuleMode.completed
                    ? const Color(0xFF34D399)
                    : (widget.mode == ActivityCapsuleMode.attention
                        ? const Color(0xFFF87171)
                        : Colors.white.withValues(alpha: 0.92)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFFF5F7FA),
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.15,
                  ),
                ),
              ),
              if (widget.trailingLabel != null &&
                  widget.trailingLabel!.isNotEmpty) ...[
                const SizedBox(width: 10),
                Text(
                  widget.trailingLabel!,
                  style: TextStyle(
                    color: isUpdate
                        ? const Color(0xFF60A5FA)
                        : Colors.white.withValues(alpha: 0.72),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );

    if (widget.onDismiss != null) {
      pill = Dismissible(
        key: ValueKey('capsule_${widget.mode.name}_${widget.title}'),
        direction: DismissDirection.horizontal,
        onDismissed: (_) => widget.onDismiss!(),
        child: pill,
      );
    }

    return pill;
  }
}

/// Builds a continuous rounded-stadium perimeter path starting at the
/// top-left corner so even small percentages trace visibly around the capsule corners.
Path _buildCapsulePerimeterPath(Size size, {double outset = 0.0}) {
  final rect = Rect.fromLTWH(
    -outset,
    -outset,
    math.max(2.0, size.width + outset * 2),
    math.max(2.0, size.height + outset * 2),
  );
  final r = rect.height * 0.5;
  final leftC = Offset(rect.left + r, rect.center.dy);
  final rightC = Offset(rect.right - r, rect.center.dy);

  final path = Path()
    ..arcTo(
      Rect.fromCircle(center: leftC, radius: r),
      -3 * math.pi / 4,
      math.pi / 4,
      false,
    )
    ..lineTo(rightC.dx, rect.top)
    ..arcTo(
      Rect.fromCircle(center: rightC, radius: r),
      -math.pi / 2,
      math.pi,
      false,
    )
    ..lineTo(leftC.dx, rect.bottom)
    ..arcTo(
      Rect.fromCircle(center: leftC, radius: r),
      math.pi / 2,
      3 * math.pi / 4,
      false,
    );
  return path;
}

Path _extractCapsuleProgressPath(
  Size size, {
  required double outset,
  required double progress,
  required double cycle,
  required bool indeterminate,
}) {
  final path = _buildCapsulePerimeterPath(size, outset: outset);
  final metrics = path.computeMetrics().toList();
  if (metrics.isEmpty) return Path();
  final metric = metrics.first;
  final totalLen = metric.length;

  if (indeterminate) {
    final segLen = totalLen * 0.34;
    final start = ((cycle * 3.0) % 1.0) * totalLen;
    final end = start + segLen;
    if (end <= totalLen) {
      return metric.extractPath(start, end);
    }
    return metric.extractPath(start, totalLen)
      ..addPath(metric.extractPath(0, end - totalLen), Offset.zero);
  }

  final clamped = progress.clamp(0.0, 1.0);
  if (clamped <= 0.002) return Path();
  return metric.extractPath(0, totalLen * clamped);
}

class _UnderglowNeonIslandPainter extends CustomPainter {
  final double progress;
  final double cycle;
  final bool indeterminate;
  final Color neonColor;
  final double breath;

  const _UnderglowNeonIslandPainter({
    required this.progress,
    required this.cycle,
    required this.indeterminate,
    required this.neonColor,
    required this.breath,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 12 || size.height <= 12) return;
    final activePath = _extractCapsuleProgressPath(
      size,
      outset: 0.4,
      progress: progress,
      cycle: cycle,
      indeterminate: indeterminate,
    );
    if (activePath.computeMetrics().isEmpty) return;

    // 1. Wide ambient glow radiating outward from the hair-thin perimeter neon
    canvas.drawPath(
      activePath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 14.0
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = neonColor.withValues(alpha: 0.28 * breath)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 20.0),
    );

    // 2. Balanced mid-range radial bloom around corners & edges
    canvas.drawPath(
      activePath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6.0
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = neonColor.withValues(alpha: 0.56 * breath)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8.0),
    );
  }

  @override
  bool shouldRepaint(covariant _UnderglowNeonIslandPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.cycle != cycle ||
        oldDelegate.indeterminate != indeterminate ||
        oldDelegate.neonColor != neonColor ||
        oldDelegate.breath != breath;
  }
}

/// Crisp solid hair-thin neon filament along the exact capsule border/corners
/// emitting a close-range luminous corona without blurring inside text.
class _NeonHairlineBorderPainter extends CustomPainter {
  final double progress;
  final double cycle;
  final bool indeterminate;
  final Color neonColor;
  final double breath;

  const _NeonHairlineBorderPainter({
    required this.progress,
    required this.cycle,
    required this.indeterminate,
    required this.neonColor,
    required this.breath,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 12 || size.height <= 12) return;
    final activePath = _extractCapsuleProgressPath(
      size,
      outset: 0.0,
      progress: progress,
      cycle: cycle,
      indeterminate: indeterminate,
    );
    if (activePath.computeMetrics().isEmpty) return;

    // Tight luminous rim halo hugging the hair-thin solid core
    canvas.drawPath(
      activePath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = neonColor.withValues(alpha: 0.52 * breath)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.4),
    );

    // Solid hair-thin neon core (~1.15dp) around the corners & capsule edge
    final coreColor =
        Color.lerp(neonColor, Colors.white, 0.24 * breath) ?? neonColor;
    canvas.drawPath(
      activePath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.15
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = coreColor,
    );
  }

  @override
  bool shouldRepaint(covariant _NeonHairlineBorderPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.cycle != cycle ||
        oldDelegate.indeterminate != indeterminate ||
        oldDelegate.neonColor != neonColor ||
        oldDelegate.breath != breath;
  }
}
