import 'dart:math' as math;
import 'package:flutter/material.dart';

class _AshParticle {
  final double startX;
  final double startY;
  final double vx;
  final double vy;
  final double radius;
  final double delay;
  final bool isEmber;

  const _AshParticle({
    required this.startX,
    required this.startY,
    required this.vx,
    required this.vy,
    required this.radius,
    required this.delay,
    required this.isEmber,
  });
}

/// Dissolves a chat bubble into rising ash & smoke particles when [disintegrating] turns true,
/// then invokes [onCompleted] after the 680ms animation finishes.
class AshSmokeDisintegrate extends StatefulWidget {
  final Widget child;
  final bool disintegrating;
  final bool isDark;
  final VoidCallback? onCompleted;

  const AshSmokeDisintegrate({
    super.key,
    required this.child,
    required this.disintegrating,
    required this.isDark,
    this.onCompleted,
  });

  @override
  State<AshSmokeDisintegrate> createState() => _AshSmokeDisintegrateState();
}

class _AshSmokeDisintegrateState extends State<AshSmokeDisintegrate>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final List<_AshParticle> _particles;
  bool _firedComplete = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 680),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed && !_firedComplete) {
          _firedComplete = true;
          widget.onCompleted?.call();
        }
      });

    final rng = math.Random(42);
    _particles = List.generate(88, (i) {
      final sx = rng.nextDouble();
      final sy = rng.nextDouble();
      return _AshParticle(
        startX: sx,
        startY: sy,
        vx: (rng.nextDouble() - 0.32) * 78.0,
        vy: -24.0 - rng.nextDouble() * 68.0,
        radius: 1.6 + rng.nextDouble() * 3.8,
        delay: sx * 0.28,
        isEmber: i % 5 == 0,
      );
    });

    if (widget.disintegrating) {
      _ctrl.forward(from: 0.0);
    }
  }

  @override
  void didUpdateWidget(covariant AshSmokeDisintegrate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.disintegrating && !oldWidget.disintegrating) {
      _firedComplete = false;
      _ctrl.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.disintegrating) return widget.child;

    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, child) {
        final t = _ctrl.value;
        final bubbleOpacity = (1.0 - (t * 1.45)).clamp(0.0, 1.0);
        final collapseFactor = t < 0.72 ? 1.0 : (1.0 - ((t - 0.72) / 0.28)).clamp(0.0, 1.0);

        return SizeTransition(
          sizeFactor: AlwaysStoppedAnimation(collapseFactor),
          alignment: Alignment.topCenter,
          child: CustomPaint(
            foregroundPainter: _AshSmokePainter(
              progress: t,
              particles: _particles,
              isDark: widget.isDark,
            ),
            child: Transform.translate(
              offset: Offset(t * 10.0, -t * 6.0),
              child: Opacity(
                opacity: bubbleOpacity,
                child: child,
              ),
            ),
          ),
        );
      },
      child: widget.child,
    );
  }
}

class _AshSmokePainter extends CustomPainter {
  final double progress;
  final List<_AshParticle> particles;
  final bool isDark;

  const _AshSmokePainter({
    required this.progress,
    required this.particles,
    required this.isDark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    // Soft smoke wisps
    for (int w = 0; w < 5; w++) {
      final localT = (progress - w * 0.08).clamp(0.0, 1.0);
      if (localT <= 0) continue;
      final cx = size.width * (0.2 + w * 0.16) + localT * 26.0;
      final cy = size.height * 0.55 - localT * 42.0;
      final smokeAlpha = (math.sin(localT * math.pi) * 0.28).clamp(0.0, 0.35);
      final paint = Paint()
        ..color = (isDark ? const Color(0xFF9CA3AF) : const Color(0xFF52525B))
            .withValues(alpha: smokeAlpha)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12);
      canvas.drawCircle(
        Offset(cx, cy),
        10.0 + localT * 22.0,
        paint,
      );
    }

    // Disintegrating ash & subtle ember specks
    for (final p in particles) {
      final localT = ((progress - p.delay) / (1.0 - p.delay)).clamp(0.0, 1.0);
      if (localT <= 0 || localT >= 1.0) continue;

      final alpha = (1.0 - localT) * (localT < 0.2 ? localT / 0.2 : 1.0);
      final x = p.startX * size.width + p.vx * localT;
      final y = p.startY * size.height + p.vy * localT;
      final r = p.radius * (1.0 - localT * 0.45);

      final color = p.isEmber
          ? const Color(0xFFD97706).withValues(alpha: alpha * 0.72)
          : (isDark ? const Color(0xFFD4D4D8) : const Color(0xFF52525B))
              .withValues(alpha: alpha * 0.85);

      canvas.drawCircle(Offset(x, y), r, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(covariant _AshSmokePainter oldDelegate) =>
      oldDelegate.progress != progress;
}
