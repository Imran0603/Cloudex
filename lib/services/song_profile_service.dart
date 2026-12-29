import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/cloud_file.dart';
import '../models/song_profile.dart';

/// Centralized service to manage Song Profiles (Cover art, Title, Artist, Album, Ambient Colors)
class SongProfileService extends ChangeNotifier {
  static final SongProfileService _instance = SongProfileService._internal();
  factory SongProfileService() => _instance;
  SongProfileService._internal();

  final Map<String, SongProfile> _cache = {};

  String _prefKey(String fileId) => 'bytex_song_profile_$fileId';

  /// Retrieve profile for a track. If none exists, creates a clean default.
  Future<SongProfile> getProfile(String fileId,
      {CloudFile? fallbackFile}) async {
    if (_cache.containsKey(fileId)) {
      return _cache[fileId]!;
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefKey(fileId));
      if (raw != null) {
        final profile = SongProfile.deserialize(raw);
        if (profile != null) {
          final cleaned = (profile.artist == 'Bytex Music Studio' ||
                  profile.album == 'Bytex Cloud Lossless')
              ? profile.copyWith(
                  artist: profile.artist == 'Bytex Music Studio'
                      ? 'Unknown Artist'
                      : profile.artist,
                  album: profile.album == 'Bytex Cloud Lossless'
                      ? 'Unknown Album'
                      : profile.album,
                )
              : profile;
          _cache[fileId] = cleaned;
          if (!identical(cleaned, profile)) {
            await prefs.setString(_prefKey(fileId), cleaned.serialize());
          }
          return cleaned;
        }
      }
    } catch (e) {
      debugPrint('SongProfileService error loading $fileId: $e');
    }

    // Default profile from filename
    final defaultTitle = fallbackFile != null
        ? _cleanTitleFromFilename(fallbackFile.filename)
        : 'Untitled track';

    final defaultProfile = SongProfile(
      fileId: fileId,
      title: defaultTitle,
      artist: 'Unknown Artist',
      album: 'Unknown Album',
      coverPath: null,
      coverUrl: fallbackFile?.thumbnailUrl,
      primaryColor: const Color(0xFFA855F7),
      secondaryColor: const Color(0xFF3B82F6),
      updatedAt: DateTime.now(),
    );

    _cache[fileId] = defaultProfile;
    return defaultProfile;
  }

  /// Synchronous cached getter (returns null if not yet loaded)
  SongProfile? getCached(String fileId) => _cache[fileId];

  /// Save or update a song profile
  Future<void> saveProfile(SongProfile profile) async {
    _cache[profile.fileId] = profile;
    notifyListeners();

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefKey(profile.fileId), profile.serialize());
    } catch (e) {
      debugPrint('SongProfileService save error: $e');
    }
  }

  /// Import profiles synced from HF Cloud catalog
  Future<void> importProfiles(Map<String, dynamic> data) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final entry in data.entries) {
        try {
          final profile =
              SongProfile.fromJson(entry.value as Map<String, dynamic>);
          _cache[entry.key] = profile;
          await prefs.setString(_prefKey(entry.key), profile.serialize());
        } catch (_) {}
      }
      notifyListeners();
    } catch (e) {
      debugPrint('SongProfileService importProfiles error: $e');
    }
  }

  /// Export all profiles (both memory cache and SharedPreferences) so cloud sync never loses old tracks.
  Future<Map<String, dynamic>> exportAllProfilesAsync() async {
    final map = <String, dynamic>{};
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final key in prefs.getKeys()) {
        if (!key.startsWith('bytex_song_profile_')) continue;
        final raw = prefs.getString(key);
        if (raw == null) continue;
        final prof = SongProfile.deserialize(raw);
        if (prof != null) {
          final fileId = key.substring('bytex_song_profile_'.length);
          map[fileId] = prof.toJson();
        }
      }
    } catch (_) {}
    for (final entry in _cache.entries) {
      map[entry.key] = entry.value.toJson();
    }
    return map;
  }

  /// Export all cached profiles to Map
  Map<String, dynamic> exportAllProfiles() {
    final map = <String, dynamic>{};
    for (final entry in _cache.entries) {
      map[entry.key] = entry.value.toJson();
    }
    return map;
  }

  /// Save a selected cover image to persistent app storage
  Future<String> saveCoverImage(String fileId, File sourceImage) async {
    try {
      final appDir = await getApplicationDocumentsDirectory();
      final coversDir = Directory('${appDir.path}/song_covers');
      if (!await coversDir.exists()) {
        await coversDir.create(recursive: true);
      }

      final ext = sourceImage.path.split('.').last.toLowerCase();
      final validExt =
          ['png', 'jpg', 'jpeg', 'webp'].contains(ext) ? ext : 'jpg';
      final targetPath =
          '${coversDir.path}/${fileId}_${DateTime.now().millisecondsSinceEpoch}.$validExt';
      final targetFile = await sourceImage.copy(targetPath);
      return targetFile.path;
    } catch (e) {
      debugPrint('Error saving cover image: $e');
      return sourceImage.path;
    }
  }

  /// Extracts dominant and accent colors from an image file
  Future<Map<String, Color>> extractColorsFromImage(File imageFile) async {
    try {
      final bytes = await imageFile.readAsBytes();
      final codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: 32,
        targetHeight: 32,
      );
      final frame = await codec.getNextFrame();
      final image = frame.image;

      final byteData =
          await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (byteData == null) return _defaultPalette;

      int rTotal = 0, gTotal = 0, bTotal = 0;
      int pixelCount = 0;

      // Collect vibrant pixels (ignore pure black and pure white)
      final List<Color> sampledColors = [];
      for (int i = 0; i < byteData.lengthInBytes; i += 4) {
        final r = byteData.getUint8(i);
        final g = byteData.getUint8(i + 1);
        final b = byteData.getUint8(i + 2);
        final a = byteData.getUint8(i + 3);

        if (a < 128) continue; // Skip transparent

        // Skip nearly black or nearly white pixels to get rich saturation
        final brightness = (r * 299 + g * 587 + b * 114) / 1000;
        if (brightness > 25 && brightness < 235) {
          rTotal += r;
          gTotal += g;
          bTotal += b;
          pixelCount++;
          sampledColors.add(Color.fromARGB(255, r, g, b));
        }
      }

      if (pixelCount == 0 || sampledColors.isEmpty) {
        return _defaultPalette;
      }

      final avgR = (rTotal / pixelCount).round().clamp(0, 255);
      final avgG = (gTotal / pixelCount).round().clamp(0, 255);
      final avgB = (bTotal / pixelCount).round().clamp(0, 255);
      final primary = Color.fromARGB(255, avgR, avgG, avgB);

      // Pick a secondary color that differs from primary
      Color secondary = primary;
      double maxDist = 0;
      for (final c in sampledColors) {
        final dist = ((c.r - primary.r).abs() +
                (c.g - primary.g).abs() +
                (c.b - primary.b).abs()) *
            255.0;
        if (dist > maxDist) {
          maxDist = dist;
          secondary = c;
        }
      }

      // If secondary is too close, create a complementary hue
      if (maxDist < 60) {
        final hsl = HSLColor.fromColor(primary);
        secondary = hsl
            .withHue((hsl.hue + 140) % 360)
            .withSaturation(0.7)
            .withLightness(0.5)
            .toColor();
      }

      return {
        'primary': primary,
        'secondary': secondary,
      };
    } catch (e) {
      debugPrint('Color extraction fallback: $e');
      return _defaultPalette;
    }
  }

  static const Map<String, Color> _defaultPalette = {
    'primary': Color(0xFFA855F7),
    'secondary': Color(0xFF3B82F6),
  };

  static String _cleanTitleFromFilename(String filename) {
    var title = filename;
    final dotIndex = title.lastIndexOf('.');
    if (dotIndex > 0) {
      title = title.substring(0, dotIndex);
    }
    // Remove common prefixes like numbers or underscores
    title = title.replaceAll(RegExp(r'^[\d\s_\.\-]+'), '');
    return title.trim().isEmpty ? filename : title.trim();
  }
}
