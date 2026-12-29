import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:provider/provider.dart';
import '../models/song_profile.dart';
import '../services/song_profile_service.dart';
import '../services/cloud_state.dart';
import '../services/remote_ui_config_service.dart';
import '../services/bytex_audio_playback_service.dart';
import '../services/appearance_service.dart';
import '../theme/app_tokens.dart';
import 'liquid_glass.dart';
import 'now_playing_sheet.dart';

/// Floating Island Dock:
/// Floating Capsule Dock containing the 3 primary tabs (Home, Photos, Library)
/// with an authentic inner capsule highlight indicator.
class LiquidNavBar extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onIndexChanged;

  const LiquidNavBar({
    super.key,
    required this.currentIndex,
    required this.onIndexChanged,
  });

  void _openNowPlaying(
      BuildContext context, BytexAudioPlaybackService playback) {
    if (playback.currentTrack == null) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => NowPlayingSheet(
        playbackService: playback,
        initialFile: playback.currentTrack!,
        playlist: playback.playlist.isNotEmpty
            ? playback.playlist
            : [playback.currentTrack!],
        onPlayFile: (f) => playback.playTrack(
          track: f,
          playlist: playback.playlist.isNotEmpty ? playback.playlist : [f],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final playback = kIsWeb ? null : BytexAudioPlaybackService.instance;
    final motionEnabled =
        context.watch<RemoteUiConfigService>().config.animationsEnabled &&
            !context.watch<AppearanceService>().reduceMotion &&
            !MediaQuery.disableAnimationsOf(context);
    final accent = context.watch<AppearanceService>().accentColor;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // ── FLOATING MINI MUSIC PLAYER (IF ACTIVE) ──
          if (playback != null)
          StreamBuilder<bool>(
            stream: playback.onPlayerStateChanged,
            builder: (context, _) {
              final track = playback.currentTrack;
              if (track == null) return const SizedBox.shrink();

              final cloudState =
                  Provider.of<CloudState>(context, listen: false);

              return Padding(
                padding: const EdgeInsets.only(left: 20, right: 20, bottom: 6),
                child: FutureBuilder<SongProfile>(
                  future: SongProfileService()
                      .getProfile(track.id, fallbackFile: track),
                  builder: (context, snapshot) {
                    final profile = snapshot.data;
                    final title = profile?.title ?? track.filename;
                    final artist =
                        profile?.artist ?? 'Music Studio • Playing now';

                    Widget artworkWidget;
                    if (!kIsWeb &&
                        profile?.coverPath != null &&
                        profile!.coverPath!.isNotEmpty &&
                        File(profile.coverPath!).existsSync()) {
                      artworkWidget = Image.file(
                        File(profile.coverPath!),
                        fit: BoxFit.cover,
                        width: 36,
                        height: 36,
                      );
                    } else if (profile?.coverUrl != null &&
                        profile!.coverUrl!.isNotEmpty) {
                      artworkWidget = CachedNetworkImage(
                        imageUrl: profile.coverUrl!,
                        httpHeaders: cloudState.hfToken.isNotEmpty
                            ? {
                                'Authorization':
                                    'Bearer ${cloudState.hfToken.trim()}'
                              }
                            : null,
                        fit: BoxFit.cover,
                        width: 36,
                        height: 36,
                        placeholder: (_, __) => Container(
                          color: const Color(0xFF2C2C2E),
                          child: const Center(
                            child: CupertinoActivityIndicator(
                              radius: 6,
                              color: Colors.white54,
                            ),
                          ),
                        ),
                        errorWidget: (_, __, ___) => const Center(
                          child: Icon(
                            CupertinoIcons.music_note,
                            color: Colors.white70,
                            size: 18,
                          ),
                        ),
                      );
                    } else {
                      artworkWidget = const Center(
                        child: Icon(
                          CupertinoIcons.music_note,
                          color: Colors.white70,
                          size: 18,
                        ),
                      );
                    }

                    final palette = AppPalette.of(context);
                    return Dismissible(
                      key: ValueKey('mini_music_capsule_${track.id}'),
                      direction: DismissDirection.horizontal,
                      dismissThresholds: const {
                        DismissDirection.startToEnd: 0.32,
                        DismissDirection.endToStart: 0.32,
                      },
                      onDismissed: (_) {
                        HapticFeedback.lightImpact();
                        playback.dismissMiniPlayer();
                      },
                      child: GestureDetector(
                        onTap: () => _openNowPlaying(context, playback),
                        child: LiquidGlass(
                        borderRadius: BorderRadius.circular(16),
                        blur: 18,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: SizedBox(
                          height: 48,
                          child: Row(
                            children: [
                              // Artwork
                              Hero(
                                tag: 'cloudex_art_${track.id}',
                                child: Material(
                                  color: Colors.transparent,
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(10),
                                    child: Container(
                                      width: 38,
                                      height: 38,
                                      color: palette.secondarySurface,
                                      child: artworkWidget,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              // Title & Artist
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: palette.primaryText,
                                        fontWeight: FontWeight.w600,
                                        fontSize: 13,
                                      ),
                                    ),
                                    Text(
                                      artist,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: accent,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              // Skip previous
                              IconButton(
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                  minWidth: 34,
                                  minHeight: 36,
                                ),
                                icon: Icon(
                                  CupertinoIcons.backward_fill,
                                  color: palette.primaryText,
                                  size: 17,
                                ),
                                onPressed: () {
                                  HapticFeedback.selectionClick();
                                  playback.skipPrevious();
                                },
                              ),
                              // Play / Pause
                              IconButton(
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                  minWidth: 34,
                                  minHeight: 36,
                                ),
                                icon: Icon(
                                  playback.isPlaying
                                      ? CupertinoIcons.pause_fill
                                      : CupertinoIcons.play_fill,
                                  color: palette.primaryText,
                                  size: 20,
                                ),
                                onPressed: () {
                                  HapticFeedback.selectionClick();
                                  if (playback.isPlaying) {
                                    playback.pause();
                                  } else {
                                    playback.resume();
                                  }
                                },
                              ),
                              // Skip next
                              IconButton(
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                  minWidth: 34,
                                  minHeight: 36,
                                ),
                                icon: Icon(
                                  CupertinoIcons.forward_fill,
                                  color: palette.primaryText,
                                  size: 17,
                                ),
                                onPressed: () {
                                  HapticFeedback.selectionClick();
                                  playback.skipNext();
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    );
                  },
                ),
              );
            },
          ),

          // UNIFIED SINGLE-PILL CAPSULE NAVIGATION DOCK
          Padding(
            padding: const EdgeInsets.only(left: 20, right: 20, bottom: 8),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 268),
                child: SizedBox(
                  height: 54,
                  child: LiquidGlass(
                    materialLevel: 2,
                    blur: 18,
                    refractStrength: 8.0,
                    chromaticStrength: 0.55,
                    borderRadius: BorderRadius.circular(27),
                    padding: const EdgeInsets.all(4),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final itemWidth = constraints.maxWidth / 3;
                        final clampedIndex = currentIndex.clamp(0, 2);
                        final indicatorDecoration = DecoratedBox(
                          decoration: BoxDecoration(
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.14)
                                : Colors.white.withValues(alpha: 0.92),
                            borderRadius: BorderRadius.circular(23),
                            border: Border.all(
                              color: isDark
                                  ? Colors.white.withValues(alpha: 0.14)
                                  : Colors.black.withValues(alpha: 0.06),
                              width: 0.75,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(
                                    alpha: isDark ? 0.18 : 0.05),
                                blurRadius: 8,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                        );
                        return Stack(
                          children: [
                            // Single smooth gliding indicator inside the unified dock
                            if (motionEnabled)
                              AnimatedPositioned(
                                duration: const Duration(milliseconds: 300),
                                curve: Curves.easeOutCubic,
                                left: clampedIndex * itemWidth,
                                top: 0,
                                bottom: 0,
                                width: itemWidth,
                                child: indicatorDecoration,
                              )
                            else
                              Positioned(
                                left: clampedIndex * itemWidth,
                                top: 0,
                                bottom: 0,
                                width: itemWidth,
                                child: indicatorDecoration,
                              ),
                            Row(
                              children: [
                                _buildTabItem(
                                  index: 0,
                                  icon: CupertinoIcons.house_fill,
                                  label: 'Home',
                                  motionEnabled: motionEnabled,
                                  isDark: isDark,
                                  accent: accent,
                                ),
                                _buildTabItem(
                                  index: 1,
                                  icon:
                                      CupertinoIcons.photo_fill_on_rectangle_fill,
                                  label: 'Photos',
                                  motionEnabled: motionEnabled,
                                  isDark: isDark,
                                  accent: accent,
                                ),
                                _buildTabItem(
                                  index: 2,
                                  icon: CupertinoIcons.folder_fill,
                                  label: 'Library',
                                  motionEnabled: motionEnabled,
                                  isDark: isDark,
                                  accent: accent,
                                ),
                              ],
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabItem({
    required int index,
    required IconData icon,
    required String label,
    required bool motionEnabled,
    required bool isDark,
    required Color accent,
  }) {
    final isSelected = currentIndex == index;

    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.lightImpact();
          onIndexChanged(index);
        },
        child: Center(
          child: AnimatedScale(
            scale: isSelected ? 1.03 : 0.98,
            duration: motionEnabled
                ? const Duration(milliseconds: 240)
                : Duration.zero,
            curve: Curves.easeOutCubic,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 19,
                  color: isSelected
                      ? (isDark ? Colors.white : const Color(0xFF0A0B0F))
                      : (isDark
                          ? const Color(0xFF9CA3AF)
                          : const Color(0xFF525866)),
                ),
                const SizedBox(height: 1.5),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: isSelected
                        ? (isDark ? Colors.white : const Color(0xFF0A0B0F))
                        : (isDark
                            ? const Color(0xFF9CA3AF)
                            : const Color(0xFF525866)),
                    fontSize: 10,
                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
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
