import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import '../models/quiz_learning_model.dart';
import '../services/btx_package_service.dart';
import '../services/cloud_state.dart';
import '../services/course_join_service.dart';
import '../services/learn_service.dart';
import '../theme/learn_design_system.dart';
import '../widgets/course_join_sheets.dart';
import 'btx_creator_prompt_screen.dart';
import 'btx_quiz_demo_lab_screen.dart';
import 'learn_subject_screen.dart';

/// BTX Studio — Zero-Manual-Conversion Package Manager, Validator, Safe Repair,
/// Previewer, Basic Editor & Exporter (Sections 7–15).
class BtxStudioScreen extends StatefulWidget {
  const BtxStudioScreen({super.key});

  /// Shared zero-manual-conversion import flow callable from CloudeX Learn Hub or BTX Studio.
  static Future<void> launchImportFlow(
    BuildContext context, {
    bool validateOnly = false,
    VoidCallback? onImported,
  }) async {
    HapticFeedback.selectionClick();
    FilePickerResult? picked;
    try {
      picked = await FilePicker.platform.pickFiles(
        type: FileType.any,
        withData: true,
      );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not open file picker: $e'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return;
    }
    if (picked == null || picked.files.isEmpty) return;
    final pickedFile = picked.files.single;
    if (!context.mounted) return;

    Uint8List? resolvedBytes =
        (pickedFile.bytes != null && pickedFile.bytes!.isNotEmpty)
            ? pickedFile.bytes
            : null;

    if (resolvedBytes == null && pickedFile.path != null) {
      try {
        final f = File(pickedFile.path!);
        if (await f.exists()) {
          resolvedBytes = await f.readAsBytes();
        }
      } catch (_) {}
    }

    if (resolvedBytes == null && pickedFile.readStream != null) {
      try {
        final builder = BytesBuilder(copy: false);
        await for (final chunk in pickedFile.readStream!) {
          builder.add(chunk);
        }
        final collected = builder.takeBytes();
        if (collected.isNotEmpty) {
          resolvedBytes = collected;
        }
      } catch (_) {}
    }

    if (!context.mounted) return;
    if (resolvedBytes == null || resolvedBytes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Unable to read "${pickedFile.name}". Please ensure the .btx or .zip file is accessible.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    await launchImportFlowWithBytes(
      context,
      bytes: resolvedBytes,
      fileName: pickedFile.name,
      filePathForInspection: pickedFile.path,
      validateOnly: validateOnly,
      onImported: onImported,
    );
  }

  /// Launches the BTX validation & import sheet directly from a local [File]
  /// (used by FilePicker, Android ACTION_VIEW intents, and IncomingShareDialog).
  static Future<void> launchImportFlowWithFile(
    BuildContext context,
    File file, {
    bool validateOnly = false,
    VoidCallback? onImported,
  }) async {
    try {
      if (!await file.exists()) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('File not found: ${file.path}'),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        return;
      }
      final bytes = await file.readAsBytes();
      final originalName = file.path.split(Platform.pathSeparator).last;
      if (!context.mounted) return;
      await launchImportFlowWithBytes(
        context,
        bytes: bytes,
        fileName: originalName,
        filePathForInspection: file.path,
        validateOnly: validateOnly,
        onImported: onImported,
      );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to read BTX file: $e'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  /// Launches the BTX validation & import sheet directly from raw [bytes].
  static Future<void> launchImportFlowWithBytes(
    BuildContext context, {
    required Uint8List bytes,
    required String fileName,
    String? filePathForInspection,
    bool validateOnly = false,
    VoidCallback? onImported,
  }) async {
    final learn = LearnService.instance;
    await learn.ensureInitialized();
    if (!context.mounted) return;

    final existingIds = learn.activeCourses
        .expand((c) => [c.id, if (c.packageId != null) c.packageId!])
        .toSet();

    var effectiveBytes = bytes;
    var inspection = await BtxPackageService.inspectBtxBytesAsync(
      effectiveBytes,
      existingCourseIds: existingIds,
      fileName: filePathForInspection ?? fileName,
    );

    // Automatically heal common AI packaging errors (raw JSON text file, wrong AI SHA-256
    // checksums, duplicate questionIds across chapters, or 1-based correctOptionIndex)
    // while NEVER auto-bypassing security violations (forbidden executables require explicit user action).
    if (!inspection.isValid && inspection.forbiddenFiles.isEmpty) {
      final healed = BtxPackageService.autoHealAiImportBytes(
        effectiveBytes,
        existingCourseIds: existingIds,
        fileName: filePathForInspection ?? fileName,
      );
      if (healed.success &&
          healed.repairedBytes != null &&
          healed.inspection != null &&
          healed.inspection!.isValid) {
        effectiveBytes = healed.repairedBytes!;
        inspection = healed.inspection!;
      }
    }

    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: LearnColors.of(context).surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => _BtxValidationAndPreviewSheet(
        originalFileName: fileName,
        initialBytes: effectiveBytes,
        initialInspection: inspection,
        existingCourseIds: existingIds,
        validateOnly: validateOnly,
        onImported: onImported,
      ),
    );
  }

  @override
  State<BtxStudioScreen> createState() => _BtxStudioScreenState();
}

class _BtxStudioScreenState extends State<BtxStudioScreen> {
  final LearnService _learn = LearnService.instance;
  List<BtxPackageRecord> _records = [];
  Map<String, CourseVisibility> _visibilities = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    await _learn.ensureInitialized();
    final recs = await BtxPackageService.getPackageRecords();
    final vis = await CourseJoinService.loadAllVisibilities();
    if (mounted) {
      setState(() {
        _records = recs;
        _visibilities = vis;
        _loading = false;
      });
    }
  }

  Future<void> _setVisibility(
      LearningTopic course, CourseVisibility next) async {
    await CourseJoinService.setCourseVisibility(course.id, next);
    if (!mounted) return;
    setState(() => _visibilities[course.id] = next);
    final label = next == CourseVisibility.publicGlobal
        ? 'Public (Global Subjects)'
        : next == CourseVisibility.codeOrLink
            ? 'Code / Link Only'
            : 'Private (Only You)';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('"${course.title}" visibility set to $label'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _confirmDeleteCourse(
      LearningTopic course, BtxPackageRecord? rec) async {
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Delete BTX Package?'),
        content: Text(
          'Remove "${course.title}" from your device and personal eLearning dataset?',
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    String token = '';
    try {
      token = Provider.of<CloudState>(context, listen: false).hfToken;
    } catch (_) {}
    await BtxPackageService.deleteInstalledPackage(
      courseId: course.id,
      packageId: rec?.packageId ?? course.packageId,
      token: token,
    );
    await _learn.permanentlyDeleteCourse(
      course.id,
      allowUserOwnedBtx: true,
    );
    await _refresh();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Deleted "${course.title}".'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _createNewPackage() async {
    final c = LearnColors.of(context);
    final titleCtrl = TextEditingController();
    final codeCtrl = TextEditingController(text: 'BTX-101');
    final categoryCtrl = TextEditingController(text: 'Engineering');
    final yearCtrl = TextEditingController();
    final semCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final objCtrl = TextEditingController();
    String difficulty = 'Intermediate';

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: c.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            18,
            20,
            MediaQuery.viewInsetsOf(ctx).bottom + 24,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Create New BTX Package',
                    style: LearnTypography.sectionTitle(c)),
                const SizedBox(height: 12),
                _StudioField(c: c, controller: titleCtrl, label: 'Course Title'),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _StudioField(
                          c: c, controller: codeCtrl, label: 'Course Code'),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _StudioField(
                          c: c, controller: categoryCtrl, label: 'Subject / Category'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _StudioField(
                          c: c, controller: yearCtrl, label: 'Study Year (optional)'),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _StudioField(
                          c: c, controller: semCtrl, label: 'Semester (optional)'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _StudioField(
                  c: c,
                  controller: descCtrl,
                  label: 'Description',
                  maxLines: 3,
                ),
                const SizedBox(height: 10),
                _StudioField(
                  c: c,
                  controller: objCtrl,
                  label: 'Learning Objectives (one per line)',
                  maxLines: 2,
                ),
                const SizedBox(height: 12),
                CupertinoSlidingSegmentedControl<String>(
                  groupValue: difficulty,
                  children: const {
                    'Beginner': Padding(
                      padding: EdgeInsets.symmetric(horizontal: 10),
                      child: Text('Beginner', style: TextStyle(fontSize: 12.5)),
                    ),
                    'Intermediate': Padding(
                      padding: EdgeInsets.symmetric(horizontal: 10),
                      child:
                          Text('Intermediate', style: TextStyle(fontSize: 12.5)),
                    ),
                    'Advanced': Padding(
                      padding: EdgeInsets.symmetric(horizontal: 10),
                      child: Text('Advanced', style: TextStyle(fontSize: 12.5)),
                    ),
                  },
                  onValueChanged: (v) {
                    if (v != null) setModal(() => difficulty = v);
                  },
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: CupertinoButton(
                    color: c.accent,
                    borderRadius: BorderRadius.circular(14),
                    onPressed: () async {
                      final title = titleCtrl.text.trim();
                      if (title.isEmpty) return;
                      final id =
                          'btx_custom_${DateTime.now().millisecondsSinceEpoch}';
                      final objectives = objCtrl.text
                          .split('\n')
                          .map((s) => s.trim())
                          .where((s) => s.isNotEmpty)
                          .toList();
                      final newCourse = LearningTopic(
                        id: id,
                        packageId: id,
                        courseCode: codeCtrl.text.trim().isEmpty
                            ? 'BTX-101'
                            : codeCtrl.text.trim(),
                        title: title,
                        category: categoryCtrl.text.trim().isEmpty
                            ? 'General'
                            : categoryCtrl.text.trim(),
                        academicYear: yearCtrl.text.trim().isEmpty
                            ? null
                            : yearCtrl.text.trim(),
                        semester: semCtrl.text.trim().isEmpty
                            ? null
                            : semCtrl.text.trim(),
                        difficultyLevel: difficulty,
                        summary: descCtrl.text.trim().isEmpty
                            ? 'Created in CloudeX BTX Studio.'
                            : descCtrl.text.trim(),
                        videoUrl: '',
                        videoDuration: '0 min',
                        keyNotes: objectives.isNotEmpty
                            ? objectives
                            : ['Key concepts for $title'],
                        questions: [
                          QuizQuestion(
                            id: '${id}_q1',
                            question:
                                'Sample check: Are you ready to study $title?',
                            type: QuizQuestionType.trueFalse,
                            options: const ['True', 'False'],
                            correctOptionIndex: 0,
                            explanation:
                                'You can edit or expand this question in BTX Studio.',
                          ),
                        ],
                      );
                      await BtxPackageService.saveInstalledCourse(newCourse);
                      await _learn.upsertCourse(newCourse);
                      final now = DateTime.now();
                      await BtxPackageService.savePackageRecord(BtxPackageRecord(
                        packageId: id,
                        courseId: id,
                        packageName: '$id.btx',
                        title: title,
                        btxVersion: '1.0',
                        lessonCount: 1,
                        quizCount: 1,
                        questionCount: 1,
                        importedAt: now,
                        lastModifiedAt: now,
                        changeHistory: ['Created in BTX Studio'],
                      ));
                      if (ctx.mounted) Navigator.of(ctx).pop();
                      await _refresh();
                    },
                    child: const Text(
                      'Create Package',
                      style: TextStyle(
                          color: Colors.white, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _exportCourse(LearningTopic course, BtxPackageRecord? rec) async {
    try {
      final tmp = await getTemporaryDirectory();
      final safeName = course.title
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
          .replaceAll(RegExp(r'^_|_$'), '');
      final dest = File(
        '${tmp.path}/${safeName.isEmpty ? course.id : safeName}.btx',
      );
      await BtxPackageService.exportCourseToBtxFile(
        course: course,
        destinationFile: dest,
        contentVersion: rec?.editedContentVersion ?? '1.0.0',
      );
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(dest.path)],
          subject: '${course.title} (.btx)',
          text: 'Exported from CloudeX BTX Studio (BTX v1.0).',
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Export failed: $e'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _openEditor(LearningTopic course, BtxPackageRecord? rec) {
    final c = LearnColors.of(context);
    final titleCtrl = TextEditingController(text: course.title);
    final descCtrl = TextEditingController(text: course.summary);
    final catCtrl = TextEditingController(text: course.category);
    final yearCtrl = TextEditingController(text: course.academicYear ?? '');
    final semCtrl = TextEditingController(text: course.semester ?? '');
    final firstQ = course.questions.isNotEmpty ? course.questions.first : null;
    final qPromptCtrl = TextEditingController(text: firstQ?.question ?? '');
    final qExpCtrl = TextEditingController(text: firstQ?.explanation ?? '');

    final undoSnapshots = <LearningTopic>[course];

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: c.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          16,
          20,
          MediaQuery.viewInsetsOf(ctx).bottom + 24,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Edit Package Content',
                      style: LearnTypography.sectionTitle(c),
                    ),
                  ),
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    onPressed: () {
                      final prev = undoSnapshots.first;
                      titleCtrl.text = prev.title;
                      descCtrl.text = prev.summary;
                      catCtrl.text = prev.category;
                      yearCtrl.text = prev.academicYear ?? '';
                      semCtrl.text = prev.semester ?? '';
                      if (prev.questions.isNotEmpty) {
                        qPromptCtrl.text = prev.questions.first.question;
                        qExpCtrl.text = prev.questions.first.explanation;
                      }
                    },
                    child: Text('Undo', style: TextStyle(color: c.accent)),
                  ),
                ],
              ),
              Text(
                'Original .btx backup is preserved. Saving creates a new content version.',
                style: LearnTypography.caption(c),
              ),
              const SizedBox(height: 12),
              _StudioField(c: c, controller: titleCtrl, label: 'Course Title'),
              const SizedBox(height: 10),
              _StudioField(
                c: c,
                controller: descCtrl,
                label: 'Description',
                maxLines: 3,
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _StudioField(
                        c: c, controller: catCtrl, label: 'Category'),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _StudioField(
                        c: c, controller: yearCtrl, label: 'Study Year'),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _StudioField(
                        c: c, controller: semCtrl, label: 'Semester'),
                  ),
                ],
              ),
              if (firstQ != null) ...[
                const SizedBox(height: 14),
                Text('First Question Quick Edit',
                    style: LearnTypography.title(c)),
                const SizedBox(height: 8),
                _StudioField(
                    c: c, controller: qPromptCtrl, label: 'Question Text'),
                const SizedBox(height: 8),
                _StudioField(
                    c: c, controller: qExpCtrl, label: 'Explanation'),
              ],
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: CupertinoButton(
                  color: c.accent,
                  borderRadius: BorderRadius.circular(14),
                  onPressed: () async {
                    final updatedQuestions =
                        List<QuizQuestion>.from(course.questions);
                    if (updatedQuestions.isNotEmpty) {
                      updatedQuestions[0] = updatedQuestions[0].copyWith(
                        question: qPromptCtrl.text.trim(),
                        explanation: qExpCtrl.text.trim(),
                      );
                    }
                    final updated = LearningTopic(
                      id: course.id,
                      courseCode: course.courseCode,
                      title: titleCtrl.text.trim().isEmpty
                          ? course.title
                          : titleCtrl.text.trim(),
                      category: catCtrl.text.trim().isEmpty
                          ? course.category
                          : catCtrl.text.trim(),
                      academicYear: yearCtrl.text.trim().isEmpty
                          ? null
                          : yearCtrl.text.trim(),
                      semester: semCtrl.text.trim().isEmpty
                          ? null
                          : semCtrl.text.trim(),
                      difficultyLevel: course.difficultyLevel,
                      author: course.author,
                      packageId: course.packageId ?? course.id,
                      summary: descCtrl.text.trim(),
                      videoUrl: course.videoUrl,
                      videoDuration: course.videoDuration,
                      keyNotes: course.keyNotes,
                      questions: updatedQuestions,
                      chapters: course.chapters,
                    );
                    await BtxPackageService.saveInstalledCourse(updated);
                    await _learn.upsertCourse(updated);

                    final oldVer = rec?.editedContentVersion ?? '1.0.0';
                    final nextVer = _bumpPatchVersion(oldVer);
                    final now = DateTime.now();
                    final pkgId = course.packageId ?? course.id;
                    final updatedRec = (rec ??
                            BtxPackageRecord(
                              packageId: pkgId,
                              courseId: course.id,
                              packageName: '$pkgId.btx',
                              title: updated.title,
                              importedAt: now,
                              lastModifiedAt: now,
                            ))
                        .copyWith(
                      title: updated.title,
                      editedContentVersion: nextVer,
                      lastModifiedAt: now,
                      changeHistory: [
                        ...?rec?.changeHistory,
                        'Edited to v$nextVer',
                      ],
                    );
                    await BtxPackageService.savePackageRecord(updatedRec);
                    if (ctx.mounted) Navigator.of(ctx).pop();
                    await _refresh();
                  },
                  child: const Text(
                    'Save as New Version',
                    style: TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  int _totalQuestionCount(LearningTopic course, BtxPackageRecord? rec) {
    final chapterQs = course.effectiveChapters.fold<int>(
      0,
      (sum, ch) =>
          sum + ch.assessments.fold<int>(0, (s, a) => s + a.questions.length),
    );
    final finalQs = course.finalAssessment?.questions.length ?? 0;
    final total = course.questions.length + chapterQs + finalQs;
    if (total > 0) return total;
    return rec?.questionCount ?? 0;
  }

  String _bumpPatchVersion(String version) {
    final parts = version.split('.');
    if (parts.length == 3) {
      final patch = int.tryParse(parts[2]) ?? 0;
      return '${parts[0]}.${parts[1]}.${patch + 1}';
    }
    return '1.0.1';
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final btxCourses = _learn.activeCourses
        .where((course) =>
            (course.packageId != null && course.packageId!.isNotEmpty) ||
            _records.any((r) => r.courseId == course.id))
        .toList();

    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        backgroundColor: c.background,
        elevation: 0,
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => Navigator.of(context).pop(),
          child: Icon(CupertinoIcons.back, color: c.accent),
        ),
        title: Text('BTX Studio', style: LearnTypography.title(c)),
        centerTitle: true,
        actions: [
          CupertinoButton(
            padding: const EdgeInsets.only(right: 12),
            onPressed: _createNewPackage,
            child: Icon(CupertinoIcons.plus_circle_fill,
                color: c.accent, size: 22),
          ),
        ],
      ),
      body: _loading
          ? Center(child: CupertinoActivityIndicator(color: c.accent))
          : ListView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 40),
              children: [
                // Official BTX Creator Prompt Banner
                LearnSurface(
                  padding: const EdgeInsets.all(16),
                  onTap: () {
                    Navigator.of(context).push(
                      CupertinoPageRoute(
                        builder: (_) => const BtxCreatorPromptScreen(),
                      ),
                    );
                  },
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: c.accentSoft,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          CupertinoIcons.sparkles,
                          color: c.accent,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'BTX Creator Prompt',
                              style: LearnTypography.title(c),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Copy or download the official prompt for ChatGPT, Claude, or Gemini.',
                              style: LearnTypography.caption(c),
                            ),
                          ],
                        ),
                      ),
                      Icon(CupertinoIcons.chevron_right,
                          size: 16, color: c.textMuted),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // Interactive Quiz Demo Lab & Pseudocode Playground
                LearnSurface(
                  padding: const EdgeInsets.all(16),
                  onTap: () {
                    Navigator.of(context).push(
                      CupertinoPageRoute(
                        builder: (_) => const BtxQuizDemoLabScreen(),
                      ),
                    );
                  },
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: c.successSoft,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          CupertinoIcons.lab_flask,
                          color: c.success,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Quiz Demo Lab & Pseudocode Playground',
                              style: LearnTypography.title(c),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Test all supported question types, 14 pseudocode cases, and 4-direction flowcharts.',
                              style: LearnTypography.caption(c),
                            ),
                          ],
                        ),
                      ),
                      Icon(CupertinoIcons.chevron_right,
                          size: 16, color: c.textMuted),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // Zero-Manual-Conversion Primary Import Card
                LearnSurface(
                  padding: const EdgeInsets.all(16),
                  onTap: () => BtxStudioScreen.launchImportFlow(
                    context,
                    validateOnly: false,
                    onImported: _refresh,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: c.accent,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          CupertinoIcons.square_arrow_down_fill,
                          color: Colors.white,
                          size: 21,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Import BTX Package',
                              style: LearnTypography.title(c),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Import .btx or compatible .zip packages directly — no renaming needed.',
                              style: LearnTypography.caption(c),
                            ),
                          ],
                        ),
                      ),
                      Icon(CupertinoIcons.chevron_right,
                          size: 16, color: c.textMuted),
                    ],
                  ),
                ),
                const SizedBox(height: 10),

                // Secondary Actions Row
                Row(
                  children: [
                    Expanded(
                      child: _StudioActionTile(
                        icon: CupertinoIcons.qrcode,
                        label: 'Join Course',
                        color: const Color(0xFF0A84FF),
                        c: c,
                        onTap: () async {
                          final joined = await showJoinCourseSheet(context);
                          if (joined != null) await _refresh();
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _StudioActionTile(
                        icon: CupertinoIcons.add_circled_solid,
                        label: 'New Package',
                        color: c.specialPurple,
                        c: c,
                        onTap: _createNewPackage,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Isolated Per-User eLearning Cloud Partition (same Cloudflare HF hub as CloudeX Chat)
                LearnSurface(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Icon(CupertinoIcons.lock_shield_fill,
                          size: 20, color: c.accent),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Isolated CloudeX Learn Space',
                              style: TextStyle(
                                color: c.textPrimary,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Stored in your private user partition on CloudeX Cloud · Control Private, Code/Link, or Public per course',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: LearnTypography.caption(c),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),

                const LearnSectionHeader(title: 'My BTX Packages'),
                const SizedBox(height: 8),

                if (btxCourses.isEmpty)
                  LearnSurface(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: [
                        Icon(CupertinoIcons.cube_box,
                            size: 38, color: c.textMuted),
                        const SizedBox(height: 10),
                        Text(
                          'No BTX Packages Imported Yet',
                          style: LearnTypography.title(c),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Use the official BTX Creator Prompt with any supported AI assistant to generate a learning package, then import it here.',
                          textAlign: TextAlign.center,
                          style: LearnTypography.caption(c),
                        ),
                      ],
                    ),
                  )
                else
                  for (final course in btxCourses) ...[
                    Builder(builder: (context) {
                      final rec = _records.cast<BtxPackageRecord?>().firstWhere(
                            (r) =>
                                r?.courseId == course.id ||
                                r?.packageId == course.packageId,
                            orElse: () => null,
                          );
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: LearnSurface(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      course.title,
                                      style: LearnTypography.title(c),
                                    ),
                                  ),
                                  LearnPillBadge(
                                    label:
                                        'v${rec?.editedContentVersion ?? '1.0.0'}',
                                    color: c.accent,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${course.courseCode} · ${course.category} · BTX v${rec?.btxVersion ?? '1.0'}',
                                style: LearnTypography.caption(c),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                '${course.effectiveChapters.length} lessons · ${_totalQuestionCount(course, rec)} questions'
                                '${rec != null ? ' · ${_formatBytes(rec.packageSizeBytes)}' : ''}',
                                style: LearnTypography.caption(c),
                              ),
                              const SizedBox(height: 10),
                              // Per-course Privacy & Visibility selector (Private / Code & Link / Public Global)
                              Builder(builder: (_) {
                                final vis = _visibilities[course.id] ??
                                    CourseVisibility.privateOnly;
                                return Row(
                                  children: [
                                    for (final opt in const [
                                      (
                                        CourseVisibility.privateOnly,
                                        'Private',
                                        CupertinoIcons.lock_fill
                                      ),
                                      (
                                        CourseVisibility.codeOrLink,
                                        'Code / Link',
                                        CupertinoIcons.qrcode
                                      ),
                                      (
                                        CourseVisibility.publicGlobal,
                                        'Public',
                                        CupertinoIcons.globe
                                      ),
                                    ])
                                      Expanded(
                                        child: Padding(
                                          padding:
                                              const EdgeInsets.only(right: 6),
                                          child: GestureDetector(
                                            onTap: () =>
                                                _setVisibility(course, opt.$1),
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      vertical: 6,
                                                      horizontal: 6),
                                              decoration: BoxDecoration(
                                                color: vis == opt.$1
                                                    ? c.accent
                                                    : c.surfaceSecondary,
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                              ),
                                              child: Row(
                                                mainAxisAlignment:
                                                    MainAxisAlignment.center,
                                                children: [
                                                  Icon(
                                                    opt.$3,
                                                    size: 12,
                                                    color: vis == opt.$1
                                                        ? Colors.white
                                                        : c.textSecondary,
                                                  ),
                                                  const SizedBox(width: 4),
                                                  Flexible(
                                                    child: Text(
                                                      opt.$2,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        color: vis == opt.$1
                                                            ? Colors.white
                                                            : c.textPrimary,
                                                        fontSize: 11.5,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                );
                              }),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: CupertinoButton(
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 8),
                                      color: c.surfaceSecondary,
                                      borderRadius: BorderRadius.circular(10),
                                      onPressed: () {
                                        Navigator.of(context).push(
                                          CupertinoPageRoute(
                                            builder: (_) => LearnSubjectScreen(
                                              courseId: course.id,
                                            ),
                                          ),
                                        );
                                      },
                                      child: Text(
                                        'Preview',
                                        style: TextStyle(
                                          color: c.textPrimary,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: CupertinoButton(
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 8),
                                      color: c.surfaceSecondary,
                                      borderRadius: BorderRadius.circular(10),
                                      onPressed: () => _openEditor(course, rec),
                                      child: Text(
                                        'Edit',
                                        style: TextStyle(
                                          color: c.accent,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: CupertinoButton(
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 8),
                                      color: c.accentSoft,
                                      borderRadius: BorderRadius.circular(10),
                                      onPressed: () =>
                                          _exportCourse(course, rec),
                                      child: Text(
                                        'Export',
                                        style: TextStyle(
                                          color: c.accent,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  CupertinoButton(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 11, vertical: 8),
                                    color: const Color(0xFF0A84FF)
                                        .withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(10),
                                    onPressed: () =>
                                        showCourseShareInviteSheet(
                                      context,
                                      course: course,
                                    ),
                                    child: const Icon(
                                      CupertinoIcons.qrcode,
                                      color: Color(0xFF0A84FF),
                                      size: 16,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  CupertinoButton(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 11, vertical: 8),
                                    color: Colors.redAccent
                                        .withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(10),
                                    onPressed: () =>
                                        _confirmDeleteCourse(course, rec),
                                    child: const Icon(
                                      CupertinoIcons.trash,
                                      color: Colors.redAccent,
                                      size: 16,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                  ],
              ],
            ),
    );
  }
}

class _BtxValidationAndPreviewSheet extends StatefulWidget {
  final String originalFileName;
  final Uint8List initialBytes;
  final BtxInspectionResult initialInspection;
  final Set<String> existingCourseIds;
  final bool validateOnly;
  final VoidCallback? onImported;

  const _BtxValidationAndPreviewSheet({
    required this.originalFileName,
    required this.initialBytes,
    required this.initialInspection,
    required this.existingCourseIds,
    required this.validateOnly,
    this.onImported,
  });

  @override
  State<_BtxValidationAndPreviewSheet> createState() =>
      _BtxValidationAndPreviewSheetState();
}

class _BtxValidationAndPreviewSheetState
    extends State<_BtxValidationAndPreviewSheet> {
  late Uint8List _activeBytes;
  late BtxInspectionResult _inspection;
  bool _showDetails = false;
  bool _showPreviewContent = false;
  bool _importing = false;
  bool _cancelled = false;
  double _progress = 0;
  String _stageText = '';
  List<String> _repairedRemoved = const [];
  String? _mergeTargetCourseId;

  @override
  void initState() {
    super.initState();
    _activeBytes = widget.initialBytes;
    _inspection = widget.initialInspection;
  }

  void _runSafeRepair() {
    HapticFeedback.mediumImpact();
    final repaired = BtxPackageService.trySafeRepairBytes(
      _activeBytes,
      existingCourseIds: widget.existingCourseIds,
      fileName: widget.originalFileName,
    );
    if (!repaired.success ||
        repaired.repairedBytes == null ||
        repaired.inspection == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(repaired.errorMessage ?? 'Safe repair could not fix package.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    setState(() {
      _activeBytes = repaired.repairedBytes!;
      _inspection = repaired.inspection!;
      _repairedRemoved = repaired.removedPaths;
    });
  }

  Future<void> _performImport(BtxDuplicateResolution resolution) async {
    setState(() {
      _importing = true;
      _cancelled = false;
      _progress = 0.05;
      _stageText = 'Starting import...';
    });

    String hfToken = '';
    String hfRepoId = '';
    try {
      final cs = Provider.of<CloudState>(context, listen: false);
      hfToken = cs.hfToken;
      hfRepoId = cs.repoId;
    } catch (_) {}

    final result = await BtxPackageService.importBtxBytes(
      _activeBytes,
      originalFileName: widget.originalFileName,
      duplicateResolution: resolution,
      syncToGeneralStorage: true,
      hfToken: hfToken,
      hfRepoId: hfRepoId,
      isCancelled: () => _cancelled,
      onProgress: (p, stage) {
        if (mounted) {
          setState(() {
            _progress = p;
            _stageText = stage;
          });
        }
      },
    );

    if (!mounted) return;
    if (result.isValid && result.course != null) {
      LearningTopic finalCourse = result.course!;
      final mediaSlots = BtxPackageService.extractMediaSlots(finalCourse);
      if (mediaSlots.isNotEmpty && mounted) {
        final attachedCourse = await _BtxMediaAttachmentSheet.show(
          context,
          course: finalCourse,
          slots: mediaSlots,
        );
        if (attachedCourse != null) {
          finalCourse = attachedCourse;
        }
      }
      if (!mounted) return;
      final saved = await LearnService.instance.mergeOrUpsertCourse(
        finalCourse,
        targetCourseId: _mergeTargetCourseId,
      );
      widget.onImported?.call();
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.cloudSynced
                ? 'Imported "${saved.title}" (${saved.effectiveChapters.length} chapters) & synced.'
                : 'Imported "${saved.title}" (${saved.effectiveChapters.length} chapters) locally.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } else {
      setState(() => _importing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result.errorMessage ?? 'Import failed.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final report = _inspection.report;
    final statusColor = report.status == BtxValidationStatus.valid
        ? c.success
        : report.status == BtxValidationStatus.validWithWarnings
            ? c.warning
            : c.danger;
    final statusLabel = report.status == BtxValidationStatus.valid
        ? 'Valid Package'
        : report.status == BtxValidationStatus.validWithWarnings
            ? 'Valid with Warnings'
            : 'Invalid Package';

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'BTX Validation Report',
                      style: LearnTypography.sectionTitle(c),
                    ),
                  ),
                  LearnPillBadge(label: statusLabel, color: statusColor),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                widget.originalFileName,
                style: LearnTypography.caption(c),
              ),

              if (_repairedRemoved.isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: c.successSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    'Safe Repair created a clean working copy (original file untouched). Removed: ${_repairedRemoved.join(', ')}',
                    style: TextStyle(color: c.success, fontSize: 12.5),
                  ),
                ),
              ],

              // Archive container info
              for (final info in report.infos) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: c.accentSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    info.message,
                    style: TextStyle(color: c.accent, fontSize: 12.5),
                  ),
                ),
              ],

              // Security / Critical Errors
              if (!_inspection.isValid) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: c.dangerSoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _inspection.forbiddenFiles.isNotEmpty
                            ? 'Security Issue Detected'
                            : 'Validation Error',
                        style: TextStyle(
                          color: c.danger,
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 4),
                      if (_inspection.forbiddenFiles.isNotEmpty) ...[
                        for (final f in _inspection.forbiddenFiles) ...[
                          Text(
                            f.path,
                            style: TextStyle(
                              color: c.textPrimary,
                              fontFamily: 'monospace',
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            f.reason,
                            style: TextStyle(color: c.danger, fontSize: 13),
                          ),
                          const SizedBox(height: 6),
                        ],
                      ] else ...[
                        Text(
                          _inspection.errorMessage ??
                              'Package failed BTX validation.',
                          style: TextStyle(color: c.danger, fontSize: 13),
                        ),
                        if (report.errors.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          for (final err in (_showDetails
                              ? report.errors
                              : report.errors.take(6)))
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Text(
                                '• ${(err.path != null && err.path!.isNotEmpty) ? '[${err.path}] ' : ''}${err.message}',
                                style: TextStyle(
                                  color: c.danger,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          if (!_showDetails && report.errors.length > 6)
                            Text(
                              '...and ${report.errors.length - 6} more error(s). Tap "Show Details" below.',
                              style: TextStyle(
                                color: c.danger,
                                fontSize: 12,
                                fontStyle: FontStyle.italic,
                              ),
                            ),
                        ],
                      ],
                      if (_inspection.recommendation != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Recommended action: ${_inspection.recommendation!}',
                          style: LearnTypography.caption(c)
                              .copyWith(color: c.textPrimary),
                        ),
                      ],
                    ],
                  ),
                ),
              ],

              // Package Summary & Preview
              if (_inspection.course != null) ...[
                const SizedBox(height: 14),
                Text(_inspection.course!.title, style: LearnTypography.title(c)),
                const SizedBox(height: 4),
                Text(
                  '${_inspection.course!.category} · BTX v${_inspection.manifest?.formatVersion ?? '1.0'} · ${_formatBytes(_inspection.totalBytes)}',
                  style: LearnTypography.caption(c),
                ),
                if (_inspection.course!.summary.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    _inspection.course!.summary,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: LearnTypography.caption(c),
                  ),
                ],
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    LearnPillBadge(
                        label: '${report.lessonCount} Lessons',
                        color: c.accent),
                    LearnPillBadge(
                        label: '${report.quizCount} Quizzes',
                        color: c.specialPurple),
                    LearnPillBadge(
                        label: '${report.questionCount} Questions',
                        color: c.success),
                    LearnPillBadge(
                        label:
                            '${report.imageCount} Img · ${report.videoCount} Vid · ${report.audioCount} Aud',
                        color: c.warning),
                  ],
                ),
                const SizedBox(height: 10),
                CupertinoButton(
                  padding: EdgeInsets.zero,
                  onPressed: () =>
                      setState(() => _showPreviewContent = !_showPreviewContent),
                  child: Text(
                    _showPreviewContent
                        ? 'Hide Package Preview'
                        : 'Preview Lessons & Questions',
                    style: TextStyle(color: c.accent, fontSize: 13.5),
                  ),
                ),
                if (_showPreviewContent) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: c.surfaceSecondary,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (report.declaredQuestionCount != report.questionCount ||
                            report.rejectedQuestionCount > 0 ||
                            report.unsupportedQuestionCount > 0) ...[
                          Text(
                            'Question Integrity: ${report.questionCount}/${report.declaredQuestionCount} parsed'
                            '${report.rejectedQuestionCount > 0 ? ' · ${report.rejectedQuestionCount} rejected' : ''}'
                            '${report.unsupportedQuestionCount > 0 ? ' · ${report.unsupportedQuestionCount} unsupported' : ''}',
                            style: LearnTypography.caption(c).copyWith(
                              color: report.rejectedQuestionCount > 0
                                  ? c.danger
                                  : c.warning,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 6),
                        ],
                        for (final ch
                            in _inspection.course!.effectiveChapters.take(3))
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text(
                              '• Lesson ${ch.number}: ${ch.title}',
                              style: LearnTypography.caption(c)
                                  .copyWith(color: c.textPrimary),
                            ),
                          ),
                        ...() {
                          final course = _inspection.course!;
                          final seen = <String>{};
                          final previewQs = <QuizQuestion>[];
                          void addQ(QuizQuestion q) {
                            if (seen.add(q.id)) previewQs.add(q);
                          }
                          for (final q in course.questions) {
                            addQ(q);
                          }
                          for (final ch in course.effectiveChapters) {
                            for (final a in ch.assessments) {
                              for (final q in a.questions) {
                                addQ(q);
                              }
                            }
                          }
                          if (course.finalAssessment != null) {
                            for (final q in course.finalAssessment!.questions) {
                              addQ(q);
                            }
                          }
                          if (previewQs.isEmpty) return const <Widget>[];
                          return <Widget>[
                            const SizedBox(height: 6),
                            Text(
                              'Sample Questions (${previewQs.length} total):',
                              style: LearnTypography.caption(c).copyWith(
                                color: c.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 4),
                            for (final q in previewQs.take(5))
                              Padding(
                                padding: const EdgeInsets.only(bottom: 3),
                                child: Text(
                                  '• [${q.type.name}] ${q.question}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: LearnTypography.caption(c),
                                ),
                              ),
                          ];
                        }(),
                      ],
                    ),
                  ),
                ],
              ],

              // Warnings & View Details
              if (report.warnings.isNotEmpty) ...[
                const SizedBox(height: 10),
                for (final w in report.warnings)
                  Text(
                    '• Warning: ${w.message}',
                    style:
                        LearnTypography.caption(c).copyWith(color: c.warning),
                  ),
              ],

              if (_showDetails && report.passedChecks.isNotEmpty) ...[
                const SizedBox(height: 10),
                for (final pass in report.passedChecks)
                  Text(
                    '✓ $pass',
                    style:
                        LearnTypography.caption(c).copyWith(color: c.success),
                  ),
              ],

              if (_importing) ...[
                const SizedBox(height: 16),
                LinearProgressIndicator(
                  value: _progress,
                  backgroundColor: c.surfaceSecondary,
                  valueColor: AlwaysStoppedAnimation<Color>(c.accent),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: Text(_stageText, style: LearnTypography.caption(c)),
                    ),
                    CupertinoButton(
                      padding: EdgeInsets.zero,
                      onPressed: () => setState(() => _cancelled = true),
                      child: Text('Cancel', style: TextStyle(color: c.danger)),
                    ),
                  ],
                ),
              ],

              if (_inspection.isValid &&
                  _inspection.course != null &&
                  !widget.validateOnly &&
                  !_importing &&
                  LearnService.instance.activeCourses.isNotEmpty) ...[
                const SizedBox(height: 14),
                DropdownButtonFormField<String?>(
                  initialValue: _mergeTargetCourseId,
                  isExpanded: true,
                  dropdownColor: c.surface,
                  style: TextStyle(color: c.textPrimary, fontSize: 13.5),
                  decoration: InputDecoration(
                    labelText: 'Gabung ke Kursus Sedia Ada (Manual)',
                    labelStyle: TextStyle(color: c.textSecondary, fontSize: 13),
                    filled: true,
                    fillColor: c.surfaceSecondary,
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: c.border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: c.border),
                    ),
                  ),
                  items: [
                    DropdownMenuItem<String?>(
                      value: null,
                      child: Text(
                        'Auto (Padan courseCode atau Cipta Baharu)',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: c.textPrimary),
                      ),
                    ),
                    for (final existing
                        in LearnService.instance.activeCourses)
                      DropdownMenuItem<String?>(
                        value: existing.id,
                        child: Text(
                          'Gabung ke: ${existing.courseCode} — ${existing.title}',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: c.textPrimary),
                        ),
                      ),
                  ],
                  onChanged: (v) => setState(() => _mergeTargetCourseId = v),
                ),
              ],

              const SizedBox(height: 16),
              Row(
                children: [
                  CupertinoButton(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    onPressed: () =>
                        setState(() => _showDetails = !_showDetails),
                    child: Text(
                      _showDetails ? 'Hide Details' : 'View Details',
                      style: TextStyle(color: c.accent, fontSize: 13.5),
                    ),
                  ),
                  const Spacer(),
                  if (_inspection.canSafeRepair && !_inspection.isValid)
                    CupertinoButton(
                      color: c.warning,
                      borderRadius: BorderRadius.circular(12),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 8),
                      onPressed: _runSafeRepair,
                      child: const Text(
                        'Try Safe Repair',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),

              if (_inspection.isValid && !widget.validateOnly && !_importing) ...[
                if (_inspection.isDuplicateCourse)
                  Row(
                    children: [
                      Expanded(
                        child: CupertinoButton(
                          color: c.surfaceSecondary,
                          borderRadius: BorderRadius.circular(14),
                          onPressed: () => _performImport(
                              BtxDuplicateResolution.importAsCopy),
                          child: Text('Import Copy',
                              style: TextStyle(color: c.textPrimary)),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: CupertinoButton(
                          color: c.accent,
                          borderRadius: BorderRadius.circular(14),
                          onPressed: () =>
                              _performImport(BtxDuplicateResolution.replace),
                          child: const Text('Update Existing',
                              style: TextStyle(color: Colors.white)),
                        ),
                      ),
                    ],
                  )
                else
                  SizedBox(
                    width: double.infinity,
                    child: CupertinoButton(
                      color: c.accent,
                      borderRadius: BorderRadius.circular(14),
                      onPressed: () =>
                          _performImport(BtxDuplicateResolution.replace),
                      child: const Text(
                        'Import Package',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
              ] else if (!_importing)
                SizedBox(
                  width: double.infinity,
                  child: CupertinoButton(
                    color: c.surfaceSecondary,
                    borderRadius: BorderRadius.circular(14),
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text('Close', style: TextStyle(color: c.textPrimary)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

String _formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

class _StudioActionTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final LearnColors c;
  final VoidCallback onTap;

  const _StudioActionTile({
    required this.icon,
    required this.label,
    required this.color,
    required this.c,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return LearnSurface(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
      onTap: onTap,
      child: Column(
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(height: 6),
          Text(
            label,
            textAlign: TextAlign.center,
            style: LearnTypography.caption(c).copyWith(
              color: c.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _StudioField extends StatelessWidget {
  final LearnColors c;
  final TextEditingController controller;
  final String label;
  final int maxLines;

  const _StudioField({
    required this.c,
    required this.controller,
    required this.label,
    this.maxLines = 1,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: LearnTypography.caption(c)),
        const SizedBox(height: 4),
        CupertinoTextField(
          controller: controller,
          maxLines: maxLines,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          style: TextStyle(color: c.textPrimary, fontSize: 14),
          decoration: BoxDecoration(
            color: c.surfaceSecondary,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: c.border),
          ),
        ),
      ],
    );
  }
}

/// Interactive media-binding sheet triggered automatically during `.btx` import
/// whenever AI left `btx_media_slot://` remarks for images, videos, or audio.
class _BtxMediaAttachmentSheet extends StatefulWidget {
  final LearningTopic course;
  final List<BtxMediaSlot> slots;

  const _BtxMediaAttachmentSheet({
    required this.course,
    required this.slots,
  });

  static Future<LearningTopic?> show(
    BuildContext context, {
    required LearningTopic course,
    required List<BtxMediaSlot> slots,
  }) {
    return showModalBottomSheet<LearningTopic>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      builder: (_) => _BtxMediaAttachmentSheet(
        course: course,
        slots: slots,
      ),
    );
  }

  @override
  State<_BtxMediaAttachmentSheet> createState() =>
      _BtxMediaAttachmentSheetState();
}

class _BtxMediaAttachmentSheetState extends State<_BtxMediaAttachmentSheet> {
  final Map<String, ({Uint8List bytes, String fileName, String mediaType})>
      _picked = {};
  bool _saving = false;

  Future<void> _pickFileForSlot(BtxMediaSlot slot) async {
    final fileType = switch (slot.mediaType) {
      'video' => FileType.video,
      'audio' => FileType.audio,
      _ => FileType.image,
    };
    FilePickerResult? res;
    try {
      res = await FilePicker.platform.pickFiles(
        type: fileType,
        withData: true,
      );
    } catch (_) {
      res = await FilePicker.platform.pickFiles(
        type: FileType.any,
        withData: true,
      );
    }
    if (res == null || res.files.isEmpty) return;
    final f = res.files.first;
    Uint8List? bytes = f.bytes;
    if (bytes == null && f.path != null) {
      try {
        bytes = await File(f.path!).readAsBytes();
      } catch (_) {}
    }
    if (bytes == null || bytes.isEmpty) return;
    setState(() {
      _picked[slot.slotId] = (
        bytes: bytes!,
        fileName: f.name,
        mediaType: slot.mediaType,
      );
    });
  }

  Future<void> _saveAttachments() async {
    if (_picked.isEmpty) {
      Navigator.of(context).pop(widget.course);
      return;
    }
    setState(() => _saving = true);
    final updated = await BtxPackageService.attachMediaToSlots(
      course: widget.course,
      attachments: _picked,
    );
    if (!mounted) return;
    Navigator.of(context).pop(updated);
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final maxH = MediaQuery.of(context).size.height * 0.84;

    return Container(
      constraints: BoxConstraints(maxHeight: maxH),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
        border: Border(top: BorderSide(color: c.border)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Attach Media (${_picked.length}/${widget.slots.length})',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: c.textPrimary,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: _saving
                            ? null
                            : () => Navigator.of(context).pop(widget.course),
                        child: Text(
                          'Skip',
                          style: TextStyle(color: c.textMuted),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'AI marked these media slots in your BTX file. Pick the image, video, or audio for each quiz below.',
                    style: TextStyle(fontSize: 13, color: c.textSecondary),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: c.border),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                padding: const EdgeInsets.all(14),
                itemCount: widget.slots.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (_, idx) {
                  final slot = widget.slots[idx];
                  final attached = _picked[slot.slotId];
                  final icon = switch (slot.mediaType) {
                    'video' => Icons.videocam_outlined,
                    'audio' => Icons.audiotrack_outlined,
                    _ => Icons.image_outlined,
                  };
                  return Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: c.surfaceSecondary,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: attached != null ? c.success : c.border,
                        width: attached != null ? 1.4 : 1.0,
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: attached != null
                                ? c.success
                                : c.surfaceElevated,
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Icon(
                            attached != null ? Icons.check_rounded : icon,
                            size: 19,
                            color: attached != null
                                ? Colors.white
                                : c.textSecondary,
                          ),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${slot.title} (${slot.mediaType})',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: c.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                slot.contextLabel,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: c.textMuted,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                slot.instruction,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: c.textSecondary,
                                ),
                              ),
                              if (attached != null) ...[
                                const SizedBox(height: 5),
                                Text(
                                  attached.fileName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'Roboto Mono',
                                    fontSize: 11.5,
                                    color: c.success,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed:
                              _saving ? null : () => _pickFileForSlot(slot),
                          style: FilledButton.styleFrom(
                            backgroundColor: attached != null
                                ? c.surfaceElevated
                                : c.secondaryBlue,
                            foregroundColor: attached != null
                                ? c.textPrimary
                                : Colors.white,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 8),
                            minimumSize: const Size(0, 34),
                          ),
                          child: Text(
                            attached != null ? 'Change' : 'Pick',
                            style: const TextStyle(fontSize: 12.5),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
              child: FilledButton(
                onPressed: _saving ? null : _saveAttachments,
                style: FilledButton.styleFrom(
                  backgroundColor: c.secondaryBlue,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(46),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Text(
                  _saving
                      ? 'Saving media...'
                      : (_picked.isEmpty
                          ? 'Continue Without Media'
                          : 'Save & Attach (${_picked.length})'),
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
