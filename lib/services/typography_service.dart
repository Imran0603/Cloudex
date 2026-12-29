import 'package:flutter/material.dart';
import '../theme/learn_design_system.dart';

/// Font categories defined by the CloudeX Typography System (BTX v1.3.0).
enum FontCategory {
  primaryUi,
  readingEducational,
  mathematical,
  programming,
  technicalEngineering,
}

/// Semantic typography roles across CloudeX Learn.
enum TypographyRole {
  courseTitle,
  chapterTitle,
  sectionTitle,
  questionTitle,
  questionStatement,
  instruction,
  translation,
  supportingText,
  answerLabel,
  mathExpression,
  code,
  caption,
}

/// Descriptor for a registered font family with fallback & license metadata.
class FontDescriptor {
  final String id;
  final String fontFamily;
  final FontCategory category;
  final FontWeight defaultWeight;
  final FontStyle defaultStyle;
  final List<String> fallbackFamilies;
  final List<String> languageCoverage;
  final bool mathGlyphCoverage;
  final bool enableLigatures;
  final String licenseInfo;

  const FontDescriptor({
    required this.id,
    required this.fontFamily,
    required this.category,
    this.defaultWeight = FontWeight.w400,
    this.defaultStyle = FontStyle.normal,
    this.fallbackFamilies = const [],
    this.languageCoverage = const ['en', 'ms'],
    this.mathGlyphCoverage = false,
    this.enableLigatures = false,
    required this.licenseInfo,
  });
}

/// Centralized Font Registry for CloudeX Learn (no host-only font assumptions).
class FontRegistry {
  FontRegistry._();

  /// Comprehensive cross-platform multilingual script fallback chain so
  /// Chinese (Simplified/Traditional), Japanese, Korean, Arabic/Jawi, Thai,
  /// Tamil, Devanagari, Bengali, Khmer, Myanmar, Hebrew, Cyrillic, Greek,
  /// Vietnamese, and Latin all render crisply without missing glyphs.
  static const List<String> globalMultilingualFallbacks = [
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
    'Noto Sans Math',
    'Cambria Math',
    'STIX Two Text',
    'sans-serif',
  ];

  static const FontDescriptor primaryUi = FontDescriptor(
    id: 'primary_ui',
    fontFamily: 'Inter',
    category: FontCategory.primaryUi,
    defaultWeight: FontWeight.w500,
    fallbackFamilies: globalMultilingualFallbacks,
    languageCoverage: [
      'en', 'ms', 'zh', 'ja', 'ko', 'ar', 'th', 'ta', 'hi', 'ru', 'vi', 'math',
    ],
    mathGlyphCoverage: true,
    licenseInfo: 'SIL Open Font License 1.1 (global multilingual fallback safe)',
  );

  static const FontDescriptor readingEducational = FontDescriptor(
    id: 'reading_educational',
    fontFamily: 'Source Sans 3',
    category: FontCategory.readingEducational,
    defaultWeight: FontWeight.w400,
    fallbackFamilies: [
      'Lato',
      ...globalMultilingualFallbacks,
    ],
    languageCoverage: [
      'en', 'ms', 'zh', 'ja', 'ko', 'ar', 'th', 'ta', 'hi', 'ru', 'vi', 'math',
    ],
    mathGlyphCoverage: true,
    licenseInfo: 'SIL Open Font License 1.1 (global multilingual fallback safe)',
  );

  static const FontDescriptor mathematical = FontDescriptor(
    id: 'mathematical',
    fontFamily: 'packages/flutter_math_fork/KaTeX_Main',
    category: FontCategory.mathematical,
    defaultWeight: FontWeight.w500,
    fallbackFamilies: [
      'STIX Two Text',
      'Cambria Math',
      'STIX Two Math',
      'Noto Sans Math',
      'Times New Roman',
      'Georgia',
      ...globalMultilingualFallbacks,
      'serif',
    ],
    languageCoverage: ['en', 'ms', 'zh', 'ja', 'ko', 'ar', 'math', 'science'],
    mathGlyphCoverage: true,
    licenseInfo: 'SIL Open Font License 1.1 (KaTeX Main + academic math serif fallback)',
  );

  static const FontDescriptor programming = FontDescriptor(
    id: 'programming',
    fontFamily: 'JetBrains Mono',
    category: FontCategory.programming,
    defaultWeight: FontWeight.w400,
    fallbackFamilies: [
      'Roboto Mono',
      'Source Code Pro',
      'Fira Code',
      'monospace',
      ...globalMultilingualFallbacks,
    ],
    languageCoverage: ['en', 'ms', 'zh', 'ja', 'ko', 'ar', 'code'],
    enableLigatures: false,
    licenseInfo: 'SIL Open Font License 1.1 (ligatures disabled for clarity)',
  );

  static const FontDescriptor technicalEngineering = FontDescriptor(
    id: 'technical_engineering',
    fontFamily: 'Noto Sans',
    category: FontCategory.technicalEngineering,
    defaultWeight: FontWeight.w500,
    fallbackFamilies: globalMultilingualFallbacks,
    languageCoverage: ['en', 'ms', 'zh', 'ja', 'ko', 'ar', 'si', 'greek', 'science'],
    mathGlyphCoverage: true,
    licenseInfo: 'SIL Open Font License 1.1 (SI/Greek/circuit/chemistry/global symbols)',
  );

  static const List<FontDescriptor> all = [
    primaryUi,
    readingEducational,
    mathematical,
    programming,
    technicalEngineering,
  ];

  static FontDescriptor forCategory(FontCategory category) {
    switch (category) {
      case FontCategory.primaryUi:
        return primaryUi;
      case FontCategory.readingEducational:
        return readingEducational;
      case FontCategory.mathematical:
        return mathematical;
      case FontCategory.programming:
        return programming;
      case FontCategory.technicalEngineering:
        return technicalEngineering;
    }
  }

  static FontDescriptor forRole(TypographyRole role) {
    switch (role) {
      case TypographyRole.courseTitle:
      case TypographyRole.chapterTitle:
      case TypographyRole.sectionTitle:
      case TypographyRole.questionTitle:
      case TypographyRole.instruction:
      case TypographyRole.answerLabel:
      case TypographyRole.caption:
        return primaryUi;
      case TypographyRole.questionStatement:
      case TypographyRole.translation:
      case TypographyRole.supportingText:
        return readingEducational;
      case TypographyRole.mathExpression:
        return mathematical;
      case TypographyRole.code:
        return programming;
    }
  }
}

/// Centralized CloudeX Typography Service (`cloudex_typography_system`).
/// Distinguishes titles, instructions, question statements, translations,
/// mathematical notation, and code with accessible contrast & dynamic scaling.
class TypographyService {
  TypographyService._();

  static final RegExp _cjkRegex = RegExp(
    r'[\u3040-\u30FF\u3400-\u4DBF\u4E00-\u9FFF\uAC00-\uD7AF\uF900-\uFAFF]',
  );

  static final RegExp _rtlRegex = RegExp(
    r'[\u0590-\u05FF\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF\uFB50-\uFDFF\uFE70-\uFEFF]',
  );

  /// Returns true when [text] contains Chinese, Japanese, or Korean scripts.
  static bool containsCjk(String text) => _cjkRegex.hasMatch(text);

  /// Detects RTL direction when a text line is predominantly Arabic/Hebrew/Jawi.
  static TextDirection? detectTextDirection(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty || !_rtlRegex.hasMatch(trimmed)) return null;
    final rtlCount = _rtlRegex.allMatches(trimmed).length;
    final latinCount = RegExp(r'[A-Za-z]').allMatches(trimmed).length;
    if (rtlCount > latinCount) return TextDirection.rtl;
    return null;
  }

  /// Ensures [style] always carries global multilingual font fallbacks and
  /// comfortable CJK spacing/line-height when [sampleText] contains CJK glyphs.
  static TextStyle withMultilingualFallback(
    TextStyle style, {
    String? sampleText,
  }) {
    final existing = style.fontFamilyFallback;
    final mergedFallback = existing == null || existing.isEmpty
        ? FontRegistry.globalMultilingualFallbacks
        : <String>[
            ...existing,
            for (final f in FontRegistry.globalMultilingualFallbacks)
              if (!existing.contains(f)) f,
          ];
    final hasCjk = sampleText != null && containsCjk(sampleText);
    return style.copyWith(
      fontFamilyFallback: mergedFallback,
      letterSpacing:
          hasCjk && (style.letterSpacing ?? 0) < 0 ? 0.0 : style.letterSpacing,
      height: hasCjk && (style.height ?? 1.4) < 1.55 ? 1.58 : style.height,
    );
  }

  static TextStyle styleFor(
    TypographyRole role,
    LearnColors colors, {
    double scaleFactor = 1.0,
    bool isCompactScreen = false,
  }) {
    final descriptor = FontRegistry.forRole(role);
    final compactScale = isCompactScreen ? 0.94 : 1.0;
    final s = (scaleFactor * compactScale).clamp(0.8, 1.5);

    switch (role) {
      case TypographyRole.courseTitle:
        return TextStyle(
          fontFamily: descriptor.fontFamily,
          fontFamilyFallback: descriptor.fallbackFamilies,
          fontSize: 22 * s,
          fontWeight: FontWeight.w600,
          height: 1.25,
          letterSpacing: -0.3,
          color: colors.textPrimary,
        );
      case TypographyRole.chapterTitle:
        return TextStyle(
          fontFamily: descriptor.fontFamily,
          fontFamilyFallback: descriptor.fallbackFamilies,
          fontSize: 19 * s,
          fontWeight: FontWeight.w600,
          height: 1.28,
          letterSpacing: -0.2,
          color: colors.textPrimary,
        );
      case TypographyRole.sectionTitle:
        return TextStyle(
          fontFamily: descriptor.fontFamily,
          fontFamilyFallback: descriptor.fallbackFamilies,
          fontSize: 17 * s,
          fontWeight: FontWeight.w600,
          height: 1.3,
          color: colors.textPrimary,
        );
      case TypographyRole.questionTitle:
        return TextStyle(
          fontFamily: descriptor.fontFamily,
          fontFamilyFallback: descriptor.fallbackFamilies,
          fontSize: 17.5 * s,
          fontWeight: FontWeight.w600,
          height: 1.32,
          color: colors.accent,
        );
      case TypographyRole.instruction:
        return TextStyle(
          fontFamily: descriptor.fontFamily,
          fontFamilyFallback: descriptor.fallbackFamilies,
          fontSize: 13.5 * s,
          fontWeight: FontWeight.w500,
          height: 1.4,
          color: colors.textSecondary,
        );
      case TypographyRole.questionStatement:
        return TextStyle(
          fontFamily: descriptor.fontFamily,
          fontFamilyFallback: descriptor.fallbackFamilies,
          fontSize: 16 * s,
          fontWeight: FontWeight.w500,
          height: 1.48,
          color: colors.textPrimary,
        );
      case TypographyRole.translation:
        return TextStyle(
          fontFamily: descriptor.fontFamily,
          fontFamilyFallback: descriptor.fallbackFamilies,
          fontSize: 13.5 * s,
          fontWeight: FontWeight.w400,
          fontStyle: FontStyle.italic,
          height: 1.42,
          color: colors.textSecondary,
        );
      case TypographyRole.supportingText:
        return TextStyle(
          fontFamily: descriptor.fontFamily,
          fontFamilyFallback: descriptor.fallbackFamilies,
          fontSize: 14.5 * s,
          fontWeight: FontWeight.w400,
          height: 1.45,
          color: colors.textPrimary,
        );
      case TypographyRole.answerLabel:
        return TextStyle(
          fontFamily: descriptor.fontFamily,
          fontFamilyFallback: descriptor.fallbackFamilies,
          fontSize: 14 * s,
          fontWeight: FontWeight.w500,
          height: 1.35,
          color: colors.textPrimary,
        );
      case TypographyRole.mathExpression:
        return TextStyle(
          fontFamily: descriptor.fontFamily,
          fontFamilyFallback: descriptor.fallbackFamilies,
          fontSize: 17 * s,
          fontWeight: FontWeight.w500,
          height: 1.35,
          letterSpacing: 0.2,
          color: colors.textPrimary,
        );
      case TypographyRole.code:
        return TextStyle(
          fontFamily: descriptor.fontFamily,
          fontFamilyFallback: descriptor.fallbackFamilies,
          fontSize: 13.5 * s,
          fontWeight: FontWeight.w400,
          height: 1.48,
          letterSpacing: 0.1,
          fontFeatures: descriptor.enableLigatures
              ? null
              : const [FontFeature.disable('liga'), FontFeature.disable('calt')],
          color: colors.textPrimary,
        );
      case TypographyRole.caption:
        return TextStyle(
          fontFamily: descriptor.fontFamily,
          fontFamilyFallback: descriptor.fallbackFamilies,
          fontSize: 12 * s,
          fontWeight: FontWeight.w400,
          height: 1.35,
          color: colors.textSecondary,
        );
    }
  }
}

