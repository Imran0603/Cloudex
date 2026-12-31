import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../models/song_profile.dart';
import '../services/device_performance_service.dart';

/// Authentic Real-Cover Low-Resolution Fluid Blur Backdrop (Apple Music Style).
///
/// Visual & Thermal design:
/// - Decodes the REAL album cover ONCE per song at tiny 64x64 resolution
///   (zero per-frame decoding, cached via zero-copy ui.Image.clone()).
/// - Paints 3 slowly counter-drifting, breathing layers of the REAL cover art
///   onto a tiny 72x128 micro-canvas (100% faithful cover colors, natural tone
///   distribution & organic color mixing; zero synthetic ovals).
/// - Applies ImageFilter.blur(sigma: 10.5) ONLY to that 9,216-pixel micro-buffer
///   (~280x fewer pixels than full-screen blur), then upscales to full screen
///   via free GPU bilinear filtering (FittedBox).
/// - Throttled to ~24 FPS at a calm, slow drift pace (0.34 rad/s) and freezes
///   at 0 FPS when paused or app is backgrounded so the phone stays cool.
class AmbientAppleMusicBackdrop extends StatefulWidget {
  final SongProfile? profile;
  final bool isPlaying;
  final double blurSigma;

  const AmbientAppleMusicBackdrop({
    super.key,
    required this.profile,
    this.isPlaying = true,
    this.blurSigma = 75.0,
  });

  /// Preserved for palette diagnostics and unit tests.
  @visibleForTesting
  static List<Color> extractFullAlbumPalette(Uint8List rgbaBytes) {
    if (rgbaBytes.length < 4) return const [];

    final hueBuckets = <int, List<double>>{};
    final neutralAcc = <double>[0, 0, 0, 0];
    double chromaticWeightTotal = 0.0;

    for (var i = 0; i + 3 < rgbaBytes.length; i += 4) {
      final a = rgbaBytes[i + 3];
      if (a < 140) continue;
      final r = rgbaBytes[i];
      final g = rgbaBytes[i + 1];
      final b = rgbaBytes[i + 2];

      final maxC = math.max(r, math.max(g, b));
      final minC = math.min(r, math.min(g, b));
      final delta = maxC - minC;

      if (maxC < 18 || (minC > 246 && delta < 12)) continue;

      if (delta < 24) {
        neutralAcc[0] += r;
        neutralAcc[1] += g;
        neutralAcc[2] += b;
        neutralAcc[3] += 1;
        continue;
      }

      final hsl = HSLColor.fromColor(Color.fromARGB(255, r, g, b));
      if (hsl.saturation < 0.14) {
        neutralAcc[0] += r;
        neutralAcc[1] += g;
        neutralAcc[2] += b;
        neutralAcc[3] += 1;
        continue;
      }

      final sector = ((hsl.hue % 360) ~/ 30).clamp(0, 11);
      final satWeight = 0.45 + hsl.saturation * 1.45;
      final lumWeight =
          (1.0 - (hsl.lightness - 0.48).abs() * 1.32).clamp(0.25, 1.0);
      final w = satWeight * lumWeight;
      chromaticWeightTotal += w;

      final acc = hueBuckets.putIfAbsent(sector, () => [0, 0, 0, 0]);
      acc[0] += r * w;
      acc[1] += g * w;
      acc[2] += b * w;
      acc[3] += w;
    }

    final isMonochromeCover = neutralAcc[3] > 0 &&
        (hueBuckets.isEmpty ||
            (chromaticWeightTotal < 12.0 &&
                neutralAcc[3] > chromaticWeightTotal * 6.0));
    if (isMonochromeCover) {
      final avgLum = ((neutralAcc[0] + neutralAcc[1] + neutralAcc[2]) /
              (3.0 * neutralAcc[3] * 255.0))
          .clamp(0.18, 0.50);
      final baseSlate = HSLColor.fromAHSL(1.0, 220.0, 0.08, avgLum * 0.72);
      return [
        baseSlate.withLightness((avgLum * 0.68).clamp(0.16, 0.34)).toColor(),
        baseSlate.withLightness((avgLum * 0.90).clamp(0.22, 0.42)).toColor(),
        baseSlate.withLightness((avgLum * 0.52).clamp(0.12, 0.26)).toColor(),
        baseSlate.withLightness((avgLum * 0.80).clamp(0.20, 0.38)).toColor(),
        baseSlate.withLightness((avgLum * 0.44).clamp(0.10, 0.24)).toColor(),
        baseSlate.withLightness((avgLum * 0.96).clamp(0.24, 0.46)).toColor(),
      ];
    }

    final rankedSectors = hueBuckets.values.toList()
      ..sort((a, b) => b[3].compareTo(a[3]));

    double colorDistance(Color a, Color b) {
      final dr = (a.r - b.r) * 255.0;
      final dg = (a.g - b.g) * 255.0;
      final db = (a.b - b.b) * 255.0;
      return math.sqrt(dr * dr + dg * dg + db * db);
    }

    Color tuneForBackdrop(Color c) {
      final hsl = HSLColor.fromColor(c);
      final sat = hsl.saturation.clamp(0.45, 0.88);
      final light = hsl.lightness.clamp(0.24, 0.48);
      return hsl.withSaturation(sat).withLightness(light).toColor();
    }

    final selected = <Color>[];
    for (final acc in rankedSectors) {
      if (acc[3] <= 0) continue;
      final raw = Color.fromARGB(
        255,
        (acc[0] / acc[3]).round().clamp(0, 255),
        (acc[1] / acc[3]).round().clamp(0, 255),
        (acc[2] / acc[3]).round().clamp(0, 255),
      );
      final candidate = tuneForBackdrop(raw);
      final tooClose = selected.any((c) => colorDistance(c, candidate) < 36.0);
      if (!tooClose) {
        selected.add(candidate);
        if (selected.length >= 6) break;
      }
    }

    const lightMultipliers = <double>[0.78, 1.16, 0.65, 1.08, 0.86];
    const subtleHueShifts = <double>[10.0, -10.0, 18.0, -18.0, 8.0];
    int sIdx = 0;
    while (selected.isNotEmpty && selected.length < 6) {
      final seed = HSLColor.fromColor(selected[sIdx % selected.length]);
      final lm = lightMultipliers[sIdx % lightMultipliers.length];
      final hs = subtleHueShifts[sIdx % subtleHueShifts.length];
      sIdx++;
      selected.add(
        seed
            .withHue((seed.hue + hs + 360) % 360)
            .withLightness((seed.lightness * lm).clamp(0.16, 0.42))
            .toColor(),
      );
    }

    return selected;
  }

  @override
  State<AmbientAppleMusicBackdrop> createState() =>
      _AmbientAppleMusicBackdropState();
}

class _AmbientAppleMusicBackdropState extends State<AmbientAppleMusicBackdrop>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  // Static LRU cache of tiny 64x64 cover ui.Images (clones are zero-copy).
  static final Map<String, ui.Image> _coverImageCache = {};
  // Static LRU cache of extracted cover palettes for low-spec lite tier (<2 KB total).
  static final Map<String, List<Color>> _litePaletteCache = {};

  late final AnimationController _fadeController;
  late final Ticker _driftTicker;
  final ValueNotifier<double> _phaseNotifier = ValueNotifier<double>(0.0);

  ui.Image? _fromImage;
  ui.Image? _toImage;
  List<Color> _liteColors = const [];
  String? _lastCoverKey;

  Duration _lastTick = Duration.zero;
  double _accumulatedMs = 0.0;
  bool _appInForeground = true;

  // ~24 FPS on high tier, ~12 FPS on balanced, 0 FPS on lite
  static const double _frameIntervalHighMs = 41.6;
  static const double _frameIntervalBalancedMs = 83.3;
  static const double _microBufferWidth = 72.0;
  static const double _microBufferHeight = 128.0;

  DeviceRenderTier _renderTier = DevicePerformanceService.instance.renderTier;

  void _onPerfTierChanged() {
    final next = DevicePerformanceService.instance.renderTier;
    if (next == _renderTier) return;
    _renderTier = next;
    _syncTickerState();
    _loadRealCoverImage();
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    DevicePerformanceService.instance.addListener(_onPerfTierChanged);
    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
      value: 1.0,
    );
    _driftTicker = createTicker(_onTick);
    _loadRealCoverImage();
    _syncTickerState();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appInForeground = state == AppLifecycleState.resumed;
    _syncTickerState();
  }

  void _syncTickerState() {
    final shouldRun = widget.isPlaying &&
        _appInForeground &&
        _renderTier != DeviceRenderTier.lite;
    if (shouldRun && !_driftTicker.isActive) {
      _lastTick = Duration.zero;
      _accumulatedMs = 0.0;
      _driftTicker.start();
    } else if (!shouldRun && _driftTicker.isActive) {
      _driftTicker.stop();
    }
  }

  void _onTick(Duration elapsed) {
    if (_lastTick == Duration.zero) {
      _lastTick = elapsed;
      return;
    }
    final dtMs = (elapsed - _lastTick).inMicroseconds / 1000.0;
    _lastTick = elapsed;
    _accumulatedMs += dtMs.clamp(0.0, 200.0);
    final intervalMs = _renderTier == DeviceRenderTier.balanced
        ? _frameIntervalBalancedMs
        : _frameIntervalHighMs;
    if (_accumulatedMs >= intervalMs) {
      final stepSec = _accumulatedMs / 1000.0;
      _accumulatedMs = 0.0;
      // Calm, slow, smooth Apple Music-style fluid drift
      _phaseNotifier.value =
          (_phaseNotifier.value + stepSec * 0.34) % (math.pi * 200);
    }
  }

  String _coverKeyFor(SongProfile? profile) =>
      '${profile?.coverPath ?? ''}::${profile?.coverUrl ?? ''}';

  @override
  void didUpdateWidget(covariant AmbientAppleMusicBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextKey = _coverKeyFor(widget.profile);
    if (nextKey != _lastCoverKey) {
      _loadRealCoverImage();
    }
    if (oldWidget.isPlaying != widget.isPlaying) {
      _syncTickerState();
    }
  }

  void _transitionToImage(ui.Image cachedBase) {
    if (!mounted) return;
    final nextClone = cachedBase.clone();
    final prevFrom = _fromImage;
    setState(() {
      _fromImage = _toImage;
      _toImage = nextClone;
    });
    prevFrom?.dispose();
    _fadeController
      ..value = 0.0
      ..animateTo(1.0, curve: Curves.easeOutCubic);
  }

  Future<void> _loadRealCoverImage() async {
    final profile = widget.profile;
    final key = _coverKeyFor(profile);
    _lastCoverKey = key;
    if (profile == null || !profile.hasCover) {
      final prevFrom = _fromImage;
      final prevTo = _toImage;
      if (mounted) {
        setState(() {
          _fromImage = null;
          _toImage = null;
          _liteColors = const [];
        });
      }
      prevFrom?.dispose();
      prevTo?.dispose();
      return;
    }

    // Low-spec lite path: decode cover at tiny 24x24 ONCE per song, extract
    // real album colors via extractFullAlbumPalette (0 GPU blur, 0 FPS ticker).
    if (_renderTier == DeviceRenderTier.lite) {
      final cachedPalette = _litePaletteCache[key];
      if (cachedPalette != null) {
        if (mounted) setState(() => _liteColors = cachedPalette);
        return;
      }
      try {
        final ImageProvider<Object> provider =
            profile.coverPath != null && File(profile.coverPath!).existsSync()
                ? FileImage(File(profile.coverPath!))
                : CachedNetworkImageProvider(profile.coverUrl!);
        final stream = ResizeImage.resizeIfNeeded(24, 24, provider)
            .resolve(ImageConfiguration.empty);
        late final ImageStreamListener listener;
        listener = ImageStreamListener((info, _) async {
          stream.removeListener(listener);
          final img = info.image.clone();
          try {
            final byteData =
                await img.toByteData(format: ui.ImageByteFormat.rawRgba);
            if (byteData != null) {
              final extracted = AmbientAppleMusicBackdrop.extractFullAlbumPalette(
                byteData.buffer.asUint8List(),
              );
              if (extracted.isNotEmpty) {
                if (_litePaletteCache.length >= 32) {
                  _litePaletteCache.remove(_litePaletteCache.keys.first);
                }
                _litePaletteCache[key] = extracted;
                if (mounted && _lastCoverKey == key) {
                  setState(() => _liteColors = extracted);
                }
              }
            }
          } catch (_) {
          } finally {
            img.dispose();
          }
        }, onError: (_, __) {
          stream.removeListener(listener);
        });
        stream.addListener(listener);
      } catch (_) {}
      return;
    }

    final cached = _coverImageCache[key];
    if (cached != null) {
      _transitionToImage(cached);
      return;
    }

    try {
      final ImageProvider<Object> provider =
          profile.coverPath != null && File(profile.coverPath!).existsSync()
              ? FileImage(File(profile.coverPath!))
              : CachedNetworkImageProvider(profile.coverUrl!);
      final stream = ResizeImage.resizeIfNeeded(64, 64, provider)
          .resolve(ImageConfiguration.empty);
      late final ImageStreamListener listener;
      listener = ImageStreamListener((info, _) {
        stream.removeListener(listener);
        try {
          final clonedForCache = info.image.clone();
          if (_coverImageCache.length >= 24) {
            final oldestKey = _coverImageCache.keys.first;
            final evicted = _coverImageCache.remove(oldestKey);
            evicted?.dispose();
          }
          _coverImageCache[key] = clonedForCache;
          if (mounted && _lastCoverKey == key) {
            _transitionToImage(clonedForCache);
          }
        } catch (_) {}
      }, onError: (_, __) {
        stream.removeListener(listener);
      });
      stream.addListener(listener);
    } catch (_) {}
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    DevicePerformanceService.instance.removeListener(_onPerfTierChanged);
    _driftTicker.dispose();
    _fadeController.dispose();
    _phaseNotifier.dispose();
    _fromImage?.dispose();
    _toImage?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fallbackA = widget.profile?.primaryColor ?? const Color(0xFF23293F);
    final fallbackB = widget.profile?.secondaryColor ?? const Color(0xFF131622);

    // Low-spec / lite tier: zero GPU offscreen blur, zero per-frame ticker.
    // Uses real extracted cover colors from 24x24 artwork with smooth crossfade.
    if (_renderTier == DeviceRenderTier.lite) {
      final c1 = _liteColors.isNotEmpty ? _liteColors[0] : fallbackA;
      final c2 = _liteColors.length > 1
          ? _liteColors[1]
          : (Color.lerp(c1, fallbackB, 0.45) ?? fallbackB);
      final c3 = _liteColors.length > 2
          ? _liteColors[2]
          : (Color.lerp(c2, Colors.black, 0.42) ?? Colors.black);
      final glowColor = _liteColors.length > 3 ? _liteColors[3] : c1;
      final deepBottom = Color.lerp(c3, Colors.black, 0.36) ?? Colors.black;

      return RepaintBoundary(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 650),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                c1,
                c2,
                deepBottom,
              ],
              stops: const [0.0, 0.50, 1.0],
            ),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(0.15, -0.35),
                    radius: 1.05,
                    colors: [
                      glowColor.withValues(alpha: 0.42),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.14),
                      Colors.black.withValues(alpha: 0.12),
                      Colors.black.withValues(alpha: 0.40),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final blurSigma = _renderTier == DeviceRenderTier.balanced ? 6.5 : 10.5;

    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Real album cover rendered onto a tiny 72x128 blurred fluid canvas
          //    (~280x fewer pixels than full-screen blur), then GPU-upscaled.
          FittedBox(
            fit: BoxFit.cover,
            clipBehavior: Clip.hardEdge,
            child: SizedBox(
              width: _microBufferWidth,
              height: _microBufferHeight,
              child: ImageFiltered(
                imageFilter: ui.ImageFilter.blur(
                  sigmaX: blurSigma,
                  sigmaY: blurSigma,
                  tileMode: TileMode.mirror,
                ),
                child: AnimatedBuilder(
                  animation: Listenable.merge([_fadeController, _phaseNotifier]),
                  builder: (context, _) {
                    return CustomPaint(
                      size: const Size(_microBufferWidth, _microBufferHeight),
                      painter: _RealCoverFluidPainter(
                        fromImage: _fromImage,
                        toImage: _toImage,
                        fadeT: _fadeController.value,
                        phase: _phaseNotifier.value,
                        fallbackA: fallbackA,
                        fallbackB: fallbackB,
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
          // 2. Subtle readability veil so white lyrics pop sharply without
          //    dulling the authentic cover colors and natural tone balance.
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withValues(alpha: 0.16),
                  Colors.black.withValues(alpha: 0.14),
                  Colors.black.withValues(alpha: 0.38),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Paints 3 slowly counter-drifting & breathing layers of the REAL album cover
/// image onto the tiny 72x128 buffer so the colors, mixing, and spatial balance
/// stay 100% faithful to the actual artwork (Apple Music style).
class _RealCoverFluidPainter extends CustomPainter {
  final ui.Image? fromImage;
  final ui.Image? toImage;
  final double fadeT;
  final double phase;
  final Color fallbackA;
  final Color fallbackB;

  const _RealCoverFluidPainter({
    required this.fromImage,
    required this.toImage,
    required this.fadeT,
    required this.phase,
    required this.fallbackA,
    required this.fallbackB,
  });

  void _drawRealCoverLayers(
    Canvas canvas,
    Size size,
    ui.Image img,
    double masterAlpha,
  ) {
    if (masterAlpha <= 0.005) return;
    final src = Rect.fromLTWH(
      0,
      0,
      img.width.toDouble(),
      img.height.toDouble(),
    );
    final w = size.width;
    final h = size.height;
    final baseDim = math.max(w, h);

    // Layer 1: Full-bleed slow drifting & gently breathing cover base
    canvas.save();
    final dx1 = w * 0.16 * math.sin(phase * 0.53);
    final dy1 = h * 0.14 * math.cos(phase * 0.41);
    final scale1 = 1.48 + 0.10 * math.sin(phase * 0.37);
    canvas.translate(w * 0.5 + dx1, h * 0.5 + dy1);
    canvas.rotate(0.18 * math.sin(phase * 0.29));
    final dst1 = Rect.fromCenter(
      center: Offset.zero,
      width: baseDim * scale1,
      height: baseDim * scale1,
    );
    canvas.drawImageRect(
      img,
      src,
      dst1,
      Paint()
        ..color = Colors.white.withValues(alpha: masterAlpha)
        ..filterQuality = FilterQuality.medium,
    );
    canvas.restore();

    // Layer 2: Counter-drifting inverted cover layer so top/bottom & left/right
    // real pigments organically flow and melt into each other
    canvas.save();
    final dx2 = w * 0.22 * math.cos(phase * 0.47 + 1.3);
    final dy2 = h * 0.18 * math.sin(phase * 0.59 + 0.7);
    final scale2 = 1.38 + 0.12 * math.cos(phase * 0.43 + 1.1);
    canvas.translate(w * 0.5 + dx2, h * 0.5 + dy2);
    canvas.rotate(math.pi + 0.32 * math.cos(phase * 0.31));
    final dst2 = Rect.fromCenter(
      center: Offset.zero,
      width: baseDim * scale2,
      height: baseDim * scale2,
    );
    canvas.drawImageRect(
      img,
      src,
      dst2,
      Paint()
        ..color = Colors.white.withValues(alpha: masterAlpha * 0.56)
        ..filterQuality = FilterQuality.medium,
    );
    canvas.restore();

    // Layer 3: Softly offset atmospheric highlight swirl from the same cover
    canvas.save();
    final dx3 = w * 0.26 * math.sin(phase * 0.39 + 2.6);
    final dy3 = h * 0.22 * math.cos(phase * 0.51 + 2.1);
    final scale3 = 1.24 + 0.10 * math.sin(phase * 0.49 + 0.5);
    canvas.translate(w * 0.5 + dx3, h * 0.5 + dy3);
    canvas.rotate(-math.pi * 0.5 + 0.28 * math.sin(phase * 0.35 + 1.4));
    final dst3 = Rect.fromCenter(
      center: Offset.zero,
      width: baseDim * scale3,
      height: baseDim * scale3,
    );
    canvas.drawImageRect(
      img,
      src,
      dst3,
      Paint()
        ..color = Colors.white.withValues(alpha: masterAlpha * 0.42)
        ..blendMode = BlendMode.softLight
        ..filterQuality = FilterQuality.medium,
    );
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;

    // Fallback deep gradient when cover has not loaded yet
    final bgPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment(-0.8 + 0.4 * math.sin(phase * 0.35), -1.0),
        end: Alignment(0.8 + 0.4 * math.cos(phase * 0.31), 1.0),
        colors: [
          Color.lerp(const Color(0xFF0A0B0F), fallbackA, 0.55)!,
          Color.lerp(const Color(0xFF07080C), fallbackB, 0.50)!,
        ],
      ).createShader(rect);
    canvas.drawRect(rect, bgPaint);

    if (fromImage != null && fadeT < 0.999) {
      _drawRealCoverLayers(canvas, size, fromImage!, 1.0 - fadeT);
    }
    if (toImage != null) {
      _drawRealCoverLayers(canvas, size, toImage!, fadeT);
    }
  }

  @override
  bool shouldRepaint(covariant _RealCoverFluidPainter oldDelegate) {
    return (oldDelegate.phase - phase).abs() > 0.0005 ||
        (oldDelegate.fadeT - fadeT).abs() > 0.001 ||
        oldDelegate.fromImage != fromImage ||
        oldDelegate.toImage != toImage ||
        oldDelegate.fallbackA != fallbackA ||
        oldDelegate.fallbackB != fallbackB;
  }
}
