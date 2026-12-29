import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../services/appearance_service.dart';
import '../services/typography_service.dart';
import '../widgets/formatted_study_text.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/liquid_optical_field.dart';
import 'app_tokens.dart';

/// CloudeX Learn - Controlled Colourful Minimalism & Motion Design System v3.0.
/// 65-75% neutral opaque surfaces, 15-25% controlled category colour markers,
/// 5-10% high-emphasis accents, real cover-image thumbnails, and refined motion.

@immutable
class LearnCategoryColor {
  final Color solid;
  final Color onSolid;
  final Color softDark;
  final Color softLight;
  final Color inkDark;
  final Color inkLight;

  const LearnCategoryColor({
    required this.solid,
    required this.onSolid,
    required this.softDark,
    required this.softLight,
    required this.inkDark,
    required this.inkLight,
  });

  Color soft(bool isDark) => isDark ? softDark : softLight;
  Color ink(bool isDark) => isDark ? inkDark : inkLight;
}

/// Official v3.0 Controlled Category Colours (Section 4).
class LearnCategories {
  LearnCategories._();

  /// Quiz / Play - Controlled Violet (#7057C8)
  static const LearnCategoryColor quiz = LearnCategoryColor(
    solid: Color(0xFF7057C8),
    onSolid: Color(0xFFFFFFFF),
    softDark: Color(0xFF24213B),
    softLight: Color(0xFFEEEBFA),
    inkDark: Color(0xFFB7A6F5),
    inkLight: Color(0xFF573DB0),
  );

  /// Study Notes - Muted Teal (#278C89)
  static const LearnCategoryColor notes = LearnCategoryColor(
    solid: Color(0xFF278C89),
    onSolid: Color(0xFFFFFFFF),
    softDark: Color(0xFF1A2F36),
    softLight: Color(0xFFE4F4F3),
    inkDark: Color(0xFF6DD0CC),
    inkLight: Color(0xFF1B6E6B),
  );

  /// Formula / Cheatsheet - Warm Amber (#C58A35)
  static const LearnCategoryColor formula = LearnCategoryColor(
    solid: Color(0xFFC58A35),
    onSolid: Color(0xFF111827),
    softDark: Color(0xFF2D2722),
    softLight: Color(0xFFFCF3E3),
    inkDark: Color(0xFFE8B768),
    inkLight: Color(0xFF946117),
  );

  /// Video Lessons - Balanced Blue (#477DB8)
  static const LearnCategoryColor video = LearnCategoryColor(
    solid: Color(0xFF477DB8),
    onSolid: Color(0xFFFFFFFF),
    softDark: Color(0xFF1C2B40),
    softLight: Color(0xFFE8F0FA),
    inkDark: Color(0xFF8AB9EB),
    inkLight: Color(0xFF2D5E94),
  );

  /// Flashcards - Muted Rose (#B85F82)
  static const LearnCategoryColor flashcards = LearnCategoryColor(
    solid: Color(0xFFB85F82),
    onSolid: Color(0xFFFFFFFF),
    softDark: Color(0xFF312232),
    softLight: Color(0xFFFAECF2),
    inkDark: Color(0xFFE59AB7),
    inkLight: Color(0xFF913E60),
  );

  /// Progress - Balanced Green (#38876B)
  static const LearnCategoryColor progress = LearnCategoryColor(
    solid: Color(0xFF38876B),
    onSolid: Color(0xFFFFFFFF),
    softDark: Color(0xFF1A2F2D),
    softLight: Color(0xFFE6F4EE),
    inkDark: Color(0xFF72C9A8),
    inkLight: Color(0xFF246950),
  );

  /// Daily Challenge - Warm Orange (#C66A3D)
  static const LearnCategoryColor dailyChallenge = LearnCategoryColor(
    solid: Color(0xFFC66A3D),
    onSolid: Color(0xFF111827),
    softDark: Color(0xFF312423),
    softLight: Color(0xFFFCEEE6),
    inkDark: Color(0xFFEB9B73),
    inkLight: Color(0xFF9C4B23),
  );

  /// Programming / CodeLab - Indigo (#625FA8)
  static const LearnCategoryColor programming = LearnCategoryColor(
    solid: Color(0xFF625FA8),
    onSolid: Color(0xFFFFFFFF),
    softDark: Color(0xFF23243B),
    softLight: Color(0xFFEDEDF8),
    inkDark: Color(0xFFA8A5E6),
    inkLight: Color(0xFF49468A),
  );

  /// Saved Content - Emerald (#348B78)
  static const LearnCategoryColor saved = LearnCategoryColor(
    solid: Color(0xFF348B78),
    onSolid: Color(0xFFFFFFFF),
    softDark: Color(0xFF193031),
    softLight: Color(0xFFE5F5F1),
    inkDark: Color(0xFF6DD1BC),
    inkLight: Color(0xFF226B5B),
  );

  /// Profile / Account - Slate Blue (#526986)
  static const LearnCategoryColor profile = LearnCategoryColor(
    solid: Color(0xFF526986),
    onSolid: Color(0xFFFFFFFF),
    softDark: Color(0xFF1F2A3B),
    softLight: Color(0xFFECF0F6),
    inkDark: Color(0xFFA2B8D4),
    inkLight: Color(0xFF3C516B),
  );
}

/// Reusable Motion System (Section 10):
/// Consistent durations, curves, reduced-motion checks, and smooth page routes.
class LearnMotion {
  LearnMotion._();

  static const Duration pageDuration = Duration(milliseconds: 260);
  static const Duration pressDuration = Duration(milliseconds: 120);
  static const Duration releaseDuration = Duration(milliseconds: 180);
  static const Duration progressDuration = Duration(milliseconds: 400);
  static const Duration flipDuration = Duration(milliseconds: 360);
  static const Duration switchDuration = Duration(milliseconds: 220);

  static const Curve standardCurve = Curves.easeInOutCubic;
  static const Curve entranceCurve = Curves.easeOutCubic;

  static bool reduceMotion(BuildContext context) {
    final sys = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (sys) return true;
    try {
      return context.select<AppearanceService, bool>((a) => a.reduceMotion);
    } catch (_) {
      return false;
    }
  }

  /// Smooth fade + subtle slide page transition (260ms, easeInOutCubic).
  static Route<T> route<T>(Widget page) {
    return PageRouteBuilder<T>(
      transitionDuration: pageDuration,
      reverseTransitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (_, __, ___) => page,
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        if (reduceMotion(context)) return child;
        final curved = CurvedAnimation(
          parent: animation,
          curve: standardCurve,
          reverseCurve: standardCurve,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0.035, 0),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
    );
  }
}

/// Centralized Controlled Colourful Minimalism ThemeExtension Tokens (Section 4).
@immutable
class LearnColors extends ThemeExtension<LearnColors> {
  final bool isDark;
  final Color background;
  final Color backgroundSecondary;
  final Color surface;
  final Color surfaceSecondary;
  final Color surfaceElevated;
  final Color inputBackground;
  final Color primary;
  final Color primaryPressed;
  final Color onPrimary;
  final Color primarySoft;
  final Color secondaryBlue;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color border;
  final Color divider;
  final Color accent;
  final Color onAccent;
  final Color accentSoft;
  final Color success;
  final Color successSoft;
  final Color warning;
  final Color warningSoft;
  final Color danger;
  final Color dangerSoft;
  final Color xpGold;
  final Color streakFlame;
  final Color specialPurple;
  final bool glassSkeuoDraft;

  const LearnColors({
    required this.isDark,
    required this.background,
    required this.backgroundSecondary,
    required this.surface,
    required this.surfaceSecondary,
    required this.surfaceElevated,
    required this.inputBackground,
    required this.primary,
    required this.primaryPressed,
    required this.onPrimary,
    required this.primarySoft,
    required this.secondaryBlue,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.border,
    required this.divider,
    required this.accent,
    required this.onAccent,
    required this.accentSoft,
    required this.success,
    required this.successSoft,
    required this.warning,
    required this.warningSoft,
    required this.danger,
    required this.dangerSoft,
    required this.xpGold,
    required this.streakFlame,
    required this.specialPurple,
    this.glassSkeuoDraft = false,
  });

  /// Official Production Dark Palette (Crimson Draft Skeuomorphism + Controlled Glassmorphism).
  static const LearnColors dark = LearnColors(
    isDark: true,
    background: Color(0xFF0F1217),
    backgroundSecondary: Color(0xFF151921),
    surface: Color(0xFF1C212B),
    surfaceSecondary: Color(0xFF161A22),
    surfaceElevated: Color(0xFF252C38),
    inputBackground: Color(0xFF141820),
    primary: Color(0xFFD62839),
    primaryPressed: Color(0xFFA81C2A),
    onPrimary: Color(0xFFFFFFFF),
    primarySoft: Color(0xFF2B1419),
    secondaryBlue: Color(0xFF3898EC),
    textPrimary: Color(0xFFF3F5F8),
    textSecondary: Color(0xFFA2AAB8),
    textMuted: Color(0xFF757E8F),
    border: Color(0xFF2D3543),
    divider: Color(0xFF2D3543),
    accent: Color(0xFFD62839),
    onAccent: Color(0xFFFFFFFF),
    accentSoft: Color(0xFF2B1419),
    success: Color(0xFF27B86A),
    successSoft: Color(0xFF132A1E),
    warning: Color(0xFFEAB328),
    warningSoft: Color(0xFF2B2412),
    danger: Color(0xFFE24B3C),
    dangerSoft: Color(0xFF2E1A1A),
    xpGold: Color(0xFFEAB328),
    streakFlame: Color(0xFFFF7849),
    specialPurple: Color(0xFFE11D48),
    glassSkeuoDraft: true,
  );

  /// Official Production Light Palette (Crimson Draft Skeuomorphism + Controlled Glassmorphism).
  static const LearnColors light = LearnColors(
    isDark: false,
    background: Color(0xFFECEFF4),
    backgroundSecondary: Color(0xFFE2E6EE),
    surface: Color(0xFFFAFBFD),
    surfaceSecondary: Color(0xFFF0F3F8),
    surfaceElevated: Color(0xFFE5E9F1),
    inputBackground: Color(0xFFE3E7EF),
    primary: Color(0xFFB91C2E),
    primaryPressed: Color(0xFF8F1422),
    onPrimary: Color(0xFFFFFFFF),
    primarySoft: Color(0xFFFDECEF),
    secondaryBlue: Color(0xFF1D64A6),
    textPrimary: Color(0xFF161A22),
    textSecondary: Color(0xFF545D6D),
    textMuted: Color(0xFF778091),
    border: Color(0xFFD1D7E2),
    divider: Color(0xFFD1D7E2),
    accent: Color(0xFFB91C2E),
    onAccent: Color(0xFFFFFFFF),
    accentSoft: Color(0xFFFDECEF),
    success: Color(0xFF199654),
    successSoft: Color(0xFFE4F7ED),
    warning: Color(0xFFC48A0E),
    warningSoft: Color(0xFFFFF5D9),
    danger: Color(0xFFD63B2C),
    dangerSoft: Color(0xFFFDECEB),
    xpGold: Color(0xFFC48A0E),
    streakFlame: Color(0xFFE05A2B),
    specialPurple: Color(0xFFBE123C),
    glassSkeuoDraft: true,
  );

  static LearnColors of(BuildContext context) {
    final ext = Theme.of(context).extension<LearnColors>();
    if (ext != null) return ext;
    final palette = AppPalette.of(context);
    return fromBrightness(palette.isDark);
  }

  static LearnColors fromBrightness(bool isDark) {
    return isDark ? dark : light;
  }

  @override
  LearnColors copyWith({
    bool? isDark,
    Color? background,
    Color? backgroundSecondary,
    Color? surface,
    Color? surfaceSecondary,
    Color? surfaceElevated,
    Color? inputBackground,
    Color? primary,
    Color? primaryPressed,
    Color? onPrimary,
    Color? primarySoft,
    Color? secondaryBlue,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? border,
    Color? divider,
    Color? accent,
    Color? onAccent,
    Color? accentSoft,
    Color? success,
    Color? successSoft,
    Color? warning,
    Color? warningSoft,
    Color? danger,
    Color? dangerSoft,
    Color? xpGold,
    Color? streakFlame,
    Color? specialPurple,
  }) {
    return LearnColors(
      isDark: isDark ?? this.isDark,
      background: background ?? this.background,
      backgroundSecondary: backgroundSecondary ?? this.backgroundSecondary,
      surface: surface ?? this.surface,
      surfaceSecondary: surfaceSecondary ?? this.surfaceSecondary,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      inputBackground: inputBackground ?? this.inputBackground,
      primary: primary ?? this.primary,
      primaryPressed: primaryPressed ?? this.primaryPressed,
      onPrimary: onPrimary ?? this.onPrimary,
      primarySoft: primarySoft ?? this.primarySoft,
      secondaryBlue: secondaryBlue ?? this.secondaryBlue,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      border: border ?? this.border,
      divider: divider ?? this.divider,
      accent: accent ?? this.accent,
      onAccent: onAccent ?? this.onAccent,
      accentSoft: accentSoft ?? this.accentSoft,
      success: success ?? this.success,
      successSoft: successSoft ?? this.successSoft,
      warning: warning ?? this.warning,
      warningSoft: warningSoft ?? this.warningSoft,
      danger: danger ?? this.danger,
      dangerSoft: dangerSoft ?? this.dangerSoft,
      xpGold: xpGold ?? this.xpGold,
      streakFlame: streakFlame ?? this.streakFlame,
      specialPurple: specialPurple ?? this.specialPurple,
    );
  }

  @override
  LearnColors lerp(ThemeExtension<LearnColors>? other, double t) {
    if (other is! LearnColors) return this;
    return LearnColors(
      isDark: t < 0.5 ? isDark : other.isDark,
      background: Color.lerp(background, other.background, t)!,
      backgroundSecondary:
          Color.lerp(backgroundSecondary, other.backgroundSecondary, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceSecondary:
          Color.lerp(surfaceSecondary, other.surfaceSecondary, t)!,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      inputBackground: Color.lerp(inputBackground, other.inputBackground, t)!,
      primary: Color.lerp(primary, other.primary, t)!,
      primaryPressed: Color.lerp(primaryPressed, other.primaryPressed, t)!,
      onPrimary: Color.lerp(onPrimary, other.onPrimary, t)!,
      primarySoft: Color.lerp(primarySoft, other.primarySoft, t)!,
      secondaryBlue: Color.lerp(secondaryBlue, other.secondaryBlue, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      border: Color.lerp(border, other.border, t)!,
      divider: Color.lerp(divider, other.divider, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      success: Color.lerp(success, other.success, t)!,
      successSoft: Color.lerp(successSoft, other.successSoft, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      warningSoft: Color.lerp(warningSoft, other.warningSoft, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      dangerSoft: Color.lerp(dangerSoft, other.dangerSoft, t)!,
      xpGold: Color.lerp(xpGold, other.xpGold, t)!,
      streakFlame: Color.lerp(streakFlame, other.streakFlame, t)!,
      specialPurple: Color.lerp(specialPurple, other.specialPurple, t)!,
    );
  }
}

/// Consistent Academic Subject Category Mapping (Section 4 & 6).
class LearnSubjectPalette {
  final Color tintBg;
  final Color accentInk;
  final Color badgeFill;
  final Color onBadgeFill;
  final IconData icon;
  final LearnCategoryColor category;

  const LearnSubjectPalette({
    required this.tintBg,
    required this.accentInk,
    required this.badgeFill,
    required this.onBadgeFill,
    required this.icon,
    required this.category,
  });

  static LearnSubjectPalette forKey(String rawKey, LearnColors c) {
    final hay = rawKey.toLowerCase();
    if (hay.contains('math') ||
        hay.contains('matematik') ||
        hay.contains('calc') ||
        hay.contains('kalkulus') ||
        hay.contains('pembezaan') ||
        hay.contains('pengamiran') ||
        hay.contains('differentiat') ||
        hay.contains('integrat') ||
        hay.contains('algebra') ||
        hay.contains('matriks') ||
        hay.contains('formula') ||
        hay.contains('amber')) {
      return LearnSubjectPalette(
        tintBg: LearnCategories.formula.soft(c.isDark),
        accentInk: LearnCategories.formula.ink(c.isDark),
        badgeFill: LearnCategories.formula.solid,
        onBadgeFill: LearnCategories.formula.onSolid,
        icon: CupertinoIcons.function,
        category: LearnCategories.formula,
      );
    }
    if (hay.contains('program') ||
        hay.contains('code') ||
        hay.contains('cloud') ||
        hay.contains('comp') ||
        hay.contains('indigo')) {
      return LearnSubjectPalette(
        tintBg: LearnCategories.programming.soft(c.isDark),
        accentInk: LearnCategories.programming.ink(c.isDark),
        badgeFill: LearnCategories.programming.solid,
        onBadgeFill: LearnCategories.programming.onSolid,
        icon: CupertinoIcons.chevron_left_slash_chevron_right,
        category: LearnCategories.programming,
      );
    }
    if (hay.contains('chem') ||
        hay.contains('kimia') ||
        hay.contains('titration') ||
        hay.contains('science') ||
        hay.contains('bio') ||
        hay.contains('teal')) {
      return LearnSubjectPalette(
        tintBg: LearnCategories.notes.soft(c.isDark),
        accentInk: LearnCategories.notes.ink(c.isDark),
        badgeFill: LearnCategories.notes.solid,
        onBadgeFill: LearnCategories.notes.onSolid,
        icon: CupertinoIcons.lab_flask,
        category: LearnCategories.notes,
      );
    }
    if (hay.contains('phys') ||
        hay.contains('fizik') ||
        hay.contains('circuit') ||
        hay.contains('eng') ||
        hay.contains('video') ||
        hay.contains('blue')) {
      return LearnSubjectPalette(
        tintBg: LearnCategories.video.soft(c.isDark),
        accentInk: LearnCategories.video.ink(c.isDark),
        badgeFill: LearnCategories.video.solid,
        onBadgeFill: LearnCategories.video.onSolid,
        icon: CupertinoIcons.bolt_horizontal_circle,
        category: LearnCategories.video,
      );
    }
    return LearnSubjectPalette(
      tintBg: LearnCategories.quiz.soft(c.isDark),
      accentInk: LearnCategories.quiz.ink(c.isDark),
      badgeFill: LearnCategories.quiz.solid,
      onBadgeFill: LearnCategories.quiz.onSolid,
      icon: CupertinoIcons.book,
      category: LearnCategories.quiz,
    );
  }
}

/// Cover Image Thumbnail for Subjects & Quizzes (web-editable artwork slot).
/// Displays network image or local file if set; otherwise shows a clean
/// neutral-surface artwork placeholder with a controlled category icon badge.
class LearnCoverThumb extends StatelessWidget {
  final String? imageUrl;
  final IconData fallbackIcon;
  final LearnCategoryColor category;
  final String? badgeText;
  final double? width;
  final double? height;
  final double radius;

  const LearnCoverThumb({
    super.key,
    this.imageUrl,
    required this.fallbackIcon,
    required this.category,
    this.badgeText,
    this.width,
    this.height,
    this.radius = 12,
  });

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final url = (imageUrl ?? '').trim();
    final isNetwork = url.startsWith('http://') || url.startsWith('https://');
    final isAsset = url.startsWith('assets/');
    final isLocalFile =
        !kIsWeb && url.isNotEmpty && !isNetwork && !isAsset && File(url).existsSync();

    Widget content;
    if (isNetwork) {
      content = CachedNetworkImage(
        imageUrl: url,
        fit: BoxFit.cover,
        width: width,
        height: height,
        placeholder: (_, __) => _placeholder(c),
        errorWidget: (_, __, ___) => _placeholder(c),
      );
    } else if (isAsset) {
      content = Image.asset(
        url,
        fit: BoxFit.cover,
        width: width,
        height: height,
        errorBuilder: (_, __, ___) => _placeholder(c),
      );
    } else if (isLocalFile) {
      content = Image.file(
        File(url),
        fit: BoxFit.cover,
        width: width,
        height: height,
        errorBuilder: (_, __, ___) => _placeholder(c),
      );
    } else {
      content = _placeholder(c);
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: width,
        height: height,
        child: content,
      ),
    );
  }

  Widget _placeholder(LearnColors c) {
    return Container(
      color: c.surfaceElevated,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(4),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: category.soft(c.isDark),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(
                  color: category.solid.withValues(alpha: 0.45),
                  width: 1.0,
                ),
              ),
              child: Icon(
                fallbackIcon,
                size: 16,
                color: category.ink(c.isDark),
              ),
            ),
            if (badgeText != null && badgeText!.trim().isNotEmpty) ...[
              const SizedBox(height: 3),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 72),
                child: Text(
                  badgeText!.trim(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: c.textSecondary,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Typography Hierarchy (Section 9).
class LearnTypography {
  LearnTypography._();

  static const List<String> multilingualFallback =
      FontRegistry.globalMultilingualFallbacks;

  static TextStyle largeTitle(LearnColors c) => TextStyle(
        fontSize: 26,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
        height: 1.28,
        fontFamilyFallback: multilingualFallback,
        color: c.textPrimary,
      );

  static TextStyle sectionTitle(LearnColors c) => TextStyle(
        fontSize: 18.5,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.15,
        height: 1.34,
        fontFamilyFallback: multilingualFallback,
        color: c.textPrimary,
      );

  static TextStyle title(LearnColors c) => TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.0,
        height: 1.38,
        fontFamilyFallback: multilingualFallback,
        color: c.textPrimary,
      );

  static TextStyle subtitle(LearnColors c) => TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w400,
        height: 1.5,
        fontFamilyFallback: multilingualFallback,
        color: c.textSecondary,
      );

  static TextStyle bodyReading(LearnColors c) => TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w400,
        height: 1.58,
        letterSpacing: 0.0,
        fontFamilyFallback: multilingualFallback,
        color: c.textPrimary,
      );

  static TextStyle questionSummary(LearnColors c) => TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w500,
        height: 1.52,
        fontFamilyFallback: multilingualFallback,
        color: c.textPrimary,
      );

  static TextStyle overline(LearnColors c) => TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.45,
        height: 1.38,
        fontFamilyFallback: multilingualFallback,
        color: c.textMuted,
      );

  static TextStyle caption(LearnColors c) => TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w400,
        height: 1.46,
        fontFamilyFallback: multilingualFallback,
        color: c.textSecondary,
      );

  static TextStyle metadata(LearnColors c) => TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w500,
        height: 1.38,
        fontFamilyFallback: multilingualFallback,
        color: c.textMuted,
      );

  static TextStyle mono(LearnColors c) => TextStyle(
        fontSize: 13.5,
        fontFamily: 'JetBrains Mono',
        fontFamilyFallback: const ['monospace', ...multilingualFallback],
        height: 1.5,
        color: c.textPrimary,
      );

  static TextStyle codeStyle(LearnColors c) => TextStyle(
        fontSize: 13,
        fontFamily: 'JetBrains Mono',
        fontFamilyFallback: const ['monospace', ...multilingualFallback],
        height: 1.48,
        letterSpacing: 0.0,
        color: c.textPrimary,
      );
}

/// Responsive layout helper for mobile phones, tablets, and desktop screens.
class LearnResponsive {
  LearnResponsive._();

  static bool isTablet(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= 680;

  static bool isDesktop(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= 1024;

  static double maxContentWidth(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width >= 1100) return 920;
    if (width >= 768) return 720;
    return width;
  }

  static EdgeInsets horizontalPadding(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width >= 960) {
      final side = (width - 860) / 2;
      return EdgeInsets.symmetric(horizontal: side.clamp(24.0, 220.0));
    }
    if (width >= 680) {
      return const EdgeInsets.symmetric(horizontal: 32);
    }
    return const EdgeInsets.symmetric(horizontal: 16);
  }
}

/// Animated tactile jelly & optical glow wrapper for interactive cards.
class LearnTactileCard extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double pressedScale;
  final BorderRadius? borderRadius;
  final Color? glowColor;
  final Color? innerObjectColor;
  final double ambientEmission;
  final bool receiveNeighborGlow;

  const LearnTactileCard({
    super.key,
    required this.child,
    this.onTap,
    this.pressedScale = 0.96,
    this.borderRadius,
    this.glowColor,
    this.innerObjectColor,
    this.ambientEmission = 0.0,
    this.receiveNeighborGlow = true,
  });

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    return LiquidOpticalSurface(
      onTap: onTap,
      pressedScale: pressedScale,
      borderRadius: borderRadius ?? BorderRadius.circular(16),
      glowColor: glowColor ?? c.primary,
      innerObjectColor: innerObjectColor,
      ambientEmission: ambientEmission,
      receiveNeighborGlow: receiveNeighborGlow,
      child: child,
    );
  }
}

/// AnimatedProgressBar with smooth interpolation and reduced-motion support.
class AnimatedProgressBar extends StatelessWidget {
  final double value;
  final double height;
  final Color color;
  final Color? trackColor;
  final double radius;

  const AnimatedProgressBar({
    super.key,
    required this.value,
    this.height = 7.0,
    required this.color,
    this.trackColor,
    this.radius = 99,
  });

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final clamped = value.clamp(0.0, 1.0);
    final effectiveTrack = trackColor ?? c.surfaceElevated;
    final reduce = LearnMotion.reduceMotion(context);

    if (reduce) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: LinearProgressIndicator(
          value: clamped,
          minHeight: height,
          backgroundColor: effectiveTrack,
          valueColor: AlwaysStoppedAnimation<Color>(color),
        ),
      );
    }

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: clamped),
      duration: LearnMotion.progressDuration,
      curve: LearnMotion.standardCurve,
      builder: (context, animatedVal, _) {
        return ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: LinearProgressIndicator(
            value: animatedVal,
            minHeight: height,
            backgroundColor: effectiveTrack,
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
        );
      },
    );
  }
}

/// 3D Flip Card (smooth Y-axis perspective rotation with zero flicker).
class LearnFlipCard extends StatelessWidget {
  final bool isFlipped;
  final Widget front;
  final Widget back;
  final VoidCallback onToggle;

  const LearnFlipCard({
    super.key,
    required this.isFlipped,
    required this.front,
    required this.back,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final reduce = LearnMotion.reduceMotion(context);
    if (reduce) {
      return GestureDetector(
        onTap: onToggle,
        behavior: HitTestBehavior.opaque,
        child: isFlipped ? back : front,
      );
    }

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onToggle,
        behavior: HitTestBehavior.opaque,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(end: isFlipped ? math.pi : 0.0),
          duration: LearnMotion.flipDuration,
          curve: LearnMotion.standardCurve,
          builder: (context, angle, _) {
            final showingBack = angle > (math.pi / 2);
            final displayAngle = showingBack ? angle - math.pi : angle;
            return Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.0012)
                ..rotateY(displayAngle),
              child: showingBack ? back : front,
            );
          },
        ),
      ),
    );
  }
}

/// Neutral Card Surface (#202C3D dark / #FFFFFF light) separated cleanly from #111827 background.
class LearnSurface extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? backgroundColor;
  final Color? borderColor;
  final double radius;

  const LearnSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.backgroundColor,
    this.borderColor,
    this.radius = 16,
  });

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final effectiveBorder = borderColor ?? c.divider;
    final box = Container(
      decoration: c.glassSkeuoDraft && backgroundColor == null
          ? BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: c.isDark
                    ? [const Color(0xFF232934), const Color(0xFF171B23)]
                    : [const Color(0xFFFFFFFF), const Color(0xFFF0F3F8)],
              ),
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(color: effectiveBorder, width: 1.0),
              boxShadow: [
                BoxShadow(
                  color: c.isDark ? const Color(0x66000000) : const Color(0x1E1E293B),
                  offset: const Offset(0, 6),
                  blurRadius: 14,
                  spreadRadius: -2,
                ),
                BoxShadow(
                  color: c.isDark ? const Color(0x18FFFFFF) : const Color(0xFFFFFFFF),
                  offset: const Offset(0, -1),
                  blurRadius: 0,
                ),
              ],
            )
          : BoxDecoration(
              color: backgroundColor ?? c.surface,
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(color: effectiveBorder, width: 1.0),
            ),
      padding: padding,
      child: child,
    );

    return LearnTactileCard(onTap: onTap, child: box);
  }
}

/// Two-compartment neutral card with clean 1px vertical divider.
class LearnSplitCard extends StatelessWidget {
  final Widget leftCompartment;
  final Widget rightCompartment;
  final double leftWidth;
  final VoidCallback? onTap;
  final Color? backgroundColor;
  final Color? leftBackgroundColor;
  final Color? borderColor;
  final double radius;
  final EdgeInsetsGeometry leftPadding;
  final EdgeInsetsGeometry rightPadding;

  const LearnSplitCard({
    super.key,
    required this.leftCompartment,
    required this.rightCompartment,
    this.leftWidth = 92,
    this.onTap,
    this.backgroundColor,
    this.leftBackgroundColor,
    this.borderColor,
    this.radius = 16,
    this.leftPadding = const EdgeInsets.all(10),
    this.rightPadding = const EdgeInsets.all(14),
  });

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final effectiveBorder = borderColor ?? c.divider;
    final box = Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: backgroundColor ?? c.surface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: effectiveBorder, width: 1.0),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: leftWidth,
              padding: leftPadding,
              decoration: BoxDecoration(
                color: leftBackgroundColor ?? c.surfaceElevated,
                border: Border(
                  right: BorderSide(color: effectiveBorder, width: 1.0),
                ),
              ),
              child: leftCompartment,
            ),
            Expanded(
              child: Padding(
                padding: rightPadding,
                child: rightCompartment,
              ),
            ),
          ],
        ),
      ),
    );

    return LearnTactileCard(onTap: onTap, child: box);
  }
}

/// Subtle pill badge for academic year, semester, or category metadata.
class LearnPillBadge extends StatelessWidget {
  final String label;
  final IconData? icon;
  final Color? color;
  final Color? backgroundColor;

  const LearnPillBadge({
    super.key,
    required this.label,
    this.icon,
    this.color,
    this.backgroundColor,
  });

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final fg = color ?? c.textSecondary;
    final bg = backgroundColor ?? c.surfaceElevated;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: c.divider, width: 1.0),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12.5, color: fg),
            const SizedBox(width: 4.5),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: fg,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.1,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// REUSABLE COMPONENT LIBRARY (CONTROLLED COLOURFUL MINIMALISM v3.0)
// =============================================================================

/// CloudeXPrimaryButton / PrimaryButton / AnimatedActionButton.
class CloudeXPrimaryButton extends StatefulWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool expand;
  final bool isLoading;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final EdgeInsetsGeometry padding;
  final double radius;

  const CloudeXPrimaryButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.expand = false,
    this.isLoading = false,
    this.backgroundColor,
    this.foregroundColor,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    this.radius = 12,
  });

  @override
  State<CloudeXPrimaryButton> createState() => _CloudeXPrimaryButtonState();
}

class _CloudeXPrimaryButtonState extends State<CloudeXPrimaryButton> {
  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final enabled = widget.onPressed != null && !widget.isLoading;
    final baseBg = widget.backgroundColor ?? c.primary;
    final baseFg = widget.foregroundColor ?? c.onPrimary;
    final bg = !enabled ? c.surfaceElevated : baseBg;
    final fg = !enabled ? c.textMuted : baseFg;

    final content = Row(
      mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (widget.isLoading) ...[
          SizedBox(
            width: 16,
            height: 16,
            child: CupertinoActivityIndicator(color: fg, radius: 8),
          ),
          const SizedBox(width: 8),
        ] else if (widget.icon != null) ...[
          Icon(widget.icon, size: 16.5, color: fg),
          const SizedBox(width: 7),
        ],
        Flexible(
          child: Text(
            widget.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: fg,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );

    return LiquidOpticalSurface(
      onTap: enabled ? widget.onPressed : null,
      pressedScale: 0.945,
      borderRadius: BorderRadius.circular(widget.radius),
      glowColor: baseBg,
      ambientEmission: enabled ? 0.16 : 0.0,
      child: AnimatedContainer(
        duration: LearnMotion.pressDuration,
        constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
        width: widget.expand ? double.infinity : null,
        padding: widget.padding,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(widget.radius),
          border: Border.all(
            color: enabled ? bg : c.divider,
            width: 1.0,
          ),
        ),
        child: content,
      ),
    );
  }
}

typedef PrimaryButton = CloudeXPrimaryButton;
typedef AnimatedActionButton = CloudeXPrimaryButton;

/// CloudeXSecondaryButton / SecondaryButton.
class CloudeXSecondaryButton extends StatefulWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool expand;
  final bool useBlueAccent;
  final Color? accentColor;
  final EdgeInsetsGeometry padding;
  final double radius;

  const CloudeXSecondaryButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.expand = false,
    this.useBlueAccent = false,
    this.accentColor,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    this.radius = 12,
  });

  @override
  State<CloudeXSecondaryButton> createState() => _CloudeXSecondaryButtonState();
}

class _CloudeXSecondaryButtonState extends State<CloudeXSecondaryButton> {
  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final enabled = widget.onPressed != null;
    final tint = widget.accentColor ??
        (widget.useBlueAccent ? LearnCategories.video.ink(c.isDark) : null);
    final fg = !enabled ? c.textMuted : (tint ?? c.textPrimary);
    final bg = c.surfaceElevated;

    return LiquidOpticalSurface(
      onTap: widget.onPressed,
      pressedScale: 0.955,
      borderRadius: BorderRadius.circular(widget.radius),
      glowColor: tint ?? c.primary,
      innerObjectColor: tint,
      ambientEmission: tint != null ? 0.12 : 0.0,
      child: AnimatedContainer(
        duration: LearnMotion.pressDuration,
        constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
        width: widget.expand ? double.infinity : null,
        padding: widget.padding,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(widget.radius),
          border: Border.all(
            color: tint != null ? tint.withValues(alpha: 0.4) : c.divider,
            width: 1.0,
          ),
        ),
        child: Row(
          mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (widget.icon != null) ...[
              Icon(widget.icon, size: 16, color: fg),
              const SizedBox(width: 7),
            ],
            Flexible(
              child: Text(
                widget.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: fg,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

typedef SecondaryButton = CloudeXSecondaryButton;

/// Controlled Featured CategoryCard (Section 3.1 Level B & Section 7.3):
/// Uses muted lower-saturation category surface + small solid icon container + crisp CTA.
class CategoryCard extends StatelessWidget {
  final LearnCategoryColor category;
  final IconData icon;
  final String badgeLabel;
  final String title;
  final String subtitle;
  final double? progress;
  final String? progressCaption;
  final String actionLabel;
  final VoidCallback onTap;

  const CategoryCard({
    super.key,
    required this.category,
    required this.icon,
    required this.badgeLabel,
    required this.title,
    required this.subtitle,
    this.progress,
    this.progressCaption,
    this.actionLabel = 'Start',
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final isDraft = c.glassSkeuoDraft;
    final activeSolid = isDraft ? c.primary : category.solid;
    final activeOnSolid = isDraft ? c.onPrimary : category.onSolid;
    final accentInk = isDraft
        ? (c.isDark ? const Color(0xFFFF7582) : c.primary)
        : category.ink(c.isDark);

    final inner = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: activeSolid,
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(icon, size: 19, color: activeOnSolid),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    badgeLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: accentInk,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.4,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: LearnTypography.title(c),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 7,
              ),
              decoration: BoxDecoration(
                color: activeSolid,
                borderRadius: BorderRadius.circular(10),
                border: isDraft
                    ? Border(
                        bottom: BorderSide(
                          color: c.primaryPressed,
                          width: 2.5,
                        ),
                      )
                    : null,
              ),
              child: Text(
                actionLabel,
                style: TextStyle(
                  color: activeOnSolid,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: LearnTypography.caption(c),
        ),
        if (progress != null) ...[
          const SizedBox(height: 10),
          AnimatedProgressBar(
            value: progress!.clamp(0.05, 1.0),
            height: 6.5,
            color: activeSolid,
            trackColor: c.surfaceElevated,
          ),
          if (progressCaption != null) ...[
            const SizedBox(height: 5),
            Text(
              progressCaption!,
              style: TextStyle(
                color: c.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ],
      ],
    );

    if (isDraft) {
      return LearnSurface(
        padding: const EdgeInsets.all(15),
        radius: 16,
        onTap: onTap,
        child: inner,
      );
    }

    return LearnTactileCard(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: category.soft(c.isDark),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: category.solid.withValues(alpha: 0.45),
            width: 1.0,
          ),
        ),
        child: inner,
      ),
    );
  }
}

/// Controlled Amber XPIndicator (Section 7.1).
class XPIndicator extends StatelessWidget {
  final int xp;
  final String suffix;
  final VoidCallback? onTap;

  const XPIndicator({
    super.key,
    required this.xp,
    this.suffix = 'XP',
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final pill = Container(
      constraints: const BoxConstraints(minHeight: 38),
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: LearnCategories.formula.soft(c.isDark),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(
          color: LearnCategories.formula.solid.withValues(alpha: 0.5),
          width: 1.0,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            CupertinoIcons.bolt_fill,
            size: 14,
            color: LearnCategories.formula.ink(c.isDark),
          ),
          const SizedBox(width: 5),
          Text(
            '$xp $suffix',
            style: TextStyle(
              color: c.textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
    return LearnTactileCard(onTap: onTap, child: pill);
  }
}

typedef XPBadge = XPIndicator;

/// Muted Semantic StatusBadge (Section 7.2).
enum LearnStatusKind { notStarted, inProgress, completed, info, error }

class StatusBadge extends StatelessWidget {
  final String label;
  final LearnStatusKind kind;

  const StatusBadge({
    super.key,
    required this.label,
    this.kind = LearnStatusKind.notStarted,
  });

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    late final Color bg;
    late final Color fg;
    late final Color border;

    switch (kind) {
      case LearnStatusKind.completed:
        bg = LearnCategories.progress.soft(c.isDark);
        fg = LearnCategories.progress.ink(c.isDark);
        border = LearnCategories.progress.solid.withValues(alpha: 0.45);
      case LearnStatusKind.inProgress:
        bg = LearnCategories.formula.soft(c.isDark);
        fg = LearnCategories.formula.ink(c.isDark);
        border = LearnCategories.formula.solid.withValues(alpha: 0.45);
      case LearnStatusKind.info:
        bg = LearnCategories.video.soft(c.isDark);
        fg = LearnCategories.video.ink(c.isDark);
        border = LearnCategories.video.solid.withValues(alpha: 0.45);
      case LearnStatusKind.error:
        bg = LearnCategories.flashcards.soft(c.isDark);
        fg = LearnCategories.flashcards.ink(c.isDark);
        border = LearnCategories.flashcards.solid.withValues(alpha: 0.45);
      case LearnStatusKind.notStarted:
        bg = c.surfaceElevated;
        fg = c.textSecondary;
        border = c.divider;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: border, width: 1.0),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: fg,
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.25,
        ),
      ),
    );
  }
}

/// Controlled LearnFilterChip.
class LearnFilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onSelected;
  final IconData? icon;
  final LearnCategoryColor? category;

  const LearnFilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
    this.icon,
    this.category,
  });

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final activeCat = category ?? LearnCategories.quiz;
    final activeBg = c.glassSkeuoDraft ? c.primary : activeCat.solid;
    final activeFg = c.glassSkeuoDraft ? c.onPrimary : activeCat.onSolid;
    final bg = selected ? activeBg : c.surface;
    final fg = selected ? activeFg : c.textSecondary;
    final border = selected ? activeBg : c.divider;

    return LearnTactileCard(
      onTap: onSelected,
      pressedScale: 0.945,
      borderRadius: BorderRadius.circular(11),
      glowColor: activeBg,
      ambientEmission: selected ? 0.20 : 0.0,
      child: AnimatedContainer(
        duration: LearnMotion.releaseDuration,
        curve: LearnMotion.standardCurve,
        constraints: const BoxConstraints(minHeight: 38),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: border, width: 1.0),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 14, color: fg),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: TextStyle(
                color: fg,
                fontSize: 12.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// LearnSearchField / SearchField using Input Surface (#1B293B dark / #FFFFFF light).
class LearnSearchField extends StatelessWidget {
  final TextEditingController controller;
  final String hintText;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onClear;

  const LearnSearchField({
    super.key,
    required this.controller,
    required this.hintText,
    this.onChanged,
    this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final innerRow = Row(
      children: [
        Icon(CupertinoIcons.search, size: 18, color: c.textMuted),
        const SizedBox(width: 10),
        Expanded(
          child: TextField(
            controller: controller,
            onChanged: onChanged,
            style: TextStyle(
              color: c.textPrimary,
              fontSize: 14.5,
              fontWeight: FontWeight.w500,
            ),
            decoration: InputDecoration(
              isDense: true,
              border: InputBorder.none,
              hintText: hintText,
              hintStyle: TextStyle(
                color: c.textMuted,
                fontSize: 13.5,
                fontWeight: FontWeight.w400,
              ),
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
            behavior: HitTestBehavior.opaque,
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Icon(
                CupertinoIcons.xmark_circle_fill,
                size: 17,
                color: c.textMuted,
              ),
            ),
          ),
      ],
    );

    if (c.glassSkeuoDraft) {
      return LiquidGlass(
        materialLevel: 1,
        blur: 16.0,
        refractStrength: 8.0,
        chromaticStrength: 0.55,
        borderRadius: BorderRadius.circular(24),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: innerRow,
      );
    }

    return Container(
      constraints: const BoxConstraints(minHeight: 46),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: c.inputBackground,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.divider, width: 1.0),
      ),
      child: innerRow,
    );
  }
}

typedef SearchField = LearnSearchField;

/// LearnSectionHeader / SectionHeader.
class LearnSectionHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Color? actionColor;
  final EdgeInsetsGeometry padding;

  const LearnSectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.actionLabel,
    this.onAction,
    this.actionColor,
    this.padding = const EdgeInsets.only(top: 20, bottom: 10),
  });

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: LearnTypography.sectionTitle(c),
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(subtitle!, style: LearnTypography.caption(c)),
                ],
              ],
            ),
          ),
          if (actionLabel != null && onAction != null)
            CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size(44, 32),
              onPressed: onAction,
              child: Text(
                actionLabel!,
                style: TextStyle(
                  color: actionColor ?? LearnCategories.video.ink(c.isDark),
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

typedef SectionHeader = LearnSectionHeader;

/// ProgressCard (Section 7.1): Neutral card surface with cover-image/icon slot,
/// controlled category accent, and primary Resume/Continue button.
class ProgressCard extends StatelessWidget {
  final String headerLabel;
  final String subjectTitle;
  final String chapterTitle;
  final double progressRatio;
  final String statusLabel;
  final IconData icon;
  final Color iconAccentColor;
  final LearnCategoryColor? category;
  final String? imageUrl;
  final VoidCallback onTap;

  const ProgressCard({
    super.key,
    required this.headerLabel,
    required this.subjectTitle,
    required this.chapterTitle,
    required this.progressRatio,
    required this.statusLabel,
    required this.icon,
    required this.iconAccentColor,
    this.category,
    this.imageUrl,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final cat = category ?? LearnCategories.notes;
    final pct = (progressRatio.clamp(0.0, 1.0) * 100).round();
    final isComplete = pct >= 100;
    final barColor = c.glassSkeuoDraft
        ? (isComplete ? c.success : c.primary)
        : (isComplete ? LearnCategories.progress.solid : cat.solid);

    if (c.glassSkeuoDraft) {
      return LearnTactileCard(
        onTap: onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: Stack(
            children: [
              if (imageUrl != null && imageUrl!.startsWith('assets/'))
                Positioned.fill(
                  child: Opacity(
                    opacity: c.isDark ? 0.24 : 0.14,
                    child: Image.asset(imageUrl!, fit: BoxFit.cover),
                  ),
                ),
              BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                child: Container(
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: c.isDark
                          ? [const Color(0xBC262D38), const Color(0xDD151921)]
                          : [const Color(0xE0FFFFFF), const Color(0xC8EEF1F6)],
                    ),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: c.isDark ? const Color(0x28FFFFFF) : const Color(0xCCFFFFFF),
                      width: 1.1,
                    ),
                  ),
                  child: Row(
                    children: [
                      LearnCoverThumb(
                        imageUrl: imageUrl,
                        fallbackIcon: icon,
                        category: cat,
                        badgeText: subjectTitle,
                        width: 84,
                        height: 84,
                        radius: 13,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(headerLabel, style: LearnTypography.title(c)),
                                      const SizedBox(height: 2),
                                      Text(chapterTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: LearnTypography.caption(c)),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  width: 36,
                                  height: 36,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    gradient: LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: [Color.lerp(c.primary, Colors.white, 0.25)!, c.primary, c.primaryPressed],
                                    ),
                                    border: Border.all(color: const Color(0x44FFFFFF)),
                                    boxShadow: [BoxShadow(color: c.primary.withValues(alpha: 0.4), offset: const Offset(0, 4), blurRadius: 8)],
                                  ),
                                  child: const Icon(CupertinoIcons.play_arrow_solid, size: 15, color: Colors.white),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(child: AnimatedProgressBar(value: progressRatio.clamp(0.06, 1.0), height: 6.5, color: c.success)),
                                const SizedBox(width: 10),
                                Text('$pct%', style: TextStyle(color: c.textPrimary, fontSize: 12, fontWeight: FontWeight.w700, fontFeatures: const [FontFeature.tabularFigures()])),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(statusLabel, style: TextStyle(color: c.textMuted, fontSize: 11.5, fontWeight: FontWeight.w500)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return LearnSurface(
      padding: const EdgeInsets.all(14),
      radius: 16,
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          LearnCoverThumb(
            imageUrl: imageUrl,
            fallbackIcon: icon,
            category: cat,
            badgeText: subjectTitle,
            width: 82,
            height: 82,
            radius: 12,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(headerLabel, style: LearnTypography.title(c)),
                          const SizedBox(height: 2),
                          Text(
                            chapterTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: LearnTypography.caption(c),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: cat.solid,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        CupertinoIcons.play_arrow_solid,
                        size: 16,
                        color: cat.onSolid,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: AnimatedProgressBar(
                        value: progressRatio.clamp(0.06, 1.0),
                        height: 6.5,
                        color: barColor,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      '$pct%',
                      style: TextStyle(
                        color: c.textPrimary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  statusLabel,
                  style: TextStyle(
                    color: isComplete
                        ? LearnCategories.progress.ink(c.isDark)
                        : c.textMuted,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// SubjectCard - Interactive Enrolled Subject tile with cover-image slot.
/// Expands smoothly when selected (isSelected = true) and stays compact when unselected!
class SubjectCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color iconAccentColor;
  final LearnCategoryColor? category;
  final String? imageUrl;
  final bool isBookmarked;
  final bool isSelected;
  final GlobalKey? coverKey;
  final VoidCallback onTap;

  const SubjectCard({
    super.key,
    required this.title,
    required this.icon,
    required this.iconAccentColor,
    this.category,
    this.imageUrl,
    this.isBookmarked = false,
    this.isSelected = false,
    this.coverKey,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final cat = category ?? LearnCategories.notes;
    final boxSize = isSelected ? 74.0 : 58.0;
    final tileWidth = isSelected ? 86.0 : 70.0;

    return LearnTactileCard(
      onTap: onTap,
      pressedScale: 0.96,
      child: AnimatedContainer(
        duration: LearnMotion.switchDuration,
        curve: LearnMotion.standardCurve,
        width: tileWidth,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            AnimatedContainer(
              key: coverKey,
              duration: LearnMotion.switchDuration,
              curve: LearnMotion.standardCurve,
              width: boxSize,
              height: boxSize,
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: BorderRadius.circular(isSelected ? 16 : 13),
                border: Border.all(
                  color: isSelected ? cat.solid : c.divider,
                  width: isSelected ? 2.0 : 1.0,
                ),
              ),
              padding: const EdgeInsets.all(3),
              child: LearnCoverThumb(
                imageUrl: imageUrl,
                fallbackIcon: icon,
                category: cat,
                radius: isSelected ? 12 : 10,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: isSelected ? c.textPrimary : c.textSecondary,
                fontSize: isSelected ? 12 : 11,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// CourseCard (Section 7.2): Neutral card body, slim category strip, cover-image slot,
/// clear course title, readable description, muted status badge, bookmark, and Enroll action.
class CourseCard extends StatelessWidget {
  final String courseCode;
  final String title;
  final String description;
  final String statusLabel;
  final LearnStatusKind statusKind;
  final IconData icon;
  final Color iconAccentColor;
  final LearnCategoryColor? category;
  final String? imageUrl;
  final int chapterCount;
  final int quizCount;
  final String notesLabel;
  final String lecturerLabel;
  final bool isBookmarked;
  final bool isEnrolled;
  final VoidCallback onTap;
  final VoidCallback? onToggleBookmark;
  final VoidCallback? onToggleEnroll;

  const CourseCard({
    super.key,
    required this.courseCode,
    required this.title,
    required this.description,
    required this.statusLabel,
    required this.statusKind,
    required this.icon,
    required this.iconAccentColor,
    this.category,
    this.imageUrl,
    required this.chapterCount,
    required this.quizCount,
    required this.notesLabel,
    required this.lecturerLabel,
    required this.isBookmarked,
    this.isEnrolled = false,
    required this.onTap,
    this.onToggleBookmark,
    this.onToggleEnroll,
  });

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final cat = category ?? LearnCategories.notes;

    if (c.glassSkeuoDraft) {
      return LearnTactileCard(
        onTap: onTap,
        child: Container(
          height: 138,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: c.isDark
                  ? [const Color(0xFF232934), const Color(0xFF171B23)]
                  : [const Color(0xFFFFFFFF), const Color(0xFFF0F3F8)],
            ),
            borderRadius: BorderRadius.circular(17),
            border: Border.all(color: c.divider, width: 1.0),
            boxShadow: [
              BoxShadow(
                color: c.isDark ? const Color(0x66000000) : const Color(0x1E1E293B),
                offset: const Offset(0, 6),
                blurRadius: 14,
                spreadRadius: -2,
              ),
            ],
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: 118,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    LearnCoverThumb(
                      imageUrl: imageUrl,
                      fallbackIcon: icon,
                      category: cat,
                      width: 118,
                      height: 138,
                      radius: 0,
                    ),
                    Positioned(
                      top: 8,
                      left: 6,
                      right: 6,
                      child: Center(
                        child: GestureDetector(
                          onTap: onToggleEnroll,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(99),
                            child: BackdropFilter(
                              filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                                decoration: BoxDecoration(
                                  color: isEnrolled
                                      ? c.success.withValues(alpha: 0.88)
                                      : const Color(0xBF151922),
                                  borderRadius: BorderRadius.circular(99),
                                  border: Border.all(color: const Color(0x3DFFFFFF), width: 0.6),
                                ),
                                child: Text(
                                  isEnrolled ? 'Enrolled' : 'Not Enrolled',
                                  maxLines: 1,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 6.8,
                                    fontWeight: FontWeight.w400,
                                    letterSpacing: 0.1,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(13, 10, 12, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: c.textPrimary, fontSize: 14, fontWeight: FontWeight.w700, letterSpacing: -0.25),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: c.textSecondary, fontSize: 11.5, height: 1.32),
                      ),
                      const Spacer(),
                      Text(
                        '$chapterCount Ch · $quizCount Quiz · $notesLabel',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        lecturerLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: c.textMuted, fontSize: 10.5, fontWeight: FontWeight.w500),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return LearnTactileCard(
      onTap: onTap,
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: c.divider, width: 1.0),
        ),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Slim 4px category accent strip (Section 7.2)
              Container(width: 4, color: cat.solid),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          LearnCoverThumb(
                            imageUrl: imageUrl,
                            fallbackIcon: icon,
                            category: cat,
                            badgeText: courseCode,
                            width: 56,
                            height: 56,
                            radius: 10,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    StatusBadge(
                                      label: statusLabel,
                                      kind: statusKind,
                                    ),
                                    const Spacer(),
                                    if (onToggleBookmark != null)
                                      GestureDetector(
                                        onTap: onToggleBookmark,
                                        behavior: HitTestBehavior.opaque,
                                        child: Padding(
                                          padding: const EdgeInsets.only(
                                            left: 8,
                                            bottom: 2,
                                          ),
                                          child: Icon(
                                            isBookmarked
                                                ? CupertinoIcons.bookmark_fill
                                                : CupertinoIcons.bookmark,
                                            size: 17,
                                            color: isBookmarked
                                                ? LearnCategories.saved
                                                    .ink(c.isDark)
                                                : c.textMuted,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: LearnTypography.title(c),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  description,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: LearnTypography.caption(c),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 7),
                      Row(
                        children: [
                          Expanded(
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                _metaChip(c, '$chapterCount Ch'),
                                _metaChip(c, '$quizCount Quiz'),
                                _metaChip(c, notesLabel),
                              ],
                            ),
                          ),
                          if (onToggleEnroll != null) ...[
                            const SizedBox(width: 8),
                            GestureDetector(
                              onTap: onToggleEnroll,
                              behavior: HitTestBehavior.opaque,
                              child: AnimatedContainer(
                                duration: LearnMotion.switchDuration,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 11,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: isEnrolled
                                      ? LearnCategories.progress.soft(c.isDark)
                                      : cat.solid,
                                  borderRadius: BorderRadius.circular(9),
                                  border: Border.all(
                                    color: isEnrolled
                                        ? LearnCategories.progress.solid
                                            .withValues(alpha: 0.45)
                                        : cat.solid,
                                    width: 1.0,
                                  ),
                                ),
                                child: Text(
                                  isEnrolled ? 'Enrolled' : 'Enroll',
                                  style: TextStyle(
                                    color: isEnrolled
                                        ? LearnCategories.progress.ink(c.isDark)
                                        : cat.onSolid,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        lecturerLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: LearnTypography.metadata(c),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _metaChip(LearnColors c, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7.5, vertical: 3),
      decoration: BoxDecoration(
        color: c.surfaceElevated,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: c.textSecondary,
          fontSize: 11,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

/// StudyNoteCard / ChapterCard (Section 6): Neutral surface with small Teal icon block.
class StudyNoteCard extends StatelessWidget {
  final int orderNumber;
  final String title;
  final String subtitle;
  final IconData icon;
  final Color? iconAccentColor;
  final bool isCompleted;
  final bool isBookmarked;
  final VoidCallback onTap;
  final VoidCallback? onToggleBookmark;

  const StudyNoteCard({
    super.key,
    required this.orderNumber,
    required this.title,
    required this.subtitle,
    this.icon = CupertinoIcons.doc_text_fill,
    this.iconAccentColor,
    this.isCompleted = false,
    this.isBookmarked = false,
    required this.onTap,
    this.onToggleBookmark,
  });

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final cat = isCompleted ? LearnCategories.progress : LearnCategories.notes;
    return LearnSurface(
      padding: const EdgeInsets.all(13),
      radius: 15,
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: cat.soft(c.isDark),
              borderRadius: BorderRadius.circular(11),
              border: Border.all(
                color: cat.solid.withValues(alpha: 0.45),
                width: 1.0,
              ),
            ),
            alignment: Alignment.center,
            child: Icon(
              isCompleted ? CupertinoIcons.checkmark_alt : icon,
              size: 19,
              color: cat.ink(c.isDark),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: LearnTypography.caption(c),
                ),
              ],
            ),
          ),
          if (onToggleBookmark != null)
            IconButton(
              onPressed: onToggleBookmark,
              icon: Icon(
                isBookmarked
                    ? CupertinoIcons.bookmark_fill
                    : CupertinoIcons.bookmark,
                size: 18,
                color: isBookmarked
                    ? LearnCategories.saved.ink(c.isDark)
                    : c.textMuted,
              ),
            )
          else
            Icon(CupertinoIcons.chevron_right, size: 16, color: c.textMuted),
        ],
      ),
    );
  }
}

typedef ChapterCard = StudyNoteCard;

/// VideoLessonCard (Section 6): Neutral surface with Blue video icon block.
class VideoLessonCard extends StatelessWidget {
  final String title;
  final String durationLabel;
  final double progress;
  final VoidCallback onTap;

  const VideoLessonCard({
    super.key,
    required this.title,
    required this.durationLabel,
    this.progress = 0.0,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    return LearnSurface(
      padding: const EdgeInsets.all(14),
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 52,
            height: 42,
            decoration: BoxDecoration(
              color: LearnCategories.video.soft(c.isDark),
              borderRadius: BorderRadius.circular(11),
              border: Border.all(
                color: LearnCategories.video.solid.withValues(alpha: 0.45),
                width: 1.0,
              ),
            ),
            child: Icon(
              CupertinoIcons.play_fill,
              size: 18,
              color: LearnCategories.video.ink(c.isDark),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: LearnTypography.title(c).copyWith(fontSize: 15),
                ),
                const SizedBox(height: 4),
                Text(durationLabel, style: LearnTypography.metadata(c)),
                if (progress > 0) ...[
                  const SizedBox(height: 6),
                  AnimatedProgressBar(
                    value: progress,
                    height: 5,
                    color: LearnCategories.video.solid,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(CupertinoIcons.chevron_right, size: 16, color: c.textMuted),
        ],
      ),
    );
  }
}

/// QuizCard (Section 7.1): Neutral card surface, cover-image slot (`LearnCoverThumb`),
/// small Violet quiz marker (not a giant bright purple block!), and compact action trigger.
class QuizCard extends StatelessWidget {
  final String subjectLabel;
  final String chapterTitle;
  final String semesterLabel;
  final double progressRatio;
  final String statusLabel;
  final bool isCompleted;
  final IconData icon;
  final Color iconAccentColor;
  final String? imageUrl;
  final VoidCallback onTap;

  const QuizCard({
    super.key,
    required this.subjectLabel,
    required this.chapterTitle,
    required this.semesterLabel,
    required this.progressRatio,
    required this.statusLabel,
    required this.isCompleted,
    required this.icon,
    required this.iconAccentColor,
    this.imageUrl,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final pct = (progressRatio.clamp(0.0, 1.0) * 100).round();
    final cat = c.glassSkeuoDraft
        ? LearnCategoryColor(
            solid: isCompleted ? c.success : c.primary,
            onSolid: Colors.white,
            softDark: c.primarySoft,
            softLight: c.primarySoft,
            inkDark: isCompleted ? c.success : c.primary,
            inkLight: isCompleted ? c.success : c.primary,
          )
        : (isCompleted ? LearnCategories.progress : LearnCategories.quiz);

    return LearnSurface(
      padding: const EdgeInsets.all(11),
      radius: 16,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            children: [
              LearnCoverThumb(
                imageUrl: imageUrl,
                fallbackIcon: icon,
                category: cat,
                badgeText: subjectLabel,
                width: double.infinity,
                height: 78,
                radius: 11,
              ),
              Positioned(
                top: 6,
                right: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2.5,
                  ),
                  decoration: BoxDecoration(
                    color: cat.solid,
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Text(
                    isCompleted ? 'DONE' : 'QUIZ',
                    style: TextStyle(
                      color: cat.onSolid,
                      fontSize: 9,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Text(
            chapterTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: c.textPrimary,
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            semesterLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: LearnTypography.metadata(c),
          ),
          const Spacer(),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: AnimatedProgressBar(
                            value: progressRatio.clamp(0.08, 1.0),
                            height: 6,
                            color: cat.solid,
                          ),
                        ),
                        if (!isCompleted) ...[
                          const SizedBox(width: 5),
                          Text(
                            '$pct%',
                            style: TextStyle(
                              color: c.textSecondary,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      statusLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: cat.ink(c.isDark),
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: cat.solid,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(
                  CupertinoIcons.play_arrow_solid,
                  size: 14,
                  color: cat.onSolid,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// FormulaCard / LearnFormulaCard (Section 7.4):
/// Neutral card surface, small Amber icon + label, clean single-layer neutral formula block
/// (zero nested brown/orange/yellow frames!), preserving FormattedStudyText math rendering.
class LearnFormulaCard extends StatelessWidget {
  final String title;
  final String expression;
  final String subjectTitle;
  final String chapterTitle;
  final IconData icon;
  final Color? iconAccentColor;
  final VoidCallback onTap;

  const LearnFormulaCard({
    super.key,
    required this.title,
    required this.expression,
    required this.subjectTitle,
    required this.chapterTitle,
    this.icon = CupertinoIcons.function,
    this.iconAccentColor,
    required this.onTap,
  });

  String _ensureMathDelimiters(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return trimmed;
    if (trimmed.contains(r'$') ||
        trimmed.contains(r'\(') ||
        trimmed.contains(r'\[')) {
      return trimmed;
    }
    if (trimmed.contains('\\') ||
        trimmed.contains('^') ||
        trimmed.contains('_') ||
        trimmed.contains('=')) {
      return '\$$trimmed\$';
    }
    return trimmed;
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final formattedFormula = _ensureMathDelimiters(expression);

    return LearnSurface(
      padding: const EdgeInsets.all(14),
      radius: 15,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: LearnCategories.formula.soft(c.isDark),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  icon,
                  size: 14.5,
                  color: LearnCategories.formula.ink(c.isDark),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  '$subjectTitle - $chapterTitle',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: LearnCategories.formula.ink(c.isDark),
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          if (formattedFormula.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: c.surfaceElevated,
                borderRadius: BorderRadius.circular(10),
              ),
              child: FormattedStudyText(
                text: formattedFormula,
                baseStyle: LearnTypography.mono(c),
                colors: c,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

typedef FormulaCard = LearnFormulaCard;

/// LearnSettingsTile (Section 7.5): Neutral surface with small semantic icon badge.
class LearnSettingsTile extends StatelessWidget {
  final IconData icon;
  final Color? iconColor;
  final LearnCategoryColor? category;
  final String title;
  final String? subtitle;
  final String? trailingValue;
  final VoidCallback onTap;

  const LearnSettingsTile({
    super.key,
    required this.icon,
    this.iconColor,
    this.category,
    required this.title,
    this.subtitle,
    this.trailingValue,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final cat = category ?? LearnCategories.profile;

    return LearnSurface(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      radius: 14,
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: cat.soft(c.isDark),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, size: 17, color: cat.ink(c.isDark)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: LearnTypography.caption(c),
                  ),
                ],
              ],
            ),
          ),
          if (trailingValue != null && trailingValue!.isNotEmpty) ...[
            const SizedBox(width: 8),
            Text(
              trailingValue!,
              style: TextStyle(
                color: c.textSecondary,
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
          const SizedBox(width: 6),
          Icon(CupertinoIcons.chevron_right, size: 15, color: c.textMuted),
        ],
      ),
    );
  }
}

/// EmptyState / LearnEmptyState.
class LearnEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final LearnCategoryColor? category;

  const LearnEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
    this.category,
  });

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final cat = category ?? LearnCategories.quiz;
    if (c.glassSkeuoDraft) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        decoration: BoxDecoration(
          color: c.surface.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: c.divider.withValues(alpha: 0.85), width: 1.0),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 22, color: c.textMuted),
            const SizedBox(height: 10),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: c.textMuted,
                fontSize: 12.2,
                height: 1.4,
              ),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 14),
              GestureDetector(
                onTap: onAction,
                behavior: HitTestBehavior.opaque,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: c.surfaceElevated,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: c.border, width: 1.0),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        actionLabel!,
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 12.2,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        CupertinoIcons.chevron_forward,
                        size: 12.5,
                        color: c.textSecondary,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      );
    }
    return LearnSurface(
      padding: const EdgeInsets.all(20),
      radius: 16,
      child: Column(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: cat.soft(c.isDark),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 21, color: cat.ink(c.isDark)),
          ),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: LearnTypography.title(c),
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: LearnTypography.caption(c),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 14),
            CloudeXPrimaryButton(
              label: actionLabel!,
              backgroundColor: cat.solid,
              foregroundColor: cat.onSolid,
              onPressed: onAction,
            ),
          ],
        ],
      ),
    );
  }
}

typedef EmptyState = LearnEmptyState;

/// LoadingState / LearnLoadingState.
class LearnLoadingState extends StatelessWidget {
  final String? label;

  const LearnLoadingState({super.key, this.label});

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CupertinoActivityIndicator(color: c.primary, radius: 13),
          if (label != null && label!.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(label!, style: LearnTypography.caption(c)),
          ],
        ],
      ),
    );
  }
}

typedef LoadingState = LearnLoadingState;

/// Restored Water-Drop Curved-Bump 5-Tab Bottom Navigation Bar!
/// When a tab is tapped, the curved water-drop bump glides to that tab and
/// the active circular icon enlarges with its controlled category accent.
class LearnBottomNavItemData {
  final IconData icon;
  final IconData activeIcon;
  final String label;
  final LearnCategoryColor category;

  const LearnBottomNavItemData({
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.category,
  });
}

class LearnBottomNavigationBar extends StatefulWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;
  final List<LearnBottomNavItemData> items;

  const LearnBottomNavigationBar({
    super.key,
    required this.currentIndex,
    required this.onTap,
    required this.items,
  });

  @override
  State<LearnBottomNavigationBar> createState() =>
      _LearnBottomNavigationBarState();
}

class _WaterWavePulse {
  final double originX;
  final double startTimeSec;
  final Color color;
  final double durationSec;

  const _WaterWavePulse({
    required this.originX,
    required this.startTimeSec,
    required this.color,
    this.durationSec = 1.95,
  });

  double progressAt(double nowSec) =>
      ((nowSec - startTimeSec) / durationSec).clamp(0.0, 1.0);
}

class _LearnBottomNavigationBarState extends State<LearnBottomNavigationBar>
    with SingleTickerProviderStateMixin {
  double? _dragIndex;
  int? _lastHapticIndex;
  final List<_WaterWavePulse> _waves = <_WaterWavePulse>[];
  Ticker? _waveTicker;
  double _clockSec = 0.0;

  @override
  void dispose() {
    _waveTicker?.dispose();
    super.dispose();
  }

  void _ensureWaveTicker() {
    if (_waveTicker != null) {
      if (!_waveTicker!.isActive) _waveTicker!.start();
      return;
    }
    _waveTicker = createTicker((elapsed) {
      _clockSec = elapsed.inMicroseconds / 1000000.0;
      _waves.removeWhere((w) => (_clockSec - w.startTimeSec) >= w.durationSec);
      if (_waves.isEmpty) {
        _waveTicker?.stop();
      }
      if (mounted) setState(() {});
    })..start();
  }

  void _spawnWaterWave(double originX, Color color, {required bool enabled}) {
    if (!enabled) {
      if (_waves.isNotEmpty) {
        _waves.clear();
        _waveTicker?.stop();
        setState(() {});
      }
      return;
    }
    if (_waveTicker == null || !_waveTicker!.isActive) {
      _clockSec = 0.0;
      _waveTicker?.dispose();
      _waveTicker = null;
    }
    // Keep up to 6 concurrent overlapping waves so rapid taps never cut off prior ripples.
    if (_waves.length >= 6) {
      _waves.removeAt(0);
    }
    _waves.add(_WaterWavePulse(
      originX: originX,
      startTimeSec: _clockSec,
      color: color,
      durationSec: 1.95,
    ));
    _ensureWaveTicker();
    setState(() {});
  }

  /// Evaluates combined vertical wave height and surface slope at [x] from all
  /// active overlapping water pulses (strong at impact, decaying smoothly to 0).
  ({double height, double slope}) _sampleWaveAt(double x, double barWidth) {
    if (_waves.isEmpty) return (height: 0.0, slope: 0.0);
    final maxRadius = math.max(barWidth * 0.92, 220.0);
    const wavelength = 46.0;
    double totalH = 0.0;
    double totalSlope = 0.0;

    for (final w in _waves) {
      final t = w.progressAt(_clockSec);
      if (t <= 0.0 || t >= 1.0) continue;
      final dx = x - w.originX;
      final dist = dx.abs();
      // Decelerating circular wavefront radius (fast initial spread, slow settle)
      final eased = 1.0 - math.exp(-2.65 * t);
      final frontR = maxRadius * eased;
      // Exponential amplitude decay: strong at start, softly fading at end
      final timeDecay = math.exp(-2.85 * t) * (1.0 - t);
      // Spatial attenuation with distance from stone drop point
      final distDecay = math.exp(-dist / (maxRadius * 0.72));

      // Localized wave packet trailing slightly behind the leading wavefront
      final delta = frontR - dist;
      if (delta < -28.0) continue;
      final packetEnv = math.exp(-math.pow((delta - 18.0) / 56.0, 2));
      final phase = (delta / wavelength) * math.pi * 2.0;

      // Impact dip at origin for first ~200ms, followed by smooth sinusoidal swell
      final impactDip = dist < 24.0
          ? -math.exp(-t * 14.0) * math.sin(t * math.pi * 5.0) * 0.65
          : 0.0;
      final h = (math.sin(phase) * packetEnv * timeDecay * distDecay) + impactDip;
      final sign = dx >= 0 ? 1.0 : -1.0;
      final s = math.cos(phase) * packetEnv * timeDecay * distDecay * sign;

      totalH += h;
      totalSlope += s;
    }

    return (
      height: totalH.clamp(-1.35, 1.35),
      slope: totalSlope.clamp(-1.2, 1.2),
    );
  }

  double _xToTabIndex(double localX, double horizontalInset, double slotWidth) {
    final raw = (localX - horizontalInset) / slotWidth - 0.5;
    return raw.clamp(0.0, (widget.items.length - 1).toDouble());
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final reduce = LearnMotion.reduceMotion(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    bool fluidEnabled = true;
    bool realGlass = false;
    try {
      final appearance = context.watch<AppearanceService>();
      fluidEnabled = appearance.fluidTouchEffects;
      realGlass = appearance.realLiquidGlass;
    } catch (_) {}

    final waveEffectActive = fluidEnabled && !reduce;
    if (!waveEffectActive && _waves.isNotEmpty) {
      _waves.clear();
      _waveTicker?.stop();
    }

    const totalHeight = 58.0;
    final items = widget.items;
    final currentIndex = widget.currentIndex;
    final glassBlur = realGlass ? 2.0 : 12.0;
    final glassAlpha = realGlass
        ? (isDark ? 0.14 : 0.22)
        : (isDark ? 0.42 : 0.68);

    return Container(
      color: Colors.transparent,
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        bottomInset > 0 ? bottomInset + 4 : 10,
      ),
      child: Align(
        alignment: Alignment.center,
        heightFactor: 1.0,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: SizedBox(
            height: totalHeight,
            child: LayoutBuilder(
              builder: (context, constraints) {
                const horizontalInset = 6.0;
                final barWidth = constraints.maxWidth;
                final usableWidth = barWidth - (horizontalInset * 2);
                final slotWidth = usableWidth / items.length;
                final targetPos = _dragIndex ?? currentIndex.toDouble();

                Widget buildUnifiedBar(double animIndex) {
                  final activeLeft = horizontalInset +
                      (slotWidth *
                          animIndex.clamp(0.0, (items.length - 1).toDouble()));
                  final lowIdx = animIndex.floor().clamp(0, items.length - 1);
                  final highIdx = animIndex.ceil().clamp(0, items.length - 1);
                  final t = (animIndex - lowIdx).clamp(0.0, 1.0);
                  final nearestIdx = animIndex.round().clamp(0, items.length - 1);
                  final activeColor = Color.lerp(
                        items[lowIdx].category.solid,
                        items[highIdx].category.solid,
                        t,
                      ) ??
                      items[nearestIdx].category.solid;

                  return GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onHorizontalDragStart: (details) {
                      final idx = _xToTabIndex(
                        details.localPosition.dx,
                        horizontalInset,
                        slotWidth,
                      );
                      _lastHapticIndex = idx.round();
                      setState(() => _dragIndex = idx);
                    },
                    onHorizontalDragUpdate: (details) {
                      final idx = _xToTabIndex(
                        details.localPosition.dx,
                        horizontalInset,
                        slotWidth,
                      );
                      final rounded = idx.round();
                      if (_lastHapticIndex != rounded) {
                        _lastHapticIndex = rounded;
                        HapticFeedback.selectionClick();
                      }
                      setState(() => _dragIndex = idx);
                    },
                    onHorizontalDragEnd: (_) {
                      final snapped = (_dragIndex ?? currentIndex.toDouble())
                          .round()
                          .clamp(0, items.length - 1);
                      final centerX =
                          horizontalInset + slotWidth * (snapped + 0.5);
                      _spawnWaterWave(
                        centerX,
                        items[snapped].category.solid,
                        enabled: waveEffectActive,
                      );
                      setState(() => _dragIndex = null);
                      if (snapped != currentIndex) {
                        widget.onTap(snapped);
                      }
                    },
                    onHorizontalDragCancel: () =>
                        setState(() => _dragIndex = null),
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black
                                .withValues(alpha: isDark ? 0.30 : 0.09),
                            blurRadius: 20,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: OpticalGlassBackdrop(
                          blur: glassBlur,
                          dpr: MediaQuery.devicePixelRatioOf(context),
                          cornerRadiusDp: 999.0,
                          isDark: isDark,
                          tintColor: (isDark
                                  ? const Color(0xFF141824)
                                  : Colors.white)
                              .withValues(alpha: realGlass ? 0.08 : glassAlpha),
                          opticalMode: realGlass,
                          child: Container(
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF151822)
                                      .withValues(alpha: glassAlpha)
                                  : Colors.white.withValues(alpha: glassAlpha),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: isDark
                                    ? Colors.white.withValues(alpha: 0.14)
                                    : Colors.black.withValues(alpha: 0.08),
                                width: 0.9,
                              ),
                            ),
                            child: Stack(
                              children: [
                                // Multi-wave concentric water ripples (never cut off on rapid taps)
                                if (waveEffectActive && _waves.isNotEmpty)
                                  Positioned.fill(
                                    child: IgnorePointer(
                                      child: CustomPaint(
                                        painter: _WaterWaveRipplePainter(
                                          waves: List<_WaterWavePulse>.of(_waves),
                                          nowSec: _clockSec,
                                          isDark: isDark,
                                        ),
                                      ),
                                    ),
                                  ),
                                // Single smooth gliding active indicator inside the unified capsule
                                Positioned(
                                  left: activeLeft,
                                  top: 5,
                                  bottom: 5,
                                  width: slotWidth,
                                  child: IgnorePointer(
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: activeColor.withValues(
                                            alpha: isDark ? 0.18 : 0.14),
                                        borderRadius: BorderRadius.circular(999),
                                      ),
                                    ),
                                  ),
                                ),
                                // Unified borderless tab row — all buttons physically ride the water wave!
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: horizontalInset,
                                  ),
                                  child: Row(
                                    children: [
                                      for (int i = 0; i < items.length; i++)
                                        Expanded(
                                          child: Builder(
                                            builder: (context) {
                                              final tabCenterX =
                                                  horizontalInset +
                                                      slotWidth * (i + 0.5);
                                              final sample = waveEffectActive
                                                  ? _sampleWaveAt(
                                                      tabCenterX, barWidth)
                                                  : (height: 0.0, slope: 0.0);
                                              final dy = -sample.height * 4.6;
                                              final scale = (1.0 +
                                                      sample.height * 0.055)
                                                  .clamp(0.92, 1.09);
                                              final tiltRad =
                                                  sample.slope * 0.055;

                                              final tabContent = SizedBox(
                                                height: totalHeight,
                                                child: Column(
                                                  mainAxisAlignment:
                                                      MainAxisAlignment.center,
                                                  children: [
                                                    Icon(
                                                      nearestIdx == i
                                                          ? items[i].activeIcon
                                                          : items[i].icon,
                                                      size: nearestIdx == i
                                                          ? 21
                                                          : 19,
                                                      color: nearestIdx == i
                                                          ? items[i]
                                                              .category
                                                              .solid
                                                          : c.textMuted,
                                                    ),
                                                    const SizedBox(height: 2),
                                                    Text(
                                                      items[i].label,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        fontSize: 10.5,
                                                        height: 1.1,
                                                        fontWeight:
                                                            nearestIdx == i
                                                                ? FontWeight.w700
                                                                : FontWeight.w500,
                                                        color: nearestIdx == i
                                                            ? c.textPrimary
                                                            : c.textMuted,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              );

                                              return Semantics(
                                                button: true,
                                                selected: nearestIdx == i,
                                                label: '${items[i].label} tab',
                                                child: GestureDetector(
                                                  behavior:
                                                      HitTestBehavior.opaque,
                                                  onTap: () {
                                                    HapticFeedback.lightImpact();
                                                    _spawnWaterWave(
                                                      tabCenterX,
                                                      items[i].category.solid,
                                                      enabled: waveEffectActive,
                                                    );
                                                    widget.onTap(i);
                                                  },
                                                  child: (dy.abs() < 0.02 &&
                                                          tiltRad.abs() < 0.001)
                                                      ? tabContent
                                                      : Transform.translate(
                                                          offset: Offset(0, dy),
                                                          child:
                                                              Transform.rotate(
                                                            angle: tiltRad,
                                                            child:
                                                                Transform.scale(
                                                              scale: scale,
                                                              child: tabContent,
                                                            ),
                                                          ),
                                                        ),
                                                ),
                                              );
                                            },
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }

                if (_dragIndex != null || reduce) {
                  return buildUnifiedBar(targetPos);
                }

                return TweenAnimationBuilder<double>(
                  tween: Tween<double>(end: targetPos),
                  duration: const Duration(milliseconds: 280),
                  curve: Curves.easeOutCubic,
                  builder: (context, animIndex, _) => buildUnifiedBar(animIndex),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Realistic superposed stone-in-water concentric wave painter:
/// strong initial caustic crest & soft trough that slow down and gently fade
/// away, supporting multiple overlapping ripples without cutting off prior waves.
class _WaterWaveRipplePainter extends CustomPainter {
  final List<_WaterWavePulse> waves;
  final double nowSec;
  final bool isDark;

  const _WaterWaveRipplePainter({
    required this.waves,
    required this.nowSec,
    required this.isDark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (waves.isEmpty) return;
    final maxRadius = math.max(size.width * 0.92, 220.0);

    for (final w in waves) {
      final t = w.progressAt(nowSec);
      if (t <= 0.0 || t >= 1.0) continue;
      final center = Offset(w.originX.clamp(0.0, size.width), size.height * 0.5);
      final decay = math.exp(-2.6 * t) * (1.0 - t);

      // Soft radial impact caustic at drop point (strong initially, quickly settles)
      final dropAlpha = (math.exp(-5.0 * t) * (isDark ? 0.30 : 0.22)).clamp(0.0, 1.0);
      if (dropAlpha > 0.005) {
        final dropR = 14.0 + (38.0 * (1.0 - math.exp(-3.2 * t)));
        final dropPaint = Paint()
          ..shader = RadialGradient(
            colors: [
              Color.lerp(w.color, Colors.white, isDark ? 0.35 : 0.15)!
                  .withValues(alpha: dropAlpha),
              w.color.withValues(alpha: 0.0),
            ],
          ).createShader(Rect.fromCircle(center: center, radius: dropR));
        canvas.drawCircle(center, dropR, dropPaint);
      }

      // 4 staggered concentric wave crests + subtle shadow trough behind leading crest
      const ringDelays = [0.0, 0.12, 0.25, 0.39];
      const ringWidths = [3.2, 2.2, 1.5, 1.0];
      const ringStrengths = [0.58, 0.40, 0.25, 0.14];

      for (int i = 0; i < ringDelays.length; i++) {
        final localT =
            ((t - ringDelays[i]) / (1.0 - ringDelays[i])).clamp(0.0, 1.0);
        if (localT <= 0.0 || localT >= 1.0) continue;
        final easedR = 1.0 - math.exp(-2.65 * localT);
        final radius = 8.0 + (maxRadius * easedR);
        final ringFade = math.exp(-2.3 * localT) * (1.0 - localT);
        final alpha =
            (ringStrengths[i] * ringFade * (0.45 + 0.55 * decay) * (isDark ? 1.0 : 0.85))
                .clamp(0.0, 1.0);
        if (alpha < 0.004) continue;

        // Subtle refractive trough just behind the leading wave crest
        if (i == 0 && radius > 16.0) {
          final troughPaint = Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 4.0
            ..color = (isDark ? Colors.black : const Color(0xFF0F172A))
                .withValues(alpha: (alpha * 0.28).clamp(0.0, 0.22));
          canvas.drawCircle(center, radius - 4.0, troughPaint);
        }

        // Luminous water crest ring
        final crestPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = ringWidths[i] * (1.0 - localT * 0.4)
          ..color = Color.lerp(w.color, Colors.white, isDark ? 0.48 : 0.24)!
              .withValues(alpha: alpha);
        canvas.drawCircle(center, radius, crestPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _WaterWaveRipplePainter oldDelegate) => true;
}

class _WaterDropBumpBarPainter extends CustomPainter {
  final double bumpCenterX;
  final Color fillColor;
  final Color borderColor;
  final bool silkyDraft;

  _WaterDropBumpBarPainter({
    required this.bumpCenterX,
    required this.fillColor,
    required this.borderColor,
    this.silkyDraft = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (silkyDraft) {
      // Ultra-smooth concentric circular dome around the active 40px orb (center y = +9.0, r = 20.0)
      // with generous 16px G1-tangent concave liquid fillets (zero elbow/kink!) and full anti-aliasing.
      const double cornerR = 16.0;
      const double domeCenterY = 9.0;
      const double domeR = 24.5; // Exact 4.5px uniform parallel shell around the 20px-radius orb
      const double baseFilletR = 16.0;

      final double cx = bumpCenterX;
      // Compute left & right fillet radii smoothly (adapts cleanly near left/right bar corners without clamping cx!)
      double solveFillet(double availSpace) {
        final maxF = baseFilletR;
        final minF = 6.0;
        double f = maxF;
        while (f > minF) {
          final dy = domeCenterY + f;
          final sumR = domeR + f;
          final dx = math.sqrt(math.max(0.0, sumR * sumR - dy * dy));
          if (dx <= availSpace) return f;
          f -= 1.0;
        }
        return minF;
      }

      final double leftF = solveFillet(math.max(12.0, cx - cornerR));
      final double rightF = solveFillet(math.max(12.0, size.width - cornerR - cx));

      final double leftDy = domeCenterY + leftF;
      final double leftSum = domeR + leftF;
      final double leftDx = math.sqrt(math.max(0.0, leftSum * leftSum - leftDy * leftDy));
      final double leftAlpha = math.atan2(leftDy, leftDx);

      final double rightDy = domeCenterY + rightF;
      final double rightSum = domeR + rightF;
      final double rightDx = math.sqrt(math.max(0.0, rightSum * rightSum - rightDy * rightDy));
      final double rightAlpha = math.atan2(rightDy, rightDx);

      final path = Path()
        ..moveTo(cornerR, 0)
        ..lineTo(math.max(cornerR, cx - leftDx), 0)
        // Left silky concave fillet
        ..arcTo(
          Rect.fromCircle(center: Offset(cx - leftDx, -leftF), radius: leftF),
          math.pi / 2,
          -(math.pi / 2 - leftAlpha),
          false,
        )
        // True concentric circular dome hugging the active 40px orb
        ..arcTo(
          Rect.fromCircle(center: Offset(cx, domeCenterY), radius: domeR),
          math.pi + leftAlpha,
          math.pi - leftAlpha - rightAlpha,
          false,
        )
        // Right silky concave fillet
        ..arcTo(
          Rect.fromCircle(center: Offset(cx + rightDx, -rightF), radius: rightF),
          math.pi - rightAlpha,
          -(math.pi / 2 - rightAlpha),
          false,
        )
        ..lineTo(size.width - cornerR, 0)
        ..quadraticBezierTo(size.width, 0, size.width, cornerR)
        ..lineTo(size.width, size.height - cornerR)
        ..quadraticBezierTo(
          size.width,
          size.height,
          size.width - cornerR,
          size.height,
        )
        ..lineTo(cornerR, size.height)
        ..quadraticBezierTo(0, size.height, 0, size.height - cornerR)
        ..lineTo(0, cornerR)
        ..quadraticBezierTo(0, 0, cornerR, 0)
        ..close();

      // Floating elevation shadow so the pill navbar cleanly overlaps content scrolling behind it
      canvas.drawShadow(
        path,
        Colors.black.withValues(alpha: 0.46),
        14.0,
        false,
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = fillColor
          ..isAntiAlias = true,
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = borderColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round
          ..isAntiAlias = true,
      );
      return;
    }

    const r = 18.0;
    const archHalfSpan = 28.0;
    const archHeight = 16.0;
    final startArch = math.max(r, bumpCenterX - archHalfSpan);
    final endArch = math.min(size.width - r, bumpCenterX + archHalfSpan);

    final path = Path()
      ..moveTo(r, 0)
      ..lineTo(startArch, 0)
      ..cubicTo(
        startArch + archHalfSpan * 0.45,
        0,
        bumpCenterX - archHalfSpan * 0.55,
        -archHeight,
        bumpCenterX,
        -archHeight,
      )
      ..cubicTo(
        bumpCenterX + archHalfSpan * 0.55,
        -archHeight,
        endArch - archHalfSpan * 0.45,
        0,
        endArch,
        0,
      )
      ..lineTo(size.width - r, 0)
      ..quadraticBezierTo(size.width, 0, size.width, r)
      ..lineTo(size.width, size.height - r)
      ..quadraticBezierTo(size.width, size.height, size.width - r, size.height)
      ..lineTo(r, size.height)
      ..quadraticBezierTo(0, size.height, 0, size.height - r)
      ..lineTo(0, r)
      ..quadraticBezierTo(0, 0, r, 0)
      ..close();

    canvas.drawPath(path, Paint()..color = fillColor);
    canvas.drawPath(
      path,
      Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
  }

  @override
  bool shouldRepaint(covariant _WaterDropBumpBarPainter oldDelegate) {
    return oldDelegate.bumpCenterX != bumpCenterX ||
        oldDelegate.fillColor != fillColor ||
        oldDelegate.borderColor != borderColor ||
        oldDelegate.silkyDraft != silkyDraft;
  }
}

/// Immediate Theme Switcher Sheet supporting System, Light, and Dark modes.
class LearnThemeSelectorSheet extends StatelessWidget {
  const LearnThemeSelectorSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showCupertinoModalPopup<void>(
      context: context,
      builder: (_) => const LearnThemeSelectorSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appearance = context.watch<AppearanceService>();
    final c = LearnColors.of(context);

    return Material(
      color: Colors.transparent,
      child: Container(
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          border: Border.all(color: c.divider, width: 1.0),
        ),
        padding: EdgeInsets.fromLTRB(
          20,
          14,
          20,
          MediaQuery.paddingOf(context).bottom + 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: c.textMuted.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text('Appearance & Theme', style: LearnTypography.sectionTitle(c)),
            const SizedBox(height: 4),
            Text(
              'Choose how CloudeX Learn looks. Changes apply immediately and are saved automatically.',
              style: LearnTypography.caption(c),
            ),
            const SizedBox(height: 18),
            _buildOption(
              context: context,
              c: c,
              mode: ThemeMode.system,
              current: appearance.themeMode,
              icon: CupertinoIcons.device_phone_portrait,
              title: 'System',
              subtitle: 'Automatically match your device appearance',
              onSelect: () => appearance.setThemeMode(ThemeMode.system),
            ),
            Divider(color: c.divider, height: 1),
            _buildOption(
              context: context,
              c: c,
              mode: ThemeMode.light,
              current: appearance.themeMode,
              icon: CupertinoIcons.sun_max,
              title: 'Light',
              subtitle: 'Crisp balanced daylight reading surface',
              onSelect: () => appearance.setThemeMode(ThemeMode.light),
            ),
            Divider(color: c.divider, height: 1),
            _buildOption(
              context: context,
              c: c,
              mode: ThemeMode.dark,
              current: appearance.themeMode,
              icon: CupertinoIcons.moon_stars,
              title: 'Dark',
              subtitle: 'Controlled midnight navy with calm category accents',
              onSelect: () => appearance.setThemeMode(ThemeMode.dark),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOption({
    required BuildContext context,
    required LearnColors c,
    required ThemeMode mode,
    required ThemeMode current,
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onSelect,
  }) {
    final selected = mode == current;
    return InkWell(
      onTap: onSelect,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: selected ? c.primary : c.surfaceElevated,
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(
                icon,
                size: 19,
                color: selected ? c.onPrimary : c.textSecondary,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: c.textPrimary,
                      fontSize: 15.5,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(subtitle, style: LearnTypography.caption(c)),
                ],
              ),
            ),
            if (selected)
              Icon(
                CupertinoIcons.checkmark_circle_fill,
                color: c.primary,
                size: 21,
              ),
          ],
        ),
      ),
    );
  }
}

/// Solid category palette (A-H) for the 61-Type question taxonomy.
class LearnCategoryPalette {
  LearnCategoryPalette._();

  static (Color primary, Color secondary) colorsForKey(String key, bool isDark) {
    final c = LearnColors.fromBrightness(isDark);
    final norm = key.toLowerCase();
    if (norm.contains('selection')) {
      return (LearnCategories.quiz.solid, c.surfaceElevated);
    }
    if (norm.contains('matching') || norm.contains('ordering')) {
      return (LearnCategories.programming.solid, c.surfaceElevated);
    }
    if (norm.contains('completion')) {
      return (LearnCategories.notes.solid, c.surfaceElevated);
    }
    if (norm.contains('visual')) {
      return (LearnCategories.dailyChallenge.solid, c.surfaceElevated);
    }
    if (norm.contains('math') || norm.contains('engineering')) {
      return (LearnCategories.formula.solid, c.surfaceElevated);
    }
    if (norm.contains('programming') || norm.contains('computer')) {
      return (LearnCategories.programming.solid, c.surfaceElevated);
    }
    if (norm.contains('audio') || norm.contains('video')) {
      return (LearnCategories.video.solid, c.surfaceElevated);
    }
    return (LearnCategories.flashcards.solid, c.surfaceElevated);
  }
}

/// Solid section banner matching the A-H category headers.
class LearnCategoryBanner extends StatelessWidget {
  final String title;
  final String? badgeText;
  final Color primary;
  final Color secondary;

  const LearnCategoryBanner({
    super.key,
    required this.title,
    this.badgeText,
    required this.primary,
    required this.secondary,
  });

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: c.surfaceElevated,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.divider, width: 1.0),
      ),
      child: Row(
        children: [
          Container(
            width: 4,
            height: 18,
            decoration: BoxDecoration(
              color: primary,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (badgeText != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: c.divider, width: 1.0),
              ),
              child: Text(
                badgeText!,
                style: TextStyle(
                  color: c.textSecondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Circular numbered badge (1-61) paired with each question type card.
class LearnNumberedBadge extends StatelessWidget {
  final int number;
  final Color color;

  const LearnNumberedBadge({
    super.key,
    required this.number,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 26,
      height: 26,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
      ),
      child: Text(
        '$number',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// Google Stitch-inspired subtle dot-grid canvas backdrop for CloudeX Learning draft screens.
/// Strictly gated on `c.glassSkeuoDraft` so production screens stay untouched.
class StitchDotGridBackdrop extends StatelessWidget {
  final Widget child;
  final double spacing;
  final double dotRadius;
  final double? opacity;

  const StitchDotGridBackdrop({
    super.key,
    required this.child,
    this.spacing = 20.0,
    this.dotRadius = 1.15,
    this.opacity,
  });

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    if (!c.glassSkeuoDraft) return child;
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: StitchDotGridPainter(
                  isDark: c.isDark,
                  spacing: spacing,
                  dotRadius: dotRadius,
                  opacity: opacity,
                ),
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

class StitchDotGridPainter extends CustomPainter {
  final bool isDark;
  final double spacing;
  final double dotRadius;
  final double? opacity;

  const StitchDotGridPainter({
    required this.isDark,
    this.spacing = 20.0,
    this.dotRadius = 1.15,
    this.opacity,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final double alpha = opacity ?? (isDark ? 0.085 : 0.12);
    final Paint paint = Paint()
      ..color = (isDark ? Colors.white : const Color(0xFF161A22))
          .withValues(alpha: alpha)
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    final double start = spacing * 0.5;
    for (double y = start; y < size.height; y += spacing) {
      for (double x = start; x < size.width; x += spacing) {
        canvas.drawCircle(Offset(x, y), dotRadius, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant StitchDotGridPainter oldDelegate) {
    return oldDelegate.isDark != isDark ||
        oldDelegate.spacing != spacing ||
        oldDelegate.dotRadius != dotRadius ||
        oldDelegate.opacity != opacity;
  }
}
