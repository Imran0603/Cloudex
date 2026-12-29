import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/lyric_model.dart';
import '../models/cloud_file.dart';

/// Centralized Lyrics Service for Bytex Music Studio
/// Follows LRC-First architecture: Standard LRC is the authoritative primary source,
/// and Enhanced LRC is an optional word-level animation layer.
class LyricsService extends ChangeNotifier {
  static final LyricsService _instance = LyricsService._internal();
  factory LyricsService() => _instance;
  LyricsService._internal();

  final Map<String, SongLyrics> _memoryCache = {};

  String _storageKey(String fileId) => 'bytex_lyrics_$fileId';
  String _pathStorageKey(String path) => 'bytex_lyrics_path_${path.hashCode}';

  /// Get lyrics for an audio file, checking memory cache then persistent storage
  Future<SongLyrics?> getLyrics(CloudFile file) async {
    final fileId = file.id;
    if (_memoryCache.containsKey(fileId)) {
      return _memoryCache[fileId];
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      String? jsonStr = prefs.getString(_storageKey(fileId));
      jsonStr ??= prefs.getString(_pathStorageKey(file.path));

      if (jsonStr != null) {
        final decoded = jsonDecode(jsonStr) as Map<String, dynamic>;
        var lyrics = SongLyrics.fromJson(decoded);
        // Auto-heal legacy cached lyrics that had [ti:]/[ar:] metadata lines or unsorted timestamps
        if (lyrics.isSynced && lyrics.lines.isNotEmpty) {
          final hasJunk = lyrics.lines
              .any((l) => SongLyrics.isMetadataOrPlaceholderLine(l.text));
          bool isUnsorted = false;
          for (int i = 1; i < lyrics.lines.length; i++) {
            if (lyrics.lines[i].timestamp < lyrics.lines[i - 1].timestamp) {
              isUnsorted = true;
              break;
            }
          }
          if (hasJunk || isUnsorted) {
            final cleaned = lyrics.lines
                .where((l) => !SongLyrics.isMetadataOrPlaceholderLine(l.text))
                .toList()
              ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
            lyrics = lyrics.copyWith(
              lines: cleaned,
              standardLrc: SongLyrics.serializeLinesToStandardLrc(cleaned),
            );
            await prefs.setString(_storageKey(fileId), jsonEncode(lyrics.toJson()));
          }
        }
        _memoryCache[fileId] = lyrics;
        return lyrics;
      }
    } catch (e) {
      debugPrint('Error loading lyrics for ${file.filename}: $e');
    }
    return null;
  }

  /// Save lyrics for an audio file, persisting both Standard LRC and optional Enhanced LRC
  Future<void> saveLyrics(CloudFile file, SongLyrics lyrics) async {
    final fileId = file.id;
    _memoryCache[fileId] = lyrics;
    notifyListeners();

    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonStr = jsonEncode(lyrics.toJson());
      await prefs.setString(_storageKey(fileId), jsonStr);
      await prefs.setString(_pathStorageKey(file.path), jsonStr);
    } catch (e) {
      debugPrint('Error saving lyrics for ${file.filename}: $e');
    }
  }

  /// Import lyrics synced from HF Cloud catalog
  Future<void> importLyrics(Map<String, dynamic> data) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final entry in data.entries) {
        try {
          final lyrics =
              SongLyrics.fromJson(entry.value as Map<String, dynamic>);
          _memoryCache[entry.key] = lyrics;
          await prefs.setString(
              _storageKey(entry.key), jsonEncode(lyrics.toJson()));
        } catch (_) {}
      }
      notifyListeners();
    } catch (e) {
      debugPrint('LyricsService importLyrics error: $e');
    }
  }

  /// Export all saved lyrics (both memory cache and SharedPreferences) so cloud sync never loses old tracks.
  Future<Map<String, dynamic>> exportAllLyricsAsync() async {
    final map = <String, dynamic>{};
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final key in prefs.getKeys()) {
        if (!key.startsWith('bytex_lyrics_') ||
            key.startsWith('bytex_lyrics_path_')) {
          continue;
        }
        final raw = prefs.getString(key);
        if (raw == null) continue;
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        final fileId = key.substring('bytex_lyrics_'.length);
        map[fileId] = decoded;
      }
    } catch (_) {}
    for (final entry in _memoryCache.entries) {
      map[entry.key] = entry.value.toJson();
    }
    return map;
  }

  /// Export all cached lyrics to Map
  Map<String, dynamic> exportAllLyrics() {
    final map = <String, dynamic>{};
    for (final entry in _memoryCache.entries) {
      map[entry.key] = entry.value.toJson();
    }
    return map;
  }

  /// Save Standard LRC as the primary authoritative source.
  /// If existing Enhanced LRC timing metadata exists, re-maps it onto the new Standard LRC lines.
  Future<SongLyrics> saveStandardLrc({
    required CloudFile file,
    required String standardLrcText,
  }) async {
    final existing = await getLyrics(file);
    final enhancedContent = existing?.enhancedLrc;
    final parsed = SongLyrics.parse(
      standardLrcText,
      fileId: file.id,
      enhancedContent: enhancedContent,
    );
    await saveLyrics(file, parsed);
    return parsed;
  }

  /// Save or attach Enhanced LRC as an optional word-timing layer onto existing Standard LRC.
  /// Standard LRC text, line timestamps, and visible format remain 100% authoritative!
  Future<SongLyrics> saveEnhancedLrc({
    required CloudFile file,
    required String enhancedLrcContent,
  }) async {
    final existing = await getLyrics(file);
    final standardBase = (existing != null && existing.isSynced)
        ? existing.standardLrc
        : enhancedLrcContent;

    final updated = SongLyrics.parse(
      standardBase,
      fileId: file.id,
      enhancedContent: enhancedLrcContent,
    );
    await saveLyrics(file, updated);
    return updated;
  }

  /// Remove lyrics for an audio file
  Future<void> removeLyrics(CloudFile file) async {
    final fileId = file.id;
    _memoryCache.remove(fileId);
    notifyListeners();

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_storageKey(fileId));
      await prefs.remove(_pathStorageKey(file.path));
    } catch (e) {
      debugPrint('Error removing lyrics for ${file.filename}: $e');
    }
  }

  /// Smart auto-sync alignment for plain text lyrics:
  /// Produces authoritative line-level Standard LRC across song duration.
  Future<SongLyrics> autoAlignPlainLyrics({
    required CloudFile file,
    required String plainText,
    required Duration songDuration,
  }) async {
    final aligned = SongLyrics.autoAlignPlainLyrics(
      fileId: file.id,
      plainText: plainText,
      songDuration: songDuration,
    );

    await saveLyrics(file, aligned);
    return aligned;
  }
}
