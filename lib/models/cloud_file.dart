String collectionNameKey(String name) => name
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[\\/]+'), '_')
    .replaceAll(RegExp(r'\s+'), '_');

class CloudFile {
  final String id;
  final String filename;
  final String path;
  final String mimeType;
  final String extension;
  final int size;
  final String? sha256;
  final String? gitOid;
  final String downloadUrl;
  final String? thumbnailUrl;
  final String? folderId;
  final DateTime createdAt;
  final DateTime modifiedAt;
  final bool hasVerifiedDate;
  final bool isVault;
  final bool isFavorite;
  final bool isDeleted;
  final DateTime? deletedAt;
  final int? duration;
  final int? durationMs;
  final String? mediaId;
  final int? width;
  final int? height;
  final double? aspectRatio;
  final int mediaRevision;
  final String sourceDevice;
  final String? aiSummary;
  final String? aiDescription;
  final List<String>? aiTags;
  final String? extractedText;
  final String? aiMatchReason;

  CloudFile({
    required this.id,
    required this.filename,
    required this.path,
    required this.mimeType,
    required this.extension,
    required this.size,
    this.sha256,
    this.gitOid,
    required this.downloadUrl,
    this.thumbnailUrl,
    this.folderId,
    required this.createdAt,
    required this.modifiedAt,
    this.hasVerifiedDate = true,
    this.isVault = false,
    this.isFavorite = false,
    this.isDeleted = false,
    this.deletedAt,
    this.duration,
    this.durationMs,
    this.mediaId,
    this.width,
    this.height,
    this.aspectRatio,
    this.mediaRevision = 1,
    this.sourceDevice = '',
    this.aiSummary,
    this.aiDescription,
    this.aiTags,
    this.extractedText,
    this.aiMatchReason,
  });

  /// True if this file is an internal album art / music cover, NOT a personal user photo
  bool get isMusicArtwork {
    final lowerPath = path.toLowerCase();
    final lowerName = filename.toLowerCase();
    return lowerPath.startsWith('music/covers/') ||
        lowerPath.contains('/covers/') ||
        lowerPath.startsWith('music/.album_art') ||
        lowerPath.contains('/.album_art') ||
        lowerName.contains('_cover.') ||
        lowerName.startsWith('cover.') ||
        lowerName.startsWith('album_art') ||
        lowerName == 'folder.jpg' ||
        lowerName == 'cover.jpg' ||
        lowerName == 'cover.png';
  }

  bool get isMedia =>
      (mimeType.startsWith('image/') || mimeType.startsWith('video/')) &&
      !isMusicArtwork;
  bool get isVideo => mimeType.startsWith('video/');
  bool get isAudio => mimeType.startsWith('audio/') || isBtxmPackage;
  bool get isBtxmPackage => extension.toLowerCase() == 'btxm';
  bool get isImage => mimeType.startsWith('image/') && !isMusicArtwork;
  bool get isDocument => const {
        'pdf',
        'doc',
        'docx',
        'txt',
        'xls',
        'xlsx',
        'ppt',
        'pptx',
        'csv',
        'md'
      }.contains(extension);

  bool get isCode => const {
        'dart',
        'js',
        'ts',
        'py',
        'html',
        'css',
        'cpp',
        'c',
        'java',
        'kt',
        'swift',
        'go',
        'rs',
        'sql',
        'json',
        'yaml',
        'xml',
        'apk'
      }.contains(extension);

  bool get isArchive => const {
        'zip',
        'rar',
        '7z',
        'tar',
        'gz',
        'bz2',
        'xz',
        'btx',
      }.contains(extension.toLowerCase());

  /// Extract custom folder name if path matches folders/<FolderName>/... or vault/folders/<FolderName>/...
  String? get folderName {
    if (path.startsWith('folders/')) {
      final parts = path.split('/');
      if (parts.length >= 3) {
        return _decodeCollectionSegment(parts[1]);
      }
    } else if (path.startsWith('vault/folders/')) {
      final parts = path.split('/');
      if (parts.length >= 4) {
        return _decodeCollectionSegment(parts[2]);
      }
    }
    return null;
  }

  /// Extract dedicated album name if path matches albums/<AlbumName>/... or vault/albums/<AlbumName>/...
  String? get albumName {
    if (path.startsWith('albums/')) {
      final parts = path.split('/');
      if (parts.length >= 3) {
        return _decodeCollectionSegment(parts[1]);
      }
    } else if (path.startsWith('vault/albums/')) {
      final parts = path.split('/');
      if (parts.length >= 4) {
        return _decodeCollectionSegment(parts[2]);
      }
    }
    return null;
  }

  static String _decodeCollectionSegment(String segment) {
    if (segment.startsWith('v2-')) {
      try {
        return Uri.decodeComponent(segment.substring(3));
      } catch (_) {
        return segment.substring(3);
      }
    }
    // Legacy paths replaced spaces and slashes with underscores.
    return segment.replaceAll('_', ' ');
  }

  /// Calculates days left before automatic permanent deletion (supports +30d extensions)
  int get daysRemainingInTrash {
    if (deletedAt == null) return 30;
    final diff = DateTime.now().difference(deletedAt!).inDays;
    return (30 - diff).clamp(0, 3650);
  }

  CloudFile copyWith({
    String? id,
    String? filename,
    String? path,
    String? mimeType,
    String? extension,
    int? size,
    String? sha256,
    String? gitOid,
    String? downloadUrl,
    String? thumbnailUrl,
    String? folderId,
    DateTime? createdAt,
    DateTime? modifiedAt,
    bool? hasVerifiedDate,
    bool? isVault,
    bool? isFavorite,
    bool? isDeleted,
    DateTime? deletedAt,
    int? duration,
    int? durationMs,
    String? mediaId,
    int? width,
    int? height,
    double? aspectRatio,
    int? mediaRevision,
    String? sourceDevice,
    String? aiSummary,
    String? aiDescription,
    List<String>? aiTags,
    String? extractedText,
    String? aiMatchReason,
  }) {
    return CloudFile(
      id: id ?? this.id,
      filename: filename ?? this.filename,
      path: path ?? this.path,
      mimeType: mimeType ?? this.mimeType,
      extension: extension ?? this.extension,
      size: size ?? this.size,
      sha256: sha256 ?? this.sha256,
      gitOid: gitOid ?? this.gitOid,
      downloadUrl: downloadUrl ?? this.downloadUrl,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
      folderId: folderId ?? this.folderId,
      createdAt: createdAt ?? this.createdAt,
      modifiedAt: modifiedAt ?? this.modifiedAt,
      hasVerifiedDate: hasVerifiedDate ?? this.hasVerifiedDate,
      isVault: isVault ?? this.isVault,
      isFavorite: isFavorite ?? this.isFavorite,
      isDeleted: isDeleted ?? this.isDeleted,
      deletedAt: deletedAt ?? this.deletedAt,
      duration: duration ?? this.duration,
      durationMs: durationMs ?? this.durationMs,
      mediaId: mediaId ?? this.mediaId,
      width: width ?? this.width,
      height: height ?? this.height,
      aspectRatio: aspectRatio ?? this.aspectRatio,
      mediaRevision: mediaRevision ?? this.mediaRevision,
      sourceDevice: sourceDevice ?? this.sourceDevice,
      aiSummary: aiSummary ?? this.aiSummary,
      aiDescription: aiDescription ?? this.aiDescription,
      aiTags: aiTags ?? this.aiTags,
      extractedText: extractedText ?? this.extractedText,
      aiMatchReason: aiMatchReason ?? this.aiMatchReason,
    );
  }

  factory CloudFile.fromHfTree(Map<String, dynamic> json, String repoId) {
    final path = json['path'] as String? ?? '';
    final filename = path.contains('/') ? path.split('/').last : path;
    final ext =
        filename.contains('.') ? filename.split('.').last.toLowerCase() : '';
    final isVault = path.startsWith('vault/') || filename.startsWith('.vault_');
    final isTrash = path.startsWith('trash/');

    String mime = 'application/octet-stream';
    if (['jpg', 'jpeg', 'png', 'webp', 'gif', 'heic', 'svg'].contains(ext)) {
      mime = 'image/$ext';
    } else if (['mp4', 'mov', 'mkv', 'webm', 'avi', '3gp'].contains(ext)) {
      mime = 'video/$ext';
    } else if (['mp3', 'wav', 'flac', 'm4a', 'aac', 'ogg', 'btxm']
        .contains(ext)) {
      mime = 'audio/$ext';
    } else if (['pdf'].contains(ext)) {
      mime = 'application/pdf';
    } else if (['doc', 'docx'].contains(ext)) {
      mime = 'application/msword';
    } else if (['xls', 'xlsx'].contains(ext)) {
      mime = 'application/vnd.ms-excel';
    } else if (['ppt', 'pptx'].contains(ext)) {
      mime = 'application/vnd.ms-powerpoint';
    } else if (['zip', 'rar', '7z', 'tar', 'gz'].contains(ext)) {
      mime = 'application/zip';
    } else if ([
      'txt',
      'md',
      'csv',
      'json',
      'ts',
      'js',
      'dart',
      'py',
      'yaml',
      'xml',
      'log'
    ].contains(ext)) {
      mime = 'text/plain';
    }

    final realSize = json['lfs'] != null && json['lfs']['size'] != null
        ? (json['lfs']['size'] as int)
        : (json['size'] is int ? json['size'] as int : 0);

    final encodedPath = Uri.encodeFull(path);
    final downloadUrl =
        'https://huggingface.co/datasets/$repoId/resolve/main/$encodedPath';

    DateTime? delDate;
    if (isTrash) {
      final segments = path.split('/');
      if (segments.length > 1 && segments[1].contains('_')) {
        final tsStr = segments[1].split('_').first;
        final ts = int.tryParse(tsStr);
        if (ts != null) {
          delDate = DateTime.fromMillisecondsSinceEpoch(ts);
        }
      }
      delDate ??= DateTime.now();
    }

    DateTime? commitDate;
    final lastCommit = json['lastCommit'];
    if (lastCommit is Map && lastCommit['date'] is String) {
      commitDate = DateTime.tryParse(lastCommit['date'] as String)?.toLocal();
    } else if (json['date'] is String) {
      commitDate = DateTime.tryParse(json['date'] as String)?.toLocal();
    } else if (json['createdAt'] is String) {
      commitDate = DateTime.tryParse(json['createdAt'] as String)?.toLocal();
    }

    final fallbackDate = DateTime.fromMillisecondsSinceEpoch(0);

    return CloudFile(
      id: path.isNotEmpty
          ? (isVault ? 'v:$path' : path)
          : (json['oid'] as String? ?? path),
      filename: filename,
      path: path,
      mimeType: mime,
      extension: ext,
      size: realSize,
      sha256: json['lfs'] != null ? json['lfs']['oid'] as String? : null,
      gitOid: json['oid'] as String?,
      downloadUrl: downloadUrl,
      thumbnailUrl: mime.startsWith('image/') ? downloadUrl : null,
      isVault: isVault,
      isDeleted: isTrash,
      deletedAt: delDate,
      createdAt: commitDate ?? fallbackDate,
      modifiedAt: commitDate ?? fallbackDate,
      hasVerifiedDate: commitDate != null,
    );
  }

  String get formattedSize {
    if (size < 1024) return '$size B';
    if (size < 1024 * 1024) return '${(size / 1024).toStringAsFixed(1)} KB';
    if (size < 1024 * 1024 * 1024) {
      return '${(size / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(size / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  /// Human-readable origin label describing where this file came from
  /// (Phone, Tablet, PC, Web, or an imported Link/App such as YouTube or TikTok).
  String get displaySourceLabel {
    final clean = sourceDevice.trim();
    if (clean.isNotEmpty && clean != 'Android Device') return clean;
    final lowerPath = path.toLowerCase();
    if (lowerPath.startsWith('pc/') || lowerPath.contains('/pc/')) return 'PC';
    if (downloadUrl.startsWith('file://')) return 'Phone (Local Cache)';
    return 'Cloud Sync';
  }

  String get formattedDuration {
    final totalMs = durationMs ?? (duration != null ? duration! * 1000 : 0);
    if (totalMs <= 0) return '0:00';
    final totalSeconds = (totalMs / 1000).round();
    final h = totalSeconds ~/ 3600;
    final m = (totalSeconds % 3600) ~/ 60;
    final s = totalSeconds % 60;
    if (h > 0) {
      return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'filename': filename,
      'path': path,
      'mimeType': mimeType,
      'extension': extension,
      'size': size,
      'sha256': sha256,
      'gitOid': gitOid,
      'downloadUrl': downloadUrl,
      'thumbnailUrl': thumbnailUrl,
      'folderId': folderId,
      'createdAt': createdAt.toIso8601String(),
      'modifiedAt': modifiedAt.toIso8601String(),
      'hasVerifiedDate': hasVerifiedDate,
      'isVault': isVault,
      'isFavorite': isFavorite,
      'isDeleted': isDeleted,
      'deletedAt': deletedAt?.toIso8601String(),
      'duration': duration,
      'durationMs': durationMs,
      'mediaId': mediaId,
      'width': width,
      'height': height,
      'aspectRatio': aspectRatio,
      'mediaRevision': mediaRevision,
      'sourceDevice': sourceDevice,
      'aiSummary': aiSummary,
      'aiDescription': aiDescription,
      'aiTags': aiTags,
      'extractedText': extractedText,
    };
  }

  factory CloudFile.fromJson(Map<String, dynamic> json) {
    return CloudFile(
      id: json['id'] as String? ?? '',
      filename: json['filename'] as String? ?? '',
      path: json['path'] as String? ?? '',
      mimeType: json['mimeType'] as String? ?? 'application/octet-stream',
      extension: json['extension'] as String? ?? '',
      size: json['size'] is int ? json['size'] as int : 0,
      sha256: json['sha256'] as String?,
      gitOid: json['gitOid'] as String?,
      downloadUrl: json['downloadUrl'] as String? ?? '',
      thumbnailUrl: json['thumbnailUrl'] as String?,
      folderId: json['folderId'] as String?,
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'] as String) ??
              DateTime.fromMillisecondsSinceEpoch(0)
          : DateTime.fromMillisecondsSinceEpoch(0),
      modifiedAt: json['modifiedAt'] != null
          ? DateTime.tryParse(json['modifiedAt'] as String) ??
              DateTime.fromMillisecondsSinceEpoch(0)
          : DateTime.fromMillisecondsSinceEpoch(0),
      hasVerifiedDate: json['hasVerifiedDate'] as bool? ??
          (json['createdAt'] != null &&
              DateTime.tryParse(json['createdAt'] as String) != null &&
              DateTime.tryParse(json['createdAt'] as String)!
                      .millisecondsSinceEpoch >
                  0),
      isVault: json['isVault'] as bool? ?? false,
      isFavorite: json['isFavorite'] as bool? ?? false,
      isDeleted: json['isDeleted'] as bool? ?? false,
      deletedAt: json['deletedAt'] != null
          ? DateTime.tryParse(json['deletedAt'] as String)
          : null,
      duration: json['duration'] as int?,
      durationMs: (json['durationMs'] as num?)?.toInt(),
      mediaId: json['mediaId'] as String?,
      width: (json['width'] as num?)?.toInt(),
      height: (json['height'] as num?)?.toInt(),
      aspectRatio: (json['aspectRatio'] as num?)?.toDouble(),
      mediaRevision: (json['mediaRevision'] as num?)?.toInt() ?? 1,
      sourceDevice: json['sourceDevice'] as String? ?? '',
      aiSummary: json['aiSummary'] as String?,
      aiDescription: json['aiDescription'] as String?,
      aiTags:
          (json['aiTags'] as List<dynamic>?)?.map((e) => e.toString()).toList(),
      extractedText: json['extractedText'] as String?,
    );
  }
}

class FolderItem {
  final String id;
  final String name;
  final String? parentId;
  final bool isVault;
  final DateTime createdAt;
  final int itemCount;

  FolderItem({
    required this.id,
    required this.name,
    this.parentId,
    this.isVault = false,
    required this.createdAt,
    this.itemCount = 0,
  });
}

class AlbumItem {
  final String id;
  final String name;
  final String coverUrl;
  final List<String> fileIds;
  final DateTime createdAt;

  AlbumItem({
    required this.id,
    required this.name,
    required this.coverUrl,
    required this.fileIds,
    required this.createdAt,
  });
}
