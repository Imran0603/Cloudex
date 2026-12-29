import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:path_provider/path_provider.dart';
import '../models/cloud_file.dart';
import '../models/media_metadata.dart';
import '../models/storage_overview.dart';
import '../models/ai_models.dart';
import 'hf_service.dart';
import 'hf_virtual_catalog_service.dart';
import 'cloud_index_db_service.dart';
import 'cloud_op_queue.dart';
import 'file_date_ledger.dart';
import 'account_service.dart';
import 'backend_gateway_service.dart';
import 'background_upload_service.dart';
import 'bytex_intelligence_service.dart';
import 'local_storage_service.dart';
import 'media_cache_service.dart';
import 'video_metadata_service.dart';
import 'id3_tag_service.dart';
import 'song_profile_service.dart';
import 'lyrics_service.dart';
import 'lyric_fx_service.dart';
import 'music_catalog_sync_service.dart';
import 'vault_crypto_service.dart';

enum FileCategory { all, photos, videos, documents, favorites, vault }

enum AppSpace { none, docs, media, music, code }

class LegacyMediaScanResult {
  final int totalVideos;
  final int withThumbnails;
  final int missingThumbnails;
  final int withDuration;
  final int missingDurations;
  final List<CloudFile> eligibleVideos;

  const LegacyMediaScanResult({
    required this.totalVideos,
    required this.withThumbnails,
    required this.missingThumbnails,
    required this.withDuration,
    required this.missingDurations,
    required this.eligibleVideos,
  });
}

class LegacyBackfillProgress {
  final int total;
  final int processed;
  final int succeeded;
  final int failed;
  final String currentFileName;
  final List<String> errors;

  const LegacyBackfillProgress({
    required this.total,
    required this.processed,
    required this.succeeded,
    required this.failed,
    this.currentFileName = '',
    this.errors = const [],
  });
}

class CloudState extends ChangeNotifier {
  /// Locks horizontal PageView swiping in the main shell during multi-finger gestures (e.g. Gallery pinch-zoom).
  static final ValueNotifier<bool> shellSwipeLocked = ValueNotifier<bool>(false);
  final BytexIntelligenceService intelligenceService =
      BytexIntelligenceService();
  String _hfToken = '';
  bool _pcVaultSyncedThisSession = false;
  static String _pcRepoIdStore = '';

  String _repoId = '';
  String _vaultRepoId = '';

  static bool isLegacyDummyRepo(String repo) =>
      repo.trim().toLowerCase() == 'im222/cloudex';
  String _sharingRepoId = '';
  bool _isConnected = false;
  bool _isLoading = false;
  String? _errorMessage;

  static const String _cloudCachePrefsKey = 'cdx_cloud_files_cache_v1';
  static const String _offlinePendingPrefsKey = 'cdx_offline_pending_files_v1';

  List<CloudFile> _allFiles = [];
  List<CloudFile> _offlinePendingFiles = [];
  List<CloudFile> _trashFiles = [];
  final Map<String, ({CloudFile file, DateTime uploadedAt})>
      _recentlyUploadedFiles = {};
  List<FolderItem> _folders = [];
  Map<String, String> _folderViewModes =
      {}; // folderName.toLowerCase() -> 'standard' | 'studio'
  Map<String, bool> _folderSeriesOverrides =
      {}; // folderName.toLowerCase() -> true | false
  Map<String, int> _watchProgressMs = {}; // fileId -> positionMs
  Map<String, String> _lastWatchedByFolder =
      {}; // folderName.toLowerCase() -> fileId
  Set<String> _studioFavoriteIds =
      {}; // Separate Studio/Folder favorites (isolated from Gallery)
  List<String> _recentlyOpenedIds =
      []; // Most recently opened non-folder, non-vault file IDs
  List<AlbumItem> _albums = [];
  int _mutationEpoch = 0;
  Future<void>? _refreshInFlight;

  FileCategory _selectedCategory = FileCategory.all;
  AppSpace _activeSpace = AppSpace.none;
  String _searchQuery = '';

  // Vault State (PIN is never stored in plaintext; verified via VaultCryptoService)
  bool _isVaultUnlocked = false;
  bool _hasVaultPinConfigured = false;
  int _vaultFailedAttempts = 0;
  DateTime? _vaultLockoutUntil;
  String? _vaultDatasetError;
  final FlutterSecureStorage _secureStorage = const FlutterSecureStorage();

  // Upload Streaming State
  bool _isUploading = false;
  double _uploadProgress = 0.0;
  String _uploadingFileName = '';
  String _uploadStatusText = '';

  // Download Streaming State
  bool _isDownloading = false;
  double _downloadProgress = 0.0;
  bool _downloadBatchActive = false;
  int _downloadBatchIndex = 0;
  int _downloadBatchLength = 0;
  String _downloadingFileName = '';

  CloudState();

  // Getters
  String get hfToken => _hfToken;
  String get repoId => _repoId;
  String get pcRepoId => _pcRepoIdStore;
  bool get hasPcRepo => _pcRepoIdStore.isNotEmpty;
  String get vaultRepoId => _vaultRepoId.isNotEmpty ? _vaultRepoId : _repoId;
  String get sharingRepoId =>
      _sharingRepoId.isNotEmpty ? _sharingRepoId : _repoId;
  bool get hasCustomVaultRepo =>
      _vaultRepoId.isNotEmpty && _vaultRepoId != _repoId;
  bool get hasCustomSharingRepo =>
      _sharingRepoId.isNotEmpty && _sharingRepoId != _repoId;
  String? get vaultDatasetError => _vaultDatasetError;
  bool get isConnected => _isConnected;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  FileCategory get selectedCategory => _selectedCategory;
  AppSpace get activeSpace => _activeSpace;
  String get searchQuery => _searchQuery;
  bool get isVaultUnlocked => _isVaultUnlocked;
  bool get hasVaultPin => _hasVaultPinConfigured;
  int get vaultFailedAttempts => _vaultFailedAttempts;
  int get vaultLockoutSeconds {
    final until = _vaultLockoutUntil;
    if (until == null) return 0;
    final remaining = until.difference(DateTime.now()).inMilliseconds;
    return remaining <= 0 ? 0 : (remaining + 999) ~/ 1000;
  }

  bool get isUploading => _isUploading;
  double get uploadProgress => _uploadProgress;
  String get uploadingFileName => _uploadingFileName;
  String get uploadStatusText => _uploadStatusText;

  bool get isDownloading => _isDownloading;
  double get downloadProgress => _downloadProgress;
  String get downloadingFileName => _downloadingFileName;

  List<CloudFile> get allFiles => _allFiles;
  List<CloudFile> get trashFiles => _trashFiles;
  List<FolderItem> get folders => _folders;
  List<AlbumItem> get albums => _albums;

  static const Set<String> _internalSystemFilenames = {
    'version.json',
    'versions_history.json',
    '.gitattributes',
    'readme.md',
  };

  /// True when a file belongs to Private Vault (strictly hidden outside unlocked Vault).
  bool isFileInVault(CloudFile f) {
    if (f.isVault) return true;
    final p = f.path.toLowerCase();
    return p.startsWith('vault/') ||
        p.startsWith('private/') ||
        p.contains('/vault/');
  }

  /// True when a file is deleted / in Recently Deleted (Trash).
  bool isFileTrashed(CloudFile f) {
    if (f.isDeleted) return true;
    final p = f.path.toLowerCase();
    if (p.startsWith('trash/') ||
        p.startsWith('.trash/') ||
        p.contains('/.trash/') ||
        p.startsWith('deleted/')) {
      return true;
    }
    return _trashFiles.any((t) => t.id == f.id || t.path == f.path);
  }

  /// True when a file is internal app metadata or music cover artwork.
  bool isSystemInternalFile(CloudFile f) {
    if (f.isMusicArtwork) return true;
    final name = f.filename.toLowerCase();
    final p = f.path.toLowerCase();
    return name.startsWith('.') ||
        name.endsWith('.cloudex_meta.json') ||
        _internalSystemFilenames.contains(name) ||
        p.startsWith('system/') ||
        p.startsWith('metadata/');
  }

  /// True when a file has been organized into a user Folder or Album.
  bool isFileInUserCollection(CloudFile f) {
    final hasFolder = f.folderName != null && f.folderName!.isNotEmpty;
    final hasAlbum = f.albumName != null && f.albumName!.isNotEmpty;
    return hasFolder || hasAlbum;
  }

  /// All active, non-vault, non-deleted, non-system user files.
  List<CloudFile> get publicActiveFiles => _allFiles
      .where((f) =>
          !isFileInVault(f) && !isFileTrashed(f) && !isSystemInternalFile(f))
      .toList();

  /// Active root files (not inside any user Folder or Album).
  List<CloudFile> get rootUnfiledFiles =>
      publicActiveFiles.where((f) => !isFileInUserCollection(f)).toList();

  /// Root Gallery media (photos + videos not moved into Folders or Albums).
  List<CloudFile> get rootGalleryMediaFiles => rootUnfiledFiles
      .where((f) =>
          f.mimeType.startsWith('image/') || f.mimeType.startsWith('video/'))
      .toList();

  List<CloudFile> get rootPhotoFiles => rootUnfiledFiles
      .where((f) => f.mimeType.startsWith('image/'))
      .toList();

  List<CloudFile> get rootVideoFiles => rootUnfiledFiles
      .where((f) => f.mimeType.startsWith('video/'))
      .toList();

  List<CloudFile> get rootAudioFiles => rootUnfiledFiles
      .where((f) => f.isAudio || f.mimeType.startsWith('audio/'))
      .toList();

  List<CloudFile> get rootArchiveFiles => rootUnfiledFiles
      .where((f) => const {'zip', 'rar', '7z', 'tar', 'gz'}
          .contains(f.extension.toLowerCase()))
      .toList();

  List<CloudFile> get rootApkFiles => rootUnfiledFiles
      .where((f) => f.extension.toLowerCase() == 'apk')
      .toList();

  List<CloudFile> get publicFavoriteFiles =>
      publicActiveFiles.where((f) => f.isFavorite).toList();

  StorageOverview get storageOverview => StorageOverview.fromFiles(
        _allFiles
            .where((f) => !isFileTrashed(f) && !isSystemInternalFile(f))
            .toList(),
      );
  int get totalFilesCount => storageOverview.fileCount;
  int get totalSizeBytes => storageOverview.totalBytes;
  int get photosCount => storageOverview.photoCount;
  int get photosBytes => storageOverview.photoBytes;
  int get videosCount => storageOverview.videoCount;
  int get videosBytes => storageOverview.videoBytes;
  int get docsCount => storageOverview.documentCount;
  int get docsBytes => storageOverview.documentBytes;

  int get vaultCount => _allFiles.where((f) => f.isVault).length;
  int get vaultBytes =>
      _allFiles.where((f) => f.isVault).fold(0, (acc, f) => acc + f.size);
  String get formattedVaultBytes => StorageOverview.formatBytes(vaultBytes);

  int get totalStorageBytes => totalSizeBytes;
  String get formattedTotalStorage =>
      StorageOverview.formatBytes(totalSizeBytes);

  List<CloudFile> get filteredFiles {
    var list = _allFiles.where((f) => !f.isDeleted).toList();

    // Space filtering
    if (_activeSpace == AppSpace.docs) {
      list = list
          .where((f) =>
              !f.isVault &&
              (f.mimeType.startsWith('application/pdf') ||
                  f.mimeType.startsWith('text/') ||
                  ['pdf', 'doc', 'docx', 'txt', 'csv'].contains(f.extension)))
          .toList();
    } else if (_activeSpace == AppSpace.media) {
      list = list
          .where((f) =>
              !f.isVault &&
              (f.mimeType.startsWith('image/') ||
                  f.mimeType.startsWith('video/')))
          .toList();
    } else if (_activeSpace == AppSpace.music) {
      list = list
          .where((f) =>
              !f.isVault &&
              (f.mimeType.startsWith('audio/') ||
                  ['mp3', 'wav', 'flac', 'm4a', 'aac', 'ogg']
                      .contains(f.extension)))
          .toList();
    } else if (_activeSpace == AppSpace.code) {
      list = list
          .where((f) =>
              !f.isVault &&
              ['dart', 'ts', 'js', 'py', 'json', 'html', 'css', 'yaml']
                  .contains(f.extension))
          .toList();
    } else if (_selectedCategory == FileCategory.vault) {
      if (!_isVaultUnlocked) return [];
      list = list.where((f) => f.isVault).toList();
    } else {
      // strictly exclude vault
      list = list.where((f) => !f.isVault).toList();

      if (_selectedCategory == FileCategory.photos) {
        list = list.where((f) => f.mimeType.startsWith('image/')).toList();
      } else if (_selectedCategory == FileCategory.videos) {
        list = list.where((f) => f.mimeType.startsWith('video/')).toList();
      } else if (_selectedCategory == FileCategory.documents) {
        list = list
            .where((f) =>
                f.mimeType.startsWith('application/pdf') ||
                f.mimeType.startsWith('text/') ||
                ['pdf', 'doc', 'docx', 'txt', 'csv', 'zip']
                    .contains(f.extension))
            .toList();
      } else if (_selectedCategory == FileCategory.favorites) {
        list = list.where((f) => f.isFavorite).toList();
      }
    }

    if (_searchQuery.isNotEmpty) {
      final q = _searchQuery.toLowerCase();
      list = list.where((f) => f.filename.toLowerCase().contains(q)).toList();
    }

    return list;
  }

  Future<void> _loadTrashFromPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final rawJson = prefs.getString('saved_trash_files_v1');
      if (rawJson != null && rawJson.isNotEmpty) {
        final List<dynamic> decoded = jsonDecode(rawJson);
        final list = decoded
            .map((e) => CloudFile.fromJson(e as Map<String, dynamic>))
            .toList();
        // Filter out expired (older than 30 days)
        _trashFiles = list.where((f) => f.daysRemainingInTrash > 0).toList();
      }
    } catch (e) {
      debugPrint('Error loading trash from prefs: $e');
    }
  }

  Timer? _trashCloudSyncTimer;
  Timer? _favoritesCloudSyncTimer;
  Timer? _virtualCatalogSyncTimer;
  static const String _trashIndexCloudPath = '.trash_index.json';
  static const String _favoritesIndexCloudPath = '.favorites_index.json';

  void _scheduleVirtualCatalogSync() {
    if (_repoId.isEmpty || _hfToken.trim().isEmpty) return;
    _virtualCatalogSyncTimer?.cancel();
    _virtualCatalogSyncTimer = Timer(const Duration(milliseconds: 1200), () {
      final repo = _repoId;
      final tok = _hfToken.trim();
      if (repo.isEmpty || tok.isEmpty) return;
      final snapshot = <CloudFile>[..._allFiles, ..._trashFiles];
      if (snapshot.isEmpty) return;
      unawaited(
        HfVirtualCatalogService.instance.uploadCatalog(
          repoId: repo,
          token: tok,
          allEntries: snapshot,
        ),
      );
    });
  }

  Future<void> _saveTrashToPrefs({bool syncCloud = true}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = jsonEncode(_trashFiles.map((f) => f.toJson()).toList());
      await prefs.setString('saved_trash_files_v1', encoded);
      if (syncCloud) {
        _scheduleTrashCloudSync();
      }
    } catch (e) {
      debugPrint('Error saving trash to prefs: $e');
    }
  }

  void _scheduleTrashCloudSync() {
    if (_repoId.isEmpty || _hfToken.trim().isEmpty) return;
    _trashCloudSyncTimer?.cancel();
    _trashCloudSyncTimer = Timer(const Duration(milliseconds: 900), () {
      final repo = _repoId;
      final tok = _hfToken.trim();
      if (repo.isEmpty || tok.isEmpty) return;
      final payload = CloudIndexDbService.encodeTrashIndex(_trashFiles);
      unawaited(
        HfService.uploadTextContent(
          repoId: repo,
          token: tok,
          targetPath: _trashIndexCloudPath,
          content: payload,
          commitMessage: 'Sync CloudeX trash index',
        ).catchError((_) => false),
      );
    });
  }

  void _scheduleFavoritesCloudSync() {
    if (_repoId.isEmpty || _hfToken.trim().isEmpty) return;
    _favoritesCloudSyncTimer?.cancel();
    _favoritesCloudSyncTimer = Timer(const Duration(milliseconds: 900), () {
      final repo = _repoId;
      final tok = _hfToken.trim();
      if (repo.isEmpty || tok.isEmpty) return;
      final favKeys = _allFiles
          .where((f) => f.isFavorite)
          .map(CloudIndexDbService.cacheKeyFor)
          .toSet();
      final payload = CloudIndexDbService.encodeFavoritesIndex(favKeys);
      unawaited(
        HfService.uploadTextContent(
          repoId: repo,
          token: tok,
          targetPath: _favoritesIndexCloudPath,
          content: payload,
          commitMessage: 'Sync CloudeX favorites index',
        ).catchError((_) => false),
      );
    });
  }

  Future<void> init({bool syncRemote = true}) async {
    final prefs = await SharedPreferences.getInstance();
    _hfToken = await _readSecretWithMigration(prefs, 'hf_token');
    final rawSavedRepo = (prefs.getString('hf_repo_id') ?? '').trim();
    if (isLegacyDummyRepo(rawSavedRepo)) {
      await _purgeLegacyDummyStorage(prefs);
      _repoId = '';
    } else {
      _repoId = rawSavedRepo;
    }
    _pcRepoIdStore = prefs.getString('pc_repo_id') ?? '';
    _vaultRepoId = prefs.getString('vault_repo_id') ?? '';
    _sharingRepoId = prefs.getString('hf_sharing_repo_id') ?? '';

    // Migrate any legacy plaintext PIN to PBKDF2-HMAC-SHA256 hash without keeping plaintext
    final legacyPin = await _readSecretWithMigration(prefs, 'vault_pin');
    if (legacyPin.length == 6) {
      await VaultCryptoService.setPin(legacyPin);
      try {
        await _secureStorage.delete(key: 'vault_pin');
      } catch (_) {}
      await prefs.setBool('has_vault_pin_configured_v2', true);
    }
    _hasVaultPinConfigured =
        prefs.getBool('has_vault_pin_configured_v2') ?? false;
    if (!_hasVaultPinConfigured) {
      try {
        final existingHash =
            await _secureStorage.read(key: 'vault_pin_pbkdf2_hash_v2');
        if (existingHash != null && existingHash.isNotEmpty) {
          _hasVaultPinConfigured = true;
          await prefs.setBool('has_vault_pin_configured_v2', true);
        }
      } catch (_) {}
    }

    _vaultFailedAttempts = prefs.getInt('vault_failed_attempts') ?? 0;
    final lockoutMillis = prefs.getInt('vault_lockout_until');
    if (lockoutMillis != null) {
      final savedLockout = DateTime.fromMillisecondsSinceEpoch(lockoutMillis);
      if (savedLockout.isAfter(DateTime.now())) {
        _vaultLockoutUntil = savedLockout;
      } else {
        _vaultFailedAttempts = 0;
        await prefs.remove('vault_failed_attempts');
        await prefs.remove('vault_lockout_until');
      }
    }

    await _loadTrashFromPrefs();
    if (syncRemote) {
      await BackgroundUploadService.init();
    }
    await intelligenceService.init();

    _folderViewModes = {};
    final savedModesJson = prefs.getString('gallery_folder_modes_v1');
    if (savedModesJson != null && savedModesJson.isNotEmpty) {
      try {
        final decoded = jsonDecode(savedModesJson) as Map<String, dynamic>;
        decoded.forEach((k, v) {
          if (v is String && (v == 'standard' || v == 'studio')) {
            _folderViewModes[k.toLowerCase()] = v;
          }
        });
      } catch (_) {}
    }

    _folderSeriesOverrides = {};
    final savedSeriesJson = prefs.getString('gallery_folder_series_v1');
    if (savedSeriesJson != null && savedSeriesJson.isNotEmpty) {
      try {
        final decoded = jsonDecode(savedSeriesJson) as Map<String, dynamic>;
        decoded.forEach((k, v) {
          if (v is bool) _folderSeriesOverrides[k.toLowerCase()] = v;
        });
      } catch (_) {}
    }

    _watchProgressMs = {};
    final savedProgressJson = prefs.getString('studio_watch_progress_v1');
    if (savedProgressJson != null && savedProgressJson.isNotEmpty) {
      try {
        final decoded = jsonDecode(savedProgressJson) as Map<String, dynamic>;
        decoded.forEach((k, v) {
          if (v is num) _watchProgressMs[k] = v.toInt();
        });
      } catch (_) {}
    }

    _lastWatchedByFolder = {};
    final savedLastWatchedJson = prefs.getString('studio_last_watched_v1');
    if (savedLastWatchedJson != null && savedLastWatchedJson.isNotEmpty) {
      try {
        final decoded =
            jsonDecode(savedLastWatchedJson) as Map<String, dynamic>;
        decoded.forEach((k, v) {
          if (v is String) _lastWatchedByFolder[k.toLowerCase()] = v;
        });
      } catch (_) {}
    }

    _studioFavoriteIds =
        (prefs.getStringList('studio_favorite_ids_v1') ?? []).toSet();
    _recentlyOpenedIds = List<String>.from(
        prefs.getStringList('recent_opened_file_ids_v1') ?? const []);

    _folders = [];
    final savedFoldersJson = prefs.getString('saved_gallery_folders_v1');
    if (savedFoldersJson != null && savedFoldersJson.isNotEmpty) {
      try {
        final decoded = jsonDecode(savedFoldersJson) as List<dynamic>;
        for (final item in decoded) {
          if (item is Map<String, dynamic>) {
            final name = (item['name'] as String? ?? '').trim();
            if (name.isNotEmpty) {
              _folders.add(FolderItem(
                id: item['id'] as String? ??
                    'fld_${name.toLowerCase().replaceAll(' ', '_')}',
                name: name,
                isVault: item['isVault'] as bool? ?? false,
                createdAt:
                    DateTime.tryParse(item['createdAt'] as String? ?? '') ??
                        DateTime.now(),
              ));
            }
          }
        }
      } catch (_) {}
    }
    _albums = [];
    _mediaAlbums.clear();
    final savedAlbumsJson = prefs.getString('saved_media_albums_v1');
    if (savedAlbumsJson != null && savedAlbumsJson.isNotEmpty) {
      try {
        final decoded = jsonDecode(savedAlbumsJson) as List<dynamic>;
        for (final item in decoded) {
          if (item is Map<String, dynamic>) {
            final name = (item['name'] as String? ?? '').trim();
            if (name.isNotEmpty) {
              _mediaAlbums.add(FolderItem(
                id: item['id'] as String? ??
                    'alb_${name.toLowerCase().replaceAll(' ', '_')}',
                name: name,
                isVault: item['isVault'] as bool? ?? false,
                createdAt:
                    DateTime.tryParse(item['createdAt'] as String? ?? '') ??
                        DateTime.now(),
              ));
            }
          }
        }
      } catch (_) {}
    }

    if (_hfToken.isNotEmpty) {
      _isConnected = true;
    } else {
      _isConnected = false;
    }
    if (syncRemote) {
      await _autoRecoverThreeDatasetsIfNeeded(prefs);
    }
    await _loadOfflineAndCachedFiles(prefs);
    if (syncRemote && _hfToken.trim().isNotEmpty && _repoId.isNotEmpty) {
      await refreshFiles(force: true);
    } else {
      if (_hfToken.trim().isEmpty) {
        _allFiles = List<CloudFile>.from(_offlinePendingFiles);
      } else if (_allFiles.isEmpty) {
        _allFiles = List<CloudFile>.from(_offlinePendingFiles);
      }
      notifyListeners();
    }
  }

  /// Automatically recovers missing HF token (from Firestore / Cloudflare encrypted
  /// `.pc_vault`) and auto-discovers all 3 CloudeX datasets (`phoneRepoId`,
  /// `pcRepoId`, `vaultRepoId`) on startup or credential reload whenever any of
  /// the 3 datasets is missing or still set to the legacy default `'Im222/CloudeX'`.
  Future<void> _autoRecoverThreeDatasetsIfNeeded(
      SharedPreferences prefs) async {
    try {
      if (_hfToken.trim().isEmpty) {
        final workerVault =
            await BackendGatewayService.instance.fetchPcVaultKey();
        if (workerVault != null) {
          final wTok = (workerVault['hfToken'] ?? '').trim();
          final wPhone = (workerVault['phoneRepoId'] ?? '').trim();
          final wPc = (workerVault['pcRepoId'] ?? '').trim();
          final wVault = (workerVault['vaultRepoId'] ?? '').trim();
          if (wTok.isNotEmpty) {
            _hfToken = wTok;
            _isConnected = true;
            try {
              await _secureStorage.write(key: 'hf_token', value: wTok);
            } catch (_) {
              await prefs.setString('hf_token', wTok);
            }
          }
          if (wPhone.isNotEmpty &&
              (_repoId.isEmpty || _repoId == 'Im222/CloudeX')) {
            _repoId = wPhone;
            await prefs.setString('hf_repo_id', wPhone);
          }
          if (wPc.isNotEmpty && _pcRepoIdStore.isEmpty) {
            _pcRepoIdStore = wPc;
            await prefs.setString('pc_repo_id', wPc);
          }
          if (wVault.isNotEmpty && _vaultRepoId.isEmpty) {
            _vaultRepoId = wVault;
            await prefs.setString('vault_repo_id', wVault);
            await prefs.setString('hf_vault_repo_id', wVault);
          }
        }
      }

      if (_hfToken.trim().isEmpty &&
          AccountService.instance.account.isSignedIn) {
        final cloud = await BackendGatewayService.instance
            .firestoreFetchUserProfile(
                AccountService.instance.account.cloudexId);
        if (cloud != null) {
          final cTok = (cloud['hfToken'] as String? ?? '').trim();
          final cRepo = (cloud['hfRepoId'] as String? ?? '').trim();
          final cPc = (cloud['hfPcRepoId'] as String? ?? '').trim();
          final cVault = (cloud['hfVaultRepoId'] as String? ?? '').trim();
          if (cTok.isNotEmpty) {
            _hfToken = cTok;
            _isConnected = true;
            try {
              await _secureStorage.write(key: 'hf_token', value: cTok);
            } catch (_) {
              await prefs.setString('hf_token', cTok);
            }
          }
          if (cRepo.isNotEmpty &&
              (_repoId.isEmpty || _repoId == 'Im222/CloudeX')) {
            _repoId = cRepo;
            await prefs.setString('hf_repo_id', cRepo);
          }
          if (cPc.isNotEmpty && _pcRepoIdStore.isEmpty) {
            _pcRepoIdStore = cPc;
            await prefs.setString('pc_repo_id', cPc);
          }
          if (cVault.isNotEmpty && _vaultRepoId.isEmpty) {
            _vaultRepoId = cVault;
            await prefs.setString('vault_repo_id', cVault);
            await prefs.setString('hf_vault_repo_id', cVault);
          }
        }
      }

      final needsDiscovery = _hfToken.trim().isNotEmpty &&
          (_repoId.trim().isEmpty ||
              _repoId.trim() == 'Im222/CloudeX' ||
              _pcRepoIdStore.trim().isEmpty ||
              _vaultRepoId.trim().isEmpty ||
              _vaultRepoId.trim() == _repoId.trim());

      if (needsDiscovery) {
        final discovered = await HfService.ensureThreeRandomDatasets(
          token: _hfToken.trim(),
          createMissing: false,
        );
        final dPhone = (discovered['phoneRepoId'] ?? '').trim();
        final dPc = (discovered['pcRepoId'] ?? '').trim();
        final dVault = (discovered['vaultRepoId'] ?? '').trim();
        bool changed = false;

        if (dPhone.isNotEmpty &&
            (_repoId.trim().isEmpty || _repoId.trim() == 'Im222/CloudeX')) {
          _repoId = dPhone;
          await prefs.setString('hf_repo_id', dPhone);
          changed = true;
        }
        if (dPc.isNotEmpty && _pcRepoIdStore.trim().isEmpty) {
          _pcRepoIdStore = dPc;
          await prefs.setString('pc_repo_id', dPc);
          changed = true;
        }
        if (dVault.isNotEmpty &&
            (_vaultRepoId.trim().isEmpty ||
                _vaultRepoId.trim() == _repoId.trim())) {
          _vaultRepoId = dVault;
          await prefs.setString('vault_repo_id', dVault);
          await prefs.setString('hf_vault_repo_id', dVault);
          changed = true;
        }
        if (changed) {
          notifyListeners();
          _pcVaultSyncedThisSession = true;
          unawaited(BackendGatewayService.instance.syncPcVaultKey(
            hfToken: _hfToken,
            phoneRepoId: _repoId,
            pcRepoId: _pcRepoIdStore,
            vaultRepoId: _vaultRepoId,
          ));
          if (AccountService.instance.account.isSignedIn) {
            unawaited(BackendGatewayService.instance
                .firestoreUpsertUserProfile(AccountService.instance.account));
          }
        }
      }

      // Backfill encrypted .pc_vault once per session for users who already saved
      // their HF API key locally so reinstalls restore it automatically on login.
      if (!_pcVaultSyncedThisSession &&
          _hfToken.trim().isNotEmpty &&
          AccountService.instance.account.isSignedIn) {
        _pcVaultSyncedThisSession = true;
        unawaited(BackendGatewayService.instance.syncPcVaultKey(
          hfToken: _hfToken,
          phoneRepoId: _repoId,
          pcRepoId: _pcRepoIdStore,
          vaultRepoId: _vaultRepoId,
        ));
      }
    } catch (e) {
      debugPrint('Auto 3-dataset recovery skipped: $e');
    }
  }

  /// Re-reads HF token and repo IDs from storage/preferences so credentials
  /// hydrated after boot (e.g. via AccountService sign-in) take effect immediately.
  Future<void> reloadCredentialsFromStorage({bool syncRemote = true}) async {
    final prefs = await SharedPreferences.getInstance();
    await _reloadHfCredentials(prefs);
    if (syncRemote) {
      await _autoRecoverThreeDatasetsIfNeeded(prefs);
    }
    if (_isConnected && _hfToken.isNotEmpty) {
      unawaited(_syncOfflinePendingFiles());
      if (syncRemote) {
        await refreshFiles(force: true);
      } else {
        notifyListeners();
      }
    } else {
      notifyListeners();
    }
  }

  Future<void> _purgeLegacyDummyStorage(SharedPreferences prefs) async {
    await prefs.remove('hf_repo_id');
    await prefs.remove(_cloudCachePrefsKey);
    await prefs.remove('cdx_recent_uploads_v1');
    await prefs.remove('cdx_repo_sha_Im222/CloudeX');
    await prefs.remove('media_meta_cache');
    final foldersRaw = prefs.getString('saved_gallery_folders_v1');
    if (foldersRaw != null && foldersRaw.isNotEmpty) {
      try {
        final list = (jsonDecode(foldersRaw) as List<dynamic>)
            .where((item) {
              if (item is! Map) return false;
              final n = (item['name'] ?? '').toString().trim().toLowerCase();
              return n != 'test folder' && n != 'test_folder';
            })
            .toList();
        await prefs.setString('saved_gallery_folders_v1', jsonEncode(list));
      } catch (_) {
        await prefs.remove('saved_gallery_folders_v1');
      }
    }
    _folders.removeWhere((f) {
      final n = f.name.trim().toLowerCase();
      return n == 'test folder' || n == 'test_folder';
    });
  }

  Future<void> _reloadHfCredentials(SharedPreferences prefs) async {
    if (_hfToken.isEmpty) {
      final restoredTok = await _readSecretWithMigration(prefs, 'hf_token');
      if (restoredTok.isNotEmpty) _hfToken = restoredTok;
    }
    final savedRepo = (prefs.getString('hf_repo_id') ?? '').trim();
    if (isLegacyDummyRepo(savedRepo)) {
      await _purgeLegacyDummyStorage(prefs);
      _repoId = '';
    } else if (savedRepo.isNotEmpty) {
      _repoId = savedRepo;
    } else if (isLegacyDummyRepo(_repoId)) {
      _repoId = '';
    }
    final savedPc = (prefs.getString('pc_repo_id') ?? '').trim();
    if (savedPc.isNotEmpty) _pcRepoIdStore = savedPc;
    final savedVault = (prefs.getString('vault_repo_id') ??
            prefs.getString('hf_vault_repo_id') ??
            '')
        .trim();
    if (savedVault.isNotEmpty) _vaultRepoId = savedVault;
    final savedSharing = (prefs.getString('hf_sharing_repo_id') ?? '').trim();
    if (savedSharing.isNotEmpty) _sharingRepoId = savedSharing;
    if (_hfToken.isNotEmpty) {
      _isConnected = true;
    } else {
      _isConnected = false;
      _repoId = '';
      _pcRepoIdStore = '';
      _vaultRepoId = '';
      _sharingRepoId = '';
    }
  }

  Future<void> _loadOfflineAndCachedFiles(SharedPreferences prefs) async {
    try {
      final pendingRaw = prefs.getString(_offlinePendingPrefsKey);
      if (pendingRaw != null && pendingRaw.isNotEmpty) {
        final decoded = jsonDecode(pendingRaw) as List<dynamic>;
        _offlinePendingFiles = decoded
            .whereType<Map>()
            .map((e) => CloudFile.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      }
    } catch (_) {}

    if (_allFiles.isEmpty && _hfToken.trim().isNotEmpty) {
      try {
        List<CloudFile> cachedRaw = _repoId.isNotEmpty
            ? await CloudIndexDbService.instance.loadAllForRepo(_repoId)
            : const [];
        // One-time migration from legacy SharedPreferences JSON blob -> SQLite
        if (cachedRaw.isEmpty) {
          final cacheRaw = prefs.getString(_cloudCachePrefsKey);
          if (cacheRaw != null && cacheRaw.isNotEmpty) {
            final decoded = jsonDecode(cacheRaw) as List<dynamic>;
            cachedRaw = decoded
                .whereType<Map>()
                .map((e) => CloudFile.fromJson(Map<String, dynamic>.from(e)))
                .toList();
            if (cachedRaw.isNotEmpty && _repoId.isNotEmpty) {
              unawaited(CloudIndexDbService.instance
                  .saveSnapshot(repoId: _repoId, files: cachedRaw));
              unawaited(prefs.remove(_cloudCachePrefsKey));
            }
          }
        }
        if (cachedRaw.isNotEmpty) {
          cachedRaw = cachedRaw
              .where((f) =>
                  !HfService.isInternalSystemPath(f.path) &&
                  !f.id.startsWith('demo_') &&
                  !f.downloadUrl
                      .toLowerCase()
                      .contains('/datasets/im222/cloudex/'))
              .toList();
          final legacyMap = <String, String>{};
          final cached = cachedRaw.map((f) {
            final canonicalId =
                f.path.isNotEmpty ? (f.isVault ? 'v:${f.path}' : f.path) : f.id;
            if (f.id.isNotEmpty && f.id != canonicalId) {
              legacyMap[f.id] = canonicalId;
              return f.copyWith(id: canonicalId, gitOid: f.gitOid ?? f.id);
            }
            return f;
          }).toList();
          final recentRaw = prefs.getString('cdx_recent_uploads_v1');
          if (recentRaw != null && recentRaw.isNotEmpty) {
            try {
              final rList = jsonDecode(recentRaw);
              if (rList is List) {
                final now = DateTime.now();
                for (final item in rList) {
                  if (item is! Map) continue;
                  final fMap = item['file'];
                  final tsMs = (item['uploadedAtMs'] as num?)?.toInt() ?? 0;
                  if (fMap is! Map || tsMs <= 0) continue;
                  final uploadedAt = DateTime.fromMillisecondsSinceEpoch(tsMs);
                  if (now.difference(uploadedAt).inSeconds > 900) continue;
                  final cf =
                      CloudFile.fromJson(Map<String, dynamic>.from(fMap));
                  _recentlyUploadedFiles[cf.path] = (
                    file: cf,
                    uploadedAt: uploadedAt,
                  );
                }
              }
            } catch (_) {}
          }
          await CloudOpQueue.instance.ensureLoaded();
          if (cached.isNotEmpty ||
              _offlinePendingFiles.isNotEmpty ||
              _recentlyUploadedFiles.isNotEmpty) {
            final seenPaths = <String>{};
            final merged = <CloudFile>[];
            for (final f in [
              ..._recentlyUploadedFiles.values.map((e) => e.file),
              ..._offlinePendingFiles,
              ...cached,
            ]) {
              if (seenPaths.add(f.path)) merged.add(f);
            }
            CloudOpQueue.instance.applyOverlay(merged);
            _allFiles = merged;
            _migrateLegacyIdsInMemory(merged,
                legacyMap: legacyMap, prefs: prefs);
            notifyListeners();
          }
          if (_hfToken.isNotEmpty && CloudOpQueue.instance.pendingCount > 0) {
            unawaited(CloudOpQueue.instance.drain(token: _hfToken));
          }
        }
      } catch (_) {}
    }
  }

  Future<void> _saveOfflinePendingFiles() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _offlinePendingPrefsKey,
        jsonEncode(_offlinePendingFiles.map((f) => f.toJson()).toList()),
      );
    } catch (_) {}
  }

  Future<void> _saveCloudFilesCache(List<CloudFile> files) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_repoId.isNotEmpty) {
        await CloudIndexDbService.instance
            .saveSnapshot(repoId: _repoId, files: files);
      }
      // Remove legacy bloated SharedPreferences JSON cache to prevent Android OOM
      if (prefs.containsKey(_cloudCachePrefsKey)) {
        await prefs.remove(_cloudCachePrefsKey);
      }
      final now = DateTime.now();
      final recentPayload = _recentlyUploadedFiles.values
          .where((e) => now.difference(e.uploadedAt).inSeconds <= 900)
          .map((e) => {
                'file': e.file.toJson(),
                'uploadedAtMs': e.uploadedAt.millisecondsSinceEpoch,
              })
          .toList();
      await prefs.setString('cdx_recent_uploads_v1', jsonEncode(recentPayload));
    } catch (_) {}
  }

  String _encodeHfResolvePath(String path) =>
      path.split('/').map(Uri.encodeComponent).join('/');

  Future<void> _syncOfflinePendingFiles() async {
    if (kIsWeb ||
        !_isConnected ||
        _hfToken.isEmpty ||
        _offlinePendingFiles.isEmpty) {
      return;
    }
    final pendingCopy = List<CloudFile>.from(_offlinePendingFiles);
    for (final item in pendingCopy) {
      if (!item.downloadUrl.startsWith('file://')) continue;
      final localFile = File(Uri.parse(item.downloadUrl).toFilePath());
      if (!await localFile.exists()) continue;
      try {
        final targetRepo = item.isVault ? vaultRepoId : _repoId;
        if (targetRepo.isEmpty) continue;
        final ok = await HfService.uploadFile(
          repoId: targetRepo,
          token: _hfToken,
          file: localFile,
          targetPath: item.path,
          commitMessage: 'Sync cloud storage',
        );
        if (ok) {
          _offlinePendingFiles.removeWhere((p) => p.id == item.id);
          await _saveOfflinePendingFiles();
          try {
            await localFile.delete();
          } catch (_) {}
        }
      } catch (_) {}
    }
  }

  Future<String> _readSecretWithMigration(
    SharedPreferences prefs,
    String key,
  ) async {
    try {
      final secureValue = await _secureStorage.read(key: key);
      if (secureValue != null) return secureValue;
      final legacyValue = prefs.getString(key);
      if (legacyValue == null || legacyValue.isEmpty) return '';
      await _secureStorage.write(key: key, value: legacyValue);
      await prefs.remove(key);
      return legacyValue;
    } catch (error) {
      // Preserve the legacy preference for a later retry, but do not load it as
      // an active credential when it could not be migrated securely.
      debugPrint('Secure storage migration for $key failed: $error');
      return '';
    }
  }

  String _generateStableMediaId(String prefix, String path) {
    final ts = DateTime.now().millisecondsSinceEpoch;
    final hash = path.hashCode.toUnsigned(32).toRadixString(16);
    return '${prefix}_${ts}_$hash';
  }

  Future<void> _loadMediaMetadataCache(List<CloudFile> files) async {
    final prefs = await SharedPreferences.getInstance();
    final metaJson = prefs.getString('media_meta_cache');
    Map<String, dynamic> cache = {};
    if (metaJson != null) {
      try {
        cache = Map<String, dynamic>.from(jsonDecode(metaJson) as Map);
      } catch (_) {}
    }

    // Delta-only remote metadata hydration: skip JSON files whose mediaId is
    // already cached locally so slow/mobile networks don't re-download dozens
    // of metadata JSONs on every refresh!
    final remoteRecordsByPath = <String, MediaMetadataRecord>{};
    if (_isConnected && _repoId.isNotEmpty) {
      try {
        final cachedMediaIds = <String>{};
        cache.forEach((_, v) {
          if (v is Map) {
            final mid = v['mediaId']?.toString() ?? '';
            if (mid.isNotEmpty) cachedMediaIds.add(mid);
          }
        });
        final metaPaths = await HfService.fetchMediaMetadataPaths(
          repoId: _repoId,
          token: _hfToken,
        );
        final missingMetaPaths = metaPaths.where((mp) {
          final fileName = mp.split('/').last;
          final idStem = fileName.endsWith('.json')
              ? fileName.substring(0, fileName.length - 5)
              : fileName;
          return !cachedMediaIds.contains(idStem);
        }).toList();

        // Fetch only newly-added metadata JSONs with bounded concurrency (6 at a time)
        for (int i = 0; i < missingMetaPaths.length; i += 6) {
          final batch = missingMetaPaths.skip(i).take(6).toList();
          final results = await Future.wait(
            batch.map((mp) async {
              final raw = await HfService.readTextFile(
                repoId: _repoId,
                token: _hfToken,
                path: mp,
              );
              if (raw == null || raw.isEmpty) return null;
              try {
                return MediaMetadataRecord.fromJson(
                    jsonDecode(raw) as Map<String, dynamic>);
              } catch (_) {
                return null;
              }
            }),
          );
          for (final rec in results) {
            if (rec != null && rec.storagePath.isNotEmpty) {
              remoteRecordsByPath[rec.storagePath] = rec;
              final durSec =
                  rec.durationMs > 0 ? (rec.durationMs / 1000).round() : null;
              final remoteThumbUrl = rec.thumbnailPath.isNotEmpty
                  ? 'https://huggingface.co/datasets/$_repoId/resolve/main/${_encodeHfResolvePath(rec.thumbnailPath)}'
                  : null;
              final existing =
                  cache[rec.storagePath] as Map<String, dynamic>? ?? {};
              cache[rec.storagePath] = {
                ...existing,
                'mediaId': rec.mediaId,
                'durationMs': rec.durationMs > 0
                    ? rec.durationMs
                    : existing['durationMs'],
                'duration': durSec ?? existing['duration'],
                'width': rec.width > 0 ? rec.width : existing['width'],
                'height': rec.height > 0 ? rec.height : existing['height'],
                'aspectRatio': rec.aspectRatio > 0
                    ? rec.aspectRatio
                    : existing['aspectRatio'],
                'revision': rec.revision,
                'thumbnailUrl': remoteThumbUrl ?? existing['thumbnailUrl'],
                if (rec.sourceDevice.isNotEmpty)
                  'sourceDevice': rec.sourceDevice,
              };
            }
          }
        }
        await prefs.setString('media_meta_cache', jsonEncode(cache));
      } catch (_) {}
    }

    for (int i = 0; i < files.length; i++) {
      final f = files[i];
      final remoteRec = remoteRecordsByPath[f.path];
      final cachedItem = cache[f.path] as Map<String, dynamic>?;
      if (remoteRec == null && cachedItem == null) continue;

      final durMs = remoteRec != null && remoteRec.durationMs > 0
          ? remoteRec.durationMs
          : (cachedItem?['durationMs'] as num?)?.toInt();
      final durSec = durMs != null && durMs > 0
          ? (durMs / 1000).round().clamp(1, 864000)
          : (cachedItem?['duration'] as num?)?.toInt();
      final remoteThumb = (remoteRec != null &&
              remoteRec.thumbnailPath.isNotEmpty)
          ? 'https://huggingface.co/datasets/$_repoId/resolve/main/${_encodeHfResolvePath(remoteRec.thumbnailPath)}'
          : null;
      final resolvedSource =
          (remoteRec != null && remoteRec.sourceDevice.isNotEmpty)
              ? remoteRec.sourceDevice
              : (cachedItem?['sourceDevice'] as String? ?? '');

      files[i] = f.copyWith(
        mediaId: remoteRec?.mediaId ??
            cachedItem?['mediaId'] as String? ??
            f.mediaId,
        durationMs: durMs ?? f.durationMs,
        duration: durSec ?? f.duration,
        width: (remoteRec != null && remoteRec.width > 0)
            ? remoteRec.width
            : (cachedItem?['width'] as num?)?.toInt() ?? f.width,
        height: (remoteRec != null && remoteRec.height > 0)
            ? remoteRec.height
            : (cachedItem?['height'] as num?)?.toInt() ?? f.height,
        aspectRatio: (remoteRec != null && remoteRec.aspectRatio > 0)
            ? remoteRec.aspectRatio
            : (cachedItem?['aspectRatio'] as num?)?.toDouble() ?? f.aspectRatio,
        mediaRevision: remoteRec?.revision ??
            (cachedItem?['revision'] as num?)?.toInt() ??
            f.mediaRevision,
        thumbnailUrl: remoteThumb ??
            cachedItem?['thumbnailUrl'] as String? ??
            f.thumbnailUrl,
        sourceDevice:
            resolvedSource.isNotEmpty ? resolvedSource : f.sourceDevice,
        aiSummary: cachedItem?['aiSummary'] as String?,
        aiDescription: cachedItem?['aiDescription'] as String?,
        aiTags: (cachedItem?['aiTags'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .toList(),
        extractedText: cachedItem?['extractedText'] as String?,
      );
    }
  }

  Future<void> saveMediaMeta(
    String path, {
    int? duration,
    String? thumbnailUrl,
    String? sourceDevice,
    String? aiSummary,
    String? aiDescription,
    List<String>? aiTags,
    String? extractedText,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final metaJson = prefs.getString('media_meta_cache');
    Map<String, dynamic> cache = {};
    if (metaJson != null) {
      try {
        cache = jsonDecode(metaJson);
      } catch (_) {}
    }
    final existing = cache[path] as Map<String, dynamic>? ?? {};
    cache[path] = {
      'duration': duration ?? existing['duration'],
      'thumbnailUrl': thumbnailUrl ?? existing['thumbnailUrl'],
      'sourceDevice': (sourceDevice != null && sourceDevice.isNotEmpty)
          ? sourceDevice
          : existing['sourceDevice'],
      'aiSummary': aiSummary ?? existing['aiSummary'],
      'aiDescription': aiDescription ?? existing['aiDescription'],
      'aiTags': aiTags ?? existing['aiTags'],
      'extractedText': extractedText ?? existing['extractedText'],
    };
    await prefs.setString('media_meta_cache', jsonEncode(cache));

    // Update in-memory files
    for (int i = 0; i < _allFiles.length; i++) {
      if (_allFiles[i].path == path) {
        _allFiles[i] = _allFiles[i].copyWith(
          duration: duration ?? _allFiles[i].duration,
          thumbnailUrl: thumbnailUrl ?? _allFiles[i].thumbnailUrl,
          sourceDevice: (sourceDevice != null && sourceDevice.isNotEmpty)
              ? sourceDevice
              : _allFiles[i].sourceDevice,
          aiSummary: aiSummary ?? _allFiles[i].aiSummary,
          aiDescription: aiDescription ?? _allFiles[i].aiDescription,
          aiTags: aiTags ?? _allFiles[i].aiTags,
          extractedText: extractedText ?? _allFiles[i].extractedText,
        );
        break;
      }
    }
    notifyListeners();
  }

  /// Clears only stale Hugging Face storage caches (media cache, thumbnails,
  /// metadata cache, trash index) while preserving auth, settings, and local files.
  Future<void> resetStaleStorageCaches() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('media_meta_cache');
    await prefs.remove('saved_trash_files_v1');
    _trashFiles = [];
    await MediaCacheService().clearCache();
    await VideoMetadataService().clearCache();
  }

  Future<void> _pruneStaleStorageRecords(Set<String> remotePaths) async {
    _trashFiles.removeWhere((t) => !remotePaths.contains(t.path));
    final prefs = await SharedPreferences.getInstance();
    final metaJson = prefs.getString('media_meta_cache');
    if (metaJson == null) return;
    try {
      final Map<String, dynamic> cache = jsonDecode(metaJson);
      final before = cache.length;
      cache.removeWhere((path, _) => !remotePaths.contains(path));
      if (cache.length != before) {
        await prefs.setString('media_meta_cache', jsonEncode(cache));
      }
    } catch (_) {}
  }

  Future<void> _migrateMediaMetaPath(String oldPath, String newPath) async {
    if (oldPath == newPath) return;
    final prefs = await SharedPreferences.getInstance();
    final metaJson = prefs.getString('media_meta_cache');
    if (metaJson == null) return;
    try {
      final Map<String, dynamic> cache = jsonDecode(metaJson);
      if (cache.containsKey(oldPath)) {
        cache[newPath] = cache.remove(oldPath);
        await prefs.setString('media_meta_cache', jsonEncode(cache));
      }
    } catch (_) {}
  }

  Future<void> _refreshMovedThumbnail(CloudFile file, String newPath,
      {String? targetRepo}) async {
    final repo = targetRepo ?? _repoId;
    if (!file.isImage || repo.isEmpty) return;
    final index = _allFiles.indexWhere((item) => item.path == newPath);
    if (index < 0) return;
    final url =
        'https://huggingface.co/datasets/$repo/resolve/main/${_encodeHfResolvePath(newPath)}';
    _allFiles[index] = _allFiles[index].copyWith(thumbnailUrl: url);
    notifyListeners();
    unawaited(_saveCloudFilesCache(_allFiles));
  }

  /// Persists structured media metadata JSON to Hugging Face and local cache.
  Future<bool> saveStructuredMediaMetadata(MediaMetadataRecord record) async {
    final targetMetaPath = record.metadataPath.isNotEmpty
        ? record.metadataPath
        : 'Photos/Metadata/${record.mediaId}.json';
    final durationSeconds = record.durationMs > 0
        ? (record.durationMs / 1000).round().clamp(1, 864000)
        : null;
    final remoteThumbUrl = (record.thumbnailPath.isNotEmpty &&
            _repoId.isNotEmpty)
        ? (record.thumbnailPath.startsWith('http')
            ? record.thumbnailPath
            : 'https://huggingface.co/datasets/$_repoId/resolve/main/${_encodeHfResolvePath(record.thumbnailPath)}')
        : null;
    await saveMediaMeta(
      record.storagePath,
      duration: durationSeconds,
      thumbnailUrl: remoteThumbUrl,
      sourceDevice: record.sourceDevice,
    );
    try {
      final prefs = await SharedPreferences.getInstance();
      final metaJson = prefs.getString('media_meta_cache');
      final cache = metaJson != null
          ? Map<String, dynamic>.from(jsonDecode(metaJson) as Map)
          : <String, dynamic>{};
      final existing = cache[record.storagePath] as Map<String, dynamic>? ?? {};
      cache[record.storagePath] = {
        ...existing,
        'mediaId': record.mediaId,
        'durationMs': record.durationMs,
        'duration': durationSeconds ?? existing['duration'],
        'width': record.width,
        'height': record.height,
        'aspectRatio': record.aspectRatio,
        'revision': record.revision,
        'thumbnailUrl': remoteThumbUrl ?? existing['thumbnailUrl'],
        if (record.sourceDevice.isNotEmpty) 'sourceDevice': record.sourceDevice,
      };
      await prefs.setString('media_meta_cache', jsonEncode(cache));
    } catch (_) {}

    if (!_isConnected || _hfToken.isEmpty || _repoId.isEmpty) return false;
    return HfService.uploadTextContent(
      repoId: _repoId,
      token: _hfToken,
      targetPath: targetMetaPath,
      content: const JsonEncoder.withIndent('  ').convert(record.toJson()),
      commitMessage: 'Save media metadata ${record.mediaId}',
    );
  }

  /// AI Semantic Search over cloud files
  Future<List<CloudFile>> searchFilesWithAi(String query) async {
    if (query.trim().isEmpty) return filteredFiles;
    return await intelligenceService.semanticSearch(
      query: query,
      availableFiles: _allFiles,
    );
  }

  /// AI Storage Analysis
  AIStorageAnalysisResult getStorageAiAnalysis() {
    return intelligenceService.analyzeStorageIntelligence(files: _allFiles);
  }

  void setCategory(FileCategory cat) {
    _selectedCategory = cat;
    _activeSpace = AppSpace.none;
    notifyListeners();
  }

  void setActiveSpace(AppSpace space) {
    _activeSpace = space;
    notifyListeners();
  }

  void setSearchQuery(String q) {
    _searchQuery = q;
    notifyListeners();
  }

  final LocalAuthentication _localAuth = LocalAuthentication();

  Future<bool> unlockVault(String pin) async {
    if (!hasVaultPin || pin.length != 6) return false;
    final verified = await VaultCryptoService.verifyPinAndUnlock(pin);
    if (verified) {
      await _clearVaultPinFailures();
      _isVaultUnlocked = true;
      notifyListeners();
      return true;
    }
    return false;
  }

  Future<void> recordVaultPinFailure() async {
    if (vaultLockoutSeconds > 0) return;
    _vaultLockoutUntil = null;
    _vaultFailedAttempts++;
    if (_vaultFailedAttempts >= 5) {
      _vaultFailedAttempts = 0;
      _vaultLockoutUntil = DateTime.now().add(const Duration(seconds: 30));
    }
    final prefs = await SharedPreferences.getInstance();
    if (_vaultLockoutUntil != null) {
      await prefs.setInt(
        'vault_lockout_until',
        _vaultLockoutUntil!.millisecondsSinceEpoch,
      );
      await prefs.remove('vault_failed_attempts');
    } else {
      await prefs.setInt('vault_failed_attempts', _vaultFailedAttempts);
    }
  }

  Future<void> _clearVaultPinFailures() async {
    _vaultFailedAttempts = 0;
    _vaultLockoutUntil = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('vault_failed_attempts');
    await prefs.remove('vault_lockout_until');
  }

  Future<bool> canUseBiometrics() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!(prefs.getBool('pref_biometric_vault') ?? true)) return false;
      final bool canAuthenticateWithBiometrics =
          await _localAuth.canCheckBiometrics;
      final bool canAuthenticate =
          canAuthenticateWithBiometrics || await _localAuth.isDeviceSupported();
      if (!canAuthenticate) return false;
      final biometrics = await _localAuth.getAvailableBiometrics();
      return biometrics.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<bool> unlockVaultWithBiometrics({bool biometricOnly = false}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!(prefs.getBool('pref_biometric_vault') ?? true)) return false;
      final bool canAuthenticateWithBiometrics =
          await _localAuth.canCheckBiometrics;
      final bool canAuthenticate =
          canAuthenticateWithBiometrics || await _localAuth.isDeviceSupported();

      if (!canAuthenticate) return false;

      final bool didAuthenticate = await _localAuth.authenticate(
        localizedReason: 'Verify your identity to unlock Private Vault',
        options: AuthenticationOptions(
          stickyAuth: false,
          biometricOnly: biometricOnly,
          sensitiveTransaction: false,
          useErrorDialogs: false,
        ),
      );

      if (didAuthenticate) {
        await VaultCryptoService.unlockWithBiometrics();
        await _clearVaultPinFailures();
        _isVaultUnlocked = true;
        notifyListeners();
        return true;
      }
    } catch (e) {
      debugPrint('Biometric auth error: $e');
    }
    return false;
  }

  void lockVault() {
    _isVaultUnlocked = false;
    VaultCryptoService.clearSessionKey();
    VaultCryptoService.clearDecryptedTempCache();
    notifyListeners();
  }

  Future<bool> updateVaultPin(String oldPin, String newPin) async {
    if (!hasVaultPin || newPin.length != 6) {
      return false;
    }
    final validOld = await VaultCryptoService.verifyPinAndUnlock(oldPin);
    if (!validOld) return false;

    await VaultCryptoService.setPin(newPin);
    _hasVaultPinConfigured = true;
    try {
      await _secureStorage.delete(key: 'vault_pin');
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('vault_pin');
      await prefs.setBool('has_vault_pin_configured_v2', true);
    } catch (error) {
      debugPrint('Could not remove legacy Vault PIN: $error');
    }
    notifyListeners();
    return true;
  }

  Future<void> setInitialVaultPin(String pin) async {
    if (hasVaultPin || pin.length != 6) {
      throw StateError('A six-digit Vault PIN is required.');
    }
    await VaultCryptoService.setPin(pin);
    _hasVaultPinConfigured = true;
    _isVaultUnlocked = true;
    try {
      await _secureStorage.delete(key: 'vault_pin');
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('vault_pin');
      await prefs.setBool('has_vault_pin_configured_v2', true);
    } catch (error) {
      debugPrint('Could not remove legacy Vault PIN: $error');
    }
    notifyListeners();
  }

  Future<void> connectHuggingFace(String token, String repo) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final cleanToken = token.trim();
      var cleanRepo = repo.trim();
      if (cleanRepo.isEmpty || cleanRepo == 'Im222/CloudeX') {
        await provisionThreeRandomDatasets(cleanToken);
        return;
      }
      await HfService.validateToken(cleanToken);

      // Even when a custom phone repo was provided, auto-discover missing PC & Private Vault
      // datasets on the same HF account so all 3 datasets populate automatically!
      if (_vaultRepoId.trim().isEmpty || _pcRepoIdStore.trim().isEmpty) {
        try {
          final discovered = await HfService.ensureThreeRandomDatasets(
            token: cleanToken,
            createMissing: false,
          );
          final dPc = (discovered['pcRepoId'] ?? '').trim();
          final dVault = (discovered['vaultRepoId'] ?? '').trim();
          final prefs0 = await SharedPreferences.getInstance();
          if (_pcRepoIdStore.trim().isEmpty &&
              dPc.isNotEmpty &&
              dPc != cleanRepo) {
            _pcRepoIdStore = dPc;
            await prefs0.setString('pc_repo_id', dPc);
          }
          if (_vaultRepoId.trim().isEmpty &&
              dVault.isNotEmpty &&
              dVault != cleanRepo) {
            _vaultRepoId = dVault;
            await prefs0.setString('vault_repo_id', dVault);
            await prefs0.setString('hf_vault_repo_id', dVault);
          }
        } catch (_) {}
      }

      await _secureStorage.write(key: 'hf_token', value: cleanToken);
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('hf_token');
      await prefs.setString('hf_repo_id', cleanRepo);
      _hfToken = cleanToken;
      _repoId = cleanRepo;
      _isConnected = true;

      final vaultOk = await BackendGatewayService.instance.syncPcVaultKey(
        hfToken: cleanToken,
        phoneRepoId: _repoId,
        pcRepoId: _pcRepoIdStore,
        vaultRepoId: _vaultRepoId,
      );
      if (vaultOk) _pcVaultSyncedThisSession = true;
      if (AccountService.instance.account.isSignedIn) {
        unawaited(BackendGatewayService.instance
            .firestoreUpsertUserProfile(AccountService.instance.account));
      }

      await refreshFiles(force: true);
    } catch (e) {
      _errorMessage = e.toString();
      _isConnected = false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Auto-creates (or auto-discovers on reinstall) 3 opaque random-named HF datasets:
  /// 1) Phone Storage (Public)
  /// 2) PC Cloud Disk (Public)
  /// 3) Private Vault (Private)
  Future<Map<String, String>> provisionThreeRandomDatasets([
    String? tokenOverride,
  ]) async {
    final token = (tokenOverride ?? _hfToken).trim();
    if (token.isEmpty) {
      throw Exception('Hugging Face API key is required.');
    }

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final result = await HfService.ensureThreeRandomDatasets(token: token);
      final phoneId = result['phoneRepoId'] ?? '';
      final pcId = result['pcRepoId'] ?? '';
      final vaultId = result['vaultRepoId'] ?? '';

      await _secureStorage.write(key: 'hf_token', value: token);
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('hf_token');
      if (phoneId.isNotEmpty) await prefs.setString('hf_repo_id', phoneId);
      if (pcId.isNotEmpty) await prefs.setString('pc_repo_id', pcId);
      if (vaultId.isNotEmpty) await prefs.setString('vault_repo_id', vaultId);

      _hfToken = token;
      if (phoneId.isNotEmpty) _repoId = phoneId;
      if (pcId.isNotEmpty) _pcRepoIdStore = pcId;
      if (vaultId.isNotEmpty) _vaultRepoId = vaultId;
      _isConnected = true;

      final vaultOk = await BackendGatewayService.instance.syncPcVaultKey(
        hfToken: token,
        phoneRepoId: _repoId,
        pcRepoId: _pcRepoIdStore,
        vaultRepoId: _vaultRepoId,
      );
      if (vaultOk) _pcVaultSyncedThisSession = true;
      if (AccountService.instance.account.isSignedIn) {
        unawaited(BackendGatewayService.instance
            .firestoreUpsertUserProfile(AccountService.instance.account));
      }

      await refreshFiles(force: true);
      return result;
    } catch (e) {
      _errorMessage = e.toString();
      rethrow;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  static const String _pcDevicesControlPath = '.pc_devices.json';

  /// Reads all PCs connected to this account from the Private Vault dataset.
  Future<List<Map<String, dynamic>>> fetchConnectedPcs() async {
    final controlRepo = _vaultRepoId.isNotEmpty ? _vaultRepoId : _repoId;
    if (controlRepo.isEmpty || _hfToken.isEmpty) return const [];
    try {
      final raw = await HfService.readTextFile(
        repoId: controlRepo,
        token: _hfToken,
        path: _pcDevicesControlPath,
        bypassCache: true,
      );
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is Map && decoded['devices'] is List) {
        final now = DateTime.now();
        final rawList = (decoded['devices'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        // Auto-prune stale "uninstall" entries older than 2 minutes so manually
        // uninstalled PCs never stay stuck on "Uninstalling..." forever.
        final cleaned = rawList.where((d) {
          if (d['status']?.toString() != 'uninstall') return true;
          final rev = DateTime.tryParse(d['revokedAt']?.toString() ?? '');
          if (rev == null) return false;
          return now.difference(rev).inSeconds < 120;
        }).toList();
        if (cleaned.length != rawList.length) {
          unawaited(_writePcDevicesList(controlRepo, cleaned));
        }
        return cleaned;
      }
    } catch (_) {}
    return const [];
  }

  /// Sends a remote uninstall signal via both Cloudflare Edge heartbeat (<3.5s)
  /// and `.pc_devices.json` so the PC unmounts X:\ and removes local credentials immediately.
  Future<bool> revokePcDevice(String deviceId) async {
    final controlRepo = _vaultRepoId.isNotEmpty ? _vaultRepoId : _repoId;
    if (controlRepo.isEmpty || _hfToken.isEmpty) return false;
    final edgeFuture = BackendGatewayService.instance
        .revokePcDeviceEdge(deviceId: deviceId)
        .catchError((_) => false);
    try {
      final devices = await fetchConnectedPcs();
      bool found = false;
      for (int i = 0; i < devices.length; i++) {
        if (devices[i]['deviceId'] == deviceId) {
          devices[i] = {
            ...devices[i],
            'status': 'uninstall',
            'revokedAt': DateTime.now().toIso8601String(),
          };
          found = true;
        }
      }
      if (!found) {
        devices.add({
          'deviceId': deviceId,
          'status': 'uninstall',
          'revokedAt': DateTime.now().toIso8601String(),
        });
      }
      final results = await Future.wait<bool>([
        _writePcDevicesList(controlRepo, devices),
        edgeFuture,
      ]);
      return results[0] || results[1];
    } catch (_) {
      return await edgeFuture;
    }
  }

  Future<bool> _writePcDevicesList(
      String controlRepo, List<Map<String, dynamic>> devices) async {
    final payload = const JsonEncoder.withIndent('  ').convert({
      'version': 1,
      'updatedAt': DateTime.now().toIso8601String(),
      'devices': devices,
    });
    return HfService.uploadTextContent(
      repoId: controlRepo,
      token: _hfToken,
      targetPath: _pcDevicesControlPath,
      content: payload,
      commitMessage: 'Update connected PC devices',
    );
  }

  /// Permanently removes a PC device entry from `.pc_devices.json` (used when
  /// user manually uninstalled on PC or wants to clear a stuck "Uninstalling..." row).
  Future<bool> removePcDevice(String deviceId) async {
    final controlRepo = _vaultRepoId.isNotEmpty ? _vaultRepoId : _repoId;
    if (controlRepo.isEmpty || _hfToken.isEmpty) return false;
    try {
      final devices = await fetchConnectedPcs();
      devices.removeWhere((d) => d['deviceId']?.toString() == deviceId);
      return await _writePcDevicesList(controlRepo, devices);
    } catch (_) {
      return false;
    }
  }

  Future<void> disconnectHuggingFace() async {
    try {
      await _secureStorage.delete(key: 'hf_token');
      final prefs = await SharedPreferences.getInstance();
      for (final k in const [
        'hf_token',
        'hf_repo_id',
        'pc_repo_id',
        'vault_repo_id',
        'hf_vault_repo_id',
        'hf_sharing_repo_id',
        _cloudCachePrefsKey,
        'cdx_recent_uploads_v1',
        'saved_gallery_folders_v1',
        'saved_media_albums_v1',
        'saved_trash_files_v1',
        'media_meta_cache',
      ]) {
        await prefs.remove(k);
      }
      _hfToken = '';
      _repoId = '';
      _pcRepoIdStore = '';
      _vaultRepoId = '';
      _sharingRepoId = '';
      _allFiles = [];
      _folders = [];
      _albums = [];
      _mediaAlbums.clear();
      _trashFiles = [];
      _recentlyUploadedFiles.clear();
      _isConnected = false;
      _errorMessage = null;
    } catch (error) {
      _errorMessage = 'Could not securely remove the saved account token.';
      debugPrint('Secure token removal failed: $error');
    }
    notifyListeners();
  }

  Future<void> setHfToken(String token) async {
    _hfToken = token.trim();
    if (_hfToken.isEmpty) {
      await _secureStorage.delete(key: 'hf_token');
      _isConnected = false;
      _pcVaultSyncedThisSession = false;
    } else {
      await _secureStorage.write(key: 'hf_token', value: _hfToken);
      _isConnected = true;
      if (AccountService.instance.account.isSignedIn) {
        final vaultOk = await BackendGatewayService.instance.syncPcVaultKey(
          hfToken: _hfToken,
          phoneRepoId: _repoId,
          pcRepoId: _pcRepoIdStore,
          vaultRepoId: _vaultRepoId,
        );
        if (vaultOk) _pcVaultSyncedThisSession = true;
      }
    }
    notifyListeners();
  }

  Future<void> setVaultRepoId(String newRepo) async {
    _vaultRepoId = newRepo.trim();
    final prefs = await SharedPreferences.getInstance();
    if (_vaultRepoId.isEmpty) {
      await prefs.remove('vault_repo_id');
      await prefs.remove('hf_vault_repo_id');
    } else {
      await prefs.setString('vault_repo_id', _vaultRepoId);
      await prefs.setString('hf_vault_repo_id', _vaultRepoId);
    }
    if (AccountService.instance.account.isSignedIn) {
      unawaited(BackendGatewayService.instance
          .firestoreUpsertUserProfile(AccountService.instance.account));
    }
    notifyListeners();
    await refreshFiles();
  }

  Future<void> setSharingRepoId(String newRepo) async {
    _sharingRepoId = newRepo.trim();
    final prefs = await SharedPreferences.getInstance();
    if (_sharingRepoId.isEmpty) {
      await prefs.remove('hf_sharing_repo_id');
    } else {
      await prefs.setString('hf_sharing_repo_id', _sharingRepoId);
    }
    if (AccountService.instance.account.isSignedIn) {
      unawaited(BackendGatewayService.instance
          .firestoreUpsertUserProfile(AccountService.instance.account));
    }
    notifyListeners();
  }

  Future<void> refreshFiles({bool force = false}) async {
    final existing = _refreshInFlight;
    if (existing != null) {
      if (!force) return existing;
      try {
        await existing;
      } catch (_) {}
    }
    final fut = _refreshFilesInternal(bypassShaCheck: force).whenComplete(() {
      _refreshInFlight = null;
    });
    _refreshInFlight = fut;
    return fut;
  }

  Future<void> _refreshFilesInternal({bool bypassShaCheck = false}) async {
    final startEpoch = _mutationEpoch;
    final prefs = await SharedPreferences.getInstance();
    await _reloadHfCredentials(prefs);

    if (_hfToken.trim().isEmpty || (_repoId.isEmpty && _vaultRepoId.isEmpty)) {
      _allFiles = List<CloudFile>.from(_offlinePendingFiles);
      _isLoading = false;
      notifyListeners();
      return;
    }

    // Ultra-fast low-bandwidth HEAD SHA check (~400 bytes): if neither main nor
    // vault repo commit SHA changed and we already have cached files in memory
    // with no pending cloud ops, skip downloading the full tree & metadata!
    final bool hasVaultToCheck =
        (hasCustomVaultRepo || (_repoId.isEmpty && _vaultRepoId.isNotEmpty)) &&
            _hfToken.isNotEmpty;
    String? latestMainSha;
    String? latestVaultSha;
    if (!bypassShaCheck &&
        _allFiles.isNotEmpty &&
        CloudOpQueue.instance.pendingCount == 0 &&
        _recentlyUploadedFiles.isEmpty &&
        _offlinePendingFiles.isEmpty) {
      final shaResults = await Future.wait<String?>([
        _repoId.isNotEmpty
            ? HfService.fetchRepoHeadSha(repoId: _repoId, token: _hfToken)
            : Future.value(null),
        hasVaultToCheck
            ? HfService.fetchRepoHeadSha(repoId: vaultRepoId, token: _hfToken)
            : Future.value(null),
      ]);
      latestMainSha = shaResults[0];
      latestVaultSha = shaResults[1];
      final savedMainSha = prefs.getString('cdx_repo_sha_v2_$_repoId');
      final savedVaultSha = hasVaultToCheck
          ? prefs.getString('cdx_repo_sha_v2_$vaultRepoId')
          : null;
      final mainUnchanged = _repoId.isEmpty ||
          (latestMainSha != null && latestMainSha == savedMainSha);
      final vaultUnchanged = !hasVaultToCheck ||
          (latestVaultSha != null && latestVaultSha == savedVaultSha);
      if (mainUnchanged && vaultUnchanged) {
        if (_hfToken.isNotEmpty) _isConnected = true;
        _isLoading = false;
        notifyListeners();
        return;
      }
    }

    _isLoading = true;
    notifyListeners();

    // Instant <1s cross-device hydration: on a fresh phone where _allFiles is
    // empty, pull the single gzipped `index/catalog.json.gz` from the user's HF
    // dataset FIRST so Gallery renders immediately instead of waiting on full
    // tree scans or metadata JSONs!
    if (_allFiles.isEmpty && _repoId.isNotEmpty && _hfToken.trim().isNotEmpty) {
      try {
        final fastCatalog = await HfVirtualCatalogService.instance.fetchCatalog(
          repoId: _repoId,
          token: _hfToken,
        );
        if (fastCatalog != null && fastCatalog.isNotEmpty) {
          final fastActive = <CloudFile>[];
          final fastTrash = <CloudFile>[];
          for (final item in fastCatalog) {
            if (item.isDeleted) {
              if (item.daysRemainingInTrash > 0) fastTrash.add(item);
            } else {
              fastActive.add(item);
            }
          }
          if (fastActive.isNotEmpty) {
            _allFiles = fastActive;
            if (fastTrash.isNotEmpty && _trashFiles.isEmpty) {
              _trashFiles = fastTrash;
            }
            notifyListeners();
          }
        }
      } catch (_) {}
    }

    try {
      final activeList = <CloudFile>[];
      final seenActiveKeys = <String>{};
      final Map<String, int> generalFolderCounts = {};
      final Map<String, int> vaultFolderCounts = {};
      final allRemotePaths = <String>{};
      await _loadTrashFromPrefs();
      Set<String> cloudFavoriteKeys = <String>{};
      if (_repoId.isNotEmpty && _hfToken.trim().isNotEmpty) {
        try {
          final indexResults = await Future.wait<String?>([
            HfService.readTextFile(
              repoId: _repoId,
              token: _hfToken,
              path: _trashIndexCloudPath,
              bypassCache: true,
            ),
            HfService.readTextFile(
              repoId: _repoId,
              token: _hfToken,
              path: _favoritesIndexCloudPath,
              bypassCache: true,
            ),
          ]);
          final remoteTrashRaw = indexResults[0];
          if (remoteTrashRaw != null && remoteTrashRaw.isNotEmpty) {
            final remoteTrash =
                CloudIndexDbService.decodeTrashIndex(remoteTrashRaw);
            final existingKeys = _trashFiles
                .map((t) => '${t.isVault ? 'v' : 'g'}::${t.path}')
                .toSet();
            bool addedAny = false;
            for (final rt in remoteTrash) {
              final k = '${rt.isVault ? 'v' : 'g'}::${rt.path}';
              if (existingKeys.add(k)) {
                _trashFiles.add(rt);
                addedAny = true;
              }
            }
            if (addedAny) {
              await _saveTrashToPrefs(syncCloud: false);
            }
          }
          final remoteFavRaw = indexResults[1];
          if (remoteFavRaw != null && remoteFavRaw.isNotEmpty) {
            cloudFavoriteKeys =
                CloudIndexDbService.decodeFavoritesIndex(remoteFavRaw);
          }
        } catch (_) {}
      }
      Set<String> currentTrashKeys() =>
          _trashFiles.map((t) => '${t.isVault ? 'v' : 'g'}::${t.path}').toSet();
      final initialTrashKeys = currentTrashKeys();
      bool remoteTreeFetched = false;

      void addActiveDedup(CloudFile item) {
        final key = '${item.isVault ? 'v' : 'g'}::${item.path}';
        if (!seenActiveKeys.add(key)) return;
        activeList.add(item);
        if (item.folderName != null && item.folderName!.isNotEmpty) {
          final fn = item.folderName!;
          if (item.isVault) {
            vaultFolderCounts[fn] = (vaultFolderCounts[fn] ?? 0) + 1;
          } else {
            generalFolderCounts[fn] = (generalFolderCounts[fn] ?? 0) + 1;
          }
        }
      }

      if (_repoId.isNotEmpty) {
        // Check remote storage reset epoch so stale caches are purged automatically
        try {
          final manifestRaw = await HfService.readTextFile(
            repoId: _repoId,
            token: _hfToken,
            path: 'AppData/Metadata/storage_manifest.json',
          );
          if (manifestRaw != null && manifestRaw.isNotEmpty) {
            final manifest = jsonDecode(manifestRaw) as Map<String, dynamic>;
            final remoteEpoch = (manifest['resetEpoch'] as num?)?.toInt() ?? 0;
            final localEpoch = prefs.getInt('cloudex_storage_reset_epoch') ?? 0;
            if (remoteEpoch > localEpoch) {
              await resetStaleStorageCaches();
              await prefs.setInt('cloudex_storage_reset_epoch', remoteEpoch);
            }
          }
        } catch (_) {}

        List<CloudFile> files = const [];
        try {
          files = await HfService.fetchFiles(repoId: _repoId, token: _hfToken);
          remoteTreeFetched = true;
          final shaToSave = latestMainSha ??
              await HfService.fetchRepoHeadSha(
                  repoId: _repoId, token: _hfToken);
          if (shaToSave != null && shaToSave.isNotEmpty) {
            unawaited(prefs.setString('cdx_repo_sha_v2_$_repoId', shaToSave));
          }
        } catch (fetchErr) {
          _errorMessage = fetchErr.toString();
        }

        if (_hfToken.isNotEmpty) {
          _isConnected = true;
        }

        // Guard: Never wipe cached files if offline/transient 404 or tree fetch failed,
        // or if Hugging Face returns a suspiciously empty tree right after a commit!
        final hadExistingCloudFiles =
            _allFiles.where((f) => !f.isVault && !f.isDeleted).isNotEmpty;
        if (!remoteTreeFetched ||
            (files.isEmpty &&
                (hadExistingCloudFiles ||
                    _recentlyUploadedFiles.isNotEmpty ||
                    !_isConnected))) {
          return;
        }

        final remotePaths = files.map((f) => f.path).toSet();
        final now = DateTime.now();
        _recentlyUploadedFiles.removeWhere((path, entry) =>
            remotePaths.contains(path) ||
            now.difference(entry.uploadedAt).inSeconds > 900);
        allRemotePaths.addAll(remotePaths);
        allRemotePaths.addAll(_recentlyUploadedFiles.keys);
        allRemotePaths.addAll(_offlinePendingFiles.map((e) => e.path));

        for (var f in files) {
          final fKey = '${f.isVault ? 'v' : 'g'}::${f.path}';
          if (f.isDeleted ||
              f.path.startsWith('trash/') ||
              initialTrashKeys.contains(fKey)) {
            if (!_trashFiles
                .any((t) => t.path == f.path && t.isVault == f.isVault)) {
              _trashFiles
                  .add(f.copyWith(isDeleted: true, deletedAt: DateTime.now()));
            }
          } else {
            addActiveDedup(
              cloudFavoriteKeys.contains(fKey)
                  ? f.copyWith(isFavorite: true)
                  : f,
            );
          }
        }
      }

      // Do NOT block Gallery display on downloading hundreds of legacy
      // Photos/Metadata/*.json files on a fresh device login! Run metadata
      // hydration strictly in background after _allFiles is rendered.

      // If a dedicated Private Vault dataset is configured, fetch vault items from it
      if ((hasCustomVaultRepo ||
              (_repoId.isEmpty && _vaultRepoId.isNotEmpty)) &&
          _hfToken.isNotEmpty) {
        try {
          final vaultFiles =
              await HfService.fetchFiles(repoId: vaultRepoId, token: _hfToken);
          final vShaToSave = latestVaultSha ??
              await HfService.fetchRepoHeadSha(
                  repoId: vaultRepoId, token: _hfToken);
          if (vShaToSave != null && vShaToSave.isNotEmpty) {
            unawaited(prefs.setString('cdx_repo_sha_v2_$vaultRepoId', vShaToSave));
          }
          for (var vf in vaultFiles) {
            allRemotePaths.add(vf.path);
            final marked = vf.copyWith(
              isVault: true,
              id: vf.path.isNotEmpty ? 'v:${vf.path}' : vf.id,
            );
            final vKey = 'v::${marked.path}';
            if (!initialTrashKeys.contains(vKey)) {
              addActiveDedup(marked);
            }
          }
          _vaultDatasetError = null;
        } catch (ve) {
          _vaultDatasetError = ve.toString();
          debugPrint('Error fetching separate vault dataset: $ve');
        }
      }

      if (allRemotePaths.isNotEmpty) {
        await _pruneStaleStorageRecords(allRemotePaths);
      }

      // Preserve recently uploaded files & offline staged files so nothing vanishes
      for (final offline in _offlinePendingFiles) {
        final oKey = '${offline.isVault ? 'v' : 'g'}::${offline.path}';
        if (!initialTrashKeys.contains(oKey)) {
          addActiveDedup(offline);
        }
      }

      for (final entry in _recentlyUploadedFiles.values) {
        final rKey = '${entry.file.isVault ? 'v' : 'g'}::${entry.file.path}';
        if (!initialTrashKeys.contains(rKey)) {
          addActiveDedup(entry.file);
        }
      }

      // Keep each file's ORIGINAL date so moved/restored files never jump to "Today".
      try {
        final ledger = FileDateLedger.instance;
        await ledger.ensureLoaded();
        await ledger.mergeFromCloud(repoId: _repoId, token: _hfToken);
        ledger.applyTo(activeList);
        ledger.scheduleCloudUpload(repoId: _repoId, token: _hfToken);
      } catch (e) {
        debugPrint('[FileDateLedger] apply skipped: $e');
      }

      await CloudOpQueue.instance.ensureLoaded();
      CloudOpQueue.instance.applyOverlay(activeList);
      if (_hfToken.isNotEmpty && CloudOpQueue.instance.pendingCount > 0) {
        unawaited(CloudOpQueue.instance.drain(token: _hfToken));
      }

      // If user performed a move/delete/rename/upload while this network fetch was in flight,
      // preserve in-memory mutations instead of snapping back to stale remote data.
      if (_mutationEpoch != startEpoch) {
        return;
      }

      // Final dedup safety pass after CloudOpQueue overlay
      final dedupFinal = <CloudFile>[];
      final finalKeys = <String>{};
      for (final f in activeList) {
        final k = '${f.isVault ? 'v' : 'g'}::${f.path}';
        if (finalKeys.add(k)) dedupFinal.add(f);
      }

      _allFiles = dedupFinal;
      _migrateLegacyIdsInMemory(dedupFinal, prefs: prefs);
      await _saveCloudFilesCache(_allFiles);
      notifyListeners();

      // Persist compact gzipped `index/catalog.json.gz` right inside the user's
      // own HF dataset (100% HF self-contained, zero Cloudflare D1 dependency).
      if (_repoId.isNotEmpty && dedupFinal.isNotEmpty) {
        _scheduleVirtualCatalogSync();
      }

      // Lazy-load thumbnails on demand in GalleryScreen (no heavy startup
      // prewarmMissingThumbnails burst that lags/OOMs low-end phones).
      // Hydrate legacy media metadata silently in background without blocking UI.
      if (activeList.isNotEmpty) {
        unawaited(_loadMediaMetadataCache(activeList).then((_) {
          if (_allFiles.isNotEmpty) notifyListeners();
        }).catchError((_) {}));
      }

      // Sync down song profiles and lyrics from Hugging Face Cloud Catalog
      if (_isConnected && _hfToken.isNotEmpty && _repoId.isNotEmpty) {
        MusicCatalogSyncService().syncDown(repoId: _repoId, token: _hfToken);
      }

      // Merge remote dynamic folder counts (both Gallery & Vault) while preserving empty folders
      final mergedFolders = <String, FolderItem>{};
      for (final existing in _folders) {
        final fKey =
            '${existing.isVault ? 'v' : 'g'}::${existing.name.toLowerCase()}';
        mergedFolders[fKey] = FolderItem(
          id: existing.id,
          name: existing.name,
          parentId: existing.parentId,
          isVault: existing.isVault,
          createdAt: existing.createdAt,
          itemCount: 0,
        );
      }
      generalFolderCounts.forEach((name, count) {
        final fKey = 'g::${name.toLowerCase()}';
        final prev = mergedFolders[fKey];
        mergedFolders[fKey] = FolderItem(
          id: prev?.id ?? 'fld_${name.toLowerCase().replaceAll(' ', '_')}',
          name: prev?.name ?? name,
          parentId: prev?.parentId,
          isVault: false,
          createdAt: prev?.createdAt ?? DateTime.now(),
          itemCount: count,
        );
      });
      vaultFolderCounts.forEach((name, count) {
        final fKey = 'v::${name.toLowerCase()}';
        final prev = mergedFolders[fKey];
        mergedFolders[fKey] = FolderItem(
          id: prev?.id ??
              'fld_vault_${name.toLowerCase().replaceAll(' ', '_')}',
          name: prev?.name ?? name,
          parentId: prev?.parentId,
          isVault: true,
          createdAt: prev?.createdAt ?? DateTime.now(),
          itemCount: count,
        );
      });

      _folders = mergedFolders.values.toList();

      await _saveTrashToPrefs();
    } catch (e) {
      _errorMessage = e.toString();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> refreshVaultFiles() async {
    final targetRepo = vaultRepoId;
    if (targetRepo.isEmpty) {
      _vaultDatasetError = 'No Private Vault repository is configured.';
      notifyListeners();
      return;
    }

    _isLoading = true;
    _vaultDatasetError = null;
    notifyListeners();

    try {
      final vaultFiles =
          await HfService.fetchFiles(repoId: targetRepo, token: _hfToken);
      await _loadTrashFromPrefs();
      final trashPaths = _trashFiles.map((t) => t.path).toSet();

      // Remove existing vault files to prevent duplicates
      _allFiles.removeWhere((f) => f.isVault);

      for (var vf in vaultFiles) {
        if (!trashPaths.contains(vf.path)) {
          _allFiles.add(vf.copyWith(isVault: true));
        }
      }
      _vaultDatasetError = null;
    } catch (ve) {
      _vaultDatasetError = ve.toString();
      debugPrint('Error refreshing vault files: $ve');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Streaming Upload with Auto-Classification, AES-256 Vault Encryption, Wakelock and Background Status Notifications
  /// Detects whether this upload came from Phone, Tablet, PC, Web, or an external Link/App.
  Future<String> _detectUploadSourceLabel({String? explicitOrigin}) async {
    if (explicitOrigin != null && explicitOrigin.trim().isNotEmpty) {
      return explicitOrigin.trim();
    }
    if (kIsWeb) return 'Web Browser';
    if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
      final osName = Platform.isWindows
          ? 'Windows'
          : (Platform.isMacOS ? 'macOS' : 'Linux');
      return 'PC ($osName)';
    }

    String hardwareModel = '';
    try {
      final model =
          await const MethodChannel('com.bytex.cloudex/audio_player')
              .invokeMethod<String>('getDeviceModel');
      if (model != null && model.trim().isNotEmpty) {
        hardwareModel = model.trim();
      }
    } catch (_) {}

    bool isTabletDevice = false;
    try {
      final views = WidgetsBinding.instance.platformDispatcher.views;
      if (views.isNotEmpty) {
        final v = views.first;
        final dpr = v.devicePixelRatio > 0 ? v.devicePixelRatio : 1.0;
        final logicalSize = v.physicalSize / dpr;
        if (logicalSize.shortestSide >= 600) {
          isTabletDevice = true;
        }
      }
    } catch (_) {}

    final kind = isTabletDevice ? 'Tablet' : 'Phone';
    if (hardwareModel.isNotEmpty) {
      return '$kind \u00B7 $hardwareModel';
    }
    return kind;
  }

  Future<void> uploadFile({
    required File file,
    required String filename,
    bool isVault = false,
    String? folder,
    String? sourceOrigin,
    void Function(double progress, String statusText)? onProgress,
    bool suppressSystemNotification = false,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await _reloadHfCredentials(prefs);
    final wifiOnly = prefs.getBool('pref_wifi_only_uploads') ?? false;
    final autoRetry = prefs.getBool('pref_bg_upload_retry') ?? true;
    final autoThumbnails = prefs.getBool('pref_auto_thumbnails') ?? true;

    if (wifiOnly && !kIsWeb) {
      try {
        final interfaces = await NetworkInterface.list();
        final hasWifi = interfaces.any((i) {
          final n = i.name.toLowerCase();
          return n.startsWith('wlan') ||
              n.startsWith('wifi') ||
              n.startsWith('en');
        });
        final hasCellular = interfaces.any((i) {
          final n = i.name.toLowerCase();
          return n.contains('rmnet') ||
              n.contains('ccmni') ||
              n.contains('pdp');
        });
        if (hasCellular && !hasWifi) {
          throw Exception(
              'Wi-Fi Only Uploads is enabled. Connect to Wi-Fi to upload.');
        }
      } catch (e) {
        if (e.toString().contains('Wi-Fi Only Uploads')) rethrow;
      }
    }

    _isUploading = true;
    _uploadProgress = 0.02;
    _uploadingFileName = filename;
    _uploadStatusText =
        isVault ? 'Encrypting file with AES-256-GCM...' : 'Preparing file...';
    notifyListeners();

    // Start CPU wakelock and ongoing background notification
    if (!suppressSystemNotification) {
      await BackgroundUploadService.startUpload(filename);
    }

    File? encryptedTempFile;
    try {
      final ext =
          filename.contains('.') ? filename.split('.').last.toLowerCase() : '';
      final isImage =
          ['jpg', 'jpeg', 'png', 'webp', 'gif', 'heic', 'svg'].contains(ext);
      final isVideo = ['mp4', 'mov', 'mkv', 'webm', 'avi', '3gp'].contains(ext);
      final isAudio = ['mp3', 'wav', 'flac', 'm4a', 'aac', 'ogg'].contains(ext);

      // Auto-classify file destination in HF Dataset
      final targetPath =
          HfService.classifyPath(filename, isVault: isVault, folder: folder);
      final fileToUpload = isVault
          ? (encryptedTempFile =
              await VaultCryptoService.encryptFileForVault(file))
          : file;
      final fileSize = await fileToUpload.length();

      String? generatedMediaId;
      ExtractedVideoInfo? extractedVideo;
      if (isVideo && !isVault && autoThumbnails) {
        generatedMediaId = _generateStableMediaId('vid', targetPath);
        _uploadStatusText = 'Extracting video metadata & thumbnail...';
        notifyListeners();
        extractedVideo = await VideoMetadataService().extractLocalVideoInfo(
          file,
          mediaId: generatedMediaId,
          revision: 1,
        );
      }

      final detectedDurationMs = extractedVideo?.durationMs ?? 0;
      final int? detectedDuration = detectedDurationMs > 0
          ? (detectedDurationMs / 1000).round().clamp(1, 864000)
          : null;

      final targetRepo = isVault ? vaultRepoId : _repoId;
      final cloudDownloadUrl =
          'https://huggingface.co/datasets/$targetRepo/resolve/main/${_encodeHfResolvePath(targetPath)}';
      final String? hfThumbPath =
          (isVideo && !isVault && generatedMediaId != null)
              ? 'Photos/Thumbnails/$generatedMediaId.jpg'
              : null;
      final String? hfThumbUrl = (hfThumbPath != null &&
              extractedVideo?.thumbnailPath != null &&
              _isConnected &&
              _hfToken.isNotEmpty)
          ? 'https://huggingface.co/datasets/$targetRepo/resolve/main/${_encodeHfResolvePath(hfThumbPath)}'
          : null;

      // Get real file creation / modification date
      DateTime fileTimestamp = DateTime.now();
      try {
        fileTimestamp = await file.lastModified();
      } catch (_) {}

      final resolvedSource =
          await _detectUploadSourceLabel(explicitOrigin: sourceOrigin);
      final uniqueFileId = isVault ? 'v:$targetPath' : targetPath;

      final localCloudFile = CloudFile(
        id: uniqueFileId,
        filename: filename,
        path: targetPath,
        mimeType: isImage
            ? 'image/$ext'
            : isVideo
                ? 'video/$ext'
                : isAudio
                    ? 'audio/$ext'
                    : 'application/octet-stream',
        extension: ext,
        size: fileSize,
        downloadUrl: cloudDownloadUrl,
        thumbnailUrl: isImage && !isVault
            ? cloudDownloadUrl
            : (hfThumbUrl ?? extractedVideo?.thumbnailPath),
        duration: detectedDuration,
        durationMs: detectedDurationMs > 0 ? detectedDurationMs : null,
        mediaId: generatedMediaId,
        width: extractedVideo?.width,
        height: extractedVideo?.height,
        aspectRatio: extractedVideo?.aspectRatio,
        createdAt: fileTimestamp,
        modifiedAt: fileTimestamp,
        sourceDevice: resolvedSource,
        isVault: isVault,
      );

      if (detectedDuration != null ||
          (isImage && !isVault) ||
          resolvedSource.isNotEmpty) {
        await saveMediaMeta(
          targetPath,
          duration: detectedDuration,
          thumbnailUrl: isImage && !isVault
              ? cloudDownloadUrl
              : (hfThumbUrl ?? extractedVideo?.thumbnailPath),
          sourceDevice: resolvedSource,
        );
      }

      if (_isConnected && _hfToken.isNotEmpty) {
        final maxAttempts = autoRetry ? 3 : 1;
        Object? lastUploadError;
        for (int attempt = 1; attempt <= maxAttempts; attempt++) {
          try {
            if (attempt > 1) {
              _uploadStatusText = 'Retrying upload ($attempt/$maxAttempts)...';
              notifyListeners();
              await Future.delayed(Duration(seconds: attempt * 2));
            }
            final uploadedOk = await HfService.uploadFile(
              repoId: targetRepo,
              token: _hfToken,
              file: fileToUpload,
              targetPath: targetPath,
              onProgress: (progress, sent, total, statusText) {
                // Keep upload bar under 92% until thumbnail, metadata JSON, and local cache finalize.
                final scaled = (0.04 + progress * 0.88).clamp(0.04, 0.92);
                _uploadProgress = scaled;
                _uploadStatusText = statusText;
                notifyListeners();
                onProgress?.call(scaled, statusText);

                if (!suppressSystemNotification) {
                  BackgroundUploadService.updateProgress(
                      filename, scaled, statusText);
                }
              },
            );
            if (!uploadedOk) {
              throw Exception('Hugging Face upload did not commit cleanly.');
            }
            lastUploadError = null;
            break;
          } catch (e) {
            lastUploadError = e;
            if (attempt == maxAttempts) rethrow;
          }
        }
        if (lastUploadError != null) throw lastUploadError;

        // Upload real generated video thumbnail & structured metadata JSON to Hugging Face
        if (isVideo && !isVault && generatedMediaId != null) {
          bool thumbUploaded = false;
          if (extractedVideo?.thumbnailPath != null && hfThumbPath != null) {
            final thumbFile = File(extractedVideo!.thumbnailPath!);
            if (await thumbFile.exists()) {
              thumbUploaded = await HfService.uploadFile(
                repoId: targetRepo,
                token: _hfToken,
                file: thumbFile,
                targetPath: hfThumbPath,
                commitMessage: 'Upload video thumbnail $generatedMediaId',
              );
            }
          }
          await saveStructuredMediaMetadata(MediaMetadataRecord(
            mediaId: generatedMediaId,
            mediaType: 'video',
            fileName: filename,
            storagePath: targetPath,
            thumbnailPath:
                thumbUploaded && hfThumbPath != null ? hfThumbPath : '',
            metadataPath: 'Photos/Metadata/$generatedMediaId.json',
            mimeType: 'video/$ext',
            fileSize: fileSize,
            durationMs: detectedDurationMs,
            width: extractedVideo?.width ?? 0,
            height: extractedVideo?.height ?? 0,
            aspectRatio: extractedVideo?.aspectRatio ?? 0.0,
            thumbnailStatus: thumbUploaded ? 'completed' : 'failed',
            metadataStatus: detectedDurationMs > 0 ? 'completed' : 'failed',
            revision: 1,
            sourceDevice: resolvedSource,
          ));
        }
        _recentlyUploadedFiles[localCloudFile.path] = (
          file: localCloudFile,
          uploadedAt: DateTime.now(),
        );
        _allFiles.removeWhere(
          (f) =>
              f.path == localCloudFile.path &&
              f.isVault == localCloudFile.isVault,
        );
        _allFiles.insert(0, localCloudFile);
        await _saveCloudFilesCache(_allFiles);
        onProgress?.call(1.0, 'Upload complete (100%)!');

        // Finalize UI state BEFORE firing system notification so phone tray never leads app progress.
        _isUploading = false;
        _uploadProgress = 0.0;
        _uploadingFileName = '';
        _uploadStatusText = '';
        notifyListeners();

        if (!suppressSystemNotification) {
          await BackgroundUploadService.completeUpload(filename,
              isSuccess: true);
        }

        Future.delayed(const Duration(seconds: 8), () {
          refreshFiles();
        });
      } else {
        // Persist file locally on device instead of discarding temp bytes when HF token is unset!
        final docsDir = await getApplicationDocumentsDirectory();
        final offlineDir = Directory(
          '${docsDir.path}${Platform.pathSeparator}cdx_offline_cloud',
        );
        await offlineDir.create(recursive: true);
        final persistedFile = File(
          '${offlineDir.path}${Platform.pathSeparator}${DateTime.now().millisecondsSinceEpoch}_$filename',
        );
        await fileToUpload.copy(persistedFile.path);
        final persistedThumb = extractedVideo?.thumbnailPath;
        final offlineCloudFile = CloudFile(
          id: localCloudFile.id,
          filename: localCloudFile.filename,
          path: localCloudFile.path,
          mimeType: localCloudFile.mimeType,
          extension: localCloudFile.extension,
          size: localCloudFile.size,
          downloadUrl: Uri.file(persistedFile.path).toString(),
          thumbnailUrl: isImage && !isVault
              ? Uri.file(persistedFile.path).toString()
              : persistedThumb,
          duration: localCloudFile.duration,
          durationMs: localCloudFile.durationMs,
          mediaId: localCloudFile.mediaId,
          width: localCloudFile.width,
          height: localCloudFile.height,
          aspectRatio: localCloudFile.aspectRatio,
          createdAt: localCloudFile.createdAt,
          modifiedAt: localCloudFile.modifiedAt,
          sourceDevice: localCloudFile.sourceDevice,
          isVault: isVault,
        );
        _offlinePendingFiles.insert(0, offlineCloudFile);
        await _saveOfflinePendingFiles();
        _allFiles.insert(0, offlineCloudFile);
        await _saveCloudFilesCache(_allFiles);
        _uploadProgress = 1.0;
        _uploadStatusText = 'Saved Offline on Device';
        onProgress?.call(1.0, 'Saved Offline on Device');
        if (!suppressSystemNotification) {
          await BackgroundUploadService.completeUpload(
            filename,
            isSuccess: true,
            customTitle: 'Saved on Device (Connect HF to Sync)',
          );
        }
        notifyListeners();
      }
    } catch (e) {
      _errorMessage = e.toString();
      if (!suppressSystemNotification) {
        await BackgroundUploadService.completeUpload(filename,
            isSuccess: false, error: e.toString());
      }
      rethrow;
    } finally {
      if (encryptedTempFile != null) {
        try {
          await encryptedTempFile.delete();
        } catch (_) {}
      }
      _isUploading = false;
      _uploadProgress = 0.0;
      _uploadingFileName = '';
      _uploadStatusText = '';
      notifyListeners();
    }
  }

  /// On-Demand Download to User's Device Storage
  Future<List<File?>> downloadFilesToDevice(
    List<CloudFile> files,
    BuildContext context,
  ) async {
    final valid = files.where((f) => f.downloadUrl.isNotEmpty).toList();
    if (valid.isEmpty) return const [];
    _downloadBatchActive = true;
    _downloadBatchLength = valid.length;
    _downloadBatchIndex = 0;
    _isDownloading = true;
    _downloadProgress = 0;
    _downloadingFileName = valid.first.filename;
    notifyListeners();
    final results = <File?>[];
    try {
      for (var i = 0; i < valid.length; i++) {
        if (!context.mounted) break;
        _downloadBatchIndex = i;
        _downloadingFileName = valid[i].filename;
        results.add(await downloadFileToDevice(valid[i], context));
      }
      return results;
    } finally {
      _downloadBatchActive = false;
      _downloadBatchLength = 0;
      _downloadBatchIndex = 0;
      _isDownloading = false;
      _downloadProgress = 0;
      _downloadingFileName = '';
      notifyListeners();
    }
  }

  Future<File?> downloadFileToDevice(
      CloudFile file, BuildContext context) async {
    if (file.downloadUrl.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Invalid file download link.')),
      );
      return null;
    }

    // Android zero-lag native system DownloadManager path for standard cloud files
    // (videos, photos, documents): runs in Android's system process so playback & UI
    // never lag, download survives closing the app, and no .resume.json files are created.
    if (!kIsWeb && Platform.isAndroid && !file.isVault && !file.isAudio) {
      try {
        final directUrl = await HfService.getDirectMediaUrl(
          file.downloadUrl,
          token: _hfToken,
        );
        final useAuth = _hfToken.trim().isNotEmpty &&
            !directUrl.contains('amazonaws.com') &&
            !directUrl.contains('cloudfront.net') &&
            !directUrl.contains('xethub.hf.co');
        const channel = MethodChannel('com.bytex.cloudex/audio_player');
        final res = await channel.invokeMapMethod<String, dynamic>(
          'saveToPublicDownloads',
          {
            'url': directUrl.isNotEmpty ? directUrl : file.downloadUrl,
            'fileName': file.filename,
            'mimeType': LocalStorageService.inferMimeType(file.filename),
            'headers': <String, String>{
              if (useAuth) 'Authorization': 'Bearer ${_hfToken.trim()}',
            },
          },
        );
        final savedPath = (res?['path'] ?? '').toString();
        if (savedPath.isNotEmpty) {
          unawaited(LocalStorageService.instance.registerDownload(
            file: file,
            localPath: savedPath,
            actualSizeBytes: file.size,
          ));
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                backgroundColor: const Color(0xFF141416),
                behavior: SnackBarBehavior.floating,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.15)),
                ),
                content: Row(
                  children: [
                    const Icon(Icons.downloading_rounded,
                        color: Color(0xFF38BDF8), size: 20),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Downloading ${file.filename} in background (safe to leave app).',
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w500),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }
          return File(savedPath);
        }
      } catch (e) {
        debugPrint('System DownloadManager handoff fell back to Dart stream: $e');
      }
    }

    _isDownloading = true;
    final transferId = 'device-download:${file.id}:${file.path}';
    if (!_downloadBatchActive) _downloadProgress = 0.0;
    _downloadingFileName = file.filename;
    notifyListeners();

    await BackgroundUploadService.startUpload(
      file.filename,
      transferId: transferId,
    );
    var lastProgressUiMs = 0;
    try {
      final targetDir =
          await LocalStorageService.instance.resolveDeviceDownloadDirectory();
      final savePath = '${targetDir.path}/${file.filename}';

      var downloadedFile = await HfService.downloadFile(
        url: file.downloadUrl,
        savePath: savePath,
        token: _hfToken,
        onProgress: (prog, rec, tot) {
          final overall = _downloadBatchActive
              ? (_downloadBatchIndex + prog) / _downloadBatchLength
              : prog;
          final nextProg = overall.clamp(_downloadProgress, 1.0).toDouble();
          final nowMs = DateTime.now().millisecondsSinceEpoch;
          if (nowMs - lastProgressUiMs < 400 && nextProg < 0.999) {
            return;
          }
          lastProgressUiMs = nowMs;
          _downloadProgress = nextProg;
          notifyListeners();
          unawaited(BackgroundUploadService.updateProgress(
            file.filename,
            _downloadProgress,
            'Downloading ${file.filename}',
            transferId: transferId,
          ));
        },
      );

      if (file.isVault) {
        downloadedFile =
            await VaultCryptoService.decryptFileIfNeeded(downloadedFile);
      }

      if (file.isAudio) {
        try {
          final profile = await SongProfileService()
              .getProfile(file.id, fallbackFile: file);
          final lyrics = await LyricsService().getLyrics(file);
          File? coverFile;
          if (profile.coverPath != null &&
              File(profile.coverPath!).existsSync()) {
            coverFile = File(profile.coverPath!);
          }
          final fxDoc = await LyricFxService().getDocument(file);
          final fxYaml = fxDoc.keyframes.isNotEmpty ? fxDoc.toYaml() : null;

          await Id3TagService.embedMetadata(
            mp3File: downloadedFile,
            title: profile.title,
            artist: profile.artist,
            album: profile.album,
            lyricsText: lyrics?.standardLrc ?? lyrics?.rawContent,
            enhancedLrc: lyrics?.enhancedLrc,
            lyricsFxYaml: fxYaml,
            coverImageFile: coverFile,
          );
        } catch (e) {
          debugPrint('Could not embed ID3 metadata on download: $e');
        }
      }

      final onDiskBytes =
          await downloadedFile.exists() ? await downloadedFile.length() : file.size;
      await LocalStorageService.instance.registerDownload(
        file: file,
        localPath: downloadedFile.path,
        actualSizeBytes: onDiskBytes,
      );
      await BackgroundUploadService.completeUpload(
        file.filename,
        customTitle: 'Download complete',
        transferId: transferId,
        showNotification: !_downloadBatchActive ||
            _downloadBatchIndex >= _downloadBatchLength - 1,
      );

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF141416),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: Colors.white.withValues(alpha: 0.15)),
            ),
            content: Row(
              children: [
                const Icon(Icons.check_circle,
                    color: Color(0xFF10B981), size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    '${file.filename} saved to device storage.',
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w500),
                  ),
                ),
              ],
            ),
          ),
        );
      }
      return downloadedFile;
    } catch (e) {
      await BackgroundUploadService.completeUpload(
        file.filename,
        isSuccess: false,
        error: 'Download interrupted. Reopen the app to resume.',
        transferId: transferId,
        showNotification: false,
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFFEF4444),
            content: Text('Error downloading file: $e'),
          ),
        );
      }
      return null;
    } finally {
      if (_downloadBatchActive) {
        _downloadProgress = ((_downloadBatchIndex + 1) / _downloadBatchLength)
            .clamp(_downloadProgress, 1.0)
            .toDouble();
      } else {
        _isDownloading = false;
        _downloadProgress = 0.0;
        _downloadingFileName = '';
      }
      notifyListeners();
    }
  }

  List<String> _pathsToPurgeOnHf(CloudFile file, String targetRepo) {
    final paths = <String>[file.path];
    final tUrl = file.thumbnailUrl ?? '';
    const marker = '/resolve/main/';
    final idx = tUrl.indexOf(marker);
    if (idx != -1 && tUrl.contains(targetRepo)) {
      final rel =
          Uri.decodeFull(tUrl.substring(idx + marker.length).split('?').first);
      if (rel.isNotEmpty && rel != file.path) {
        paths.add(rel);
      }
    }
    return paths;
  }

  int _indexOfFile(CloudFile file) {
    final byPath = _allFiles.indexWhere(
      (f) => f.path == file.path && f.isVault == file.isVault,
    );
    if (byPath != -1) return byPath;
    if (file.id.isNotEmpty) {
      return _allFiles.indexWhere(
        (f) => f.id == file.id && f.isVault == file.isVault,
      );
    }
    return -1;
  }

  String _uniqueTargetPath(
    String candidatePath, {
    required bool isVault,
    String? excludePath,
  }) {
    final dir = candidatePath.contains('/')
        ? candidatePath.substring(0, candidatePath.lastIndexOf('/'))
        : '';
    final baseName = candidatePath.contains('/')
        ? candidatePath.split('/').last
        : candidatePath;
    final dotIdx = baseName.lastIndexOf('.');
    final stem = dotIdx > 0 ? baseName.substring(0, dotIdx) : baseName;
    final ext = dotIdx > 0 ? baseName.substring(dotIdx) : '';

    bool occupied(String p) {
      if (excludePath != null && p == excludePath) return false;
      return _allFiles.any(
        (f) => !f.isDeleted && f.isVault == isVault && f.path == p,
      );
    }

    if (!occupied(candidatePath)) return candidatePath;
    for (int counter = 2; counter < 1000; counter++) {
      final candidate =
          dir.isNotEmpty ? '$dir/$stem ($counter)$ext' : '$stem ($counter)$ext';
      if (!occupied(candidate)) return candidate;
    }
    return dir.isNotEmpty
        ? '$dir/${stem}_${DateTime.now().millisecondsSinceEpoch}$ext'
        : '${stem}_${DateTime.now().millisecondsSinceEpoch}$ext';
  }

  void _migrateLegacyIdsInMemory(
    List<CloudFile> files, {
    Map<String, String>? legacyMap,
    required SharedPreferences prefs,
  }) {
    final map = <String, String>{};
    if (legacyMap != null) map.addAll(legacyMap);
    for (final f in files) {
      if (f.gitOid != null && f.gitOid!.isNotEmpty) {
        map.putIfAbsent(f.gitOid!, () => f.id);
      }
      if (f.path.isNotEmpty && !f.isVault) {
        map.putIfAbsent(f.path, () => f.id);
      }
    }
    if (map.isEmpty) return;

    var changedRecent = false;
    final migratedRecent = <String>[];
    final seenRecent = <String>{};
    for (final id in _recentlyOpenedIds) {
      final resolved = map[id] ?? id;
      if (resolved != id) changedRecent = true;
      if (seenRecent.add(resolved)) {
        migratedRecent.add(resolved);
      } else {
        changedRecent = true;
      }
    }
    if (changedRecent) {
      _recentlyOpenedIds = migratedRecent;
      unawaited(
          prefs.setStringList('recent_opened_file_ids_v1', _recentlyOpenedIds));
    }

    var changedFavs = false;
    final migratedFavs = <String>{};
    for (final id in _studioFavoriteIds) {
      final resolved = map[id] ?? id;
      if (resolved != id) changedFavs = true;
      migratedFavs.add(resolved);
    }
    if (changedFavs) {
      _studioFavoriteIds = migratedFavs;
      unawaited(prefs.setStringList(
          'studio_favorite_ids_v1', _studioFavoriteIds.toList()));
    }

    var changedProgress = false;
    final migratedProgress = <String, int>{};
    _watchProgressMs.forEach((k, v) {
      final resolved = map[k] ?? k;
      if (resolved != k) changedProgress = true;
      migratedProgress[resolved] = v;
    });
    if (changedProgress) {
      _watchProgressMs = migratedProgress;
      unawaited(prefs.setString(
          'studio_watch_progress_v1', jsonEncode(_watchProgressMs)));
    }

    var changedLastWatched = false;
    final migratedLast = <String, String>{};
    _lastWatchedByFolder.forEach((k, v) {
      final resolved = map[v] ?? v;
      if (resolved != v) changedLastWatched = true;
      migratedLast[k] = resolved;
    });
    if (changedLastWatched) {
      _lastWatchedByFolder = migratedLast;
      unawaited(prefs.setString(
          'studio_last_watched_v1', jsonEncode(_lastWatchedByFolder)));
    }
  }

  void _syncTransientMutation(
    String oldPath, {
    String? oldId,
    String? newPath,
    CloudFile? updatedFile,
    bool removed = false,
  }) {
    if (oldId != null && oldId.isNotEmpty) {
      final recentIndex = _recentlyOpenedIds.indexOf(oldId);
      if (recentIndex >= 0) {
        if (removed || updatedFile == null || updatedFile.isVault) {
          _recentlyOpenedIds.removeAt(recentIndex);
        } else {
          _recentlyOpenedIds[recentIndex] = updatedFile.id;
          _recentlyOpenedIds = _recentlyOpenedIds.toSet().toList();
        }
        unawaited(SharedPreferences.getInstance().then((prefs) => prefs
            .setStringList('recent_opened_file_ids_v1', _recentlyOpenedIds)));
      }
    }
    final hadRecent = _recentlyUploadedFiles.remove(oldPath);
    if (!removed &&
        hadRecent != null &&
        updatedFile != null &&
        newPath != null) {
      _recentlyUploadedFiles[newPath] = (
        file: updatedFile,
        uploadedAt: hadRecent.uploadedAt,
      );
    }

    bool offlineChanged = false;
    final idxOff = _offlinePendingFiles.indexWhere((f) => f.path == oldPath);
    if (idxOff != -1) {
      if (removed) {
        _offlinePendingFiles.removeAt(idxOff);
      } else if (updatedFile != null) {
        _offlinePendingFiles[idxOff] = updatedFile;
      }
      offlineChanged = true;
    }
    if (offlineChanged) {
      unawaited(_saveOfflinePendingFiles());
    }

    if (!removed && newPath != null && oldPath != newPath) {
      unawaited(_migrateMediaMetaPath(oldPath, newPath));
    }
  }

  Future<void> deleteFiles(
    List<CloudFile> files, {
    bool permanent = false,
  }) async {
    if (files.isEmpty) return;
    _mutationEpoch++;
    try {
      final prefs = await SharedPreferences.getInstance();
      final instantPurge = prefs.getBool('pref_instant_hf_purge') ?? false;
      final now = DateTime.now();
      final purge = permanent || instantPurge;
      final ops = <PendingCloudOp>[];

      for (final file in files) {
        _syncTransientMutation(file.path, oldId: file.id, removed: true);
        _allFiles.removeWhere(
          (f) => f.path == file.path && f.isVault == file.isVault,
        );
        _trashFiles.removeWhere(
          (t) => t.path == file.path && t.isVault == file.isVault,
        );
        _recentlyOpenedIds.remove(file.id);
        _studioFavoriteIds.remove(file.id);

        if (purge) {
          final targetRepo = file.isVault ? vaultRepoId : _repoId;
          if (targetRepo.isNotEmpty) {
            ops.add(PendingCloudOp(
              id: 'del_${DateTime.now().microsecondsSinceEpoch}_${file.path.hashCode}',
              type: CloudMutationType.delete,
              sourceRepo: targetRepo,
              targetRepo: targetRepo,
              oldPath: file.path,
              deletePaths: _pathsToPurgeOnHf(file, targetRepo),
              commitMessage: 'Purge deleted file & thumbnail',
              filename: file.filename,
              isVaultTarget: file.isVault,
              createdAtMs: now.millisecondsSinceEpoch,
            ));
          }
        } else {
          _trashFiles.insert(
            0,
            file.copyWith(isDeleted: true, deletedAt: now),
          );
        }
      }

      notifyListeners();
      await _saveCloudFilesCache(_allFiles);
      await _saveTrashToPrefs();

      for (final op in ops) {
        await CloudOpQueue.instance.enqueue(op, token: _hfToken);
      }
      _scheduleVirtualCatalogSync();
    } catch (e) {
      _errorMessage = e.toString();
      notifyListeners();
    }
  }

  Future<void> deleteFile(CloudFile file, {bool permanent = false}) =>
      deleteFiles([file], permanent: permanent);

  void toggleFavorite(CloudFile file) {
    final index = _indexOfFile(file);
    if (index != -1) {
      _allFiles[index] =
          _allFiles[index].copyWith(isFavorite: !_allFiles[index].isFavorite);
      notifyListeners();
      unawaited(_saveCloudFilesCache(_allFiles));
      _scheduleFavoritesCloudSync();
      _scheduleVirtualCatalogSync();
    }
  }

  Future<void> renameFile(CloudFile file, String newName) async {
    var clean = newName.trim();
    if (clean.isEmpty) return;
    _mutationEpoch++;

    // Preserve the original file extension when user renames without typing ".jpg"/".mp4"/etc.
    // so renamed photos/videos stay in Gallery instead of being reclassified as Docs.
    final origExt = file.extension.trim().toLowerCase();
    final hasExplicitExt = clean.contains('.') &&
        clean.split('.').last.trim().isNotEmpty &&
        !clean.endsWith('.');
    if (!hasExplicitExt && origExt.isNotEmpty) {
      clean = '$clean.$origExt';
    }
    if (clean == file.filename) return;

    final ext =
        clean.contains('.') ? clean.split('.').last.toLowerCase() : origExt;
    final parentPath = file.path.contains('/')
        ? file.path.substring(0, file.path.lastIndexOf('/'))
        : '';
    final candidatePath = parentPath.isNotEmpty ? '$parentPath/$clean' : clean;
    final newPath = _uniqueTargetPath(
      candidatePath,
      isVault: file.isVault,
      excludePath: file.path,
    );
    final finalName = newPath.contains('/') ? newPath.split('/').last : newPath;
    final targetRepo = file.isVault ? vaultRepoId : _repoId;
    final newDownloadUrl =
        'https://huggingface.co/datasets/$targetRepo/resolve/main/${_encodeHfResolvePath(newPath)}';

    final index = _indexOfFile(file);
    CloudFile? updated;
    if (index != -1) {
      final existing = _allFiles[index];
      updated = existing.copyWith(
        id: existing.isVault ? 'v:$newPath' : newPath,
        filename: finalName,
        path: newPath,
        downloadUrl: newDownloadUrl,
        thumbnailUrl: existing.isImage ? newDownloadUrl : existing.thumbnailUrl,
        extension: ext,
      );
      _allFiles[index] = updated;
      _syncTransientMutation(file.path,
          oldId: file.id, newPath: newPath, updatedFile: updated);
      notifyListeners();
      unawaited(_saveCloudFilesCache(_allFiles));
      _scheduleFavoritesCloudSync();
    }

    if (targetRepo.isNotEmpty) {
      await CloudOpQueue.instance.enqueue(
        PendingCloudOp(
          id: 'ren_${DateTime.now().microsecondsSinceEpoch}',
          type: CloudMutationType.move,
          sourceRepo: targetRepo,
          targetRepo: targetRepo,
          oldPath: file.path,
          newPath: newPath,
          commitMessage: 'Sync cloud storage',
          filename: finalName,
          isVaultTarget: file.isVault,
          createdAtMs: DateTime.now().millisecondsSinceEpoch,
        ),
        token: _hfToken,
        onCompleted: (_) async {
          await _migrateMediaMetaPath(file.path, newPath);
          if (!file.isVault &&
              file.mediaId != null &&
              file.mediaId!.isNotEmpty) {
            final thumbPath = 'Photos/Thumbnails/${file.mediaId}.jpg';
            await saveStructuredMediaMetadata(MediaMetadataRecord(
              mediaId: file.mediaId!,
              mediaType:
                  file.isVideo ? 'video' : (file.isImage ? 'image' : 'other'),
              fileName: finalName,
              storagePath: newPath,
              thumbnailPath: thumbPath,
              metadataPath: 'Photos/Metadata/${file.mediaId}.json',
              mimeType: file.mimeType,
              fileSize: file.size,
              durationMs: file.durationMs ??
                  (file.duration != null ? file.duration! * 1000 : 0),
              width: file.width ?? 0,
              height: file.height ?? 0,
              aspectRatio: file.aspectRatio ?? 0.0,
              thumbnailStatus:
                  (file.thumbnailUrl != null && file.thumbnailUrl!.isNotEmpty)
                      ? 'completed'
                      : 'pending',
              metadataStatus: (file.durationMs != null && file.durationMs! > 0)
                  ? 'completed'
                  : 'pending',
              revision: file.mediaRevision,
              sourceDevice: file.sourceDevice,
            ));
          }
        },
      );
    }
  }

  Future<void> moveFileToFolder(CloudFile file, String? folderName) =>
      moveFilesToFolder([file], folderName);

  /// Copies [files] into [folderName] while keeping the originals intact.
  Future<void> copyFilesToFolder(
      List<CloudFile> files, String folderName) async {
    final cleanFolder = folderName.trim();
    if (files.isEmpty || cleanFolder.isEmpty) return;
    _mutationEpoch++;
    final vaultTarget = files.any((f) => f.isVault);
    createFolder(cleanFolder, isVault: vaultTarget);

    final queuedCopies = <PendingCloudOp>[];
    bool anyAdded = false;

    for (final file in files) {
      final index = _indexOfFile(file);
      if (index == -1) continue;
      final existing = _allFiles[index];
      final rawTargetPath = HfService.classifyPath(
        existing.filename,
        isVault: existing.isVault,
        folder: cleanFolder,
      );
      final newPath = _uniqueTargetPath(
        rawTargetPath,
        isVault: existing.isVault,
      );
      if (newPath == existing.path) continue;

      final targetRepo = existing.isVault ? vaultRepoId : _repoId;
      final newName = newPath.contains('/') ? newPath.split('/').last : newPath;
      final newDownloadUrl =
          'https://huggingface.co/datasets/$targetRepo/resolve/main/${_encodeHfResolvePath(newPath)}';
      final copied = existing.copyWith(
        id: existing.isVault ? 'v:$newPath' : newPath,
        filename: newName,
        path: newPath,
        downloadUrl: newDownloadUrl,
        thumbnailUrl: existing.isImage ? newDownloadUrl : existing.thumbnailUrl,
      );
      _allFiles.insert(0, copied);
      anyAdded = true;

      if (targetRepo.isNotEmpty) {
        queuedCopies.add(PendingCloudOp(
          id: 'copy_${DateTime.now().microsecondsSinceEpoch}_${newPath.hashCode}',
          type: CloudMutationType.copy,
          sourceRepo: targetRepo,
          targetRepo: targetRepo,
          oldPath: existing.path,
          newPath: newPath,
          commitMessage: 'Sync cloud storage',
          filename: newName,
          isVaultTarget: existing.isVault,
          createdAtMs: DateTime.now().millisecondsSinceEpoch,
        ));
      }
    }

    if (anyAdded) {
      notifyListeners();
      unawaited(_saveCloudFilesCache(_allFiles));
      _scheduleFavoritesCloudSync();
    }
    for (final op in queuedCopies) {
      await CloudOpQueue.instance.enqueue(op, token: _hfToken);
    }
  }

  Future<void> moveFilesToFolder(
      List<CloudFile> files, String? folderName) async {
    if (files.isEmpty) return;
    _mutationEpoch++;
    final cleanFolder = folderName?.trim() ?? '';
    final vaultTarget = files.any((f) => f.isVault);
    if (cleanFolder.isNotEmpty) {
      createFolder(cleanFolder, isVault: vaultTarget);
    }

    final queuedOps =
        <({PendingCloudOp op, CloudFile existing, String newPath})>[];
    bool anyMutated = false;

    for (final file in files) {
      final index = _indexOfFile(file);
      if (index == -1) continue;
      final existing = _allFiles[index];

      final rawTargetPath = cleanFolder.isEmpty
          ? HfService.classifyPath(existing.filename, isVault: existing.isVault)
          : HfService.classifyPath(
              existing.filename,
              isVault: existing.isVault,
              folder: cleanFolder,
            );
      if (rawTargetPath == existing.path) continue;

      final newPath = _uniqueTargetPath(
        rawTargetPath,
        isVault: existing.isVault,
        excludePath: existing.path,
      );
      if (newPath == existing.path) continue;

      final targetRepo = existing.isVault ? vaultRepoId : _repoId;
      final newName = newPath.contains('/') ? newPath.split('/').last : newPath;
      final newDownloadUrl =
          'https://huggingface.co/datasets/$targetRepo/resolve/main/${_encodeHfResolvePath(newPath)}';

      final updated = existing.copyWith(
        id: existing.isVault ? 'v:$newPath' : newPath,
        filename: newName,
        path: newPath,
        downloadUrl: newDownloadUrl,
      );
      _allFiles[index] = updated;
      _syncTransientMutation(existing.path,
          oldId: existing.id, newPath: newPath, updatedFile: updated);
      unawaited(_migrateMediaMetaPath(existing.path, newPath));
      anyMutated = true;

      if (targetRepo.isNotEmpty) {
        queuedOps.add((
          existing: existing,
          newPath: newPath,
          op: PendingCloudOp(
            id: 'mov_${DateTime.now().microsecondsSinceEpoch}_${newPath.hashCode}',
            type: CloudMutationType.move,
            sourceRepo: targetRepo,
            targetRepo: targetRepo,
            oldPath: existing.path,
            newPath: newPath,
            commitMessage: 'Sync cloud storage',
            filename: newName,
            isVaultTarget: existing.isVault,
            createdAtMs: DateTime.now().millisecondsSinceEpoch,
          ),
        ));
      }
    }

    if (anyMutated) {
      notifyListeners();
      unawaited(_saveCloudFilesCache(_allFiles));
      _scheduleFavoritesCloudSync();
    }

    for (final entry in queuedOps) {
      await CloudOpQueue.instance.enqueue(
        entry.op,
        token: _hfToken,
        onCompleted: (_) async {
          await _refreshMovedThumbnail(entry.existing, entry.newPath);
          await _migrateMediaMetaPath(entry.existing.path, entry.newPath);
          if (!entry.existing.isVault &&
              entry.existing.mediaId != null &&
              entry.existing.mediaId!.isNotEmpty) {
            final thumbPath = 'Photos/Thumbnails/${entry.existing.mediaId}.jpg';
            await saveStructuredMediaMetadata(MediaMetadataRecord(
              mediaId: entry.existing.mediaId!,
              mediaType: entry.existing.isVideo
                  ? 'video'
                  : (entry.existing.isImage ? 'image' : 'other'),
              fileName: entry.op.filename,
              storagePath: entry.newPath,
              thumbnailPath: thumbPath,
              metadataPath: 'Photos/Metadata/${entry.existing.mediaId}.json',
              mimeType: entry.existing.mimeType,
              fileSize: entry.existing.size,
              durationMs: entry.existing.durationMs ??
                  (entry.existing.duration != null
                      ? entry.existing.duration! * 1000
                      : 0),
              width: entry.existing.width ?? 0,
              height: entry.existing.height ?? 0,
              aspectRatio: entry.existing.aspectRatio ?? 0.0,
              thumbnailStatus: (entry.existing.thumbnailUrl != null &&
                      entry.existing.thumbnailUrl!.isNotEmpty)
                  ? 'completed'
                  : 'pending',
              metadataStatus: (entry.existing.durationMs != null &&
                      entry.existing.durationMs! > 0)
                  ? 'completed'
                  : 'pending',
              revision: entry.existing.mediaRevision,
              sourceDevice: entry.existing.sourceDevice,
            ));
          }
        },
      );
    }
  }

  /// Replaces a video's binary content, increments revision, regenerates thumbnail & duration, and invalidates stale caches.
  Future<bool> replaceVideoContent(
      CloudFile existing, File newVideoFile) async {
    if (!await newVideoFile.exists()) return false;
    final mediaId = (existing.mediaId != null && existing.mediaId!.isNotEmpty)
        ? existing.mediaId!
        : _generateStableMediaId('vid', existing.path);
    final newRev = existing.mediaRevision + 1;

    await VideoMetadataService().invalidateMediaCache(
      videoUrl: existing.downloadUrl,
      mediaId: existing.mediaId,
      revision: existing.mediaRevision,
    );

    final extracted = await VideoMetadataService().extractLocalVideoInfo(
      newVideoFile,
      mediaId: mediaId,
      revision: newRev,
    );
    final newSize = await newVideoFile.length();
    final durMs = extracted?.durationMs ?? 0;
    final durSec = durMs > 0 ? (durMs / 1000).round().clamp(1, 864000) : null;

    if (_isConnected && _hfToken.isNotEmpty && _repoId.isNotEmpty) {
      final ok = await HfService.uploadFile(
        repoId: _repoId,
        token: _hfToken,
        file: newVideoFile,
        targetPath: existing.path,
        commitMessage: 'Sync cloud storage',
      );
      if (!ok) return false;
    }

    final thumbPath = 'Photos/Thumbnails/$mediaId.jpg';
    bool thumbUploaded = false;
    if (_isConnected &&
        _hfToken.isNotEmpty &&
        _repoId.isNotEmpty &&
        extracted?.thumbnailPath != null) {
      final tf = File(extracted!.thumbnailPath!);
      if (await tf.exists()) {
        thumbUploaded = await HfService.uploadFile(
          repoId: _repoId,
          token: _hfToken,
          file: tf,
          targetPath: thumbPath,
          commitMessage: 'Update video thumbnail $mediaId (rev $newRev)',
        );
      }
    }

    await saveStructuredMediaMetadata(MediaMetadataRecord(
      mediaId: mediaId,
      mediaType: 'video',
      fileName: existing.filename,
      storagePath: existing.path,
      thumbnailPath: thumbUploaded ? thumbPath : '',
      metadataPath: 'Photos/Metadata/$mediaId.json',
      mimeType: existing.mimeType,
      fileSize: newSize,
      durationMs: durMs,
      width: extracted?.width ?? 0,
      height: extracted?.height ?? 0,
      aspectRatio: extracted?.aspectRatio ?? 0.0,
      thumbnailStatus: thumbUploaded ? 'completed' : 'failed',
      metadataStatus: durMs > 0 ? 'completed' : 'failed',
      revision: newRev,
    ));

    final idx = _allFiles.indexWhere((f) => f.id == existing.id);
    if (idx != -1) {
      _allFiles[idx] = _allFiles[idx].copyWith(
        mediaId: mediaId,
        mediaRevision: newRev,
        size: newSize,
        durationMs: durMs > 0 ? durMs : null,
        duration: durSec,
        width: extracted?.width,
        height: extracted?.height,
        aspectRatio: extracted?.aspectRatio,
        thumbnailUrl: thumbUploaded && _repoId.isNotEmpty
            ? 'https://huggingface.co/datasets/$_repoId/resolve/main/${_encodeHfResolvePath(thumbPath)}'
            : extracted?.thumbnailPath,
        modifiedAt: DateTime.now(),
      );
      notifyListeners();
    }
    return true;
  }

  /// Scans existing videos for missing thumbnails or missing duration metadata.
  LegacyMediaScanResult scanLegacyVideos() {
    final videos = _allFiles.where((f) => f.isVideo && !f.isVault).toList();
    int withThumb = 0;
    int withDur = 0;
    final eligible = <CloudFile>[];

    for (final v in videos) {
      final hasThumb = v.thumbnailUrl != null &&
          v.thumbnailUrl!.isNotEmpty &&
          v.thumbnailUrl!.contains('Photos/Thumbnails/');
      final hasDur = (v.durationMs ?? 0) > 0 || (v.duration ?? 0) > 0;
      if (hasThumb) withThumb++;
      if (hasDur) withDur++;
      if (!hasThumb || !hasDur) {
        eligible.add(v);
      }
    }

    return LegacyMediaScanResult(
      totalVideos: videos.length,
      withThumbnails: withThumb,
      missingThumbnails: videos.length - withThumb,
      withDuration: withDur,
      missingDurations: videos.length - withDur,
      eligibleVideos: eligible,
    );
  }

  /// Resumable backfill for existing Hugging Face videos lacking thumbnails or duration metadata.
  Future<LegacyBackfillProgress> backfillLegacyVideos({
    void Function(LegacyBackfillProgress progress)? onProgress,
    bool resumeFromLast = false,
  }) async {
    final scan = scanLegacyVideos();
    final prefs = await SharedPreferences.getInstance();
    // Always repair every video currently missing thumbnail OR duration
    // (never skip a still-broken video because of an older completed_paths cache).
    final queue = List<CloudFile>.from(scan.eligibleVideos);
    final completedSet = (prefs.getStringList('legacy_backfill_completed_paths') ?? const []).toSet();

    int processed = 0;
    int succeeded = 0;
    int failed = 0;
    final errors = <String>[];

    for (final video in queue) {
      onProgress?.call(LegacyBackfillProgress(
        total: queue.length,
        processed: processed,
        succeeded: succeeded,
        failed: failed,
        currentFileName: video.filename,
        errors: List.unmodifiable(errors),
      ));

      try {
        final mediaId = (video.mediaId != null && video.mediaId!.isNotEmpty)
            ? video.mediaId!
            : _generateStableMediaId('vid', video.path);

        // Resolve direct presigned CDN URL first so Android MediaMetadataRetriever
        // never fails on Hugging Face 302 redirects or auth headers.
        final directVideoUrl = await HfService.getDirectMediaUrl(
          video.downloadUrl,
          token: _hfToken,
        );
        final probeUrl = directVideoUrl.isNotEmpty ? directVideoUrl : video.downloadUrl;
        final isPresigned = probeUrl.contains('amazonaws.com') ||
            probeUrl.contains('cloudfront.net') ||
            probeUrl.contains('xethub.hf.co');
        final probeToken = isPresigned ? '' : _hfToken;

        int durMs = video.durationMs ??
            (video.duration != null ? video.duration! * 1000 : 0);
        if (durMs <= 0) {
          durMs = await VideoMetadataService().getRealDurationMs(
                videoUrl: probeUrl,
                token: probeToken,
                mediaId: mediaId,
                revision: video.mediaRevision,
              ) ??
              0;
        }

        String? localThumb = await VideoMetadataService().getThumbnailPath(
          videoUrl: probeUrl,
          token: probeToken,
          mediaId: mediaId,
          revision: video.mediaRevision,
          knownDurationMs: durMs > 0 ? durMs : null,
        );

        final thumbPath = 'Photos/Thumbnails/$mediaId.jpg';
        bool thumbUploaded = video.thumbnailUrl != null &&
            video.thumbnailUrl!.contains('Photos/Thumbnails/');
        if (!thumbUploaded &&
            localThumb != null &&
            _isConnected &&
            _hfToken.isNotEmpty &&
            _repoId.isNotEmpty) {
          final tf = File(localThumb);
          if (await tf.exists()) {
            thumbUploaded = await HfService.uploadFile(
              repoId: _repoId,
              token: _hfToken,
              file: tf,
              targetPath: thumbPath,
              commitMessage: 'Backfill video thumbnail $mediaId',
            );
          }
        }

        final durSec =
            durMs > 0 ? (durMs / 1000).round().clamp(1, 864000) : null;
        final remoteThumbUrl = thumbUploaded && _repoId.isNotEmpty
            ? 'https://huggingface.co/datasets/$_repoId/resolve/main/${_encodeHfResolvePath(thumbPath)}'
            : null;

        await saveStructuredMediaMetadata(MediaMetadataRecord(
          mediaId: mediaId,
          mediaType: 'video',
          fileName: video.filename,
          storagePath: video.path,
          thumbnailPath: thumbUploaded ? thumbPath : '',
          metadataPath: 'Photos/Metadata/$mediaId.json',
          mimeType: video.mimeType,
          fileSize: video.size,
          durationMs: durMs,
          width: video.width ?? 0,
          height: video.height ?? 0,
          aspectRatio: video.aspectRatio ?? 0.0,
          thumbnailStatus: thumbUploaded ? 'completed' : 'failed',
          metadataStatus: durMs > 0 ? 'completed' : 'failed',
          revision: video.mediaRevision,
        ));

        final idx = _allFiles.indexWhere((f) => f.id == video.id);
        if (idx != -1) {
          _allFiles[idx] = _allFiles[idx].copyWith(
            mediaId: mediaId,
            durationMs: durMs > 0 ? durMs : null,
            duration: durSec ?? _allFiles[idx].duration,
            thumbnailUrl:
                remoteThumbUrl ?? localThumb ?? _allFiles[idx].thumbnailUrl,
          );
          notifyListeners();
        }

        if (thumbUploaded || durMs > 0) {
          succeeded++;
          if (thumbUploaded && durMs > 0) {
            completedSet.add(video.path);
            await prefs.setStringList(
                'legacy_backfill_completed_paths', completedSet.toList());
          }
        } else {
          failed++;
          errors.add(
              '${video.filename}: could not extract thumbnail or duration');
        }
      } catch (e) {
        failed++;
        errors.add('${video.filename}: $e');
      }
      processed++;
    }

    final finalProgress = LegacyBackfillProgress(
      total: queue.length,
      processed: processed,
      succeeded: succeeded,
      failed: failed,
      errors: List.unmodifiable(errors),
    );
    onProgress?.call(finalProgress);
    return finalProgress;
  }

  Future<void> toggleVault(CloudFile file) async {
    final index = _indexOfFile(file);
    if (index == -1) return;
    _mutationEpoch++;

    final existing = _allFiles[index];
    final isNowVault = !existing.isVault;
    final folder = existing.folderName;
    final sanitizedFolder = folder == null || folder.trim().isEmpty
        ? null
        : HfService.collectionSegment(folder);
    final rawTargetPath = isNowVault
        ? ((sanitizedFolder != null && sanitizedFolder.isNotEmpty)
            ? 'vault/folders/$sanitizedFolder/${existing.filename}'
            : 'vault/${existing.filename}')
        : ((sanitizedFolder != null && sanitizedFolder.isNotEmpty)
            ? 'folders/$sanitizedFolder/${existing.filename}'
            : HfService.classifyPath(existing.filename, isVault: false));

    final newPath = _uniqueTargetPath(
      rawTargetPath,
      isVault: isNowVault,
      excludePath: existing.path,
    );
    final newName = newPath.contains('/') ? newPath.split('/').last : newPath;
    final sourceRepo = existing.isVault ? vaultRepoId : _repoId;
    final targetRepo = isNowVault ? vaultRepoId : _repoId;
    final newDownloadUrl =
        'https://huggingface.co/datasets/$targetRepo/resolve/main/${_encodeHfResolvePath(newPath)}';

    final updated = existing.copyWith(
      id: isNowVault ? 'v:$newPath' : newPath,
      filename: newName,
      isVault: isNowVault,
      path: newPath,
      downloadUrl: newDownloadUrl,
      thumbnailUrl: existing.isImage ? newDownloadUrl : existing.thumbnailUrl,
    );
    _allFiles[index] = updated;
    _syncTransientMutation(existing.path,
        oldId: existing.id, newPath: newPath, updatedFile: updated);
    notifyListeners();
    unawaited(_saveCloudFilesCache(_allFiles));

    // Persist move on Hugging Face via persistent foreground background queue.
    if (sourceRepo.isNotEmpty && targetRepo.isNotEmpty) {
      await CloudOpQueue.instance.enqueue(
        PendingCloudOp(
          id: 'vlt_${DateTime.now().microsecondsSinceEpoch}',
          type: CloudMutationType.transfer,
          sourceRepo: sourceRepo,
          targetRepo: targetRepo,
          oldPath: existing.path,
          newPath: newPath,
          commitMessage: isNowVault
              ? 'Move $newName to Private Vault'
              : 'Restore $newName from Private Vault',
          filename: newName,
          isVaultTarget: isNowVault,
          createdAtMs: DateTime.now().millisecondsSinceEpoch,
        ),
        token: _hfToken,
        onCompleted: (_) => _migrateMediaMetaPath(existing.path, newPath),
      );
    }
  }

  /// Extends retention of selected trash files by [extraDays] (default +30 days).
  Future<void> extendTrashRetention(List<CloudFile> files,
      {int extraDays = 30}) async {
    if (files.isEmpty || extraDays <= 0) return;
    final ids = files.map((f) => f.id).toSet();
    bool changed = false;
    for (int i = 0; i < _trashFiles.length; i++) {
      if (ids.contains(_trashFiles[i].id)) {
        final base = _trashFiles[i].deletedAt ?? DateTime.now();
        _trashFiles[i] = _trashFiles[i].copyWith(
          deletedAt: base.add(Duration(days: extraDays)),
        );
        changed = true;
      }
    }
    if (changed) {
      await _saveTrashToPrefs();
      notifyListeners();
    }
  }

  Future<void> restoreTrash(CloudFile file) async {
    _trashFiles.removeWhere(
      (f) => f.path == file.path && f.isVault == file.isVault,
    );
    _allFiles.removeWhere(
      (f) => f.path == file.path && f.isVault == file.isVault,
    );
    _allFiles.insert(0, file.copyWith(isDeleted: false, deletedAt: null));
    await _saveCloudFilesCache(_allFiles);
    await _saveTrashToPrefs();
    notifyListeners();
  }

  Future<void> restoreFile(CloudFile file) => restoreTrash(file);

  Future<void> emptyTrash() async {
    _isLoading = true;
    notifyListeners();

    // Instant <1s cross-device hydration: on a fresh phone where _allFiles is
    // empty, pull the single gzipped `index/catalog.json.gz` from the user's HF
    // dataset FIRST so Gallery renders immediately instead of waiting on full
    // tree scans or metadata JSONs!
    if (_allFiles.isEmpty && _repoId.isNotEmpty && _hfToken.trim().isNotEmpty) {
      try {
        final fastCatalog = await HfVirtualCatalogService.instance.fetchCatalog(
          repoId: _repoId,
          token: _hfToken,
        );
        if (fastCatalog != null && fastCatalog.isNotEmpty) {
          final fastActive = <CloudFile>[];
          final fastTrash = <CloudFile>[];
          for (final item in fastCatalog) {
            if (item.isDeleted) {
              if (item.daysRemainingInTrash > 0) fastTrash.add(item);
            } else {
              fastActive.add(item);
            }
          }
          if (fastActive.isNotEmpty) {
            _allFiles = fastActive;
            if (fastTrash.isNotEmpty && _trashFiles.isEmpty) {
              _trashFiles = fastTrash;
            }
            notifyListeners();
          }
        }
      } catch (_) {}
    }

    try {
      if (_trashFiles.isNotEmpty) {
        final pathsByRepo = <String, List<String>>{};
        for (final file in _trashFiles) {
          final repo = file.isVault ? vaultRepoId : _repoId;
          final list = pathsByRepo.putIfAbsent(repo, () => <String>[]);
          list.addAll(_pathsToPurgeOnHf(file, repo));
        }
        for (final entry in pathsByRepo.entries) {
          if (entry.key.isEmpty || entry.value.isEmpty) continue;
          await CloudOpQueue.instance.enqueue(
            PendingCloudOp(
              id: 'empty_trash_${DateTime.now().microsecondsSinceEpoch}_${entry.key.hashCode}',
              type: CloudMutationType.delete,
              sourceRepo: entry.key,
              targetRepo: entry.key,
              oldPath: entry.value.first,
              deletePaths: entry.value,
              commitMessage: 'Empty trash',
              isVaultTarget: entry.key == vaultRepoId,
              createdAtMs: DateTime.now().millisecondsSinceEpoch,
            ),
            token: _hfToken,
          );
        }
      }
      _trashFiles.clear();
      await _saveTrashToPrefs();
    } catch (e) {
      _errorMessage = e.toString();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  String folderViewMode(String folderName) {
    return _folderViewModes[collectionNameKey(folderName)] ?? 'standard';
  }

  Future<void> setFolderViewMode(String folderName, String mode) async {
    final key = collectionNameKey(folderName);
    if (key.isEmpty) return;
    _folderViewModes[key] = mode == 'studio' ? 'studio' : 'standard';
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          'gallery_folder_modes_v1', jsonEncode(_folderViewModes));
    } catch (_) {}
  }

  /// Smart Series detection: uses explicit user override if set, otherwise auto-detects EP/Episode/Part/Bab patterns.
  bool folderIsSeries(String folderName, List<CloudFile> files) {
    final key = collectionNameKey(folderName);
    if (_folderSeriesOverrides.containsKey(key)) {
      return _folderSeriesOverrides[key]!;
    }
    final videos = files.where((f) => f.isVideo).toList();
    if (videos.length < 2) return false;
    final seriesRx = RegExp(r'\b(ep|episode|part|bab|ch|s\d+e\d+)\s*0?\d+',
        caseSensitive: false);
    final matches = videos.where((f) => seriesRx.hasMatch(f.filename)).length;
    return matches >= 2;
  }

  Future<void> setFolderIsSeries(String folderName, bool isSeries) async {
    final key = collectionNameKey(folderName);
    if (key.isEmpty) return;
    _folderSeriesOverrides[key] = isSeries;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          'gallery_folder_series_v1', jsonEncode(_folderSeriesOverrides));
    } catch (_) {}
  }

  bool _isEligibleForRecent(CloudFile f) {
    if (f.isVault || f.isDeleted || f.isMusicArtwork) return false;
    // Recent is the loose Gallery root. Once filed in a folder or album,
    // show the item only in that collection instead of duplicating it here.
    if (f.folderName != null || f.albumName != null) return false;
    final lower = f.filename.toLowerCase();
    if (lower == 'ui_config.json' ||
        lower == 'version.json' ||
        lower == 'versions_history.json' ||
        lower == '.gitattributes' ||
        lower == 'readme.md') {
      return false;
    }
    return true;
  }

  /// Recently opened files (all types: docs, audio, video, photos),
  /// excluding Private Vault items and system configs. Files stay recent when
  /// they are moved into a user folder or album.
  List<CloudFile> get recentlyOpenedFiles {
    final byId = <String, CloudFile>{};
    final byOid = <String, CloudFile>{};
    final byPath = <String, CloudFile>{};
    for (final f in _allFiles) {
      byId[f.id] = f;
      if (f.gitOid != null && f.gitOid!.isNotEmpty) {
        byOid.putIfAbsent(f.gitOid!, () => f);
      }
      if (!f.isVault && f.path.isNotEmpty) {
        byPath[f.path] = f;
      }
    }
    final result = <CloudFile>[];
    final seenIds = <String>{};
    for (final id in _recentlyOpenedIds) {
      final f = byId[id] ?? byOid[id] ?? byPath[id];
      if (f != null && _isEligibleForRecent(f) && seenIds.add(f.id)) {
        result.add(f);
      }
    }
    return result;
  }

  Future<void> recordFileOpened(CloudFile file) async {
    if (!_isEligibleForRecent(file)) return;
    _recentlyOpenedIds.remove(file.id);
    _recentlyOpenedIds.insert(0, file.id);
    if (_recentlyOpenedIds.length > 30) {
      _recentlyOpenedIds = _recentlyOpenedIds.sublist(0, 30);
    }
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
          'recent_opened_file_ids_v1', _recentlyOpenedIds);
    } catch (_) {}
  }

  bool isStudioFavorite(String fileId) => _studioFavoriteIds.contains(fileId);

  Future<void> toggleStudioFavorite(String fileId) async {
    if (_studioFavoriteIds.contains(fileId)) {
      _studioFavoriteIds.remove(fileId);
    } else {
      _studioFavoriteIds.add(fileId);
    }
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
          'studio_favorite_ids_v1', _studioFavoriteIds.toList());
    } catch (_) {}
  }

  int watchProgressMs(String fileId) => _watchProgressMs[fileId] ?? 0;

  String? lastWatchedFileId(String folderName) =>
      _lastWatchedByFolder[collectionNameKey(folderName)];

  Future<void> saveWatchProgress({
    required String folderName,
    required String fileId,
    required int positionMs,
  }) async {
    final folderKey = collectionNameKey(folderName);
    final safePos = positionMs < 0 ? 0 : positionMs;
    _watchProgressMs[fileId] = safePos;
    if (folderKey.isNotEmpty) {
      _lastWatchedByFolder[folderKey] = fileId;
    }
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          'studio_watch_progress_v1', jsonEncode(_watchProgressMs));
      await prefs.setString(
          'studio_last_watched_v1', jsonEncode(_lastWatchedByFolder));
    } catch (_) {}
  }

  Future<void> _saveFoldersToPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = jsonEncode(_folders
          .map((f) => {
                'id': f.id,
                'name': f.name,
                'isVault': f.isVault,
                'createdAt': f.createdAt.toIso8601String(),
              })
          .toList());
      await prefs.setString('saved_gallery_folders_v1', encoded);
    } catch (_) {}
  }

  Future<void> _saveMediaAlbums() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = jsonEncode(_mediaAlbums
          .map((f) => {
                'id': f.id,
                'name': f.name,
                'isVault': f.isVault,
                'createdAt': f.createdAt.toIso8601String(),
              })
          .toList());
      await prefs.setString('saved_media_albums_v1', encoded);
    } catch (_) {}
  }

  final List<FolderItem> _mediaAlbums = [];

  void createMediaAlbum(String name, {bool isVault = false}) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    if (_mediaAlbums.any((a) =>
        a.isVault == isVault &&
        collectionNameKey(a.name) == collectionNameKey(trimmed))) {
      return;
    }
    _mediaAlbums.insert(
      0,
      FolderItem(
        id: 'alb_${collectionNameKey(trimmed)}',
        name: trimmed,
        isVault: isVault,
        createdAt: DateTime.now(),
      ),
    );
    notifyListeners();
    unawaited(_saveMediaAlbums());
  }

  /// Dedicated Albums list backed by `albums/<AlbumName>/...` on Hugging Face
  /// (completely separate from `folders/<FolderName>/...`).
  List<FolderItem> mediaAlbums({bool isVault = false}) {
    final map = <String, FolderItem>{};
    for (final a in _mediaAlbums.where((x) => x.isVault == isVault)) {
      map[collectionNameKey(a.name)] = a;
    }
    for (final file
        in _allFiles.where((x) => x.isVault == isVault && !x.isDeleted)) {
      final an = file.albumName;
      if (an != null && an.isNotEmpty) {
        final key = collectionNameKey(an);
        map.putIfAbsent(
          key,
          () => FolderItem(
            id: 'alb_${key.replaceAll(' ', '_')}',
            name: an,
            isVault: isVault,
            createdAt: file.createdAt,
          ),
        );
      }
    }
    final result = map.values.map((album) {
      final count = _allFiles
          .where((f) =>
              f.isVault == isVault &&
              !f.isDeleted &&
              (f.isImage || f.isVideo) &&
              (f.albumName != null &&
                  collectionNameKey(f.albumName!) ==
                      collectionNameKey(album.name)))
          .length;
      return FolderItem(
        id: album.id,
        name: album.name,
        parentId: album.parentId,
        isVault: album.isVault,
        createdAt: album.createdAt,
        itemCount: count,
      );
    }).toList();
    result.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return result;
  }

  /// Moves [files] into dedicated `albums/<albumName>/...` on Hugging Face.
  Future<void> moveFilesToAlbum(
      List<CloudFile> files, String? albumName) async {
    if (files.isEmpty) return;
    _mutationEpoch++;
    final cleanAlbum = albumName?.trim() ?? '';
    final vaultTarget = files.any((f) => f.isVault);
    if (cleanAlbum.isNotEmpty) {
      createMediaAlbum(cleanAlbum, isVault: vaultTarget);
    }

    final queuedOps =
        <({PendingCloudOp op, CloudFile existing, String newPath})>[];
    bool anyMutated = false;

    for (final file in files) {
      final index = _indexOfFile(file);
      if (index == -1) continue;
      final existing = _allFiles[index];
      final rawTargetPath = cleanAlbum.isEmpty
          ? HfService.classifyPath(existing.filename, isVault: existing.isVault)
          : HfService.classifyPath(
              existing.filename,
              isVault: existing.isVault,
              album: cleanAlbum,
            );
      if (rawTargetPath == existing.path) continue;
      final newPath = _uniqueTargetPath(
        rawTargetPath,
        isVault: existing.isVault,
        excludePath: existing.path,
      );
      if (newPath == existing.path) continue;

      final targetRepo = existing.isVault ? vaultRepoId : _repoId;
      final newName = newPath.contains('/') ? newPath.split('/').last : newPath;
      final newDownloadUrl =
          'https://huggingface.co/datasets/$targetRepo/resolve/main/${_encodeHfResolvePath(newPath)}';
      final updated = existing.copyWith(
        id: existing.isVault ? 'v:$newPath' : newPath,
        filename: newName,
        path: newPath,
        downloadUrl: newDownloadUrl,
      );
      _allFiles[index] = updated;
      _syncTransientMutation(existing.path,
          oldId: existing.id, newPath: newPath, updatedFile: updated);
      unawaited(_migrateMediaMetaPath(existing.path, newPath));
      anyMutated = true;

      if (targetRepo.isNotEmpty) {
        queuedOps.add((
          existing: existing,
          newPath: newPath,
          op: PendingCloudOp(
            id: 'alb_${DateTime.now().microsecondsSinceEpoch}_${newPath.hashCode}',
            type: CloudMutationType.move,
            sourceRepo: targetRepo,
            targetRepo: targetRepo,
            oldPath: existing.path,
            newPath: newPath,
            commitMessage: 'Sync cloud storage',
            filename: newName,
            isVaultTarget: existing.isVault,
            createdAtMs: DateTime.now().millisecondsSinceEpoch,
          ),
        ));
      }
    }

    if (anyMutated) {
      notifyListeners();
      unawaited(_saveCloudFilesCache(_allFiles));
      _scheduleFavoritesCloudSync();
    }
    for (final q in queuedOps) {
      await CloudOpQueue.instance.enqueue(
        q.op,
        token: _hfToken,
        onCompleted: (_) async {
          await _refreshMovedThumbnail(q.existing, q.newPath);
          await _migrateMediaMetaPath(q.existing.path, q.newPath);
          final mediaId = q.existing.mediaId;
          if (q.existing.isVault || mediaId == null || mediaId.isEmpty) return;
          await saveStructuredMediaMetadata(MediaMetadataRecord(
            mediaId: mediaId,
            mediaType: q.existing.isVideo
                ? 'video'
                : (q.existing.isImage ? 'image' : 'other'),
            fileName: q.op.filename,
            storagePath: q.newPath,
            thumbnailPath: 'Photos/Thumbnails/$mediaId.jpg',
            metadataPath: 'Photos/Metadata/$mediaId.json',
            mimeType: q.existing.mimeType,
            fileSize: q.existing.size,
            durationMs: q.existing.durationMs ?? 0,
            width: q.existing.width ?? 0,
            height: q.existing.height ?? 0,
            aspectRatio: q.existing.aspectRatio ?? 0,
            thumbnailStatus: q.existing.thumbnailUrl?.isNotEmpty == true
                ? 'completed'
                : 'pending',
            metadataStatus: 'completed',
            revision: q.existing.mediaRevision,
            sourceDevice: q.existing.sourceDevice,
          ));
        },
      );
    }
  }

  /// Copies [files] into dedicated `albums/<albumName>/...` while keeping originals.
  Future<void> copyFilesToAlbum(List<CloudFile> files, String albumName) async {
    final cleanAlbum = albumName.trim();
    if (files.isEmpty || cleanAlbum.isEmpty) return;
    _mutationEpoch++;
    final vaultTarget = files.any((f) => f.isVault);
    createMediaAlbum(cleanAlbum, isVault: vaultTarget);

    final queuedCopies = <PendingCloudOp>[];
    bool anyAdded = false;

    for (final file in files) {
      final index = _indexOfFile(file);
      if (index == -1) continue;
      final existing = _allFiles[index];
      final rawTargetPath = HfService.classifyPath(
        existing.filename,
        isVault: existing.isVault,
        album: cleanAlbum,
      );
      final newPath =
          _uniqueTargetPath(rawTargetPath, isVault: existing.isVault);
      if (newPath == existing.path) continue;
      final targetRepo = existing.isVault ? vaultRepoId : _repoId;
      final newName = newPath.contains('/') ? newPath.split('/').last : newPath;
      final newDownloadUrl =
          'https://huggingface.co/datasets/$targetRepo/resolve/main/${_encodeHfResolvePath(newPath)}';
      _allFiles.insert(
        0,
        existing.copyWith(
          id: existing.isVault ? 'v:$newPath' : newPath,
          filename: newName,
          path: newPath,
          downloadUrl: newDownloadUrl,
          thumbnailUrl:
              existing.isImage ? newDownloadUrl : existing.thumbnailUrl,
        ),
      );
      anyAdded = true;
      if (targetRepo.isNotEmpty) {
        queuedCopies.add(PendingCloudOp(
          id: 'copy_${DateTime.now().microsecondsSinceEpoch}_${newPath.hashCode}',
          type: CloudMutationType.copy,
          sourceRepo: targetRepo,
          targetRepo: targetRepo,
          oldPath: existing.path,
          newPath: newPath,
          commitMessage: 'Sync cloud storage',
          filename: newName,
          isVaultTarget: existing.isVault,
          createdAtMs: DateTime.now().millisecondsSinceEpoch,
        ));
      }
    }
    if (anyAdded) {
      notifyListeners();
      unawaited(_saveCloudFilesCache(_allFiles));
      _scheduleFavoritesCloudSync();
    }
    for (final op in queuedCopies) {
      await CloudOpQueue.instance.enqueue(op, token: _hfToken);
    }
  }

  Future<void> renameMediaAlbum(String oldName, String newName,
      {bool isVault = false}) async {
    final cleanNew = newName.trim();
    if (cleanNew.isEmpty ||
        collectionNameKey(oldName) == collectionNameKey(cleanNew)) {
      return;
    }
    final matching = _allFiles
        .where((f) =>
            f.isVault == isVault &&
            !f.isDeleted &&
            f.albumName != null &&
            collectionNameKey(f.albumName!) == collectionNameKey(oldName))
        .toList();
    _mediaAlbums.removeWhere((a) =>
        a.isVault == isVault &&
        collectionNameKey(a.name) == collectionNameKey(oldName));
    createMediaAlbum(cleanNew, isVault: isVault);
    if (matching.isNotEmpty) {
      await moveFilesToAlbum(matching, cleanNew);
    }
  }

  Future<void> deleteAlbumKeepFiles(String albumName,
      {bool isVault = false}) async {
    final matching = _allFiles
        .where((f) =>
            f.isVault == isVault &&
            !f.isDeleted &&
            f.albumName != null &&
            collectionNameKey(f.albumName!) == collectionNameKey(albumName))
        .toList();
    _mediaAlbums.removeWhere((a) =>
        a.isVault == isVault &&
        collectionNameKey(a.name) == collectionNameKey(albumName));
    unawaited(_saveMediaAlbums());
    if (matching.isNotEmpty) {
      await moveFilesToAlbum(matching, null);
    } else {
      notifyListeners();
    }
  }

  /// Deletes an album directly and moves any photos/videos inside it to Recently Deleted.
  Future<int> deleteAlbumAndTrashFiles(
    String albumName, {
    bool isVault = false,
  }) async {
    final matching = _allFiles
        .where((f) =>
            f.isVault == isVault &&
            !f.isDeleted &&
            f.albumName != null &&
            collectionNameKey(f.albumName!) == collectionNameKey(albumName))
        .toList();
    _mediaAlbums.removeWhere((a) =>
        a.isVault == isVault &&
        collectionNameKey(a.name) == collectionNameKey(albumName));
    await _saveMediaAlbums();
    if (matching.isNotEmpty) {
      await deleteFiles(matching, permanent: false);
    }
    notifyListeners();
    return matching.length;
  }

  /// Returns all unique folders (both saved empty folders and folders inferred from files)
  List<FolderItem> galleryFolders({bool isVault = false}) {
    final map = <String, FolderItem>{};
    for (final f in _folders.where((x) => x.isVault == isVault)) {
      map[collectionNameKey(f.name)] = f;
    }
    for (final file
        in _allFiles.where((x) => x.isVault == isVault && !x.isDeleted)) {
      final fn = file.folderName;
      if (fn != null && fn.isNotEmpty) {
        final key = collectionNameKey(fn);
        map.putIfAbsent(
          key,
          () => FolderItem(
            id: 'fld_${key.replaceAll(' ', '_')}',
            name: fn,
            isVault: isVault,
            createdAt: file.createdAt,
          ),
        );
      }
    }
    final result = map.values.map((folder) {
      final count = _allFiles
          .where((f) =>
              f.isVault == isVault &&
              !f.isDeleted &&
              (f.folderName != null &&
                  collectionNameKey(f.folderName!) ==
                      collectionNameKey(folder.name)))
          .length;
      return FolderItem(
        id: folder.id,
        name: folder.name,
        parentId: folder.parentId,
        isVault: folder.isVault,
        createdAt: folder.createdAt,
        itemCount: count,
      );
    }).toList();
    result.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return result;
  }

  Future<void> moveFilesToVault(List<CloudFile> files) async {
    _mutationEpoch++;
    final toTransfer =
        <({CloudFile existing, String newPath, String newName})>[];
    final targetRepo = vaultRepoId;

    for (final file in files) {
      final index = _indexOfFile(file);
      if (index == -1) continue;
      final existing = _allFiles[index];
      if (existing.isVault) continue;
      final folder = existing.folderName;
      final sanitizedFolder = folder == null || folder.trim().isEmpty
          ? null
          : HfService.collectionSegment(folder);
      final rawTargetPath =
          (sanitizedFolder != null && sanitizedFolder.isNotEmpty)
              ? 'vault/folders/$sanitizedFolder/${existing.filename}'
              : 'vault/${existing.filename}';
      final newPath = _uniqueTargetPath(
        rawTargetPath,
        isVault: true,
        excludePath: existing.path,
      );
      final newName = newPath.contains('/') ? newPath.split('/').last : newPath;
      final newDownloadUrl =
          'https://huggingface.co/datasets/$targetRepo/resolve/main/${_encodeHfResolvePath(newPath)}';

      final updated = existing.copyWith(
        id: 'v:$newPath',
        filename: newName,
        isVault: true,
        path: newPath,
        downloadUrl: newDownloadUrl,
      );
      _allFiles[index] = updated;
      _syncTransientMutation(existing.path,
          oldId: existing.id, newPath: newPath, updatedFile: updated);
      unawaited(_migrateMediaMetaPath(existing.path, newPath));
      toTransfer.add((existing: existing, newPath: newPath, newName: newName));
    }
    if (toTransfer.isNotEmpty) {
      notifyListeners();
      unawaited(_saveCloudFilesCache(_allFiles));
      _scheduleFavoritesCloudSync();
    }

    if (_repoId.isNotEmpty && targetRepo.isNotEmpty) {
      for (final item in toTransfer) {
        await CloudOpQueue.instance.enqueue(
          PendingCloudOp(
            id: 'mvlt_${DateTime.now().microsecondsSinceEpoch}_${item.existing.path.hashCode}',
            type: CloudMutationType.transfer,
            sourceRepo: _repoId,
            targetRepo: targetRepo,
            oldPath: item.existing.path,
            newPath: item.newPath,
            commitMessage: 'Update vault',
            filename: item.newName,
            isVaultTarget: true,
            createdAtMs: DateTime.now().millisecondsSinceEpoch,
          ),
          token: _hfToken,
          onCompleted: (_) => _refreshMovedThumbnail(
              item.existing, item.newPath,
              targetRepo: targetRepo),
        );
      }
    }
  }

  /// Move an entire folder and all its photos/videos into Private Vault
  Future<int> moveFolderToVault(String folderName) async {
    final clean = folderName.trim();
    if (clean.isEmpty) return 0;
    _mutationEpoch++;
    final lower = collectionNameKey(clean);
    final sanitized = HfService.collectionSegment(clean);

    final filesInFolder = _allFiles
        .where((f) =>
            !f.isVault &&
            !f.isDeleted &&
            (f.folderName != null && collectionNameKey(f.folderName!) == lower))
        .toList();

    final queuedOps = <PendingCloudOp>[];
    final targetRepo = vaultRepoId;

    for (final file in filesInFolder) {
      final index = _indexOfFile(file);
      if (index == -1) continue;
      final existing = _allFiles[index];
      final rawTargetPath = 'vault/folders/$sanitized/${existing.filename}';
      final newPath = _uniqueTargetPath(
        rawTargetPath,
        isVault: true,
        excludePath: existing.path,
      );
      final newName = newPath.contains('/') ? newPath.split('/').last : newPath;
      final newDownloadUrl =
          'https://huggingface.co/datasets/$targetRepo/resolve/main/${_encodeHfResolvePath(newPath)}';

      final updated = existing.copyWith(
        id: 'v:$newPath',
        filename: newName,
        isVault: true,
        path: newPath,
        downloadUrl: newDownloadUrl,
        thumbnailUrl: existing.isImage ? newDownloadUrl : existing.thumbnailUrl,
      );
      _allFiles[index] = updated;
      _syncTransientMutation(existing.path,
          oldId: existing.id, newPath: newPath, updatedFile: updated);

      if (_repoId.isNotEmpty && targetRepo.isNotEmpty) {
        queuedOps.add(PendingCloudOp(
          id: 'mfv_${DateTime.now().microsecondsSinceEpoch}_${newPath.hashCode}',
          type: CloudMutationType.transfer,
          sourceRepo: _repoId,
          targetRepo: targetRepo,
          oldPath: existing.path,
          newPath: newPath,
          commitMessage: 'Update vault',
          filename: newName,
          isVaultTarget: true,
          createdAtMs: DateTime.now().millisecondsSinceEpoch,
        ));
      }
    }

    // Update or create vault folder metadata
    _folders.removeWhere(
        (f) => f.isVault == false && f.name.toLowerCase() == lower);
    _folders
        .removeWhere((f) => f.isVault == true && f.name.toLowerCase() == lower);
    _folders.insert(
      0,
      FolderItem(
        id: 'fld_vault_${lower.replaceAll(' ', '_')}',
        name: clean,
        isVault: true,
        createdAt: DateTime.now(),
        itemCount: filesInFolder.length,
      ),
    );
    await _saveCloudFilesCache(_allFiles);
    await _saveFoldersToPrefs();
    notifyListeners();

    for (final op in queuedOps) {
      await CloudOpQueue.instance.enqueue(op, token: _hfToken);
    }
    return filesInFolder.length;
  }

  /// Restore an entire private folder and its media back to regular Gallery
  Future<int> restoreFolderFromVault(String folderName) async {
    final clean = folderName.trim();
    if (clean.isEmpty) return 0;
    _mutationEpoch++;
    final lower = collectionNameKey(clean);
    final sanitized = HfService.collectionSegment(clean);

    final filesInFolder = _allFiles
        .where((f) =>
            f.isVault &&
            !f.isDeleted &&
            (f.folderName != null && collectionNameKey(f.folderName!) == lower))
        .toList();

    final queuedOps = <PendingCloudOp>[];
    final sourceRepo = vaultRepoId;

    for (final file in filesInFolder) {
      final index = _indexOfFile(file);
      if (index == -1) continue;
      final existing = _allFiles[index];
      final rawTargetPath = 'folders/$sanitized/${existing.filename}';
      final newPath = _uniqueTargetPath(
        rawTargetPath,
        isVault: false,
        excludePath: existing.path,
      );
      final newName = newPath.contains('/') ? newPath.split('/').last : newPath;
      final newDownloadUrl =
          'https://huggingface.co/datasets/$_repoId/resolve/main/${_encodeHfResolvePath(newPath)}';

      final updated = existing.copyWith(
        id: newPath,
        filename: newName,
        isVault: false,
        path: newPath,
        downloadUrl: newDownloadUrl,
        thumbnailUrl: existing.isImage ? newDownloadUrl : existing.thumbnailUrl,
      );
      _allFiles[index] = updated;
      _syncTransientMutation(existing.path,
          oldId: existing.id, newPath: newPath, updatedFile: updated);

      if (sourceRepo.isNotEmpty && _repoId.isNotEmpty) {
        queuedOps.add(PendingCloudOp(
          id: 'rfv_${DateTime.now().microsecondsSinceEpoch}_${newPath.hashCode}',
          type: CloudMutationType.transfer,
          sourceRepo: sourceRepo,
          targetRepo: _repoId,
          oldPath: existing.path,
          newPath: newPath,
          commitMessage: 'Update vault',
          filename: newName,
          isVaultTarget: false,
          createdAtMs: DateTime.now().millisecondsSinceEpoch,
        ));
      }
    }

    _folders
        .removeWhere((f) => f.isVault == true && f.name.toLowerCase() == lower);
    _folders.removeWhere(
        (f) => f.isVault == false && f.name.toLowerCase() == lower);
    _folders.insert(
      0,
      FolderItem(
        id: 'fld_${lower.replaceAll(' ', '_')}',
        name: clean,
        isVault: false,
        createdAt: DateTime.now(),
        itemCount: filesInFolder.length,
      ),
    );
    await _saveCloudFilesCache(_allFiles);
    await _saveFoldersToPrefs();
    notifyListeners();

    for (final op in queuedOps) {
      await CloudOpQueue.instance.enqueue(op, token: _hfToken);
    }
    return filesInFolder.length;
  }

  Future<void> deleteFolderKeepFiles(String folderName,
      {bool isVault = false}) async {
    final filesInFolder = _allFiles
        .where((f) =>
            f.isVault == isVault &&
            !f.isDeleted &&
            (f.folderName != null &&
                collectionNameKey(f.folderName!) ==
                    collectionNameKey(folderName)))
        .toList();
    if (filesInFolder.isNotEmpty) {
      await moveFilesToFolder(filesInFolder, null);
    }
    // Also clean any trash items still referencing this folder name so the deleted folder never resurrects
    _folders.removeWhere((f) =>
        f.isVault == isVault &&
        collectionNameKey(f.name) == collectionNameKey(folderName));
    await _saveFoldersToPrefs();
    // Delete any hidden .keep / folder placeholder on HF if present
    final targetRepo = isVault ? vaultRepoId : _repoId;
    if (targetRepo.isNotEmpty) {
      final slug = HfService.collectionSegment(folderName);
      final prefix = isVault ? 'vault/folders/$slug' : 'folders/$slug';
      await CloudOpQueue.instance.enqueue(
        PendingCloudOp(
          id: 'delfolder_${DateTime.now().microsecondsSinceEpoch}',
          type: CloudMutationType.delete,
          sourceRepo: targetRepo,
          targetRepo: targetRepo,
          oldPath: '$prefix/.keep',
          deletePaths: ['$prefix/.keep'],
          commitMessage: 'Sync cloud storage',
          filename: folderName,
          isVaultTarget: isVault,
          createdAtMs: DateTime.now().millisecondsSinceEpoch,
        ),
        token: _hfToken,
      );
    }
    notifyListeners();
  }

  /// Deletes a folder directly and moves any files inside it to Recently Deleted.
  Future<int> deleteFolderAndTrashFiles(
    String folderName, {
    bool isVault = false,
  }) async {
    final filesInFolder = _allFiles
        .where((f) =>
            f.isVault == isVault &&
            !f.isDeleted &&
            f.folderName != null &&
            collectionNameKey(f.folderName!) ==
                collectionNameKey(folderName))
        .toList();
    _folders.removeWhere((f) =>
        f.isVault == isVault &&
        collectionNameKey(f.name) == collectionNameKey(folderName));
    await _saveFoldersToPrefs();
    if (filesInFolder.isNotEmpty) {
      await deleteFiles(filesInFolder, permanent: false);
    }
    final targetRepo = isVault ? vaultRepoId : _repoId;
    if (targetRepo.isNotEmpty) {
      final slug = HfService.collectionSegment(folderName);
      final prefix = isVault ? 'vault/folders/$slug' : 'folders/$slug';
      await CloudOpQueue.instance.enqueue(
        PendingCloudOp(
          id: 'delfolder_${DateTime.now().microsecondsSinceEpoch}',
          type: CloudMutationType.delete,
          sourceRepo: targetRepo,
          targetRepo: targetRepo,
          oldPath: '$prefix/.keep',
          deletePaths: ['$prefix/.keep'],
          commitMessage: 'Sync cloud storage',
          filename: folderName,
          isVaultTarget: isVault,
          createdAtMs: DateTime.now().millisecondsSinceEpoch,
        ),
        token: _hfToken,
      );
    }
    notifyListeners();
    return filesInFolder.length;
  }

  /// Dummy seeding disabled permanently so Cloud Storage always shows real usage only.
  void seedStudioDemoMediaIfEmpty() {}

  Future<void> renameFolder(
    String oldName,
    String newName, {
    bool isVault = false,
  }) async {
    final oldKey = collectionNameKey(oldName);
    final cleanNew = newName.trim();
    final newKey = collectionNameKey(cleanNew);
    if (oldKey.isEmpty || newKey.isEmpty || oldKey == newKey) return;
    _mutationEpoch++;

    // 1. Update saved folder list
    bool foundSaved = false;
    for (int i = 0; i < _folders.length; i++) {
      final f = _folders[i];
      if (f.isVault == isVault && collectionNameKey(f.name) == oldKey) {
        _folders[i] = FolderItem(
          id: 'fld_${isVault ? 'vault_' : ''}${newKey.replaceAll(' ', '_')}',
          name: cleanNew,
          parentId: f.parentId,
          isVault: f.isVault,
          createdAt: f.createdAt,
          itemCount: f.itemCount,
        );
        foundSaved = true;
      }
    }
    if (!foundSaved) {
      createFolder(cleanNew, isVault: isVault);
    }

    // 2. Move all files inside old folder to new folder path (and queue HF commit)
    final sanitizedNew = HfService.collectionSegment(cleanNew);
    final targetRepo = isVault ? vaultRepoId : _repoId;
    final queuedOps = <PendingCloudOp>[];

    for (int i = 0; i < _allFiles.length; i++) {
      final f = _allFiles[i];
      if (f.isVault == isVault &&
          !f.isDeleted &&
          f.folderName != null &&
          collectionNameKey(f.folderName!) == collectionNameKey(oldName)) {
        final rawNewPath = isVault
            ? 'vault/folders/$sanitizedNew/${f.filename}'
            : 'folders/$sanitizedNew/${f.filename}';
        final newPath = _uniqueTargetPath(
          rawNewPath,
          isVault: isVault,
          excludePath: f.path,
        );
        final newName =
            newPath.contains('/') ? newPath.split('/').last : newPath;
        final updatedDownload = f.downloadUrl.startsWith('assets/')
            ? f.downloadUrl
            : 'https://huggingface.co/datasets/$targetRepo/resolve/main/${_encodeHfResolvePath(newPath)}';
        final updated = f.copyWith(
          id: isVault ? 'v:$newPath' : newPath,
          filename: newName,
          path: newPath,
          downloadUrl: updatedDownload,
        );
        _allFiles[i] = updated;
        _syncTransientMutation(f.path,
            oldId: f.id, newPath: newPath, updatedFile: updated);

        if (targetRepo.isNotEmpty && !f.downloadUrl.startsWith('assets/')) {
          queuedOps.add(PendingCloudOp(
            id: 'rnf_${DateTime.now().microsecondsSinceEpoch}_${newPath.hashCode}',
            type: CloudMutationType.move,
            sourceRepo: targetRepo,
            targetRepo: targetRepo,
            oldPath: f.path,
            newPath: newPath,
            commitMessage: 'Sync cloud storage',
            filename: newName,
            isVaultTarget: isVault,
            createdAtMs: DateTime.now().millisecondsSinceEpoch,
          ));
        }
      }
    }

    // 3. Migrate folder view mode, series flag, and last watched pointer
    if (_folderViewModes.containsKey(oldKey)) {
      _folderViewModes[newKey] = _folderViewModes.remove(oldKey)!;
    }
    if (_folderSeriesOverrides.containsKey(oldKey)) {
      _folderSeriesOverrides[newKey] = _folderSeriesOverrides.remove(oldKey)!;
    }
    if (_lastWatchedByFolder.containsKey(oldKey)) {
      _lastWatchedByFolder[newKey] = _lastWatchedByFolder.remove(oldKey)!;
    }

    await _saveCloudFilesCache(_allFiles);
    notifyListeners();
    await _saveFoldersToPrefs();
    for (final op in queuedOps) {
      await CloudOpQueue.instance.enqueue(op, token: _hfToken);
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          'gallery_folder_modes_v1', jsonEncode(_folderViewModes));
      await prefs.setString(
          'gallery_folder_series_v1', jsonEncode(_folderSeriesOverrides));
      await prefs.setString(
          'studio_last_watched_v1', jsonEncode(_lastWatchedByFolder));
    } catch (_) {}
  }

  void createFolder(String folderName, {bool isVault = false}) {
    final cleanName = folderName.trim();
    if (cleanName.isEmpty) return;
    final exists = _folders.any(
      (f) =>
          f.isVault == isVault &&
          f.name.toLowerCase() == cleanName.toLowerCase(),
    );
    if (!exists) {
      _folders.insert(
        0,
        FolderItem(
          id: 'fld_${isVault ? 'vault_' : ''}${cleanName.toLowerCase().replaceAll(' ', '_')}',
          name: cleanName,
          isVault: isVault,
          createdAt: DateTime.now(),
          itemCount: 0,
        ),
      );
      _saveFoldersToPrefs();
      notifyListeners();
    }
  }
}
