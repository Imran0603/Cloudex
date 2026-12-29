/// Structured media metadata record persisted for CloudeX Gallery & Media assets.
class MediaMetadataRecord {
  final String mediaId;
  final String mediaType;
  final String fileName;
  final String storagePath;
  final String thumbnailPath;
  final String metadataPath;
  final String mimeType;
  final int fileSize;
  final int durationMs;
  final int width;
  final int height;
  final double aspectRatio;
  final String codec;
  final String thumbnailStatus;
  final String metadataStatus;
  final int revision;
  final String sourceDevice;

  const MediaMetadataRecord({
    required this.mediaId,
    required this.mediaType,
    required this.fileName,
    required this.storagePath,
    this.thumbnailPath = '',
    this.metadataPath = '',
    this.mimeType = 'application/octet-stream',
    this.fileSize = 0,
    this.durationMs = 0,
    this.width = 0,
    this.height = 0,
    this.aspectRatio = 0.0,
    this.codec = '',
    this.thumbnailStatus = 'pending',
    this.metadataStatus = 'pending',
    this.revision = 1,
    this.sourceDevice = '',
  });

  /// Formats [durationMs] for Gallery display (`M:SS` / `MM:SS` or `H:MM:SS`).
  static String formatDurationMs(int durationMs) {
    if (durationMs <= 0) return '0:00';
    final totalSeconds = (durationMs / 1000).round();
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;
    if (hours > 0) {
      return '$hours:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
    }
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  String get formattedDuration => formatDurationMs(durationMs);

  MediaMetadataRecord copyWith({
    String? mediaId,
    String? mediaType,
    String? fileName,
    String? storagePath,
    String? thumbnailPath,
    String? metadataPath,
    String? mimeType,
    int? fileSize,
    int? durationMs,
    int? width,
    int? height,
    double? aspectRatio,
    String? codec,
    String? thumbnailStatus,
    String? metadataStatus,
    int? revision,
    String? sourceDevice,
  }) {
    return MediaMetadataRecord(
      mediaId: mediaId ?? this.mediaId,
      mediaType: mediaType ?? this.mediaType,
      fileName: fileName ?? this.fileName,
      storagePath: storagePath ?? this.storagePath,
      thumbnailPath: thumbnailPath ?? this.thumbnailPath,
      metadataPath: metadataPath ?? this.metadataPath,
      mimeType: mimeType ?? this.mimeType,
      fileSize: fileSize ?? this.fileSize,
      durationMs: durationMs ?? this.durationMs,
      width: width ?? this.width,
      height: height ?? this.height,
      aspectRatio: aspectRatio ?? this.aspectRatio,
      codec: codec ?? this.codec,
      thumbnailStatus: thumbnailStatus ?? this.thumbnailStatus,
      metadataStatus: metadataStatus ?? this.metadataStatus,
      revision: revision ?? this.revision,
      sourceDevice: sourceDevice ?? this.sourceDevice,
    );
  }

  Map<String, dynamic> toJson() => {
        'mediaId': mediaId,
        'mediaType': mediaType,
        'fileName': fileName,
        'storagePath': storagePath,
        'thumbnailPath': thumbnailPath,
        'metadataPath': metadataPath,
        'mimeType': mimeType,
        'fileSize': fileSize,
        'durationMs': durationMs,
        'width': width,
        'height': height,
        'aspectRatio': aspectRatio,
        'codec': codec,
        'thumbnailStatus': thumbnailStatus,
        'metadataStatus': metadataStatus,
        'revision': revision,
        if (sourceDevice.isNotEmpty) 'sourceDevice': sourceDevice,
      };

  factory MediaMetadataRecord.fromJson(Map<String, dynamic> json) {
    return MediaMetadataRecord(
      mediaId: json['mediaId']?.toString() ?? '',
      mediaType: json['mediaType']?.toString() ?? 'other',
      fileName: json['fileName']?.toString() ?? '',
      storagePath: json['storagePath']?.toString() ?? '',
      thumbnailPath: json['thumbnailPath']?.toString() ?? '',
      metadataPath: json['metadataPath']?.toString() ?? '',
      mimeType: json['mimeType']?.toString() ?? 'application/octet-stream',
      fileSize: (json['fileSize'] as num?)?.toInt() ?? 0,
      durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
      width: (json['width'] as num?)?.toInt() ?? 0,
      height: (json['height'] as num?)?.toInt() ?? 0,
      aspectRatio: (json['aspectRatio'] as num?)?.toDouble() ?? 0.0,
      codec: json['codec']?.toString() ?? '',
      thumbnailStatus: json['thumbnailStatus']?.toString() ?? 'pending',
      metadataStatus: json['metadataStatus']?.toString() ?? 'pending',
      revision: (json['revision'] as num?)?.toInt() ?? 1,
      sourceDevice: json['sourceDevice']?.toString() ?? '',
    );
  }
}

