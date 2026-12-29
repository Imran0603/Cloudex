import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../theme/app_tokens.dart';

/// Shared responsive breakpoints and adaptive tablet layout helpers for CloudeX.
class AdaptiveLayout {
  AdaptiveLayout._();

  static const double tabletBreakpoint = 720.0;
  static const double railBreakpoint = 820.0;
  static const double desktopBreakpoint = 1120.0;

  static bool isTablet(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= tabletBreakpoint;

  static bool useSidebarRail(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= railBreakpoint;

  static bool isWideDesktop(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= desktopBreakpoint;

  /// Computes a clean grid column count from viewport width while preserving
  /// compact phone column settings below 720px.
  static int gridColumns(
    BuildContext context, {
    required int compactCols,
    double targetTileWidth = 175.0,
    int maxCols = 7,
  }) {
    final width = MediaQuery.sizeOf(context).width;
    if (width < tabletBreakpoint) return compactCols;
    final usable = useSidebarRail(context) ? (width - 252.0) : width;
    return (usable / targetTileWidth).floor().clamp(compactCols, maxCols);
  }
}

/// Centers content cleanly on tablets/desktops without awkward 1400px line widths.
class AdaptiveContentFrame extends StatelessWidget {
  final Widget child;
  final double maxWidth;

  const AdaptiveContentFrame({
    super.key,
    required this.child,
    this.maxWidth = 860,
  });

  @override
  Widget build(BuildContext context) {
    if (!AdaptiveLayout.isTablet(context)) return child;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}

class TabletSidebarDestination {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool selected;

  const TabletSidebarDestination({
    required this.icon,
    required this.label,
    required this.onTap,
    this.selected = false,
  });
}

/// Persistent tablet left navigation rail replacing the tiny bottom dock pill
/// on viewports >= 820px wide.
class TabletNavigationRail extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onIndexChanged;
  final List<TabletSidebarDestination> workspaces;
  final String storageLabel;
  final double storageFraction;
  final String userLabel;
  final VoidCallback onProfileTap;

  const TabletNavigationRail({
    super.key,
    required this.currentIndex,
    required this.onIndexChanged,
    required this.workspaces,
    required this.storageLabel,
    required this.storageFraction,
    required this.userLabel,
    required this.onProfileTap,
  });

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final isDark = palette.isDark;
    final accent = palette.primaryAccent;

    return Container(
      width: 236,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0C0E13) : const Color(0xFFF6F8FC),
        border: Border(
          right: BorderSide(color: palette.border, width: 1),
        ),
      ),
      child: SafeArea(
        right: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 16, 10),
              child: Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: accent,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: const Icon(
                      CupertinoIcons.cloud_fill,
                      color: Colors.white,
                      size: 16,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'CloudeX',
                    style: TextStyle(
                      color: palette.primaryText,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.35,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            _sectionHeader('CLOUD', palette),
            _navRow(
              icon: CupertinoIcons.house_fill,
              label: 'Home',
              selected: currentIndex == 0,
              palette: palette,
              accent: accent,
              onTap: () => onIndexChanged(0),
            ),
            _navRow(
              icon: CupertinoIcons.photo_fill_on_rectangle_fill,
              label: 'Photos',
              selected: currentIndex == 1,
              palette: palette,
              accent: accent,
              onTap: () => onIndexChanged(1),
            ),
            _navRow(
              icon: CupertinoIcons.folder_fill,
              label: 'Library',
              selected: currentIndex == 2,
              palette: palette,
              accent: accent,
              onTap: () => onIndexChanged(2),
            ),
            const SizedBox(height: 16),
            _sectionHeader('WORKSPACES', palette),
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  for (final w in workspaces)
                    _navRow(
                      icon: w.icon,
                      label: w.label,
                      selected: w.selected,
                      palette: palette,
                      accent: accent,
                      onTap: w.onTap,
                    ),
                ],
              ),
            ),
            // Storage footer & profile chip
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: palette.primarySurface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: palette.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            storageLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: palette.primaryText,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Text(
                          '8 TB',
                          style: TextStyle(
                            color: palette.mutedText,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 7),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        value: storageFraction.clamp(0.0, 1.0),
                        minHeight: 5,
                        backgroundColor: isDark
                            ? Colors.white.withValues(alpha: 0.08)
                            : Colors.black.withValues(alpha: 0.08),
                        valueColor: AlwaysStoppedAnimation<Color>(accent),
                      ),
                    ),
                    const SizedBox(height: 10),
                    InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: onProfileTap,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            Icon(
                              CupertinoIcons.person_crop_circle_fill,
                              color: palette.secondaryText,
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                userLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: palette.primaryText,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Icon(
                              CupertinoIcons.chevron_right,
                              color: palette.mutedText,
                              size: 14,
                            ),
                          ],
                        ),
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

  Widget _sectionHeader(String title, AppPalette palette) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 4, 16, 6),
      child: Text(
        title,
        style: TextStyle(
          color: palette.mutedText,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.7,
        ),
      ),
    );
  }

  Widget _navRow({
    required IconData icon,
    required String label,
    required bool selected,
    required AppPalette palette,
    required Color accent,
    required VoidCallback onTap,
  }) {
    final bg = selected
        ? (palette.isDark
            ? Colors.white.withValues(alpha: 0.11)
            : accent.withValues(alpha: 0.10))
        : Colors.transparent;
    final fg = selected
        ? (palette.isDark ? Colors.white : accent)
        : palette.secondaryText;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(11),
        child: InkWell(
          borderRadius: BorderRadius.circular(11),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Icon(icon, size: 18, color: fg),
                const SizedBox(width: 11),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: selected ? palette.primaryText : palette.secondaryText,
                      fontSize: 13.5,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
