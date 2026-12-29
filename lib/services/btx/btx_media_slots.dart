import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path_provider/path_provider.dart';
import '../../models/quiz_learning_model.dart';

class BtxMediaSlot {
  final String slotId;
  final String rawToken;
  final String mediaType; // 'image' | 'video' | 'audio'
  final String title;
  final String instruction;
  final String contextLabel;

  const BtxMediaSlot({
    required this.slotId,
    required this.rawToken,
    required this.mediaType,
    required this.title,
    required this.instruction,
    required this.contextLabel,
  });
}

/// Scans imported BTX courses for `btx_media_slot://<id>` placeholders and
/// binds user-uploaded media files directly into the installed course package.
class BtxMediaSlotEngine {
  static bool isMediaSlotToken(String? raw) {
    if (raw == null) return false;
    final t = raw.trim().toLowerCase();
    return t.startsWith('btx_media_slot://') || t.startsWith('placeholder:');
  }

  static String _extractSlotId(String raw) {
    final t = raw.trim();
    if (t.toLowerCase().startsWith('btx_media_slot://')) {
      return t.substring('btx_media_slot://'.length).trim();
    }
    if (t.toLowerCase().startsWith('placeholder:')) {
      return t.substring('placeholder:'.length).trim();
    }
    return t;
  }

  static List<BtxMediaSlot> extractMediaSlots(LearningTopic course) {
    final seen = <String, BtxMediaSlot>{};

    void registerSlot({
      required String rawToken,
      required String fallbackType,
      required String contextLabel,
      required String fallbackInstruction,
      Map<String, dynamic>? mediaRemarks,
    }) {
      if (!isMediaSlotToken(rawToken)) return;
      final slotId = _extractSlotId(rawToken);
      if (slotId.isEmpty || seen.containsKey(slotId)) return;

      final remarkMap = mediaRemarks?[slotId] is Map
          ? Map<String, dynamic>.from(mediaRemarks![slotId] as Map)
          : null;
      final mediaType =
          (remarkMap?['type']?.toString().toLowerCase() ?? fallbackType).trim();
      final title = (remarkMap?['title']?.toString().trim().isNotEmpty == true)
          ? remarkMap!['title'].toString().trim()
          : slotId.replaceAll('_', ' ');
      final instruction =
          (remarkMap?['instruction']?.toString().trim().isNotEmpty == true)
              ? remarkMap!['instruction'].toString().trim()
              : (remarkMap?['remark']?.toString().trim().isNotEmpty == true)
                  ? remarkMap!['remark'].toString().trim()
                  : fallbackInstruction;

      seen[slotId] = BtxMediaSlot(
        slotId: slotId,
        rawToken: rawToken.trim(),
        mediaType: (mediaType == 'video' || mediaType == 'audio')
            ? mediaType
            : 'image',
        title: title,
        instruction: instruction,
        contextLabel: contextLabel,
      );
    }

    final chapters = course.effectiveChapters;
    for (int ci = 0; ci < chapters.length; ci++) {
      final ch = chapters[ci];
      for (int vi = 0; vi < ch.videoLessons.length; vi++) {
        final vl = ch.videoLessons[vi];
        if (isMediaSlotToken(vl.videoUrl)) {
          registerSlot(
            rawToken: vl.videoUrl,
            fallbackType: 'video',
            contextLabel: 'Ch ${ci + 1} • Video ${vi + 1}',
            fallbackInstruction: 'Upload video for "${vl.title}".',
          );
        }
      }
      for (int ai = 0; ai < ch.audioLessons.length; ai++) {
        final al = ch.audioLessons[ai];
        if (isMediaSlotToken(al.audioUrl)) {
          registerSlot(
            rawToken: al.audioUrl,
            fallbackType: 'audio',
            contextLabel: 'Ch ${ci + 1} • Audio ${ai + 1}',
            fallbackInstruction: 'Upload audio for "${al.title}".',
          );
        }
      }
      for (int qi = 0; qi < ch.assessments.length; qi++) {
        final quiz = ch.assessments[qi];
        for (int i = 0; i < quiz.questions.length; i++) {
          final q = quiz.questions[i];
          final remarks = q.interactionData?['mediaRemarks'] is Map
              ? Map<String, dynamic>.from(
                  q.interactionData!['mediaRemarks'] as Map)
              : null;
          final ctx = 'Ch ${ci + 1} • Q${i + 1}';

          if (isMediaSlotToken(q.imageUrl)) {
            registerSlot(
              rawToken: q.imageUrl!,
              fallbackType: 'image',
              contextLabel: ctx,
              fallbackInstruction: q.question,
              mediaRemarks: remarks,
            );
          }
          if (isMediaSlotToken(q.videoUrl)) {
            registerSlot(
              rawToken: q.videoUrl!,
              fallbackType: 'video',
              contextLabel: ctx,
              fallbackInstruction: q.question,
              mediaRemarks: remarks,
            );
          }
          if (isMediaSlotToken(q.audioUrl)) {
            registerSlot(
              rawToken: q.audioUrl!,
              fallbackType: 'audio',
              contextLabel: ctx,
              fallbackInstruction: q.question,
              mediaRemarks: remarks,
            );
          }
          for (int oi = 0; oi < q.optionImages.length; oi++) {
            final optImg = q.optionImages[oi];
            if (isMediaSlotToken(optImg)) {
              registerSlot(
                rawToken: optImg,
                fallbackType: 'image',
                contextLabel: '$ctx • Option ${String.fromCharCode(65 + oi)}',
                fallbackInstruction: oi < q.options.length
                    ? 'Image for option "${q.options[oi]}"'
                    : q.question,
                mediaRemarks: remarks,
              );
            }
          }
        }
      }
    }

    return seen.values.toList();
  }

  static Future<LearningTopic> attachMediaToSlots({
    required LearningTopic course,
    required Map<String, ({Uint8List bytes, String fileName, String mediaType})>
        attachments,
    Future<void> Function(LearningTopic)? onSave,
  }) async {
    if (attachments.isEmpty) return course;

    final pkgId = (course.packageId != null && course.packageId!.isNotEmpty)
        ? course.packageId!
        : 'pkg_${course.id}';
    final replacements = <String, String>{};

    for (final entry in attachments.entries) {
      final slotId = entry.key;
      final file = entry.value;
      final safeSlot = slotId.replaceAll(RegExp(r'[^A-Za-z0-9_\-]'), '_');
      final dotIdx = file.fileName.lastIndexOf('.');
      final rawExt = dotIdx >= 0
          ? file.fileName.substring(dotIdx + 1).toLowerCase()
          : (file.mediaType == 'video'
              ? 'mp4'
              : file.mediaType == 'audio'
                  ? 'mp3'
                  : 'png');
      final ext = rawExt.replaceAll(RegExp(r'[^a-z0-9]'), '');
      final relPath = 'media/$safeSlot.${ext.isEmpty ? "bin" : ext}';

      if (!kIsWeb) {
        try {
          final supportDir = await getApplicationSupportDirectory();
          final outFile =
              File('${supportDir.path}/btx_packages/$pkgId/$relPath');
          await outFile.parent.create(recursive: true);
          await outFile.writeAsBytes(file.bytes, flush: true);
        } catch (_) {}
      }

      replacements['btx_media_slot://$slotId'] = relPath;
      replacements['placeholder:$slotId'] = relPath;
    }

    dynamic rewriteJson(dynamic node) {
      if (node is String) {
        final trimmed = node.trim();
        return replacements[trimmed] ?? node;
      }
      if (node is List) {
        return node.map(rewriteJson).toList();
      }
      if (node is Map) {
        return node.map((k, v) => MapEntry(k, rewriteJson(v)));
      }
      return node;
    }

    final rawJson = course.toJson();
    final updatedJson = Map<String, dynamic>.from(rewriteJson(rawJson) as Map);
    updatedJson['packageId'] = pkgId;
    final updatedCourse = LearningTopic.fromJson(updatedJson);
    if (onSave != null) {
      await onSave(updatedCourse);
    }
    return updatedCourse;
  }
}
