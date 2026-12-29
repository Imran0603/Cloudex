import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/cloud_file.dart';
import '../models/lyric_model.dart';
import '../models/song_profile.dart';
import 'cloud_state.dart';
import 'hf_service.dart';
import 'media_cache_service.dart';
import 'song_profile_service.dart';
import 'lyrics_service.dart';

/// Centralized Cloud Sync Service for Music Studio Metadata & Profiles
/// Ensures all song profiles, album art, lyrics, and video canvas are permanently
/// stored on the Hugging Face Cloud Dataset (`music/.bytex_catalog.json`)
/// so that ANY phone logging into the account has 100% of the music data preserved.
class MusicCatalogSyncService {
  static final MusicCatalogSyncService _instance =
      MusicCatalogSyncService._internal();
  factory MusicCatalogSyncService() => _instance;
  MusicCatalogSyncService._internal();

  static const String catalogPath = 'music/.bytex_catalog.json';
  static const String studioStatePath = 'music/.music_studio_state.json';

  bool _isSyncing = false;
  bool get isSyncing => _isSyncing;
  Timer? _studioSyncTimer;
  bool _isSyncingStudioState = false;

  /// Downloads Music Studio favorites, playlists, saved tracks, recents, and
  /// taste profile from the user's own Hugging Face dataset (`music/.music_studio_state.json`)
  /// and merges them with local SharedPreferences so nothing is lost on reinstall.
  Future<bool> syncStudioStateDown({
    required String repoId,
    required String token,
  }) async {
    if (repoId.isEmpty || token.isEmpty) return false;
    try {
      final raw = await HfService.readTextFile(
        repoId: repoId,
        token: token,
        path: studioStatePath,
      );
      if (raw == null || raw.isEmpty) return false;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return false;
      final prefs = await SharedPreferences.getInstance();

      // 1. Merge Favorite IDs
      final remoteFavIds = (decoded['favoriteIds'] as List?)
              ?.map((e) => e.toString())
              .where((s) => s.isNotEmpty)
              .toSet() ??
          <String>{};
      final localFavIds =
          (prefs.getStringList('discover_favorite_tracks_v1') ?? const [])
              .toSet();
      final mergedFavIds = {...localFavIds, ...remoteFavIds};
      if (mergedFavIds.isNotEmpty) {
        await prefs.setStringList(
            'discover_favorite_tracks_v1', mergedFavIds.toList());
      }

      // 2. Merge Saved Favorite Tracks
      List<String> mergeTrackJsonLists(
          List<String> localRaw, List<dynamic>? remoteList) {
        final byId = <String, String>{};
        for (final item in localRaw) {
          try {
            final m = jsonDecode(item);
            if (m is Map && m['id'] != null) {
              byId[m['id'].toString()] = item;
            }
          } catch (_) {}
        }
        if (remoteList != null) {
          for (final item in remoteList) {
            if (item is Map && item['id'] != null) {
              byId.putIfAbsent(item['id'].toString(), () => jsonEncode(item));
            } else if (item is String) {
              try {
                final m = jsonDecode(item);
                if (m is Map && m['id'] != null) {
                  byId.putIfAbsent(m['id'].toString(), () => item);
                }
              } catch (_) {}
            }
          }
        }
        return byId.values.toList();
      }

      final mergedSaved = mergeTrackJsonLists(
        prefs.getStringList('discover_saved_tracks_v1') ?? const [],
        decoded['savedTracks'] as List?,
      );
      if (mergedSaved.isNotEmpty) {
        await prefs.setStringList('discover_saved_tracks_v1', mergedSaved);
      }

      // 3. Merge Recents (keep most recent 20)
      final mergedRecents = mergeTrackJsonLists(
        prefs.getStringList('discover_recent_tracks_v1') ?? const [],
        decoded['recentTracks'] as List?,
      ).take(20).toList();
      if (mergedRecents.isNotEmpty) {
        await prefs.setStringList('discover_recent_tracks_v1', mergedRecents);
      }

      // 4. Merge Playlists (union by playlist name and track ID)
      final localPlaylistsRaw = prefs.getString('discover_playlists_v1');
      final mergedPlaylists = <String, List<dynamic>>{};
      if (localPlaylistsRaw != null && localPlaylistsRaw.isNotEmpty) {
        try {
          final parsed = jsonDecode(localPlaylistsRaw);
          if (parsed is Map) {
            for (final entry in parsed.entries) {
              if (entry.value is List) {
                mergedPlaylists[entry.key.toString()] =
                    List<dynamic>.from(entry.value as List);
              }
            }
          }
        } catch (_) {}
      }
      final remotePlaylists = decoded['playlists'];
      if (remotePlaylists is Map) {
        for (final entry in remotePlaylists.entries) {
          final name = entry.key.toString();
          if (entry.value is! List) continue;
          final existing = mergedPlaylists.putIfAbsent(name, () => <dynamic>[]);
          final existingIds = existing
              .whereType<Map>()
              .map((m) => (m['id'] ?? '').toString())
              .toSet();
          for (final item in entry.value as List) {
            if (item is Map && item['id'] != null) {
              if (existingIds.add(item['id'].toString())) {
                existing.add(item);
              }
            }
          }
        }
      }
      if (mergedPlaylists.isNotEmpty) {
        await prefs.setString(
            'discover_playlists_v1', jsonEncode(mergedPlaylists));
      }

      // 5. Restore Taste Profile if local is empty
      final localTaste = prefs.getString('discover_taste_profile_v1');
      if ((localTaste == null || localTaste.isEmpty) &&
          decoded['tasteProfile'] is Map) {
        await prefs.setString(
            'discover_taste_profile_v1', jsonEncode(decoded['tasteProfile']));
      }

      debugPrint(
          'MusicCatalogSync: Restored Music Studio state (${mergedPlaylists.length} playlists, ${mergedSaved.length} favorites) from HF.');
      return true;
    } catch (e) {
      debugPrint('MusicCatalogSync syncStudioStateDown error: $e');
      return false;
    }
  }

  /// Debounced cloud backup of Music Studio favorites, playlists & recents to HF.
  void scheduleStudioStateSyncUp({
    required String repoId,
    required String token,
  }) {
    if (repoId.isEmpty || token.isEmpty) return;
    _studioSyncTimer?.cancel();
    _studioSyncTimer = Timer(const Duration(milliseconds: 1500), () {
      unawaited(syncStudioStateUp(repoId: repoId, token: token));
    });
  }

  /// Immediately uploads Music Studio favorites, playlists, saved tracks,
  /// recents, and taste profile to the user's HF dataset (`music/.music_studio_state.json`).
  Future<bool> syncStudioStateUp({
    required String repoId,
    required String token,
  }) async {
    if (repoId.isEmpty || token.isEmpty || _isSyncingStudioState) return false;
    _isSyncingStudioState = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final favIds =
          prefs.getStringList('discover_favorite_tracks_v1') ?? const [];
      final savedRaw =
          prefs.getStringList('discover_saved_tracks_v1') ?? const [];
      final recentRaw =
          prefs.getStringList('discover_recent_tracks_v1') ?? const [];
      final playlistsRaw = prefs.getString('discover_playlists_v1');
      final tasteRaw = prefs.getString('discover_taste_profile_v1');

      List<dynamic> decodeList(List<String> raw) {
        final out = <dynamic>[];
        for (final s in raw) {
          try {
            out.add(jsonDecode(s));
          } catch (_) {}
        }
        return out;
      }

      Map<String, dynamic> playlists = {};
      if (playlistsRaw != null && playlistsRaw.isNotEmpty) {
        try {
          final p = jsonDecode(playlistsRaw);
          if (p is Map) playlists = Map<String, dynamic>.from(p);
        } catch (_) {}
      }

      Map<String, dynamic>? taste;
      if (tasteRaw != null && tasteRaw.isNotEmpty) {
        try {
          final t = jsonDecode(tasteRaw);
          if (t is Map) taste = Map<String, dynamic>.from(t);
        } catch (_) {}
      }

      final payload = jsonEncode({
        'version': 1,
        'updatedAt': DateTime.now().toIso8601String(),
        'favoriteIds': favIds,
        'savedTracks': decodeList(savedRaw),
        'recentTracks': decodeList(recentRaw),
        'playlists': playlists,
        if (taste != null) 'tasteProfile': taste,
      });

      final ok = await HfService.uploadTextContent(
        repoId: repoId,
        token: token,
        targetPath: studioStatePath,
        content: payload,
        commitMessage: 'Sync CloudeX Music Studio favorites & playlists',
      );
      if (ok) {
        debugPrint(
            'MusicCatalogSync: Synced Music Studio favorites & playlists to HF.');
      }
      return ok;
    } catch (e) {
      debugPrint('MusicCatalogSync syncStudioStateUp error: $e');
      return false;
    } finally {
      _isSyncingStudioState = false;
    }
  }

  /// Synchronize cloud catalog down to local storage
  Future<void> syncDown({
    required String repoId,
    required String token,
  }) async {
    if (repoId.isEmpty || token.isEmpty) return;

    try {
      final raw = await HfService.readTextFile(
        repoId: repoId,
        token: token,
        path: catalogPath,
      );

      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        if (decoded['profiles'] is Map) {
          final rawProfiles = decoded['profiles'] as Map<String, dynamic>;
          final cleanedProfiles = <String, dynamic>{};
          rawProfiles.forEach((k, v) {
            if (v is Map) {
              final m = Map<String, dynamic>.from(v);
              // Drop stale local coverPath from previous device/install so cloud
              // coverUrl is always used immediately after reinstall.
              final cp = m['coverPath']?.toString() ?? '';
              if (cp.isNotEmpty && (kIsWeb || !File(cp).existsSync())) {
                m.remove('coverPath');
              }
              cleanedProfiles[k] = m;
            }
          });
          await SongProfileService().importProfiles(cleanedProfiles);
          debugPrint(
              'MusicCatalogSync: Successfully imported ${cleanedProfiles.length} profiles from cloud.');
        }

        if (decoded['lyrics'] is Map) {
          final lyricsMap = decoded['lyrics'] as Map<String, dynamic>;
          await LyricsService().importLyrics(lyricsMap);
          debugPrint(
              'MusicCatalogSync: Successfully imported ${lyricsMap.length} lyrics from cloud.');
        }
      }
    } catch (e) {
      debugPrint('MusicCatalogSync syncDown error: $e');
    }
  }

  /// Synchronize local catalog up to Hugging Face Cloud Dataset
  Future<void> syncUp({
    required String repoId,
    required String token,
  }) async {
    if (repoId.isEmpty || token.isEmpty) return;
    if (_isSyncing) return;

    _isSyncing = true;
    try {
      final profiles = await SongProfileService().exportAllProfilesAsync();
      final lyrics = await LyricsService().exportAllLyricsAsync();

      if (profiles.isEmpty && lyrics.isEmpty) {
        _isSyncing = false;
        return;
      }

      final catalogJson = jsonEncode({
        'version': 1,
        'updatedAt': DateTime.now().toIso8601String(),
        'profiles': profiles,
        'lyrics': lyrics,
      });

      await HfService.uploadTextContent(
        repoId: repoId,
        token: token,
        targetPath: catalogPath,
        content: catalogJson,
        commitMessage: 'Sync Bytex Music Studio catalog and profiles',
      );
      debugPrint(
          'MusicCatalogSync: Successfully uploaded catalog to Hugging Face!');
    } catch (e) {
      debugPrint('MusicCatalogSync syncUp error: $e');
    } finally {
      _isSyncing = false;
    }
  }

  /// Uploads a custom cover art file directly to the Hugging Face dataset
  /// and returns the permanent cloud download URL
  Future<String?> uploadCoverArt({
    required String repoId,
    required String token,
    required String fileId,
    required File coverFile,
  }) async {
    try {
      final ext = coverFile.path.split('.').last.toLowerCase();
      final targetPath = 'music/covers/${fileId}_cover.$ext';

      final ok = await HfService.uploadFile(
        repoId: repoId,
        token: token,
        file: coverFile,
        targetPath: targetPath,
        commitMessage: 'Upload album cover for $fileId',
      );

      if (ok) {
        return 'https://huggingface.co/datasets/$repoId/resolve/main/${Uri.encodeFull(targetPath)}';
      }
    } catch (e) {
      debugPrint('Error uploading cover art to cloud: $e');
    }
    return null;
  }

  /// Uploads a custom video canvas file directly to the Hugging Face dataset
  /// and returns the permanent cloud download URL
  Future<String?> uploadCanvasVideo({
    required String repoId,
    required String token,
    required String fileId,
    required File videoFile,
    void Function(double progress, String status)? onProgress,
  }) async {
    try {
      final ext = videoFile.path.split('.').last.toLowerCase();
      final targetPath = 'music/canvas/${fileId}_canvas.$ext';

      final ok = await HfService.uploadFile(
        repoId: repoId,
        token: token,
        file: videoFile,
        targetPath: targetPath,
        commitMessage: 'Upload video canvas for $fileId',
        onProgress: (p, sent, total, text) {
          onProgress?.call(p, text);
        },
      );

      if (ok) {
        return 'https://huggingface.co/datasets/$repoId/resolve/main/${Uri.encodeFull(targetPath)}';
      }
    } catch (e) {
      debugPrint('Error uploading canvas video to cloud: $e');
    }
    return null;
  }
}

/// Unpacked representation of a single `.btxm` all-in-one music package.
class BtxmUnpacked {
  final String fileId;
  final SongProfile profile;
  final SongLyrics? lyrics;
  final String audioExt;
  final String? audioPath;
  final Uint8List? audioBytes;
  final String? coverPath;
  final String? coverExt;
  final Uint8List? coverBytes;
  final String? videoPath;
  final String? videoExt;
  final Uint8List? videoBytes;

  const BtxmUnpacked({
    required this.fileId,
    required this.profile,
    this.lyrics,
    required this.audioExt,
    this.audioPath,
    this.audioBytes,
    this.coverPath,
    this.coverExt,
    this.coverBytes,
    this.videoPath,
    this.videoExt,
    this.videoBytes,
  });
}

/// Single-file `.btxm` All-in-One Music Package engine.
/// Bundles audio + video canvas + album cover + synced lyrics + title + metadata
/// into ONE self-contained binary file that survives app reinstalls and device switches.
///
/// Binary layout:
/// - Bytes 0..3   : ASCII 'BTXM'
/// - Bytes 4..5   : uint16 version (1)
/// - Bytes 6..9   : uint32 manifest byte length (M, big-endian)
/// - Bytes 10..10+M-1 : UTF-8 JSON manifest (profile, lyrics, payload offsets/lengths)
/// - Bytes 10+M..EOF  : raw audio bytes + optional cover bytes + optional video bytes
class BtxmPackageService {
  static final BtxmPackageService instance = BtxmPackageService._internal();
  BtxmPackageService._internal();

  static const List<int> _magic = [0x42, 0x54, 0x58, 0x4D]; // 'BTXM'
  static const int _formatVersion = 1;

  final Map<String, BtxmUnpacked> _cache = {};
  final Map<String, Future<BtxmUnpacked?>> _inFlight = {};
  final Set<String> _supersededRawIds = {};
  bool _supersededLoaded = false;

  bool isSupersededRaw(CloudFile f) =>
      !f.isBtxmPackage &&
      (_supersededRawIds.contains(f.id) || _supersededRawIds.contains(f.path));

  Future<void> ensureSupersededLoaded() async {
    if (_supersededLoaded) return;
    _supersededLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList('btxm_superseded_raw_v1') ?? const [];
      _supersededRawIds.addAll(list);
    } catch (_) {}
  }

  Future<void> _markSupersededRaw(CloudFile rawFile) async {
    if (rawFile.isBtxmPackage) return;
    _supersededRawIds.add(rawFile.id);
    if (rawFile.path.isNotEmpty) _supersededRawIds.add(rawFile.path);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        'btxm_superseded_raw_v1',
        _supersededRawIds.toList(),
      );
    } catch (_) {}
  }

  Future<void> unmarkSupersededRaw(CloudFile f) async {
    await ensureSupersededLoaded();
    final removedId = _supersededRawIds.remove(f.id);
    final removedPath = _supersededRawIds.remove(f.path);
    if (!removedId && !removedPath) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        'btxm_superseded_raw_v1',
        _supersededRawIds.toList(),
      );
    } catch (_) {}
  }

  BtxmUnpacked? getCached(String fileId) => _cache[fileId];

  void invalidate(String fileId) {
    _cache.remove(fileId);
  }

  /// Packs audio, optional cover image, optional video, lyrics, and metadata into 1 binary buffer.
  Uint8List packBytes({
    required SongProfile profile,
    SongLyrics? lyrics,
    required Uint8List audioBytes,
    required String audioExt,
    Uint8List? coverBytes,
    String? coverExt,
    Uint8List? videoBytes,
    String? videoExt,
  }) {
    final cleanProfile = profile.toJson()
      ..remove('coverPath')
      ..remove('videoPath');

    int offset = 0;
    final audioMeta = {
      'ext': audioExt.isEmpty ? 'mp3' : audioExt.toLowerCase(),
      'offset': offset,
      'length': audioBytes.length,
    };
    offset += audioBytes.length;

    Map<String, dynamic>? coverMeta;
    if (coverBytes != null && coverBytes.isNotEmpty) {
      coverMeta = {
        'ext': (coverExt == null || coverExt.isEmpty)
            ? 'jpg'
            : coverExt.toLowerCase(),
        'offset': offset,
        'length': coverBytes.length,
      };
      offset += coverBytes.length;
    }

    Map<String, dynamic>? videoMeta;
    if (videoBytes != null && videoBytes.isNotEmpty) {
      videoMeta = {
        'ext': (videoExt == null || videoExt.isEmpty)
            ? 'mp4'
            : videoExt.toLowerCase(),
        'offset': offset,
        'length': videoBytes.length,
      };
      offset += videoBytes.length;
    }

    final manifest = <String, dynamic>{
      'version': _formatVersion,
      'createdAt': DateTime.now().toIso8601String(),
      'profile': cleanProfile,
      if (lyrics != null) 'lyrics': lyrics.toJson(),
      'audio': audioMeta,
      if (coverMeta != null) 'cover': coverMeta,
      if (videoMeta != null) 'video': videoMeta,
    };

    final manifestBytes = utf8.encode(jsonEncode(manifest));
    final header = ByteData(10);
    for (int i = 0; i < 4; i++) {
      header.setUint8(i, _magic[i]);
    }
    header.setUint16(4, _formatVersion, Endian.big);
    header.setUint32(6, manifestBytes.length, Endian.big);

    final builder = BytesBuilder(copy: false);
    builder.add(header.buffer.asUint8List());
    builder.add(manifestBytes);
    builder.add(audioBytes);
    if (coverBytes != null && coverBytes.isNotEmpty) {
      builder.add(coverBytes);
    }
    if (videoBytes != null && videoBytes.isNotEmpty) {
      builder.add(videoBytes);
    }
    return builder.takeBytes();
  }

  /// Decodes raw `.btxm` bytes into profile, lyrics, and embedded media slices.
  BtxmUnpacked? decodeBytes(Uint8List bytes, {required String fileId}) {
    if (bytes.length < 10) return null;
    for (int i = 0; i < 4; i++) {
      if (bytes[i] != _magic[i]) return null;
    }
    final header = ByteData.sublistView(bytes, 0, 10);
    final manifestLen = header.getUint32(6, Endian.big);
    final payloadStart = 10 + manifestLen;
    if (manifestLen <= 0 || payloadStart > bytes.length) return null;

    final manifestMap =
        jsonDecode(utf8.decode(bytes.sublist(10, payloadStart)))
            as Map<String, dynamic>;

    final profileRaw =
        Map<String, dynamic>.from(manifestMap['profile'] as Map? ?? {});
    profileRaw['fileId'] = fileId;
    var profile = SongProfile.fromJson(profileRaw);

    SongLyrics? lyrics;
    if (manifestMap['lyrics'] is Map) {
      final lyricsRaw =
          Map<String, dynamic>.from(manifestMap['lyrics'] as Map);
      lyricsRaw['fileId'] = fileId;
      lyrics = SongLyrics.fromJson(lyricsRaw);
    }

    Uint8List? slicePart(Map<String, dynamic>? meta) {
      if (meta == null) return null;
      final off = (meta['offset'] as num?)?.toInt() ?? 0;
      final len = (meta['length'] as num?)?.toInt() ?? 0;
      if (len <= 0) return null;
      final start = payloadStart + off;
      final end = start + len;
      if (start < payloadStart || end > bytes.length) return null;
      return Uint8List.sublistView(bytes, start, end);
    }

    final audioMeta = manifestMap['audio'] as Map<String, dynamic>?;
    final coverMeta = manifestMap['cover'] as Map<String, dynamic>?;
    final videoMeta = manifestMap['video'] as Map<String, dynamic>?;

    final audioBytes = slicePart(audioMeta);
    if (audioBytes == null || audioBytes.isEmpty) return null;

    final audioExt = (audioMeta?['ext'] as String? ?? 'mp3').toLowerCase();
    final coverBytes = slicePart(coverMeta);
    final coverExt = (coverMeta?['ext'] as String?)?.toLowerCase();
    final videoBytes = slicePart(videoMeta);
    final videoExt = (videoMeta?['ext'] as String?)?.toLowerCase();

    return BtxmUnpacked(
      fileId: fileId,
      profile: profile,
      lyrics: lyrics,
      audioExt: audioExt,
      audioBytes: audioBytes,
      coverExt: coverExt,
      coverBytes: coverBytes,
      videoExt: videoExt,
      videoBytes: videoBytes,
    );
  }

  /// Ensures a `.btxm` CloudFile is unpacked locally (and its profile + lyrics restored).
  Future<BtxmUnpacked?> ensureUnpacked(
    CloudFile file, {
    String? token,
  }) async {
    if (!file.isBtxmPackage) return null;
    if (_cache.containsKey(file.id)) return _cache[file.id];
    if (_inFlight.containsKey(file.id)) return _inFlight[file.id];

    final future = _unpackInternal(file, token: token);
    _inFlight[file.id] = future;
    try {
      final result = await future;
      if (result != null) {
        _cache[file.id] = result;
      }
      return result;
    } finally {
      _inFlight.remove(file.id);
    }
  }

  Future<BtxmUnpacked?> _unpackInternal(
    CloudFile file, {
    String? token,
  }) async {
    try {
      // 1. Check native disk cache first
      if (!kIsWeb) {
        final existing = await _loadFromDiskCache(file);
        if (existing != null) {
          await _hydrateServices(file, existing);
          return existing;
        }
      }

      // 2. Download .btxm bytes from cloud (or MediaCacheService)
      Uint8List? rawBytes;
      if (!kIsWeb) {
        final cached = await MediaCacheService()
            .getCachedFile(file.downloadUrl, expectedSize: file.size);
        if (cached != null && await cached.exists()) {
          rawBytes = await cached.readAsBytes();
        }
      }

      if (rawBytes == null) {
        final directUrl = await HfService.getDirectMediaUrl(
          file.downloadUrl,
          token: token ?? '',
        );
        final res = await http.get(
          Uri.parse(directUrl),
          headers: (token != null &&
                  token.isNotEmpty &&
                  !directUrl.contains('amazonaws.com') &&
                  !directUrl.contains('cloudfront.net'))
              ? {'Authorization': 'Bearer ${token.trim()}'}
              : null,
        );
        if (res.statusCode != 200) return null;
        rawBytes = res.bodyBytes;
      }

      final decoded = decodeBytes(rawBytes, fileId: file.id);
      if (decoded == null) return null;

      // 3. Persist unpacked media to local cache directory on native
      String? audioPath;
      String? coverPath;
      String? videoPath;
      var hydratedProfile = decoded.profile;

      if (!kIsWeb) {
        final dir = await _packageCacheDir(file.id);
        final aFile = File('${dir.path}/audio.${decoded.audioExt}');
        await aFile.writeAsBytes(decoded.audioBytes!, flush: true);
        audioPath = aFile.path;

        if (decoded.coverBytes != null && decoded.coverBytes!.isNotEmpty) {
          final cExt = decoded.coverExt ?? 'jpg';
          final cFile = File('${dir.path}/cover.$cExt');
          await cFile.writeAsBytes(decoded.coverBytes!, flush: true);
          coverPath = cFile.path;
        }

        if (decoded.videoBytes != null && decoded.videoBytes!.isNotEmpty) {
          final vExt = decoded.videoExt ?? 'mp4';
          final vFile = File('${dir.path}/video.$vExt');
          await vFile.writeAsBytes(decoded.videoBytes!, flush: true);
          videoPath = vFile.path;
        }

        hydratedProfile = decoded.profile.copyWith(
          coverPath: coverPath ?? decoded.profile.coverPath,
          videoPath: videoPath ?? decoded.profile.videoPath,
        );

        final metaFile = File('${dir.path}/meta.json');
        await metaFile.writeAsString(jsonEncode({
          'size': file.size,
          'audioExt': decoded.audioExt,
          'coverExt': decoded.coverExt,
          'videoExt': decoded.videoExt,
          'profile': hydratedProfile.toJson(),
          if (decoded.lyrics != null) 'lyrics': decoded.lyrics!.toJson(),
        }));
      } else {
        // On web, attach embedded cover as a data URI if no remote coverUrl exists
        if (decoded.coverBytes != null &&
            decoded.coverBytes!.isNotEmpty &&
            (hydratedProfile.coverUrl == null ||
                hydratedProfile.coverUrl!.isEmpty)) {
          final cExt = decoded.coverExt ?? 'jpeg';
          final mime = cExt == 'png'
              ? 'image/png'
              : (cExt == 'webp' ? 'image/webp' : 'image/jpeg');
          hydratedProfile = hydratedProfile.copyWith(
            coverUrl: 'data:$mime;base64,${base64Encode(decoded.coverBytes!)}',
          );
        }
      }

      final unpacked = BtxmUnpacked(
        fileId: file.id,
        profile: hydratedProfile,
        lyrics: decoded.lyrics,
        audioExt: decoded.audioExt,
        audioPath: audioPath,
        audioBytes: decoded.audioBytes,
        coverPath: coverPath,
        coverExt: decoded.coverExt,
        coverBytes: decoded.coverBytes,
        videoPath: videoPath,
        videoExt: decoded.videoExt,
        videoBytes: decoded.videoBytes,
      );

      await _hydrateServices(file, unpacked);
      return unpacked;
    } catch (e) {
      debugPrint('BtxmPackageService unpack error (${file.filename}): $e');
      return null;
    }
  }

  Future<void> _hydrateServices(CloudFile file, BtxmUnpacked unpacked) async {
    await SongProfileService().saveProfile(unpacked.profile);
    if (unpacked.lyrics != null) {
      await LyricsService().saveLyrics(file, unpacked.lyrics!);
    }
  }

  Future<BtxmUnpacked?> _loadFromDiskCache(CloudFile file) async {
    try {
      final dir = await _packageCacheDir(file.id);
      final metaFile = File('${dir.path}/meta.json');
      if (!await metaFile.exists()) return null;

      final meta =
          jsonDecode(await metaFile.readAsString()) as Map<String, dynamic>;
      final cachedSize = (meta['size'] as num?)?.toInt();
      if (cachedSize != null && file.size > 0 && cachedSize != file.size) {
        return null; // Package was updated in cloud; re-unpack
      }

      final audioExt = meta['audioExt'] as String? ?? 'mp3';
      final aFile = File('${dir.path}/audio.$audioExt');
      if (!await aFile.exists()) return null;

      final coverExt = meta['coverExt'] as String?;
      final cFile =
          coverExt != null ? File('${dir.path}/cover.$coverExt') : null;
      final coverPath =
          (cFile != null && await cFile.exists()) ? cFile.path : null;

      final videoExt = meta['videoExt'] as String?;
      final vFile =
          videoExt != null ? File('${dir.path}/video.$videoExt') : null;
      final videoPath =
          (vFile != null && await vFile.exists()) ? vFile.path : null;

      final profileRaw =
          Map<String, dynamic>.from(meta['profile'] as Map? ?? {});
      profileRaw['fileId'] = file.id;
      final profile = SongProfile.fromJson(profileRaw).copyWith(
        coverPath: coverPath,
        videoPath: videoPath,
      );

      SongLyrics? lyrics;
      if (meta['lyrics'] is Map) {
        final lRaw = Map<String, dynamic>.from(meta['lyrics'] as Map);
        lRaw['fileId'] = file.id;
        lyrics = SongLyrics.fromJson(lRaw);
      }

      return BtxmUnpacked(
        fileId: file.id,
        profile: profile,
        lyrics: lyrics,
        audioExt: audioExt,
        audioPath: aFile.path,
        coverPath: coverPath,
        coverExt: coverExt,
        videoPath: videoPath,
        videoExt: videoExt,
      );
    } catch (_) {
      return null;
    }
  }

  Future<Directory> _packageCacheDir(String fileId) async {
    final appDir = await getApplicationDocumentsDirectory();
    final safeId = fileId.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
    final dir = Directory('${appDir.path}/btxm_cache/$safeId');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<Uint8List?> _downloadBytesFromUrl(String url, String token) async {
    if (url.startsWith('data:')) {
      final commaIdx = url.indexOf(',');
      if (commaIdx > 0) {
        return base64Decode(url.substring(commaIdx + 1));
      }
      return null;
    }
    final directUrl = url.contains('huggingface.co')
        ? await HfService.getDirectMediaUrl(url, token: token)
        : url;
    final res = await http.get(
      Uri.parse(directUrl),
      headers: (token.isNotEmpty &&
              !directUrl.contains('amazonaws.com') &&
              !directUrl.contains('cloudfront.net'))
          ? {'Authorization': 'Bearer ${token.trim()}'}
          : null,
    );
    if (res.statusCode == 200) return res.bodyBytes;
    return null;
  }

  String _extFromPathOrUrl(String? pathOrUrl, String fallback) {
    if (pathOrUrl == null || pathOrUrl.isEmpty) return fallback;
    final clean = pathOrUrl.split('?').first;
    final dot = clean.lastIndexOf('.');
    if (dot > 0 && dot < clean.length - 1) {
      final ext = clean.substring(dot + 1).toLowerCase();
      if (ext.length <= 5) return ext;
    }
    return fallback;
  }

  String _sanitizeFilename(String name) {
    final cleaned = name
        .trim()
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
        .replaceAll(RegExp(r'\s+'), '_');
    return cleaned.isEmpty ? 'track_${DateTime.now().millisecondsSinceEpoch}' : cleaned;
  }

  /// Bundles audio + video + album art + lyrics + title + metadata into ONE `.btxm` file
  /// and uploads it to the user's Cloud repository.
  Future<String?> packAndUploadTrack({
    required CloudFile sourceFile,
    required SongProfile profile,
    SongLyrics? lyrics,
    required CloudState cloudState,
    void Function(String status)? onStatus,
  }) async {
    if (!cloudState.isConnected ||
        cloudState.hfToken.isEmpty ||
        cloudState.repoId.isEmpty) {
      throw Exception('Connect to Cloud first to save a .btxm package.');
    }

    final token = cloudState.hfToken;
    final repoId = cloudState.repoId;

    onStatus?.call('Collecting audio...');
    Uint8List? audioBytes;
    String audioExt = sourceFile.extension.toLowerCase();

    if (sourceFile.isBtxmPackage) {
      final existing = await ensureUnpacked(sourceFile, token: token);
      if (existing != null) {
        audioExt = existing.audioExt;
        if (existing.audioBytes != null && existing.audioBytes!.isNotEmpty) {
          audioBytes = existing.audioBytes;
        } else if (!kIsWeb && existing.audioPath != null) {
          final f = File(existing.audioPath!);
          if (await f.exists()) audioBytes = await f.readAsBytes();
        }
      }
    } else {
      if (!kIsWeb) {
        final cached = await MediaCacheService()
            .getCachedFile(sourceFile.downloadUrl, expectedSize: sourceFile.size);
        if (cached != null && await cached.exists()) {
          audioBytes = await cached.readAsBytes();
        }
      }
      audioBytes ??= await _downloadBytesFromUrl(sourceFile.downloadUrl, token);
    }

    if (audioBytes == null || audioBytes.isEmpty) {
      throw Exception('Unable to read audio data for packaging.');
    }

    onStatus?.call('Collecting cover art...');
    Uint8List? coverBytes;
    String? coverExt;
    if (!kIsWeb && profile.coverPath != null && profile.coverPath!.isNotEmpty) {
      final f = File(profile.coverPath!);
      if (await f.exists()) {
        coverBytes = await f.readAsBytes();
        coverExt = _extFromPathOrUrl(profile.coverPath, 'jpg');
      }
    }
    if (coverBytes == null &&
        profile.coverUrl != null &&
        profile.coverUrl!.isNotEmpty) {
      coverBytes = await _downloadBytesFromUrl(profile.coverUrl!, token);
      coverExt = _extFromPathOrUrl(profile.coverUrl, 'jpg');
    }

    onStatus?.call('Collecting video canvas...');
    Uint8List? videoBytes;
    String? videoExt;
    if (!kIsWeb && profile.videoPath != null && profile.videoPath!.isNotEmpty) {
      final f = File(profile.videoPath!);
      if (await f.exists()) {
        videoBytes = await f.readAsBytes();
        videoExt = _extFromPathOrUrl(profile.videoPath, 'mp4');
      }
    }
    if (videoBytes == null &&
        profile.videoUrl != null &&
        profile.videoUrl!.isNotEmpty) {
      videoBytes = await _downloadBytesFromUrl(profile.videoUrl!, token);
      videoExt = _extFromPathOrUrl(profile.videoUrl, 'mp4');
    }

    final resolvedLyrics = lyrics ?? await LyricsService().getLyrics(sourceFile);

    onStatus?.call('Packing single .btxm file...');
    final packageBytes = packBytes(
      profile: profile,
      lyrics: resolvedLyrics,
      audioBytes: audioBytes,
      audioExt: audioExt,
      coverBytes: coverBytes,
      coverExt: coverExt,
      videoBytes: videoBytes,
      videoExt: videoExt,
    );

    final targetPath = sourceFile.isBtxmPackage
        ? sourceFile.path
        : 'music/${_sanitizeFilename(profile.title)}.btxm';

    onStatus?.call('Uploading .btxm to Cloud...');
    final ok = await HfService.uploadBytes(
      repoId: repoId,
      token: token,
      bytes: packageBytes,
      targetPath: targetPath,
      commitMessage: 'Save all-in-one music package: ${profile.title}',
    );

    if (!ok) {
      throw Exception('Cloud upload failed.');
    }

    if (!sourceFile.isBtxmPackage) {
      await _markSupersededRaw(sourceFile);
    }

    invalidate(sourceFile.id);
    if (!kIsWeb) {
      try {
        final dir = await _packageCacheDir(sourceFile.id);
        final metaFile = File('${dir.path}/meta.json');
        if (await metaFile.exists()) await metaFile.delete();
      } catch (_) {}
    }

    onStatus?.call('Syncing library...');
    await cloudState.refreshFiles();
    return targetPath;
  }
}
