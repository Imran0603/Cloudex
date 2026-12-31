import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../services/appearance_service.dart';
import '../services/device_performance_service.dart';
import '../theme/app_theme.dart';
import 'liquid_optical_field.dart';

/// Singleton loader & factory for CloudeX's real Impeller GLSL Fluid Liquid Glass shader.
class LiquidGlassShader {
  LiquidGlassShader._();

  static ui.FragmentProgram? _program;
  static bool _initAttempted = false;

  static DeviceRenderTier get renderTier =>
      DevicePerformanceService.instance.renderTier;

  static bool get isShaderActive =>
      renderTier == DeviceRenderTier.high &&
      !kIsWeb &&
      _program != null &&
      ui.ImageFilter.isShaderFilterSupported;

  static Future<void> init() async {
    if (_program != null || kIsWeb) return;
    if (_initAttempted && renderTier == DeviceRenderTier.lite) return;
    _initAttempted = true;
    try {
      _program =
          await ui.FragmentProgram.fromAsset('shaders/liquid_glass.frag');
    } catch (e) {
      debugPrint('LiquidGlassShader init skipped: $e');
      _program = null;
    }
  }

  static const double opticalZoom = 1.14;
  static const double opticalRefract = 16.0;
  static const double opticalChromatic = 3.0;
  static const double opticalBevel = 16.0;

  static ui.ImageFilter buildFilter({
    required double blur,
    required Size screenLogicalSize,
    required double cornerRadiusDp,
    required bool isDark,
    required Color tintColor,
    required bool opticalMode,
    Rect? widgetLogicalBounds,
    double refractDp = opticalRefract,
    double chromaticDp = opticalChromatic,
    double zoom = opticalZoom,
    double bevelDp = opticalBevel,
  }) {
    final hasValidBounds = widgetLogicalBounds != null &&
        widgetLogicalBounds.width > 2.0 &&
        widgetLogicalBounds.height > 2.0 &&
        widgetLogicalBounds.left.isFinite &&
        widgetLogicalBounds.top.isFinite &&
        screenLogicalSize.width > 10.0 &&
        screenLogicalSize.height > 10.0;

    if (opticalMode && isShaderActive && hasValidBounds) {
      try {
        final shader = _program!.fragmentShader();
        // Uniform order matches shaders/liquid_glass.frag exactly (18 floats: 0..17):
        // 0,1: u_size (automatically populated by Impeller ImageFilter.shader)
        shader.setFloat(0, screenLogicalSize.width);
        shader.setFloat(1, screenLogicalSize.height);
        shader.setFloat(2, screenLogicalSize.width); // u_screen_logical.x
        shader.setFloat(3, screenLogicalSize.height); // u_screen_logical.y
        shader.setFloat(4, cornerRadiusDp.clamp(0.0, 999.0)); // u_radius (dp)
        shader.setFloat(5, refractDp.clamp(0.0, 40.0)); // u_refract (dp)
        shader.setFloat(6, chromaticDp.clamp(0.0, 12.0)); // u_chromatic (dp)
        shader.setFloat(7, zoom.clamp(1.0, 1.35)); // u_zoom
        shader.setFloat(8, bevelDp.clamp(6.0, 42.0)); // u_bevel (dp)
        shader.setFloat(9, isDark ? 1.0 : 0.0); // u_is_dark
        shader.setFloat(10, tintColor.r); // u_tint.r
        shader.setFloat(11, tintColor.g); // u_tint.g
        shader.setFloat(12, tintColor.b); // u_tint.b
        shader.setFloat(13, tintColor.a); // u_tint.a
        shader.setFloat(14, widgetLogicalBounds.left); // u_bounds.x (dp)
        shader.setFloat(15, widgetLogicalBounds.top); // u_bounds.y (dp)
        shader.setFloat(16, widgetLogicalBounds.width); // u_bounds.z (dp)
        shader.setFloat(17, widgetLogicalBounds.height); // u_bounds.w (dp)
        return ui.ImageFilter.shader(shader);
      } catch (_) {}
    }

    final safeSigma = blur.clamp(0.5, 42.0);
    return ui.ImageFilter.blur(
      sigmaX: safeSigma,
      sigmaY: safeSigma,
      tileMode: ui.TileMode.clamp,
    );
  }
}

/// Paint-time exact-bounds BackdropFilter wrapper for Real Liquid Glass.
/// Computes the widget's live physical pixel bounds on every paint (including during
/// scroll via ScrollPosition listener and Transform animations) so the optical lens
/// is strictly centered on this widget and never samples objects outside its bounds.
class OpticalGlassBackdrop extends StatefulWidget {
  final Widget child;
  final double blur;
  final double dpr;
  final double cornerRadiusDp;
  final bool isDark;
  final Color tintColor;
  final bool opticalMode;
  final double refractDp;
  final double chromaticDp;
  final double zoom;
  final double bevelDp;

  const OpticalGlassBackdrop({
    super.key,
    required this.child,
    required this.blur,
    required this.dpr,
    required this.cornerRadiusDp,
    required this.isDark,
    required this.tintColor,
    required this.opticalMode,
    this.refractDp = LiquidGlassShader.opticalRefract,
    this.chromaticDp = LiquidGlassShader.opticalChromatic,
    this.zoom = LiquidGlassShader.opticalZoom,
    this.bevelDp = LiquidGlassShader.opticalBevel,
  });

  @override
  State<OpticalGlassBackdrop> createState() => _OpticalGlassBackdropState();
}

class _OpticalGlassBackdropState extends State<OpticalGlassBackdrop> {
  ScrollPosition? _scrollPosition;
  ScrollPosition? _horizontalScrollPosition;
  Animation<double>? _routeAnim;
  Animation<double>? _secondaryRouteAnim;
  bool _isRouteTransitioning = false;
  bool _isHorizontalSliding = false;
  final GlobalKey _renderKey = GlobalKey();

  void _attachRouteAnimations(ModalRoute<dynamic>? route) {
    final nextAnim = route?.animation;
    final nextSecondary = route?.secondaryAnimation;
    if (nextAnim != _routeAnim) {
      _routeAnim?.removeStatusListener(_onRouteStatusChanged);
      _routeAnim?.removeListener(_onRouteValueChanged);
      _routeAnim = nextAnim;
      _routeAnim?.addStatusListener(_onRouteStatusChanged);
      _routeAnim?.addListener(_onRouteValueChanged);
    }
    if (nextSecondary != _secondaryRouteAnim) {
      _secondaryRouteAnim?.removeStatusListener(_onRouteStatusChanged);
      _secondaryRouteAnim?.removeListener(_onRouteValueChanged);
      _secondaryRouteAnim = nextSecondary;
      _secondaryRouteAnim?.addStatusListener(_onRouteStatusChanged);
      _secondaryRouteAnim?.addListener(_onRouteValueChanged);
    }
    _syncRouteTransitionFlag(notify: false);
  }

  bool _computeIsTransitioning() {
    final s1 = _routeAnim?.status;
    final s2 = _secondaryRouteAnim?.status;
    final v1 = _routeAnim?.value ?? 1.0;
    final v2 = _secondaryRouteAnim?.value ?? 0.0;
    final primaryMoving =
        s1 == AnimationStatus.forward ||
            s1 == AnimationStatus.reverse ||
            v1 < 0.995;
    final secondaryMoving =
        s2 == AnimationStatus.forward ||
            s2 == AnimationStatus.reverse ||
            v2 > 0.005;
    return primaryMoving || secondaryMoving;
  }

  @override
  void initState() {
    super.initState();
    DevicePerformanceService.instance.addListener(_onPerfTierChanged);
    _scheduleSettledRepaint();
  }

  void _onPerfTierChanged() {
    if (mounted) setState(() {});
  }

  void _scheduleSettledRepaint() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _onScroll();
    });
  }

  void _syncRouteTransitionFlag({bool notify = true}) {
    final moving = _computeIsTransitioning();
    if (moving != _isRouteTransitioning) {
      final wasMoving = _isRouteTransitioning;
      _isRouteTransitioning = moving;
      if (notify && mounted) {
        setState(() {});
      }
      if (wasMoving && !moving) {
        _scheduleSettledRepaint();
      }
    }
  }

  void _onRouteStatusChanged(AnimationStatus _) {
    _syncRouteTransitionFlag(notify: true);
  }

  void _onRouteValueChanged() {
    _syncRouteTransitionFlag(notify: true);
  }

  void _onHorizontalScrollActivityChanged() {
    final sliding =
        _horizontalScrollPosition?.isScrollingNotifier.value ?? false;
    if (sliding != _isHorizontalSliding) {
      final wasSliding = _isHorizontalSliding;
      _isHorizontalSliding = sliding;
      if (mounted) setState(() {});
      if (wasSliding && !sliding) {
        _scheduleSettledRepaint();
      }
    }
  }

  void _onVerticalScrollActivityChanged() {
    if (!(_scrollPosition?.isScrollingNotifier.value ?? false)) {
      _scheduleSettledRepaint();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _attachRouteAnimations(ModalRoute.of(context));

    final nextPos = Scrollable.maybeOf(context)?.position;
    if (nextPos != _scrollPosition) {
      _scrollPosition?.removeListener(_onScroll);
      _scrollPosition?.isScrollingNotifier
          .removeListener(_onVerticalScrollActivityChanged);
      _scrollPosition = nextPos;
      if (widget.opticalMode && LiquidGlassShader.isShaderActive) {
        _scrollPosition?.addListener(_onScroll);
        _scrollPosition?.isScrollingNotifier
            .addListener(_onVerticalScrollActivityChanged);
      }
    }

    final nextHPos =
        Scrollable.maybeOf(context, axis: Axis.horizontal)?.position;
    if (nextHPos != _horizontalScrollPosition) {
      _horizontalScrollPosition?.isScrollingNotifier
          .removeListener(_onHorizontalScrollActivityChanged);
      _horizontalScrollPosition = nextHPos;
      _horizontalScrollPosition?.isScrollingNotifier
          .addListener(_onHorizontalScrollActivityChanged);
      _isHorizontalSliding =
          _horizontalScrollPosition?.isScrollingNotifier.value ?? false;
    }
    _scheduleSettledRepaint();
  }

  @override
  void didUpdateWidget(covariant OpticalGlassBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    final active = widget.opticalMode && LiquidGlassShader.isShaderActive;
    final wasActive = oldWidget.opticalMode && LiquidGlassShader.isShaderActive;
    if (active != wasActive) {
      if (active) {
        _scrollPosition?.addListener(_onScroll);
        _scrollPosition?.isScrollingNotifier
            .addListener(_onVerticalScrollActivityChanged);
        _scheduleSettledRepaint();
      } else {
        _scrollPosition?.removeListener(_onScroll);
        _scrollPosition?.isScrollingNotifier
            .removeListener(_onVerticalScrollActivityChanged);
      }
    } else if (active &&
        (widget.isDark != oldWidget.isDark ||
            widget.tintColor != oldWidget.tintColor)) {
      // Force two settled post-frame repaints when switching Dark <-> Light
      // mode so Impeller refreshes the optical backdrop after the scaffold
      // background swaps (prevents brief black glass flash in Light Mode).
      _scheduleSettledRepaint();
      Future<void>.delayed(const Duration(milliseconds: 60), () {
        if (mounted) _scheduleSettledRepaint();
      });
    }
  }

  void _onScroll() {
    final ro = _renderKey.currentContext?.findRenderObject();
    if (ro is RenderObject && ro.attached) {
      ro.markNeedsPaint();
    }
  }

  @override
  void dispose() {
    DevicePerformanceService.instance.removeListener(_onPerfTierChanged);
    _scrollPosition?.removeListener(_onScroll);
    _scrollPosition?.isScrollingNotifier
        .removeListener(_onVerticalScrollActivityChanged);
    _horizontalScrollPosition?.isScrollingNotifier
        .removeListener(_onHorizontalScrollActivityChanged);
    _routeAnim?.removeStatusListener(_onRouteStatusChanged);
    _routeAnim?.removeListener(_onRouteValueChanged);
    _secondaryRouteAnim?.removeStatusListener(_onRouteStatusChanged);
    _secondaryRouteAnim?.removeListener(_onRouteValueChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tier = LiquidGlassShader.renderTier;
    // Tier 0 (lite): bypass GPU BackdropFilter & GLSL offscreen blur passes
    // to keep smooth 60fps on weak GPUs, while rendering a polished frosted-glass
    // specular gradient so pill capsules never look like flat grey boxes.
    if (tier == DeviceRenderTier.lite) {
      return DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: widget.isDark
                ? [
                    const Color(0xFF282E3D).withValues(alpha: 0.82),
                    const Color(0xFF171B26).withValues(alpha: 0.86),
                    const Color(0xFF1F2533).withValues(alpha: 0.80),
                  ]
                : [
                    Colors.white.withValues(alpha: 0.90),
                    const Color(0xFFF1F5FA).withValues(alpha: 0.84),
                    Colors.white.withValues(alpha: 0.88),
                  ],
          ),
        ),
        child: widget.child,
      );
    }
    // Pause GLSL shader ONLY while sliding a page (PageView) or swiping/popping
    // a route (interactive Cupertino swipe-back) so buttons never slice vertically,
    // then restore full real optical glass immediately once settled.
    final pauseForSlide = _isRouteTransitioning || _isHorizontalSliding;
    if (!widget.opticalMode ||
        !LiquidGlassShader.isShaderActive ||
        pauseForSlide) {
      final double maxSigma = tier == DeviceRenderTier.balanced ? 12.0 : 42.0;
      final double rawSigma = pauseForSlide
          ? math.min(widget.blur, 4.0)
          : math.min(widget.blur, maxSigma);
      // Add a subtle specular frosted sheen when running without the Vulkan GLSL
      // refraction shader (e.g. Android 12 OpenGL ES / balanced tier) so pills
      // preserve bright Liquid Glass depth instead of flat grey tint.
      final Widget glassSheenChild = DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: widget.isDark
                ? [
                    Colors.white.withValues(alpha: pauseForSlide ? 0.08 : 0.12),
                    Colors.white.withValues(alpha: 0.03),
                    Colors.black.withValues(alpha: 0.10),
                  ]
                : [
                    Colors.white.withValues(alpha: pauseForSlide ? 0.34 : 0.42),
                    Colors.white.withValues(alpha: 0.18),
                    Colors.white.withValues(alpha: 0.28),
                  ],
          ),
        ),
        child: widget.child,
      );
      if (rawSigma <= 0.05) {
        return glassSheenChild;
      }
      final safeSigma = rawSigma.clamp(0.5, 42.0);
      return BackdropFilter(
        filter: ui.ImageFilter.blur(
          sigmaX: safeSigma,
          sigmaY: safeSigma,
          tileMode: ui.TileMode.clamp,
        ),
        child: glassSheenChild,
      );
    }

    final Widget opticalInnerChild = widget.blur > 0.25
        ? BackdropFilter(
            filter: ui.ImageFilter.blur(
              sigmaX: widget.blur.clamp(0.3, 18.0),
              sigmaY: widget.blur.clamp(0.3, 18.0),
              tileMode: ui.TileMode.clamp,
            ),
            child: widget.child,
          )
        : widget.child;

    return _OpticalGlassBackdropBox(
      key: _renderKey,
      blur: widget.blur,
      screenLogicalSize: MediaQuery.sizeOf(context),
      cornerRadiusDp: widget.cornerRadiusDp,
      isDark: widget.isDark,
      tintColor: widget.tintColor,
      refractDp: widget.refractDp,
      chromaticDp: widget.chromaticDp,
      zoom: widget.zoom,
      bevelDp: widget.bevelDp,
      child: opticalInnerChild,
    );
  }
}

class _OpticalGlassBackdropBox extends SingleChildRenderObjectWidget {
  final double blur;
  final Size screenLogicalSize;
  final double cornerRadiusDp;
  final bool isDark;
  final Color tintColor;
  final double refractDp;
  final double chromaticDp;
  final double zoom;
  final double bevelDp;

  const _OpticalGlassBackdropBox({
    super.key,
    required super.child,
    required this.blur,
    required this.screenLogicalSize,
    required this.cornerRadiusDp,
    required this.isDark,
    required this.tintColor,
    required this.refractDp,
    required this.chromaticDp,
    required this.zoom,
    required this.bevelDp,
  });

  @override
  _RenderOpticalGlassBackdrop createRenderObject(BuildContext context) {
    return _RenderOpticalGlassBackdrop(
      blur: blur,
      screenLogicalSize: screenLogicalSize,
      cornerRadiusDp: cornerRadiusDp,
      isDark: isDark,
      tintColor: tintColor,
      refractDp: refractDp,
      chromaticDp: chromaticDp,
      zoom: zoom,
      bevelDp: bevelDp,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderOpticalGlassBackdrop renderObject,
  ) {
    renderObject
      ..blur = blur
      ..screenLogicalSize = screenLogicalSize
      ..cornerRadiusDp = cornerRadiusDp
      ..isDark = isDark
      ..tintColor = tintColor
      ..refractDp = refractDp
      ..chromaticDp = chromaticDp
      ..zoom = zoom
      ..bevelDp = bevelDp;
  }
}

class _RenderOpticalGlassBackdrop extends RenderProxyBox {
  double _blur;
  Size _screenLogicalSize;
  double _cornerRadiusDp;
  bool _isDark;
  Color _tintColor;
  double _refractDp;
  double _chromaticDp;
  double _zoom;
  double _bevelDp;

  _RenderOpticalGlassBackdrop({
    required double blur,
    required Size screenLogicalSize,
    required double cornerRadiusDp,
    required bool isDark,
    required Color tintColor,
    required double refractDp,
    required double chromaticDp,
    required double zoom,
    required double bevelDp,
  })  : _blur = blur,
        _screenLogicalSize = screenLogicalSize,
        _cornerRadiusDp = cornerRadiusDp,
        _isDark = isDark,
        _tintColor = tintColor,
        _refractDp = refractDp,
        _chromaticDp = chromaticDp,
        _zoom = zoom,
        _bevelDp = bevelDp;

  set blur(double v) {
    if (_blur == v) return;
    _blur = v;
    markNeedsPaint();
  }

  set screenLogicalSize(Size v) {
    if (_screenLogicalSize == v) return;
    _screenLogicalSize = v;
    markNeedsPaint();
  }

  set cornerRadiusDp(double v) {
    if (_cornerRadiusDp == v) return;
    _cornerRadiusDp = v;
    markNeedsPaint();
  }

  set isDark(bool v) {
    if (_isDark == v) return;
    _isDark = v;
    _lastPaintedBounds = null;
    markNeedsPaint();
  }

  set tintColor(Color v) {
    if (_tintColor == v) return;
    _tintColor = v;
    markNeedsPaint();
  }

  set refractDp(double v) {
    if (_refractDp == v) return;
    _refractDp = v;
    markNeedsPaint();
  }

  set chromaticDp(double v) {
    if (_chromaticDp == v) return;
    _chromaticDp = v;
    markNeedsPaint();
  }

  set zoom(double v) {
    if (_zoom == v) return;
    _zoom = v;
    markNeedsPaint();
  }

  set bevelDp(double v) {
    if (_bevelDp == v) return;
    _bevelDp = v;
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => true;

  Rect? _lastPaintedBounds;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (size.isEmpty || size.width < 2.0 || size.height < 2.0) {
      super.paint(context, offset);
      return;
    }

    Rect? logicalBounds;
    try {
      final topLeft = localToGlobal(Offset.zero);
      final bottomRight = localToGlobal(Offset(size.width, size.height));
      final left = math.min(topLeft.dx, bottomRight.dx);
      final top = math.min(topLeft.dy, bottomRight.dy);
      final w = (bottomRight.dx - topLeft.dx).abs();
      final h = (bottomRight.dy - topLeft.dy).abs();
      if (w > 2.0 && h > 2.0 && left.isFinite && top.isFinite) {
        logicalBounds = Rect.fromLTWH(left, top, w, h);
      }
    } catch (_) {}

    // If bounds just became valid or shifted (e.g. after initial layout or
    // scroll settle), schedule one clean post-frame repaint so idle/resting
    // buttons never remain stuck without active optical glass.
    if (logicalBounds != null &&
        (_lastPaintedBounds == null ||
            (logicalBounds.left - _lastPaintedBounds!.left).abs() > 0.5 ||
            (logicalBounds.top - _lastPaintedBounds!.top).abs() > 0.5 ||
            (logicalBounds.width - _lastPaintedBounds!.width).abs() > 0.5 ||
            (logicalBounds.height - _lastPaintedBounds!.height).abs() > 0.5)) {
      _lastPaintedBounds = logicalBounds;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (attached) markNeedsPaint();
      });
    }

    final filter = LiquidGlassShader.buildFilter(
      blur: _blur,
      screenLogicalSize: _screenLogicalSize,
      cornerRadiusDp: _cornerRadiusDp,
      isDark: _isDark,
      tintColor: _tintColor,
      opticalMode: true,
      widgetLogicalBounds: logicalBounds,
      refractDp: _refractDp,
      chromaticDp: _chromaticDp,
      zoom: _zoom,
      bevelDp: _bevelDp,
    );

    // Push a fresh BackdropFilterLayer so Impeller always composites the
    // live GLSL optical glass shader even on resting/idle buttons.
    final backdropLayer = BackdropFilterLayer(
      filter: filter,
      blendMode: BlendMode.srcOver,
    );
    layer = backdropLayer;
    context.pushLayer(backdropLayer, super.paint, offset);
  }
}

/// Universal tactile spring jelly & optical glow pressable wrapper respecting Reduce Motion.
class LiquidPressable extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double pressedScale;
  final Duration duration;
  final bool enableHaptic;
  final HitTestBehavior behavior;
  final BorderRadius? borderRadius;
  final Color? glowColor;
  final Color? innerObjectColor;
  final double ambientEmission;
  final bool receiveNeighborGlow;
  final double jellyStrength;

  const LiquidPressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.pressedScale = 0.955,
    this.duration = const Duration(milliseconds: 160),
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
  Widget build(BuildContext context) {
    return LiquidOpticalSurface(
      onTap: onTap,
      onLongPress: onLongPress,
      pressedScale: pressedScale,
      duration: duration,
      enableHaptic: enableHaptic,
      behavior: behavior,
      borderRadius: borderRadius,
      glowColor: glowColor,
      innerObjectColor: innerObjectColor,
      ambientEmission: ambientEmission,
      receiveNeighborGlow: receiveNeighborGlow,
      jellyStrength: jellyStrength,
      child: child,
    );
  }
}

/// Custom specular optical rim painter giving curved liquid glass a 3D light catch
/// across top-left and bottom-right edges in both Dark and Light modes.
class _LiquidGlassRimPainter extends CustomPainter {
  final BorderRadius borderRadius;
  final bool isDark;
  final bool isCircular;
  final bool opticalMode;

  const _LiquidGlassRimPainter({
    required this.borderRadius,
    required this.isDark,
    required this.isCircular,
    this.opticalMode = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final RRect rrect = isCircular
        ? RRect.fromRectAndRadius(
            rect.deflate(0.5),
            Radius.circular(math.min(size.width, size.height) * 0.5),
          )
        : borderRadius.toRRect(rect.deflate(0.5));

    // Ultra-delicate outer hairline in Light mode (never a thick dark ring)
    if (!isDark) {
      final outerPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.5
        ..color = const Color(0xFF0F172A).withValues(alpha: 0.045);
      canvas.drawRRect(rrect, outerPaint);
    }

    // Physical curved-glass crystal bevel catchlight (balanced in Light & Dark modes
    // so Light Mode capsules floating over dark/black content never show a glaring white ring)
    if (opticalMode) {
      final innerBevelPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          stops: const [0.0, 0.28, 0.62, 1.0],
          colors: isDark
              ? [
                  Colors.white.withValues(alpha: 0.18),
                  Colors.white.withValues(alpha: 0.03),
                  Colors.transparent,
                  Colors.white.withValues(alpha: 0.12),
                ]
              : [
                  Colors.white.withValues(alpha: 0.24),
                  Colors.white.withValues(alpha: 0.06),
                  Colors.transparent,
                  Colors.white.withValues(alpha: 0.16),
                ],
        ).createShader(rect);
      canvas.drawRRect(rrect.deflate(1.2), innerBevelPaint);
    }

    // Crisp outer glass edge catchlight (restrained alpha so it adapts over dark or light backdrops)
    final innerRRect = rrect.deflate(isDark ? 0.35 : 0.5);
    final rimColors = opticalMode
        ? (isDark
            ? [
                Colors.white.withValues(alpha: 0.48),
                Colors.white.withValues(alpha: 0.14),
                Colors.white.withValues(alpha: 0.04),
                Colors.white.withValues(alpha: 0.30),
              ]
            : [
                Colors.white.withValues(alpha: 0.50),
                Colors.white.withValues(alpha: 0.16),
                Colors.white.withValues(alpha: 0.06),
                Colors.white.withValues(alpha: 0.32),
              ])
        : (isDark
            ? [
                Colors.white.withValues(alpha: 0.26),
                Colors.white.withValues(alpha: 0.06),
                Colors.white.withValues(alpha: 0.03),
                Colors.white.withValues(alpha: 0.14),
              ]
            : [
                Colors.white.withValues(alpha: 0.45),
                Colors.white.withValues(alpha: 0.14),
                Colors.white.withValues(alpha: 0.06),
                Colors.white.withValues(alpha: 0.28),
              ]);

    final specPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = opticalMode ? 1.15 : 0.9
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        stops: const [0.0, 0.38, 0.68, 1.0],
        colors: rimColors,
      ).createShader(rect);

    canvas.drawRRect(innerRRect, specPaint);
  }

  @override
  bool shouldRepaint(covariant _LiquidGlassRimPainter oldDelegate) {
    return oldDelegate.isDark != isDark ||
        oldDelegate.borderRadius != borderRadius ||
        oldDelegate.isCircular != isCircular ||
        oldDelegate.opticalMode != opticalMode;
  }
}

/// Real Optical Fluid Liquid Glass Surface powered by Impeller GLSL shader + dual-mode adaptation.
/// Adapts translucency, specular rim, and text contrast smoothly for both Dark & Light themes.
class LiquidGlass extends StatelessWidget {
  final Widget child;
  final double blur;
  final double opacity;
  final BorderRadiusGeometry borderRadius;
  final EdgeInsetsGeometry padding;
  final Border? border;
  final VoidCallback? onTap;
  final bool enableJellyFeedback;
  final bool shimmer;
  final Color? tintColor;
  final List<BoxShadow>? customShadows;
  final int materialLevel; // 1: Floating, 2: Elevated, 3: Overlay, 4: Solid
  final double refractStrength;
  final double chromaticStrength;
  final bool isCircular;
  final Color? glowColor;
  final Color? innerObjectColor;
  final double ambientEmission;
  final bool receiveNeighborGlow;

  const LiquidGlass({
    super.key,
    required this.child,
    this.blur = 16.0,
    this.opacity = 0.08,
    this.borderRadius = const BorderRadius.all(Radius.circular(22.0)),
    this.padding = const EdgeInsets.all(12.0),
    this.border,
    this.onTap,
    this.enableJellyFeedback = true,
    this.shimmer = false,
    this.tintColor,
    this.customShadows,
    this.materialLevel = 1,
    this.refractStrength = 8.0,
    this.chromaticStrength = 0.55,
    this.isCircular = false,
    this.glowColor,
    this.innerObjectColor,
    this.ambientEmission = 0.0,
    this.receiveNeighborGlow = true,
  });

  static bool _isVibrantTint(Color? c) {
    if (c == null) return false;
    final hsl = HSLColor.fromColor(c);
    return hsl.saturation >= 0.35 && hsl.lightness >= 0.18 && hsl.lightness <= 0.85;
  }

  BorderRadius _resolveBorderRadius(TextDirection direction) {
    if (isCircular) return BorderRadius.circular(999);
    if (borderRadius is BorderRadius) return borderRadius as BorderRadius;
    return borderRadius.resolve(direction);
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final isDark = palette.isDark;
    final resolvedRadius = _resolveBorderRadius(Directionality.of(context));

    bool useRealOpticalGlass = false;
    double blurFactor = 1.0;
    try {
      final appearance = context.watch<AppearanceService>();
      useRealOpticalGlass = appearance.realLiquidGlass;
      blurFactor = appearance.liquidGlassBlur;
    } catch (_) {}

    // Crystal-clear glass when Optical Glass is enabled, or frosted glass in standard mode.
    double baseBlur = useRealOpticalGlass
        ? 2.2
        : blur.clamp(8.0, 14.0);
    double tintAlpha = useRealOpticalGlass
        ? (isDark ? 0.05 : 0.08)
        : (isDark ? 0.14 : 0.24);
    if (materialLevel == 2) {
      baseBlur = useRealOpticalGlass
          ? 3.0
          : math.max(blur * 0.85, 10.0).clamp(10.0, 15.0);
      tintAlpha = useRealOpticalGlass
          ? (isDark ? 0.07 : 0.11)
          : (isDark ? 0.20 : 0.34);
    } else if (materialLevel == 3) {
      baseBlur = useRealOpticalGlass
          ? 4.0
          : math.max(blur * 0.9, 12.0).clamp(12.0, 17.0);
      tintAlpha = useRealOpticalGlass
          ? (isDark ? 0.10 : 0.15)
          : (isDark ? 0.28 : 0.44);
    } else if (materialLevel == 4) {
      baseBlur = 0.0;
    }

    final double effectiveBlur = (baseBlur * blurFactor).clamp(0.0, 26.0);
    final bool solidFallback = materialLevel == 4 || blur <= 0;

    Widget glassBody;

    if (solidFallback) {
      glassBody = Container(
        padding: padding,
        decoration: BoxDecoration(
          color: palette.primarySurface,
          borderRadius: resolvedRadius,
          border: border ??
              Border.all(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.08)
                    : Colors.black.withValues(alpha: 0.07),
                width: 1.0,
              ),
          boxShadow: customShadows,
        ),
        child: child,
      );
    } else {
      final bool opticalShaderActive =
          useRealOpticalGlass && LiquidGlassShader.isShaderActive;
      final dpr = MediaQuery.devicePixelRatioOf(context);
      final cornerRadiusDp = isCircular
          ? 999.0
          : math.max(resolvedRadius.topLeft.x, resolvedRadius.topRight.x);

      final baseTint = tintColor ??
          (isDark
              ? const Color(0xFF151926).withValues(alpha: tintAlpha)
              : const Color(0xFFFFFFFF).withValues(alpha: tintAlpha));

      // When optical shader is active, tint is blended inside the GPU shader so
      // refraction & convex zoom remain crystal clear instead of muddy.
      final shaderTint = opticalShaderActive
          ? (tintColor != null
              ? tintColor!.withValues(alpha: (tintColor!.a * 0.42).clamp(0.04, 0.48))
              : (isDark
                  ? const Color(0xFF121622).withValues(alpha: 0.06)
                  : const Color(0xFFFFFFFF).withValues(alpha: 0.10)))
          : baseTint;

      final sheenColors = opticalShaderActive
          ? (isDark
              ? [
                  Colors.white.withValues(alpha: 0.05),
                  Colors.transparent,
                  Colors.black.withValues(alpha: 0.04),
                ]
              : [
                  Colors.white.withValues(alpha: 0.18),
                  Colors.transparent,
                  const Color(0xFFE8EEF8).withValues(alpha: 0.05),
                ])
          : (isDark
              ? [
                  Colors.white.withValues(alpha: 0.09),
                  Colors.white.withValues(alpha: 0.015),
                  Colors.black.withValues(alpha: 0.06),
                ]
              : [
                  Colors.white.withValues(alpha: 0.32),
                  Colors.white.withValues(alpha: 0.05),
                  const Color(0xFFE8EEF8).withValues(alpha: 0.10),
                ]);

      final clipWidget = Stack(
        fit: StackFit.passthrough,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: opticalShaderActive ? Colors.transparent : baseTint,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                stops: const [0.0, 0.45, 1.0],
                colors: sheenColors,
              ),
            ),
            child: Padding(
              padding: padding,
              child: child,
            ),
          ),
          if (border == null)
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _LiquidGlassRimPainter(
                    borderRadius: resolvedRadius,
                    isDark: isDark,
                    isCircular: isCircular,
                    opticalMode: useRealOpticalGlass,
                  ),
                ),
              ),
            )
          else
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: resolvedRadius,
                    border: border,
                  ),
                ),
              ),
            ),
        ],
      );

      final Widget backdropChild = OpticalGlassBackdrop(
        blur: effectiveBlur,
        dpr: dpr,
        cornerRadiusDp: cornerRadiusDp,
        isDark: isDark,
        tintColor: shaderTint,
        opticalMode: useRealOpticalGlass,
        refractDp: math.max(refractStrength * 1.45, LiquidGlassShader.opticalRefract),
        chromaticDp: math.max(chromaticStrength * 2.0, LiquidGlassShader.opticalChromatic),
        zoom: LiquidGlassShader.opticalZoom,
        bevelDp: LiquidGlassShader.opticalBevel,
        child: clipWidget,
      );

      glassBody = Container(
        decoration: BoxDecoration(
          borderRadius: resolvedRadius,
          boxShadow: customShadows ??
              [
                BoxShadow(
                  color: (isDark
                          ? Colors.black
                          : const Color(0xFF0F172A))
                      .withValues(alpha: isDark ? 0.36 : 0.085),
                  blurRadius: 24,
                  spreadRadius: -4,
                  offset: const Offset(0, 8),
                ),
              ],
        ),
        child: isCircular
            ? ClipOval(
                clipBehavior: Clip.antiAlias,
                child: backdropChild,
              )
            : ClipRRect(
                borderRadius: resolvedRadius,
                clipBehavior: Clip.antiAlias,
                child: backdropChild,
              ),
      );
    }

    final resolvedGlow = glowColor ??
        innerObjectColor ??
        (_isVibrantTint(tintColor) ? tintColor!.withValues(alpha: 1.0) : null);
    final resolvedRestEmission = ambientEmission > 0
        ? ambientEmission
        : (_isVibrantTint(tintColor) ? 0.22 : 0.0);

    if (onTap != null ||
        receiveNeighborGlow ||
        innerObjectColor != null ||
        resolvedRestEmission > 0) {
      return LiquidOpticalSurface(
        onTap: onTap,
        enableHaptic: enableJellyFeedback,
        pressedScale: 0.95,
        borderRadius: resolvedRadius,
        glowColor: resolvedGlow,
        innerObjectColor: innerObjectColor,
        ambientEmission: resolvedRestEmission,
        receiveNeighborGlow: receiveNeighborGlow,
        child: glassBody,
      );
    }

    return glassBody;
  }
}

/// Circular Fluid Liquid Glass action button (top-bar Search / + / Wrench / Back / Close).
class LiquidGlassCircleButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double size;
  final double iconSize;
  final Color? iconColor;
  final Color? tintColor;
  final bool highContrastOnMedia;

  const LiquidGlassCircleButton({
    super.key,
    required this.icon,
    this.onTap,
    this.onLongPress,
    this.size = 38,
    this.iconSize = 18,
    this.iconColor,
    this.tintColor,
    this.highContrastOnMedia = false,
  });

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final isDark = palette.isDark;
    final resolvedIconColor = iconColor ??
        (highContrastOnMedia ? Colors.white : palette.primaryText);
    final resolvedTint = tintColor ??
        (highContrastOnMedia
            ? Colors.black.withValues(alpha: 0.44)
            : (isDark
                ? const Color(0xFF1A1F2E).withValues(alpha: 0.50)
                : Colors.white.withValues(alpha: 0.64)));

    final buttonCore = SizedBox(
      width: size,
      height: size,
      child: LiquidGlass(
        isCircular: true,
        borderRadius: BorderRadius.circular(size),
        blur: 20,
        refractStrength: 10.5,
        chromaticStrength: 1.4,
        tintColor: resolvedTint,
        glowColor: iconColor ?? tintColor,
        innerObjectColor: (iconColor != null &&
                HSLColor.fromColor(iconColor!).saturation > 0.35)
            ? iconColor
            : null,
        receiveNeighborGlow: onTap == null && onLongPress == null,
        padding: EdgeInsets.zero,
        customShadows: [
          BoxShadow(
            color: (isDark || highContrastOnMedia
                    ? Colors.black
                    : const Color(0xFF64748B))
                .withValues(alpha: isDark || highContrastOnMedia ? 0.30 : 0.07),
            blurRadius: isDark || highContrastOnMedia ? 14 : 10,
            spreadRadius: -3,
            offset: Offset(0, isDark || highContrastOnMedia ? 5 : 3),
          ),
        ],
        child: Center(
          child: Icon(
            icon,
            color: resolvedIconColor,
            size: iconSize,
          ),
        ),
      ),
    );

    if (onTap == null && onLongPress == null) return buttonCore;
    return LiquidPressable(
      onTap: onTap,
      onLongPress: onLongPress,
      pressedScale: 0.90,
      borderRadius: BorderRadius.circular(size),
      glowColor: iconColor ?? tintColor ?? palette.primaryAccent,
      innerObjectColor: (iconColor != null &&
              HSLColor.fromColor(iconColor!).saturation > 0.35)
          ? iconColor
          : null,
      child: buttonCore,
    );
  }
}

/// Optical Fluid Liquid Glass capsule filter/choice pill (adapts to Dark & Light mode).
class LiquidGlassPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final EdgeInsetsGeometry padding;

  const LiquidGlassPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
  });

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final isDark = palette.isDark;
    final accent = palette.primaryAccent;
    final isDefaultNeutralAccent =
        accent == AppPalette.dark.primaryAccent ||
            accent == AppPalette.light.primaryAccent;

    final Color pillTint;
    final Color textColor;
    if (selected) {
      if (isDark) {
        pillTint = isDefaultNeutralAccent
            ? Colors.white.withValues(alpha: 0.86)
            : accent.withValues(alpha: 0.78);
        textColor = isDefaultNeutralAccent ? const Color(0xFF0A0B0F) : Colors.white;
      } else {
        pillTint = isDefaultNeutralAccent
            ? const Color(0xFF141824).withValues(alpha: 0.82)
            : accent.withValues(alpha: 0.84);
        textColor = Colors.white;
      }
    } else {
      pillTint = isDark
          ? const Color(0xFF181D2B).withValues(alpha: 0.48)
          : Colors.white.withValues(alpha: 0.62);
      textColor = palette.primaryText;
    }

    return LiquidPressable(
      onTap: onTap,
      pressedScale: 0.94,
      borderRadius: BorderRadius.circular(999),
      glowColor: selected
          ? (isDefaultNeutralAccent ? const Color(0xFF93C5FD) : accent)
          : accent,
      ambientEmission: (selected && !isDefaultNeutralAccent) ? 0.22 : 0.0,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 160),
        opacity: 1.0,
        child: LiquidGlass(
          borderRadius: BorderRadius.circular(999),
          blur: selected ? 24 : 18,
          refractStrength: selected ? 14.0 : 10.0,
          chromaticStrength: selected ? 1.8 : 1.2,
          tintColor: pillTint,
          receiveNeighborGlow: false,
          padding: padding,
          customShadows: selected
              ? [
                  BoxShadow(
                    color: (isDefaultNeutralAccent
                            ? (isDark ? Colors.white : const Color(0xFF0F172A))
                            : accent)
                        .withValues(alpha: isDark ? 0.18 : 0.20),
                    blurRadius: 16,
                    spreadRadius: -3,
                    offset: const Offset(0, 6),
                  ),
                ]
              : [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.24 : 0.06),
                    blurRadius: 12,
                    spreadRadius: -3,
                    offset: const Offset(0, 4),
                  ),
                ],
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 14, color: textColor),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  color: textColor,
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  letterSpacing: -0.1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Menu item model for anchored Fluid Liquid Glass floating menus.
class LiquidGlassPopupItem<T> {
  final T value;
  final String label;
  final IconData? icon;
  final bool isDestructive;
  final bool dividerBefore;
  final Widget? trailing;

  const LiquidGlassPopupItem({
    required this.value,
    required this.label,
    this.icon,
    this.isDestructive = false,
    this.dividerBefore = false,
    this.trailing,
  });
}

/// Displays an anchored optical Fluid Liquid Glass floating menu near [globalPosition]
/// (or a trigger [RenderBox] rect), clamped cleanly inside safe screen bounds.
Future<T?> showLiquidGlassPopupMenu<T>(
  BuildContext context, {
  Offset? globalPosition,
  Rect? anchorRect,
  required List<LiquidGlassPopupItem<T>> items,
  double maxWidth = 228,
}) {
  if (items.isEmpty) return Future.value(null);

  final media = MediaQuery.of(context);
  final screenW = media.size.width;
  final screenH = media.size.height;
  final safeTop = media.padding.top + 8;
  final safeBottom = media.padding.bottom + 12;

  final estimatedHeight = items.length * 46.0 +
      items.where((i) => i.dividerBefore).length * 9.0 +
      16.0;

  double left;
  double top;

  final Offset anchorCenter;
  if (anchorRect != null) {
    anchorCenter = anchorRect.center;
    left = anchorRect.right - maxWidth;
    if (left < 12) {
      left = anchorRect.left;
    }
    if (left + maxWidth > screenW - 12) {
      left = screenW - maxWidth - 12;
    }
    top = anchorRect.bottom + 6;
    if (top + estimatedHeight > screenH - safeBottom) {
      top = math.max(safeTop, anchorRect.top - estimatedHeight - 6);
    }
  } else {
    final pos = globalPosition ?? Offset(screenW - 24, safeTop + 44);
    anchorCenter = pos;
    left = pos.dx - maxWidth + 28;
    if (left < 12) {
      left = pos.dx;
    }
    if (left + maxWidth > screenW - 12) {
      left = screenW - maxWidth - 12;
    }
    top = pos.dy + 6;
    if (top + estimatedHeight > screenH - safeBottom) {
      top = math.max(safeTop, pos.dy - estimatedHeight - 6);
    }
  }
  top = top.clamp(safeTop, math.max(safeTop, screenH - safeBottom - 80));

  final Rect startRect;
  if (anchorRect != null) {
    startRect = anchorRect;
  } else {
    final pos = globalPosition ?? Offset(screenW - 24, safeTop + 44);
    startRect = Rect.fromCenter(center: pos, width: 38, height: 38);
  }
  final double finalHeight = math.min(
    estimatedHeight,
    math.max(96.0, screenH - safeTop - safeBottom),
  );
  final Rect endRect = Rect.fromLTWH(left, top, maxWidth, finalHeight);
  final double minScaleX = (startRect.width / maxWidth).clamp(0.14, 0.35);
  final double minScaleY = (startRect.height / finalHeight).clamp(0.14, 0.35);
  final Offset deltaCenter = startRect.center - endRect.center;

  HapticFeedback.lightImpact();

  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close menu',
    barrierColor: Colors.black.withValues(alpha: 0.14),
    transitionDuration: const Duration(milliseconds: 440),
    pageBuilder: (ctx, anim, __) {
      final palette = AppPalette.of(ctx);
      final isDark = palette.isDark;
      final dividerColor = isDark
          ? Colors.white.withValues(alpha: 0.10)
          : const Color(0xFF0F172A).withValues(alpha: 0.08);

      // Fixed-size LiquidGlass menu (ZERO per-frame RenderBox relayout -> true 120fps silky smooth!).
      final Widget staticGlassMenu = Material(
        color: Colors.transparent,
        child: SizedBox(
          width: maxWidth,
          height: finalHeight,
          child: LiquidGlass(
            materialLevel: 3,
            blur: 30,
            refractStrength: 16.0,
            chromaticStrength: 2.0,
            borderRadius: BorderRadius.circular(22),
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (int i = 0; i < items.length; i++) ...[
                    if (items[i].dividerBefore && i > 0)
                      Divider(
                        height: 9,
                        thickness: 0.6,
                        indent: 14,
                        endIndent: 14,
                        color: dividerColor,
                      )
                    else if (i > 0)
                      Divider(
                        height: 0.6,
                        thickness: 0.5,
                        indent: 14,
                        endIndent: 14,
                        color: dividerColor.withValues(alpha: 0.65),
                      ),
                    InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        Navigator.of(ctx).pop(items[i].value);
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                        child: Row(
                          children: [
                            if (items[i].icon != null) ...[
                              Icon(
                                items[i].icon,
                                size: 16,
                                color: items[i].isDestructive
                                    ? AppSemanticColors.error
                                    : palette.primaryText,
                              ),
                              const SizedBox(width: 11),
                            ],
                            Expanded(
                              child: Text(
                                items[i].label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: items[i].isDestructive
                                      ? AppSemanticColors.error
                                      : palette.primaryText,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            if (items[i].trailing != null) ...[
                              const SizedBox(width: 8),
                              items[i].trailing!,
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );

      return Stack(
        children: [
          Positioned(
            left: left,
            top: top,
            width: maxWidth,
            height: finalHeight,
            child: AnimatedBuilder(
              animation: anim,
              child: staticGlassMenu,
              builder: (_, child) {
                final double t = anim.value.clamp(0.0, 1.0);
                // Real damped physical liquid spring:
                // 1 - e^(-6.8*t) * (cos(9.2*t) + 0.25*sin(9.2*t))
                // Pure GPU compositor transform (zero relayout stutter even at 120fps slow-mo!)
                final double decay = math.exp(-6.8 * t);
                final double spring = t >= 0.999
                    ? 1.0
                    : (1.0 -
                        decay *
                            (math.cos(9.2 * t) + 0.25 * math.sin(9.2 * t)));
                // Subtle out-of-phase liquid surface-tension jelly wave
                final double jelly =
                    math.sin(t * math.pi * 2.2) * (1.0 - t) * (1.0 - t) * 0.055;
                final double sx =
                    (minScaleX + (1.0 - minScaleX) * spring + jelly)
                        .clamp(0.10, 1.07);
                final double sy =
                    (minScaleY + (1.0 - minScaleY) * spring - jelly * 1.15)
                        .clamp(0.10, 1.08);

                // Smoothly translate from exact trigger button center -> final menu center
                final double posT = Curves.easeOutCubic.transform(t);
                final double tx = deltaCenter.dx * (1.0 - posT);
                final double ty = deltaCenter.dy * (1.0 - posT);
                final double opacity =
                    Curves.easeOut.transform((t / 0.22).clamp(0.0, 1.0));

                return Transform.translate(
                  offset: Offset(tx, ty),
                  child: Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.diagonal3Values(sx, sy, 1.0),
                    child: Opacity(
                      opacity: opacity,
                      child: child,
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      );
    },
    transitionBuilder: (_, __, ___, child) => child,
  );
}

/// Anchored Fluid Liquid Glass menu trigger button replacing standard Material PopupMenuButton.
class LiquidGlassPopupButton<T> extends StatelessWidget {
  final List<LiquidGlassPopupItem<T>> Function(BuildContext context) itemBuilder;
  final ValueChanged<T> onSelected;
  final Widget? child;
  final IconData icon;
  final double iconSize;
  final double maxWidth;
  final bool useCircleGlass;
  final double circleSize;

  const LiquidGlassPopupButton({
    super.key,
    required this.itemBuilder,
    required this.onSelected,
    this.child,
    this.icon = CupertinoIcons.ellipsis_vertical,
    this.iconSize = 19,
    this.maxWidth = 228,
    this.useCircleGlass = false,
    this.circleSize = 36,
  });

  Future<void> _openMenu(BuildContext context) async {
    final renderBox = context.findRenderObject() as RenderBox?;
    Rect? rect;
    if (renderBox != null && renderBox.hasSize) {
      final offset = renderBox.localToGlobal(Offset.zero);
      rect = offset & renderBox.size;
    }
    final selected = await showLiquidGlassPopupMenu<T>(
      context,
      anchorRect: rect,
      items: itemBuilder(context),
      maxWidth: maxWidth,
    );
    if (selected != null) {
      onSelected(selected);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    if (useCircleGlass) {
      return LiquidGlassCircleButton(
        icon: icon,
        iconSize: iconSize,
        size: circleSize,
        onTap: () => _openMenu(context),
      );
    }
    return Builder(
      builder: (btnCtx) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _openMenu(btnCtx),
        child: child ??
            Padding(
              padding: const EdgeInsets.all(8),
              child: Icon(
                icon,
                color: palette.primaryText,
                size: iconSize,
              ),
            ),
      ),
    );
  }
}

/// Reusable GlassCard
class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final BorderRadiusGeometry borderRadius;
  final VoidCallback? onTap;
  final double blur;

  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.borderRadius = AppRadius.cardBorder,
    this.onTap,
    this.blur = 22.0,
  });

  @override
  Widget build(BuildContext context) {
    return LiquidGlass(
      blur: blur,
      padding: padding,
      borderRadius: borderRadius,
      onTap: onTap,
      child: child,
    );
  }
}

/// Upgraded StandardCard rendered as genuine Dark/Light adaptive Fluid Liquid Glass.
class StandardCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final BorderRadiusGeometry borderRadius;
  final VoidCallback? onTap;
  final Color? backgroundColor;

  const StandardCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin,
    this.borderRadius = AppRadius.cardBorder,
    this.onTap,
    this.backgroundColor,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tint = backgroundColor?.withValues(alpha: isDark ? 0.56 : 0.68);

    Widget card = LiquidGlass(
      blur: 22.0,
      padding: padding,
      borderRadius: borderRadius,
      tintColor: tint,
      refractStrength: 12.0,
      onTap: onTap,
      child: child,
    );

    if (margin != null) {
      card = Padding(padding: margin!, child: card);
    }
    return card;
  }
}

/// PrimaryButton
class PrimaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool isLoading;
  final bool expand;

  const PrimaryButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.isLoading = false,
    this.expand = false,
  });

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final btn = LiquidPressable(
      onTap: isLoading ? null : onPressed,
      pressedScale: 0.945,
      borderRadius: AppRadius.buttonBorder,
      glowColor: palette.primaryAccent,
      ambientEmission: onPressed == null ? 0.0 : 0.16,
      child: Container(
        constraints: const BoxConstraints(minHeight: AppSpacing.minTouchTarget),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        decoration: BoxDecoration(
          color: onPressed == null
              ? (palette.isDark
                  ? AppSemanticColors.disabledDark
                  : AppSemanticColors.disabledLight)
              : palette.primaryAccent,
          borderRadius: AppRadius.buttonBorder,
          boxShadow: onPressed == null
              ? null
              : [
                  BoxShadow(
                    color: palette.primaryAccent.withValues(alpha: 0.25),
                    blurRadius: 16,
                    spreadRadius: -4,
                    offset: const Offset(0, 6),
                  ),
                ],
        ),
        child: Row(
          mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (isLoading) ...[
              const SizedBox(
                width: 18,
                height: 18,
                child: CupertinoActivityIndicator(color: Colors.white),
              ),
              const SizedBox(width: 10),
            ] else if (icon != null) ...[
              Icon(icon, size: 18, color: Colors.white),
              const SizedBox(width: 8),
            ],
            Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
    return expand ? SizedBox(width: double.infinity, child: btn) : btn;
  }
}

/// SecondaryButton with Fluid Liquid Glass finish
class SecondaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool expand;

  const SecondaryButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.expand = false,
  });

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final btn = LiquidGlass(
      onTap: onPressed,
      blur: 20,
      refractStrength: 10.5,
      borderRadius: AppRadius.buttonBorder,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 24),
        child: Row(
          mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 18, color: palette.primaryText),
              const SizedBox(width: 8),
            ],
            Text(
              label,
              style: TextStyle(
                color: palette.primaryText,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
    return expand ? SizedBox(width: double.infinity, child: btn) : btn;
  }
}

/// DestructiveButton with ruby-tinted Fluid Liquid Glass finish
class DestructiveButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool expand;

  const DestructiveButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.expand = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final btn = LiquidGlass(
      onTap: onPressed,
      blur: 20,
      refractStrength: 10.5,
      borderRadius: AppRadius.buttonBorder,
      tintColor: AppSemanticColors.error.withValues(alpha: isDark ? 0.24 : 0.16),
      glowColor: AppSemanticColors.error,
      innerObjectColor: AppSemanticColors.error,
      ambientEmission: 0.16,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 18, color: AppSemanticColors.error),
            const SizedBox(width: 8),
          ],
          Text(
            label,
            style: const TextStyle(
              color: AppSemanticColors.error,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
    return expand ? SizedBox(width: double.infinity, child: btn) : btn;
  }
}

/// SectionHeader with restrained typography and optional action
class SectionHeader extends StatelessWidget {
  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  const SectionHeader({
    super.key,
    required this.title,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            title.toUpperCase(),
            style: TextStyle(
              color: palette.mutedText,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.7,
            ),
          ),
          if (actionLabel != null && onAction != null)
            LiquidPressable(
              onTap: onAction,
              child: Text(
                actionLabel!,
                style: TextStyle(
                  color: palette.primaryAccent,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// SettingsGroup container upgraded to Fluid Liquid Glass
class SettingsGroup extends StatelessWidget {
  final String? title;
  final List<Widget> children;

  const SettingsGroup({
    super.key,
    this.title,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final spacedChildren = <Widget>[];
    for (int i = 0; i < children.length; i++) {
      spacedChildren.add(children[i]);
      if (i < children.length - 1) {
        spacedChildren.add(
          Divider(
            height: 1,
            thickness: 0.6,
            indent: 52,
            color: palette.isDark
                ? Colors.white.withValues(alpha: 0.08)
                : const Color(0xFF0F172A).withValues(alpha: 0.08),
          ),
        );
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
            child: Text(
              title!.toUpperCase(),
              style: TextStyle(
                color: palette.mutedText,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
              ),
            ),
          ),
        LiquidGlass(
          blur: 22,
          borderRadius: AppRadius.cardBorder,
          padding: EdgeInsets.zero,
          child: Column(children: spacedChildren),
        ),
      ],
    );
  }
}

/// SettingsRow / GlassListRow
class GlassListRow extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool showDivider;

  const GlassListRow({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.showDivider = true,
  });

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return LiquidPressable(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: iconColor.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: iconColor, size: 18),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: palette.primaryText,
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      style: TextStyle(
                        color: palette.secondaryText,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            trailing ??
                Icon(
                  CupertinoIcons.chevron_forward,
                  color: palette.mutedText,
                  size: 16,
                ),
          ],
        ),
      ),
    );
  }
}

/// SearchField wrapped in Fluid Liquid Glass
class SearchField extends StatelessWidget {
  final TextEditingController controller;
  final String hintText;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onClear;
  final bool autofocus;

  const SearchField({
    super.key,
    required this.controller,
    this.hintText = 'Search files, folders, courses...',
    this.onChanged,
    this.onClear,
    this.autofocus = false,
  });

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return SizedBox(
      height: 44,
      child: LiquidGlass(
        blur: 20,
        refractStrength: 10.0,
        borderRadius: BorderRadius.circular(16),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            Icon(CupertinoIcons.search, color: palette.mutedText, size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: controller,
                autofocus: autofocus,
                onChanged: onChanged,
                style: TextStyle(color: palette.primaryText, fontSize: 14),
                decoration: InputDecoration(
                  hintText: hintText,
                  hintStyle: TextStyle(color: palette.mutedText, fontSize: 14),
                  border: InputBorder.none,
                  isDense: true,
                ),
              ),
            ),
            if (controller.text.isNotEmpty)
              GestureDetector(
                onTap: () {
                  controller.clear();
                  onClear?.call();
                  onChanged?.call('');
                },
                child: Icon(
                  CupertinoIcons.xmark_circle_fill,
                  color: palette.mutedText,
                  size: 17,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Pill-shaped filter chip delegating to Fluid Liquid Glass Pill
class FilterPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const FilterPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return LiquidGlassPill(
      label: label,
      selected: selected,
      onTap: onTap,
    );
  }
}

/// Reusable EmptyState widget
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LiquidGlass(
              isCircular: true,
              borderRadius: BorderRadius.circular(68),
              blur: 20,
              padding: const EdgeInsets.all(18),
              child: Icon(icon, color: palette.mutedText, size: 30),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: AppTypography.headingMedium(palette.primaryText),
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: AppTypography.bodyMedium(palette.secondaryText),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 20),
              PrimaryButton(
                label: actionLabel!,
                onPressed: onAction,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Reusable ErrorState widget
class ErrorState extends StatelessWidget {
  final String title;
  final String message;
  final VoidCallback? onRetry;

  const ErrorState({
    super.key,
    this.title = 'Unable to Load Content',
    required this.message,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LiquidGlass(
              isCircular: true,
              borderRadius: BorderRadius.circular(60),
              blur: 18,
              tintColor: AppSemanticColors.error.withValues(alpha: 0.16),
              padding: const EdgeInsets.all(16),
              child: const Icon(
                CupertinoIcons.exclamationmark_triangle_fill,
                color: AppSemanticColors.error,
                size: 28,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: AppTypography.headingMedium(palette.primaryText),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: AppTypography.bodyMedium(palette.secondaryText),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 18),
              SecondaryButton(
                label: 'Retry',
                icon: CupertinoIcons.refresh,
                onPressed: onRetry,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
