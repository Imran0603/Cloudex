import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import '../models/quiz_learning_model.dart';
import '../services/learn_service.dart';
import '../services/subject_source_files_service.dart';
import '../theme/learn_design_system.dart';

/// Shared UI panel allowing both users and lecturers to upload, browse,
/// preview offline, share, and manage original Slide / PDF / Image files
/// directly inside any CloudeX Learn Subject.
class SubjectSourceFilesPanel extends StatefulWidget {
  final LearningTopic course;
  final VoidCallback? onChanged;

  const SubjectSourceFilesPanel({
    super.key,
    required this.course,
    this.onChanged,
  });

  @override
  State<SubjectSourceFilesPanel> createState() =>
      _SubjectSourceFilesPanelState();
}

class _SubjectSourceFilesPanelState extends State<SubjectSourceFilesPanel> {
  String? _selectedChapterId;
  bool _uploading = false;

  Future<void> _handleUpload(LearningTopic course, bool isMs) async {
    if (_uploading) return;
    setState(() => _uploading = true);
    String? chapterLabel;
    if (_selectedChapterId != null) {
      for (final ch in course.effectiveChapters) {
        if (ch.id == _selectedChapterId) {
          chapterLabel = 'Bab ${ch.number}';
          break;
        }
      }
    }
    try {
      final added = await SubjectSourceFilesService.pickAndAttachFiles(
        context,
        course: course,
        chapterId: _selectedChapterId,
        chapterLabel: chapterLabel,
      );
      if (mounted && added.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isMs
                  ? '${added.length} fail asal ditambah ke ${course.courseCode}.'
                  : '${added.length} source file(s) attached to ${course.courseCode}.',
            ),
          ),
        );
        widget.onChanged?.call();
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  ({IconData icon, Color tint}) _styleForType(LearnColors c, String type) {
    switch (type.toLowerCase()) {
      case 'pdf':
        return (
          icon: CupertinoIcons.doc_richtext,
          tint: const Color(0xFFE11D48),
        );
      case 'slide':
        return (
          icon: CupertinoIcons.tv_fill,
          tint: const Color(0xFFF59E0B),
        );
      case 'gambar':
        return (
          icon: CupertinoIcons.photo_fill,
          tint: const Color(0xFF10B981),
        );
      default:
        return (icon: CupertinoIcons.doc_text_fill, tint: c.accent);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = LearnColors.of(context);
    final learn = LearnService.instance;
    final isMs = learn.preferredLanguage == LearnLanguage.ms;
    final liveCourse = learn.getCourseById(widget.course.id) ?? widget.course;
    final materials = liveCourse.sourceMaterials;
    final chapters = liveCourse.effectiveChapters;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Upload CTA + optional Chapter tag selector
        LearnSurface(
          padding: const EdgeInsets.all(14),
          borderColor: c.primary.withValues(alpha: 0.35),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: c.primary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      CupertinoIcons.cloud_upload_fill,
                      color: c.primary,
                      size: 19,
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isMs
                              ? 'Muat Naik Fail Asal Kuliah'
                              : 'Attach Original Subject Files',
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 13.8,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isMs
                              ? 'Slide (PPTX/PPT), PDF, Gambar, atau Dokumen'
                              : 'Slides (PPTX/PPT), PDFs, Images, or Docs',
                          style: TextStyle(
                            color: c.textMuted,
                            fontSize: 11.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (chapters.isNotEmpty) ...[
                const SizedBox(height: 10),
                SizedBox(
                  height: 30,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      _chapterTagChip(
                        c,
                        label: isMs ? 'Semua Bab' : 'All Chapters',
                        selected: _selectedChapterId == null,
                        onTap: () => setState(() => _selectedChapterId = null),
                      ),
                      const SizedBox(width: 6),
                      for (final ch in chapters) ...[
                        _chapterTagChip(
                          c,
                          label: '${isMs ? 'Bab' : 'Ch'} ${ch.number}',
                          selected: _selectedChapterId == ch.id,
                          onTap: () =>
                              setState(() => _selectedChapterId = ch.id),
                        ),
                        const SizedBox(width: 6),
                      ],
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              CloudeXPrimaryButton(
                label: _uploading
                    ? (isMs ? 'Menyimpan Fail...' : 'Attaching Files...')
                    : (isMs
                        ? '+ Pilih Slide / PDF / Gambar'
                        : '+ Choose Slide / PDF / Image'),
                expand: true,
                icon: CupertinoIcons.plus_circle_fill,
                onPressed:
                    _uploading ? () {} : () => _handleUpload(liveCourse, isMs),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        if (materials.isEmpty)
          LearnSurface(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 22),
            child: Column(
              children: [
                Icon(
                  CupertinoIcons.doc_on_doc,
                  size: 26,
                  color: c.textMuted,
                ),
                const SizedBox(height: 8),
                Text(
                  isMs
                      ? 'Belum ada fail asal dilampirkan'
                      : 'No original files attached yet',
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  isMs
                      ? 'Pensyarah atau pelajar boleh muat naik slide asal, PDF, dan gambar rujukan untuk dibuka terus di sini.'
                      : 'Lecturers or learners can upload original slides, PDFs, and reference images to open offline right here.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: c.textMuted,
                    fontSize: 11.8,
                    height: 1.38,
                  ),
                ),
              ],
            ),
          )
        else
          for (int i = 0; i < materials.length; i++) ...[
            _buildFileRow(c, liveCourse, materials[i], isMs),
            if (i + 1 < materials.length) const SizedBox(height: 9),
          ],
      ],
    );
  }

  Widget _chapterTagChip(
    LearnColors c, {
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? c.primary : c.surfaceSecondary,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: selected ? c.primary : c.border),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? c.onPrimary : c.textSecondary,
            fontSize: 11.2,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _buildFileRow(
    LearnColors c,
    LearningTopic liveCourse,
    LearnResourceItem item,
    bool isMs,
  ) {
    final badge = _styleForType(c, item.type);
    final meta = [
      item.description.isNotEmpty ? item.description : item.type,
      if (item.formattedSize.isNotEmpty) item.formattedSize,
    ].join(' · ');

    return LearnSurface(
      onTap: () => SubjectSourceFilesService.openSourceFile(context, item),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: badge.tint.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(badge.icon, color: badge.tint, size: 19),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 13.3,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  meta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: c.textMuted,
                    fontSize: 11.2,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: isMs ? 'Kongsi fail' : 'Share file',
            onPressed: () {
              final path = item.urlOrContent.trim();
              if (path.isNotEmpty) {
                SharePlus.instance.share(
                  ShareParams(files: [XFile(path)], text: item.title),
                );
              }
            },
            icon: Icon(CupertinoIcons.share, size: 17, color: c.textSecondary),
          ),
          IconButton(
            tooltip: isMs ? 'Buang fail' : 'Remove file',
            onPressed: () async {
              await SubjectSourceFilesService.removeFile(liveCourse, item);
              if (mounted) setState(() {});
              widget.onChanged?.call();
            },
            icon: Icon(CupertinoIcons.trash, size: 17, color: c.danger),
          ),
        ],
      ),
    );
  }
}
