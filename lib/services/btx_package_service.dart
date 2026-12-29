import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/btx_capability_registry.dart';
import '../models/flowchart_model.dart';
import '../models/quiz_learning_model.dart';
import '../widgets/safe_svg_renderer.dart';
import 'btx/btx_media_slots.dart';
import 'btx_normalization_layer.dart';
import 'hf_service.dart';

export 'btx/btx_media_slots.dart' show BtxMediaSlot;

enum BtxValidationStatus { valid, validWithWarnings, invalid }

enum BtxDuplicateResolution { replace, importAsCopy, cancel }

enum BtxContainerFormat { btx, zip, otherArchive, unknown }

enum BtxMediaStatus {
  available,
  missing,
  unsupportedFormat,
  corrupted,
  notPlayable,
}

class BtxMediaCheckItem {
  final String path;
  final String mediaType; // 'image' | 'video' | 'audio' | 'document'
  final BtxMediaStatus status;
  final String? reason;

  const BtxMediaCheckItem({
    required this.path,
    required this.mediaType,
    required this.status,
    this.reason,
  });
}

class BtxForbiddenFileInfo {
  final String path;
  final String fileName;
  final String extension;
  final String reason;

  const BtxForbiddenFileInfo({
    required this.path,
    required this.fileName,
    required this.extension,
    required this.reason,
  });
}

class BtxSafeRepairResult {
  final bool success;
  final Uint8List? repairedBytes;
  final List<String> removedPaths;
  final BtxInspectionResult? inspection;
  final String? errorMessage;

  const BtxSafeRepairResult({
    required this.success,
    this.repairedBytes,
    this.removedPaths = const [],
    this.inspection,
    this.errorMessage,
  });
}

class BtxValidationFinding {
  final int stage;
  final String stageName;
  final String severity; // 'error' | 'warning' | 'info'
  final String message;
  final String? path;

  const BtxValidationFinding({
    required this.stage,
    required this.stageName,
    required this.severity,
    required this.message,
    this.path,
  });

  Map<String, dynamic> toJson() => {
        'stage': stage,
        'stageName': stageName,
        'severity': severity,
        'message': message,
        if (path != null) 'path': path,
      };
}

class BtxValidationLimits {
  final int maxPackageSizeBytes;
  final int maxExtractedSizeBytes;
  final int maxFileCount;
  final int maxMediaFileBytes;
  final int maxQuestionCount;
  final int maxJsonDocumentBytes;
  final double maxExpansionRatio;

  const BtxValidationLimits({
    this.maxPackageSizeBytes = 250 * 1024 * 1024,
    this.maxExtractedSizeBytes = 500 * 1024 * 1024,
    this.maxFileCount = 2000,
    this.maxMediaFileBytes = 100 * 1024 * 1024,
    this.maxQuestionCount = 1000,
    this.maxJsonDocumentBytes = 10 * 1024 * 1024,
    this.maxExpansionRatio = 50.0,
  });
}

class BtxValidationReport {
  final BtxValidationStatus status;
  final List<BtxValidationFinding> findings;
  final List<String> passedChecks;
  final List<BtxForbiddenFileInfo> forbiddenFiles;
  final BtxContainerFormat containerFormat;
  final bool canSafeRepair;
  final String? recommendation;
  final int lessonCount;
  final int quizCount;
  final int questionCount;
  final int declaredQuestionCount;
  final int rejectedQuestionCount;
  final int unsupportedQuestionCount;
  final int imageCount;
  final int videoCount;
  final int audioCount;
  final int documentCount;
  final int missingMediaCount;
  final List<String> missingMediaPaths;
  final List<BtxMediaCheckItem> mediaChecks;
  final bool isFullyBilingual;
  final int totalExpandedBytes;
  final int fileCount;

  const BtxValidationReport({
    required this.status,
    this.findings = const [],
    this.passedChecks = const [],
    this.forbiddenFiles = const [],
    this.containerFormat = BtxContainerFormat.unknown,
    this.canSafeRepair = false,
    this.recommendation,
    this.lessonCount = 0,
    this.quizCount = 0,
    this.questionCount = 0,
    this.declaredQuestionCount = 0,
    this.rejectedQuestionCount = 0,
    this.unsupportedQuestionCount = 0,
    this.imageCount = 0,
    this.videoCount = 0,
    this.audioCount = 0,
    this.documentCount = 0,
    this.missingMediaCount = 0,
    this.missingMediaPaths = const [],
    this.mediaChecks = const [],
    this.isFullyBilingual = false,
    this.totalExpandedBytes = 0,
    this.fileCount = 0,
  });

  List<BtxValidationFinding> get errors =>
      findings.where((f) => f.severity == 'error').toList();

  List<BtxValidationFinding> get warnings =>
      findings.where((f) => f.severity == 'warning').toList();

  List<BtxValidationFinding> get infos =>
      findings.where((f) => f.severity == 'info').toList();
}

class BtxFileEntry {
  final String path;
  final int size;
  final String sha256;
  final String? mimeType;

  const BtxFileEntry({
    required this.path,
    required this.size,
    required this.sha256,
    this.mimeType,
  });

  Map<String, dynamic> toJson() => {
        'path': path,
        'size': size,
        'sha256': sha256,
        if (mimeType != null) 'mimeType': mimeType,
      };

  factory BtxFileEntry.fromJson(Map<String, dynamic> json) {
    return BtxFileEntry(
      path: json['path']?.toString() ?? '',
      size: (json['size'] as num?)?.toInt() ?? 0,
      sha256: json['sha256']?.toString() ?? '',
      mimeType: json['mimeType']?.toString(),
    );
  }
}

/// Manifest structure for a `.btx` (Bytex Teaching eXchange) package (Spec v1.0).
class BtxManifest {
  final String format;
  final String formatVersion;
  final String packageId;
  final String packageType;
  final String title;
  final String description;
  final String language;
  final String subject;
  final String author;
  final String contentVersion;
  final String checksumAlgorithm;
  final Map<String, dynamic> generator;
  final String entryCourseFile;
  final List<BtxFileEntry> files;
  final List<String> assets;
  final Map<String, String> checksums;
  final String? contentSha256;
  final DateTime createdAt;

  String get version => formatVersion;

  const BtxManifest({
    required this.format,
    required String? formatVersion,
    required this.packageId,
    this.packageType = 'course',
    required this.title,
    this.description = '',
    this.language = 'en',
    required this.subject,
    required this.author,
    this.contentVersion = '1.0.0',
    this.checksumAlgorithm = 'SHA-256',
    this.generator = const {'name': 'CloudeX BTX Studio', 'version': '1.0'},
    this.entryCourseFile = 'course.json',
    this.files = const [],
    this.assets = const [],
    this.checksums = const {},
    this.contentSha256,
    required this.createdAt,
  }) : formatVersion = formatVersion ?? '1.0';

  Map<String, dynamic> toJson() => {
        'format': format,
        'formatVersion': formatVersion,
        'version': formatVersion,
        'packageId': packageId,
        'packageType': packageType,
        'title': title,
        'description': description,
        'language': language,
        'subject': subject,
        'author': author,
        'generator': generator,
        'contentVersion': contentVersion,
        'checksumAlgorithm': checksumAlgorithm,
        'entryCourseFile': entryCourseFile,
        'files': files.map((f) => f.toJson()).toList(),
        'assets': assets,
        if (checksums.isNotEmpty) 'checksums': checksums,
        if (contentSha256 != null) 'contentSha256': contentSha256,
        'createdAt': createdAt.toIso8601String(),
      };

  factory BtxManifest.fromJson(Map<String, dynamic> json) {
    final rawFiles = (json['files'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(BtxFileEntry.fromJson)
        .toList();
    final rawAssets = (json['assets'] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .toList();
    final rawChecksums = <String, String>{};
    if (json['checksums'] is Map) {
      (json['checksums'] as Map).forEach((k, v) {
        if (k != null && v != null) {
          rawChecksums[k.toString()] = v.toString();
        }
      });
    }
    final gen = json['generator'] is Map<String, dynamic>
        ? Map<String, dynamic>.from(json['generator'] as Map)
        : <String, dynamic>{
            'name': json['generator']?.toString() ?? 'External AI',
            'version': '1.0',
          };

    return BtxManifest(
      format: BtxLocalization.resolveDynamic(json['format']),
      formatVersion:
          BtxLocalization.resolveDynamic(json['formatVersion'] ?? json['version']),
      packageId: BtxLocalization.resolveDynamic(json['packageId']),
      packageType: BtxLocalization.resolveDynamic(json['packageType']).isNotEmpty
          ? BtxLocalization.resolveDynamic(json['packageType'])
          : 'course',
      title: BtxLocalization.resolveDynamic(json['title']),
      description: BtxLocalization.resolveDynamic(json['description']),
      language: json['language']?.toString() ?? 'en',
      subject: BtxLocalization.resolveDynamic(json['subject']).isNotEmpty
          ? BtxLocalization.resolveDynamic(json['subject'])
          : 'General',
      author: BtxLocalization.resolveDynamic(json['author']).isNotEmpty
          ? BtxLocalization.resolveDynamic(json['author'])
          : (gen['name']?.toString() ?? 'External Author'),
      contentVersion: json['contentVersion']?.toString() ?? '1.0.0',
      checksumAlgorithm: json['checksumAlgorithm']?.toString() ?? 'SHA-256',
      generator: gen,
      entryCourseFile: json['entryCourseFile']?.toString() ?? 'course.json',
      files: rawFiles,
      assets: rawAssets,
      checksums: rawChecksums,
      contentSha256: json['contentSha256']?.toString(),
      createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? '') ??
          DateTime.now(),
    );
  }
}

/// Metadata record for a package managed inside BTX Studio (Section 10).
class BtxPackageRecord {
  final String packageId;
  final String courseId;
  final String packageName;
  final String title;
  final String btxVersion;
  final String originalContentVersion;
  final String editedContentVersion;
  final int lessonCount;
  final int quizCount;
  final int questionCount;
  final int declaredQuestionCount;
  final int rejectedQuestionCount;
  final int unsupportedQuestionCount;
  final int imageCount;
  final int videoCount;
  final int audioCount;
  final int packageSizeBytes;
  final BtxValidationStatus validationStatus;
  final DateTime importedAt;
  final DateTime lastModifiedAt;
  final List<String> changeHistory;
  final bool syncedToCloud;

  const BtxPackageRecord({
    required this.packageId,
    required this.courseId,
    required this.packageName,
    required this.title,
    this.btxVersion = '1.0',
    this.originalContentVersion = '1.0.0',
    this.editedContentVersion = '1.0.0',
    this.lessonCount = 0,
    this.quizCount = 0,
    this.questionCount = 0,
    this.declaredQuestionCount = 0,
    this.rejectedQuestionCount = 0,
    this.unsupportedQuestionCount = 0,
    this.imageCount = 0,
    this.videoCount = 0,
    this.audioCount = 0,
    this.packageSizeBytes = 0,
    this.validationStatus = BtxValidationStatus.valid,
    required this.importedAt,
    required this.lastModifiedAt,
    this.changeHistory = const [],
    this.syncedToCloud = false,
  });

  BtxPackageRecord copyWith({
    String? title,
    String? editedContentVersion,
    int? lessonCount,
    int? quizCount,
    int? questionCount,
    int? imageCount,
    int? videoCount,
    int? audioCount,
    int? packageSizeBytes,
    BtxValidationStatus? validationStatus,
    DateTime? lastModifiedAt,
    List<String>? changeHistory,
    bool? syncedToCloud,
  }) {
    return BtxPackageRecord(
      packageId: packageId,
      courseId: courseId,
      packageName: packageName,
      title: title ?? this.title,
      btxVersion: btxVersion,
      originalContentVersion: originalContentVersion,
      editedContentVersion: editedContentVersion ?? this.editedContentVersion,
      lessonCount: lessonCount ?? this.lessonCount,
      quizCount: quizCount ?? this.quizCount,
      questionCount: questionCount ?? this.questionCount,
      imageCount: imageCount ?? this.imageCount,
      videoCount: videoCount ?? this.videoCount,
      audioCount: audioCount ?? this.audioCount,
      packageSizeBytes: packageSizeBytes ?? this.packageSizeBytes,
      validationStatus: validationStatus ?? this.validationStatus,
      importedAt: importedAt,
      lastModifiedAt: lastModifiedAt ?? this.lastModifiedAt,
      changeHistory: changeHistory ?? this.changeHistory,
      syncedToCloud: syncedToCloud ?? this.syncedToCloud,
    );
  }

  Map<String, dynamic> toJson() => {
        'packageId': packageId,
        'courseId': courseId,
        'packageName': packageName,
        'title': title,
        'btxVersion': btxVersion,
        'originalContentVersion': originalContentVersion,
        'editedContentVersion': editedContentVersion,
        'lessonCount': lessonCount,
        'quizCount': quizCount,
        'questionCount': questionCount,
        'imageCount': imageCount,
        'videoCount': videoCount,
        'audioCount': audioCount,
        'packageSizeBytes': packageSizeBytes,
        'validationStatus': validationStatus.name,
        'importedAt': importedAt.toIso8601String(),
        'lastModifiedAt': lastModifiedAt.toIso8601String(),
        'changeHistory': changeHistory,
        'syncedToCloud': syncedToCloud,
      };

  factory BtxPackageRecord.fromJson(Map<String, dynamic> json) {
    final statusName = json['validationStatus']?.toString() ?? 'valid';
    return BtxPackageRecord(
      packageId: json['packageId']?.toString() ?? '',
      courseId: json['courseId']?.toString() ?? '',
      packageName: json['packageName']?.toString() ?? 'package.btx',
      title: json['title']?.toString() ?? '',
      btxVersion: json['btxVersion']?.toString() ?? '1.0',
      originalContentVersion:
          json['originalContentVersion']?.toString() ?? '1.0.0',
      editedContentVersion:
          json['editedContentVersion']?.toString() ?? '1.0.0',
      lessonCount: (json['lessonCount'] as num?)?.toInt() ?? 0,
      quizCount: (json['quizCount'] as num?)?.toInt() ?? 0,
      questionCount: (json['questionCount'] as num?)?.toInt() ?? 0,
      imageCount: (json['imageCount'] as num?)?.toInt() ?? 0,
      videoCount: (json['videoCount'] as num?)?.toInt() ?? 0,
      audioCount: (json['audioCount'] as num?)?.toInt() ?? 0,
      packageSizeBytes: (json['packageSizeBytes'] as num?)?.toInt() ?? 0,
      validationStatus: BtxValidationStatus.values.firstWhere(
        (s) => s.name == statusName,
        orElse: () => BtxValidationStatus.valid,
      ),
      importedAt: DateTime.tryParse(json['importedAt']?.toString() ?? '') ??
          DateTime.now(),
      lastModifiedAt:
          DateTime.tryParse(json['lastModifiedAt']?.toString() ?? '') ??
              DateTime.now(),
      changeHistory: (json['changeHistory'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      syncedToCloud: json['syncedToCloud'] == true,
    );
  }
}

/// Validation & inspection result for a `.btx` or compatible `.zip` package before import.
class BtxInspectionResult {
  final bool isValid;
  final String? errorMessage;
  final BtxManifest? manifest;
  final LearningTopic? course;
  final Map<String, Uint8List> archiveFiles;
  final int totalBytes;
  final String packageSha256;
  final bool isDuplicateCourse;
  final BtxContainerFormat containerFormat;
  final List<BtxForbiddenFileInfo> forbiddenFiles;
  final bool canSafeRepair;
  final String? recommendation;
  final bool cloudSynced;
  final String? cloudSyncError;
  final BtxValidationReport report;

  const BtxInspectionResult({
    required this.isValid,
    this.errorMessage,
    this.manifest,
    this.course,
    this.archiveFiles = const {},
    this.totalBytes = 0,
    this.packageSha256 = '',
    this.isDuplicateCourse = false,
    this.containerFormat = BtxContainerFormat.unknown,
    this.forbiddenFiles = const [],
    this.canSafeRepair = false,
    this.recommendation,
    this.cloudSynced = false,
    this.cloudSyncError,
    this.report = const BtxValidationReport(status: BtxValidationStatus.invalid),
  });
}

/// BTX Package Engine: 15-stage Validator, Security Checks, Safe Package Repair,
/// Transactional Importer, Spec v1.0 Exporter, Media Resolver & General Storage Sync.
class BtxPackageService {
  static const _installedCoursesKey = 'cloudex_btx_installed_courses_v1';
  static const _packageRecordsKey = 'cloudex_btx_package_records_v1';
  static const int maxPackageSizeBytes = 250 * 1024 * 1024;
  static const Set<String> supportedBtxVersions = {'1.0', '1.1'};

  static const Set<String> _blockedExecutableExtensions = {
    'sh',
    'bash',
    'bat',
    'cmd',
    'ps1',
    'exe',
    'dll',
    'so',
    'dylib',
    'msi',
    'vbs',
    'js',
    'py',
    'pyc',
    'pyo',
    'php',
    'rb',
    'jar',
    'class',
    'wasm',
    'apk',
    'com',
    'scr',
  };

  static String _describeForbiddenExtension(String ext) {
    switch (ext) {
      case 'py':
      case 'pyc':
      case 'pyo':
        return 'This file contains executable Python code, which is not supported inside BTX educational packages.';
      case 'js':
      case 'vbs':
      case 'php':
      case 'rb':
        return 'This file contains an executable script, which is not permitted inside BTX educational packages.';
      case 'sh':
      case 'bash':
      case 'bat':
      case 'cmd':
      case 'ps1':
        return 'This file is a shell/command script, which is not permitted inside BTX educational packages.';
      case 'exe':
      case 'dll':
      case 'so':
      case 'dylib':
      case 'msi':
      case 'apk':
      case 'jar':
      case 'class':
      case 'wasm':
      case 'com':
      case 'scr':
        return 'This file is an executable binary or compiled program, which is not permitted inside BTX educational packages.';
      default:
        return 'This file contains unsupported executable content.';
    }
  }

  static bool _hasSuspiciousBinaryHeader(String ext, Uint8List bytes) {
    if (bytes.length < 4) return false;
    // Allow valid media/doc formats to have their own headers; check text/json/unknown extensions
    if (_imageExts.contains(ext) ||
        _videoExts.contains(ext) ||
        _audioExts.contains(ext) ||
        ext == 'pdf' ||
        ext == 'docx' ||
        ext == 'pptx') {
      return false;
    }
    // MZ (Windows PE), \x7FELF (Linux ELF), \x00asm (WASM), #! (Shebang script)
    if (bytes[0] == 0x4D && bytes[1] == 0x5A) return true;
    if (bytes[0] == 0x7F &&
        bytes[1] == 0x45 &&
        bytes[2] == 0x4C &&
        bytes[3] == 0x46) {
      return true;
    }
    if (bytes[0] == 0x00 &&
        bytes[1] == 0x61 &&
        bytes[2] == 0x73 &&
        bytes[3] == 0x6D) {
      return true;
    }
    if (bytes[0] == 0x23 && bytes[1] == 0x21) return true;
    return false;
  }

  static const Set<String> _imageExts = {'jpg', 'jpeg', 'png', 'webp', 'gif', 'svg'};
  static const Set<String> _videoExts = {'mp4', 'webm'};
  static const Set<String> _audioExts = {'mp3', 'm4a', 'wav', 'aac', 'ogg'};
  static const Set<String> _docExts = {'pdf', 'txt', 'md', 'docx', 'pptx'};

  static String? _mimeForExtension(String ext) {
    switch (ext) {
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      case 'png':
        return 'image/png';
      case 'webp':
        return 'image/webp';
      case 'gif':
        return 'image/gif';
      case 'svg':
        return 'image/svg+xml';
      case 'mp4':
        return 'video/mp4';
      case 'webm':
        return 'video/webm';
      case 'mp3':
        return 'audio/mpeg';
      case 'm4a':
        return 'audio/mp4';
      case 'wav':
        return 'audio/wav';
      case 'aac':
        return 'audio/aac';
      case 'ogg':
        return 'audio/ogg';
      case 'pdf':
        return 'application/pdf';
      case 'txt':
        return 'text/plain';
      case 'md':
        return 'text/markdown';
      case 'docx':
        return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
      case 'pptx':
        return 'application/vnd.openxmlformats-officedocument.presentationml.presentation';
      case 'json':
        return 'application/json';
      default:
        return null;
    }
  }

  /// Builds a standards-compliant BTX v1.0 PKZIP `.btx` archive from a [LearningTopic]
  /// including `manifest.json`, `course.json`, `lessons/`, `quizzes/`, `schemas/`,
  /// and optional binary `media/` assets, then validates the generated archive.
  static Uint8List buildBtxZipBytes({
    required LearningTopic course,
    String author = 'BYTEX Educator',
    String contentVersion = '1.0.0',
    Map<String, Uint8List>? extraAssets,
  }) {
    final rawEntries = <String, Uint8List>{};

    final courseJsonMap = course.toJson();
    courseJsonMap['courseId'] = course.id;
    courseJsonMap['objectives'] = course.keyNotes;
    courseJsonMap['difficulty'] = course.difficultyLevel;
    courseJsonMap['lessonIds'] =
        course.effectiveChapters.map((c) => c.id).toList();
    courseJsonMap['quizIds'] = [
      for (final ch in course.effectiveChapters) ...ch.assessments.map((a) => a.id),
      if (course.finalAssessment != null) course.finalAssessment!.id,
    ];

    rawEntries['course.json'] = Uint8List.fromList(
      utf8.encode(const JsonEncoder.withIndent('  ').convert(courseJsonMap)),
    );

    // Spec v1.0 lessons/ & quizzes/
    final chapters = course.effectiveChapters;
    for (int i = 0; i < chapters.length; i++) {
      final ch = chapters[i];
      final idx = (i + 1).toString().padLeft(3, '0');
      final chText = ch.noteBlocks
          .map((b) => [b.title, b.content, ...b.items]
              .where((s) => s.trim().isNotEmpty)
              .join('\n'))
          .where((s) => s.trim().isNotEmpty)
          .join('\n\n');
      final lessonDescription =
          chText.isNotEmpty ? chText : ch.description;
      final firstVideoUrl =
          ch.videoLessons.isNotEmpty ? ch.videoLessons.first.videoUrl : null;
      final lessonMap = {
        'lessonId': ch.id,
        'chapterNumber': ch.number,
        'title': ch.title,
        'description': lessonDescription,
        'learningObjectives': course.keyNotes,
        'sections': [
          {
            'title': ch.title,
            'content': lessonDescription,
          }
        ],
        'contentBlocks': [
          {'type': 'heading', 'text': ch.title},
          {'type': 'text', 'text': lessonDescription},
          if (firstVideoUrl != null && firstVideoUrl.isNotEmpty)
            {'type': 'video', 'url': firstVideoUrl},
        ],
        'relatedQuizIds': ch.assessments.map((a) => a.id).toList(),
      };
      rawEntries['lessons/lesson_$idx.json'] = Uint8List.fromList(
        utf8.encode(const JsonEncoder.withIndent('  ').convert(lessonMap)),
      );

      for (int qIdx = 0; qIdx < ch.assessments.length; qIdx++) {
        final quiz = ch.assessments[qIdx];
        final qPad = (i * 10 + qIdx + 1).toString().padLeft(3, '0');
        rawEntries['quizzes/quiz_$qPad.json'] = Uint8List.fromList(
          utf8.encode(const JsonEncoder.withIndent('  ').convert({
            'quizId': quiz.id,
            'title': quiz.title,
            'passingScore': 70,
            'xpReward': 50,
            'questions': quiz.questions.map((q) => q.toJson()).toList(),
          })),
        );
      }
    }

    if (course.questions.isNotEmpty) {
      rawEntries['quizzes/quiz_course_bank.json'] = Uint8List.fromList(
        utf8.encode(const JsonEncoder.withIndent('  ').convert({
          'quizId': 'quiz_${course.id}_bank',
          'title': '${course.title} Assessment',
          'passingScore': 70,
          'xpReward': 60,
          'questions': course.questions.map((q) => q.toJson()).toList(),
        })),
      );
    }

    rawEntries['schemas/btx_schema_version.json'] = Uint8List.fromList(
      utf8.encode(const JsonEncoder.withIndent('  ').convert({
        'format': 'BTX',
        'formatVersion': '1.0',
        'checksumAlgorithm': 'SHA-256',
      })),
    );

    if (extraAssets != null) {
      for (final entry in extraAssets.entries) {
        final cleanPath = entry.key.replaceAll('\\', '/');
        rawEntries[cleanPath] = entry.value;
      }
    }

    final fileEntries = <BtxFileEntry>[];
    for (final entry in rawEntries.entries) {
      final ext = entry.key.contains('.')
          ? entry.key.split('.').last.toLowerCase()
          : '';
      fileEntries.add(BtxFileEntry(
        path: entry.key,
        size: entry.value.length,
        sha256: sha256.convert(entry.value).toString(),
        mimeType: _mimeForExtension(ext),
      ));
    }

    final manifest = BtxManifest(
      format: 'BTX',
      formatVersion: '1.0',
      packageId: (course.packageId != null && course.packageId!.isNotEmpty)
          ? course.packageId!
          : 'btx_${course.id}',
      packageType: 'course',
      title: course.title,
      description: course.summary,
      language: 'en',
      subject: course.category,
      author: course.author ?? author,
      contentVersion: contentVersion,
      checksumAlgorithm: 'SHA-256',
      entryCourseFile: 'course.json',
      files: fileEntries,
      assets: rawEntries.keys.toList(),
      contentSha256: sha256.convert(rawEntries['course.json']!).toString(),
      createdAt: DateTime.now(),
    );

    final allEntries = <String, Uint8List>{
      'manifest.json': Uint8List.fromList(
        utf8.encode(const JsonEncoder.withIndent('  ').convert(manifest.toJson())),
      ),
      ...rawEntries,
    };

    return _encodePkZipStore(allEntries);
  }

  /// Exports a [LearningTopic] to a `.btx` file and verifies it passes validation
  /// before claiming success (Section 9).
  static Future<File> exportCourseToBtxFile({
    required LearningTopic course,
    required File destinationFile,
    String contentVersion = '1.0.0',
    Map<String, Uint8List>? extraAssets,
  }) async {
    final bytes = buildBtxZipBytes(
      course: course,
      contentVersion: contentVersion,
      extraAssets: extraAssets,
    );
    final check = inspectBtxBytes(bytes, fileName: destinationFile.path);
    if (!check.isValid) {
      throw StateError(
        'Exported BTX package failed validation: ${check.errorMessage}',
      );
    }
    await destinationFile.parent.create(recursive: true);
    await destinationFile.writeAsBytes(bytes, flush: true);
    return destinationFile;
  }

  /// Background isolate wrapper for inspecting `.btx` or `.zip` bytes without blocking UI.
  static Future<BtxInspectionResult> inspectBtxBytesAsync(
    Uint8List bytes, {
    Set<String> existingCourseIds = const {},
    String? fileName,
    BtxValidationLimits limits = const BtxValidationLimits(),
  }) {
    return Isolate.run(
      () => inspectBtxBytes(
        bytes,
        existingCourseIds: existingCourseIds,
        fileName: fileName,
        limits: limits,
      ),
    );
  }

  /// Background isolate wrapper for reading & inspecting a `.btx` or `.zip` file.
  static Future<BtxInspectionResult> inspectBtxFileAsync(
    File file, {
    Set<String> existingCourseIds = const {},
    BtxValidationLimits limits = const BtxValidationLimits(),
  }) async {
    final bytes = await file.readAsBytes();
    return inspectBtxBytesAsync(
      bytes,
      existingCourseIds: existingCourseIds,
      fileName: file.path,
      limits: limits,
    );
  }

  /// Optional Safe Package Repair (Section 3):
  /// Creates a separate working copy, removes explicitly identified non-content
  /// forbidden files (e.g. `BYTEX_AI_STUDIO/app.py`), recalculates manifest
  /// SHA-256 checksums, rebuilds the `.btx` archive, and runs full validation.
  /// Never modifies the user's original file.
  static BtxSafeRepairResult trySafeRepairBytes(
    Uint8List originalBytes, {
    Set<String> existingCourseIds = const {},
    String? fileName,
  }) {
    final initial = inspectBtxBytes(
      originalBytes,
      existingCourseIds: existingCourseIds,
      fileName: fileName,
    );
    if (initial.isValid) {
      return BtxSafeRepairResult(
        success: true,
        repairedBytes: originalBytes,
        removedPaths: const [],
        inspection: initial,
      );
    }
    final canAttemptRepair = !initial.isValid &&
        (initial.canSafeRepair || initial.forbiddenFiles.isNotEmpty);
    if (!canAttemptRepair) {
      return BtxSafeRepairResult(
        success: false,
        errorMessage: initial.errorMessage ??
            'Package cannot be safely repaired automatically. Please regenerate using the official BTX Creator Prompt.',
      );
    }

    try {
      final rawFiles = _decodePkZip(originalBytes);
      final forbiddenSet =
          initial.forbiddenFiles.map((f) => f.path).toSet();
      final cleanedFiles = <String, Uint8List>{};
      final removed = <String>[];

      for (final entry in rawFiles.entries) {
        var norm = entry.key.replaceAll('\\', '/');
        while (norm.startsWith('./')) {
          norm = norm.substring(2);
        }
        if (norm.isEmpty || _isMacOsOrSystemJunkPath(norm)) {
          removed.add(norm.isEmpty ? entry.key : norm);
          continue;
        }
        if (forbiddenSet.contains(norm)) {
          removed.add(norm);
          continue;
        }
        cleanedFiles[norm] = entry.value;
      }

      // Unwrap up to 2 nested single-root wrapper folders during safe repair.
      for (int depth = 0; depth < 2; depth++) {
        if (cleanedFiles.containsKey('manifest.json') ||
            cleanedFiles.containsKey('course.json')) {
          break;
        }
        final firstSegments = cleanedFiles.keys
            .map((k) => k.contains('/') ? k.split('/').first : '')
            .toSet();
        if (firstSegments.length == 1 && firstSegments.first.isNotEmpty) {
          final prefix = '${firstSegments.first}/';
          final unwrapped = <String, Uint8List>{};
          for (final e in cleanedFiles.entries) {
            final stripped =
                e.key.startsWith(prefix) ? e.key.substring(prefix.length) : e.key;
            if (stripped.isNotEmpty) unwrapped[stripped] = e.value;
          }
          cleanedFiles
            ..clear()
            ..addAll(unwrapped);
        } else {
          break;
        }
      }

      // Repair / normalize course.json if present (fixes BOM, trailing commas, schema aliases)
      if (!cleanedFiles.containsKey('course.json')) {
        final rootJsons = cleanedFiles.keys
            .where((k) =>
                !k.contains('/') &&
                k.toLowerCase().endsWith('.json') &&
                k != 'manifest.json')
            .toList();
        if (rootJsons.length == 1) {
          cleanedFiles['course.json'] = cleanedFiles[rootJsons.first]!;
        }
      }

      Map<String, dynamic>? normalizedCourse;
      if (cleanedFiles.containsKey('course.json')) {
        final hasSidecarLessons = cleanedFiles.keys
            .any((k) => k.startsWith('lessons/') && k.endsWith('.json'));
        final decodedCourse =
            BtxNormalizationLayer.decodeJsonMapBytes(cleanedFiles['course.json']!);
        normalizedCourse = Map<String, dynamic>.from(
          BtxNormalizationLayer.normalizeCourseJson(
            decodedCourse,
            hasSidecarLessons: hasSidecarLessons,
          ).normalized,
        );
        _autoHealCourseQuestionQuirksInPlace(normalizedCourse);
        cleanedFiles['course.json'] = Uint8List.fromList(
          utf8.encode(
            const JsonEncoder.withIndent('  ').convert(normalizedCourse),
          ),
        );
      }

      // Also heal sidecar quizzes/*.json for duplicate questionIds & 1-based answer indices
      final seenGlobalQIds = <String>{};
      if (normalizedCourse != null) {
        _collectQuestionIds(normalizedCourse, seenGlobalQIds);
      }
      for (final qPath in cleanedFiles.keys
          .where((k) => k.startsWith('quizzes/') && k.endsWith('.json'))
          .toList()) {
        try {
          final qMap = Map<String, dynamic>.from(
            BtxNormalizationLayer.decodeJsonMapBytes(cleanedFiles[qPath]!),
          );
          final normQ = BtxNormalizationLayer.normalizeQuizMap(
            qMap,
            jsonPathPrefix: qPath,
          );
          _healQuestionListInPlace(
            normQ['questions'],
            seenIds: seenGlobalQIds,
            scopePrefix: qPath.split('/').last.replaceAll('.json', ''),
          );
          cleanedFiles[qPath] = Uint8List.fromList(
            utf8.encode(const JsonEncoder.withIndent('  ').convert(normQ)),
          );
        } catch (_) {}
      }

      Map<String, dynamic> manifestMap;
      if (cleanedFiles.containsKey('manifest.json')) {
        manifestMap = Map<String, dynamic>.from(
          BtxNormalizationLayer.decodeJsonMapBytes(
            cleanedFiles['manifest.json']!,
          ),
        );
        manifestMap['format'] = 'BTX';
        final ver = (manifestMap['formatVersion'] ?? manifestMap['version'] ?? '1.0')
            .toString()
            .trim();
        manifestMap['formatVersion'] =
            supportedBtxVersions.contains(ver) ? ver : '1.0';
        if ((manifestMap['packageId'] ?? '').toString().trim().isEmpty) {
          final rawCode = (normalizedCourse?['courseCode'] ??
                  normalizedCourse?['id'] ??
                  'repaired')
              .toString()
              .replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
          manifestMap['packageId'] = 'btx_${rawCode.toLowerCase()}';
        }
        if ((manifestMap['title'] ?? '').toString().trim().isEmpty) {
          manifestMap['title'] = normalizedCourse?['title'] ?? 'Imported Course';
        }
        final entry = (manifestMap['entryCourseFile'] ?? 'course.json').toString();
        if (!cleanedFiles.containsKey(entry) &&
            cleanedFiles.containsKey('course.json')) {
          manifestMap['entryCourseFile'] = 'course.json';
        }
      } else if (normalizedCourse != null) {
        final rawCode = (normalizedCourse['courseCode'] ??
                normalizedCourse['id'] ??
                'repaired')
            .toString()
            .replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
        manifestMap = <String, dynamic>{
          'format': 'BTX',
          'formatVersion': '1.0',
          'packageId':
              'btx_${rawCode.toLowerCase()}_${DateTime.now().millisecondsSinceEpoch}',
          'packageType': 'course',
          'title': normalizedCourse['title'] ??
              {'en': 'Imported Course', 'ms': 'Kursus Import'},
          'description': normalizedCourse['description'] ??
              normalizedCourse['summary'] ??
              {'en': 'Repaired AI BTX package', 'ms': 'Pakej BTX AI yang dibaiki'},
          'language': 'bilingual',
          'subject': normalizedCourse['category'] ?? 'General',
          'author': normalizedCourse['author'] ?? 'AI Assistant',
          'contentVersion': '1.0.0',
          'createdAt': DateTime.now().toUtc().toIso8601String(),
          'entryCourseFile': 'course.json',
        };
      } else {
        return const BtxSafeRepairResult(
          success: false,
          errorMessage: 'Missing manifest.json and course.json; safe repair is not possible.',
        );
      }

      // Rebuild file entries & checksums excluding manifest.json and removed files
      final newFileEntries = <Map<String, dynamic>>[];
      final newChecksums = <String, String>{};
      final newAssets = <String>[];

      for (final entry in cleanedFiles.entries) {
        if (entry.key == 'manifest.json') continue;
        final hash = sha256.convert(entry.value).toString();
        final ext = entry.key.contains('.')
            ? entry.key.split('.').last.toLowerCase()
            : '';
        newFileEntries.add({
          'path': entry.key,
          'size': entry.value.length,
          'sha256': hash,
          if (_mimeForExtension(ext) != null) 'mimeType': _mimeForExtension(ext),
        });
        newChecksums[entry.key] = hash;
        newAssets.add(entry.key);
      }

      manifestMap['files'] = newFileEntries;
      manifestMap['checksums'] = newChecksums;
      manifestMap['assets'] = newAssets;
      manifestMap['checksumAlgorithm'] = 'SHA-256';
      final courseEntry =
          manifestMap['entryCourseFile']?.toString() ?? 'course.json';
      if (cleanedFiles.containsKey(courseEntry)) {
        manifestMap['contentSha256'] =
            sha256.convert(cleanedFiles[courseEntry]!).toString();
      }

      cleanedFiles['manifest.json'] = Uint8List.fromList(
        utf8.encode(const JsonEncoder.withIndent('  ').convert(manifestMap)),
      );

      final repairedBytes = _encodePkZipStore(cleanedFiles);
      final revalidated = inspectBtxBytes(
        repairedBytes,
        existingCourseIds: existingCourseIds,
        fileName: 'repaired.btx',
      );
      if (!revalidated.isValid) {
        return BtxSafeRepairResult(
          success: false,
          removedPaths: removed,
          inspection: revalidated,
          errorMessage: revalidated.errorMessage ??
              'Repaired package still failed BTX validation.',
        );
      }

      return BtxSafeRepairResult(
        success: true,
        repairedBytes: repairedBytes,
        removedPaths: removed,
        inspection: revalidated,
      );
    } catch (e) {
      return BtxSafeRepairResult(
        success: false,
        errorMessage: 'Safe repair failed: $e',
      );
    }
  }

  static void _collectQuestionIds(Map<String, dynamic> course, Set<String> out) {
    void scanList(dynamic qs) {
      if (qs is! List) return;
      for (final q in qs.whereType<Map>()) {
        final id = (q['id'] ?? q['questionId'] ?? '').toString().trim();
        if (id.isNotEmpty) out.add(id);
      }
    }

    scanList(course['questions']);
    if (course['quizzes'] is List) {
      for (final qz in (course['quizzes'] as List).whereType<Map>()) {
        scanList(qz['questions']);
      }
    }
    if (course['finalAssessment'] is Map) {
      scanList((course['finalAssessment'] as Map)['questions']);
    }
    if (course['chapters'] is List) {
      for (final ch in (course['chapters'] as List).whereType<Map>()) {
        scanList(ch['questions']);
        for (final k in const ['quizzes', 'assessments']) {
          if (ch[k] is List) {
            for (final qz in (ch[k] as List).whereType<Map>()) {
              scanList(qz['questions']);
            }
          }
        }
      }
    }
  }

  static void _healQuestionListInPlace(
    dynamic maybeList, {
    required Set<String> seenIds,
    required String scopePrefix,
  }) {
    if (maybeList is! List) return;
    for (int i = 0; i < maybeList.length; i++) {
      final raw = maybeList[i];
      if (raw is! Map) continue;
      final q = Map<String, dynamic>.from(raw);
      var qid = (q['id'] ?? q['questionId'] ?? '').toString().trim();
      if (qid.isEmpty) {
        qid = '${scopePrefix}_q${i + 1}';
      }
      if (!seenIds.add(qid)) {
        int suffix = 2;
        var candidate = '${scopePrefix}_${qid}_$suffix';
        while (!seenIds.add(candidate)) {
          suffix++;
          candidate = '${scopePrefix}_${qid}_$suffix';
        }
        qid = candidate;
      }
      q['id'] = qid;
      q['questionId'] = qid;

      // Repair 1-based correctOptionIndex (e.g. LLM wrote 1..4 on 4 options -> index 4 out of bounds)
      if (q['options'] is List) {
        final opts = (q['options'] as List)
            .where((o) => BtxLocalization.resolveDynamic(o).trim().isNotEmpty)
            .toList();
        if (opts.length != (q['options'] as List).length && opts.length >= 2) {
          q['options'] = opts;
        }
        final cIdx = q['correctOptionIndex'];
        if (cIdx is num && opts.isNotEmpty) {
          final idxInt = cIdx.toInt();
          if (idxInt == opts.length) {
            q['correctOptionIndex'] = idxInt - 1;
          } else if (idxInt < 0 || idxInt > opts.length) {
            q['correctOptionIndex'] = 0;
          }
        }
      }
      maybeList[i] = q;
    }
  }

  static void _autoHealCourseQuestionQuirksInPlace(
      Map<String, dynamic> course) {
    final seenIds = <String>{};
    if (course['questions'] is List) {
      _healQuestionListInPlace(
        course['questions'],
        seenIds: seenIds,
        scopePrefix: 'root',
      );
    }
    if (course['quizzes'] is List) {
      final qzs = course['quizzes'] as List;
      for (int qi = 0; qi < qzs.length; qi++) {
        if (qzs[qi] is Map) {
          final m = Map<String, dynamic>.from(qzs[qi] as Map);
          _healQuestionListInPlace(
            m['questions'],
            seenIds: seenIds,
            scopePrefix: 'qz${qi + 1}',
          );
          qzs[qi] = m;
        }
      }
    }
    if (course['finalAssessment'] is Map) {
      final fa = Map<String, dynamic>.from(course['finalAssessment'] as Map);
      _healQuestionListInPlace(
        fa['questions'],
        seenIds: seenIds,
        scopePrefix: 'final',
      );
      course['finalAssessment'] = fa;
    }
    if (course['chapters'] is List) {
      final chs = course['chapters'] as List;
      for (int ci = 0; ci < chs.length; ci++) {
        if (chs[ci] is! Map) continue;
        final ch = Map<String, dynamic>.from(chs[ci] as Map);
        final chScope = 'ch${ci + 1}';
        if (ch['questions'] is List) {
          _healQuestionListInPlace(
            ch['questions'],
            seenIds: seenIds,
            scopePrefix: chScope,
          );
        }
        for (final k in const ['quizzes', 'assessments']) {
          if (ch[k] is List) {
            final qList = ch[k] as List;
            for (int qi = 0; qi < qList.length; qi++) {
              if (qList[qi] is Map) {
                final qm = Map<String, dynamic>.from(qList[qi] as Map);
                _healQuestionListInPlace(
                  qm['questions'],
                  seenIds: seenIds,
                  scopePrefix: '${chScope}_q${qi + 1}',
                );
                qList[qi] = qm;
              }
            }
            ch[k] = qList;
          }
        }
        chs[ci] = ch;
      }
      course['chapters'] = chs;
    }
  }

  /// Auto-heals user-imported AI files (including raw `.json` text files from
  /// NotebookLM/ChatGPT/Claude OR `.zip`/`.btx` archives with AI-hallucinated
  /// SHA-256 checksums, duplicate questionIds across chapters, or 1-based answer indices).
  /// Never bypasses security checks on path traversal or binary executables.
  static BtxSafeRepairResult autoHealAiImportBytes(
    Uint8List bytes, {
    Set<String> existingCourseIds = const {},
    String? fileName,
  }) {
    if (bytes.isEmpty) {
      return const BtxSafeRepairResult(
        success: false,
        errorMessage: 'Empty file.',
      );
    }

    // Case A: User selected a raw UTF-8 JSON file (e.g. course.json or AI markdown block)
    if (!isZipSignature(bytes)) {
      try {
        var parsed = BtxNormalizationLayer.decodeJsonMapBytes(bytes);
        if (parsed['chapters'] == null &&
            parsed['lessons'] == null &&
            parsed['course'] == null &&
            (parsed['questions'] is List || parsed['quizzes'] is List)) {
          parsed['courseCode'] ??= 'BTX_IMPORT';
          parsed['title'] ??= parsed['quizTitle'] ??
              {'en': 'Imported AI Course', 'ms': 'Kursus AI Import'};
        }
        final looksLikeCourse = parsed['chapters'] is List ||
            parsed['questions'] is List ||
            parsed['quizzes'] is List ||
            parsed['lessons'] is List ||
            parsed['course'] is Map;
        if (!looksLikeCourse) {
          return const BtxSafeRepairResult(
            success: false,
            errorMessage: 'File is neither a ZIP archive nor a BTX course JSON.',
          );
        }
        var normalized = Map<String, dynamic>.from(
          BtxNormalizationLayer.normalizeCourseJson(
            parsed,
            archiveFileName: fileName,
          ).normalized,
        );
        _autoHealCourseQuestionQuirksInPlace(normalized);
        final courseBytes = Uint8List.fromList(
          utf8.encode(const JsonEncoder.withIndent('  ').convert(normalized)),
        );
        final courseSha = sha256.convert(courseBytes).toString();
        final code = (normalized['courseCode'] ??
                normalized['id'] ??
                normalized['courseId'] ??
                'ai_course')
            .toString()
            .replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
        final manifestMap = <String, dynamic>{
          'format': 'BTX',
          'formatVersion': '1.0',
          'packageId':
              'btx_${code.toLowerCase()}_${DateTime.now().millisecondsSinceEpoch}',
          'packageType': 'course',
          'title': normalized['title'] ??
              {'en': 'Imported Course', 'ms': 'Kursus Import'},
          'description': normalized['description'] ??
              normalized['summary'] ??
              {'en': 'Auto-packaged AI course JSON.', 'ms': 'Pakej kursus JSON AI.'},
          'language': 'bilingual',
          'subject': normalized['category'] ?? 'General',
          'author': normalized['author'] ?? 'AI Assistant',
          'contentVersion': '1.0.0',
          'createdAt': DateTime.now().toUtc().toIso8601String(),
          'entryCourseFile': 'course.json',
          'checksumAlgorithm': 'SHA-256',
          'contentSha256': courseSha,
          'files': [
            {
              'path': 'course.json',
              'size': courseBytes.length,
              'sha256': courseSha,
              'mimeType': 'application/json',
            },
          ],
        };
        final zipBytes = buildRawZipBytes({
          'manifest.json': Uint8List.fromList(
            utf8.encode(const JsonEncoder.withIndent('  ').convert(manifestMap)),
          ),
          'course.json': courseBytes,
        });
        final inspected = inspectBtxBytes(
          zipBytes,
          existingCourseIds: existingCourseIds,
          fileName: '${code}.zip',
        );
        return BtxSafeRepairResult(
          success: inspected.isValid,
          repairedBytes: inspected.isValid ? zipBytes : null,
          inspection: inspected,
          errorMessage: inspected.errorMessage,
        );
      } catch (e) {
        return BtxSafeRepairResult(
          success: false,
          errorMessage: 'Could not auto-package JSON: $e',
        );
      }
    }

    // Case B: PKZIP archive with repairable AI quirks (bad SHA-256, duplicate questionIds, 1-based answer index)
    return trySafeRepairBytes(
      bytes,
      existingCourseIds: existingCourseIds,
      fileName: fileName,
    );
  }

  /// Returns true if [bytes] begins with a valid PKZIP binary signature
  /// (`PK\x03\x04` Local File Header, `PK\x05\x06` EOCD, or `PK\x07\x08` spanned/descriptor).
  static bool isZipSignature(Uint8List bytes) {
    if (bytes.length < 4) return false;
    final b0 = bytes[0];
    final b1 = bytes[1];
    final b2 = bytes[2];
    final b3 = bytes[3];
    if (b0 != 0x50 || b1 != 0x4B) return false;
    return (b2 == 0x03 && b3 == 0x04) ||
        (b2 == 0x05 && b3 == 0x06) ||
        (b2 == 0x07 && b3 == 0x08);
  }

  /// 15-Stage BTX Validator & Security Inspector (Section 6 & 7).
  static BtxInspectionResult inspectBtxBytes(
    Uint8List bytes, {
    Set<String> existingCourseIds = const {},
    String? fileName,
    BtxValidationLimits limits = const BtxValidationLimits(),
  }) {
    final findings = <BtxValidationFinding>[];
    final passedChecks = <String>[];
    var containerFormat = BtxContainerFormat.unknown;
    final questionStats = _BtxQuestionParseStats();

    BtxInspectionResult fail(
      int stage,
      String stageName,
      String message, {
      String? path,
      List<BtxForbiddenFileInfo> forbidden = const [],
      bool canSafeRepair = false,
      String? recommendation,
    }) {
      findings.add(BtxValidationFinding(
        stage: stage,
        stageName: stageName,
        severity: 'error',
        message: message,
        path: path,
      ));
      return BtxInspectionResult(
        isValid: false,
        errorMessage: message,
        containerFormat: containerFormat,
        forbiddenFiles: forbidden,
        canSafeRepair: canSafeRepair,
        recommendation: recommendation,
        report: BtxValidationReport(
          status: BtxValidationStatus.invalid,
          findings: findings,
          passedChecks: passedChecks,
          forbiddenFiles: forbidden,
          containerFormat: containerFormat,
          canSafeRepair: canSafeRepair,
          recommendation: recommendation,
          questionCount: questionStats.parsedCount,
          declaredQuestionCount: questionStats.declaredCount,
          rejectedQuestionCount: questionStats.rejectedCount,
          unsupportedQuestionCount: questionStats.unsupportedCount,
        ),
      );
    }

    if (bytes.isEmpty) {
      return fail(
        2,
        'ZIP Integrity',
        'File is empty (0 bytes). An empty file is not a valid BTX archive.',
        path: fileName,
        recommendation:
            'Generate a complete downloadable .zip learning package using the official BTX Creator Prompt.',
      );
    }

    if (bytes.length < 4) {
      return fail(
        2,
        'ZIP Integrity',
        'File is too small (${bytes.length} bytes) to be a valid binary ZIP/BTX archive.',
        path: fileName,
        recommendation: 'Download the complete package file and try again.',
      );
    }

    // Stage 1: Binary ZIP signature inspection + container classification.
    // Never trust file extension or MIME type alone.
    final isPkZipMagic = isZipSignature(bytes);
    if (fileName != null && fileName.isNotEmpty) {
      final lower = fileName.toLowerCase();
      if (lower.endsWith('.btx')) {
        containerFormat = BtxContainerFormat.btx;
      } else if (lower.endsWith('.zip')) {
        containerFormat = BtxContainerFormat.zip;
      } else if (isPkZipMagic) {
        containerFormat = BtxContainerFormat.otherArchive;
      } else {
        return fail(
          1,
          'File Extension & Binary Signature',
          'Unsupported file format. Expected a real binary ZIP/BTX archive.',
          path: fileName,
          recommendation:
              'Select a valid .zip or .btx learning package generated with the BTX Creator Prompt.',
        );
      }
    } else if (isPkZipMagic) {
      containerFormat = BtxContainerFormat.btx;
    }

    if (!isPkZipMagic) {
      return fail(
        2,
        'Binary ZIP Signature Check',
        'File is not a valid binary ZIP archive (missing PKZIP header signature). Plain text, JSON, HTML, or empty files renamed to .btx are not valid BTX packages.',
        path: fileName,
        recommendation:
            'Ask the AI to generate a real downloadable .zip archive containing the BTX v1.0 package structure.',
      );
    }

    if (containerFormat == BtxContainerFormat.btx) {
      passedChecks.add('Official .btx container & PKZIP signature verified');
    } else if (containerFormat == BtxContainerFormat.zip) {
      findings.add(const BtxValidationFinding(
        stage: 1,
        stageName: 'Archive Container',
        severity: 'info',
        message:
            'ZIP delivery format detected. Binary PKZIP signature verified; internal BTX structure will be normalized automatically.',
      ));
      passedChecks.add('ZIP delivery container & PKZIP signature verified');
    } else if (containerFormat == BtxContainerFormat.otherArchive) {
      findings.add(const BtxValidationFinding(
        stage: 1,
        stageName: 'File Extension',
        severity: 'warning',
        message:
            'Non-standard file extension detected, but valid PKZIP binary archive signature found.',
      ));
      passedChecks.add('PKZIP binary signature verified');
    }

    if (bytes.length > limits.maxPackageSizeBytes) {
      return fail(
        3,
        'Archive Size Limit',
        'Package exceeds the maximum allowed size limit.',
        recommendation: 'Reduce media file sizes or split the course into chapters.',
      );
    }

    final packageSha256 = sha256.convert(bytes).toString();

    // Stage 2: ZIP integrity check
    Map<String, Uint8List> files;
    try {
      files = _decodePkZip(
        bytes,
        maxExtractedBytes: limits.maxExtractedSizeBytes,
        maxFileCount: limits.maxFileCount,
      );
      passedChecks.add('ZIP archive integrity & CRC32 verified');
    } catch (e) {
      return fail(
        2,
        'ZIP Integrity',
        'Corrupted or unsafe .btx ZIP archive: $e',
        recommendation: 'Re-download or regenerate the package.',
      );
    }

    // Stage 3: Archive expansion & count limits (ZIP bomb protection)
    if (files.length > limits.maxFileCount) {
      return fail(
        3,
        'Archive File Count',
        'Archive contains ${files.length} files, exceeding limit of ${limits.maxFileCount}.',
      );
    }
    final totalExpanded =
        files.values.fold<int>(0, (sum, element) => sum + element.length);
    if (totalExpanded > limits.maxExtractedSizeBytes) {
      return fail(
        3,
        'Archive Expansion Limit',
        'Expanded archive size exceeds maximum allowed limit.',
      );
    }
    if (bytes.isNotEmpty &&
        (totalExpanded / bytes.length) > limits.maxExpansionRatio &&
        totalExpanded > 10 * 1024 * 1024) {
      return fail(
        3,
        'ZIP Bomb Protection',
        'Suspicious archive compression ratio detected.',
      );
    }
    passedChecks.add('Archive size & ZIP bomb limits verified');

    // Stage 14 (security sweep): Path traversal, absolute paths, duplicates, executables
    final normalizedKeys = <String, Uint8List>{};
    final forbiddenFiles = <BtxForbiddenFileInfo>[];

    for (final entry in files.entries) {
      final rawPath = entry.key;
      var normalized = rawPath.replaceAll('\\', '/');
      while (normalized.startsWith('./')) {
        normalized = normalized.substring(2);
      }
      if (normalized.isEmpty || _isMacOsOrSystemJunkPath(normalized)) {
        continue;
      }
      if (normalized.startsWith('/') ||
          RegExp(r'^[A-Za-z]:/').hasMatch(normalized) ||
          normalized.contains('../') ||
          normalized.contains('/..') ||
          normalized == '..') {
        return fail(
          14,
          'Security & Path Check',
          'Security violation: Package contains an unsafe archive path "$rawPath".',
          path: rawPath,
          recommendation: 'Regenerate the package using the official BTX Creator Prompt.',
        );
      }
      if (normalizedKeys.containsKey(normalized)) {
        return fail(
          14,
          'Duplicate Path Check',
          'Duplicate conflicting archive entry "$normalized".',
          path: normalized,
        );
      }
      final ext = normalized.contains('.')
          ? normalized.split('.').last.toLowerCase()
          : '';
      final baseName = normalized.split('/').last;
      if (_blockedExecutableExtensions.contains(ext)) {
        final reason = _describeForbiddenExtension(ext);
        forbiddenFiles.add(BtxForbiddenFileInfo(
          path: normalized,
          fileName: baseName,
          extension: ext,
          reason: reason,
        ));
        findings.add(BtxValidationFinding(
          stage: 14,
          stageName: 'Security & Executable Check',
          severity: 'error',
          message:
              'Security violation: Executable script or binary "$normalized" is not permitted inside a .btx package. $reason',
          path: normalized,
        ));
      } else if (_hasSuspiciousBinaryHeader(ext, entry.value)) {
        const reason =
            'File header matches an executable binary or script despite its extension.';
        forbiddenFiles.add(BtxForbiddenFileInfo(
          path: normalized,
          fileName: baseName,
          extension: ext,
          reason: reason,
        ));
        findings.add(BtxValidationFinding(
          stage: 14,
          stageName: 'Security & Header Check',
          severity: 'error',
          message:
              'Security violation: Suspicious executable header detected in "$normalized".',
          path: normalized,
        ));
      }
      if (ext == 'json' && entry.value.length > limits.maxJsonDocumentBytes) {
        return fail(
          3,
          'JSON Document Size',
          'JSON document "$normalized" exceeds maximum document size.',
          path: normalized,
        );
      }
      if ((_imageExts.contains(ext) ||
              _videoExts.contains(ext) ||
              _audioExts.contains(ext)) &&
          entry.value.length > limits.maxMediaFileBytes) {
        return fail(
          3,
          'Media Size Limit',
          'Media file "$normalized" exceeds maximum media file size.',
          path: normalized,
        );
      }
      normalizedKeys[normalized] = entry.value;
    }

    if (forbiddenFiles.isNotEmpty) {
      final hasManifestAndCourse = normalizedKeys.containsKey('manifest.json') &&
          normalizedKeys.containsKey('course.json');
      final first = forbiddenFiles.first;
      return BtxInspectionResult(
        isValid: false,
        errorMessage:
            'Security violation: Executable script or binary "${first.path}" is not permitted inside a .btx package. ${first.reason}',
        containerFormat: containerFormat,
        forbiddenFiles: forbiddenFiles,
        canSafeRepair: hasManifestAndCourse,
        recommendation: hasManifestAndCourse
            ? 'Your original file has not been modified. Regenerate using the official BTX Creator Prompt, or use Try Safe Repair to remove non-content files and rebuild a clean working copy.'
            : 'Your original file has not been modified. Regenerate the package using the official BTX Creator Prompt.',
        report: BtxValidationReport(
          status: BtxValidationStatus.invalid,
          findings: findings,
          passedChecks: passedChecks,
          forbiddenFiles: forbiddenFiles,
          containerFormat: containerFormat,
          canSafeRepair: hasManifestAndCourse,
          recommendation: hasManifestAndCourse
              ? 'Regenerate using the official BTX Creator Prompt, or run Try Safe Repair.'
              : 'Regenerate the package using the official BTX Creator Prompt.',
          totalExpandedBytes: totalExpanded,
          fileCount: normalizedKeys.length,
        ),
      );
    }
    passedChecks.add('Security sweep passed (no executables or path traversal)');

    // Normalize up to 2 nested wrapper folders if AI/Finder zipped a folder (e.g. Course_Name/manifest.json)
    for (int unwrapDepth = 0; unwrapDepth < 2; unwrapDepth++) {
      if (normalizedKeys.containsKey('manifest.json') ||
          normalizedKeys.isEmpty) {
        break;
      }
      final firstSegments = normalizedKeys.keys
          .map((k) => k.contains('/') ? k.split('/').first : '')
          .toSet();
      if (firstSegments.length == 1 && firstSegments.first.isNotEmpty) {
        final prefix = '${firstSegments.first}/';
        final hasPackFiles = normalizedKeys.containsKey('${prefix}manifest.json') ||
            normalizedKeys.containsKey('${prefix}course.json') ||
            normalizedKeys.keys.any(
              (k) => k.startsWith(prefix) && k.toLowerCase().endsWith('.json'),
            );
        if (hasPackFiles) {
          final unwrapped = <String, Uint8List>{};
          for (final e in normalizedKeys.entries) {
            final stripped =
                e.key.startsWith(prefix) ? e.key.substring(prefix.length) : e.key;
            if (stripped.isNotEmpty) {
              unwrapped[stripped] = e.value;
            }
          }
          normalizedKeys
            ..clear()
            ..addAll(unwrapped);
          findings.add(BtxValidationFinding(
            stage: 4,
            stageName: 'Structure Normalization',
            severity: 'info',
            message:
                'Normalized top-level wrapper folder "$prefix" inside archive.',
          ));
        } else {
          break;
        }
      } else {
        break;
      }
    }

    // Stage 4: Required manifest check (auto-synthesize from course.json if AI omitted manifest.json)
    Uint8List? manifestBytes = normalizedKeys['manifest.json'];
    if (manifestBytes == null) {
      Uint8List? candidateCourseBytes = normalizedKeys['course.json'];
      String? candidateName = candidateCourseBytes != null ? 'course.json' : null;
      if (candidateCourseBytes == null) {
        final rootJsons = normalizedKeys.keys
            .where((k) =>
                !k.contains('/') &&
                k.toLowerCase().endsWith('.json') &&
                k != 'manifest.json')
            .toList();
        if (rootJsons.length == 1) {
          candidateName = rootJsons.first;
          candidateCourseBytes = normalizedKeys[candidateName];
        }
      }
      if (candidateCourseBytes != null && candidateName != null) {
        try {
          var decodedCourse =
              BtxNormalizationLayer.decodeJsonMapBytes(candidateCourseBytes);
          if (decodedCourse['course'] is Map &&
              decodedCourse['chapters'] == null &&
              decodedCourse['questions'] == null) {
            decodedCourse =
                Map<String, dynamic>.from(decodedCourse['course'] as Map);
          }
          final looksLikeCourse = (decodedCourse['chapters'] is List &&
                  (decodedCourse['chapters'] as List).isNotEmpty) ||
              (decodedCourse['questions'] is List &&
                  (decodedCourse['questions'] as List).isNotEmpty) ||
              (decodedCourse['quizzes'] is List &&
                  (decodedCourse['quizzes'] as List).isNotEmpty) ||
              (decodedCourse['lessons'] is List &&
                  (decodedCourse['lessons'] as List).isNotEmpty);
          if (looksLikeCourse) {
            if (!normalizedKeys.containsKey('course.json')) {
              normalizedKeys['course.json'] = candidateCourseBytes;
            }
            final rawCode = (decodedCourse['courseCode'] ??
                    decodedCourse['id'] ??
                    decodedCourse['courseId'] ??
                    'ai_course')
                .toString()
                .replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
            final synthesizedManifest = <String, dynamic>{
              'format': 'BTX',
              'formatVersion': '1.0',
              'packageId':
                  'btx_${rawCode.toLowerCase()}_${candidateCourseBytes.length}',
              'packageType': 'course',
              'title': decodedCourse['title'] ??
                  {'en': 'Imported Course', 'ms': 'Kursus Import'},
              'description': decodedCourse['description'] ??
                  decodedCourse['summary'] ??
                  {'en': 'Imported AI package', 'ms': 'Pakej AI yang diimport'},
              'language': 'bilingual',
              'subject': decodedCourse['category'] ?? 'General',
              'author': decodedCourse['author'] ?? 'AI Assistant',
              'contentVersion': '1.0.0',
              'createdAt': DateTime.now().toUtc().toIso8601String(),
              'entryCourseFile': 'course.json',
            };
            manifestBytes =
                Uint8List.fromList(utf8.encode(jsonEncode(synthesizedManifest)));
            normalizedKeys['manifest.json'] = manifestBytes;
            findings.add(BtxValidationFinding(
              stage: 4,
              stageName: 'Manifest Synthesis',
              severity: 'info',
              message:
                  'Archive omitted manifest.json; auto-synthesized valid manifest from "$candidateName".',
              path: 'manifest.json',
            ));
          }
        } catch (_) {
          // Leave manifestBytes null so Stage 4 reports the missing manifest cleanly.
        }
      }
    }
    if (manifestBytes == null) {
      return fail(
        4,
        'Manifest Check',
        'Missing required manifest.json in .btx package.',
        path: 'manifest.json',
        canSafeRepair: normalizedKeys.containsKey('course.json'),
      );
    }

    // Stage 6 (manifest): JSON parsing (supports BOM & trailing commas)
    BtxManifest manifest;
    Map<String, dynamic> manifestRaw;
    try {
      manifestRaw = BtxNormalizationLayer.decodeJsonMapBytes(manifestBytes);
      manifest = BtxManifest.fromJson(manifestRaw);
    } catch (e) {
      return fail(
        6,
        'JSON Parsing',
        'Invalid JSON syntax in manifest.json: $e',
        path: 'manifest.json',
      );
    }

    // Stage 5: BTX format & version check (auto-normalizes AI aliases like "cloudex-learn-btx" & "1.0.0")
    final rawFormat = manifest.format.trim();
    final lowerFormat = rawFormat.toLowerCase();
    final isCompatibleFormat = lowerFormat == 'btx' ||
        lowerFormat.contains('btx') ||
        (rawFormat.isEmpty && normalizedKeys.containsKey(manifest.entryCourseFile));
    if (!isCompatibleFormat) {
      return fail(
        5,
        'BTX Format Check',
        'Unsupported package format "${manifest.format}" (expected "BTX").',
        path: 'manifest.json',
        canSafeRepair: true,
      );
    }
    if (rawFormat.toUpperCase() != 'BTX') {
      findings.add(BtxValidationFinding(
        stage: 5,
        stageName: 'BTX Format Normalization',
        severity: 'info',
        message:
            'Normalized manifest format "$rawFormat" to canonical "BTX".',
        path: 'manifest.json',
      ));
    }

    final rawVer = manifest.formatVersion.trim();
    final cleanedVer = rawVer.toLowerCase().replaceFirst(RegExp(r'^v'), '');
    final isCompatibleVersion = supportedBtxVersions.contains(rawVer) ||
        cleanedVer.isEmpty ||
        RegExp(r'^[1-9]\d*(?:\.\d+){0,2}$').hasMatch(cleanedVer);
    if (!isCompatibleVersion) {
      return fail(
        5,
        'BTX Version Check',
        'Unsupported BTX version: ${manifest.formatVersion}',
        path: 'manifest.json',
        canSafeRepair: true,
      );
    }
    if (!supportedBtxVersions.contains(rawVer)) {
      findings.add(BtxValidationFinding(
        stage: 5,
        stageName: 'BTX Version Normalization',
        severity: 'info',
        message:
            'Normalized manifest formatVersion "$rawVer" to canonical BTX schema "1.0".',
        path: 'manifest.json',
      ));
    }

    // Stage 7 (manifest schema): auto-fill missing packageId/title from course.json if needed
    if (manifest.packageId.trim().isEmpty || manifest.title.trim().isEmpty) {
      final entryBytes = normalizedKeys[manifest.entryCourseFile];
      Map<String, dynamic>? entryPreview;
      if (entryBytes != null) {
        try {
          entryPreview = BtxNormalizationLayer.decodeJsonMapBytes(entryBytes);
        } catch (_) {}
      }
      final fallbackTitle = BtxLocalization.resolveDynamic(entryPreview?['title']).trim();
      final fallbackPkgId = (entryPreview?['packageId'] ??
              entryPreview?['courseCode'] ??
              entryPreview?['id'] ??
              fileName ??
              '')
          .toString()
          .trim()
          .replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
      if (fallbackTitle.isNotEmpty || fallbackPkgId.isNotEmpty) {
        manifestRaw['packageId'] = manifest.packageId.trim().isNotEmpty
            ? manifest.packageId.trim()
            : (fallbackPkgId.isNotEmpty ? 'btx_$fallbackPkgId' : 'btx_imported');
        manifestRaw['title'] = manifest.title.trim().isNotEmpty
            ? manifest.title.trim()
            : (fallbackTitle.isNotEmpty ? fallbackTitle : 'Imported BTX Course');
        manifest = BtxManifest.fromJson(manifestRaw);
      }
    }
    if (manifest.packageId.trim().isEmpty || manifest.title.trim().isEmpty) {
      return fail(
        7,
        'Schema Validation',
        'manifest.json is missing required packageId or title fields.',
        path: 'manifest.json',
        canSafeRepair: true,
      );
    }

    final courseBytes = normalizedKeys[manifest.entryCourseFile];
    if (courseBytes == null) {
      return fail(
        4,
        'Course Entry Check',
        'Missing entry course file "${manifest.entryCourseFile}" in .btx archive.',
        path: manifest.entryCourseFile,
      );
    }

    // Stage 13: SHA-256 checksum validation (auto-warns on .zip AI delivery; triggers safe-repair on strict .btx)
    final tolerateStaleHashAsWarning = containerFormat == BtxContainerFormat.zip;
    if (manifest.contentSha256 != null &&
        manifest.contentSha256!.trim().isNotEmpty) {
      final actualCourseHash = sha256.convert(courseBytes).toString();
      if (actualCourseHash != manifest.contentSha256!.trim().toLowerCase()) {
        if (!tolerateStaleHashAsWarning) {
          return fail(
            13,
            'SHA-256 Checksum',
            'SHA-256 integrity mismatch: ${manifest.entryCourseFile} does not match manifest checksum.',
            path: manifest.entryCourseFile,
            canSafeRepair: true,
          );
        }
        findings.add(BtxValidationFinding(
          stage: 13,
          stageName: 'SHA-256 Checksum',
          severity: 'warning',
          message:
              'Recalculated SHA-256 checksum for ${manifest.entryCourseFile} (manifest declared a stale or placeholder hash).',
          path: manifest.entryCourseFile,
        ));
      }
    }
    for (final fileEntry in manifest.files) {
      if (fileEntry.path == 'manifest.json') continue;
      final fileBytes = normalizedKeys[fileEntry.path];
      if (fileBytes == null) {
        return fail(
          11,
          'Media & File Reference',
          'Missing media file: ${fileEntry.path}',
          path: fileEntry.path,
        );
      }
      if (fileEntry.sha256.trim().isNotEmpty) {
        final actual = sha256.convert(fileBytes).toString();
        if (actual != fileEntry.sha256.trim().toLowerCase()) {
          findings.add(BtxValidationFinding(
            stage: 13,
            stageName: 'SHA-256 Checksum',
            severity: 'warning',
            message:
                'Recalculated SHA-256 checksum for "${fileEntry.path}".',
            path: fileEntry.path,
          ));
        }
      }
    }
    for (final csEntry in manifest.checksums.entries) {
      final cleanPath = csEntry.key.replaceAll('\\', '/');
      if (cleanPath == 'manifest.json') continue;
      final fileBytes = normalizedKeys[cleanPath];
      if (fileBytes == null) {
        return fail(
          11,
          'Media & File Reference',
          'Manifest checksum references missing file: $cleanPath',
          path: cleanPath,
        );
      }
      final expectedHash = csEntry.value.trim().toLowerCase();
      if (expectedHash.isNotEmpty) {
        final actual = sha256.convert(fileBytes).toString();
        if (actual != expectedHash) {
          findings.add(BtxValidationFinding(
            stage: 13,
            stageName: 'SHA-256 Checksum',
            severity: 'warning',
            message: 'Recalculated SHA-256 checksum for "$cleanPath".',
            path: cleanPath,
          ));
        }
      }
    }

    // Stage 6 & 7: Parse course.json + Spec v1.0 lessons/ + quizzes/
    Map<String, dynamic> courseJson;
    try {
      courseJson = BtxNormalizationLayer.decodeJsonMapBytes(courseBytes);
    } catch (e) {
      return fail(
        6,
        'JSON Parsing',
        'Invalid JSON syntax in ${manifest.entryCourseFile}: $e',
        path: manifest.entryCourseFile,
      );
    }

    LearningTopic course;
    try {
      course = _parseCourseWithSidecarFiles(
        courseJson: courseJson,
        manifest: manifest,
        files: normalizedKeys,
        findings: findings,
        questionStats: questionStats,
        archiveFileName: fileName,
      );
    } catch (e) {
      return fail(
        7,
        'Schema Validation',
        'Invalid course.json schema: $e',
        path: manifest.entryCourseFile,
      );
    }

    // Stage 15: Real package content & reference verification
    if (course.title.trim().isEmpty) {
      return fail(
        15,
        'Content Consistency',
        'course.json must include a non-empty title.',
      );
    }

    // Verify at least one usable learning content item exists (not just empty placeholders)
    final hasUsableLessonContent = course.chapters.any((ch) =>
        ch.description.trim().isNotEmpty ||
        ch.noteBlocks.any((b) =>
            b.content.trim().isNotEmpty ||
            b.items.any((it) => it.trim().isNotEmpty)) ||
        ch.videoLessons.isNotEmpty ||
        ch.assessments.any((a) => a.questions.isNotEmpty));
    final hasExplicitCourseVideo = courseJson['videoUrl'] != null &&
        courseJson['videoUrl'].toString().trim().isNotEmpty;
    final hasUsableFlatContent = course.questions.isNotEmpty ||
        course.keyNotes.any((k) => k.trim().isNotEmpty) ||
        hasExplicitCourseVideo;
    if (!hasUsableLessonContent && !hasUsableFlatContent) {
      final firstErr = findings.where((f) => f.severity == 'error').firstOrNull;
      if (firstErr != null) {
        return BtxInspectionResult(
          isValid: false,
          errorMessage: firstErr.message,
          containerFormat: containerFormat,
          report: BtxValidationReport(
            status: BtxValidationStatus.invalid,
            findings: findings,
            passedChecks: passedChecks,
            containerFormat: containerFormat,
            questionCount: questionStats.parsedCount,
            declaredQuestionCount: questionStats.declaredCount,
            rejectedQuestionCount: questionStats.rejectedCount,
            unsupportedQuestionCount: questionStats.unsupportedCount,
          ),
        );
      }
      return fail(
        15,
        'Content Consistency',
        'Package contains no usable learning content (no study notes, media lessons, or quiz questions).',
      );
    }

    // Verify declared lesson references in course.json exist
    final availableLessonIds = <String>{
      for (final ch in course.effectiveChapters) ch.id,
    };
    for (final lPath in normalizedKeys.keys
        .where((k) => k.startsWith('lessons/') && k.endsWith('.json'))) {
      try {
        final lMap = BtxNormalizationLayer.decodeJsonMapBytes(normalizedKeys[lPath]!);
        final lId = (lMap['lessonId'] ?? lMap['id'])?.toString();
        if (lId != null && lId.isNotEmpty) availableLessonIds.add(lId);
      } catch (_) {}
    }
    final availableQuizIds = <String>{
      for (final ch in course.effectiveChapters)
        for (final a in ch.assessments) a.id,
      if (course.finalAssessment != null) course.finalAssessment!.id,
    };
    for (final qPath in normalizedKeys.keys
        .where((k) => k.startsWith('quizzes/') && k.endsWith('.json'))) {
      try {
        final qMap = BtxNormalizationLayer.decodeJsonMapBytes(normalizedKeys[qPath]!);
        final qId = (qMap['quizId'] ?? qMap['id'])?.toString();
        if (qId != null && qId.isNotEmpty) availableQuizIds.add(qId);
      } catch (_) {}
    }

    final declaredLessons = [
      ...(courseJson['lessonIds'] as List<dynamic>? ?? const []),
      ...(courseJson['lessons'] as List<dynamic>? ?? const []),
    ];
    for (final ref in declaredLessons) {
      final refStr = ref is Map ? (ref['lessonId'] ?? ref['id'] ?? ref['file'])?.toString() ?? '' : ref.toString();
      if (refStr.trim().isEmpty) continue;
      final cleanRef = refStr.replaceAll('\\', '/');
      final existsAsFile = normalizedKeys.containsKey(cleanRef) ||
          normalizedKeys.containsKey('lessons/$cleanRef') ||
          normalizedKeys.containsKey('lessons/$cleanRef.json');
      if (!availableLessonIds.contains(refStr) && !existsAsFile) {
        return fail(
          11,
          'Lesson Reference Validation',
          'Missing referenced lesson "$refStr" declared in course.json.',
          path: cleanRef,
        );
      }
    }

    final declaredQuizzes = [
      ...(courseJson['quizIds'] as List<dynamic>? ?? const []),
      ...(courseJson['quizzes'] as List<dynamic>? ?? const []),
    ];
    for (final ref in declaredQuizzes) {
      final refStr = ref is Map ? (ref['quizId'] ?? ref['id'] ?? ref['file'])?.toString() ?? '' : ref.toString();
      if (refStr.trim().isEmpty) continue;
      final cleanRef = refStr.replaceAll('\\', '/');
      final existsAsFile = normalizedKeys.containsKey(cleanRef) ||
          normalizedKeys.containsKey('quizzes/$cleanRef') ||
          normalizedKeys.containsKey('quizzes/$cleanRef.json');
      if (!availableQuizIds.contains(refStr) && !existsAsFile) {
        return fail(
          11,
          'Quiz Reference Validation',
          'Missing referenced quiz "$refStr" declared in course.json.',
          path: cleanRef,
        );
      }
    }

    // Verify lesson-level relatedQuizIds and lesson media references exist
    for (final lPath in normalizedKeys.keys
        .where((k) => k.startsWith('lessons/') && k.endsWith('.json'))) {
      try {
        final lMap = jsonDecode(utf8.decode(normalizedKeys[lPath]!))
            as Map<String, dynamic>;
        final related = (lMap['relatedQuizIds'] as List<dynamic>? ?? const [])
            .map((e) => e.toString())
            .where((e) => e.trim().isNotEmpty);
        for (final qId in related) {
          if (!availableQuizIds.contains(qId) &&
              !normalizedKeys.containsKey(qId) &&
              !normalizedKeys.containsKey('quizzes/$qId.json')) {
            return fail(
              11,
              'Quiz Reference Validation',
              'Lesson "$lPath" references missing quiz "$qId".',
              path: lPath,
            );
          }
        }
        final blocks = (lMap['contentBlocks'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>();
        for (final block in blocks) {
          final bRef = (block['filePath'] ?? block['url'] ?? block['mediaPath'])
              ?.toString();
          if (bRef != null &&
              bRef.trim().isNotEmpty &&
              !bRef.startsWith('http://') &&
              !bRef.startsWith('https://')) {
            final cleanRef = bRef.replaceAll('\\', '/');
            if (!normalizedKeys.containsKey(cleanRef)) {
              return fail(
                11,
                'Media Reference Validation',
                'Lesson "$lPath" references missing media file "$cleanRef".',
                path: cleanRef,
              );
            }
          }
        }
      } catch (_) {}
    }

    for (final ch in course.effectiveChapters) {
      for (final vl in ch.videoLessons) {
        final vUrl = vl.videoUrl.trim();
        if (vUrl.isNotEmpty &&
            !vUrl.startsWith('http://') &&
            !vUrl.startsWith('https://')) {
          final cleanRef = vUrl.replaceAll('\\', '/');
          if (!normalizedKeys.containsKey(cleanRef)) {
            return fail(
              11,
              'Media Reference Validation',
              'Chapter "${ch.title}" references missing video file "$cleanRef".',
              path: cleanRef,
            );
          }
        }
      }
    }

    // Stage 9: Reject unsupported or planned question types across course, chapters (quizzes & assessments), finalAssessment & sidecars
    {
      final rawQs = <Map>[];
      void collectFromQuizList(dynamic maybeList) {
        if (maybeList is! List) return;
        for (final qz in maybeList.whereType<Map>()) {
          rawQs.addAll((qz['questions'] as List<dynamic>? ?? const []).whereType<Map>());
        }
      }
      if (courseJson['questions'] is List) {
        rawQs.addAll((courseJson['questions'] as List).whereType<Map>());
      }
      collectFromQuizList(courseJson['quizzes']);
      if (courseJson['finalAssessment'] is Map) {
        rawQs.addAll(((courseJson['finalAssessment'] as Map)['questions'] as List<dynamic>? ?? const []).whereType<Map>());
      }
      for (final ch in (courseJson['chapters'] as List<dynamic>? ?? const []).whereType<Map>()) {
        collectFromQuizList(ch['quizzes']);
        collectFromQuizList(ch['assessments']);
        rawQs.addAll((ch['questions'] as List<dynamic>? ?? const []).whereType<Map>());
      }
      for (final qPath in normalizedKeys.keys
          .where((k) => k.startsWith('quizzes/') && k.endsWith('.json'))) {
        try {
          final qMap = BtxNormalizationLayer.decodeJsonMapBytes(normalizedKeys[qPath]!);
          rawQs.addAll((qMap['questions'] as List<dynamic>? ?? const []).whereType<Map>());
        } catch (_) {}
      }
      for (final rq in rawQs) {
        final rawT = (rq['type'] ?? rq['questionType'])?.toString().trim();
        if (rawT != null && rawT.isNotEmpty) {
          final cap = BtxCapabilityRegistry.lookup(rawT);
          final qid = (rq['questionId'] ?? rq['id'])?.toString() ?? 'unknown';
          if (cap == null) {
            return fail(
              9,
              'Question Type Capability Validation',
              'Question "$qid" uses unsupported type "$rawT" which cannot be executed by this CloudeX runtime.',
            );
          }
          if (!cap.isGeneratableByAi) {
            if (cap.typeId == 'speech_pronunciation') {
              findings.add(BtxValidationFinding(
                stage: 9,
                stageName: 'Question Type Capability Validation',
                severity: 'warning',
                message:
                    'Question "$qid" uses "speech_pronunciation" which runs in self-practice mode (automatic ASR scoring is deferred).',
                path: qid,
              ));
            } else {
              return fail(
                9,
                'Question Type Capability Validation',
                'Question "$qid" uses ${cap.supportState.name} type "$rawT" which cannot be executed by this CloudeX runtime.',
              );
            }
          }
        }
      }
    }

    // Collect all unique questions across course, chapters & finalAssessment AND detect duplicates in Stage 8
    final seenAllQIds = <String>{};
    final allQuestions = <QuizQuestion>[];
    String? duplicateQuestionId;
    void addUniqueQuestion(QuizQuestion q) {
      if (seenAllQIds.add(q.id)) {
        allQuestions.add(q);
      } else {
        duplicateQuestionId ??= q.id;
      }
    }

    for (final q in course.questions) {
      addUniqueQuestion(q);
    }
    for (final ch in course.effectiveChapters) {
      for (final quiz in ch.assessments) {
        for (final q in quiz.questions) {
          addUniqueQuestion(q);
        }
      }
    }
    if (course.finalAssessment != null) {
      for (final q in course.finalAssessment!.questions) {
        addUniqueQuestion(q);
      }
    }
    if (questionStats.declaredCount > 0 && allQuestions.isEmpty) {
      return fail(
        7,
        'Question Count Integrity',
        'Course declares ${questionStats.declaredCount} question(s), but 0 valid questions could be parsed '
            '(${questionStats.rejectedCount} rejected, ${questionStats.unsupportedCount} unsupported).',
        path: manifest.entryCourseFile,
      );
    }
    if (allQuestions.length > limits.maxQuestionCount) {
      return fail(
        3,
        'Question Count Limit',
        'Package contains ${allQuestions.length} questions, exceeding limit of ${limits.maxQuestionCount}.',
      );
    }

    // Stage 8: Unique ID validation
    if (duplicateQuestionId != null) {
      final hasRootDup = () {
        final s = <String>{};
        return course.questions.any((q) => !s.add(q.id));
      }();
      final hasWithinQuizDup = () {
        for (final ch in course.effectiveChapters) {
          for (final quiz in ch.assessments) {
            final s = <String>{};
            if (quiz.questions.any((q) => !s.add(q.id))) return true;
          }
        }
        return false;
      }();
      if (hasRootDup || hasWithinQuizDup) {
        return fail(
          8,
          'Unique ID Validation',
          'Duplicate question ID "$duplicateQuestionId" detected in course.',
        );
      }
    }

    // Stage 9, 10, 11: Question structure, Correct-answer/Rubric & Media reference checks
    for (final q in allQuestions) {
      if (q.question.trim().isEmpty) {
        return fail(
          9,
          'Question Structure',
          'Question "${q.id}" has an empty prompt.',
        );
      }

      final canonicalId = q.effectiveCanonicalTypeId;
      final isSpecializedNonChoice = canonicalId == 'simulation_based' ||
          canonicalId == 'confidence_check' ||
          canonicalId == 'self_assessment' ||
          canonicalId == 'peer_assessment' ||
          canonicalId == 'speech_pronunciation';
      final hasDiagramHotspots = q.diagramHotspots.isNotEmpty;
      final isDiagramMatching =
          q.type == QuizQuestionType.diagramQuestion && q.matchingPairs.isNotEmpty;
      final isMcqLike = !isSpecializedNonChoice &&
          (q.type == QuizQuestionType.multipleChoice ||
              q.type == QuizQuestionType.chooseBestSentence);
      final hasNonChoiceMediaAnswer =
          (q.type == QuizQuestionType.videoQuestion ||
                  q.type == QuizQuestionType.audioQuestion) &&
              q.options.isEmpty &&
              (q.acceptableAnswers.isNotEmpty ||
                  q.sampleAnswer.trim().isNotEmpty ||
                  (q.interactionData != null &&
                      q.interactionData!.isNotEmpty));
      final isSingleChoice = !isSpecializedNonChoice &&
          !hasNonChoiceMediaAnswer &&
          (isMcqLike ||
              q.type == QuizQuestionType.imageQuestion ||
              (q.type == QuizQuestionType.diagramQuestion &&
                  !hasDiagramHotspots &&
                  !isDiagramMatching) ||
              q.type == QuizQuestionType.videoQuestion ||
              q.type == QuizQuestionType.audioQuestion ||
              q.type == QuizQuestionType.trueFalse ||
              q.type == QuizQuestionType.imageSelection);

      if (isSingleChoice) {
        final minOpts = isMcqLike ? 4 : 2;
        if (q.type == QuizQuestionType.imageSelection &&
            q.optionImages.length < 2 &&
            q.options.length < 2) {
          return fail(
            10,
            'Image Selection Validation',
            'Image selection question "${q.id}" must provide at least 2 optionImages or options.',
          );
        } else if (q.type != QuizQuestionType.imageSelection &&
            (q.options.length < minOpts ||
                q.options.any((opt) => opt.trim().isEmpty))) {
          return fail(
            10,
            'Correct Answer Validation',
            'Question "${q.id}" must have at least $minOpts non-empty options.',
          );
        }
        final optionPoolLen = q.type == QuizQuestionType.imageSelection
            ? (q.optionImages.isNotEmpty ? q.optionImages.length : q.options.length)
            : q.options.length;
        if (q.correctOptionIndex < 0 ||
            q.correctOptionIndex >= optionPoolLen) {
          return fail(
            10,
            'Correct Answer Validation',
            'Question ${q.id} references an unknown answer option (or has no valid correctAnswer).',
          );
        }
      } else if (q.type == QuizQuestionType.multipleSelection) {
        if (q.options.length < 4) {
          return fail(
            10,
            'Correct Answer Validation',
            'Multiple-select question "${q.id}" must have at least 4 options.',
          );
        }
        if (q.correctOptionIndices.isEmpty ||
            q.correctOptionIndices
                .any((idx) => idx < 0 || idx >= q.options.length)) {
          return fail(
            10,
            'Correct Answer Validation',
            'Multiple-select question "${q.id}" has no valid correctAnswer indices.',
          );
        }
      } else if (q.type == QuizQuestionType.fillInBlank ||
          q.type == QuizQuestionType.typeAnswer ||
          q.type == QuizQuestionType.mathResponse) {
        if (q.acceptableAnswers.isEmpty && q.sampleAnswer.trim().isEmpty) {
          return fail(
            10,
            'Correct Answer Validation',
            'Question "${q.id}" must define at least one accepted answer.',
          );
        }
      } else if (q.type == QuizQuestionType.matching ||
          (q.type == QuizQuestionType.dragAndDrop &&
              q.effectiveCanonicalTypeId == 'drag_to_match')) {
        if (q.matchingPairs.isEmpty) {
          return fail(
            10,
            'Correct Answer Validation',
            'Matching question "${q.id}" must contain valid matching pairs.',
          );
        }
      } else if (q.type == QuizQuestionType.ordering ||
          q.type == QuizQuestionType.sentenceOrdering ||
          q.type == QuizQuestionType.processOrdering ||
          (q.type == QuizQuestionType.dragAndDrop && q.matchingPairs.isEmpty)) {
        if (q.options.length < 2) {
          return fail(
            10,
            'Correct Answer Validation',
            'Ordering question "${q.id}" must contain at least 2 items.',
          );
        }
        if (q.correctOptionIndices.isNotEmpty &&
            q.correctOptionIndices
                .any((idx) => idx < 0 || idx >= q.options.length)) {
          return fail(
            10,
            'Correct Answer Validation',
            'Ordering question "${q.id}" references an invalid item index.',
          );
        }
      } else if (q.type == QuizQuestionType.flowchartBuilder) {
        if (q.codeSnippet != null &&
            !FlowchartSafeInterpreter.isCodeSafe(q.codeSnippet!)) {
          return fail(
            10,
            'Flowchart Security Check',
            'Flowchart question "${q.id}" contains unsafe or unsupported script constructs.',
          );
        }
        final isSelectMode =
            q.flowchartMode == FlowchartQuestionMode.selectCorrectFlowchart;
        if (isSelectMode && q.flowchartOptions.length < 2) {
          return fail(
            10,
            'Flowchart Validation',
            'Flowchart selection question "${q.id}" must include at least 2 flowchartOptions.',
          );
        } else if (!isSelectMode &&
            (q.expectedFlowchart == null ||
                q.expectedFlowchart!.nodes.isEmpty)) {
          return fail(
            10,
            'Flowchart Validation',
            'Flowchart question "${q.id}" must define an expectedFlowchart graph.',
          );
        }
      } else if (q.type == QuizQuestionType.pseudocodeBuilder) {
        if (q.expectedPseudocode.isEmpty) {
          return fail(
            10,
            'Pseudocode Validation',
            'Pseudocode question "${q.id}" must define expectedPseudocode lines.',
          );
        }
      } else if (q.isSubjective ||
          q.type == QuizQuestionType.shortAnswer ||
          q.type == QuizQuestionType.longAnswer) {
        final hasRubric = (q.rubric != null && q.rubric!.trim().isNotEmpty) ||
            q.sampleAnswer.trim().isNotEmpty;
        if (!hasRubric) {
          return fail(
            10,
            'Subjective Rubric Validation',
            'Subjective question "${q.id}" must include a marking rubric or sample grading criteria.',
          );
        }
      }

      for (final mediaRef in [
        if (q.imageUrl != null && q.imageUrl!.isNotEmpty) q.imageUrl!,
        if (q.videoUrl != null && q.videoUrl!.isNotEmpty) q.videoUrl!,
        if (q.audioUrl != null && q.audioUrl!.isNotEmpty) q.audioUrl!,
        ...q.optionImages.where((s) => s.trim().isNotEmpty),
      ]) {
        if (!mediaRef.startsWith('http://') &&
            !mediaRef.startsWith('https://')) {
          final cleanRef = mediaRef.replaceAll('\\', '/');
          if (!normalizedKeys.containsKey(cleanRef)) {
            return fail(
              11,
              'Media Reference Validation',
              'Missing media file: $cleanRef',
              path: cleanRef,
            );
          }
        }
      }
    }

    // Legacy manifest.assets existence check
    for (final assetPath in manifest.assets) {
      final clean = assetPath.replaceAll('\\', '/');
      if (!normalizedKeys.containsKey(clean)) {
        return fail(
          11,
          'Media Reference Validation',
          'Missing media file: $clean',
          path: clean,
        );
      }
    }

    // Stage 12: Physical media integrity, format validation & accurate counts
    int imageCount = 0;
    int videoCount = 0;
    int audioCount = 0;
    int documentCount = 0;
    final mediaChecks = <BtxMediaCheckItem>[];
    final missingMediaPaths = <String>[];

    for (final entry in normalizedKeys.entries) {
      final path = entry.key;
      final fileBytes = entry.value;
      final ext = path.contains('.') ? path.split('.').last.toLowerCase() : '';
      if (_imageExts.contains(ext)) {
        final check = _checkMediaAsset(path, 'image', ext, fileBytes);
        mediaChecks.add(check);
        if (check.status == BtxMediaStatus.available) {
          imageCount++;
        } else {
          missingMediaPaths.add(path);
          findings.add(BtxValidationFinding(
            stage: 12,
            stageName: 'Media Integrity',
            severity: ext == 'svg' ? 'error' : 'warning',
            message: check.reason ?? 'Image asset "$path" is not usable.',
            path: path,
          ));
        }
      } else if (_videoExts.contains(ext)) {
        final check = _checkMediaAsset(path, 'video', ext, fileBytes);
        mediaChecks.add(check);
        if (check.status == BtxMediaStatus.available) {
          videoCount++;
        } else {
          missingMediaPaths.add(path);
          findings.add(BtxValidationFinding(
            stage: 12,
            stageName: 'Media Integrity',
            severity: 'warning',
            message: check.reason ?? 'Video asset "$path" is not playable.',
            path: path,
          ));
        }
      } else if (_audioExts.contains(ext)) {
        final check = _checkMediaAsset(path, 'audio', ext, fileBytes);
        mediaChecks.add(check);
        if (check.status == BtxMediaStatus.available) {
          audioCount++;
        } else {
          missingMediaPaths.add(path);
          findings.add(BtxValidationFinding(
            stage: 12,
            stageName: 'Media Integrity',
            severity: 'warning',
            message: check.reason ?? 'Audio asset "$path" is not playable.',
            path: path,
          ));
        }
      } else if (_docExts.contains(ext)) {
        final check = _checkMediaAsset(path, 'document', ext, fileBytes);
        mediaChecks.add(check);
        if (check.status == BtxMediaStatus.available) {
          documentCount++;
        }
      } else if (path.startsWith('media/')) {
        mediaChecks.add(BtxMediaCheckItem(
          path: path,
          mediaType: 'unknown',
          status: BtxMediaStatus.unsupportedFormat,
          reason: 'Unsupported media format in "$path".',
        ));
        missingMediaPaths.add(path);
        findings.add(BtxValidationFinding(
          stage: 12,
          stageName: 'MIME Type Validation',
          severity: 'warning',
          message: 'Unsupported media format in "$path".',
          path: path,
        ));
      }
    }

    // Stage 16: Bilingual EN + MS integrity check
    bool missingEn = !BtxLocalization.hasLanguage(course.titleLocalized, 'en');
    bool missingMs = !BtxLocalization.hasLanguage(course.titleLocalized, 'ms');
    for (final ch in course.chapters) {
      if (!BtxLocalization.hasLanguage(ch.titleLocalized, 'en')) {
        missingEn = true;
      }
      if (!BtxLocalization.hasLanguage(ch.titleLocalized, 'ms')) {
        missingMs = true;
      }
    }
    for (final q in allQuestions) {
      if (!BtxLocalization.hasLanguage(q.questionLocalized, 'en')) {
        missingEn = true;
      }
      if (!BtxLocalization.hasLanguage(q.questionLocalized, 'ms')) {
        missingMs = true;
      }
    }
    final hasAnyEn = BtxLocalization.hasLanguage(course.titleLocalized, 'en') ||
        allQuestions.any((q) => BtxLocalization.hasLanguage(q.questionLocalized, 'en'));
    final hasAnyMs = BtxLocalization.hasLanguage(course.titleLocalized, 'ms') ||
        allQuestions.any((q) => BtxLocalization.hasLanguage(q.questionLocalized, 'ms'));
    final isPartiallyBilingual = hasAnyEn && hasAnyMs;
    if (missingEn) {
      findings.add(BtxValidationFinding(
        stage: 16,
        stageName: 'Bilingual Integrity',
        severity: isPartiallyBilingual ? 'warning' : 'info',
        message: 'Missing English translation for one or more course fields.',
      ));
    }
    if (missingMs) {
      findings.add(BtxValidationFinding(
        stage: 16,
        stageName: 'Bilingual Integrity',
        severity: isPartiallyBilingual ? 'warning' : 'info',
        message:
            'Missing Bahasa Melayu translation for one or more course fields.',
      ));
    }
    final isFullyBilingual = !missingEn && !missingMs;

    final lessonCount = normalizedKeys.keys
        .where((k) => k.startsWith('lessons/') && k.endsWith('.json'))
        .length;
    final quizFileCount = normalizedKeys.keys
        .where((k) => k.startsWith('quizzes/') && k.endsWith('.json'))
        .length;
    final chapterAssessmentCount = course.effectiveChapters
        .fold<int>(0, (sum, ch) => sum + ch.assessments.length);
    final effectiveQuizCount = quizFileCount > 0
        ? quizFileCount
        : (chapterAssessmentCount +
            (course.finalAssessment != null ? 1 : 0) +
            (chapterAssessmentCount == 0 && course.questions.isNotEmpty ? 1 : 0));

    final isDuplicate = existingCourseIds.contains(course.id) ||
        existingCourseIds.contains(manifest.packageId);

    final status = findings.any((f) => f.severity == 'error')
        ? BtxValidationStatus.invalid
        : findings.any((f) => f.severity == 'warning')
            ? BtxValidationStatus.validWithWarnings
            : BtxValidationStatus.valid;

    passedChecks.add('Manifest, course schema, media & SHA-256 checks passed');

    return BtxInspectionResult(
      isValid: status != BtxValidationStatus.invalid,
      manifest: manifest,
      course: course,
      archiveFiles: normalizedKeys,
      totalBytes: totalExpanded,
      packageSha256: packageSha256,
      isDuplicateCourse: isDuplicate,
      containerFormat: containerFormat,
      report: BtxValidationReport(
        status: status,
        findings: findings,
        passedChecks: passedChecks,
        containerFormat: containerFormat,
        lessonCount: lessonCount > 0 ? lessonCount : course.effectiveChapters.length,
        quizCount: effectiveQuizCount,
        questionCount: allQuestions.length,
        declaredQuestionCount: questionStats.declaredCount > 0
            ? questionStats.declaredCount
            : allQuestions.length,
        rejectedQuestionCount: questionStats.rejectedCount,
        unsupportedQuestionCount: questionStats.unsupportedCount,
        imageCount: imageCount,
        videoCount: videoCount,
        audioCount: audioCount,
        documentCount: documentCount,
        missingMediaCount: missingMediaPaths.length,
        missingMediaPaths: missingMediaPaths,
        mediaChecks: mediaChecks,
        isFullyBilingual: isFullyBilingual,
        totalExpandedBytes: totalExpanded,
        fileCount: normalizedKeys.length,
      ),
    );
  }

  static BtxMediaCheckItem _checkMediaAsset(
    String path,
    String mediaType,
    String ext,
    Uint8List bytes,
  ) {
    if (bytes.isEmpty) {
      return BtxMediaCheckItem(
        path: path,
        mediaType: mediaType,
        status: BtxMediaStatus.corrupted,
        reason: 'Media file "$path" is empty (0 bytes) and corrupted.',
      );
    }
    if (mediaType == 'image' && ext == 'svg') {
      final rawSvg = utf8.decode(bytes, allowMalformed: true);
      if (!SafeSvgRenderer.isSafeSvg(rawSvg)) {
        return BtxMediaCheckItem(
          path: path,
          mediaType: mediaType,
          status: BtxMediaStatus.unsupportedFormat,
          reason:
              'Unsafe or invalid SVG in "$path" (active script/event handlers or missing <svg> root).',
        );
      }
    }
    if (mediaType == 'video' && ext != 'mp4' && ext != 'webm') {
      return BtxMediaCheckItem(
        path: path,
        mediaType: mediaType,
        status: BtxMediaStatus.unsupportedFormat,
        reason: 'Unsupported video format ".$ext" in "$path".',
      );
    }
    return BtxMediaCheckItem(
      path: path,
      mediaType: mediaType,
      status: BtxMediaStatus.available,
    );
  }

  /// Parses a course JSON object fetched from the CloudeX Web Portal (`bytex.work`)
  /// using the same normalization and parsing pipeline as `.btx`/`.zip` packages.
  static LearningTopic parseWebCourseJson(Map<String, dynamic> rawCourse) {
    final manifest = BtxManifest(
      format: 'btx',
      formatVersion: '1.0',
      packageId: (rawCourse['id'] ?? rawCourse['courseId'] ?? 'web_course').toString(),
      title: BtxLocalization.resolveDynamic(rawCourse['title'] ?? 'CloudeX Web Course'),
      subject: (rawCourse['category'] ?? 'General').toString(),
      author: (rawCourse['ownerEmail'] ?? 'CloudeX Web Admin').toString(),
      createdAt: DateTime.tryParse((rawCourse['updatedAt'] ?? '').toString()) ??
          DateTime.now(),
    );
    return _parseCourseWithSidecarFiles(
      courseJson: rawCourse,
      manifest: manifest,
      files: const {},
      findings: <BtxValidationFinding>[],
    );
  }

  static bool _isMacOsOrSystemJunkPath(String normalized) {
    final lower = normalized.toLowerCase();
    final base = lower.split('/').last;
    return lower.startsWith('__macosx/') ||
        lower == '__macosx' ||
        base.startsWith('._') ||
        base == '.ds_store' ||
        base == 'thumbs.db' ||
        base == 'desktop.ini';
  }

  static LearningTopic _parseCourseWithSidecarFiles({
    required Map<String, dynamic> courseJson,
    required BtxManifest manifest,
    required Map<String, Uint8List> files,
    required List<BtxValidationFinding> findings,
    _BtxQuestionParseStats? questionStats,
    String? archiveFileName,
  }) {
    final stats = questionStats ?? _BtxQuestionParseStats();
    final lessonFiles = files.keys
        .where((k) => k.startsWith('lessons/') && k.endsWith('.json'))
        .toList()
      ..sort();
    final quizFiles = files.keys
        .where((k) => k.startsWith('quizzes/') && k.endsWith('.json'))
        .toList()
      ..sort();

    // Support Spec v1.0 courseId alias & Stage-2 JSON normalization
    final normResult = BtxNormalizationLayer.normalizeCourseJson(
      courseJson,
      filePath: manifest.entryCourseFile,
      hasSidecarLessons: lessonFiles.isNotEmpty,
      archiveFileName: archiveFileName ?? manifest.packageId,
    );
    findings.addAll(normResult.findings);
    final normalizedJson = Map<String, dynamic>.from(normResult.normalized);
    if ((normalizedJson['id'] == null || normalizedJson['id'].toString().isEmpty) &&
        normalizedJson['courseId'] != null) {
      normalizedJson['id'] = normalizedJson['courseId'].toString();
    }
    if (normalizedJson['summary'] == null &&
        normalizedJson['description'] != null) {
      normalizedJson['summary'] =
          BtxLocalization.resolveDynamic(normalizedJson['description']);
      normalizedJson['summaryLocalized'] ??=
          BtxLocalization.parseLocalizedMap(normalizedJson['description']);
    }
    if (normalizedJson['category'] == null && manifest.subject.isNotEmpty) {
      normalizedJson['category'] = manifest.subject;
    }

    var course = LearningTopic.fromJson(normalizedJson).copyWithMeta(
      author: manifest.author,
      packageId: manifest.packageId,
    );

    // 1. Always parse all quizzes/*.json files regardless of whether course.chapters is empty.
    final quizzesById = <String, LearnQuizAssessment>{};
    for (final qPath in quizFiles) {
      dynamic decoded;
      try {
        decoded = BtxNormalizationLayer.decodeJsonMapBytes(files[qPath]!);
      } catch (e) {
        findings.add(BtxValidationFinding(
          stage: 6,
          stageName: 'JSON Parsing',
          severity: 'error',
          message: 'Invalid JSON syntax in "$qPath": $e',
          path: qPath,
        ));
        continue;
      }
      if (decoded is! Map<String, dynamic>) {
        findings.add(BtxValidationFinding(
          stage: 7,
          stageName: 'Schema Validation',
          severity: 'error',
          message: 'Quiz file "$qPath" must contain a JSON object.',
          path: qPath,
        ));
        continue;
      }
      final normalizedQuiz = BtxNormalizationLayer.normalizeQuizMap(
        decoded,
        jsonPathPrefix: qPath,
        findings: findings,
      );
      final qId = normalizedQuiz['quizId']?.toString() ??
          normalizedQuiz['id']?.toString() ??
          qPath;
      final quiz = _parseQuizMap(
        qMap: normalizedQuiz,
        defaultId: qId,
        jsonPathPrefix: '$qPath -> questions',
        findings: findings,
        stats: stats,
      );
      quizzesById[qId] = quiz;
      quizzesById[qPath] = quiz;
    }

    // 2. Parse inline root normalizedJson['quizzes'] if present as Maps.
    final rootInlineQuizzes = <LearnQuizAssessment>[];
    final rawRootQuizzes = normalizedJson['quizzes'];
    if (rawRootQuizzes is List) {
      for (int qi = 0; qi < rawRootQuizzes.length; qi++) {
        final item = rawRootQuizzes[qi];
        if (item is Map<String, dynamic>) {
          final qId = item['quizId']?.toString() ??
              item['id']?.toString() ??
              'quiz_${qi + 1}';
          final quiz = _parseQuizMap(
            qMap: item,
            defaultId: qId,
            jsonPathPrefix: '${manifest.entryCourseFile} -> quizzes[$qi].questions',
            findings: findings,
            stats: stats,
          );
          quizzesById[qId] = quiz;
          rootInlineQuizzes.add(quiz);
        }
      }
    }

    // 3. Re-parse inline normalizedJson['questions'] with _parseSpecQuestion + validation.
    List<QuizQuestion> parsedRootQuestions = course.questions;
    if (normalizedJson['questions'] is List) {
      parsedRootQuestions = _parseQuestionArray(
        rawList: normalizedJson['questions'] as List<dynamic>,
        jsonPathPrefix: '${manifest.entryCourseFile} -> questions',
        findings: findings,
        stats: stats,
      );
    }

    // 4. Re-parse inline normalizedJson['finalAssessment'] if present.
    LearnQuizAssessment? parsedFinalAssessment = course.finalAssessment;
    if (normalizedJson['finalAssessment'] is Map<String, dynamic>) {
      final faMap = normalizedJson['finalAssessment'] as Map<String, dynamic>;
      parsedFinalAssessment = _parseQuizMap(
        qMap: faMap,
        defaultId: faMap['id']?.toString() ?? 'final_assessment',
        jsonPathPrefix: '${manifest.entryCourseFile} -> finalAssessment.questions',
        findings: findings,
        stats: stats,
        defaultKind: LearnAssessmentKind.finalExamination,
      );
    }

    // 5. Build chapters from normalizedJson['chapters'], normalizedJson['lessons'] (maps), or lessons/*.json.
    final attachedQuizIds = <String>{};
    List<LearnChapter> finalChapters = [];

    if (normalizedJson['chapters'] is List && (normalizedJson['chapters'] as List).isNotEmpty) {
      final rawChapters = (normalizedJson['chapters'] as List)
          .whereType<Map<String, dynamic>>()
          .toList();
      for (int ci = 0; ci < rawChapters.length; ci++) {
        final chMap = rawChapters[ci];
        final baseCh = ci < course.chapters.length
            ? course.chapters[ci]
            : LearnChapter.fromJson(chMap);
        final chAssessments = <LearnQuizAssessment>[];

        final rawChQuizzes = (chMap['quizzes'] ?? chMap['assessments']) as List<dynamic>?;
        if (rawChQuizzes != null) {
          for (int qi = 0; qi < rawChQuizzes.length; qi++) {
            final qItem = rawChQuizzes[qi];
            if (qItem is Map<String, dynamic>) {
              final qId = qItem['quizId']?.toString() ??
                  qItem['id']?.toString() ??
                  '${baseCh.id}_quiz_${qi + 1}';
              final fieldName = chMap.containsKey('quizzes') ? 'quizzes' : 'assessments';
              final parsedQuiz = _parseQuizMap(
                qMap: qItem,
                defaultId: qId,
                jsonPathPrefix:
                    '${manifest.entryCourseFile} -> chapters[$ci].$fieldName[$qi].questions',
                findings: findings,
                stats: stats,
              );
              chAssessments.add(parsedQuiz);
              attachedQuizIds.add(qId);
            } else if (qItem != null) {
              final ref = qItem.toString();
              final resolved = quizzesById[ref] ?? quizzesById['quizzes/$ref.json'];
              if (resolved != null) {
                chAssessments.add(resolved);
                attachedQuizIds.add(resolved.id);
              }
            }
          }
        }

        final relatedIds = (chMap['relatedQuizIds'] as List<dynamic>? ?? const [])
            .map((e) => e.toString());
        for (final rId in relatedIds) {
          final resolved = quizzesById[rId] ?? quizzesById['quizzes/$rId.json'];
          if (resolved != null && !chAssessments.any((a) => a.id == resolved.id)) {
            chAssessments.add(resolved);
            attachedQuizIds.add(resolved.id);
          }
        }

        finalChapters.add(baseCh.copyWith(
          assessments: chAssessments.isNotEmpty ? chAssessments : baseCh.assessments,
        ));
      }
    } else if (lessonFiles.isNotEmpty) {
      for (int i = 0; i < lessonFiles.length; i++) {
        final lMap = BtxNormalizationLayer.decodeJsonMapBytes(
          files[lessonFiles[i]]!,
        );
        final ch = _parseLessonMapToChapter(
          lMap: lMap,
          index: i,
          quizzesById: quizzesById,
          attachedQuizIds: attachedQuizIds,
        );
        finalChapters.add(ch);
      }
    } else if (courseJson['lessons'] is List) {
      final inlineLessons = (courseJson['lessons'] as List)
          .whereType<Map<String, dynamic>>()
          .toList();
      for (int i = 0; i < inlineLessons.length; i++) {
        final ch = _parseLessonMapToChapter(
          lMap: inlineLessons[i],
          index: i,
          quizzesById: quizzesById,
          attachedQuizIds: attachedQuizIds,
        );
        finalChapters.add(ch);
      }
    }

    // Attach any unattached quizzes (e.g. quizzes/*.json or root courseJson['quizzes'])
    // to the first chapter, or create a default chapter if none existed.
    final unattachedQuizzes = <LearnQuizAssessment>[];
    final seenUnattached = <String>{};
    for (final quiz in [...quizzesById.values, ...rootInlineQuizzes]) {
      if (!attachedQuizIds.contains(quiz.id) && seenUnattached.add(quiz.id)) {
        unattachedQuizzes.add(quiz);
      }
    }
    if (unattachedQuizzes.isNotEmpty) {
      if (finalChapters.isNotEmpty) {
        final first = finalChapters.first;
        finalChapters[0] = first.copyWith(
          assessments: [...first.assessments, ...unattachedQuizzes],
        );
      } else {
        finalChapters.add(LearnChapter(
          id: 'chapter_1',
          number: 1,
          title: course.title,
          description: course.summary,
          assessments: unattachedQuizzes,
          titleLocalized: course.titleLocalized,
          descriptionLocalized: course.summaryLocalized,
        ));
      }
    }

    final chapterQuestions = <QuizQuestion>[
      for (final ch in finalChapters)
        for (final a in ch.assessments) ...a.questions,
    ];

    return LearningTopic(
      id: course.id,
      courseCode: course.courseCode,
      title: course.title,
      category: course.category,
      academicYear: course.academicYear,
      semester: course.semester,
      difficultyLevel: course.difficultyLevel,
      estimatedDuration: course.estimatedDuration,
      learningObjectives: course.learningObjectives,
      author: course.author,
      packageId: course.packageId,
      summary: course.summary,
      videoUrl: course.videoUrl,
      videoDuration: course.videoDuration,
      keyNotes: course.keyNotes,
      questions: parsedRootQuestions.isNotEmpty
          ? parsedRootQuestions
          : chapterQuestions,
      chapters: finalChapters.isNotEmpty ? finalChapters : course.chapters,
      finalAssessment: parsedFinalAssessment,
      titleLocalized: course.titleLocalized,
      summaryLocalized: course.summaryLocalized,
      sourceMaterials: course.sourceMaterials,
    );
  }

  static LearnChapter _parseLessonMapToChapter({
    required Map<String, dynamic> lMap,
    required int index,
    required Map<String, LearnQuizAssessment> quizzesById,
    required Set<String> attachedQuizIds,
  }) {
    final lId = (lMap['lessonId'] ?? lMap['id'])?.toString() ?? 'lesson_${index + 1}';
    final lTitleLoc = BtxLocalization.parseLocalizedMap(
        lMap['titleLocalized'] ?? lMap['title']);
    final lTitle = BtxLocalization.resolveDynamic(lMap['title']).isNotEmpty
        ? BtxLocalization.resolveDynamic(lMap['title'])
        : 'Lesson ${index + 1}';
    final lDescLoc = BtxLocalization.parseLocalizedMap(
        lMap['descriptionLocalized'] ?? lMap['description']);
    final lDesc = BtxLocalization.resolveDynamic(lMap['description']);

    final rawSections =
        (lMap['sections'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .toList();

    final noteBlocks = <StudyNoteBlock>[];
    for (int sIdx = 0; sIdx < rawSections.length; sIdx++) {
      final sec = rawSections[sIdx];
      final sTitleLoc = BtxLocalization.parseLocalizedMap(
          sec['titleLocalized'] ?? sec['title']);
      final sTitle = BtxLocalization.resolveDynamic(sec['title']);
      final sContentRaw = sec['simpleExplanation'] ?? sec['content'];
      final sContentLoc = BtxLocalization.parseLocalizedMap(
          sec['contentLocalized'] ?? sContentRaw);
      final sContent = BtxLocalization.resolveDynamic(sContentRaw);
      final sExtraRaw = sec['extraDetail'] ?? sec['detailedExplanation'];
      final sExtraLoc = BtxLocalization.parseLocalizedMap(
          sec['extraDetailLocalized'] ?? sExtraRaw);
      final sExtra = BtxLocalization.resolveDynamic(sExtraRaw);
      final sStep = sec['step']?.toString() ?? sec['stepTag']?.toString();
      final sLevel = sec['explanationLevel']?.toString() ?? 'simple';
      final rawType = sec['type']?.toString() ?? 'paragraph';
      final blockType = StudyNoteBlockType.values.firstWhere(
        (e) => e.name.toLowerCase() == rawType.toLowerCase(),
        orElse: () => rawType == 'formula'
            ? StudyNoteBlockType.equation
            : (rawType == 'example' || rawType == 'worked_example')
                ? StudyNoteBlockType.calloutHighlight
                : StudyNoteBlockType.paragraph,
      );
      final rawItems = sec['items'] as List<dynamic>? ?? const [];
      final itemsLoc = rawItems
          .map((e) =>
              BtxLocalization.parseLocalizedMap(e) ??
              const <String, String>{})
          .toList();
      final items =
          rawItems.map((e) => BtxLocalization.resolveDynamic(e)).toList();

      if (sTitle.isNotEmpty || sContent.isNotEmpty || items.isNotEmpty) {
        noteBlocks.add(StudyNoteBlock(
          id: '${lId}_sec_${sIdx + 1}',
          type: blockType,
          title: sTitle,
          content: sContent,
          items: items,
          titleLocalized: sTitleLoc,
          contentLocalized: sContentLoc,
          itemsLocalized: itemsLoc.any((m) => m.isNotEmpty) ? itemsLoc : null,
          extraDetail: sExtra.isNotEmpty ? sExtra : null,
          extraDetailLocalized: sExtraLoc,
          explanationLevel: sLevel,
          stepTag: sStep,
        ));
      }
    }

    final combinedNotes = noteBlocks
        .map((b) => '${b.title}\n${b.content}'.trim())
        .where((s) => s.isNotEmpty)
        .join('\n\n');
    final notes = combinedNotes.isNotEmpty ? combinedNotes : lDesc;
    if (noteBlocks.isEmpty && notes.isNotEmpty) {
      noteBlocks.add(StudyNoteBlock(
        id: '${lId}_nb_1',
        type: StudyNoteBlockType.paragraph,
        title: lTitle,
        content: notes,
        titleLocalized: lTitleLoc,
        contentLocalized: lDescLoc,
      ));
    }

    final chapterVideos = <LearnVideoLesson>[];
    final rawVideos = lMap['videoLessons'] as List<dynamic>? ?? const [];
    for (int vIdx = 0; vIdx < rawVideos.length; vIdx++) {
      final v = rawVideos[vIdx];
      if (v is Map<String, dynamic>) {
        final rawSegs = (v['videoSegments'] as List<dynamic>? ?? const [])
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList();
        final vUrl = (v['videoUrl'] ?? v['filePath'] ?? v['url'])
                ?.toString()
                .trim() ??
            (rawSegs.isNotEmpty ? rawSegs.first : '');
        if (vUrl.isNotEmpty) {
          chapterVideos.add(LearnVideoLesson(
            id: v['id']?.toString() ?? '${lId}_vid_${vIdx + 1}',
            title: BtxLocalization.resolveDynamic(v['title']).isNotEmpty
                ? BtxLocalization.resolveDynamic(v['title'])
                : '$lTitle — Video',
            description: BtxLocalization.resolveDynamic(v['description']),
            videoUrl: vUrl,
            videoSegments: rawSegs,
            durationLabel: v['durationLabel']?.toString() ?? '',
          ));
        }
      }
    }

    final relatedIds =
        (lMap['relatedQuizIds'] as List<dynamic>? ?? const [])
            .map((e) => e.toString())
            .toList();
    final assessments = <LearnQuizAssessment>[];
    for (final id in relatedIds) {
      final resolved = quizzesById[id] ?? quizzesById['quizzes/$id.json'];
      if (resolved != null && !assessments.any((a) => a.id == resolved.id)) {
        assessments.add(resolved);
        attachedQuizIds.add(resolved.id);
      }
    }

    final cheatsheetBlocks = <StudyNoteBlock>[];
    final rawCheat = lMap['cheatsheet'] ?? lMap['cheatNotes'];
    if (rawCheat is List) {
      for (int cIdx = 0; cIdx < rawCheat.length; cIdx++) {
        final item = rawCheat[cIdx];
        if (item is Map<String, dynamic>) {
          final cTitleLoc = BtxLocalization.parseLocalizedMap(item['title']);
          final cContentLoc = BtxLocalization.parseLocalizedMap(
              item['content'] ?? item['body'] ?? item['formula'] ?? item['tip']);
          final cTitle = BtxLocalization.resolveDynamic(item['title']);
          final cContent = BtxLocalization.resolveDynamic(
              item['content'] ?? item['body'] ?? item['formula'] ?? item['tip']);
          final cType = (item['type']?.toString().toLowerCase() == 'formula' ||
                  item['type']?.toString().toLowerCase() == 'equation')
              ? StudyNoteBlockType.equation
              : StudyNoteBlockType.keyTakeaways;
          if (cTitle.isNotEmpty || cContent.isNotEmpty) {
            cheatsheetBlocks.add(StudyNoteBlock(
              id: '${lId}_cheat_${cIdx + 1}',
              type: cType,
              title: cTitle,
              content: cContent,
              titleLocalized: cTitleLoc,
              contentLocalized: cContentLoc,
            ));
          }
        } else if (item != null) {
          final txt = BtxLocalization.resolveDynamic(item);
          if (txt.isNotEmpty) {
            cheatsheetBlocks.add(StudyNoteBlock(
              id: '${lId}_cheat_${cIdx + 1}',
              type: StudyNoteBlockType.keyTakeaways,
              title: '',
              content: txt,
              contentLocalized: BtxLocalization.parseLocalizedMap(item),
            ));
          }
        }
      }
    }

    final subtopics = <String>[];
    final subtopicsLoc = <Map<String, String>>[];
    bool hasSubtopicLoc = false;
    final rawSubtopics = lMap['subtopics'] ?? lMap['topics'];
    if (rawSubtopics is List) {
      for (final st in rawSubtopics) {
        final text = BtxLocalization.resolveDynamic(
            st is Map ? (st['title'] ?? st['name'] ?? st) : st);
        if (text.isNotEmpty) {
          subtopics.add(text);
          final loc = BtxLocalization.parseLocalizedMap(
              st is Map ? (st['title'] ?? st['name'] ?? st) : st);
          if (loc != null) hasSubtopicLoc = true;
          subtopicsLoc.add(loc ?? {'en': text});
        }
      }
    }

    return LearnChapter(
      id: lId,
      number: LearnChapter.inferChapterNumber(lMap, fallback: index + 1),
      title: lTitle,
      description: notes,
      noteBlocks: noteBlocks,
      videoLessons: chapterVideos,
      assessments: assessments,
      cheatsheet: cheatsheetBlocks,
      subtopics: subtopics,
      subtopicsLocalized: hasSubtopicLoc ? subtopicsLoc : null,
      titleLocalized: lTitleLoc,
      descriptionLocalized: lDescLoc,
    );
  }

  static LearnQuizAssessment _parseQuizMap({
    required Map<String, dynamic> qMap,
    required String defaultId,
    required String jsonPathPrefix,
    required List<BtxValidationFinding> findings,
    required _BtxQuestionParseStats stats,
    LearnAssessmentKind defaultKind = LearnAssessmentKind.interactiveQuiz,
  }) {
    final qId = (qMap['quizId'] ?? qMap['id'])?.toString() ?? defaultId;
    final rawQuestions = qMap['questions'] as List<dynamic>? ?? const [];
    final qList = _parseQuestionArray(
      rawList: rawQuestions,
      jsonPathPrefix: jsonPathPrefix,
      findings: findings,
      stats: stats,
    );
    final qTitleLoc = BtxLocalization.parseLocalizedMap(
        qMap['titleLocalized'] ?? qMap['title']);
    final qDescLoc = BtxLocalization.parseLocalizedMap(
        qMap['descriptionLocalized'] ?? qMap['description']);
    final resolvedTitle = BtxLocalization.resolveDynamic(qMap['title']);
    final rawPrimer = (qMap['preQuizCards'] ?? qMap['quickPrimer']) as List<dynamic>? ?? const [];
    final primerCards = rawPrimer
        .whereType<Map<String, dynamic>>()
        .map(PreQuizPrimerCard.fromJson)
        .toList();
    final rawKind = qMap['kind']?.toString().trim();
    final parsedKind = rawKind != null && rawKind.isNotEmpty
        ? LearnAssessmentKind.values.firstWhere(
            (k) => k.name.toLowerCase() == rawKind.toLowerCase(),
            orElse: () => defaultKind,
          )
        : defaultKind;
    final rawConfigMap = qMap['config'] is Map<String, dynamic>
        ? qMap['config'] as Map<String, dynamic>
        : null;
    final legacyThreshold = (qMap['passingThreshold'] as num?)?.toInt();
    final hasExplicitConfigPass =
        rawConfigMap != null && rawConfigMap['passingPercentage'] is num;
    final baseConfig = rawConfigMap != null
        ? GamificationConfig.fromJson(rawConfigMap)
        : const GamificationConfig();
    final effectivePass = hasExplicitConfigPass
        ? baseConfig.passingPercentage
        : (legacyThreshold ?? baseConfig.passingPercentage);
    final syncedConfig = baseConfig.copyWith(passingPercentage: effectivePass);

    return LearnQuizAssessment(
      id: qId,
      title: resolvedTitle.isNotEmpty ? resolvedTitle : 'Chapter Quiz',
      description: BtxLocalization.resolveDynamic(qMap['description']),
      kind: parsedKind,
      questions: qList,
      config: syncedConfig,
      titleLocalized: qTitleLoc,
      descriptionLocalized: qDescLoc,
      preQuizCards: primerCards,
      targetSubtopic: (qMap['targetSubtopic'] ??
              qMap['subtopicTag'] ??
              qMap['stepTag'])
          ?.toString()
          .trim(),
      roundNumber: (qMap['roundNumber'] as num?)?.toInt(),
      roundPurpose: qMap['roundPurpose']?.toString(),
      passingThreshold: effectivePass,
      learningObjectives:
          (qMap['learningObjectives'] as List<dynamic>? ?? const [])
              .map((e) => e.toString())
              .toList(),
    );
  }

  static List<QuizQuestion> _parseQuestionArray({
    required List<dynamic> rawList,
    required String jsonPathPrefix,
    required List<BtxValidationFinding> findings,
    required _BtxQuestionParseStats stats,
  }) {
    final parsed = <QuizQuestion>[];
    for (int i = 0; i < rawList.length; i++) {
      stats.declaredCount++;
      final itemPath = '$jsonPathPrefix[$i]';
      final rawItem = rawList[i];
      if (rawItem is! Map) {
        stats.rejectedCount++;
        findings.add(BtxValidationFinding(
          stage: 7,
          stageName: 'Question Schema Validation',
          severity: 'error',
          message: 'Malformed question at $itemPath: expected JSON object.',
          path: itemPath,
        ));
        continue;
      }
      final raw = Map<String, dynamic>.from(rawItem);
      final qId = (raw['questionId'] ?? raw['id'])?.toString().trim() ?? '';
      if (qId.isEmpty) {
        stats.rejectedCount++;
        findings.add(BtxValidationFinding(
          stage: 7,
          stageName: 'Question Schema Validation',
          severity: 'error',
          message: 'Missing required "questionId" (or "id") at $itemPath.',
          path: '$itemPath.questionId',
        ));
        continue;
      }
      final prompt = BtxLocalization.resolveDynamic(
          raw['questionText'] ??
              raw['question'] ??
              raw['prompt'] ??
              raw['questionLocalized']);
      if (prompt.trim().isEmpty) {
        stats.rejectedCount++;
        findings.add(BtxValidationFinding(
          stage: 7,
          stageName: 'Question Schema Validation',
          severity: 'error',
          message: 'Missing question prompt at $itemPath (id: "$qId").',
          path: '$itemPath.question',
        ));
        continue;
      }
      final rawType = (raw['type'] ?? raw['questionType'])?.toString().trim() ?? '';
      if (rawType.isEmpty) {
        stats.rejectedCount++;
        findings.add(BtxValidationFinding(
          stage: 7,
          stageName: 'Question Schema Validation',
          severity: 'error',
          message: 'Missing required "type" at $itemPath (id: "$qId").',
          path: '$itemPath.type',
        ));
        continue;
      }
      final cap = BtxCapabilityRegistry.lookup(rawType);
      if (cap == null) {
        stats.unsupportedCount++;
        stats.rejectedCount++;
        findings.add(BtxValidationFinding(
          stage: 9,
          stageName: 'Question Type Capability Validation',
          severity: 'error',
          message:
              'Question "$qId" at $itemPath uses unsupported type "$rawType" which cannot be executed by this CloudeX runtime.',
          path: '$itemPath.type',
        ));
        continue;
      }
      if (!cap.isGeneratableByAi) {
        if (cap.typeId == 'speech_pronunciation') {
          findings.add(BtxValidationFinding(
            stage: 9,
            stageName: 'Question Type Capability Validation',
            severity: 'warning',
            message:
                'Question "$qId" at $itemPath uses "speech_pronunciation" which runs in self-practice mode (automatic ASR scoring is deferred).',
            path: '$itemPath.type',
          ));
        } else {
          stats.unsupportedCount++;
          stats.rejectedCount++;
          findings.add(BtxValidationFinding(
            stage: 9,
            stageName: 'Question Type Capability Validation',
            severity: 'error',
            message:
                'Question "$qId" at $itemPath uses ${cap.supportState.name} type "$rawType" which cannot be executed by this CloudeX runtime.',
            path: '$itemPath.type',
          ));
          continue;
        }
      }

      try {
        final q = _parseSpecQuestion(raw);
        if (_isChoiceQuestionType(q) && q.options.isEmpty) {
          stats.rejectedCount++;
          findings.add(BtxValidationFinding(
            stage: 7,
            stageName: 'Question Schema Validation',
            severity: 'error',
            message:
                'Question "$qId" at $itemPath (${q.type.name}) requires non-empty "options".',
            path: '$itemPath.options',
          ));
          continue;
        }
        stats.parsedCount++;
        parsed.add(q);
      } catch (e) {
        stats.rejectedCount++;
        findings.add(BtxValidationFinding(
          stage: 7,
          stageName: 'Question Schema Validation',
          severity: 'error',
          message: 'Failed to parse question "$qId" at $itemPath: $e',
          path: itemPath,
        ));
      }
    }
    return parsed;
  }

  static bool _isChoiceQuestionType(QuizQuestion q) {
    const choiceTypes = {
      'multiple_choice',
      'multiple_select',
      'choose_best_sentence',
      'odd_one_out',
      'identify_incorrect',
      'scenario_based',
      'assertion_reason',
      'formula_selection',
      'fault_diagnosis',
    };
    return choiceTypes.contains(q.effectiveCanonicalTypeId);
  }

  static QuizQuestion _parseSpecQuestion(Map<String, dynamic> raw) {
    final rawFastIdx = raw['correctOptionIndex'];
    final rawFastOpts = raw['options'];
    final canUseDirectModelJson = raw.containsKey('question') &&
        raw.containsKey('correctOptionIndex') &&
        raw.containsKey('canonicalTypeId') &&
        !raw.containsKey('questionText') &&
        !raw.containsKey('acceptedAnswers') &&
        raw['question'] is String &&
        raw['explanation'] is String? &&
        raw['hint'] is String? &&
        (rawFastOpts == null ||
            (rawFastOpts is List && rawFastOpts.every((e) => e is String))) &&
        rawFastIdx is int &&
        ((rawFastOpts as List?)?.isEmpty != false ||
            (rawFastIdx >= 0 && rawFastIdx < (rawFastOpts as List).length));
    if (canUseDirectModelJson) {
      return QuizQuestion.fromJson(raw);
    }

    final qId = (raw['questionId'] ?? raw['id'])?.toString() ?? 'q_1';
    final rawQuestion = raw['questionText'] ?? raw['question'] ?? raw['prompt'];
    final questionLoc = BtxLocalization.parseLocalizedMap(
        raw['questionLocalized'] ?? rawQuestion);
    final prompt = BtxLocalization.resolveDynamic(rawQuestion);

    final rawType =
        (raw['type'] ?? raw['questionType'])?.toString() ?? 'multiple_choice';
    final normType = rawType.replaceAll('_', '').toLowerCase();
    final registryType = BtxCapabilityRegistry.lookup(rawType)?.quizQuestionType;
    final type = registryType ??
        QuizQuestionType.values.firstWhere(
      (t) =>
          t.name.toLowerCase() == normType ||
          t.name.toLowerCase() == rawType.toLowerCase(),
      orElse: () {
        if (normType == 'multipleselect') {
          return QuizQuestionType.multipleSelection;
        }
        if (normType == 'numerical' || normType == 'numericalcalculation') {
          return QuizQuestionType.mathResponse;
        }
        if (normType == 'choosebestsentence' || normType == 'bestsentence') {
          return QuizQuestionType.chooseBestSentence;
        }
        if (normType == 'imageselection') {
          return QuizQuestionType.imageSelection;
        }
        if (normType == 'sentenceordering') {
          return QuizQuestionType.sentenceOrdering;
        }
        if (normType == 'processordering') {
          return QuizQuestionType.processOrdering;
        }
        if (normType == 'flowchart' || normType == 'flowchartbuilder') {
          return QuizQuestionType.flowchartBuilder;
        }
        if (normType == 'pseudocode' || normType == 'pseudocodebuilder') {
          return QuizQuestionType.pseudocodeBuilder;
        }
        return QuizQuestionType.multipleChoice;
      },
    );

    // Parse options (supports String list, Map list [{id: "A", text: ...}], and choices alias)
    final rawOptions =
        (raw['options'] ?? raw['choices'] ?? raw['items']) as List<dynamic>? ??
            const [];
    final optionIds = <String>[];
    final options = <String>[];
    final optionsLoc = <Map<String, String>>[];
    bool hasAnyOptionLoc = false;

    for (int i = 0; i < rawOptions.length; i++) {
      final item = rawOptions[i];
      if (item is Map) {
        final hasExplicitTextField = item.containsKey('text') ||
            item.containsKey('label') ||
            item.containsKey('value') ||
            item.containsKey('option') ||
            item.containsKey('content') ||
            item.containsKey('name');
        final directLoc =
            !hasExplicitTextField ? BtxLocalization.parseLocalizedMap(item) : null;
        final optId = (item['id'] ?? String.fromCharCode(65 + i)).toString();
        final textRaw = directLoc ??
            item['text'] ??
            item['label'] ??
            item['value'] ??
            item['option'] ??
            item['content'] ??
            item['name'] ??
            '';
        final locMap = directLoc ?? BtxLocalization.parseLocalizedMap(textRaw);
        final resolved = BtxLocalization.resolveDynamic(textRaw).trim();
        if (resolved.isEmpty) continue;
        if (locMap != null) hasAnyOptionLoc = true;
        optionIds.add(optId);
        options.add(resolved);
        optionsLoc.add(locMap ?? const {});
      } else {
        final locMap = BtxLocalization.parseLocalizedMap(item);
        final resolved = BtxLocalization.resolveDynamic(item).trim();
        if (resolved.isEmpty) continue;
        if (locMap != null) hasAnyOptionLoc = true;
        optionIds.add(String.fromCharCode(65 + i));
        options.add(resolved);
        optionsLoc.add(locMap ?? const {});
      }
    }

    // Default True/False options if omitted
    if (type == QuizQuestionType.trueFalse && options.isEmpty) {
      optionIds.addAll(['true', 'false']);
      options.addAll(['True', 'False']);
      optionsLoc.addAll([
        {'en': 'True', 'ms': 'Benar'},
        {'en': 'False', 'ms': 'Palsu'},
      ]);
      hasAnyOptionLoc = true;
    }

    int resolveOptionRef(dynamic ref) {
      if (ref is int) return ref;
      if (ref is bool && type == QuizQuestionType.trueFalse) {
        return ref ? 0 : 1;
      }
      final refStr = ref.toString().trim();
      if (refStr.isEmpty) return -1;
      final asInt = int.tryParse(refStr);
      if (asInt != null && asInt >= 0 && asInt < options.length) {
        return asInt;
      }
      final idIdx = optionIds.indexWhere(
          (id) => id.toLowerCase() == refStr.toLowerCase());
      if (idIdx >= 0) return idIdx;
      final txtIdx = options.indexWhere(
          (opt) => opt.toLowerCase() == refStr.toLowerCase());
      if (txtIdx >= 0) return txtIdx;
      for (int i = 0; i < optionsLoc.length; i++) {
        if (optionsLoc[i].values.any(
            (v) => v.toLowerCase() == refStr.toLowerCase())) {
          return i;
        }
      }
      return -1;
    }

    dynamic pickNonEmptyAnswer(List<dynamic> candidates) {
      for (final c in candidates) {
        if (c == null) continue;
        if (c is List && c.isEmpty) continue;
        if (c is String && c.trim().isEmpty) continue;
        return c;
      }
      return null;
    }

    int correctIdx = -1;
    final correctIndices = <int>[];
    final ca = pickNonEmptyAnswer([
      raw['correctAnswer'],
      raw['answer'],
      raw['correctIndices'],
      raw['correctOptionIndices'],
      raw['correctIndex'],
      raw['correctOptionIndex'],
    ]);

    if (ca != null) {
      if (ca is List) {
        for (final entry in ca) {
          final resolved = resolveOptionRef(entry);
          if (resolved >= 0) correctIndices.add(resolved);
        }
        if (correctIndices.isNotEmpty) {
          correctIdx = correctIndices.first;
        }
      } else {
        correctIdx = resolveOptionRef(ca);
        if (correctIdx >= 0) correctIndices.add(correctIdx);
      }
    }
    if (correctIdx < 0) {
      final explicitIdx = raw['correctOptionIndex'] ?? raw['correctIndex'];
      if (explicitIdx is int && explicitIdx >= 0) {
        correctIdx = explicitIdx;
        if (correctIndices.isEmpty) correctIndices.add(explicitIdx);
      }
    }

    // Matching pairs (preserving bilingual left/right maps when provided)
    final matchingPairs = <String, String>{};
    final matchingPairsLocalized = <Map<String, String>>[];
    final rawPairs = raw['matchingPairs'] ?? raw['pairs'];
    if (rawPairs is Map) {
      rawPairs.forEach((k, v) {
        if (k != null && v != null) {
          final l = k.toString();
          final r = BtxLocalization.resolveDynamic(v);
          matchingPairs[l] = r;
          final rLoc = BtxLocalization.parseLocalizedMap(v);
          if (rLoc != null) {
            matchingPairsLocalized.add({
              'left': l,
              'leftEn': l,
              'leftMs': l,
              'right': r,
              'rightEn': rLoc['en'] ?? r,
              'rightMs': rLoc['ms'] ?? r,
            });
          }
        }
      });
    } else if (rawPairs is List) {
      for (final p in rawPairs) {
        if (p is Map) {
          final lRaw = p['left'] ?? p['key'];
          final rRaw = p['right'] ?? p['value'];
          final l = BtxLocalization.resolveDynamic(lRaw);
          final r = BtxLocalization.resolveDynamic(rRaw);
          if (l.isNotEmpty && r.isNotEmpty) {
            matchingPairs[l] = r;
            final lLoc = BtxLocalization.parseLocalizedMap(lRaw);
            final rLoc = BtxLocalization.parseLocalizedMap(rRaw);
            if (lLoc != null || rLoc != null) {
              matchingPairsLocalized.add({
                'left': l,
                'leftEn': lLoc?['en'] ?? l,
                'leftMs': lLoc?['ms'] ?? l,
                'right': r,
                'rightEn': rLoc?['en'] ?? r,
                'rightMs': rLoc?['ms'] ?? r,
              });
            }
          }
        }
      }
    }

    // Accepted answers for fillInBlank / typeAnswer / mathResponse
    final acceptedAnswers = <String>[];
    final rawAcc = raw['acceptedAnswers'] ?? raw['acceptableAnswers'];
    if (rawAcc is List) {
      for (final a in rawAcc) {
        final s = BtxLocalization.resolveDynamic(a).trim();
        if (s.isNotEmpty) acceptedAnswers.add(s);
      }
    }
    if (acceptedAnswers.isEmpty &&
        (type == QuizQuestionType.fillInBlank ||
            type == QuizQuestionType.typeAnswer ||
            type == QuizQuestionType.mathResponse) &&
        ca != null) {
      if (ca is List) {
        for (final a in ca) {
          final s = BtxLocalization.resolveDynamic(a).trim();
          if (s.isNotEmpty) acceptedAnswers.add(s);
        }
      } else {
        final s = BtxLocalization.resolveDynamic(ca).trim();
        if (s.isNotEmpty) acceptedAnswers.add(s);
      }
    }

    // Subjective & Rubric
    final isSubjective = raw['isSubjective'] == true ||
        type == QuizQuestionType.shortAnswer ||
        type == QuizQuestionType.longAnswer;
    final rawRubric =
        raw['rubric'] ?? raw['markingCriteria'] ?? raw['gradingCriteria'];
    final rubricLoc = BtxLocalization.parseLocalizedMap(
        raw['rubricLocalized'] ?? rawRubric);
    final rubricText = BtxLocalization.resolveDynamic(rawRubric);
    final sampleAnswer = BtxLocalization.resolveDynamic(
        raw['sampleAnswer'] ?? (isSubjective ? ca : null));

    final explanationLoc = BtxLocalization.parseLocalizedMap(
        raw['explanationLocalized'] ?? raw['explanation']);
    final hintLoc =
        BtxLocalization.parseLocalizedMap(raw['hintLocalized'] ?? raw['hint']);

    String? imageUrl;
    String? videoUrl;
    String? audioUrl;
    void applyMediaEntry(dynamic entry) {
      if (entry is Map) {
        final mType = entry['mediaType']?.toString().toLowerCase() ?? '';
        final mPath = (entry['filePath'] ?? entry['path'] ?? entry['url'])?.toString() ?? '';
        if (mPath.isEmpty) return;
        if (mType == 'image' || mType == 'diagram') {
          imageUrl ??= mPath;
        } else if (mType == 'video') {
          videoUrl ??= mPath;
        } else if (mType == 'audio') {
          audioUrl ??= mPath;
        }
      } else if (entry is String && entry.trim().isNotEmpty) {
        final lower = entry.toLowerCase();
        if (lower.endsWith('.mp4') || lower.endsWith('.webm') || lower.endsWith('.mov')) {
          videoUrl ??= entry;
        } else if (lower.endsWith('.mp3') || lower.endsWith('.wav') || lower.endsWith('.m4a')) {
          audioUrl ??= entry;
        } else {
          imageUrl ??= entry;
        }
      }
    }

    final media = raw['media'];
    if (media is List) {
      for (final m in media) {
        applyMediaEntry(m);
      }
    } else {
      applyMediaEntry(media);
    }

    final rawInstruction = raw['instruction'] ?? raw['instructions'];
    final instructionsLoc = BtxLocalization.parseLocalizedMap(
        raw['instructionsLocalized'] ?? rawInstruction);
    final instructionsText = BtxLocalization.resolveDynamic(rawInstruction);
    final optionImages = (raw['optionImages'] is List
            ? raw['optionImages'] as List<dynamic>
            : const <dynamic>[])
        .map((e) => e.toString())
        .where((s) => s.trim().isNotEmpty)
        .toList();
    final fcModeRaw = raw['flowchartMode']?.toString();
    final fcMode = fcModeRaw == null
        ? null
        : FlowchartQuestionMode.values.firstWhere(
            (m) =>
                m.name.toLowerCase() ==
                fcModeRaw.toLowerCase().replaceAll('_', ''),
            orElse: () => FlowchartQuestionMode.codeToFlowchart,
          );
    final expectedFc = raw['expectedFlowchart'] is Map
        ? FlowchartGraph.fromJson(
            Map<String, dynamic>.from(raw['expectedFlowchart'] as Map))
        : null;
    final starterFc = raw['starterFlowchart'] is Map
        ? FlowchartGraph.fromJson(
            Map<String, dynamic>.from(raw['starterFlowchart'] as Map))
        : null;
    final fcOptions = (raw['flowchartOptions'] is List
            ? raw['flowchartOptions'] as List<dynamic>
            : const <dynamic>[])
        .whereType<Map>()
        .map((e) => FlowchartGraph.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final rawExpectedPseudo = raw['expectedPseudocode'];
    final expectedPseudo = rawExpectedPseudo is List
        ? rawExpectedPseudo.map((e) => e.toString()).toList()
        : (rawExpectedPseudo is String && rawExpectedPseudo.trim().isNotEmpty
            ? rawExpectedPseudo.split('\n')
            : <String>[]);
    final rawStarterPseudo = raw['starterPseudocode'];
    final starterPseudo = rawStarterPseudo is List
        ? rawStarterPseudo.map((e) => e.toString()).toList()
        : (rawStarterPseudo is String && rawStarterPseudo.trim().isNotEmpty
            ? rawStarterPseudo.split('\n')
            : <String>[]);

    return QuizQuestion(
      id: qId,
      type: type,
      question: prompt,
      options: options,
      correctOptionIndex: correctIdx,
      correctOptionIndices: correctIndices,
      matchingPairs: matchingPairs,
      isSubjective: isSubjective,
      sampleAnswer: sampleAnswer.isNotEmpty ? sampleAnswer : rubricText,
      acceptableAnswers: acceptedAnswers,
      explanation: BtxLocalization.resolveDynamic(raw['explanation']),
      hint: raw['hint'] == null
          ? null
          : BtxLocalization.resolveDynamic(raw['hint']),
      imageUrl: imageUrl ?? raw['imageUrl']?.toString(),
      diagramType: raw['diagramType']?.toString(),
      diagramHotspots: (raw['diagramHotspots'] is List
              ? raw['diagramHotspots'] as List<dynamic>
              : const <dynamic>[])
          .whereType<Map>()
          .map((e) => DiagramHotspot.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      targetHotspotId: raw['targetHotspotId']?.toString(),
      videoUrl: videoUrl ?? raw['videoUrl']?.toString(),
      audioUrl: audioUrl ?? raw['audioUrl']?.toString(),
      audioTranscript: raw['audioTranscript']?.toString(),
      maxAudioReplays: (raw['maxAudioReplays'] as num?)?.toInt(),
      codeSnippet: raw['codeSnippet']?.toString(),
      contentBlocks: (raw['contentBlocks'] is List
              ? raw['contentBlocks'] as List<dynamic>
              : const <dynamic>[])
          .whereType<Map>()
          .map((e) => QuizMediaBlock.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      optionImages: optionImages,
      difficulty: raw['difficulty']?.toString() ?? 'medium',
      points: (raw['points'] as num?)?.toInt() ?? 10,
      questionLocalized: questionLoc,
      optionsLocalized: hasAnyOptionLoc ? optionsLoc : null,
      explanationLocalized: explanationLoc,
      hintLocalized: hintLoc,
      rubric: rubricText.isNotEmpty ? rubricText : null,
      rubricLocalized: rubricLoc,
      numericTolerance: (raw['tolerance'] ?? raw['numericTolerance']) is num
          ? ((raw['tolerance'] ?? raw['numericTolerance']) as num).toDouble()
          : null,
      instructions: instructionsText.isNotEmpty ? instructionsText : null,
      instructionsLocalized: instructionsLoc,
      sourceReference: raw['sourceReference']?.toString(),
      timeLimitSeconds: (raw['timeLimitSeconds'] as num?)?.toInt(),
      unit: raw['unit']?.toString(),
      flowchartMode: fcMode,
      expectedFlowchart: expectedFc,
      starterFlowchart: starterFc,
      flowchartOptions: fcOptions,
      expectedPseudocode: expectedPseudo,
      starterPseudocode: starterPseudo,
      canonicalTypeId: BtxCapabilityRegistry.normalizeTypeId(rawType),
      interactionData: () {
        final base = raw['interactionData'] is Map
            ? Map<String, dynamic>.from(raw['interactionData'] as Map)
            : (raw['payload'] is Map
                ? Map<String, dynamic>.from(raw['payload'] as Map)
                : <String, dynamic>{});
        for (final key in const [
          'matchingInteractionMode',
          'allowTapToPair',
          'allowDragToPair',
          'allowPairReplacement',
          'allowResetPairs',
          'shuffleLeftItems',
          'shuffleRightItems',
          'subtopicTag',
          'stepTag',
          'isReview',
        ]) {
          if (raw.containsKey(key) && !base.containsKey(key)) {
            base[key] = raw[key];
          }
        }
        if (matchingPairsLocalized.isNotEmpty) {
          base['matchingPairsLocalized'] = matchingPairsLocalized;
        }
        return base.isEmpty ? null : base;
      }(),
      displayTitle: raw['displayTitle'] == null
          ? null
          : BtxLocalization.resolveDynamic(raw['displayTitle']),
      displayTitleLocalized: BtxLocalization.parseLocalizedMap(
          raw['displayTitleLocalized'] ?? raw['displayTitle']),
      supportingContent: raw['supportingContent'] == null
          ? null
          : BtxLocalization.resolveDynamic(raw['supportingContent']),
      supportingContentLocalized: BtxLocalization.parseLocalizedMap(
          raw['supportingContentLocalized'] ?? raw['supportingContent']),
      answerPrompt: raw['answerPrompt'] == null
          ? null
          : BtxLocalization.resolveDynamic(raw['answerPrompt']),
      answerPromptLocalized: BtxLocalization.parseLocalizedMap(
          raw['answerPromptLocalized'] ?? raw['answerPrompt']),
      feedback: raw['feedback'] is Map
          ? Map<String, dynamic>.from(raw['feedback'] as Map)
          : null,
      learningObjective: raw['learningObjective']?.toString(),
      conceptTested: raw['conceptTested']?.toString(),
      skillTested: raw['skillTested']?.toString(),
      questionPattern: raw['questionPattern']?.toString(),
      cognitiveLevel: raw['cognitiveLevel']?.toString(),
      verificationStatus: raw['verificationStatus']?.toString(),
      subtopicTag: (raw['subtopicTag'] ?? raw['stepTag'])?.toString(),
      isReview: raw['isReview'] == true ||
          (raw['interactionData'] is Map &&
              (raw['interactionData'] as Map)['isReview'] == true),
      roundNumber: (raw['roundNumber'] as num?)?.toInt(),
      sourceQuestionId: raw['sourceQuestionId']?.toString(),
      sourceSubtopicTag: raw['sourceSubtopicTag']?.toString(),
      estimatedTimeSeconds:
          (raw['estimatedTimeSeconds'] as num?)?.toInt() ??
              (raw['timeLimitSeconds'] as num?)?.toInt(),
      marks: (raw['marks'] as num?)?.toInt() ??
          (raw['points'] as num?)?.toInt(),
    );
  }

  /// Transactional import of a `.btx` or compatible `.zip` file.
  /// Never modifies, renames, or deletes the user's original file.
  static Future<BtxInspectionResult> importBtxFile(
    File file, {
    BtxDuplicateResolution duplicateResolution = BtxDuplicateResolution.replace,
    bool syncToGeneralStorage = false,
    String? hfToken,
    String? hfRepoId,
    void Function(double progress, String stage)? onProgress,
    bool Function()? isCancelled,
  }) async {
    onProgress?.call(0.05, 'Reading package file...');
    final bytes = await file.readAsBytes();
    final originalName = file.path.split(Platform.pathSeparator).last;
    return importBtxBytes(
      bytes,
      originalFileName: originalName,
      duplicateResolution: duplicateResolution,
      syncToGeneralStorage: syncToGeneralStorage,
      onProgress: onProgress,
      isCancelled: isCancelled,
    );
  }

  /// Transactional import from verified `.btx`/`.zip` bytes (supports Safe Repair output).
  static Future<BtxInspectionResult> importBtxBytes(
    Uint8List bytes, {
    required String originalFileName,
    BtxDuplicateResolution duplicateResolution = BtxDuplicateResolution.replace,
    bool syncToGeneralStorage = false,
    String? hfToken,
    String? hfRepoId,
    void Function(double progress, String stage)? onProgress,
    bool Function()? isCancelled,
  }) async {
    if (isCancelled?.call() == true) {
      return const BtxInspectionResult(
        isValid: false,
        errorMessage: 'Import cancelled by user.',
      );
    }

    onProgress?.call(0.15, 'Validating BTX structure & security...');
    final existing = await getInstalledCourses();
    final existingIds = <String>{
      for (final c in existing) ...[
        c.id,
        if (c.packageId != null) c.packageId!,
      ]
    };
    final inspection = await inspectBtxBytesAsync(
      bytes,
      existingCourseIds: existingIds,
      fileName: originalFileName,
    );
    if (!inspection.isValid ||
        inspection.course == null ||
        inspection.manifest == null) {
      return inspection;
    }

    if (inspection.isDuplicateCourse &&
        duplicateResolution == BtxDuplicateResolution.cancel) {
      return inspection;
    }

    var targetCourse = inspection.course!;
    var targetPackageId = inspection.manifest!.packageId;
    if (inspection.isDuplicateCourse &&
        duplicateResolution == BtxDuplicateResolution.importAsCopy) {
      final suffix = DateTime.now().millisecondsSinceEpoch % 100000;
      targetPackageId = '${targetPackageId}_copy_$suffix';
      targetCourse = LearningTopic(
        id: '${targetCourse.id}_copy_$suffix',
        courseCode: targetCourse.courseCode,
        title: '${targetCourse.title} (Copy)',
        category: targetCourse.category,
        academicYear: targetCourse.academicYear,
        semester: targetCourse.semester,
        difficultyLevel: targetCourse.difficultyLevel,
        author: targetCourse.author,
        packageId: targetPackageId,
        summary: targetCourse.summary,
        videoUrl: targetCourse.videoUrl,
        videoDuration: targetCourse.videoDuration,
        keyNotes: targetCourse.keyNotes,
        questions: targetCourse.questions,
        chapters: targetCourse.chapters,
      );
    }

    Directory? stagingDir;
    try {
      onProgress?.call(0.4, 'Preparing isolated staging directory...');
      final supportDir = await getApplicationSupportDirectory();
      stagingDir = Directory(
        '${supportDir.path}/btx_staging_${DateTime.now().microsecondsSinceEpoch}',
      );
      await stagingDir.create(recursive: true);

      final entries = inspection.archiveFiles.entries.toList();
      for (int i = 0; i < entries.length; i++) {
        if (isCancelled?.call() == true) {
          throw StateError('Import cancelled by user.');
        }
        final entry = entries[i];
        final safeRelPath = entry.key
            .replaceAll('\\', '/')
            .split('/')
            .where((seg) => seg.isNotEmpty && seg != '..' && seg != '.')
            .join('/');
        if (safeRelPath.isEmpty) continue;
        final outFile = File('${stagingDir.path}/$safeRelPath');
        await outFile.parent.create(recursive: true);
        await outFile.writeAsBytes(entry.value, flush: true);
        onProgress?.call(
          0.4 + (0.4 * ((i + 1) / entries.length)),
          'Extracting ${entry.key}...',
        );
      }

      // Preserve original downloaded archive AND store normalized real PKZIP .btx archive
      final originalDir = Directory('${stagingDir.path}/original');
      await originalDir.create(recursive: true);
      final safeOrigName = originalFileName
          .replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_')
          .trim();
      if (safeOrigName.isNotEmpty && safeOrigName != 'source.btx') {
        await File('${originalDir.path}/$safeOrigName')
            .writeAsBytes(bytes, flush: true);
      }
      final normalizedBtxBytes = _encodePkZipStore(inspection.archiveFiles);
      await File('${originalDir.path}/source.btx')
          .writeAsBytes(normalizedBtxBytes, flush: true);

      if (isCancelled?.call() == true) {
        throw StateError('Import cancelled by user.');
      }

      onProgress?.call(0.85, 'Finalizing course installation...');
      final finalPkgDir =
          Directory('${supportDir.path}/btx_packages/$targetPackageId');
      if (await finalPkgDir.exists()) {
        await finalPkgDir.delete(recursive: true);
      }
      await finalPkgDir.parent.create(recursive: true);
      await stagingDir.rename(finalPkgDir.path);
      stagingDir = null;

      await saveInstalledCourse(targetCourse);

      bool cloudSynced = false;
      String? cloudSyncError;
      if (syncToGeneralStorage) {
        onProgress?.call(0.92, 'Syncing package to Cloud Storage...');
        cloudSynced = await syncPackageToGeneralStorage(
          courseId: targetCourse.id,
          packageDir: finalPkgDir,
          token: hfToken,
          datasetRepoId: hfRepoId,
        );
        if (!cloudSynced) {
          cloudSyncError =
              'Saved locally, but cloud sync requires a connected Hugging Face API key & dataset.';
        }
      }

      final now = DateTime.now();
      await savePackageRecord(BtxPackageRecord(
        packageId: targetPackageId,
        courseId: targetCourse.id,
        packageName: originalFileName,
        title: targetCourse.title,
        btxVersion: inspection.manifest!.formatVersion,
        originalContentVersion: inspection.manifest!.contentVersion,
        editedContentVersion: inspection.manifest!.contentVersion,
        lessonCount: inspection.report.lessonCount,
        quizCount: inspection.report.quizCount,
        questionCount: inspection.report.questionCount,
        imageCount: inspection.report.imageCount,
        videoCount: inspection.report.videoCount,
        audioCount: inspection.report.audioCount,
        packageSizeBytes: bytes.length,
        validationStatus: inspection.report.status,
        importedAt: now,
        lastModifiedAt: now,
        changeHistory: ['Imported v${inspection.manifest!.contentVersion}'],
        syncedToCloud: cloudSynced,
      ));

      onProgress?.call(1.0, 'Import complete');
      return BtxInspectionResult(
        isValid: true,
        manifest: inspection.manifest,
        course: targetCourse,
        archiveFiles: inspection.archiveFiles,
        totalBytes: inspection.totalBytes,
        packageSha256: inspection.packageSha256,
        isDuplicateCourse: inspection.isDuplicateCourse,
        containerFormat: inspection.containerFormat,
        cloudSynced: cloudSynced,
        cloudSyncError: cloudSyncError,
        report: inspection.report,
      );
    } catch (e) {
      if (stagingDir != null && await stagingDir.exists()) {
        try {
          await stagingDir.delete(recursive: true);
        } catch (_) {}
      }
      return BtxInspectionResult(
        isValid: false,
        errorMessage: 'Failed to import package: $e',
        containerFormat: inspection.containerFormat,
        report: inspection.report,
      );
    }
  }

  static const String _personalElearningDatasetKey =
      'cdx_elearning_personal_dataset_id_v1';

  /// Returns the user's saved personal eLearning Dataset ID (if any).
  static Future<String> getPersonalElearningDatasetId() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = (prefs.getString(_personalElearningDatasetKey) ?? '').trim();
    if (saved.isNotEmpty) return saved;
    final repo = (prefs.getString('hf_repo_id') ??
            prefs.getString('hf_dataset') ??
            '')
        .trim();
    return repo;
  }

  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage();

  /// Resolves the user's Hugging Face token from explicit arg, FlutterSecureStorage
  /// (where CloudState stores it), or SharedPreferences fallback.
  static Future<String> _resolveHfToken({String? explicitToken}) async {
    if (explicitToken != null && explicitToken.trim().isNotEmpty) {
      return explicitToken.trim();
    }
    try {
      final secureTok = (await _secureStorage.read(key: 'hf_token') ?? '').trim();
      if (secureTok.isNotEmpty) return secureTok;
    } catch (_) {}
    try {
      final prefs = await SharedPreferences.getInstance();
      final prefTok = (prefs.getString('hf_token') ?? '').trim();
      if (prefTok.isNotEmpty) return prefTok;
    } catch (_) {}
    return '';
  }

  /// Ensures every eLearning user has their own dedicated personal Hugging Face
  /// dataset ID so they can upload, access, and delete their own BTX quizzes.
  static Future<String> ensurePersonalElearningDataset({
    String? token,
    String? preferredDatasetId,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (preferredDatasetId != null && preferredDatasetId.trim().isNotEmpty) {
      return preferredDatasetId.trim();
    }
    final existing =
        (prefs.getString(_personalElearningDatasetKey) ?? '').trim();
    if (existing.isNotEmpty) return existing;

    final primaryRepo = (prefs.getString('hf_repo_id') ??
            prefs.getString('hf_dataset') ??
            '')
        .trim();
    if (primaryRepo.isNotEmpty) {
      await prefs.setString(_personalElearningDatasetKey, primaryRepo);
      return primaryRepo;
    }

    final resolvedToken = await _resolveHfToken(explicitToken: token);
    if (resolvedToken.isNotEmpty) {
      try {
        final opaque = HfService.generateOpaqueDatasetName().substring(1, 10);
        final createdRepo = await HfService.createDataset(
          token: resolvedToken,
          name: 'elearn-$opaque',
          isPrivate: true,
        );
        if (createdRepo.isNotEmpty) {
          await prefs.setString(_personalElearningDatasetKey, createdRepo);
          return createdRepo;
        }
      } catch (_) {}
    }

    return '';
  }

  /// Permanently deletes an installed BTX package locally (extracted folder,
  /// package record, installed course cache) AND removes its files from the
  /// user's Cloud dataset on Hugging Face.
  static Future<bool> deleteInstalledPackage({
    required String courseId,
    String? packageId,
    String? token,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final targetPkgId =
        (packageId != null && packageId.isNotEmpty) ? packageId : courseId;

    // 1. Remove local extracted directory
    try {
      final supportDir = await getApplicationSupportDirectory();
      for (final id in {courseId, targetPkgId}) {
        final dir = Directory('${supportDir.path}/btx_packages/$id');
        if (await dir.exists()) {
          await dir.delete(recursive: true);
        }
      }
    } catch (_) {}

    // 2. Remove from package records & installed courses
    try {
      final recs = await getPackageRecords();
      recs.removeWhere(
          (r) => r.courseId == courseId || r.packageId == targetPkgId);
      await prefs.setString(
        _packageRecordsKey,
        jsonEncode(recs.map((r) => r.toJson()).toList()),
      );
    } catch (_) {}

    try {
      final installed = await getInstalledCourses();
      installed.removeWhere(
          (c) => c.id == courseId || c.packageId == targetPkgId);
      await prefs.setString(
        _installedCoursesKey,
        jsonEncode(installed.map((c) => c.toJson()).toList()),
      );
    } catch (_) {}

    // 3. Delete from user's Cloud dataset(s) on Hugging Face
    final resolvedToken = await _resolveHfToken(explicitToken: token);
    final targetDatasets = <String>{
      await getPersonalElearningDatasetId(),
      (prefs.getString('hf_repo_id') ?? '').trim(),
      (prefs.getString('hf_dataset') ?? '').trim(),
    }..removeWhere((id) => id.isEmpty);

    if (resolvedToken.isNotEmpty && targetDatasets.isNotEmpty) {
      for (final datasetId in targetDatasets) {
        try {
          await HfService.deleteFilesBatch(
            repoId: datasetId,
            token: resolvedToken,
            targetPaths: [
              'CloudeX/Learn/Courses/$courseId/original/source.btx',
              'CloudeX/Learn/Courses/$courseId/course.json',
            ],
            commitMessage: 'Delete BTX package $courseId',
            purgeGitHistory: false,
          );
        } catch (_) {}
      }
    }

    return true;
  }

  /// Syncs extracted BTX course assets & `original/source.btx` to the user's
  /// Cloud Dataset (`CloudeX/Learn/Courses/{courseId}/...`), never Private Vault.
  static Future<bool> syncPackageToGeneralStorage({
    required String courseId,
    required Directory packageDir,
    String? token,
    String? datasetRepoId,
  }) async {
    try {
      final resolvedToken = await _resolveHfToken(explicitToken: token);
      final resolvedDataset = await ensurePersonalElearningDataset(
        token: resolvedToken,
        preferredDatasetId: datasetRepoId,
      );
      if (resolvedToken.isEmpty || resolvedDataset.isEmpty) {
        return false;
      }

      final sourceBtx = File('${packageDir.path}/original/source.btx');
      if (await sourceBtx.exists()) {
        await HfService.uploadFile(
          token: resolvedToken,
          repoId: resolvedDataset,
          file: sourceBtx,
          targetPath: 'CloudeX/Learn/Courses/$courseId/original/source.btx',
        );
      }
      final courseFile = File('${packageDir.path}/course.json');
      if (await courseFile.exists()) {
        await HfService.uploadFile(
          token: resolvedToken,
          repoId: resolvedDataset,
          file: courseFile,
          targetPath: 'CloudeX/Learn/Courses/$courseId/course.json',
        );
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Resolves a relative BTX media path (e.g., `media/images/circuit.png`) to the
  /// extracted local file on disk if available.
  static Future<File?> resolveLocalMediaFile({
    required String? packageId,
    required String relativePath,
  }) async {
    if (packageId == null || packageId.isEmpty) return null;
    final clean = relativePath
        .replaceAll('\\', '/')
        .split('/')
        .where((s) => s.isNotEmpty && s != '..' && s != '.')
        .join('/');
    if (clean.isEmpty) return null;
    try {
      final supportDir = await getApplicationSupportDirectory();
      final candidate = File('${supportDir.path}/btx_packages/$packageId/$clean');
      if (await candidate.exists()) {
        return candidate;
      }
    } catch (_) {}
    return null;
  }

  /// Returns retained original `.btx` backup bytes if available, or builds a fresh `.btx`.
  static Future<Uint8List> getOrBuildBtxArchive(LearningTopic course) async {
    try {
      if (course.packageId != null && course.packageId!.isNotEmpty) {
        final supportDir = await getApplicationSupportDirectory();
        final retainedNew = File(
            '${supportDir.path}/btx_packages/${course.packageId}/original/source.btx');
        if (await retainedNew.exists()) {
          return await retainedNew.readAsBytes();
        }
        final retainedLegacy = File(
            '${supportDir.path}/btx_packages/${course.packageId}/${course.packageId}.btx');
        if (await retainedLegacy.exists()) {
          return await retainedLegacy.readAsBytes();
        }
      }
    } catch (_) {}
    return buildBtxZipBytes(course: course);
  }

  static Future<List<LearningTopic>> getInstalledCourses() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_installedCoursesKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      final courses = <LearningTopic>[];
      bool healedAny = false;
      Directory? supportDir;
      try {
        supportDir = await getApplicationSupportDirectory();
      } catch (_) {}

      for (final item in list) {
        if (item is! Map) continue;
        final rawMap = Map<String, dynamic>.from(item);
        var topic = LearningTopic.fromJson(rawMap);
        final hasCorruptedSubtopic = topic.chapters.any(
          (ch) =>
              ch.subtopics.any(
                (s) => s.trimLeft().startsWith('[{') || s.contains('content: {en:'),
              ) ||
              (ch.number == 1 &&
                  RegExp(r'\b(chapter|bab)\s*([2-9]|\d{2})\b', caseSensitive: false)
                      .hasMatch('${ch.title} ${ch.description} ${topic.summary}')),
        );
        if (hasCorruptedSubtopic) {
          LearningTopic? reParsed;
          if (supportDir != null &&
              topic.packageId != null &&
              topic.packageId!.isNotEmpty) {
            for (final ext in const ['zip', 'btx']) {
              final retained = File(
                '${supportDir.path}/btx_packages/${topic.packageId}/${topic.packageId}.$ext',
              );
              if (await retained.exists()) {
                try {
                  final bytes = await retained.readAsBytes();
                  final res = inspectBtxBytes(
                    bytes,
                    fileName: '${topic.packageId}.$ext',
                  );
                  if (res.isValid && res.course != null) {
                    reParsed = res.course!.copyWithMeta(
                      id: topic.id,
                      visibility: topic.visibility,
                      deletedAt: topic.deletedAt,
                    );
                    break;
                  }
                } catch (_) {}
              }
            }
          }
          if (reParsed != null) {
            topic = reParsed;
            healedAny = true;
          } else {
            final norm = BtxNormalizationLayer.normalizeCourseJson(
              rawMap,
              archiveFileName: topic.packageId,
            ).normalized;
            topic = LearningTopic.fromJson(norm);
            healedAny = true;
          }
        }
        courses.add(topic);
      }
      if (healedAny) {
        await prefs.setString(
          _installedCoursesKey,
          jsonEncode(courses.map((c) => c.toJson()).toList()),
        );
      }
      return courses;
    } catch (_) {
      return [];
    }
  }

  static Future<void> saveInstalledCourse(LearningTopic course) async {
    final prefs = await SharedPreferences.getInstance();
    final existing = await getInstalledCourses();
    existing.removeWhere((c) =>
        c.id == course.id ||
        (course.packageId != null && c.packageId == course.packageId));
    existing.insert(0, course);
    await prefs.setString(
      _installedCoursesKey,
      jsonEncode(existing.map((c) => c.toJson()).toList()),
    );
  }

  static Future<List<BtxPackageRecord>> getPackageRecords() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_packageRecordsKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((e) => BtxPackageRecord.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> savePackageRecord(BtxPackageRecord record) async {
    final prefs = await SharedPreferences.getInstance();
    final existing = await getPackageRecords();
    existing.removeWhere((r) => r.packageId == record.packageId);
    existing.insert(0, record);
    await prefs.setString(
      _packageRecordsKey,
      jsonEncode(existing.map((r) => r.toJson()).toList()),
    );
  }

  // ── Pure-Dart PKZIP (ZIP Store) Encoder / Decoder with CRC32 & ZIP-bomb guard ──

  static Uint8List buildRawZipBytes(Map<String, Uint8List> files) =>
      _encodePkZipStore(files);

  static Uint8List _encodePkZipStore(Map<String, Uint8List> files) {
    final out = BytesBuilder(copy: false);
    final centralDir = BytesBuilder(copy: false);
    int offset = 0;
    int entryCount = 0;

    for (final entry in files.entries) {
      final nameBytes = utf8.encode(entry.key);
      final data = entry.value;
      final crc = _crc32(data);

      final lfh = ByteData(30);
      lfh.setUint32(0, 0x04034b50, Endian.little);
      lfh.setUint16(4, 20, Endian.little);
      lfh.setUint16(6, 0x0800, Endian.little);
      lfh.setUint16(8, 0, Endian.little);
      lfh.setUint16(10, 0, Endian.little);
      lfh.setUint16(12, 0, Endian.little);
      lfh.setUint32(14, crc, Endian.little);
      lfh.setUint32(18, data.length, Endian.little);
      lfh.setUint32(22, data.length, Endian.little);
      lfh.setUint16(26, nameBytes.length, Endian.little);
      lfh.setUint16(28, 0, Endian.little);

      out.add(lfh.buffer.asUint8List());
      out.add(nameBytes);
      out.add(data);

      final cdh = ByteData(46);
      cdh.setUint32(0, 0x02014b50, Endian.little);
      cdh.setUint16(4, 20, Endian.little);
      cdh.setUint16(6, 20, Endian.little);
      cdh.setUint16(8, 0x0800, Endian.little);
      cdh.setUint16(10, 0, Endian.little);
      cdh.setUint16(12, 0, Endian.little);
      cdh.setUint16(14, 0, Endian.little);
      cdh.setUint32(16, crc, Endian.little);
      cdh.setUint32(20, data.length, Endian.little);
      cdh.setUint32(24, data.length, Endian.little);
      cdh.setUint16(28, nameBytes.length, Endian.little);
      cdh.setUint16(30, 0, Endian.little);
      cdh.setUint16(32, 0, Endian.little);
      cdh.setUint16(34, 0, Endian.little);
      cdh.setUint16(36, 0, Endian.little);
      cdh.setUint32(38, 0, Endian.little);
      cdh.setUint32(42, offset, Endian.little);

      centralDir.add(cdh.buffer.asUint8List());
      centralDir.add(nameBytes);

      offset += 30 + nameBytes.length + data.length;
      entryCount++;
    }

    final cdBytes = centralDir.toBytes();
    out.add(cdBytes);

    final eocd = ByteData(22);
    eocd.setUint32(0, 0x06054b50, Endian.little);
    eocd.setUint16(4, 0, Endian.little);
    eocd.setUint16(6, 0, Endian.little);
    eocd.setUint16(8, entryCount, Endian.little);
    eocd.setUint16(10, entryCount, Endian.little);
    eocd.setUint32(12, cdBytes.length, Endian.little);
    eocd.setUint32(16, offset, Endian.little);
    eocd.setUint16(20, 0, Endian.little);
    out.add(eocd.buffer.asUint8List());

    return out.toBytes();
  }

  static Map<String, Uint8List> _decodePkZip(
    Uint8List bytes, {
    int maxExtractedBytes = 500 * 1024 * 1024,
    int maxFileCount = 2000,
  }) {
    if (bytes.length < 22) {
      throw const FormatException('Archive is too small to be a valid ZIP.');
    }
    final bd = ByteData.sublistView(bytes);

    // 1. Locate End of Central Directory (EOCD: 0x06054B50) scanning backwards.
    //    Using Central Directory supports Bit 3 (0x0008) data-descriptor ZIPs
    //    generated by Python, Java, macOS, and streaming ZIP writers.
    int eocdOffset = -1;
    final minSearch = (bytes.length - 65557) < 0 ? 0 : bytes.length - 65557;
    for (int i = bytes.length - 22; i >= minSearch; i--) {
      if (bytes[i] == 0x50 &&
          bytes[i + 1] == 0x4B &&
          bytes[i + 2] == 0x05 &&
          bytes[i + 3] == 0x06) {
        final commentLen = bd.getUint16(i + 20, Endian.little);
        if (i + 22 + commentLen == bytes.length) {
          eocdOffset = i;
          break;
        }
      }
    }

    if (eocdOffset >= 0) {
      final totalEntries = bd.getUint16(eocdOffset + 10, Endian.little);
      final cdSize = bd.getUint32(eocdOffset + 12, Endian.little);
      final cdOffset = bd.getUint32(eocdOffset + 16, Endian.little);

      if (totalEntries == 0) {
        throw const FormatException('ZIP archive is empty (contains 0 files).');
      }
      if (cdOffset + cdSize > eocdOffset || cdOffset < 0) {
        throw const FormatException('Corrupted ZIP Central Directory offsets.');
      }

      final result = <String, Uint8List>{};
      int cdPos = cdOffset;
      int runningExpanded = 0;

      for (int entryIdx = 0; entryIdx < totalEntries; entryIdx++) {
        if (cdPos + 46 > eocdOffset) {
          throw const FormatException('Truncated ZIP Central Directory header.');
        }
        if (bd.getUint32(cdPos, Endian.little) != 0x02014b50) {
          throw FormatException(
              'Invalid ZIP Central Directory signature at offset $cdPos.');
        }

        final flags = bd.getUint16(cdPos + 8, Endian.little);
        final compression = bd.getUint16(cdPos + 10, Endian.little);
        final expectedCrc = bd.getUint32(cdPos + 16, Endian.little);
        final compressedSize = bd.getUint32(cdPos + 20, Endian.little);
        final uncompressedSize = bd.getUint32(cdPos + 24, Endian.little);
        final nameLen = bd.getUint16(cdPos + 28, Endian.little);
        final extraLen = bd.getUint16(cdPos + 30, Endian.little);
        final commentLen = bd.getUint16(cdPos + 32, Endian.little);
        final localHeaderOffset = bd.getUint32(cdPos + 42, Endian.little);

        if (cdPos + 46 + nameLen + extraLen + commentLen > eocdOffset) {
          throw const FormatException('Truncated ZIP Central Directory entry.');
        }

        final isUtf8 = (flags & 0x0800) != 0;
        final nameBytes = bytes.sublist(cdPos + 46, cdPos + 46 + nameLen);
        final filename = isUtf8
            ? utf8.decode(nameBytes, allowMalformed: false)
            : latin1.decode(nameBytes);

        cdPos += 46 + nameLen + extraLen + commentLen;

        if ((flags & 0x0001) != 0) {
          throw FormatException(
              'Encrypted ZIP entries are not supported ("$filename").');
        }

        if (localHeaderOffset + 30 > cdOffset) {
          throw FormatException(
              'Invalid local header offset for "$filename".');
        }
        if (bd.getUint32(localHeaderOffset, Endian.little) != 0x04034b50) {
          throw FormatException(
              'Missing local file header signature for "$filename".');
        }

        final lfhNameLen = bd.getUint16(localHeaderOffset + 26, Endian.little);
        final lfhExtraLen = bd.getUint16(localHeaderOffset + 28, Endian.little);
        final dataStart = localHeaderOffset + 30 + lfhNameLen + lfhExtraLen;
        final dataEnd = dataStart + compressedSize;
        if (dataEnd > cdOffset || dataStart < 0) {
          throw FormatException('Truncated ZIP entry payload for "$filename".');
        }

        if (filename.endsWith('/')) {
          continue;
        }

        if (uncompressedSize > maxExtractedBytes ||
            runningExpanded + uncompressedSize > maxExtractedBytes) {
          throw const FormatException('Archive exceeds maximum extracted size.');
        }

        final compressedBytes = bytes.sublist(dataStart, dataEnd);
        final Uint8List fileBytes;
        if (compression == 0) {
          fileBytes = Uint8List.fromList(compressedBytes);
        } else if (compression == 8) {
          final codec = ZLibCodec(raw: true);
          fileBytes = Uint8List.fromList(codec.decode(compressedBytes));
        } else {
          throw FormatException(
              'Unsupported ZIP compression method: $compression');
        }

        runningExpanded += fileBytes.length;
        if (runningExpanded > maxExtractedBytes) {
          throw const FormatException('Archive exceeds maximum extracted size.');
        }

        if (expectedCrc != 0) {
          final actualCrc = _crc32(fileBytes);
          if (actualCrc != expectedCrc) {
            throw FormatException(
                'CRC32 integrity check failed for "$filename".');
          }
        }

        if (result.length >= maxFileCount) {
          throw FormatException(
              'Archive exceeds maximum file count ($maxFileCount).');
        }
        result[filename] = fileBytes;
      }

      if (result.isEmpty) {
        throw const FormatException(
            'ZIP archive contains only directories and no files.');
      }
      return result;
    }

    // Fallback: sequential Local File Header parsing if EOCD is missing
    if (bd.getUint32(0, Endian.little) != 0x04034b50) {
      throw const FormatException(
          'Missing PKZIP End of Central Directory and local file header.');
    }

    final result = <String, Uint8List>{};
    int pos = 0;
    int runningExpanded = 0;

    while (pos + 30 <= bytes.length) {
      final sig = bd.getUint32(pos, Endian.little);
      if (sig == 0x02014b50 || sig == 0x06054b50) {
        break;
      }
      if (sig != 0x04034b50) {
        throw FormatException('Unexpected ZIP header signature at offset $pos');
      }

      final compression = bd.getUint16(pos + 8, Endian.little);
      final expectedCrc = bd.getUint32(pos + 14, Endian.little);
      final compressedSize = bd.getUint32(pos + 18, Endian.little);
      final uncompressedSize = bd.getUint32(pos + 22, Endian.little);
      final nameLen = bd.getUint16(pos + 26, Endian.little);
      final extraLen = bd.getUint16(pos + 28, Endian.little);

      if (uncompressedSize > maxExtractedBytes ||
          runningExpanded + uncompressedSize > maxExtractedBytes) {
        throw const FormatException('Archive exceeds maximum extracted size.');
      }

      final nameStart = pos + 30;
      final dataStart = nameStart + nameLen + extraLen;
      final dataEnd = dataStart + compressedSize;
      if (dataEnd > bytes.length) {
        throw const FormatException('Truncated ZIP entry payload.');
      }

      final filename =
          utf8.decode(bytes.sublist(nameStart, nameStart + nameLen));
      final compressedBytes = bytes.sublist(dataStart, dataEnd);

      Uint8List fileBytes;
      if (compression == 0) {
        fileBytes = Uint8List.fromList(compressedBytes);
      } else if (compression == 8) {
        final codec = ZLibCodec(raw: true);
        fileBytes = Uint8List.fromList(codec.decode(compressedBytes));
      } else {
        throw FormatException(
            'Unsupported ZIP compression method: $compression');
      }

      runningExpanded += fileBytes.length;
      if (runningExpanded > maxExtractedBytes) {
        throw const FormatException('Archive exceeds maximum extracted size.');
      }

      if (expectedCrc != 0) {
        final actualCrc = _crc32(fileBytes);
        if (actualCrc != expectedCrc) {
          throw FormatException('CRC32 integrity check failed for "$filename".');
        }
      }

      if (!filename.endsWith('/')) {
        if (result.length >= maxFileCount) {
          throw FormatException(
              'Archive exceeds maximum file count ($maxFileCount).');
        }
        result[filename] = fileBytes;
      }
      pos = dataEnd;
    }

    if (result.isEmpty) {
      throw const FormatException('ZIP archive contains no files.');
    }
    return result;
  }

  static int _crc32(Uint8List data) {
    int crc = 0xFFFFFFFF;
    for (int i = 0; i < data.length; i++) {
      crc ^= data[i];
      for (int j = 0; j < 8; j++) {
        if ((crc & 1) != 0) {
          crc = (crc >>> 1) ^ 0xEDB88320;
        } else {
          crc = crc >>> 1;
        }
      }
    }
    return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
  }

  /// Checks whether a media path string is an AI-remarked media slot placeholder
  /// (e.g. `btx_media_slot://img_circuit_01` or `placeholder:vid_demo`).
  static bool isMediaSlotToken(String? raw) =>
      BtxMediaSlotEngine.isMediaSlotToken(raw);

  /// Scans an imported [LearningTopic] for all AI-remarked media placeholders.
  static List<BtxMediaSlot> extractMediaSlots(LearningTopic course) =>
      BtxMediaSlotEngine.extractMediaSlots(course);

  /// Writes user-selected media files into the installed BTX package directory,
  /// binds every `btx_media_slot://<slotId>` reference inside [course] to its
  /// real saved media path, and persists the updated course.
  static Future<LearningTopic> attachMediaToSlots({
    required LearningTopic course,
    required Map<String, ({Uint8List bytes, String fileName, String mediaType})>
        attachments,
  }) =>
      BtxMediaSlotEngine.attachMediaToSlots(
        course: course,
        attachments: attachments,
        onSave: saveInstalledCourse,
      );
}

class _BtxQuestionParseStats {
  int declaredCount = 0;
  int parsedCount = 0;
  int rejectedCount = 0;
  int unsupportedCount = 0;
}
