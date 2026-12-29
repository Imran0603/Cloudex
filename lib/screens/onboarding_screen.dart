import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// SharedPreferences key marking that the user has seen or skipped
/// the first-time feature introduction before reaching the login page.
const String kOnboardingCompletedPrefKey = 'cdx_onboarding_completed_v1';

class _OnboardingFeaturePoint {
  final IconData icon;
  final String text;

  const _OnboardingFeaturePoint(this.icon, this.text);
}

class _OnboardingSlideData {
  final String eyebrow;
  final String title;
  final String subtitle;
  final Color accent;
  final List<_OnboardingFeaturePoint> points;
  final _SlideVisualKind visualKind;

  const _OnboardingSlideData({
    required this.eyebrow,
    required this.title,
    required this.subtitle,
    required this.accent,
    required this.points,
    required this.visualKind,
  });
}

enum _SlideVisualKind {
  cloudStorage,
  privateVault,
  musicStudio,
  ecosystem,
}

/// Global-app style first-time feature introduction screen.
/// Shown once on fresh install before [CloudeXAuthScreen], with a top-right
/// Skip button and swipeable feature highlights.
class OnboardingScreen extends StatefulWidget {
  final VoidCallback onCompleted;

  const OnboardingScreen({
    super.key,
    required this.onCompleted,
  });

  static Future<void> markCompleted() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(kOnboardingCompletedPrefKey, true);
    } catch (_) {}
  }

  static Future<bool> hasCompleted() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(kOnboardingCompletedPrefKey) ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final PageController _pageController = PageController();
  int _currentPage = 0;
  bool _finishing = false;

  static const List<_OnboardingSlideData> _slides = [
    _OnboardingSlideData(
      eyebrow: 'CLOUDEX STORAGE',
      title: 'Your Personal Cloud,\nFast on Any Network',
      subtitle:
          'Store photos, videos, documents, and audio in your own private cloud dataset with zero-lag playback.',
      accent: Color(0xFF0A84FF),
      visualKind: _SlideVisualKind.cloudStorage,
      points: [
        _OnboardingFeaturePoint(
          CupertinoIcons.photo_on_rectangle,
          'Smart date gallery with smooth 4-stage zoom',
        ),
        _OnboardingFeaturePoint(
          CupertinoIcons.play_circle_fill,
          'Instant cached video streaming & instant replay',
        ),
        _OnboardingFeaturePoint(
          CupertinoIcons.arrow_2_circlepath,
          'Background sync for uploads, moves & downloads',
        ),
      ],
    ),
    _OnboardingSlideData(
      eyebrow: 'PRIVATE VAULT',
      title: 'Protected by Lock,\nBuilt for Privacy',
      subtitle:
          'Keep sensitive media and albums behind biometric or PIN verification that re-locks automatically.',
      accent: Color(0xFFBF5AF2),
      visualKind: _SlideVisualKind.privateVault,
      points: [
        _OnboardingFeaturePoint(
          CupertinoIcons.lock_shield_fill,
          'Auto-locks every time you leave Private Vault',
        ),
        _OnboardingFeaturePoint(
          CupertinoIcons.folder_fill_badge_person_crop,
          'Dedicated private albums separated from gallery',
        ),
        _OnboardingFeaturePoint(
          CupertinoIcons.trash,
          '30-day Recently Deleted with one-tap extend',
        ),
      ],
    ),
    _OnboardingSlideData(
      eyebrow: 'MUSIC STUDIO',
      title: 'Live Synced Lyrics &\nReal Beat Haptics',
      subtitle:
          'Listen with real-time synchronized lyrics, pronunciation guides, and precision beat-reactive haptics.',
      accent: Color(0xFF30D158),
      visualKind: _SlideVisualKind.musicStudio,
      points: [
        _OnboardingFeaturePoint(
          CupertinoIcons.music_note_list,
          'Synced lyrics with ABC pronunciation for any language',
        ),
        _OnboardingFeaturePoint(
          CupertinoIcons.waveform_path_ecg,
          '808, kick, snare & hi-hat haptic + flashlight sync',
        ),
        _OnboardingFeaturePoint(
          CupertinoIcons.headphones,
          'Instant discovery playback & HyperIsland controls',
        ),
      ],
    ),
    _OnboardingSlideData(
      eyebrow: 'ECOSYSTEM',
      title: 'Learn, Chat & Link\nYour PC in Seconds',
      subtitle:
          'Study multilingual AI courses, message friends privately, and connect your desktop seamlessly.',
      accent: Color(0xFFFF9F0A),
      visualKind: _SlideVisualKind.ecosystem,
      points: [
        _OnboardingFeaturePoint(
          CupertinoIcons.book_fill,
          'CloudeX Learn with global language & math typography',
        ),
        _OnboardingFeaturePoint(
          CupertinoIcons.chat_bubble_2_fill,
          'Private CloudeX Chat & course join codes',
        ),
        _OnboardingFeaturePoint(
          CupertinoIcons.desktopcomputer,
          'One-command PC sync via npx cx-pc',
        ),
      ],
    ),
  ];

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _completeOnboarding() async {
    if (_finishing) return;
    _finishing = true;
    HapticFeedback.lightImpact();
    await OnboardingScreen.markCompleted();
    if (!mounted) return;
    widget.onCompleted();
  }

  void _nextPage() {
    HapticFeedback.selectionClick();
    if (_currentPage < _slides.length - 1) {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 340),
        curve: Curves.easeOutCubic,
      );
    } else {
      _completeOnboarding();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF000000) : const Color(0xFFF6F7F9);
    final surfaceColor =
        isDark ? const Color(0xFF121316) : const Color(0xFFFFFFFF);
    final borderColor =
        isDark ? const Color(0xFF24262B) : const Color(0xFFE5E7EC);
    final textPrimary =
        isDark ? const Color(0xFFF7F8FA) : const Color(0xFF111318);
    final textSecondary =
        isDark ? const Color(0xFF9EA4B0) : const Color(0xFF5A6270);
    final activeSlide = _slides[_currentPage];
    final isLast = _currentPage == _slides.length - 1;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: bgColor,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                children: [
                  // Top Bar: CloudeX brand mark + Skip button
                  Padding(
                    padding: const EdgeInsets.fromLTRB(22, 12, 14, 4),
                    child: Row(
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.asset(
                                'assets/icon/app_icon.png',
                                width: 26,
                                height: 26,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => Icon(
                                  CupertinoIcons.cloud_fill,
                                  size: 22,
                                  color: activeSlide.accent,
                                ),
                              ),
                            ),
                            const SizedBox(width: 9),
                            RichText(
                              text: TextSpan(
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.3,
                                  color: textPrimary,
                                ),
                                children: [
                                  const TextSpan(text: 'Cloude'),
                                  TextSpan(
                                    text: 'X',
                                    style: TextStyle(color: activeSlide.accent),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const Spacer(),
                        TextButton(
                          onPressed: _completeOnboarding,
                          style: TextButton.styleFrom(
                            foregroundColor: textSecondary,
                            minimumSize: const Size(56, 44),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                          child: const Text(
                            'Skip',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Swipeable feature slides
                  Expanded(
                    child: PageView.builder(
                      controller: _pageController,
                      physics: const BouncingScrollPhysics(),
                      itemCount: _slides.length,
                      onPageChanged: (idx) {
                        if (_currentPage != idx) {
                          setState(() => _currentPage = idx);
                        }
                      },
                      itemBuilder: (context, index) {
                        final slide = _slides[index];
                        return SingleChildScrollView(
                          physics: const BouncingScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(24, 10, 24, 16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _SlideHeroVisual(
                                kind: slide.visualKind,
                                accent: slide.accent,
                                isDark: isDark,
                                surfaceColor: surfaceColor,
                                borderColor: borderColor,
                              ),
                              const SizedBox(height: 26),
                              Text(
                                slide.eyebrow,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 1.2,
                                  color: slide.accent,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                slide.title,
                                style: TextStyle(
                                  fontSize: 28,
                                  fontWeight: FontWeight.w700,
                                  height: 1.16,
                                  letterSpacing: -0.6,
                                  color: textPrimary,
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                slide.subtitle,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w400,
                                  height: 1.48,
                                  color: textSecondary,
                                ),
                              ),
                              const SizedBox(height: 22),
                              Container(
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: surfaceColor,
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: borderColor,
                                    width: 1,
                                  ),
                                ),
                                child: Column(
                                  children: [
                                    for (int i = 0;
                                        i < slide.points.length;
                                        i++) ...[
                                      if (i > 0)
                                        Divider(
                                          height: 20,
                                          thickness: 0.7,
                                          color: borderColor,
                                        ),
                                      Row(
                                        children: [
                                          Container(
                                            width: 34,
                                            height: 34,
                                            decoration: BoxDecoration(
                                              color: slide.accent
                                                  .withValues(alpha: 0.13),
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                            ),
                                            child: Icon(
                                              slide.points[i].icon,
                                              size: 18,
                                              color: slide.accent,
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Text(
                                              slide.points[i].text,
                                              style: TextStyle(
                                                fontSize: 14,
                                                fontWeight: FontWeight.w500,
                                                height: 1.35,
                                                color: textPrimary,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),

                  // Bottom page indicators + primary button
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: List.generate(_slides.length, (i) {
                            final active = i == _currentPage;
                            return AnimatedContainer(
                              duration: const Duration(milliseconds: 240),
                              curve: Curves.easeOutCubic,
                              margin: const EdgeInsets.symmetric(horizontal: 4),
                              height: 7,
                              width: active ? 24 : 7,
                              decoration: BoxDecoration(
                                color: active
                                    ? activeSlide.accent
                                    : (isDark
                                        ? Colors.white.withValues(alpha: 0.22)
                                        : Colors.black.withValues(alpha: 0.16)),
                                borderRadius: BorderRadius.circular(999),
                              ),
                            );
                          }),
                        ),
                        const SizedBox(height: 20),
                        SizedBox(
                          width: double.infinity,
                          height: 54,
                          child: FilledButton(
                            onPressed: _nextPage,
                            style: FilledButton.styleFrom(
                              backgroundColor: activeSlide.accent,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  isLast ? 'Get Started' : 'Continue',
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: -0.1,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Icon(
                                  isLast
                                      ? CupertinoIcons.arrow_right_circle_fill
                                      : CupertinoIcons.arrow_right,
                                  size: 18,
                                ),
                              ],
                            ),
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
}

class _SlideHeroVisual extends StatelessWidget {
  final _SlideVisualKind kind;
  final Color accent;
  final bool isDark;
  final Color surfaceColor;
  final Color borderColor;

  const _SlideHeroVisual({
    required this.kind,
    required this.accent,
    required this.isDark,
    required this.surfaceColor,
    required this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      height: 176,
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: borderColor, width: 1),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Subtle radial ambient glow behind hero emblem
          Container(
            width: 140,
            height: 140,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  accent.withValues(alpha: isDark ? 0.26 : 0.16),
                  accent.withValues(alpha: 0.0),
                ],
              ),
            ),
          ),
          _buildContent(),
        ],
      ),
    );
  }

  Widget _buildContent() {
    switch (kind) {
      case _SlideVisualKind.cloudStorage:
        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _MiniTile(
              icon: CupertinoIcons.photo_fill,
              accent: accent,
              isDark: isDark,
            ),
            const SizedBox(width: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(22),
              child: Image.asset(
                'assets/icon/app_icon.png',
                width: 84,
                height: 84,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => _CenterBadge(
                  icon: CupertinoIcons.cloud_fill,
                  accent: accent,
                ),
              ),
            ),
            const SizedBox(width: 14),
            _MiniTile(
              icon: CupertinoIcons.videocam_fill,
              accent: accent,
              isDark: isDark,
            ),
          ],
        );
      case _SlideVisualKind.privateVault:
        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _MiniTile(
              icon: CupertinoIcons.eye_slash_fill,
              accent: accent,
              isDark: isDark,
            ),
            const SizedBox(width: 14),
            _CenterBadge(
              icon: CupertinoIcons.lock_shield_fill,
              accent: accent,
            ),
            const SizedBox(width: 14),
            _MiniTile(
              icon: CupertinoIcons.checkmark_shield_fill,
              accent: accent,
              isDark: isDark,
            ),
          ],
        );
      case _SlideVisualKind.musicStudio:
        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _MiniTile(
              icon: CupertinoIcons.captions_bubble_fill,
              accent: accent,
              isDark: isDark,
            ),
            const SizedBox(width: 14),
            _CenterBadge(
              icon: CupertinoIcons.music_note_2,
              accent: accent,
            ),
            const SizedBox(width: 14),
            _MiniTile(
              icon: CupertinoIcons.waveform,
              accent: accent,
              isDark: isDark,
            ),
          ],
        );
      case _SlideVisualKind.ecosystem:
        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _AssetBadge(
              assetPath: 'assets/icon/cloudearn_icon.png',
              fallbackIcon: CupertinoIcons.book_fill,
              accent: accent,
            ),
            const SizedBox(width: 14),
            const _AssetBadge(
              assetPath: 'assets/icon/cloudhat_icon.png',
              fallbackIcon: CupertinoIcons.chat_bubble_2_fill,
              accent: Color(0xFF0A84FF),
            ),
            const SizedBox(width: 14),
            _MiniTile(
              icon: CupertinoIcons.desktopcomputer,
              accent: accent,
              isDark: isDark,
              size: 64,
              iconSize: 28,
            ),
          ],
        );
    }
  }
}

class _CenterBadge extends StatelessWidget {
  final IconData icon;
  final Color accent;

  const _CenterBadge({required this.icon, required this.accent});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 84,
      height: 84,
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: accent.withValues(alpha: 0.40),
          width: 1.2,
        ),
      ),
      child: Icon(icon, size: 40, color: accent),
    );
  }
}

class _AssetBadge extends StatelessWidget {
  final String assetPath;
  final IconData fallbackIcon;
  final Color accent;

  const _AssetBadge({
    required this.assetPath,
    required this.fallbackIcon,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Image.asset(
        assetPath,
        width: 68,
        height: 68,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => Container(
          width: 68,
          height: 68,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Icon(fallbackIcon, size: 30, color: accent),
        ),
      ),
    );
  }
}

class _MiniTile extends StatelessWidget {
  final IconData icon;
  final Color accent;
  final bool isDark;
  final double size;
  final double iconSize;

  const _MiniTile({
    required this.icon,
    required this.accent,
    required this.isDark,
    this.size = 50,
    this.iconSize = 22,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.06)
            : Colors.black.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.10)
              : Colors.black.withValues(alpha: 0.08),
          width: 1,
        ),
      ),
      child: Icon(icon, size: iconSize, color: accent),
    );
  }
}
