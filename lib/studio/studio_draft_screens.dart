import 'package:flutter/material.dart';
import '../screens/learning_hub_screen.dart';
import '../theme/learn_design_system.dart';

/// ISOLATED DESIGN DRAFT WRAPPER (Zero feature loss, zero modification to original app!)
/// Wraps the 100% REAL LearningHubScreen (Home, Subject, Play, Save, Profile) with the
/// Modern Skeuomorphism + Controlled Glassmorphism palette (Dark & Light Mode) and
/// preview subject cover artwork. Original app theme & screens remain 100% untouched.

class GlassSkeuoDraftScreen extends StatelessWidget {
  final int initialTab;
  final bool isDark;
  final String accentKey;

  const GlassSkeuoDraftScreen({
    super.key,
    required this.initialTab,
    required this.isDark,
    this.accentKey = 'petrol',
  });

  static ({Color dark, Color darkPressed, Color darkSoft, Color light, Color lightPressed, Color lightSoft}) _accentSet(String key) {
    switch (key) {
      case 'copper':
        return (
          dark: const Color(0xFFD95D24),
          darkPressed: const Color(0xFFA64113),
          darkSoft: const Color(0xFF2D1D14),
          light: const Color(0xFFC24A14),
          lightPressed: const Color(0xFF963509),
          lightSoft: const Color(0xFFFDF0E8),
        );
      case 'jade':
        return (
          dark: const Color(0xFF0F9D68),
          darkPressed: const Color(0xFF0A734B),
          darkSoft: const Color(0xFF122920),
          light: const Color(0xFF0B7F53),
          lightPressed: const Color(0xFF075D3C),
          lightSoft: const Color(0xFFE6F6EF),
        );
      case 'petrol':
        return (
          dark: const Color(0xFF0E8A96),
          darkPressed: const Color(0xFF09666F),
          darkSoft: const Color(0xFF12272B),
          light: const Color(0xFF0A6F7A),
          lightPressed: const Color(0xFF065159),
          lightSoft: const Color(0xFFE5F4F6),
        );
      case 'ruby':
        return (
          dark: const Color(0xFFC82838),
          darkPressed: const Color(0xFF961B27),
          darkSoft: const Color(0xFF2C161A),
          light: const Color(0xFFAD1E2C),
          lightPressed: const Color(0xFF82131E),
          lightSoft: const Color(0xFFFCE9EB),
        );
      default: // vermilion
        return (
          dark: const Color(0xFFE24B3C),
          darkPressed: const Color(0xFFB53225),
          darkSoft: const Color(0xFF2E1A1A),
          light: const Color(0xFFD63B2C),
          lightPressed: const Color(0xFFA8281C),
          lightSoft: const Color(0xFFFDECEB),
        );
    }
  }

  static LearnColors palette(bool isDark, {String accentKey = 'petrol'}) {
    final a = _accentSet(accentKey);
    if (isDark) {
      return LearnColors(
        isDark: true,
        background: const Color(0xFF0F1217),
        backgroundSecondary: const Color(0xFF151921),
        surface: const Color(0xFF1C212B),
        surfaceSecondary: const Color(0xFF161A22),
        surfaceElevated: const Color(0xFF252C38),
        inputBackground: const Color(0xFF141820),
        primary: a.dark,
        primaryPressed: a.darkPressed,
        onPrimary: const Color(0xFFFFFFFF),
        primarySoft: a.darkSoft,
        secondaryBlue: const Color(0xFF3898EC),
        textPrimary: const Color(0xFFF3F5F8),
        textSecondary: const Color(0xFFA2AAB8),
        textMuted: const Color(0xFF757E8F),
        border: const Color(0xFF2D3543),
        divider: const Color(0xFF2D3543),
        accent: a.dark,
        onAccent: const Color(0xFFFFFFFF),
        accentSoft: a.darkSoft,
        success: const Color(0xFF27B86A),
        successSoft: const Color(0xFF132A1E),
        warning: const Color(0xFFEAB328),
        warningSoft: const Color(0xFF2B2412),
        danger: const Color(0xFFE24B3C),
        dangerSoft: const Color(0xFF2E1A1A),
        xpGold: const Color(0xFFEAB328),
        streakFlame: const Color(0xFFFF7849),
        specialPurple: const Color(0xFF18B8A6),
        glassSkeuoDraft: true,
      );
    }
    return LearnColors(
      isDark: false,
      background: const Color(0xFFECEFF4),
      backgroundSecondary: const Color(0xFFE2E6EE),
      surface: const Color(0xFFFAFBFD),
      surfaceSecondary: const Color(0xFFF0F3F8),
      surfaceElevated: const Color(0xFFE5E9F1),
      inputBackground: const Color(0xFFE3E7EF),
      primary: a.light,
      primaryPressed: a.lightPressed,
      onPrimary: const Color(0xFFFFFFFF),
      primarySoft: a.lightSoft,
      secondaryBlue: const Color(0xFF1D64A6),
      textPrimary: const Color(0xFF161A22),
      textSecondary: const Color(0xFF545D6D),
      textMuted: const Color(0xFF778091),
      border: const Color(0xFFD1D7E2),
      divider: const Color(0xFFD1D7E2),
      accent: a.light,
      onAccent: const Color(0xFFFFFFFF),
      accentSoft: a.lightSoft,
      success: const Color(0xFF199654),
      successSoft: const Color(0xFFE4F7ED),
      warning: const Color(0xFFC48A0E),
      warningSoft: const Color(0xFFFFF5D9),
      danger: const Color(0xFFD63B2C),
      dangerSoft: const Color(0xFFFDECEB),
      xpGold: const Color(0xFFC48A0E),
      streakFlame: const Color(0xFFE05A2B),
      specialPurple: const Color(0xFF0F8B7D),
      glassSkeuoDraft: true,
    );
  }

  static ThemeData buildTheme(bool isDark, {String accentKey = 'petrol'}) {
    final pal = palette(isDark, accentKey: accentKey);
    final base = isDark ? ThemeData.dark(useMaterial3: true) : ThemeData.light(useMaterial3: true);
    return base.copyWith(
      scaffoldBackgroundColor: pal.background,
      colorScheme: base.colorScheme.copyWith(
        primary: pal.primary,
        surface: pal.surface,
      ),
      extensions: [pal],
    );
  }

  @override
  Widget build(BuildContext context) {
    return GlassSkeuoDraftFrame(
      isDark: isDark,
      accentKey: accentKey,
      child: LearningHubScreen(
        initialTab: initialTab,
        previewCovers: true,
      ),
    );
  }
}

/// Wraps any real CloudeX screen in the isolated Glass + Skeuo draft theme
/// with a nested Navigator so tapping into Subject / Chapter keeps the draft theme live!
class GlassSkeuoDraftFrame extends StatelessWidget {
  final bool isDark;
  final String accentKey;
  final Widget child;

  const GlassSkeuoDraftFrame({
    super.key,
    required this.isDark,
    this.accentKey = 'petrol',
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: GlassSkeuoDraftScreen.buildTheme(isDark, accentKey: accentKey),
      child: Navigator(
        onGenerateRoute: (_) => MaterialPageRoute(builder: (_) => child),
      ),
    );
  }
}
