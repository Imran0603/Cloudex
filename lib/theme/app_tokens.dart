import 'package:flutter/material.dart';

/// Centralized Design Tokens for CloudeX (Part 4 & Part 5).
class AppSpacing {
  AppSpacing._();

  static const double xs = 4.0;
  static const double sm = 8.0;
  static const double md = 12.0;
  static const double lg = 16.0;
  static const double xl = 24.0;
  static const double xxl = 32.0;
  static const double minTouchTarget = 48.0;
}

class AppRadius {
  AppRadius._();

  static const double small = 11.0;
  static const double button = 16.0;
  static const double card = 20.0;
  static const double largeSheet = 28.0;
  static const double pill = 999.0;

  static const BorderRadius smallBorder =
      BorderRadius.all(Radius.circular(small));
  static const BorderRadius buttonBorder =
      BorderRadius.all(Radius.circular(button));
  static const BorderRadius cardBorder =
      BorderRadius.all(Radius.circular(card));
  static const BorderRadius sheetBorder =
      BorderRadius.all(Radius.circular(largeSheet));
}

class AppSemanticColors {
  AppSemanticColors._();

  static const Color success = Color(0xFF22C55E);
  static const Color warning = Color(0xFFF59E0B);
  static const Color error = Color(0xFFEF4444);
  static const Color info = Color(0xFF3B82F6);
  static const Color disabledDark = Color(0xFF4B5262);
  static const Color disabledLight = Color(0xFFB5BBC6);
}

/// Adaptive Theme Palette resolved per BuildContext (Dark & Light Mode).
class AppPalette {
  final bool isDark;
  final Color background;
  final Color primarySurface;
  final Color secondarySurface;
  final Color elevatedSurface;
  final Color primaryText;
  final Color secondaryText;
  final Color mutedText;
  final Color border;
  final Color primaryAccent;
  final Color accentContainer;
  final Color glassTint;
  final Color glassHighlightTop;
  final Color glassBorder;

  const AppPalette({
    required this.isDark,
    required this.background,
    required this.primarySurface,
    required this.secondarySurface,
    required this.elevatedSurface,
    required this.primaryText,
    required this.secondaryText,
    required this.mutedText,
    required this.border,
    required this.primaryAccent,
    required this.accentContainer,
    required this.glassTint,
    required this.glassHighlightTop,
    required this.glassBorder,
  });

  static const AppPalette dark = AppPalette(
    isDark: true,
    background: Color(0xFF000000),
    primarySurface: Color(0xFF141416),
    secondarySurface: Color(0xFF1C1C1E),
    elevatedSurface: Color(0xFF242428),
    primaryText: Color(0xFFF7F8FA),
    secondaryText: Color(0xFFA0A5B0),
    mutedText: Color(0xFF707784),
    border: Color(0xFF26262A),
    primaryAccent: Color(0xFFA1A1AA),
    accentContainer: Color(0xFF27272A),
    glassTint: Color(0xCC141416),
    glassHighlightTop: Color(0x24FFFFFF),
    glassBorder: Color(0x1EFFFFFF),
  );

  static const AppPalette light = AppPalette(
    isDark: false,
    background: Color(0xFFF0F0F5),
    primarySurface: Color(0xFFFFFFFF),
    secondarySurface: Color(0xFFE4E4EA),
    elevatedSurface: Color(0xFFFFFFFF),
    primaryText: Color(0xFF09090B),
    secondaryText: Color(0xFF4B505B),
    mutedText: Color(0xFF6B7280),
    border: Color(0xFFD4D4DC),
    primaryAccent: Color(0xFF18181B),
    accentContainer: Color(0xFFE4E4E7),
    glassTint: Color(0xCCFFFFFF),
    glassHighlightTop: Color(0x99FFFFFF),
    glassBorder: Color(0x18171A21),
  );

  AppPalette withAccent(Color accent) {
    return AppPalette(
      isDark: isDark,
      background: background,
      primarySurface: primarySurface,
      secondarySurface: secondarySurface,
      elevatedSurface: elevatedSurface,
      primaryText: primaryText,
      secondaryText: secondaryText,
      mutedText: mutedText,
      border: border,
      primaryAccent: accent,
      accentContainer: isDark
          ? accent.withValues(alpha: 0.18)
          : accent.withValues(alpha: 0.12),
      glassTint: glassTint,
      glassHighlightTop: glassHighlightTop,
      glassBorder: glassBorder,
    );
  }

  static AppPalette of(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final base = isDark ? dark : light;
    return base.withAccent(theme.colorScheme.primary);
  }
}

class AppTypography {
  AppTypography._();

  static const List<String> multilingualFallback = [
    'Roboto',
    'Noto Sans',
    'Noto Sans CJK SC',
    'Noto Sans SC',
    'Noto Sans CJK TC',
    'Noto Sans TC',
    'Noto Sans CJK JP',
    'Noto Sans JP',
    'Noto Sans CJK KR',
    'Noto Sans KR',
    'Noto Naskh Arabic',
    'Noto Sans Arabic',
    'Noto Sans Thai',
    'Noto Sans Tamil',
    'Noto Sans Devanagari',
    'Noto Sans Bengali',
    'Noto Sans Khmer',
    'Noto Sans Myanmar',
    'Noto Sans Hebrew',
    'PingFang SC',
    'PingFang TC',
    'Hiragino Sans',
    'Apple SD Gothic Neo',
    'Microsoft YaHei',
    'Malgun Gothic',
    'Segoe UI',
    'sans-serif',
  ];

  static TextStyle displayLarge(Color color) => TextStyle(
        fontSize: 36,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.8,
        height: 1.15,
        fontFamilyFallback: multilingualFallback,
        color: color,
      );

  static TextStyle displayMedium(Color color) => TextStyle(
        fontSize: 32,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.6,
        height: 1.18,
        fontFamilyFallback: multilingualFallback,
        color: color,
      );

  static TextStyle headingLarge(Color color) => TextStyle(
        fontSize: 24,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.4,
        height: 1.22,
        fontFamilyFallback: multilingualFallback,
        color: color,
      );

  static TextStyle headingMedium(Color color) => TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.3,
        height: 1.25,
        fontFamilyFallback: multilingualFallback,
        color: color,
      );

  static TextStyle bodyLarge(Color color) => TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w500,
        letterSpacing: -0.1,
        height: 1.38,
        fontFamilyFallback: multilingualFallback,
        color: color,
      );

  static TextStyle bodyMedium(Color color) => TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w400,
        height: 1.4,
        fontFamilyFallback: multilingualFallback,
        color: color,
      );

  static TextStyle caption(Color color) => TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.1,
        height: 1.35,
        fontFamilyFallback: multilingualFallback,
        color: color,
      );
}

