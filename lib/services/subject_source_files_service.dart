import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../models/quiz_learning_model.dart';
import '../screens/cloudex_office_screen.dart';
import '../theme/learn_design_system.dart';
import 'learn_service.dart';

/// Handles attaching, storing, opening, and deleting original lecture files
/// (Slides, PDFs, Images, Documents) directly inside any CloudeX Learn Subject.
class SubjectSourceFilesService {
  SubjectSourceFilesService._();

  static const List<String> allowedExtensions = [
    'pdf',
    'ppt',
    'pptx',
    'odp',
    'jpg',
    'jpeg',
    'png',
    'webp',
    'gif',
    'bmp',
    'doc',
    'docx',
    'xls',
    'xlsx',
    'txt',
    'md',
  ];

  static const Set<String> imageExtensions = {
    'jpg',
    'jpeg',
    'png',
    'webp',
    'gif',
    'bmp',
  };

  static const Set<String> slideExtensions = {'ppt', 'pptx', 'odp', 'key'};

  static String classifyType(String ext) {
    final e = ext.trim().toLowerCase();
    if (e == 'pdf') return 'PDF';
    if (slideExtensions.contains(e)) return 'Slide';
    if (imageExtensions.contains(e)) return 'Gambar';
    return 'Dokumen';
  }

  static String _safeSegment(String raw) =>
      raw.replaceAll(RegExp(r'[^a-zA-Z0-9._\-]'), '_');

  static Future<Directory> _courseStorageDir(String courseId) async {
    final root = await getApplicationDocumentsDirectory();
    final dir = Directory(
      '${root.path}/cloudex_learn_sources/${_safeSegment(courseId)}',
    );
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Opens the platform file picker (Slides, PDF, Images, Docs), copies the
  /// picked files into permanent app storage, and attaches them to [course].
  static Future<List<LearnResourceItem>> pickAndAttachFiles(
    BuildContext context, {
    required LearningTopic course,
    String? chapterId,
    String? chapterLabel,
    bool persistToLearnService = true,
  }) async {
    HapticFeedback.selectionClick();
    FilePickerResult? picked;
    try {
      picked = await FilePicker.platform.pickFiles(
        allowMultiple: true,
        type: FileType.custom,
        allowedExtensions: allowedExtensions,
        withData: true,
      );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Tidak dapat membuka pemilih fail: $e')),
        );
      }
      return const [];
    }
    if (picked == null || picked.files.isEmpty) return const [];

    final storageDir = kIsWeb ? null : await _courseStorageDir(course.id);
    final roleLabel = LearnService.instance.currentRole.name;
    final added = <LearnResourceItem>[];

    for (final pf in picked.files) {
      final rawName = pf.name.trim().isNotEmpty ? pf.name.trim() : 'bahan_asal';
      final ext = (pf.extension ??
              (rawName.contains('.') ? rawName.split('.').last : ''))
          .trim()
          .toLowerCase();
      final kind = classifyType(ext);
      final ts = DateTime.now().millisecondsSinceEpoch;
      String savedPath = pf.path ?? '';

      if (!kIsWeb && storageDir != null) {
        final safeName = _safeSegment(rawName);
        final destFile = File('${storageDir.path}/${ts}_$safeName');
        if (pf.bytes != null && pf.bytes!.isNotEmpty) {
          await destFile.writeAsBytes(pf.bytes!, flush: true);
          savedPath = destFile.path;
        } else if (pf.path != null && await File(pf.path!).exists()) {
          await File(pf.path!).copy(destFile.path);
          savedPath = destFile.path;
        }
      }

      if (savedPath.isEmpty) continue;

      final size = !kIsWeb && await File(savedPath).exists()
          ? await File(savedPath).length()
          : pf.size;

      final descParts = <String>[
        kind,
        if (ext.isNotEmpty) ext.toUpperCase(),
        if (chapterLabel != null && chapterLabel.trim().isNotEmpty)
          chapterLabel.trim(),
      ];

      added.add(
        LearnResourceItem(
          id: 'src_${ts}_${added.length}',
          title: rawName,
          type: kind,
          description: descParts.join(' · '),
          urlOrContent: savedPath,
          extension: ext,
          sizeBytes: size,
          chapterId: chapterId,
          addedBy: course.author ?? roleLabel,
          addedAt: DateTime.now(),
        ),
      );
    }

    if (added.isNotEmpty && persistToLearnService) {
      await LearnService.instance.attachSourceMaterials(course.id, added);
    }
    return added;
  }

  /// Deletes the managed local file (if inside `cloudex_learn_sources`) and
  /// removes [item] from the subject.
  static Future<void> removeFile(
    LearningTopic course,
    LearnResourceItem item,
  ) async {
    if (!kIsWeb && item.urlOrContent.contains('cloudex_learn_sources')) {
      try {
        final f = File(item.urlOrContent);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
    await LearnService.instance.removeSourceMaterial(course.id, item.id);
  }

  static Future<File?> _materializeAssetOrUrl(
    String path,
    String title,
    String ext,
  ) async {
    try {
      final cacheRoot = await getTemporaryDirectory();
      final cacheDir = Directory('${cacheRoot.path}/cloudex_learn_src_cache');
      if (!await cacheDir.exists()) {
        await cacheDir.create(recursive: true);
      }
      final safeName = _safeSegment(
        title.isNotEmpty ? title : 'resource.${ext.isEmpty ? 'bin' : ext}',
      );
      final dest = File('${cacheDir.path}/$safeName');
      if (path.startsWith('assets/')) {
        if (!await dest.exists() || await dest.length() == 0) {
          final bd = await rootBundle.load(path);
          await dest.writeAsBytes(
            bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes),
            flush: true,
          );
        }
        return dest;
      }
      if (path.startsWith('http://') || path.startsWith('https://')) {
        if (!await dest.exists() || await dest.length() == 0) {
          final res = await http
              .get(Uri.parse(path))
              .timeout(const Duration(seconds: 25));
          if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
            await dest.writeAsBytes(res.bodyBytes, flush: true);
          }
        }
        if (await dest.exists() && await dest.length() > 0) return dest;
      }
    } catch (_) {}
    return null;
  }

  /// Opens an attached image inside a full-screen zoom viewer, or opens Slides,
  /// PDFs, and documents directly in the offline [CloudeXOfficeScreen].
  static Future<void> openSourceFile(
    BuildContext context,
    LearnResourceItem item,
  ) async {
    HapticFeedback.selectionClick();
    final path = item.urlOrContent.trim();
    if (path.isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Fail tempatan tidak tersedia: ${item.title}')),
        );
      }
      return;
    }

    final ext = (item.extension.isNotEmpty
            ? item.extension
            : (item.title.contains('.') ? item.title.split('.').last : ''))
        .trim()
        .toLowerCase();

    if (path.startsWith('assets/') && imageExtensions.contains(ext)) {
      if (!context.mounted) return;
      await Navigator.of(context).push(
        CupertinoPageRoute(
          builder: (_) => SubjectSourceImagePreviewScreen(
            assetPath: path,
            title: item.title,
          ),
        ),
      );
      return;
    }

    if (kIsWeb) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Fail tempatan tidak tersedia di Web: ${item.title}')),
        );
      }
      return;
    }

    File? file;
    if (path.startsWith('assets/') ||
        path.startsWith('http://') ||
        path.startsWith('https://')) {
      file = await _materializeAssetOrUrl(path, item.title, ext);
    } else {
      final candidate = File(path);
      if (await candidate.exists()) {
        file = candidate;
      }
    }

    if (file == null || !await file.exists()) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Fail asal "${item.title}" belum dimuat turun ke peranti ini. Gunakan "+ Pilih Slide / PDF / Gambar" untuk pautkan fail tempatan.',
            ),
          ),
        );
      }
      return;
    }

    final verifiedFile = file;
    if (!context.mounted) return;
    if (imageExtensions.contains(ext)) {
      await Navigator.of(context).push(
        CupertinoPageRoute(
          builder: (_) => SubjectSourceImagePreviewScreen(
            file: verifiedFile,
            title: item.title,
          ),
        ),
      );
      return;
    }

    await Navigator.of(context).push(
      CupertinoPageRoute(
        builder: (_) => CloudeXOfficeScreen(
          localFile: verifiedFile,
          displayName: item.title,
          extension: ext.isEmpty ? 'pdf' : ext,
          onOpenExternal: () async {
            await SharePlus.instance.share(
              ShareParams(files: [XFile(verifiedFile.path)], text: item.title),
            );
          },
        ),
      ),
    );
  }
}

/// Crisp pinch-to-zoom viewer for attached subject reference images.
class SubjectSourceImagePreviewScreen extends StatelessWidget {
  final File? file;
  final String? assetPath;
  final String title;

  const SubjectSourceImagePreviewScreen({
    super.key,
    this.file,
    this.assetPath,
    required this.title,
  });

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: CupertinoNavigationBar(
        backgroundColor: c.surface.withValues(alpha: 0.92),
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => Navigator.of(context).pop(),
          child: Icon(CupertinoIcons.back, color: c.textPrimary),
        ),
        middle: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: c.textPrimary, fontSize: 14),
        ),
        trailing: file != null
            ? CupertinoButton(
                padding: EdgeInsets.zero,
                onPressed: () {
                  SharePlus.instance.share(
                    ShareParams(files: [XFile(file!.path)], text: title),
                  );
                },
                child: Icon(CupertinoIcons.share, color: c.accent, size: 19),
              )
            : null,
      ),
      body: Center(
        child: InteractiveViewer(
          minScale: 0.6,
          maxScale: 5.0,
          child: assetPath != null
              ? Image.asset(assetPath!, fit: BoxFit.contain)
              : Image.file(file!, fit: BoxFit.contain),
        ),
      ),
    );
  }
}
