import '../models/cloud_file.dart';

/// Destination module after importing or receiving a file (Part 14.2).
enum ClassifiedDestination {
  photosGallery,
  videosGallery,
  musicStudio,
  lyricsEngine,
  documentsManager,
  codeManager,
  archivesManager,
  cloudexLearnBtx,
  otherFiles,
}

class FileClassificationResult {
  final String filename;
  final String extension;
  final String mimeType;
  final String targetRepositoryPath;
  final ClassifiedDestination destination;
  final String categoryLabel;

  const FileClassificationResult({
    required this.filename,
    required this.extension,
    required this.mimeType,
    required this.targetRepositoryPath,
    required this.destination,
    required this.categoryLabel,
  });
}

/// Centralized file classification & routing engine (Part 14).
class FileClassificationService {
  static const Set<String> imageExtensions = {
    'jpg',
    'jpeg',
    'png',
    'webp',
    'heic',
    'gif',
    'svg',
    'raw',
    'bmp',
  };

  static const Set<String> videoExtensions = {
    'mp4',
    'mov',
    'mkv',
    'webm',
    'avi',
    '3gp',
    'flv',
    'm4v',
  };

  static const Set<String> audioExtensions = {
    'mp3',
    'wav',
    'flac',
    'm4a',
    'aac',
    'ogg',
    'wma',
    'opus',
  };

  static const Set<String> lyricsExtensions = {
    'lrc',
    'elrc',
    'srt',
    'vtt',
  };

  static const Set<String> documentExtensions = {
    'pdf',
    'doc',
    'docx',
    'odt',
    'rtf',
    'ppt',
    'pptx',
    'odp',
    'xls',
    'xlsx',
    'csv',
    'ods',
    'txt',
    'md',
  };

  static const Set<String> codeExtensions = {
    'dart',
    'ts',
    'js',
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
    'yml',
    'xml',
  };

  static const Set<String> archiveExtensions = {
    'zip',
    'rar',
    '7z',
    'tar',
    'gz',
    'bz2',
    'iso',
  };

  static FileClassificationResult classify(
    String filename, {
    bool isVault = false,
    String? customFolder,
  }) {
    final cleanName = filename.trim();
    final ext = cleanName.contains('.')
        ? cleanName.split('.').last.toLowerCase()
        : '';

    String folderPrefix = '';
    if (isVault) {
      folderPrefix = 'vault/';
    } else if (customFolder != null && customFolder.trim().isNotEmpty) {
      final safe = customFolder.trim().replaceAll(' ', '_');
      folderPrefix = 'folders/$safe/';
    }

    if (ext == 'btx') {
      return FileClassificationResult(
        filename: cleanName,
        extension: ext,
        mimeType: 'application/x-bytex-package',
        targetRepositoryPath:
            folderPrefix.isNotEmpty ? '$folderPrefix$cleanName' : 'packages/$cleanName',
        destination: ClassifiedDestination.cloudexLearnBtx,
        categoryLabel: 'BTX Learning Package',
      );
    }

    if (imageExtensions.contains(ext)) {
      return FileClassificationResult(
        filename: cleanName,
        extension: ext,
        mimeType: 'image/$ext',
        targetRepositoryPath:
            folderPrefix.isNotEmpty ? '$folderPrefix$cleanName' : 'photos/$cleanName',
        destination: ClassifiedDestination.photosGallery,
        categoryLabel: 'Photo / Image',
      );
    }

    if (videoExtensions.contains(ext)) {
      return FileClassificationResult(
        filename: cleanName,
        extension: ext,
        mimeType: 'video/$ext',
        targetRepositoryPath:
            folderPrefix.isNotEmpty ? '$folderPrefix$cleanName' : 'videos/$cleanName',
        destination: ClassifiedDestination.videosGallery,
        categoryLabel: 'Video',
      );
    }

    if (audioExtensions.contains(ext)) {
      return FileClassificationResult(
        filename: cleanName,
        extension: ext,
        mimeType: 'audio/$ext',
        targetRepositoryPath:
            folderPrefix.isNotEmpty ? '$folderPrefix$cleanName' : 'music/$cleanName',
        destination: ClassifiedDestination.musicStudio,
        categoryLabel: 'Audio / Music Studio',
      );
    }

    if (lyricsExtensions.contains(ext)) {
      return FileClassificationResult(
        filename: cleanName,
        extension: ext,
        mimeType: 'text/plain',
        targetRepositoryPath: folderPrefix.isNotEmpty
            ? '$folderPrefix$cleanName'
            : 'music/lyrics/$cleanName',
        destination: ClassifiedDestination.lyricsEngine,
        categoryLabel: 'Synced Lyrics',
      );
    }

    if (documentExtensions.contains(ext)) {
      String sub = 'text';
      if (ext == 'pdf') {
        sub = 'pdf';
      } else if ({'doc', 'docx', 'odt', 'rtf'}.contains(ext)) {
        sub = 'word';
      } else if ({'ppt', 'pptx', 'odp'}.contains(ext)) {
        sub = 'ppt';
      } else if ({'xls', 'xlsx', 'csv', 'ods'}.contains(ext)) {
        sub = 'excel';
      }
      return FileClassificationResult(
        filename: cleanName,
        extension: ext,
        mimeType: ext == 'pdf' ? 'application/pdf' : 'text/plain',
        targetRepositoryPath: folderPrefix.isNotEmpty
            ? '$folderPrefix$cleanName'
            : 'documents/$sub/$cleanName',
        destination: ClassifiedDestination.documentsManager,
        categoryLabel: 'Document',
      );
    }

    if (codeExtensions.contains(ext)) {
      return FileClassificationResult(
        filename: cleanName,
        extension: ext,
        mimeType: 'text/plain',
        targetRepositoryPath:
            folderPrefix.isNotEmpty ? '$folderPrefix$cleanName' : 'code/$cleanName',
        destination: ClassifiedDestination.codeManager,
        categoryLabel: 'Source Code',
      );
    }

    if (archiveExtensions.contains(ext)) {
      return FileClassificationResult(
        filename: cleanName,
        extension: ext,
        mimeType: 'application/zip',
        targetRepositoryPath:
            folderPrefix.isNotEmpty ? '$folderPrefix$cleanName' : 'archives/$cleanName',
        destination: ClassifiedDestination.archivesManager,
        categoryLabel: 'Archive',
      );
    }

    return FileClassificationResult(
      filename: cleanName,
      extension: ext,
      mimeType: 'application/octet-stream',
      targetRepositoryPath:
          folderPrefix.isNotEmpty ? '$folderPrefix$cleanName' : 'others/$cleanName',
      destination: ClassifiedDestination.otherFiles,
      categoryLabel: 'General File',
    );
  }

  static ClassifiedDestination classifyCloudFile(CloudFile file) {
    return classify(file.filename, isVault: file.isVault).destination;
  }
}

