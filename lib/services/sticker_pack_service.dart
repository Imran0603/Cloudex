import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Represents a user-created custom media sticker:
/// - Photo Sticker (`mediaType == 'image'`): image + optional attached audio clip
/// - Video Sticker (`mediaType == 'video'`): trimmed video clip with original sound preserved
class CloudeXSticker {
  final String id;
  final String label;
  final String emoji; // Legacy fallback only; custom stickers always use image/video media
  final String mediaType; // 'image' | 'video'
  final String? imagePath; // Image file path (or video thumbnail path)
  final String? videoPath; // Trimmed MP4 path for video stickers (with audio)
  final String? mediaUrl; // Optional uploaded remote URL for cross-device display
  final String? audioPath; // Optional attached audio for image stickers
  final String? audioUrl; // Optional uploaded audio URL
  final int audioDurationSec;
  final int trimStartMs;
  final int trimEndMs;
  final bool isFavorite;
  final int lastUsedAtMs;
  final int accentColorValue;
  final bool isBuiltIn;

  const CloudeXSticker({
    required this.id,
    required this.label,
    this.emoji = '',
    this.mediaType = 'image',
    this.imagePath,
    this.videoPath,
    this.mediaUrl,
    this.audioPath,
    this.audioUrl,
    this.audioDurationSec = 0,
    this.trimStartMs = 0,
    this.trimEndMs = 0,
    this.isFavorite = false,
    this.lastUsedAtMs = 0,
    this.accentColorValue = 0xFF1C1E26,
    this.isBuiltIn = false,
  });

  bool get isVideo => mediaType == 'video' && (videoPath?.isNotEmpty == true || mediaUrl?.isNotEmpty == true);
  bool get hasAudio =>
      (audioPath != null && audioPath!.trim().isNotEmpty) ||
      (audioUrl != null && audioUrl!.trim().isNotEmpty);
  bool get hasSound => isVideo || hasAudio;

  CloudeXSticker copyWith({
    String? label,
    String? mediaType,
    String? imagePath,
    String? videoPath,
    String? mediaUrl,
    String? audioPath,
    String? audioUrl,
    int? audioDurationSec,
    int? trimStartMs,
    int? trimEndMs,
    bool? isFavorite,
    int? lastUsedAtMs,
  }) {
    return CloudeXSticker(
      id: id,
      label: label ?? this.label,
      emoji: emoji,
      mediaType: mediaType ?? this.mediaType,
      imagePath: imagePath ?? this.imagePath,
      videoPath: videoPath ?? this.videoPath,
      mediaUrl: mediaUrl ?? this.mediaUrl,
      audioPath: audioPath ?? this.audioPath,
      audioUrl: audioUrl ?? this.audioUrl,
      audioDurationSec: audioDurationSec ?? this.audioDurationSec,
      trimStartMs: trimStartMs ?? this.trimStartMs,
      trimEndMs: trimEndMs ?? this.trimEndMs,
      isFavorite: isFavorite ?? this.isFavorite,
      lastUsedAtMs: lastUsedAtMs ?? this.lastUsedAtMs,
      accentColorValue: accentColorValue,
      isBuiltIn: isBuiltIn,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        if (emoji.isNotEmpty) 'emoji': emoji,
        'mediaType': mediaType,
        if (imagePath != null && imagePath!.isNotEmpty) 'imagePath': imagePath,
        if (videoPath != null && videoPath!.isNotEmpty) 'videoPath': videoPath,
        if (mediaUrl != null && mediaUrl!.isNotEmpty) 'mediaUrl': mediaUrl,
        if (audioPath != null && audioPath!.isNotEmpty) 'audioPath': audioPath,
        if (audioUrl != null && audioUrl!.isNotEmpty) 'audioUrl': audioUrl,
        'audioDurationSec': audioDurationSec,
        if (trimStartMs > 0) 'trimStartMs': trimStartMs,
        if (trimEndMs > 0) 'trimEndMs': trimEndMs,
        'isFavorite': isFavorite,
        'lastUsedAtMs': lastUsedAtMs,
        'accentColorValue': accentColorValue,
        'isBuiltIn': isBuiltIn,
      };

  factory CloudeXSticker.fromJson(Map<String, dynamic> json) {
    final vPath = json['videoPath']?.toString();
    final inferredType = (vPath != null && vPath.isNotEmpty) ? 'video' : 'image';
    return CloudeXSticker(
      id: json['id']?.toString() ?? '',
      label: json['label']?.toString() ?? 'Sticker',
      emoji: json['emoji']?.toString() ?? '',
      mediaType: json['mediaType']?.toString() ?? inferredType,
      imagePath: json['imagePath']?.toString(),
      videoPath: vPath,
      mediaUrl: json['mediaUrl']?.toString(),
      audioPath: json['audioPath']?.toString(),
      audioUrl: json['audioUrl']?.toString(),
      audioDurationSec: (json['audioDurationSec'] as num?)?.toInt() ?? 0,
      trimStartMs: (json['trimStartMs'] as num?)?.toInt() ?? 0,
      trimEndMs: (json['trimEndMs'] as num?)?.toInt() ?? 0,
      isFavorite: json['isFavorite'] == true,
      lastUsedAtMs: (json['lastUsedAtMs'] as num?)?.toInt() ?? 0,
      accentColorValue:
          (json['accentColorValue'] as num?)?.toInt() ?? 0xFF1C1E26,
      isBuiltIn: json['isBuiltIn'] == true,
    );
  }

  /// Encodes a sticker into a structured chat message payload.
  String encodeMessagePayload() => '[CDX_STICKER]${jsonEncode(toJson())}';

  static CloudeXSticker? tryDecodePayload(String body) {
    const prefix = '[CDX_STICKER]';
    if (!body.startsWith(prefix)) return null;
    try {
      final raw = body.substring(prefix.length).trim();
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return CloudeXSticker.fromJson(decoded);
      }
    } catch (_) {}
    return null;
  }
}

/// Manages user-created custom Photo & Video (with sound) stickers,
/// Favorites, Recently used stickers, and Recently used emojis.
class StickerPackService extends ChangeNotifier {
  static final StickerPackService instance = StickerPackService._internal();
  StickerPackService._internal();

  static const String _customStickersKey = 'cloudex_custom_stickers_v2';
  static const String _legacyStickersKey = 'cloudex_custom_stickers_v1';
  static const String _recentEmojisKey = 'cloudex_recent_emojis_v1';

  final List<CloudeXSticker> _customStickers = [];
  final List<String> _recentEmojis = [
    '😂', '❤️', '🔥', '👍', '😭', '😍', '🙏', '😎', '🎉', '✨', '🤝', '💯',
  ];
  bool _loaded = false;

  /// Only real custom media stickers (images & videos — never generic emoji cards).
  List<CloudeXSticker> get allStickers => List.unmodifiable(_customStickers);
  List<CloudeXSticker> get customStickers => List.unmodifiable(_customStickers);

  List<CloudeXSticker> get favoriteStickers =>
      _customStickers.where((s) => s.isFavorite).toList(growable: false);

  List<CloudeXSticker> get recentStickers {
    final used = _customStickers.where((s) => s.lastUsedAtMs > 0).toList();
    used.sort((a, b) => b.lastUsedAtMs.compareTo(a.lastUsedAtMs));
    return used.take(24).toList(growable: false);
  }

  List<String> get recentEmojis => List.unmodifiable(_recentEmojis);

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_customStickersKey) ??
          prefs.getString(_legacyStickersKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          _customStickers
            ..clear()
            ..addAll(decoded
                .whereType<Map<String, dynamic>>()
                .map(CloudeXSticker.fromJson)
                .where((s) =>
                    (s.imagePath != null && s.imagePath!.isNotEmpty) ||
                    (s.videoPath != null && s.videoPath!.isNotEmpty)));
        }
      }
      final recents = prefs.getStringList(_recentEmojisKey);
      if (recents != null && recents.isNotEmpty) {
        _recentEmojis
          ..clear()
          ..addAll(recents);
      }
      notifyListeners();
    } catch (_) {}
  }

  Future<void> recordRecentEmoji(String emoji) async {
    _recentEmojis.remove(emoji);
    _recentEmojis.insert(0, emoji);
    if (_recentEmojis.length > 24) {
      _recentEmojis.removeRange(24, _recentEmojis.length);
    }
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_recentEmojisKey, _recentEmojis);
    } catch (_) {}
  }

  Future<String?> _copyToPermanentStickerDir(String? srcPath, String prefix) async {
    if (srcPath == null || srcPath.isEmpty || kIsWeb) return srcPath;
    try {
      final src = File(srcPath);
      if (!await src.exists()) return srcPath;
      final appDir = await getApplicationDocumentsDirectory();
      final stkDir = Directory('${appDir.path}/custom_stickers');
      if (!await stkDir.exists()) await stkDir.create(recursive: true);
      if (src.path.startsWith(stkDir.path)) return src.path;
      final ext = src.path.contains('.') ? src.path.split('.').last : 'bin';
      final dst = File('${stkDir.path}/${prefix}_${DateTime.now().millisecondsSinceEpoch}.$ext');
      await src.copy(dst.path);
      return dst.path;
    } catch (_) {
      return srcPath;
    }
  }

  Future<CloudeXSticker> addCustomSticker({
    String label = '',
    String emoji = '',
    String mediaType = 'image',
    String? imagePath,
    String? videoPath,
    String? audioPath,
    int audioDurationSec = 0,
    int trimStartMs = 0,
    int trimEndMs = 0,
    bool favorite = false,
  }) async {
    await ensureLoaded();
    final savedImg = await _copyToPermanentStickerDir(imagePath, 'stk_img');
    final savedVid = await _copyToPermanentStickerDir(videoPath, 'stk_vid');
    final savedAud = await _copyToPermanentStickerDir(audioPath, 'stk_aud');

    final sticker = CloudeXSticker(
      id: 'cst_${DateTime.now().millisecondsSinceEpoch}',
      label: label.trim(),
      emoji: emoji.trim(),
      mediaType: (savedVid != null && savedVid.isNotEmpty) ? 'video' : mediaType,
      imagePath: savedImg,
      videoPath: savedVid,
      audioPath: savedAud,
      audioDurationSec: audioDurationSec,
      trimStartMs: trimStartMs,
      trimEndMs: trimEndMs,
      isFavorite: favorite,
      lastUsedAtMs: DateTime.now().millisecondsSinceEpoch,
      isBuiltIn: false,
    );
    _customStickers.insert(0, sticker);
    await _persistCustomStickers();
    notifyListeners();
    return sticker;
  }

  Future<void> toggleFavorite(String id) async {
    final idx = _customStickers.indexWhere((s) => s.id == id);
    if (idx < 0) return;
    _customStickers[idx] = _customStickers[idx].copyWith(
      isFavorite: !_customStickers[idx].isFavorite,
    );
    await _persistCustomStickers();
    notifyListeners();
  }

  Future<void> recordStickerUsed(String id) async {
    final idx = _customStickers.indexWhere((s) => s.id == id);
    if (idx < 0) return;
    _customStickers[idx] = _customStickers[idx].copyWith(
      lastUsedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    await _persistCustomStickers();
    notifyListeners();
  }

  Future<void> deleteCustomSticker(String id) async {
    _customStickers.removeWhere((s) => s.id == id);
    await _persistCustomStickers();
    notifyListeners();
  }

  Future<void> _persistCustomStickers() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _customStickersKey,
        jsonEncode(_customStickers.map((s) => s.toJson()).toList()),
      );
    } catch (_) {}
  }
}
