import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Centralized service for customizable Apple Music-style lyrics appearance and animation
class LyricsStyleService extends ChangeNotifier {
  static final LyricsStyleService _instance = LyricsStyleService._internal();
  factory LyricsStyleService() => _instance;
  LyricsStyleService._internal() {
    _loadFromPrefs();
  }

  double _fontSize = 28.0;
  Color _highlightColor =
      const Color(0xFFA855F7); // Default Apple Music purple glow
  double _backdropBlur = 24.0;
  String _animationStyle = 'fluid'; // 'fluid', 'karaoke', 'minimal'
  bool _autoSmallerBackingVocals = true;
  bool _showInstrumentalDots = true;

  double get fontSize => _fontSize;
  Color get highlightColor => _highlightColor;
  double get backdropBlur => _backdropBlur;
  String get animationStyle => _animationStyle;
  bool get autoSmallerBackingVocals => _autoSmallerBackingVocals;
  bool get showInstrumentalDots => _showInstrumentalDots;

  Future<void> _loadFromPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _fontSize = prefs.getDouble('bytex_lyric_font_size') ?? 28.0;
      final colorVal = prefs.getInt('bytex_lyric_highlight_color');
      if (colorVal != null) {
        _highlightColor = Color(colorVal);
      }
      _backdropBlur = prefs.getDouble('bytex_lyric_blur') ?? 24.0;
      _animationStyle = prefs.getString('bytex_lyric_anim_style') ?? 'fluid';
      _autoSmallerBackingVocals =
          prefs.getBool('bytex_lyric_smaller_backing') ?? true;
      _showInstrumentalDots =
          prefs.getBool('bytex_lyric_instrumental_dots') ?? true;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> setFontSize(double size) async {
    _fontSize = size.clamp(16.0, 36.0);
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('bytex_lyric_font_size', _fontSize);
  }

  Future<void> setHighlightColor(Color color) async {
    _highlightColor = color;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('bytex_lyric_highlight_color', color.toARGB32());
  }

  Future<void> setBackdropBlur(double blur) async {
    _backdropBlur = blur.clamp(0.0, 48.0);
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('bytex_lyric_blur', _backdropBlur);
  }

  Future<void> setAnimationStyle(String style) async {
    _animationStyle = style;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('bytex_lyric_anim_style', _animationStyle);
  }

  Future<void> setAutoSmallerBackingVocals(bool enable) async {
    _autoSmallerBackingVocals = enable;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('bytex_lyric_smaller_backing', enable);
  }

  Future<void> setShowInstrumentalDots(bool enable) async {
    _showInstrumentalDots = enable;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('bytex_lyric_instrumental_dots', enable);
  }
}
