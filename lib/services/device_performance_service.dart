import 'dart:async';
import 'dart:io';
import 'dart:ui' show FrameTiming;
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Visual / GPU rendering tier applied across Liquid Glass, shaders, and animations.
enum DeviceRenderTier {
  /// Zero GPU BackdropFilter / GLSL offscreen blur passes (crisp translucent surface).
  lite,

  /// Single-pass capped BackdropFilter blur (sigma <= 10), skips heavy GLSL shader.
  balanced,

  /// Full Impeller GLSL optical refraction + blur.
  high,
}

/// Optional user override in Settings (default: auto).
enum PerformanceModePreference {
  auto,
  high,
  balanced,
  lite,
}

/// Hardware telemetry snapshot reported by native OS (RAM + CPU + GPU + SoC).
class DeviceHardwareProfile {
  final int totalRamMb;
  final int availRamMb;
  final bool isLowRamDevice;
  final int memoryClassMb;
  final int cpuCores;
  final int maxCpuMhz;
  final int glEsVersion;
  final int mediaPerformanceClass;
  final String socModel;
  final String gpuRenderer;

  const DeviceHardwareProfile({
    this.totalRamMb = 0,
    this.availRamMb = 0,
    this.isLowRamDevice = false,
    this.memoryClassMb = 0,
    this.cpuCores = 0,
    this.maxCpuMhz = 0,
    this.glEsVersion = 0,
    this.mediaPerformanceClass = 0,
    this.socModel = '',
    this.gpuRenderer = '',
  });

  factory DeviceHardwareProfile.fromMap(Map<String, dynamic> m) {
    int toInt(dynamic v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
    return DeviceHardwareProfile(
      totalRamMb: toInt(m['totalRamMb']),
      availRamMb: toInt(m['availRamMb']),
      isLowRamDevice: m['isLowRamDevice'] == true,
      memoryClassMb: toInt(m['memoryClassMb']),
      cpuCores: toInt(m['cpuCores']),
      maxCpuMhz: toInt(m['maxCpuMhz']),
      glEsVersion: toInt(m['glEsVersion']),
      mediaPerformanceClass: toInt(m['mediaPerformanceClass']),
      socModel: (m['socModel'] ?? '').toString().trim(),
      gpuRenderer: (m['gpuRenderer'] ?? '').toString().trim(),
    );
  }
}

/// Adaptive Hardware + Real-Time Frame-Time & Memory-Pressure Performance Engine.
///
/// Decouples RAM budget (ImageCache & concurrent thumbnail decoding) from GPU
/// render tier (GLSL shader vs single-pass blur vs lightweight translucent), so:
/// - A low-RAM flagship (strong GPU, 4 GB RAM) keeps smooth visuals while safely
///   capping ImageCache to avoid Android OOM force-closes.
/// - A high-RAM budget phone (weak GPU, 8 GB RAM) gets generous ImageCache while
///   bypassing laggy BackdropFilter passes.
/// - Real-time FrameTiming telemetry auto-adjusts up or down based on actual FPS
///   so capable low-spec devices are never artificially crippled.
class DevicePerformanceService extends ChangeNotifier
    with WidgetsBindingObserver {
  static final DevicePerformanceService instance =
      DevicePerformanceService._internal();
  factory DevicePerformanceService() => instance;
  DevicePerformanceService._internal();

  static const MethodChannel _perfChannel =
      MethodChannel('com.bytex.cloudex/audio_player');
  static const String _prefKeyMode = 'cdx_perf_mode_pref_v1';

  DeviceHardwareProfile _profile = const DeviceHardwareProfile();
  PerformanceModePreference _preference = PerformanceModePreference.auto;

  DeviceRenderTier _renderTier = DeviceRenderTier.balanced;
  int _gpuScore = 60;
  int _cpuScore = 60;
  int _ramScore = 60;

  int _imageCacheMaxCount = 80;
  int _imageCacheMaxBytes = 48 * 1024 * 1024;
  int _maxConcurrentThumbnails = 4;

  bool _initialized = false;
  bool _timingsRegistered = false;
  int _memoryPressureEvents = 0;

  // Live FrameTiming governor window
  final List<int> _recentRasterUs = <int>[];
  final List<int> _recentTotalUs = <int>[];
  static const int _windowFrames = 45;
  int _consecutiveJankyWindows = 0;
  int _consecutiveSmoothWindows = 0;
  DateTime _lastTierChangeAt = DateTime.fromMillisecondsSinceEpoch(0);
  int _lastObservedP90RasterMs = 0;
  double _lastObservedJankRatio = 0.0;

  DeviceHardwareProfile get profile => _profile;
  PerformanceModePreference get preference => _preference;
  DeviceRenderTier get renderTier => _renderTier;
  int get gpuScore => _gpuScore;
  int get cpuScore => _cpuScore;
  int get ramScore => _ramScore;
  int get imageCacheMaxCount => _imageCacheMaxCount;
  int get imageCacheMaxBytes => _imageCacheMaxBytes;
  int get maxConcurrentThumbnails => _maxConcurrentThumbnails;
  int get memoryPressureEvents => _memoryPressureEvents;
  int get lastObservedP90RasterMs => _lastObservedP90RasterMs;
  double get lastObservedJankRatio => _lastObservedJankRatio;

  /// Pure static scoring function for unit testing & deterministic evaluation.
  @visibleForTesting
  static ({
    int gpuScore,
    int cpuScore,
    int ramScore,
    DeviceRenderTier initialRenderTier,
    int imageCacheMaxCount,
    int imageCacheMaxBytes,
    int maxConcurrentThumbnails,
  }) evaluateProfile(DeviceHardwareProfile p) {
    final gpuScore = _scoreGpu(p);
    final cpuScore = _scoreCpu(p);
    final ramScore = _scoreRam(p);

    // Compute GPU+CPU rendering power independently of RAM size (weighted 60% GPU, 40% CPU).
    // If RAM is critically tiny (Android Go / <= 2.5 GB), cap at balanced max to protect VRAM.
    final renderPower = (gpuScore * 0.60 + cpuScore * 0.40).round();
    DeviceRenderTier renderTier;
    if (p.isLowRamDevice || (p.totalRamMb > 0 && p.totalRamMb <= 2560)) {
      renderTier = renderPower >= 70
          ? DeviceRenderTier.balanced
          : DeviceRenderTier.lite;
    } else if (renderPower >= 74 && gpuScore >= 70) {
      renderTier = DeviceRenderTier.high;
    } else if (renderPower >= 46 && gpuScore >= 42) {
      renderTier = DeviceRenderTier.balanced;
    } else {
      renderTier = DeviceRenderTier.lite;
    }

    // RAM budget is governed strictly by real RAM + heap class so OOM never happens,
    // even when a 4 GB flagship runs at balanced/high GPU tier.
    int maxCount;
    int maxBytes;
    int maxThumbs;
    if (p.isLowRamDevice || (p.totalRamMb > 0 && p.totalRamMb <= 3200)) {
      maxCount = 45;
      maxBytes = 26 * 1024 * 1024;
      maxThumbs = 2;
    } else if (p.totalRamMb > 0 && p.totalRamMb <= 4800) {
      maxCount = 65;
      maxBytes = 38 * 1024 * 1024;
      maxThumbs = 3;
    } else if (p.totalRamMb > 0 && p.totalRamMb <= 6800) {
      maxCount = 85;
      maxBytes = 52 * 1024 * 1024;
      maxThumbs = 4;
    } else if (p.totalRamMb > 6800) {
      maxCount = 120;
      maxBytes = 76 * 1024 * 1024;
      maxThumbs = 6;
    } else {
      // Unknown RAM (desktop / web / fallback): safe middle profile
      maxCount = 80;
      maxBytes = 48 * 1024 * 1024;
      maxThumbs = 4;
    }

    return (
      gpuScore: gpuScore,
      cpuScore: cpuScore,
      ramScore: ramScore,
      initialRenderTier: renderTier,
      imageCacheMaxCount: maxCount,
      imageCacheMaxBytes: maxBytes,
      maxConcurrentThumbnails: maxThumbs,
    );
  }

  static int _scoreGpu(DeviceHardwareProfile p) {
    final g = p.gpuRenderer.toLowerCase();
    if (g.isNotEmpty) {
      // Qualcomm Adreno series
      final adrenoMatch = RegExp(r'adreno[^0-9]*(\d{3})').firstMatch(g);
      if (adrenoMatch != null) {
        final num = int.tryParse(adrenoMatch.group(1)!) ?? 0;
        if (num >= 700) return 96; // Adreno 7xx/8xx flagship & flagship killer
        if (num >= 640) return 88; // Adreno 640/650/660 flagship
        if (num >= 618) return 76; // Adreno 618/619/620/630 upper-mid
        if (num >= 610) return 52; // Adreno 610/612 midrange (keeps balanced blur)
        if (num >= 530) return 60; // Older flagship (SD820/835)
        return 30; // Adreno 3xx/4xx/505/506/508/512
      }

      // ARM Immortalis / Mali / Xclipse / Apple
      if (g.contains('immortalis')) return 96;
      if (g.contains('xclipse') || g.contains('apple')) return 95;
      final maliG = RegExp(r'mali-g(\d+)').firstMatch(g);
      if (maliG != null) {
        final num = int.tryParse(maliG.group(1)!) ?? 0;
        if (num >= 710 || num == 78 || num == 77) return 92; // Dimensity 8400/9xxx
        if (num >= 615) return 86; // Mali-G615 (Dimensity 8300 flagship killer)
        if (num >= 610 || num == 76 || num == 68) return 76;
        if (num == 72 || num == 71 || num == 57) return 54;
        if (num == 52 || num == 51 || num == 31) return 32;
        return 48;
      }
      if (g.contains('mali-t') || g.contains('mali-4')) return 24;
      if (g.contains('powervr') ||
          g.contains('vivante') ||
          g.contains('swiftshader') ||
          g.contains('llvmpipe')) {
        return 24;
      }
    }

    // Fallback: Android 12+ official Media Performance Class
    if (p.mediaPerformanceClass >= 33) return 92;
    if (p.mediaPerformanceClass >= 31) return 82;

    // Fallback: OpenGL ES version + RAM/CPU hint (handles SELinux-hidden GPU strings on flagship phones)
    if (p.glEsVersion > 0 && p.glEsVersion < 0x00030000) return 24;
    if (p.maxCpuMhz >= 2600) return 86;
    if (p.totalRamMb >= 7500 && p.cpuCores >= 8) return 84;
    if (p.maxCpuMhz >= 2100) return 62;
    if (p.maxCpuMhz > 0 && p.maxCpuMhz <= 1850) return 32;
    return 60;
  }

  static int _scoreCpu(DeviceHardwareProfile p) {
    int score = 60;
    if (p.maxCpuMhz > 0) {
      if (p.maxCpuMhz >= 2800) {
        score = 96;
      } else if (p.maxCpuMhz >= 2400) {
        score = 84;
      } else if (p.maxCpuMhz >= 2000) {
        score = 68;
      } else if (p.maxCpuMhz >= 1700) {
        score = 45;
      } else {
        score = 26;
      }
    }
    if (p.cpuCores > 0 && p.cpuCores <= 4) {
      score = (score - 18).clamp(15, 100);
    } else if (p.cpuCores >= 8 && p.maxCpuMhz == 0) {
      // Android 13-17 SELinux blocks reading cpufreq sysfs; use RAM class as signal
      score = p.totalRamMb >= 7500 ? 86 : 74;
    }
    return score;
  }

  static int _scoreRam(DeviceHardwareProfile p) {
    if (p.isLowRamDevice) return 20;
    if (p.totalRamMb <= 0) return 60;
    if (p.totalRamMb >= 7500) return 96;
    if (p.totalRamMb >= 5500) return 80;
    if (p.totalRamMb >= 3800) return 56;
    if (p.totalRamMb >= 2800) return 36;
    return 20;
  }

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_prefKeyMode);
      if (saved != null) {
        _preference = PerformanceModePreference.values.firstWhere(
          (e) => e.name == saved,
          orElse: () => PerformanceModePreference.auto,
        );
      }
    } catch (_) {}

    if (!kIsWeb && Platform.isAndroid) {
      try {
        final raw = await _perfChannel
            .invokeMapMethod<String, dynamic>('getDevicePerformanceTier')
            .timeout(const Duration(milliseconds: 1500));
        if (raw != null) {
          _profile = DeviceHardwareProfile.fromMap(raw);
        }
      } catch (_) {}
    }

    final eval = evaluateProfile(_profile);
    _gpuScore = eval.gpuScore;
    _cpuScore = eval.cpuScore;
    _ramScore = eval.ramScore;
    _imageCacheMaxCount = eval.imageCacheMaxCount;
    _imageCacheMaxBytes = eval.imageCacheMaxBytes;
    _maxConcurrentThumbnails = eval.maxConcurrentThumbnails;
    _renderTier = _applyPreference(eval.initialRenderTier);
    _lastTierChangeAt = DateTime.now();

    _applyImageCacheLimits();

    try {
      WidgetsBinding.instance.addObserver(this);
    } catch (_) {}

    if (!_timingsRegistered && !kIsWeb) {
      _timingsRegistered = true;
      try {
        SchedulerBinding.instance.addTimingsCallback(_onFrameTimings);
      } catch (_) {}
    }

    debugPrint(
      '[CloudeX Perf] GPU="${_profile.gpuRenderer}" ($_gpuScore) '
      'CPU=${_profile.cpuCores}c@${_profile.maxCpuMhz}MHz ($_cpuScore) '
      'RAM=${_profile.totalRamMb}MB ($_ramScore) '
      '-> tier=${_renderTier.name}, cache=${_imageCacheMaxBytes ~/ (1024 * 1024)}MB/$_imageCacheMaxCount',
    );
    notifyListeners();
  }

  DeviceRenderTier _applyPreference(DeviceRenderTier autoTier) {
    switch (_preference) {
      case PerformanceModePreference.auto:
        return autoTier;
      case PerformanceModePreference.high:
        return DeviceRenderTier.high;
      case PerformanceModePreference.balanced:
        return DeviceRenderTier.balanced;
      case PerformanceModePreference.lite:
        return DeviceRenderTier.lite;
    }
  }

  Future<void> setPreference(PerformanceModePreference pref) async {
    _preference = pref;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefKeyMode, pref.name);
    } catch (_) {}
    final eval = evaluateProfile(_profile);
    _renderTier = _applyPreference(eval.initialRenderTier);
    notifyListeners();
  }

  void _applyImageCacheLimits() {
    try {
      final cache = PaintingBinding.instance.imageCache;
      cache.maximumSize = _imageCacheMaxCount;
      cache.maximumSizeBytes = _imageCacheMaxBytes;
    } catch (_) {}
  }

  /// Called by Flutter WidgetsBindingObserver when Android/iOS warns of low memory.
  @override
  void didHaveMemoryPressure() {
    handleMemoryPressure(severity: 2);
  }

  /// Called by native Android ComponentCallbacks2.onTrimMemory(level).
  void handleNativeMemoryTrim(int level) {
    // TRIM_MEMORY_UI_HIDDEN (20) and TRIM_MEMORY_BACKGROUND (40) are normal backgrounding,
    // NOT low-memory OOM pressure. Only react to RUNNING_LOW (10), RUNNING_CRITICAL (15), COMPLETE (80).
    if (level == 20 || level == 40) return;
    final severity = (level == 15 || level >= 80) ? 3 : 1;
    handleMemoryPressure(severity: severity);
  }

  void handleMemoryPressure({int severity = 2}) {
    _memoryPressureEvents++;
    try {
      final cache = PaintingBinding.instance.imageCache;
      cache.clear();
      cache.clearLiveImages();
    } catch (_) {}

    // Tighten RAM ceiling dynamically to stop repeated OOM pressure
    final floorBytes = 20 * 1024 * 1024;
    final reducedBytes = (_imageCacheMaxBytes * 0.72).round();
    _imageCacheMaxBytes =
        reducedBytes < floorBytes ? floorBytes : reducedBytes;
    _imageCacheMaxCount = (_imageCacheMaxCount * 0.75).round().clamp(35, 120);
    _maxConcurrentThumbnails =
        (_maxConcurrentThumbnails - 1).clamp(2, 6);
    _applyImageCacheLimits();

    // Under severe pressure in Auto mode, step down GPU offscreen blur tier,
    // but never strip Real Liquid Glass / blur to lite on high-RAM flagship devices.
    final isFlagshipHardware = _gpuScore >= 72 && _profile.totalRamMb >= 6000;
    if (severity >= 3 &&
        !isFlagshipHardware &&
        _preference == PerformanceModePreference.auto &&
        _renderTier != DeviceRenderTier.lite) {
      _renderTier = _renderTier == DeviceRenderTier.high
          ? DeviceRenderTier.balanced
          : DeviceRenderTier.lite;
      _lastTierChangeAt = DateTime.now();
    }
    debugPrint(
      '[CloudeX Perf] Memory pressure shield triggered (sev=$severity) -> '
      'tier=${_renderTier.name}, cache=${_imageCacheMaxBytes ~/ (1024 * 1024)}MB',
    );
    notifyListeners();
  }

  void _onFrameTimings(List<FrameTiming> timings) {
    if (_preference != PerformanceModePreference.auto) return;
    for (final t in timings) {
      final rasterUs = t.rasterDuration.inMicroseconds;
      final totalUs = t.totalSpan.inMicroseconds;
      // Ignore absurdly large pause/resume resume-frame spikes (> 500ms)
      if (totalUs <= 0 || totalUs > 500000) continue;
      _recentRasterUs.add(rasterUs);
      _recentTotalUs.add(totalUs);
    }

    if (_recentTotalUs.length < _windowFrames) return;

    final totalCopy = List<int>.from(_recentTotalUs)..sort();
    final rasterCopy = List<int>.from(_recentRasterUs)..sort();
    _recentTotalUs.clear();
    _recentRasterUs.clear();

    final jankyCount = totalCopy.where((us) => us > 28000).length; // >28ms (<35fps)
    final jankRatio = jankyCount / totalCopy.length;
    final p90RasterUs = rasterCopy[(rasterCopy.length * 0.90).floor().clamp(0, rasterCopy.length - 1)];

    _lastObservedJankRatio = jankRatio;
    _lastObservedP90RasterMs = (p90RasterUs / 1000).round();

    final now = DateTime.now();
    if (now.difference(_lastTierChangeAt).inSeconds < 18) return;

    // Sustained jank -> smoothly step down 1 tier
    if (jankRatio >= 0.38 || p90RasterUs >= 24000) {
      _consecutiveJankyWindows++;
      _consecutiveSmoothWindows = 0;
      if (_consecutiveJankyWindows >= 2 && _renderTier != DeviceRenderTier.lite) {
        _renderTier = _renderTier == DeviceRenderTier.high
            ? DeviceRenderTier.balanced
            : DeviceRenderTier.lite;
        _consecutiveJankyWindows = 0;
        _lastTierChangeAt = now;
        debugPrint(
          '[CloudeX Perf] Live frame governor stepped DOWN -> ${_renderTier.name} '
          '(jank=${(jankRatio * 100).round()}%, p90Raster=${_lastObservedP90RasterMs}ms)',
        );
        notifyListeners();
      }
    } else if (jankRatio <= 0.06 && p90RasterUs <= 10500) {
      // Sustained silky-smooth 60fps+ -> promote up when hardware supports it
      _consecutiveSmoothWindows++;
      _consecutiveJankyWindows = 0;
      if (_consecutiveSmoothWindows >= 3 && !_profile.isLowRamDevice) {
        if (_renderTier == DeviceRenderTier.lite) {
          _renderTier = DeviceRenderTier.balanced;
          _consecutiveSmoothWindows = 0;
          _lastTierChangeAt = now;
          notifyListeners();
        } else if (_renderTier == DeviceRenderTier.balanced && _gpuScore >= 70) {
          _renderTier = DeviceRenderTier.high;
          _consecutiveSmoothWindows = 0;
          _lastTierChangeAt = now;
          notifyListeners();
        }
      }
    } else {
      _consecutiveJankyWindows = 0;
      _consecutiveSmoothWindows = 0;
    }
  }
}
