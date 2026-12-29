import 'dart:io';
import 'package:audioplayers/audioplayers.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:emoji_picker_flutter/locales/default_emoji_set_locale.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';
import '../services/sticker_pack_service.dart';
import '../theme/app_tokens.dart';
import 'liquid_glass.dart';
import 'messenger_attachment_sheets.dart';

const MethodChannel _stickerNativeChannel =
    MethodChannel('com.bytex.cloudex/audio_player');

/// Full Unicode 15.1 Emoji keyboard (1,800+ emojis across all 8 Apple categories)
/// + Custom Media Sticker Studio & Tray (Photo + optional Audio, Video with Sound + Trim,
///   Favorites, and Recents).
class MessengerMediaTray extends StatefulWidget {
  final ValueChanged<String> onEmojiSelected;
  final ValueChanged<CloudeXSticker> onStickerSelected;
  final VoidCallback onBackspace;

  const MessengerMediaTray({
    super.key,
    required this.onEmojiSelected,
    required this.onStickerSelected,
    required this.onBackspace,
  });

  @override
  State<MessengerMediaTray> createState() => _MessengerMediaTrayState();
}

class _MessengerMediaTrayState extends State<MessengerMediaTray> {
  final StickerPackService _stickers = StickerPackService.instance;
  final TextEditingController _searchCtrl = TextEditingController();
  final AudioPlayer _previewPlayer = AudioPlayer();

  late final List<CategoryEmoji> _emojiCategories;
  int _mode = 0; // 0 = Full Emoji, 1 = Custom Media Stickers
  int _stickerTab = 0; // 0 = All, 1 = Recents, 2 = Favorites
  int _emojiCategoryIdx = 0; // -1 = Recents, 0..7 = Full 8 Categories
  int _skinToneIdx = 0;
  String _query = '';
  String? _playingStickerId;

  static const List<String> _skinToneModifiers = [
    '',
    '\u{1F3FB}',
    '\u{1F3FC}',
    '\u{1F3FD}',
    '\u{1F3FE}',
    '\u{1F3FF}',
  ];

  static const List<(Category, IconData)> _categoryTabs = [
    (Category.SMILEYS, CupertinoIcons.smiley),
    (Category.ANIMALS, CupertinoIcons.paw),
    (Category.FOODS, CupertinoIcons.cart),
    (Category.ACTIVITIES, CupertinoIcons.sportscourt),
    (Category.TRAVEL, CupertinoIcons.car),
    (Category.OBJECTS, CupertinoIcons.lightbulb),
    (Category.SYMBOLS, CupertinoIcons.number),
    (Category.FLAGS, CupertinoIcons.flag),
  ];

  @override
  void initState() {
    super.initState();
    _emojiCategories = getDefaultEmojiLocale(const Locale('en'));
    _stickers.ensureLoaded();
    _previewPlayer.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _playingStickerId = null);
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _previewPlayer.dispose();
    super.dispose();
  }

  String _applySkinTone(Emoji item) {
    final mod = _skinToneModifiers[_skinToneIdx];
    if (mod.isEmpty || !item.hasSkinTone) return item.emoji;
    return EmojiPickerUtils().applySkinTone(item, mod).emoji;
  }

  static String _appleEmojiCdnUrl(String emoji) {
    final hasKeycap = emoji.contains('\u20E3');
    final runes = emoji.runes
        .where((r) => hasKeycap ? true : r != 0xFE0F)
        .map((r) => r.toRadixString(16).toLowerCase().padLeft(4, '0'))
        .join('-');
    return 'https://cdn.jsdelivr.net/npm/emoji-datasource-apple@15.1.2/img/apple/64/$runes.png';
  }

  Widget _buildEmojiGlyph(String emoji) {
    final isAppleOs = !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.macOS);
    if (isAppleOs) {
      return Text(emoji, style: const TextStyle(fontSize: 27));
    }
    return CachedNetworkImage(
      imageUrl: _appleEmojiCdnUrl(emoji),
      width: 28,
      height: 28,
      fit: BoxFit.contain,
      fadeInDuration: Duration.zero,
      placeholder: (_, __) => Text(emoji, style: const TextStyle(fontSize: 25)),
      errorWidget: (_, __, ___) =>
          Text(emoji, style: const TextStyle(fontSize: 25)),
    );
  }

  Future<void> _previewStickerAudio(CloudeXSticker sticker) async {
    if (!sticker.hasAudio || kIsWeb || sticker.audioPath == null) return;
    try {
      if (_playingStickerId == sticker.id) {
        await _previewPlayer.stop();
        if (mounted) setState(() => _playingStickerId = null);
        return;
      }
      await _previewPlayer.stop();
      setState(() => _playingStickerId = sticker.id);
      await _previewPlayer.play(DeviceFileSource(sticker.audioPath!));
    } catch (_) {
      if (mounted) setState(() => _playingStickerId = null);
    }
  }

  Future<void> _openStickerStudio() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _CustomStickerStudioSheet(),
    );
  }

  Future<void> _showStickerOptions(CloudeXSticker sticker) async {
    HapticFeedback.mediumImpact();
    await showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: Text(sticker.label.isNotEmpty
            ? sticker.label
            : (sticker.isVideo ? 'Video Sticker' : 'Photo Sticker')),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(ctx);
              _stickers.toggleFavorite(sticker.id);
            },
            child: Text(
              sticker.isFavorite ? 'Remove from Favorites' : 'Add to Favorites',
            ),
          ),
          if (sticker.hasAudio)
            CupertinoActionSheetAction(
              onPressed: () {
                Navigator.pop(ctx);
                _previewStickerAudio(sticker);
              },
              child: const Text('Preview Audio'),
            ),
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () {
              Navigator.pop(ctx);
              _stickers.deleteCustomSticker(sticker.id);
            },
            child: const Text('Delete Sticker'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final isDark = palette.isDark;
    final primary = palette.primaryText;
    final muted = palette.mutedText;
    final surface = palette.primarySurface;
    final divider = palette.border;

    return AnimatedBuilder(
      animation: _stickers,
      builder: (context, _) {
        return LiquidGlass(
          materialLevel: 2,
          blur: 22,
          refractStrength: 8.0,
          chromaticStrength: 0.4,
          enableJellyFeedback: false,
          customShadows: const [],
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          tintColor: surface.withValues(alpha: isDark ? 0.94 : 0.96),
          border: Border(top: BorderSide(color: divider, width: 0.6)),
          child: SizedBox(
            height: 336,
            child: Column(
              children: [
                // Top Mode Switcher (Emoji | Stickers)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 10, 6),
                  child: Row(
                    children: [
                      _modeTab('Emoji', 0, palette),
                      const SizedBox(width: 6),
                      _modeTab('Stickers', 1, palette),
                      const Spacer(),
                      if (_mode == 0)
                        IconButton(
                          tooltip: 'Backspace',
                          visualDensity: VisualDensity.compact,
                          onPressed: widget.onBackspace,
                          icon: Icon(
                            CupertinoIcons.delete_left,
                            size: 20,
                            color: muted,
                          ),
                        )
                      else
                        GestureDetector(
                          onTap: _openStickerStudio,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 11, vertical: 6),
                            decoration: BoxDecoration(
                              color: palette.primaryAccent,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(CupertinoIcons.add,
                                    size: 14, color: Colors.white),
                                SizedBox(width: 4),
                                Text(
                                  'Create',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),

                if (_mode == 0) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 34,
                            child: CupertinoSearchTextField(
                              controller: _searchCtrl,
                              placeholder: 'Search all 1,800+ emojis...',
                              style: TextStyle(color: primary, fontSize: 13),
                              placeholderStyle:
                                  TextStyle(color: muted, fontSize: 13),
                              onChanged: (v) => setState(
                                  () => _query = v.trim().toLowerCase()),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        GestureDetector(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() {
                              _skinToneIdx =
                                  (_skinToneIdx + 1) % _skinToneModifiers.length;
                            });
                          },
                          child: Container(
                            width: 34,
                            height: 34,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: palette.secondarySurface,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: divider),
                            ),
                            child: _buildEmojiGlyph(
                              _applySkinTone(
                                  const Emoji('👋', 'wave', hasSkinTone: true)),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(child: _buildFullEmojiGrid(muted)),
                  Container(
                    height: 38,
                    decoration: BoxDecoration(
                      border: Border(top: BorderSide(color: divider, width: 0.5)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _catIcon(CupertinoIcons.clock, -1, primary, muted),
                        for (int i = 0; i < _categoryTabs.length; i++)
                          _catIcon(_categoryTabs[i].$2, i, primary, muted),
                      ],
                    ),
                  ),
                ] else ...[
                  // Sticker Sub-tabs: All | Recents | Favorites
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                    child: Row(
                      children: [
                        _stickerSubChip(
                          label: 'All (${_stickers.allStickers.length})',
                          icon: CupertinoIcons.square_grid_2x2,
                          index: 0,
                          palette: palette,
                        ),
                        const SizedBox(width: 6),
                        _stickerSubChip(
                          label: 'Recent',
                          icon: CupertinoIcons.clock,
                          index: 1,
                          palette: palette,
                        ),
                        const SizedBox(width: 6),
                        _stickerSubChip(
                          label: 'Favorites',
                          icon: CupertinoIcons.star_fill,
                          index: 2,
                          palette: palette,
                        ),
                      ],
                    ),
                  ),
                  Expanded(child: _buildStickersGrid(palette)),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _modeTab(String label, int index, AppPalette palette) {
    final active = _mode == index;
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() => _mode = index);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
        decoration: BoxDecoration(
          color: active ? palette.secondarySurface : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: active ? palette.border : Colors.transparent,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? palette.primaryText : palette.mutedText,
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _stickerSubChip({
    required String label,
    required IconData icon,
    required int index,
    required AppPalette palette,
  }) {
    final active = _stickerTab == index;
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() => _stickerTab = index);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: active
              ? palette.primaryAccent.withValues(alpha: 0.16)
              : palette.secondarySurface,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(
            color: active ? palette.primaryAccent : palette.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 12,
              color: active ? palette.primaryAccent : palette.mutedText,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                color: active ? palette.primaryAccent : palette.primaryText,
                fontSize: 11.5,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _catIcon(IconData icon, int idx, Color primary, Color muted) {
    final active = _query.isEmpty && _emojiCategoryIdx == idx;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() {
          _query = '';
          _searchCtrl.clear();
          _emojiCategoryIdx = idx;
        });
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Icon(icon, size: 18, color: active ? primary : muted),
      ),
    );
  }

  Widget _buildFullEmojiGrid(Color muted) {
    final List<String> list;
    if (_query.isNotEmpty) {
      list = [
        for (final cat in _emojiCategories)
          for (final item in cat.emoji)
            if (item.name.toLowerCase().contains(_query) ||
                item.emoji.contains(_query))
              _applySkinTone(item),
      ];
    } else if (_emojiCategoryIdx == -1) {
      list = _stickers.recentEmojis;
    } else {
      final targetCat = _categoryTabs[_emojiCategoryIdx].$1;
      final found =
          _emojiCategories.where((c) => c.category == targetCat).firstOrNull;
      list = (found?.emoji ?? const <Emoji>[]).map(_applySkinTone).toList();
    }

    if (list.isEmpty) {
      return Center(
        child: Text('No matching emoji', style: TextStyle(color: muted)),
      );
    }

    return GridView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 8,
        mainAxisSpacing: 4,
        crossAxisSpacing: 4,
      ),
      itemCount: list.length,
      itemBuilder: (_, idx) {
        final em = list[idx];
        return GestureDetector(
          onTap: () {
            HapticFeedback.selectionClick();
            _stickers.recordRecentEmoji(em);
            widget.onEmojiSelected(em);
          },
          child: Center(child: _buildEmojiGlyph(em)),
        );
      },
    );
  }

  Widget _buildStickersGrid(AppPalette palette) {
    final list = _stickerTab == 1
        ? _stickers.recentStickers
        : (_stickerTab == 2
            ? _stickers.favoriteStickers
            : _stickers.allStickers);

    if (list.isEmpty) {
      final emptyTitle = _stickerTab == 1
          ? 'No recent stickers yet'
          : (_stickerTab == 2
              ? 'No favorite stickers yet'
              : 'Create your first Sticker');
      final emptySub = _stickerTab == 2
          ? 'Long-press any sticker to add it to Favorites.'
          : 'Turn any photo or trimmed video (with sound) into a custom sticker.';
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                _stickerTab == 2
                    ? CupertinoIcons.star
                    : CupertinoIcons.sparkles,
                size: 30,
                color: palette.mutedText,
              ),
              const SizedBox(height: 8),
              Text(
                emptyTitle,
                style: TextStyle(
                  color: palette.primaryText,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                emptySub,
                textAlign: TextAlign.center,
                style: TextStyle(color: palette.mutedText, fontSize: 12),
              ),
              if (_stickerTab == 0) ...[
                const SizedBox(height: 12),
                CupertinoButton(
                  color: palette.primaryAccent,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  minimumSize: Size.zero,
                  borderRadius: BorderRadius.circular(12),
                  onPressed: _openStickerStudio,
                  child: const Text(
                    'Open Sticker Studio',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 12),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 4,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 1.0,
      ),
      itemCount: list.length,
      itemBuilder: (_, idx) {
        final s = list[idx];
        final hasThumb = !kIsWeb &&
            s.imagePath != null &&
            s.imagePath!.isNotEmpty &&
            File(s.imagePath!).existsSync();
        final isPlaying = _playingStickerId == s.id;

        return GestureDetector(
          onTap: () {
            HapticFeedback.selectionClick();
            _stickers.recordStickerUsed(s.id);
            widget.onStickerSelected(s);
          },
          onLongPress: () => _showStickerOptions(s),
          child: Container(
            decoration: BoxDecoration(
              color: palette.secondarySurface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: palette.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (hasThumb)
                  Image.file(
                    File(s.imagePath!),
                    fit: BoxFit.cover,
                    cacheWidth: 220,
                  )
                else
                  Center(
                    child: Icon(
                      s.isVideo
                          ? CupertinoIcons.videocam_fill
                          : CupertinoIcons.photo,
                      size: 28,
                      color: palette.mutedText,
                    ),
                  ),
                // Favorite star badge (top-left)
                if (s.isFavorite)
                  Positioned(
                    left: 4,
                    top: 4,
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.65),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        CupertinoIcons.star_fill,
                        size: 10,
                        color: Color(0xFFFACC15),
                      ),
                    ),
                  ),
                // Sound / Video badge (bottom-right)
                if (s.hasSound)
                  Positioned(
                    right: 4,
                    bottom: 4,
                    child: GestureDetector(
                      onTap: s.hasAudio ? () => _previewStickerAudio(s) : null,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 5, vertical: 2),
                        decoration: BoxDecoration(
                          color: isPlaying
                              ? const Color(0xFF16A34A)
                              : Colors.black.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              s.isVideo
                                  ? CupertinoIcons.play_fill
                                  : (isPlaying
                                      ? CupertinoIcons.stop_fill
                                      : CupertinoIcons.speaker_2_fill),
                              size: 10,
                              color: Colors.white,
                            ),
                            if (s.isVideo) ...[
                              const SizedBox(width: 2),
                              const Icon(
                                CupertinoIcons.speaker_2_fill,
                                size: 9,
                                color: Colors.white,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Dedicated Studio sheet to create real custom Photo Stickers (with optional audio)
/// or Video Stickers (with interactive RangeSlider trimmer & original sound preserved).
class _CustomStickerStudioSheet extends StatefulWidget {
  const _CustomStickerStudioSheet();

  @override
  State<_CustomStickerStudioSheet> createState() =>
      _CustomStickerStudioSheetState();
}

class _CustomStickerStudioSheetState extends State<_CustomStickerStudioSheet> {
  int _typeIdx = 0; // 0 = Photo Sticker, 1 = Video Sticker (with Sound)
  final TextEditingController _labelCtrl = TextEditingController();
  final AudioPlayer _audioPreview = AudioPlayer();

  File? _photoFile;
  File? _audioFile;
  bool _audioPlaying = false;

  File? _videoFile;
  VideoPlayerController? _videoCtrl;
  double _videoDurationSec = 0;
  RangeValues _trimRange = const RangeValues(0, 6);
  bool _videoMuted = false;
  bool _saving = false;
  bool _addToFavorites = false;

  @override
  void initState() {
    super.initState();
    _audioPreview.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _audioPlaying = false);
    });
  }

  @override
  void dispose() {
    _labelCtrl.dispose();
    _audioPreview.dispose();
    _videoCtrl?.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    final res = await MessengerInAppGallerySheet.show(
      context,
      imagesOnly: true,
      titleOverride: 'Choose Photo for Sticker',
    );
    if (res?.localFile != null && mounted) {
      setState(() => _photoFile = res!.localFile);
    }
  }

  Future<void> _pickAudio() async {
    final file = await MessengerInAppAudioSheet.show(
      context,
      titleOverride: 'Attach Sticker Audio',
      actionLabel: 'Attach',
    );
    if (file != null && mounted) {
      await _audioPreview.stop();
      setState(() {
        _audioFile = file;
        _audioPlaying = false;
      });
    }
  }

  Future<void> _toggleAudioPreview() async {
    if (_audioFile == null || kIsWeb) return;
    if (_audioPlaying) {
      await _audioPreview.stop();
      if (mounted) setState(() => _audioPlaying = false);
      return;
    }
    await _audioPreview.stop();
    setState(() => _audioPlaying = true);
    await _audioPreview.play(DeviceFileSource(_audioFile!.path));
  }

  Future<void> _pickVideo() async {
    final res = await MessengerInAppGallerySheet.show(
      context,
      videosOnly: true,
      titleOverride: 'Choose Video for Sticker',
    );
    final file = res?.localFile;
    if (file == null || !mounted) return;

    await _videoCtrl?.dispose();
    final ctrl = VideoPlayerController.file(file);
    await ctrl.initialize();
    final durSec = (ctrl.value.duration.inMilliseconds / 1000.0).clamp(0.5, 600.0);
    final initialEnd = durSec < 6.0 ? durSec : 6.0;

    ctrl.setLooping(true);
    ctrl.setVolume(_videoMuted ? 0.0 : 1.0);
    ctrl.addListener(_enforceTrimLoop);
    await ctrl.seekTo(Duration.zero);
    await ctrl.play();

    if (mounted) {
      setState(() {
        _videoFile = file;
        _videoCtrl = ctrl;
        _videoDurationSec = durSec;
        _trimRange = RangeValues(0, initialEnd);
      });
    }
  }

  void _enforceTrimLoop() {
    final ctrl = _videoCtrl;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    final posSec = ctrl.value.position.inMilliseconds / 1000.0;
    if (posSec >= _trimRange.end || posSec < _trimRange.start - 0.15) {
      ctrl.seekTo(Duration(milliseconds: (_trimRange.start * 1000).round()));
    }
  }

  Future<String?> _extractVideoThumbToFile(String videoPath) async {
    if (kIsWeb || !Platform.isAndroid) return null;
    try {
      final bytes = await _stickerNativeChannel.invokeMethod<Uint8List>(
        'getMediaThumbnail',
        {'uri': '', 'path': videoPath, 'isVideo': true, 'size': 320},
      );
      if (bytes == null || bytes.isEmpty) return null;
      final appDir = await getApplicationDocumentsDirectory();
      final dir = Directory('${appDir.path}/custom_stickers');
      if (!await dir.exists()) await dir.create(recursive: true);
      final f = File('${dir.path}/stk_thumb_${DateTime.now().millisecondsSinceEpoch}.jpg');
      await f.writeAsBytes(bytes, flush: true);
      return f.path;
    } catch (_) {
      return null;
    }
  }

  Future<void> _saveSticker() async {
    if (_saving) return;
    if (_typeIdx == 0 && _photoFile == null) return;
    if (_typeIdx == 1 && _videoFile == null) return;

    setState(() => _saving = true);
    try {
      if (_typeIdx == 0) {
        await StickerPackService.instance.addCustomSticker(
          label: _labelCtrl.text.trim(),
          mediaType: 'image',
          imagePath: _photoFile!.path,
          audioPath: _audioFile?.path,
          favorite: _addToFavorites,
        );
      } else {
        final startMs = (_trimRange.start * 1000).round();
        final endMs = (_trimRange.end * 1000).round();
        String finalVideoPath = _videoFile!.path;
        if (!kIsWeb && Platform.isAndroid) {
          final trimmed = await _stickerNativeChannel.invokeMethod<String>(
            'trimVideoClip',
            {
              'sourcePath': _videoFile!.path,
              'startMs': startMs,
              'endMs': endMs,
            },
          );
          if (trimmed != null && trimmed.isNotEmpty && File(trimmed).existsSync()) {
            finalVideoPath = trimmed;
          }
        }
        final thumbPath = await _extractVideoThumbToFile(finalVideoPath);
        await StickerPackService.instance.addCustomSticker(
          label: _labelCtrl.text.trim(),
          mediaType: 'video',
          imagePath: thumbPath,
          videoPath: finalVideoPath,
          trimStartMs: startMs,
          trimEndMs: endMs,
          audioDurationSec: ((endMs - startMs) / 1000).round(),
          favorite: _addToFavorites,
        );
      }
      if (mounted) Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _fmtSec(double s) {
    final mins = s ~/ 60;
    final rem = s - (mins * 60);
    return '$mins:${rem.toStringAsFixed(1).padLeft(4, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final canSave =
        (_typeIdx == 0 && _photoFile != null) || (_typeIdx == 1 && _videoFile != null);

    return Material(
      color: palette.primarySurface,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            18,
            10,
            18,
            18 + MediaQuery.of(context).viewInsets.bottom,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: palette.border,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Text(
                      'Sticker Studio',
                      style: TextStyle(
                        color: palette.primaryText,
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: Icon(CupertinoIcons.xmark_circle_fill,
                          color: palette.mutedText),
                    ),
                  ],
                ),
                const SizedBox(height: 8),

                // Type Selector: Photo Sticker | Video Sticker (Sound)
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: palette.secondarySurface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: palette.border),
                  ),
                  child: Row(
                    children: [
                      _studioTypeTab('Photo Sticker', CupertinoIcons.photo, 0, palette),
                      _studioTypeTab(
                          'Video + Sound', CupertinoIcons.videocam_fill, 1, palette),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Live Sticker Preview Canvas
                Center(
                  child: GestureDetector(
                    onTap: _typeIdx == 0 ? _pickPhoto : _pickVideo,
                    child: Container(
                      width: 196,
                      height: 196,
                      decoration: BoxDecoration(
                        color: palette.secondarySurface,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: palette.border, width: 1.4),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: _typeIdx == 0
                          ? (_photoFile != null
                              ? Image.file(_photoFile!, fit: BoxFit.cover)
                              : _emptyCanvas(
                                  palette,
                                  CupertinoIcons.photo_on_rectangle,
                                  'Tap to pick Photo',
                                ))
                          : (_videoCtrl != null && _videoCtrl!.value.isInitialized
                              ? Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    FittedBox(
                                      fit: BoxFit.cover,
                                      child: SizedBox(
                                        width: _videoCtrl!.value.size.width,
                                        height: _videoCtrl!.value.size.height,
                                        child: VideoPlayer(_videoCtrl!),
                                      ),
                                    ),
                                    Positioned(
                                      right: 8,
                                      top: 8,
                                      child: GestureDetector(
                                        onTap: () {
                                          setState(() => _videoMuted = !_videoMuted);
                                          _videoCtrl?.setVolume(_videoMuted ? 0.0 : 1.0);
                                        },
                                        child: Container(
                                          padding: const EdgeInsets.all(6),
                                          decoration: BoxDecoration(
                                            color: Colors.black.withValues(alpha: 0.65),
                                            shape: BoxShape.circle,
                                          ),
                                          child: Icon(
                                            _videoMuted
                                                ? CupertinoIcons.speaker_slash_fill
                                                : CupertinoIcons.speaker_2_fill,
                                            size: 14,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                )
                              : _emptyCanvas(
                                  palette,
                                  CupertinoIcons.videocam_fill,
                                  'Tap to pick Video',
                                )),
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                // Video Trimmer Controls
                if (_typeIdx == 1 && _videoFile != null && _videoDurationSec > 0.5) ...[
                  Row(
                    children: [
                      Text(
                        'Trim Clip',
                        style: TextStyle(
                          color: palette.primaryText,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '${_fmtSec(_trimRange.start)} – ${_fmtSec(_trimRange.end)} (${(_trimRange.end - _trimRange.start).toStringAsFixed(1)}s)',
                        style: TextStyle(
                          color: palette.primaryAccent,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  RangeSlider(
                    values: _trimRange,
                    min: 0,
                    max: _videoDurationSec,
                    activeColor: palette.primaryAccent,
                    onChanged: (next) {
                      final start = next.start;
                      var end = next.end;
                      if (end - start < 0.5) {
                        end = (start + 0.5).clamp(0.5, _videoDurationSec);
                      }
                      setState(() => _trimRange = RangeValues(start, end));
                      _videoCtrl?.seekTo(
                          Duration(milliseconds: (start * 1000).round()));
                    },
                  ),
                  const SizedBox(height: 6),
                ],

                // Optional Audio Attachment for Photo Stickers
                if (_typeIdx == 0) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: palette.secondarySurface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: palette.border),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          CupertinoIcons.speaker_2_fill,
                          size: 18,
                          color: _audioFile != null
                              ? palette.primaryAccent
                              : palette.mutedText,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _audioFile == null
                                    ? 'Optional Audio'
                                    : _audioFile!.uri.pathSegments.last,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: palette.primaryText,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                _audioFile == null
                                    ? 'Plays sound when tapped in chat'
                                    : 'Attached audio ready',
                                style: TextStyle(
                                  color: palette.mutedText,
                                  fontSize: 11.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (_audioFile != null) ...[
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: _toggleAudioPreview,
                            icon: Icon(
                              _audioPlaying
                                  ? CupertinoIcons.stop_fill
                                  : CupertinoIcons.play_fill,
                              size: 16,
                              color: palette.primaryAccent,
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () async {
                              await _audioPreview.stop();
                              setState(() {
                                _audioFile = null;
                                _audioPlaying = false;
                              });
                            },
                            icon: Icon(CupertinoIcons.xmark,
                                size: 15, color: palette.mutedText),
                          ),
                        ] else
                          CupertinoButton(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 6),
                            minimumSize: Size.zero,
                            color: palette.primaryAccent.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(99),
                            onPressed: _pickAudio,
                            child: Text(
                              'Add Audio',
                              style: TextStyle(
                                color: palette.primaryAccent,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],

                // Optional short label + Favorite toggle
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _labelCtrl,
                        style: TextStyle(color: palette.primaryText, fontSize: 13.5),
                        decoration: InputDecoration(
                          hintText: 'Sticker name (optional)',
                          hintStyle: TextStyle(color: palette.mutedText),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: palette.border),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: () =>
                          setState(() => _addToFavorites = !_addToFavorites),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: _addToFavorites
                              ? const Color(0xFFFACC15).withValues(alpha: 0.18)
                              : palette.secondarySurface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: _addToFavorites
                                ? const Color(0xFFFACC15)
                                : palette.border,
                          ),
                        ),
                        child: Icon(
                          _addToFavorites
                              ? CupertinoIcons.star_fill
                              : CupertinoIcons.star,
                          size: 18,
                          color: _addToFavorites
                              ? const Color(0xFFFACC15)
                              : palette.mutedText,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                SizedBox(
                  width: double.infinity,
                  child: CupertinoButton(
                    color: canSave ? palette.primaryAccent : palette.border,
                    borderRadius: BorderRadius.circular(14),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    onPressed: canSave && !_saving ? _saveSticker : null,
                    child: _saving
                        ? const CupertinoActivityIndicator(color: Colors.white)
                        : Text(
                            _typeIdx == 1
                                ? 'Cut & Save Video Sticker'
                                : (_audioFile != null
                                    ? 'Save Audio Photo Sticker'
                                    : 'Save Photo Sticker'),
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: 14.5,
                            ),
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

  Widget _studioTypeTab(
      String label, IconData icon, int index, AppPalette palette) {
    final active = _typeIdx == index;
    return Expanded(
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() => _typeIdx = index);
        },
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            color: active ? palette.primaryAccent : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon,
                  size: 14, color: active ? Colors.white : palette.mutedText),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: active ? Colors.white : palette.primaryText,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _emptyCanvas(AppPalette palette, IconData icon, String label) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, size: 36, color: palette.primaryAccent),
        const SizedBox(height: 8),
        Text(
          label,
          style: TextStyle(
            color: palette.primaryText,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          'From device gallery',
          style: TextStyle(color: palette.mutedText, fontSize: 11),
        ),
      ],
    );
  }
}
