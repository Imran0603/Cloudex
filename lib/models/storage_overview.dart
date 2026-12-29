import 'cloud_file.dart';

/// Sizes visible, active files in the connected dataset.
///
/// This is a file-list total, not the provider's account quota or historical
/// repository usage. Vault files and soft-deleted files stay out of the normal
/// storage view.
class StorageOverview {
  final int fileCount;
  final int totalBytes;
  final int photoCount;
  final int photoBytes;
  final int videoCount;
  final int videoBytes;
  final int audioCount;
  final int audioBytes;
  final int documentCount;
  final int documentBytes;
  final int archiveCount;
  final int archiveBytes;
  final int apkCount;
  final int apkBytes;
  final int otherCount;
  final int otherBytes;

  const StorageOverview({
    required this.fileCount,
    required this.totalBytes,
    required this.photoCount,
    required this.photoBytes,
    required this.videoCount,
    required this.videoBytes,
    required this.audioCount,
    required this.audioBytes,
    required this.documentCount,
    required this.documentBytes,
    required this.archiveCount,
    required this.archiveBytes,
    required this.apkCount,
    required this.apkBytes,
    required this.otherCount,
    required this.otherBytes,
  });

  factory StorageOverview.fromFiles(Iterable<CloudFile> source) {
    var fileCount = 0;
    var totalBytes = 0;
    var photoCount = 0;
    var photoBytes = 0;
    var videoCount = 0;
    var videoBytes = 0;
    var audioCount = 0;
    var audioBytes = 0;
    var documentCount = 0;
    var documentBytes = 0;
    var archiveCount = 0;
    var archiveBytes = 0;
    var apkCount = 0;
    var apkBytes = 0;
    var otherCount = 0;
    var otherBytes = 0;

    for (final file in source) {
      if (file.isDeleted || file.isVault) continue;
      final size = file.size < 0 ? 0 : file.size;
      fileCount++;
      totalBytes += size;

      if (file.isVideo) {
        videoCount++;
        videoBytes += size;
      } else if (file.isImage && !file.isMusicArtwork) {
        photoCount++;
        photoBytes += size;
      } else if (file.isAudio) {
        audioCount++;
        audioBytes += size;
      } else if (file.extension.toLowerCase() == 'apk') {
        apkCount++;
        apkBytes += size;
      } else if (const {'zip', 'rar', '7z', 'tar', 'gz'}
          .contains(file.extension.toLowerCase())) {
        archiveCount++;
        archiveBytes += size;
      } else if (file.isDocument) {
        documentCount++;
        documentBytes += size;
      } else {
        otherCount++;
        otherBytes += size;
      }
    }

    return StorageOverview(
      fileCount: fileCount,
      totalBytes: totalBytes,
      photoCount: photoCount,
      photoBytes: photoBytes,
      videoCount: videoCount,
      videoBytes: videoBytes,
      audioCount: audioCount,
      audioBytes: audioBytes,
      documentCount: documentCount,
      documentBytes: documentBytes,
      archiveCount: archiveCount,
      archiveBytes: archiveBytes,
      apkCount: apkCount,
      apkBytes: apkBytes,
      otherCount: otherCount,
      otherBytes: otherBytes,
    );
  }

  static String formatBytes(int bytes) {
    if (bytes < 0) return '—';
    if (bytes < 1024) return '$bytes B';
    const units = ['KB', 'MB', 'GB', 'TB'];
    var value = bytes / 1024;
    var unit = 0;
    while (value >= 1024 && unit < units.length - 1) {
      value /= 1024;
      unit++;
    }
    return '${value.toStringAsFixed(value >= 100 ? 0 : 1)} ${units[unit]}';
  }
}
