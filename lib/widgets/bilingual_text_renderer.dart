import 'package:flutter/material.dart';
import '../services/typography_service.dart';
import '../theme/learn_design_system.dart';
import 'formatted_study_text.dart';

/// Priority order when displaying bilingual content.
enum BilingualPriority {
  englishFirst,
  malayFirst,
}

/// Renders text in English-only (`en`), Bahasa Melayu-only (`ms`), or
/// Bilingual mode (`bilingual`) with strict visual hierarchy:
/// - Primary language on top (normal size, regular/medium weight, high contrast)
/// - Secondary language directly below (smaller, muted/grey, italic, regular weight)
class BilingualTextRenderer extends StatelessWidget {
  final String? enText;
  final String? msText;
  final Map<String, String>? localizedMap;
  final String fallbackText;
  final String langMode; // 'en' | 'ms' | 'bilingual'
  final BilingualPriority priority;
  final LearnColors colors;
  final TypographyRole primaryRole;
  final TextStyle? primaryStyleOverride;
  final TextStyle? secondaryStyleOverride;
  final TextAlign textAlign;
  final double gap;

  const BilingualTextRenderer({
    super.key,
    this.enText,
    this.msText,
    this.localizedMap,
    this.fallbackText = '',
    required this.langMode,
    this.priority = BilingualPriority.englishFirst,
    required this.colors,
    this.primaryRole = TypographyRole.questionStatement,
    this.primaryStyleOverride,
    this.secondaryStyleOverride,
    this.textAlign = TextAlign.start,
    this.gap = 4,
  });

  ({String primary, String? secondary, String primaryLang, String? secondaryLang})
      resolvePair() {
    final en = (enText?.trim().isNotEmpty == true
            ? enText!.trim()
            : localizedMap?['en']?.trim()) ??
        '';
    final ms = (msText?.trim().isNotEmpty == true
            ? msText!.trim()
            : localizedMap?['ms']?.trim()) ??
        '';
    final fb = fallbackText.trim();

    if (langMode == 'en') {
      return (
        primary: en.isNotEmpty ? en : (fb.isNotEmpty ? fb : ms),
        secondary: null,
        primaryLang: 'en',
        secondaryLang: null,
      );
    }
    if (langMode == 'ms') {
      return (
        primary: ms.isNotEmpty ? ms : (fb.isNotEmpty ? fb : en),
        secondary: null,
        primaryLang: 'ms',
        secondaryLang: null,
      );
    }

    // Bilingual mode
    final effectiveEn = en.isNotEmpty ? en : fb;
    if (priority == BilingualPriority.malayFirst) {
      final prim = ms.isNotEmpty ? ms : effectiveEn;
      final sec = (ms.isNotEmpty && effectiveEn.isNotEmpty && effectiveEn != ms)
          ? effectiveEn
          : null;
      return (
        primary: prim,
        secondary: sec,
        primaryLang: ms.isNotEmpty ? 'ms' : 'en',
        secondaryLang: sec != null ? 'en' : null,
      );
    } else {
      final prim = effectiveEn.isNotEmpty ? effectiveEn : ms;
      final sec = (effectiveEn.isNotEmpty && ms.isNotEmpty && ms != effectiveEn)
          ? ms
          : null;
      return (
        primary: prim,
        secondary: sec,
        primaryLang: 'en',
        secondaryLang: sec != null ? 'ms' : null,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final resolved = resolvePair();
    if (resolved.primary.isEmpty) return const SizedBox.shrink();

    final mq = MediaQuery.maybeOf(context);
    final scaleFactor = mq?.textScaler.scale(1.0) ?? 1.0;
    final isCompact = (mq?.size.width ?? 400) < 380;

    final primaryStyle = primaryStyleOverride ??
        TypographyService.styleFor(
          primaryRole,
          colors,
          scaleFactor: scaleFactor,
          isCompactScreen: isCompact,
        );

    final defaultSecondary = TypographyService.styleFor(
      TypographyRole.translation,
      colors,
      scaleFactor: scaleFactor,
      isCompactScreen: isCompact,
    );
    final secondaryStyle = secondaryStyleOverride ??
        defaultSecondary.copyWith(
          fontSize: ((primaryStyle.fontSize ?? 16) - 2.2).clamp(11.0, 15.0),
          fontStyle: FontStyle.italic,
          fontWeight: FontWeight.w400,
          color: colors.textSecondary,
        );

    return Column(
      crossAxisAlignment: textAlign == TextAlign.center
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          label: resolved.primary,
          child: FormattedStudyText(
            text: resolved.primary,
            colors: colors,
            baseStyle: primaryStyle,
          ),
        ),
        if (resolved.secondary != null && resolved.secondary!.isNotEmpty) ...[
          SizedBox(height: gap),
          Semantics(
            label: resolved.secondary,
            child: FormattedStudyText(
              text: resolved.secondary!,
              colors: colors,
              baseStyle: secondaryStyle,
            ),
          ),
        ],
      ],
    );
  }
}

