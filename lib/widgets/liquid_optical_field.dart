import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../services/appearance_service.dart';

/// Represents a directional light reflection hitting a neighboring UI surface
/// from an active press or a luminous / colored adjacent button.
class OpticalBounceHit {
  final Alignment sourceAlignment;
  final Color color;
  final double strength;
  final double edgeDistancePx;

  const OpticalBounceHit({
    required this.sourceAlignment,
    required this.color,
    required this.strength,
    required this.edgeDistancePx,
  });

  @override
  bool operator ==(Object other) =>
      other is OpticalBounceHit &&
      other.sourceAlignment == sourceAlignment &&
      other.color.toARGB32() == color.toARGB32() &&
      (other.strength - strength).abs() < 0.004 &&
      (other.edgeDistancePx - edgeDistancePx).abs() < 1.0;

  @override
  int get hashCode => Object.hash(
        sourceAlignment,
        color.toARGB32(),
        (strength * 200).round(),
      );
}

class _OpticalNodeRecord {
  final Object id;
  Rect globalRect;
  Color emitColor;
  double restingEmission;
  double pressIntensity;
  Offset pressLocalFraction;

  _OpticalNodeRecord({
    required this.id,
    required this.globalRect,
    required this.emitColor,
    required this.restingEmission,
    this.pressIntensity = 0.0,
    this.pressLocalFraction = Offset.zero,
  });
}

/// Shared spatial optical light coordinator that tracks button positions,
/// active jelly presses, and ambient colored emitters (e.g., pink buttons or
/// icons bleeding subtle rim caustics onto adjacent controls).
class LiquidOpticalFieldController extends ChangeNotifier {
  static const double maxInfluenceRadiusPx = 176.0;

  final Map<Object, _OpticalNodeRecord> _nodes = {};
  bool _notifyScheduled = false;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    _nodes.clear();
    super.dispose();
  }

  void registerOrUpdate({
    required Object id,
    required Rect globalRect,
    required Color emitColor,
    required double restingEmission,
    required double pressIntensity,
    required Offset pressLocalFraction,
  }) {
    if (_disposed) return;
    final existing = _nodes[id];
    final clampedRest = restingEmission.clamp(0.0, 1.0);
    final clampedPress = pressIntensity.clamp(0.0, 1.5);
    if (existing == null) {
      _nodes[id] = _OpticalNodeRecord(
        id: id,
        globalRect: globalRect,
        emitColor: emitColor,
        restingEmission: clampedRest,
        pressIntensity: clampedPress,
        pressLocalFraction: pressLocalFraction,
      );
      _scheduleNotify();
      return;
    }

    final changed = existing.globalRect != globalRect ||
        existing.emitColor.toARGB32() != emitColor.toARGB32() ||
        (existing.restingEmission - clampedRest).abs() > 0.01 ||
        (existing.pressIntensity - clampedPress).abs() > 0.015 ||
        (existing.pressLocalFraction - pressLocalFraction).distance > 0.06;

    existing.globalRect = globalRect;
    existing.emitColor = emitColor;
    existing.restingEmission = clampedRest;
    existing.pressIntensity = clampedPress;
    existing.pressLocalFraction = pressLocalFraction;

    if (changed) {
      _scheduleNotify();
    }
  }

  void unregister(Object id) {
    if (_disposed) return;
    if (_nodes.remove(id) != null) {
      _scheduleNotify();
    }
  }

  void _scheduleNotify() {
    if (_disposed || _notifyScheduled) return;
    _notifyScheduled = true;
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.idle ||
        phase == SchedulerPhase.postFrameCallbacks) {
      _notifyScheduled = false;
      if (!_disposed) notifyListeners();
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _notifyScheduled = false;
      if (!_disposed) {
        notifyListeners();
      }
    });
  }

  /// Computes up to 3 strongest directional rim bounces arriving at [targetId].
  List<OpticalBounceHit> computeBouncesFor(Object targetId, Rect targetRect) {
    if (_nodes.length < 2 || targetRect.isEmpty) return const [];
    final hits = <OpticalBounceHit>[];

    for (final entry in _nodes.entries) {
      if (entry.key == targetId) continue;
      final other = entry.value;
      final totalEmission =
          (other.restingEmission * 0.85) + (other.pressIntensity * 0.92);
      if (totalEmission <= 0.025) continue;

      final edgeGap = _rectEdgeDistance(targetRect, other.globalRect);
      if (edgeGap > maxInfluenceRadiusPx) continue;

      final falloff =
          math.pow(1.0 - (edgeGap / maxInfluenceRadiusPx), 1.85).toDouble();
      final hitStrength = (totalEmission * falloff).clamp(0.0, 1.0);
      if (hitStrength <= 0.02) continue;

      // Nearest point on target's edge facing other's center gives crisp rim direction.
      final otherFocus = other.globalRect.center +
          Offset(
            other.pressLocalFraction.dx * other.globalRect.width * 0.25,
            other.pressLocalFraction.dy * other.globalRect.height * 0.25,
          );
      final delta = otherFocus - targetRect.center;
      final halfW = math.max(1.0, targetRect.width * 0.5);
      final halfH = math.max(1.0, targetRect.height * 0.5);
      final nx = (delta.dx / halfW).clamp(-1.0, 1.0);
      final ny = (delta.dy / halfH).clamp(-1.0, 1.0);

      hits.add(OpticalBounceHit(
        sourceAlignment: Alignment(nx, ny),
        color: other.emitColor,
        strength: hitStrength,
        edgeDistancePx: edgeGap,
      ));
    }

    if (hits.length > 3) {
      hits.sort((a, b) => b.strength.compareTo(a.strength));
      return hits.sublist(0, 3);
    }
    return hits;
  }

  static double _rectEdgeDistance(Rect a, Rect b) {
    final dx = math.max(0.0, math.max(a.left - b.right, b.left - a.right));
    final dy = math.max(0.0, math.max(a.top - b.bottom, b.top - a.bottom));
    return math.sqrt(dx * dx + dy * dy);
  }
}

/// Hosts the global or local [LiquidOpticalFieldController].
class LiquidOpticalFieldScope extends StatefulWidget {
  final Widget child;
  final LiquidOpticalFieldController? controller;

  const LiquidOpticalFieldScope({
    super.key,
    required this.child,
    this.controller,
  });

  static LiquidOpticalFieldController? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<_InheritedOpticalField>()
        ?.controller;
  }

  @override
  State<LiquidOpticalFieldScope> createState() =>
      _LiquidOpticalFieldScopeState();
}

class _LiquidOpticalFieldScopeState extends State<LiquidOpticalFieldScope> {
  late final LiquidOpticalFieldController _ownedController;

  LiquidOpticalFieldController get _effective =>
      widget.controller ?? _ownedController;

  @override
  void initState() {
    super.initState();
    _ownedController = LiquidOpticalFieldController();
  }

  @override
  void dispose() {
    _ownedController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _InheritedOpticalField(
      controller: _effective,
      child: widget.child,
    );
  }
}

class _InheritedOpticalField extends InheritedWidget {
  final LiquidOpticalFieldController controller;

  const _InheritedOpticalField({
    required this.controller,
    required super.child,
  });

  @override
  bool updateShouldNotify(covariant _InheritedOpticalField oldWidget) =>
      oldWidget.controller != controller;
}

/// Interactive wrapper providing:
/// 1. Underdamped spring jelly/water squash-and-stretch with 3D pointer tilt.
/// 2. Pointer-tracking internal liquid specular sheen + release ripple.
/// 3. Passive & press-reactive neighbor edge reflection via [LiquidOpticalFieldScope].
/// 4. Inner subsurface perimeter bounce around colored icons/objects (`innerObjectColor`).
class LiquidOpticalSurface extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double pressedScale;
  final Duration duration;
  final bool enableHaptic;
  final HitTestBehavior behavior;
  final BorderRadius? borderRadius;

  /// Color this surface emits onto adjacent neighbors when pressed or resting.
  final Color? glowColor;

  /// Dominant color of an interior object (e.g. pink glyph/image/text) that
  /// casts soft perimeter reflections onto this button's own frame + neighbors.
  final Color? innerObjectColor;

  /// Ambient emission level `[0.0..1.0]` when untouched (e.g. colored hero buttons).
  final double ambientEmission;

  /// Enables catching optical bounces from nearby colored or pressed buttons.
  final bool receiveNeighborGlow;

  /// Scales jelly wobble & 3D micro-tilt intensity (`1.0` default, `0.0` flat).
  final double jellyStrength;

  const LiquidOpticalSurface({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.pressedScale = 0.96,
    this.duration = const Duration(milliseconds: 240),
    this.enableHaptic = true,
    this.behavior = HitTestBehavior.opaque,
    this.borderRadius,
    this.glowColor,
    this.innerObjectColor,
    this.ambientEmission = 0.0,
    this.receiveNeighborGlow = true,
    this.jellyStrength = 1.0,
  });

  @override
  State<LiquidOpticalSurface> createState() => _LiquidOpticalSurfaceState();
}

class _LiquidOpticalSurfaceState extends State<LiquidOpticalSurface>
    with TickerProviderStateMixin {
  final GlobalKey _boundsKey = GlobalKey();
  final Object _nodeId = Object();

  late AnimationController _springController;
  late AnimationController _rippleController;
  late AnimationController _hoverController;
  Ticker? _slimeFollowTicker;
  LiquidOpticalFieldController? _field;

  Offset _tapLocalFraction = Offset.zero;
  Offset _smoothedLocalFraction = Offset.zero;
  Offset? _lastTapPixel;
  Offset? _smoothedTapPixel;
  Rect? _lastGlobalRect;
  bool _isPressed = false;
  bool _hovered = false;
  List<OpticalBounceHit> _neighborHits = const [];

  static const SpringDescription _jellyReleaseSpring = SpringDescription(
    mass: 1.0,
    stiffness: 180.0,
    damping: 8.6,
  );

  @override
  void initState() {
    super.initState();
    _springController = AnimationController.unbounded(
      vsync: this,
      value: 0.0,
    )..addListener(_onSpringTick);

    _rippleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 820),
    );

    _hoverController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    );
  }

  void _ensureSlimeTickerRunning() {
    _slimeFollowTicker ??= createTicker((_) {
      if (!mounted) return;
      final nextFrac =
          Offset.lerp(_smoothedLocalFraction, _tapLocalFraction, 0.22)!;
      final nextPx = (_smoothedTapPixel != null && _lastTapPixel != null)
          ? Offset.lerp(_smoothedTapPixel, _lastTapPixel, 0.22)
          : _lastTapPixel;
      final fracDelta = (nextFrac - _tapLocalFraction).distance;
      final pxDelta = (nextPx != null && _lastTapPixel != null)
          ? (nextPx - _lastTapPixel!).distance
          : 0.0;
      if (fracDelta < 0.004 && pxDelta < 0.4) {
        _smoothedLocalFraction = _tapLocalFraction;
        _smoothedTapPixel = _lastTapPixel;
        _slimeFollowTicker?.stop();
      } else {
        _smoothedLocalFraction = nextFrac;
        _smoothedTapPixel = nextPx;
      }
      if (mounted) setState(() {});
    });
    if (!_slimeFollowTicker!.isActive) {
      _slimeFollowTicker!.start();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextField = LiquidOpticalFieldScope.maybeOf(context);
    if (!identical(nextField, _field)) {
      _field?.removeListener(_onFieldChanged);
      _field?.unregister(_nodeId);
      _field = nextField;
      _field?.addListener(_onFieldChanged);
    }
    _scheduleGeometrySync();
  }

  @override
  void didUpdateWidget(covariant LiquidOpticalSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.glowColor != widget.glowColor ||
        oldWidget.innerObjectColor != widget.innerObjectColor ||
        oldWidget.ambientEmission != widget.ambientEmission) {
      _scheduleGeometrySync();
    }
  }

  @override
  void dispose() {
    _field?.removeListener(_onFieldChanged);
    _field?.unregister(_nodeId);
    _slimeFollowTicker?.dispose();
    _hoverController.dispose();
    _springController.dispose();
    _rippleController.dispose();
    super.dispose();
  }

  void _onSpringTick() {
    _pushStateToField();
  }

  void _onFieldChanged() {
    if (!mounted || !widget.receiveNeighborGlow || _field == null) return;
    final rect = _readGlobalRect();
    if (rect == null || rect.isEmpty) return;
    final next = _field!.computeBouncesFor(_nodeId, rect);
    if (!_listEqualsHits(next, _neighborHits)) {
      setState(() => _neighborHits = next);
    }
  }

  static bool _listEqualsHits(
      List<OpticalBounceHit> a, List<OpticalBounceHit> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  Rect? _readGlobalRect() {
    try {
      final ro = _boundsKey.currentContext?.findRenderObject();
      if (ro is! RenderBox || !ro.hasSize || !ro.attached) return _lastGlobalRect;
      final topLeft = ro.localToGlobal(Offset.zero);
      final sz = ro.size;
      if (!topLeft.dx.isFinite ||
          !topLeft.dy.isFinite ||
          sz.width <= 0 ||
          sz.height <= 0) {
        return _lastGlobalRect;
      }
      _lastGlobalRect = topLeft & sz;
      return _lastGlobalRect;
    } catch (_) {
      return _lastGlobalRect;
    }
  }

  void _scheduleGeometrySync() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _pushStateToField();
      _onFieldChanged();
    });
  }

  Color _resolvedEmitColor(BuildContext context) {
    if (widget.glowColor != null) return widget.glowColor!;
    if (widget.innerObjectColor != null) return widget.innerObjectColor!;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return isDark ? const Color(0xFF9EC5FF) : const Color(0xFF3B82F6);
  }

  double _resolvedRestingEmission() {
    if (widget.ambientEmission > 0) return widget.ambientEmission;
    if (widget.innerObjectColor != null) return 0.24;
    if (widget.glowColor != null && widget.glowColor!.a > 0.3) return 0.16;
    return 0.0;
  }

  void _pushStateToField() {
    if (!mounted || _field == null) return;
    final rect = _readGlobalRect();
    if (rect == null || rect.isEmpty) return;
    final pressAmt = _springController.value.clamp(0.0, 1.3);
    final hoverBoost = _hovered && pressAmt < 0.05 ? 0.28 : 0.0;
    _field!.registerOrUpdate(
      id: _nodeId,
      globalRect: rect,
      emitColor: _resolvedEmitColor(context),
      restingEmission: _resolvedRestingEmission(),
      pressIntensity: math.max(pressAmt, hoverBoost),
      pressLocalFraction: _tapLocalFraction,
    );
  }

  void _updateTapFraction(Offset localPos, {bool immediate = false}) {
    final ro = _boundsKey.currentContext?.findRenderObject();
    if (ro is! RenderBox || !ro.hasSize) return;
    final w = math.max(1.0, ro.size.width);
    final h = math.max(1.0, ro.size.height);
    final fx = ((localPos.dx / w) * 2.0 - 1.0).clamp(-1.0, 1.0);
    final fy = ((localPos.dy / h) * 2.0 - 1.0).clamp(-1.0, 1.0);
    _tapLocalFraction = Offset(fx, fy);
    _lastTapPixel = localPos;
    if (immediate || _smoothedTapPixel == null) {
      _smoothedLocalFraction = _tapLocalFraction;
      _smoothedTapPixel = _lastTapPixel;
    } else {
      _ensureSlimeTickerRunning();
    }
  }

  void _handlePressDown(Offset localPos, {required bool effectsEnabled}) {
    if (widget.onTap == null && widget.onLongPress == null) return;
    _isPressed = true;
    _updateTapFraction(localPos, immediate: true);
    if (widget.enableHaptic) {
      HapticFeedback.selectionClick();
    }
    if (!effectsEnabled) {
      _springController.value = 0.0;
      _pushStateToField();
      return;
    }
    _hoverController.animateTo(1.0, curve: Curves.easeOutCubic);
    final attackMs = math.min(110, math.max(75, widget.duration.inMilliseconds ~/ 2));
    _springController.animateTo(
      1.0,
      duration: Duration(milliseconds: attackMs),
      curve: Curves.easeOutCubic,
    );
    _rippleController.forward(from: 0.0);
  }

  void _handleMove(Offset localPos, {required bool effectsEnabled}) {
    if (!effectsEnabled) return;
    if (_isPressed || _hovered) {
      _updateTapFraction(localPos);
      _pushStateToField();
    }
  }

  void _handleRelease({required bool effectsEnabled}) {
    if (!_isPressed) return;
    _isPressed = false;
    if (!effectsEnabled) {
      _springController.value = 0.0;
      _pushStateToField();
      return;
    }
    if (!_hovered) {
      _hoverController.reverse();
    }
    // Underdamped fluid jelly rebound with clean overshoot oscillation.
    final sim = SpringSimulation(
      _jellyReleaseSpring,
      _springController.value,
      0.0,
      -1.85,
    );
    _springController.animateWith(sim);
  }

  @override
  Widget build(BuildContext context) {
    bool fluidTouchEffects = true;
    try {
      final appearance = context.watch<AppearanceService>();
      fluidTouchEffects = appearance.fluidTouchEffects;
    } catch (_) {}

    // Respect the user's explicit Fluid & Glow toggle independently of Reduce Motion.
    final effectsEnabled = fluidTouchEffects;
    final isInteractive = widget.onTap != null || widget.onLongPress != null;
    final emitColor = _resolvedEmitColor(context);
    final innerGlowColor = widget.innerObjectColor;
    final resolvedRadius = widget.borderRadius ?? BorderRadius.circular(18);
    final depthDelta = (1.0 - widget.pressedScale).clamp(0.015, 0.14);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (!effectsEnabled) {
      if (_isPressed || _hovered || _springController.value != 0.0 || _hoverController.value != 0.0) {
        _isPressed = false;
        _hovered = false;
        _springController.value = 0.0;
        _hoverController.value = 0.0;
        _rippleController.stop();
        _field?.unregister(_nodeId);
      }
      if (!isInteractive) return widget.child;
      return GestureDetector(
        behavior: widget.behavior,
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        child: widget.child,
      );
    }

    Widget paintedBody = KeyedSubtree(
      key: _boundsKey,
      child: AnimatedBuilder(
        animation: Listenable.merge(
            [_springController, _rippleController, _hoverController]),
        builder: (context, child) {
          final p = _springController.value;
          final hVal = _hoverController.value;
          final j = widget.jellyStrength.clamp(0.0, 1.5);
          final rippleT =
              _rippleController.isAnimating ? _rippleController.value : 0.0;
          final rippleWobble = rippleT > 0.0
              ? math.sin(rippleT * math.pi * 3.0) *
                  (1.0 - rippleT) *
                  0.022 *
                  j
              : 0.0;

          // Volume-conserving fluid jelly compression & outward bulge on press,
          // plus subtle localized slime depression when hovering at pointer tip.
          final absCompress = p * (depthDelta * 1.18) * j;
          final hoverSinkScale = hVal * 0.014 * j;
          final scaleY =
              (1.0 - absCompress - hoverSinkScale - rippleWobble)
                  .clamp(0.84, 1.055);
          final scaleX =
              (1.0 + (p * depthDelta * 0.62 * j) - (hoverSinkScale * 0.35) + rippleWobble * 0.7)
                  .clamp(0.92, 1.06);

          // In Flutter homogeneous perspective (m[3][2] = +0.0016), positive Z pushes
          // vertices INTO the screen (+y*sin(rx), -x*sin(ry)). Match signs so the
          // finger/cursor corner sinks inward while the opposite edge lifts slightly.
          final leanWeight = math.max(p.clamp(0.0, 1.25), hVal * 0.52);
          final tiltX = (_smoothedLocalFraction.dy * 0.075 * leanWeight * j);
          final tiltY = (-_smoothedLocalFraction.dx * 0.075 * leanWeight * j);

          final sinkPivot = Alignment(
            (-_smoothedLocalFraction.dx * 0.35 * leanWeight).clamp(-0.6, 0.6),
            (-_smoothedLocalFraction.dy * 0.35 * leanWeight).clamp(-0.6, 0.6),
          );

          final surfacePaint = CustomPaint(
            painter: _LiquidOuterBloomPainter(
              borderRadius: resolvedRadius,
              pressValue: p.clamp(0.0, 1.25),
              hoverValue: hVal.clamp(0.0, 1.0),
              ambientEmission: _resolvedRestingEmission(),
              glowColor: emitColor,
              isDark: isDark,
              rippleProgress: _rippleController.isAnimating
                  ? _rippleController.value
                  : 0.0,
              tapPixelOffset: _smoothedTapPixel ?? _lastTapPixel,
              innerObjectColor: innerGlowColor,
              neighborHits: _neighborHits,
            ),
            foregroundPainter: _LiquidCausticPainter(
              borderRadius: resolvedRadius,
              isDark: isDark,
              pressValue: p.clamp(0.0, 1.25),
              hoverValue: hVal.clamp(0.0, 1.0),
              rippleProgress: _rippleController.isAnimating
                  ? _rippleController.value
                  : 0.0,
              tapLocalFraction: _smoothedLocalFraction,
              tapPixelOffset: _smoothedTapPixel ?? _lastTapPixel,
              ownEmitColor: emitColor,
              innerObjectColor: innerGlowColor,
              neighborHits: _neighborHits,
            ),
            child: child,
          );

          // Avoid wrapping resting/dragged BackdropFilter surfaces in an idle 3D
          // perspective Transform, which can cause Impeller to drop backdrop glass.
          if (leanWeight < 0.002 && rippleT < 0.002) {
            return surfacePaint;
          }

          final matrix = Matrix4.identity()
            ..setEntry(3, 2, 0.0016)
            ..rotateX(tiltX)
            ..rotateY(tiltY);

          return Transform(
            alignment: Alignment.center,
            transform: matrix,
            child: Transform.scale(
              scaleX: scaleX,
              scaleY: scaleY,
              alignment: sinkPivot,
              child: surfacePaint,
            ),
          );
        },
        child: widget.child,
      ),
    );

    if (!isInteractive) {
      // Passive ambient receiver/emitter (e.g. untouched card catching bounce)
      return paintedBody;
    }

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (e) {
        _hovered = true;
        _updateTapFraction(e.localPosition, immediate: true);
        _hoverController.animateTo(1.0, curve: Curves.easeOutCubic);
        _pushStateToField();
      },
      onHover: (e) {
        _hovered = true;
        _updateTapFraction(e.localPosition);
        _pushStateToField();
      },
      onExit: (_) {
        _hovered = false;
        if (!_isPressed) {
          _hoverController.reverse();
        }
        _pushStateToField();
      },
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (e) =>
            _handlePressDown(e.localPosition, effectsEnabled: effectsEnabled),
        onPointerMove: (e) =>
            _handleMove(e.localPosition, effectsEnabled: effectsEnabled),
        onPointerUp: (_) => _handleRelease(effectsEnabled: effectsEnabled),
        onPointerCancel: (_) => _handleRelease(effectsEnabled: effectsEnabled),
        child: GestureDetector(
          behavior: widget.behavior,
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          child: paintedBody,
        ),
      ),
    );
  }
}

class _LiquidOuterBloomPainter extends CustomPainter {
  final BorderRadius borderRadius;
  final double pressValue;
  final double hoverValue;
  final double ambientEmission;
  final Color glowColor;
  final bool isDark;
  final double rippleProgress;
  final Offset? tapPixelOffset;
  final Color? innerObjectColor;
  final List<OpticalBounceHit> neighborHits;

  const _LiquidOuterBloomPainter({
    required this.borderRadius,
    required this.pressValue,
    required this.hoverValue,
    required this.ambientEmission,
    required this.glowColor,
    required this.isDark,
    this.rippleProgress = 0.0,
    this.tapPixelOffset,
    this.innerObjectColor,
    this.neighborHits = const [],
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 2 || size.height <= 2) return;
    final rect = Offset.zero & size;
    final rrect = borderRadius.toRRect(rect);

    // 1. Soft outer ambient & press bloom around the button (uses BlurStyle.normal
    // stroke instead of BlurStyle.outer to avoid Impeller bounding-box halo artifacts).
    final activeStrength = math.max(
      pressValue.clamp(0.0, 1.0) * 0.92,
      math.max(hoverValue * 0.40, ambientEmission * 0.55),
    );
    if (activeStrength > 0.025) {
      final blurSigma = (5.0 + (activeStrength * 5.5)).clamp(4.0, 10.5);
      final outerAlpha =
          ((isDark ? 0.32 : 0.22) * activeStrength).clamp(0.0, 0.38);
      final bloomPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.5 + (activeStrength * 2.5)
        ..color = glowColor.withValues(alpha: outerAlpha)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, blurSigma);
      canvas.drawRRect(rrect.inflate(1.0), bloomPaint);
    }

    // 2. Behind-content surface glow & ripple wash (strictly behind child text/images!)
    final hasPress = pressValue > 0.008;
    final hasHover = hoverValue > 0.01;
    final hasRipple = rippleProgress > 0.008 && rippleProgress < 0.992;
    final hasInner = innerObjectColor != null;
    final hasNeighbor = neighborHits.isNotEmpty;
    if (!hasPress && !hasHover && !hasRipple && !hasInner && !hasNeighbor) {
      return;
    }

    canvas.save();
    canvas.clipRRect(rrect);

    if (hasInner) {
      final col = innerObjectColor!;
      final boost = 1.0 + (pressValue * 0.55);
      final perimeterPaint = Paint()
        ..shader = RadialGradient(
          center: Alignment.center,
          radius: 1.25,
          colors: [
            Colors.transparent,
            col.withValues(alpha: (0.06 * boost).clamp(0.0, 0.20)),
            col.withValues(alpha: (0.20 * boost).clamp(0.0, 0.36)),
          ],
          stops: const [0.28, 0.72, 1.0],
        ).createShader(rect);
      canvas.drawRRect(rrect, perimeterPaint);
    }

    for (final hit in neighborHits) {
      final directionalWash = Paint()
        ..shader = RadialGradient(
          center: hit.sourceAlignment,
          radius: 1.48,
          colors: [
            hit.color.withValues(alpha: (0.22 * hit.strength).clamp(0.0, 0.32)),
            hit.color.withValues(alpha: (0.10 * hit.strength).clamp(0.0, 0.18)),
            Colors.transparent,
          ],
          stops: const [0.0, 0.45, 1.0],
        ).createShader(rect);
      canvas.drawRRect(rrect, directionalWash);
    }

    final glowStrength =
        math.max(pressValue.clamp(0.0, 1.0), hoverValue * 0.58);
    if (glowStrength > 0.015) {
      final pointerCenter = tapPixelOffset ?? rect.center;
      final aspect = (size.width / math.max(1.0, size.height)).clamp(0.75, 2.2);
      final baseRadius =
          math.max(76.0, math.min(size.width, size.height) * 1.05);
      final baseAlpha = isDark ? 0.30 : 0.22;

      canvas.save();
      canvas.translate(pointerCenter.dx, pointerCenter.dy);
      canvas.scale(math.sqrt(aspect), 1.0 / math.sqrt(aspect));
      final washCircle = Rect.fromCircle(center: Offset.zero, radius: baseRadius);
      final softWashPaint = Paint()
        ..shader = RadialGradient(
          colors: [
            Color.lerp(glowColor, Colors.white, 0.25)!
                .withValues(alpha: baseAlpha * glowStrength),
            glowColor.withValues(alpha: (baseAlpha * 0.58) * glowStrength),
            glowColor.withValues(alpha: (baseAlpha * 0.22) * glowStrength),
            Colors.transparent,
          ],
          stops: const [0.0, 0.28, 0.62, 1.0],
        ).createShader(washCircle);
      canvas.drawRect(washCircle, softWashPaint);
      canvas.restore();
    }

    if (hasRipple) {
      final center = tapPixelOffset ?? rect.center;
      final maxR =
          math.sqrt(size.width * size.width + size.height * size.height) * 1.25;
      final swellT = Curves.easeOutCubic.transform(rippleProgress);
      final fade1 =
          math.pow(1.0 - rippleProgress, 1.35).toDouble().clamp(0.0, 1.0);
      final swellRadius = math.max(18.0, maxR * swellT);
      final swellRect = Rect.fromCircle(center: center, radius: swellRadius);
      final peakAlpha = isDark ? 0.24 : 0.18;
      final swellPaint = Paint()
        ..shader = RadialGradient(
          colors: [
            Color.lerp(glowColor, Colors.white, 0.22)!
                .withValues(alpha: (peakAlpha * 0.45) * fade1),
            glowColor.withValues(alpha: peakAlpha * fade1),
            glowColor.withValues(alpha: (peakAlpha * 0.45) * fade1),
            Colors.transparent,
          ],
          stops: const [0.0, 0.38, 0.72, 1.0],
        ).createShader(swellRect);
      canvas.drawRect(rect, swellPaint);
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _LiquidOuterBloomPainter old) =>
      (old.pressValue - pressValue).abs() > 0.008 ||
      (old.hoverValue - hoverValue).abs() > 0.01 ||
      (old.ambientEmission - ambientEmission).abs() > 0.01 ||
      (old.rippleProgress - rippleProgress).abs() > 0.005 ||
      old.tapPixelOffset != tapPixelOffset ||
      old.innerObjectColor?.toARGB32() != innerObjectColor?.toARGB32() ||
      old.neighborHits.length != neighborHits.length ||
      old.isDark != isDark ||
      old.glowColor.toARGB32() != glowColor.toARGB32() ||
      old.borderRadius != borderRadius;
}

class _LiquidCausticPainter extends CustomPainter {
  final BorderRadius borderRadius;
  final bool isDark;
  final double pressValue;
  final double hoverValue;
  final double rippleProgress;
  final Offset tapLocalFraction;
  final Offset? tapPixelOffset;
  final Color ownEmitColor;
  final Color? innerObjectColor;
  final List<OpticalBounceHit> neighborHits;

  const _LiquidCausticPainter({
    required this.borderRadius,
    required this.isDark,
    required this.pressValue,
    required this.hoverValue,
    required this.rippleProgress,
    required this.tapLocalFraction,
    required this.tapPixelOffset,
    required this.ownEmitColor,
    required this.innerObjectColor,
    required this.neighborHits,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 2 || size.height <= 2) return;
    final rect = Offset.zero & size;
    final rrect = borderRadius.toRRect(rect);

    final hasPress = pressValue > 0.008;
    final hasHover = hoverValue > 0.01;
    final hasRipple = rippleProgress > 0.008 && rippleProgress < 0.992;
    final hasInner = innerObjectColor != null;
    final hasNeighbor = neighborHits.isNotEmpty;

    if (!hasPress && !hasHover && !hasRipple && !hasInner && !hasNeighbor) {
      return;
    }

    canvas.save();
    canvas.clipRRect(rrect);

    // Foreground painter draws ONLY crisp 1.5px perimeter rim highlights so the
    // glow never washes over or obscures text, icons, or images inside the button.

    if (hasInner) {
      final col = innerObjectColor!;
      final boost = 1.0 + (pressValue * 0.55);
      final innerRim = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25 + (pressValue * 0.7)
        ..color = col.withValues(alpha: (0.36 * boost).clamp(0.0, 0.68));
      canvas.drawRRect(rrect.deflate(0.75), innerRim);
    }

    for (final hit in neighborHits) {
      final rimCatch = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25 + hit.strength * 1.1
        ..shader = RadialGradient(
          center: hit.sourceAlignment,
          radius: 1.35,
          colors: [
            Color.lerp(hit.color, Colors.white, 0.42)!
                .withValues(alpha: (0.68 * hit.strength).clamp(0.0, 0.78)),
            hit.color.withValues(alpha: (0.20 * hit.strength).clamp(0.0, 0.30)),
            Colors.transparent,
          ],
          stops: const [0.0, 0.52, 1.0],
        ).createShader(rect);
      canvas.drawRRect(rrect.deflate(0.7), rimCatch);
    }

    final tipIntensity = math.max(pressValue.clamp(0.0, 1.0), hoverValue * 0.72);
    if (tipIntensity > 0.015) {
      final tapAlign = Alignment(
        tapLocalFraction.dx.clamp(-0.96, 0.96),
        tapLocalFraction.dy.clamp(-0.96, 0.96),
      );
      final glowStrength =
          math.max(pressValue.clamp(0.0, 1.0), hoverValue * 0.58);
      final activeRim = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.35 + glowStrength * 1.05
        ..shader = RadialGradient(
          center: tapAlign,
          radius: 1.45,
          colors: [
            Color.lerp(ownEmitColor, Colors.white, 0.50)!
                .withValues(alpha: (0.72 * glowStrength).clamp(0.0, 0.84)),
            ownEmitColor.withValues(
                alpha: (0.24 * glowStrength).clamp(0.0, 0.36)),
            Colors.transparent,
          ],
          stops: const [0.0, 0.48, 1.0],
        ).createShader(rect);
      canvas.drawRRect(rrect.deflate(0.75), activeRim);
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _LiquidCausticPainter old) {
    final prevPx = old.tapPixelOffset;
    final nextPx = tapPixelOffset;
    final pixelMoved = (prevPx == null) != (nextPx == null) ||
        (prevPx != null && nextPx != null && (prevPx - nextPx).distance > 0.5);
    if (pixelMoved ||
        (old.pressValue - pressValue).abs() > 0.005 ||
        (old.hoverValue - hoverValue).abs() > 0.008 ||
        (old.rippleProgress - rippleProgress).abs() > 0.006 ||
        old.isDark != isDark ||
        old.borderRadius != borderRadius ||
        old.ownEmitColor.toARGB32() != ownEmitColor.toARGB32() ||
        old.innerObjectColor?.toARGB32() != innerObjectColor?.toARGB32() ||
        (old.tapLocalFraction - tapLocalFraction).distance > 0.008) {
      return true;
    }
    if (old.neighborHits.length != neighborHits.length) return true;
    for (int i = 0; i < neighborHits.length; i++) {
      if (old.neighborHits[i] != neighborHits[i]) return true;
    }
    return false;
  }
}
