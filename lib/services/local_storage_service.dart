import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/cloud_file.dart';

/// Item representing a real file downloaded onto local device storage.
class LocalDownloadItem {
  final String id;
  final String fileName;
  final String filePath;
  final int fileSize;
  final DateTime downloadedAt;
  final String mimeType;

  const LocalDownloadItem({
    required this.id,
    required this.fileName,
    required this.filePath,
    required this.fileSize,
    required this.downloadedAt,
    this.mimeType = '',
  });

  String get extension {
    final dot = fileName.lastIndexOf('.');
    if (dot <= 0 || dot >= fileName.length - 1) return '';
    return fileName.substring(dot + 1).toLowerCase();
  }

  String get formattedSize {
    if (fileSize < 1024) return '$fileSize B';
    if (fileSize < 1024 * 1024) {
      return '${(fileSize / 1024).toStringAsFixed(1)} KB';
    }
    if (fileSize < 1024 * 1024 * 1024) {
      return '${(fileSize / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(fileSize / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'fileName': fileName,
        'filePath': filePath,
        'fileSize': fileSize,
        'downloadedAt': downloadedAt.toIso8601String(),
        'mimeType': mimeType,
      };

  factory LocalDownloadItem.fromJson(Map<String, dynamic> json) =>
      LocalDownloadItem(
        id: json['id'] as String? ?? '',
        fileName: json['fileName'] as String? ?? '',
        filePath: json['filePath'] as String? ?? '',
        fileSize: json['fileSize'] as int? ?? 0,
        downloadedAt: json['downloadedAt'] != null
            ? DateTime.tryParse(json['downloadedAt'] as String) ??
                DateTime.now()
            : DateTime.now(),
        mimeType: json['mimeType'] as String? ?? '',
      );
}

/// Service managing and scanning real downloaded files on the device disk.
class LocalStorageService extends ChangeNotifier {
  static final LocalStorageService instance = LocalStorageService._internal();
  factory LocalStorageService() => instance;
  LocalStorageService._internal();

  static const String _storageKey = 'cloudex_local_downloads_v1';

  static String inferMimeType(String fileName) {
    final dot = fileName.lastIndexOf('.');
    final ext = (dot > 0 && dot < fileName.length - 1)
        ? fileName.substring(dot + 1).toLowerCase()
        : '';
    switch (ext) {
      case 'mp4':
      case 'mov':
      case 'mkv':
      case 'webm':
      case 'avi':
        return 'video/$ext';
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      case 'png':
      case 'webp':
      case 'gif':
      case 'heic':
        return 'image/$ext';
      case 'mp3':
        return 'audio/mpeg';
      case 'm4a':
      case 'aac':
      case 'flac':
      case 'wav':
      case 'ogg':
      case 'btxm':
        return 'audio/$ext';
      case 'pdf':
        return 'application/pdf';
      case 'zip':
      case 'btx':
        return 'application/zip';
      case 'apk':
        return 'application/vnd.android.package-archive';
      default:
        return 'application/octet-stream';
    }
  }

  static String _normPathKey(String p) => p.replaceAll('\\', '/').trim();

  /// Resolves the preferred CloudeX download directory on the current device.
  Future<Directory> resolveDeviceDownloadDirectory() async {
    if (!kIsWeb && Platform.isAndroid) {
      final dedicated = Directory('/storage/emulated/0/Download/CloudeX');
      try {
        if (!await dedicated.exists()) {
          await dedicated.create(recursive: true);
        }
        return dedicated;
      } catch (_) {}
      final sysDownload = Directory('/storage/emulated/0/Download');
      if (await sysDownload.exists()) {
        return sysDownload;
      }
      final extDir = await getExternalStorageDirectory();
      if (extDir != null) {
        final appDl = Directory('${extDir.path}/CloudeX');
        try {
          if (!await appDl.exists()) await appDl.create(recursive: true);
          return appDl;
        } catch (_) {
          return extDir;
        }
      }
    }
    final docs = await getApplicationDocumentsDirectory();
    final sub = Directory('${docs.path}/CloudeX_Downloads');
    if (!await sub.exists()) {
      await sub.create(recursive: true);
    }
    return sub;
  }

  /// Retrieves all real downloaded files on the device by combining registered
  /// downloads (verified with live `FileStat` byte size & timestamp) with a live
  /// filesystem scan of CloudeX download directories on the device.
  Future<List<LocalDownloadItem>> getDownloads({
    List<Directory>? extraScanDirs,
    Set<String>? knownCloudFileNames,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getStringList(_storageKey) ?? [];
      final byPath = <String, LocalDownloadItem>{};
      final validRaw = <String>[];

      for (final itemStr in raw) {
        try {
          final map = jsonDecode(itemStr) as Map<String, dynamic>;
          final parsed = LocalDownloadItem.fromJson(map);
          if (kIsWeb) {
            byPath[parsed.filePath] = parsed;
            validRaw.add(itemStr);
            continue;
          }
          final f = File(parsed.filePath);
          if (f.existsSync()) {
            final stat = f.statSync();
            final realSize = stat.size > 0 ? stat.size : parsed.fileSize;
            final updated = LocalDownloadItem(
              id: parsed.id,
              fileName: parsed.fileName.isNotEmpty
                  ? parsed.fileName
                  : f.uri.pathSegments.last,
              filePath: f.path,
              fileSize: realSize,
              downloadedAt: parsed.downloadedAt,
              mimeType: parsed.mimeType.isNotEmpty
                  ? parsed.mimeType
                  : inferMimeType(parsed.fileName),
            );
            byPath[_normPathKey(f.path)] = updated;
            validRaw.add(jsonEncode(updated.toJson()));
          }
        } catch (_) {}
      }

      if (validRaw.length != raw.length) {
        await prefs.setStringList(_storageKey, validRaw);
      }

      if (!kIsWeb) {
        final dedicatedDirs = <Directory>[
          if (extraScanDirs != null) ...extraScanDirs,
        ];
        List<Directory> sharedDownloadDirs = const [];
        if (extraScanDirs == null) {
          if (Platform.isAndroid) {
            dedicatedDirs.addAll([
              Directory('/storage/emulated/0/Download/CloudeX'),
              Directory('/storage/emulated/0/Movies/CloudeX'),
              Directory('/storage/emulated/0/Pictures/CloudeX'),
              Directory('/storage/emulated/0/Music/CloudeX'),
            ]);
            sharedDownloadDirs = [Directory('/storage/emulated/0/Download')];
            try {
              final ext = await getExternalStorageDirectory();
              if (ext != null) {
                dedicatedDirs.add(Directory('${ext.path}/CloudeX'));
                dedicatedDirs.add(Directory('${ext.path}/Download'));
                dedicatedDirs.add(Directory('${ext.path}/Download/CloudeX'));
              }
            } catch (_) {}
          }
          try {
            final docs = await getApplicationDocumentsDirectory();
            dedicatedDirs.add(Directory('${docs.path}/CloudeX_Downloads'));
            dedicatedDirs.add(Directory('${docs.path}/downloads'));
          } catch (_) {}
        }

        void absorbDirectory(Directory dir, {required bool requireKnownMatch}) {
          try {
            if (!dir.existsSync()) return;
            for (final entity in dir.listSync(followLinks: false)) {
              if (entity is! File) continue;
              final key = _normPathKey(entity.path);
              if (byPath.containsKey(key)) continue;
              final name = entity.uri.pathSegments.isNotEmpty
                  ? entity.uri.pathSegments.last
                  : entity.path.split(Platform.pathSeparator).last;
              final lowerName = name.toLowerCase();
              if (lowerName.endsWith('.resume.json') || lowerName.endsWith('.part')) {
                try {
                  entity.deleteSync();
                } catch (_) {}
                continue;
              }
              if (name.isEmpty ||
                  name.startsWith('.') ||
                  lowerName.endsWith('.tmp') ||
                  lowerName.endsWith('.crdownload') ||
                  lowerName.endsWith('.json')) {
                continue;
              }
              if (requireKnownMatch) {
                final low = name.toLowerCase();
                final isCloudexNamed = low.startsWith('cloudex_') ||
                    low.endsWith('.btx') ||
                    low.endsWith('.btxm');
                final matchesCloud =
                    knownCloudFileNames != null &&
                    knownCloudFileNames.contains(low);
                if (!isCloudexNamed && !matchesCloud) continue;
              }
              final stat = entity.statSync();
              if (stat.size <= 0) continue;
              byPath[key] = LocalDownloadItem(
                id: 'disk:$key',
                fileName: name,
                filePath: entity.path,
                fileSize: stat.size,
                downloadedAt: stat.modified,
                mimeType: inferMimeType(name),
              );
            }
          } catch (_) {}
        }

        for (final dir in dedicatedDirs) {
          absorbDirectory(dir, requireKnownMatch: false);
        }
        for (final dir in sharedDownloadDirs) {
          absorbDirectory(dir, requireKnownMatch: true);
        }
      }

      final list = byPath.values.toList()
        ..sort((a, b) => b.downloadedAt.compareTo(a.downloadedAt));
      return list;
    } catch (e) {
      debugPrint('Error loading local downloads: $e');
      return [];
    }
  }

  /// Register a successful download with its actual on-disk byte size.
  Future<void> registerDownload({
    required CloudFile file,
    required String localPath,
    int? actualSizeBytes,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getStringList(_storageKey) ?? [];
      int resolvedSize = actualSizeBytes ?? file.size;
      if (!kIsWeb && resolvedSize <= 0) {
        final f = File(localPath);
        if (f.existsSync()) {
          resolvedSize = f.lengthSync();
        }
      }

      final newItem = LocalDownloadItem(
        id: file.id,
        fileName: file.filename,
        filePath: localPath,
        fileSize: resolvedSize,
        downloadedAt: DateTime.now(),
        mimeType: file.mimeType.isNotEmpty
            ? file.mimeType
            : inferMimeType(file.filename),
      );

      final normTarget = _normPathKey(localPath);
      final updatedRaw = raw.where((s) {
        try {
          final m = jsonDecode(s) as Map<String, dynamic>;
          final existingPath = _normPathKey((m['filePath'] ?? '').toString());
          return m['id'] != file.id && existingPath != normTarget;
        } catch (_) {
          return true;
        }
      }).toList();

      updatedRaw.insert(0, jsonEncode(newItem.toJson()));
      await prefs.setStringList(_storageKey, updatedRaw);
      notifyListeners();
    } catch (e) {
      debugPrint('Error registering download: $e');
    }
  }

  /// Delete file from device disk without deleting it from cloud storage.
  Future<bool> deleteFromDevice(String filePath) async {
    try {
      if (!kIsWeb) {
        final file = File(filePath);
        if (file.existsSync()) {
          file.deleteSync();
        }
      }

      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getStringList(_storageKey) ?? [];
      final normTarget = _normPathKey(filePath);
      final updatedRaw = raw.where((s) {
        try {
          final m = jsonDecode(s) as Map<String, dynamic>;
          return _normPathKey((m['filePath'] ?? '').toString()) != normTarget;
        } catch (_) {
          return true;
        }
      }).toList();

      await prefs.setStringList(_storageKey, updatedRaw);
      notifyListeners();
      return true;
    } catch (e) {
      debugPrint('Error deleting local file: $e');
      return false;
    }
  }

  /// Calculate total bytes of files stored on device.
  Future<int> getTotalLocalBytes() async {
    final items = await getDownloads();
    return items.fold<int>(0, (acc, item) => acc + item.fileSize);
  }

  /// Check if a cloud file has already been downloaded to device.
  Future<bool> isDownloaded(String fileId) async {
    final items = await getDownloads();
    return items.any((item) => item.id == fileId);
  }
}
