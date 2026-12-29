import 'package:flutter/material.dart';
import '../../models/quiz_evaluation_engine.dart';
import '../../models/quiz_learning_model.dart';
import '../../theme/learn_design_system.dart';
import '../formatted_study_text.dart';
import '../tactile_quiz_kit.dart';

/// Shared state & callback contract passed to all 61 dedicated question renderers.
class QuizRendererProps {
  final QuizQuestion question;
  final String lang;
  final LearnColors colors;
  final QuizInteractionPhase phase;
  final Map<String, dynamic> response;
  final ValueChanged<Map<String, dynamic>> onResponseChanged;
  final QuizEvaluationResult? evaluation;
  final String? packageId;

  const QuizRendererProps({
    required this.question,
    required this.lang,
    required this.colors,
    required this.phase,
    required this.response,
    required this.onResponseChanged,
    this.evaluation,
    this.packageId,
  });

  bool get isLocked =>
      phase == QuizInteractionPhase.submitted ||
      phase == QuizInteractionPhase.correct ||
      phase == QuizInteractionPhase.incorrect ||
      phase == QuizInteractionPhase.partiallyCorrect ||
      phase == QuizInteractionPhase.explanation ||
      phase == QuizInteractionPhase.completed;

  String tr(String en, String ms) {
    if (lang == 'ms') return ms;
    if (lang == 'bilingual') return '$en • $ms';
    return en;
  }
}

/// Shared visual building blocks used across category renderers.
class RendererCard extends StatelessWidget {
  final LearnColors colors;
  final Widget child;
  final Color? backgroundColor;
  final Color? borderColor;
  final EdgeInsetsGeometry padding;

  const RendererCard({
    super.key,
    required this.colors,
    required this.child,
    this.backgroundColor,
    this.borderColor,
    this.padding = const EdgeInsets.all(14),
  });

  @override
  Widget build(BuildContext context) {
    final isDark = colors.isDark;
    // Read-only stimulus / question / context surface across the entire app:
    // Recessed, flat, zero shadow, sharper 12px radius so it NEVER looks like a clickable answer card.
    final recessedBg =
        isDark ? const Color(0xFF10141B) : const Color(0xFFE6ECF4);
    final recessedBorder =
        isDark ? const Color(0xFF1E2532) : const Color(0xFFCFD8E6);
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: recessedBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: recessedBorder,
          width: 1.0,
        ),
      ),
      child: child,
    );
  }
}

class RendererBadge extends StatelessWidget {
  final String label;
  final Color color;
  final IconData? icon;

  const RendererBadge({
    super.key,
    required this.label,
    required this.color,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: c.textMuted),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: c.textMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Reusable option tile with minimum 48dp touch height and clear state colors.
class SelectableOptionTile extends StatelessWidget {
  final LearnColors colors;
  final String badgeText;
  final String text;
  final bool selected;
  final bool isLocked;
  final bool? isCorrectHighlight;
  final bool multiSelect;
  final VoidCallback? onTap;
  final Widget? trailing;

  const SelectableOptionTile({
    super.key,
    required this.colors,
    required this.badgeText,
    required this.text,
    required this.selected,
    required this.isLocked,
    this.isCorrectHighlight,
    this.multiSelect = false,
    this.onTap,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = colors.isDark;

    // Clickable answer card: raised lighter tactile surface with subtle 3D lip.
    Color bgColor = isDark ? const Color(0xFF1D2432) : Colors.white;
    Color borderColor =
        isDark ? const Color(0xFF2E384A) : const Color(0xFFCBD5E1);
    Color? lipColor =
        isDark ? const Color(0xFF0E131B) : const Color(0xFFD2DAE6);
    double lipDepth = 2.5;
    Color badgeBg = colors.surfaceElevated;
    Color badgeFg = colors.textSecondary;
    Color textColor = colors.textPrimary;
    IconData? statusIcon;
    Color statusIconColor = Colors.white;
    double borderWidth = 1.2;
    double tileOpacity = 1.0;

    if (isLocked && isCorrectHighlight != null) {
      if (selected && isCorrectHighlight == true) {
        bgColor = colors.success;
        borderColor = colors.success;
        lipColor = const Color(0xFF1A8A4E);
        lipDepth = 3.5;
        borderWidth = 1.5;
        badgeBg = Colors.white.withValues(alpha: 0.22);
        badgeFg = Colors.white;
        textColor = Colors.white;
        statusIcon = Icons.check_rounded;
        statusIconColor = Colors.white;
      } else if (selected && isCorrectHighlight == false) {
        bgColor = colors.danger;
        borderColor = colors.danger;
        lipColor = const Color(0xFFA82B20);
        lipDepth = 3.5;
        borderWidth = 1.5;
        badgeBg = Colors.white.withValues(alpha: 0.22);
        badgeFg = Colors.white;
        textColor = Colors.white;
        statusIcon = Icons.close_rounded;
        statusIconColor = Colors.white;
      } else if (!selected && isCorrectHighlight == true) {
        bgColor = isDark ? const Color(0xFF1D2432) : Colors.white;
        borderColor = colors.success;
        borderWidth = 2.4;
        lipColor = null;
        badgeBg = colors.surfaceElevated;
        badgeFg = colors.success;
        textColor = colors.textPrimary;
        statusIcon = Icons.check_rounded;
        statusIconColor = colors.success;
      } else {
        lipColor = null;
        tileOpacity = 0.45;
      }
    } else if (selected) {
      bgColor = colors.secondaryBlue;
      borderColor = colors.secondaryBlue;
      lipColor = isDark ? const Color(0xFF2171BD) : const Color(0xFF154E85);
      lipDepth = 3.5;
      borderWidth = 1.5;
      badgeBg = Colors.white.withValues(alpha: 0.24);
      badgeFg = Colors.white;
      textColor = Colors.white;
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 140),
        opacity: tileOpacity,
        child: GestureDetector(
          onTap: isLocked ? null : onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOut,
            constraints: const BoxConstraints(minHeight: 58),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: borderColor,
                width: borderWidth,
              ),
              boxShadow: lipColor != null
                  ? [
                      BoxShadow(
                        color: lipColor,
                        offset: Offset(0, lipDepth),
                        blurRadius: 0,
                      ),
                    ]
                  : null,
            ),
            child: Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: badgeBg,
                    shape: multiSelect ? BoxShape.rectangle : BoxShape.circle,
                    borderRadius:
                        multiSelect ? BorderRadius.circular(9) : null,
                  ),
                  child: multiSelect && selected
                      ? Icon(Icons.check_rounded, size: 17, color: badgeFg)
                      : Text(
                          badgeText,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: badgeFg,
                          ),
                        ),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: (text.contains(r'$') ||
                          text.contains(r'\') ||
                          text.contains('```') ||
                          text.contains('**') ||
                          text.contains('*'))
                      ? FormattedStudyText(
                          text: text,
                          colors: colors,
                          baseStyle: TextStyle(
                            fontSize: 15,
                            height: 1.35,
                            fontWeight: FontWeight.w700,
                            color: textColor,
                          ),
                        )
                      : Text.rich(
                          FormattedStudyText.buildMathAwareSpan(
                            text,
                            baseStyle: TextStyle(
                              fontSize: 15,
                              height: 1.35,
                              fontWeight: FontWeight.w700,
                              color: textColor,
                            ),
                          ),
                        ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: 8),
                  trailing!,
                ],
                if (statusIcon != null) ...[
                  const SizedBox(width: 8),
                  Icon(statusIcon, size: 20, color: statusIconColor),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

