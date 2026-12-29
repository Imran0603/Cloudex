import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'app_tokens.dart';

export 'app_tokens.dart';
export 'app_strings.dart';

/// Global Design System and Tokens for CloudeX (Part 4 & Part 5).
class AppTheme {
  // Primary Brand Dark Palette (Pure OLED Black)
  static const Color background = Color(0xFF000000);
  static const Color surfaceDark = Color(0xFF141416);
  static const Color surfaceSecondary = Color(0xFF1C1C1E);
  static const Color surfaceElevated = Color(0xFF242428);
  static const Color surfaceCard = Color(0xFF141416);
  static const Color dividerSubtle = Color(0xFF26262A);
  static const Color borderSubtle = Color(0xFF26262A);
  static const Color borderHighlight = Color(0x28FFFFFF);

  // Typography Palette
  static const Color textPrimary = Color(0xFFF7F8FA);
  static const Color textSecondary = Color(0xFFA0A5B0);
  static const Color textTertiary = Color(0xFF707784);
  static const Color textSubtle = Color(0xFF707784);

  // Restrained Accent Colours
  static const Color accent = Color(0xFF78A9FF);
  static const Color accentVideos = Color(0xFF78A9FF);
  static const Color accentPhotos = Color(0xFFA78BFA);
  static const Color accentDocs = Color(0xFFEF4444);
  static const Color accentMusic = Color(0xFF22C55E);
  static const Color accentArchives = Color(0xFFF59E0B);
  static const Color accentCode = Color(0xFF2DD4BF);

  // Typography Hierarchy
  static const TextStyle titleLarge = TextStyle(
    fontSize: 34,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.8,
    color: textPrimary,
  );

  static const TextStyle titleMedium = TextStyle(
    fontSize: 20,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.3,
    color: textPrimary,
  );

  static const TextStyle headline = TextStyle(
    fontSize: 17,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.2,
    color: textPrimary,
  );

  static const TextStyle body = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w400,
    color: textPrimary,
  );

  static const TextStyle subhead = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w400,
    color: textSecondary,
  );

  static const TextStyle caption = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w500,
    color: textTertiary,
  );

  // Liquid Glass Material System Helpers

  static BoxDecoration floatingGlassDecoration({
    BorderRadiusGeometry borderRadius =
        const BorderRadius.all(Radius.circular(24.0)),
    Color? tintColor,
  }) {
    final tint = tintColor ?? Colors.white;
    return BoxDecoration(
      color: tint.withValues(alpha: 0.08),
      borderRadius: borderRadius,
      border: Border.all(
        color: Colors.white.withValues(alpha: 0.13),
        width: 1.0,
      ),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.38),
          blurRadius: 26,
          spreadRadius: -4,
          offset: const Offset(0, 8),
        ),
      ],
    );
  }

  static BoxDecoration elevatedGlassDecoration({
    BorderRadiusGeometry borderRadius =
        const BorderRadius.all(Radius.circular(28.0)),
  }) {
    return BoxDecoration(
      color: const Color(0xFF12141A).withValues(alpha: 0.90),
      borderRadius: borderRadius,
      border: Border.all(
        color: Colors.white.withValues(alpha: 0.11),
        width: 0.9,
      ),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.50),
          blurRadius: 32,
          spreadRadius: -4,
          offset: const Offset(0, 14),
        ),
      ],
    );
  }

  static BoxDecoration glassOverlayDecoration({
    BorderRadiusGeometry borderRadius =
        const BorderRadius.all(Radius.circular(20.0)),
  }) {
    return BoxDecoration(
      color: const Color(0xFF12141A).withValues(alpha: 0.92),
      borderRadius: borderRadius,
      border: Border.all(
        color: Colors.white.withValues(alpha: 0.09),
        width: 0.8,
      ),
    );
  }

  static BoxDecoration solidContentDecoration({
    BorderRadiusGeometry borderRadius =
        const BorderRadius.all(Radius.circular(18.0)),
  }) {
    return BoxDecoration(
      color: surfaceDark,
      borderRadius: borderRadius,
      border: Border.all(
        color: borderSubtle,
        width: 1.0,
      ),
    );
  }

  static ThemeData get darkTheme => darkThemeWithAccent(accent);
  static ThemeData get lightTheme =>
      lightThemeWithAccent(AppPalette.light.primaryAccent);

  static ThemeData lightThemeWithAccent(Color accentColor) {
    const p = AppPalette.light;
    return ThemeData.light(useMaterial3: true).copyWith(
      scaffoldBackgroundColor: p.background,
      primaryColor: accentColor,
      cardColor: p.primarySurface,
      canvasColor: p.primarySurface,
      colorScheme: ColorScheme.light(
        primary: accentColor,
        secondary: accentColor,
        surface: p.primarySurface,
        onSurface: p.primaryText,
        surfaceContainerHighest: p.secondarySurface,
        outline: p.border,
        error: AppSemanticColors.error,
      ),
      dividerColor: p.border,
      splashFactory: InkSparkle.splashFactory,
      appBarTheme: AppBarTheme(
        backgroundColor: p.background.withValues(alpha: 0.85),
        foregroundColor: p.primaryText,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: accentColor,
        thumbColor: accentColor,
        overlayColor: accentColor.withValues(alpha: 0.16),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected) ? accentColor : null),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.primarySurface.withValues(alpha: 0.90),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: p.glassBorder, width: 0.8),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: p.primarySurface.withValues(alpha: 0.86),
        surfaceTintColor: Colors.transparent,
        elevation: 12,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: p.glassBorder, width: 0.8),
        ),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        },
      ),
      textTheme: TextTheme(
        displayLarge: AppTypography.displayLarge(p.primaryText),
        displayMedium: AppTypography.displayMedium(p.primaryText),
        headlineLarge: AppTypography.headingLarge(p.primaryText),
        headlineMedium: AppTypography.headingMedium(p.primaryText),
        titleMedium: AppTypography.bodyLarge(p.primaryText),
        bodyLarge: AppTypography.bodyLarge(p.primaryText),
        bodyMedium: AppTypography.bodyMedium(p.secondaryText),
        bodySmall: AppTypography.caption(p.mutedText),
      ),
    );
  }

  static ThemeData darkThemeWithAccent(Color accentColor) {
    const p = AppPalette.dark;
    return ThemeData.dark(useMaterial3: true).copyWith(
      scaffoldBackgroundColor: p.background,
      primaryColor: accentColor,
      cardColor: p.primarySurface,
      canvasColor: p.primarySurface,
      colorScheme: ColorScheme.dark(
        primary: accentColor,
        secondary: accentColor,
        surface: p.primarySurface,
        onSurface: p.primaryText,
        surfaceContainerHighest: p.elevatedSurface,
        outline: p.border,
        error: AppSemanticColors.error,
      ),
      dividerColor: p.border,
      splashFactory: InkSparkle.splashFactory,
      appBarTheme: AppBarTheme(
        backgroundColor: p.background.withValues(alpha: 0.80),
        foregroundColor: p.primaryText,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: accentColor,
        thumbColor: Colors.white,
        overlayColor: accentColor.withValues(alpha: 0.18),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected) ? accentColor : null),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.primarySurface.withValues(alpha: 0.90),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: p.glassBorder, width: 0.8),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: p.primarySurface.withValues(alpha: 0.86),
        surfaceTintColor: Colors.transparent,
        elevation: 12,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: p.glassBorder, width: 0.8),
        ),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        },
      ),
      textTheme: TextTheme(
        displayLarge: AppTypography.displayLarge(p.primaryText),
        displayMedium: AppTypography.displayMedium(p.primaryText),
        headlineLarge: AppTypography.headingLarge(p.primaryText),
        headlineMedium: AppTypography.headingMedium(p.primaryText),
        titleMedium: AppTypography.bodyLarge(p.primaryText),
        bodyLarge: AppTypography.bodyLarge(p.primaryText),
        bodyMedium: AppTypography.bodyMedium(p.secondaryText),
        bodySmall: AppTypography.caption(p.mutedText),
      ),
    );
  }
}
