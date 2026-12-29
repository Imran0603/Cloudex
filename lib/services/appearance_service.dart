import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AccentPalette {
  final String id;
  final String name;
  final Color color;
  final Color lightColor;

  const AccentPalette(
    this.id,
    this.name,
    this.color, {
    Color? lightModeColor,
  }) : lightColor = lightModeColor ?? color;
}

/// Centralized Appearance Controller supporting Dark Mode (default), Light Mode,
/// System Default, restrained Accent Palettes, and Reduce Motion (Part 4, Part 5, Part 9).
class AppearanceService extends ChangeNotifier {
  static const palettes = <AccentPalette>[
    AccentPalette(
      'blue',
      'Neutral Silver',
      Color(0xFFA1A1AA),
      lightModeColor: Color(0xFF52525B),
    ),
    AccentPalette(
      'violet',
      'Violet',
      Color(0xFFA78BFA),
      lightModeColor: Color(0xFF6D28D9),
    ),
    AccentPalette(
      'teal',
      'Teal',
      Color(0xFF2DD4BF),
      lightModeColor: Color(0xFF0D9488),
    ),
    AccentPalette(
      'green',
      'Green',
      Color(0xFF34D399),
      lightModeColor: Color(0xFF059669),
    ),
    AccentPalette(
      'rose',
      'Rose',
      Color(0xFFFB7185),
      lightModeColor: Color(0xFFE11D48),
    ),
    AccentPalette(
      'amber',
      'Amber',
      Color(0xFFFBBF24),
      lightModeColor: Color(0xFFD97706),
    ),
  ];

  static const _paletteKey = 'appearance_accent_palette';
  static const _reduceMotionKey = 'appearance_reduce_motion';
  static const _themeModeKey = 'appearance_theme_mode';
  static const _realLiquidGlassKey = 'appearance_real_liquid_glass';
  static const _fluidTouchEffectsKey = 'appearance_fluid_touch_effects';
  static const _liquidGlassBlurKey = 'appearance_liquid_glass_blur';

  String _paletteId = 'blue';
  bool _reduceMotion = false;
  bool _realLiquidGlass = false;
  bool _fluidTouchEffects = true;
  double _liquidGlassBlur = 1.0; // 0.0 = Off (Clear), 1.0 = Default, 1.5 = Heavy
  ThemeMode _themeMode = ThemeMode.dark; // Default theme: Dark Mode (Part 5)

  String get paletteId => _paletteId;
  AccentPalette get selectedPalette => palettes.firstWhere(
        (palette) => palette.id == _paletteId,
        orElse: () => palettes.first,
      );
  Color get accentColor => const Color(0xFFA1A1AA);
  Color get lightAccentColor => const Color(0xFF18181B);
  bool get reduceMotion => _reduceMotion;
  bool get realLiquidGlass => _realLiquidGlass;
  bool get fluidTouchEffects => _fluidTouchEffects;
  double get liquidGlassBlur => _liquidGlassBlur;
  ThemeMode get themeMode => _themeMode;

  bool isDark(BuildContext context) {
    if (_themeMode == ThemeMode.dark) return true;
    if (_themeMode == ThemeMode.light) return false;
    return MediaQuery.platformBrightnessOf(context) == Brightness.dark;
  }

  Future<void> initialize() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_paletteKey);
      _reduceMotion = prefs.getBool(_reduceMotionKey) ?? false;
      _realLiquidGlass = prefs.getBool(_realLiquidGlassKey) ?? false;
      _fluidTouchEffects = prefs.getBool(_fluidTouchEffectsKey) ?? true;
      _liquidGlassBlur =
          (prefs.getDouble(_liquidGlassBlurKey) ?? 1.0).clamp(0.0, 1.5);
      if (palettes.any((palette) => palette.id == saved)) {
        _paletteId = saved!;
      }

      final savedMode = prefs.getString(_themeModeKey);
      if (savedMode == 'light') {
        _themeMode = ThemeMode.light;
      } else if (savedMode == 'system') {
        _themeMode = ThemeMode.system;
      } else {
        _themeMode = ThemeMode.dark;
      }
    } catch (_) {
      // Defaults remain available if local preferences fail.
    }
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (_themeMode == mode) return;
    _themeMode = mode;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      final modeStr = mode == ThemeMode.light
          ? 'light'
          : (mode == ThemeMode.dark ? 'dark' : 'system');
      await prefs.setString(_themeModeKey, modeStr);
    } catch (_) {}
  }

  Future<void> selectPalette(String id) async {
    if (!palettes.any((palette) => palette.id == id) || id == _paletteId) {
      return;
    }
    _paletteId = id;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_paletteKey, id);
    } catch (_) {}
  }

  Future<void> setReduceMotion(bool value) async {
    if (value == _reduceMotion) return;
    _reduceMotion = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_reduceMotionKey, value);
    } catch (_) {}
  }

  Future<void> setRealLiquidGlass(bool value) async {
    if (value == _realLiquidGlass) return;
    _realLiquidGlass = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_realLiquidGlassKey, value);
    } catch (_) {}
  }

  Future<void> setLiquidGlassBlur(double value) async {
    final clamped = value.clamp(0.0, 1.5);
    if ((clamped - _liquidGlassBlur).abs() < 0.005) return;
    _liquidGlassBlur = clamped;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_liquidGlassBlurKey, clamped);
    } catch (_) {}
  }

  Future<void> setFluidTouchEffects(bool value) async {
    if (value == _fluidTouchEffects) return;
    _fluidTouchEffects = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_fluidTouchEffectsKey, value);
    } catch (_) {}
  }
}
