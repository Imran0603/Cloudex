import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/lyric_fx_model.dart';
import '../models/cloud_file.dart';
import '../models/lyric_model.dart';
import 'lyrics_service.dart';
import 'song_profile_service.dart';

/// Centralized Service to manage Song Lyric FX Keyframes and YAML Documents
class LyricFxService extends ChangeNotifier {
  static final LyricFxService _instance = LyricFxService._internal();
  factory LyricFxService() => _instance;
  LyricFxService._internal();

  final Map<String, LyricFxDocument> _memoryCache = {};

  String _storageKey(String songId) => 'bytex_lyric_fx_$songId';

  /// Get or create the unified LyricFxDocument for a song
  Future<LyricFxDocument> getDocument(CloudFile file) async {
    final songId = file.id;
    if (_memoryCache.containsKey(songId)) {
      return _memoryCache[songId]!;
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonStr = prefs.getString(_storageKey(songId));
      if (jsonStr != null) {
        final decoded = jsonDecode(jsonStr) as Map<String, dynamic>;
        final doc = LyricFxDocument.fromJson(decoded);
        _memoryCache[songId] = doc;
        return doc;
      }
    } catch (e) {
      debugPrint('LyricFxService load error: $e');
    }

    // Initialize from existing lyrics and profile
    final lyrics = await LyricsService().getLyrics(file);
    final profile =
        await SongProfileService().getProfile(file.id, fallbackFile: file);

    final newDoc = LyricFxDocument(
      songId: songId,
      title: profile.title,
      artist: profile.artist,
      standardLrc: lyrics?.standardLrc ?? lyrics?.rawContent ?? '',
      enhancedLrc: lyrics?.enhancedLrc,
      keyframes: const [],
    );

    _memoryCache[songId] = newDoc;
    return newDoc;
  }

  /// Save the document to persistent storage and notify listeners
  Future<void> saveDocument(LyricFxDocument doc) async {
    _memoryCache[doc.songId] = doc;
    notifyListeners();

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_storageKey(doc.songId), jsonEncode(doc.toJson()));
    } catch (e) {
      debugPrint('LyricFxService save error: $e');
    }
  }

  /// Add or update a keyframe in the document
  Future<void> saveKeyframe(CloudFile file, LyricFxKeyframe keyframe) async {
    final doc = await getDocument(file);
    final list = List<LyricFxKeyframe>.from(doc.keyframes);

    // Replace if exact same time and line, otherwise append and sort
    final existingIdx = list.indexWhere(
      (k) =>
          k.lineIndex == keyframe.lineIndex &&
          (k.time - keyframe.time).inMilliseconds.abs() < 200,
    );

    if (existingIdx != -1) {
      list[existingIdx] = keyframe;
    } else {
      list.add(keyframe);
    }

    list.sort((a, b) => a.time.compareTo(b.time));
    final updated = doc.copyWith(keyframes: list);
    await saveDocument(updated);
  }

  /// Delete a keyframe
  Future<void> deleteKeyframe(CloudFile file, int keyframeIndex) async {
    final doc = await getDocument(file);
    final list = List<LyricFxKeyframe>.from(doc.keyframes);
    if (keyframeIndex >= 0 && keyframeIndex < list.length) {
      list.removeAt(keyframeIndex);
      final updated = doc.copyWith(keyframes: list);
      await saveDocument(updated);
    }
  }

  /// Import complete YAML content into a song
  Future<LyricFxDocument> importFromYaml(
      CloudFile file, String yamlContent) async {
    final parsed =
        LyricFxDocument.fromYaml(yamlContent, fallbackSongId: file.id);

    // Also update LyricsService if the YAML contains standard or enhanced LRC
    if (parsed.standardLrc.isNotEmpty) {
      await LyricsService().saveLyrics(
        file,
        SongLyrics.parse(
          parsed.standardLrc,
          fileId: file.id,
          enhancedContent: parsed.enhancedLrc,
        ),
      );
    }

    await saveDocument(parsed);
    return parsed;
  }
}
