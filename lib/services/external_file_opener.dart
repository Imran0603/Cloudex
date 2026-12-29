import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import '../models/cloud_file.dart';
import '../screens/cloudex_office_screen.dart';
import 'cloud_state.dart';
import 'cloudex_office_engine.dart';
import 'hf_service.dart';
import 'system_notice_service.dart';

/// Opens PDF, Office (DOCX/ODT/XLSX/ODS/CSV/PPTX/ODP), and text/code documents
/// directly inside CloudeX Office (100% offline built-in viewer/editor), with
/// one-tap fallback to installed external apps via Android FileProvider.
class ExternalFileOpener {
  static const MethodChannel _channel =
      MethodChannel('com.bytex.cloudex/audio_player');

  static String mimeTypeForExtension(String ext) {
    switch (ext.toLowerCase()) {
      case 'pdf':
        return 'application/pdf';
      case 'doc':
        return 'application/msword';
      case 'docx':
        return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
      case 'odt':
        return 'application/vnd.oasis.opendocument.text';
      case 'xls':
        return 'application/vnd.ms-excel';
      case 'xlsx':
        return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
      case 'ods':
        return 'application/vnd.oasis.opendocument.spreadsheet';
      case 'ppt':
        return 'application/vnd.ms-powerpoint';
      case 'pptx':
        return 'application/vnd.openxmlformats-officedocument.presentationml.presentation';
      case 'odp':
        return 'application/vnd.oasis.opendocument.presentation';
      case 'txt':
      case 'md':
      case 'csv':
      case 'tsv':
      case 'json':
        return 'text/plain';
      case 'zip':
      case 'btx':
        return 'application/zip';
      default:
        return '*/*';
    }
  }

  static Future<void> openLocalFileExternal(
    File localFile,
    String displayName,
    String extension,
  ) async {
    final mime = mimeTypeForExtension(extension);
    final ok = await _channel.invokeMethod<bool>('openFileExternal', {
          'filePath': localFile.path,
          'mimeType': mime,
        }) ??
        false;

    if (ok) {
      SystemNoticeService.instance.show(
        'Opened "$displayName" in external app.',
        type: SystemNoticeType.success,
      );
    } else {
      SystemNoticeService.instance.show(
        'No compatible external app found for .$extension',
        type: SystemNoticeType.warning,
      );
    }
  }

  static Future<void> openCloudFile(
    CloudFile file,
    CloudState state, {
    BuildContext? context,
    bool forceExternal = false,
  }) async {
    SystemNoticeService.instance.show(
      'Preparing "${file.filename}"...',
      type: SystemNoticeType.progress,
      persistent: true,
    );

    try {
      final tempDir = await getTemporaryDirectory();
      final safeName =
          file.filename.replaceAll(RegExp(r'[<>:"/\\|?*]'), '_');
      final localFile = File('${tempDir.path}/cloudex_open_$safeName');

      if (!await localFile.exists() || await localFile.length() == 0) {
        final rawUrl = file.downloadUrl;
        final resolvedUrl = await HfService.getDirectMediaUrl(
          rawUrl,
          token: state.hfToken,
        );
        final headers = <String, String>{};
        if (state.hfToken.isNotEmpty &&
            !resolvedUrl.contains('amazonaws.com') &&
            !resolvedUrl.contains('cloudfront.net')) {
          headers['Authorization'] = 'Bearer ${state.hfToken.trim()}';
        }
        final res = await http.get(Uri.parse(resolvedUrl), headers: headers);
        if (res.statusCode != 200) {
          throw Exception('Download failed (${res.statusCode})');
        }
        await localFile.writeAsBytes(res.bodyBytes);
      }

      if (!forceExternal &&
          context != null &&
          context.mounted &&
          CloudeXOfficeEngine.isSupportedExtension(file.extension)) {
        SystemNoticeService.instance.dismiss();
        await Navigator.of(context).push(
          CupertinoPageRoute(
            builder: (_) => CloudeXOfficeScreen(
              localFile: localFile,
              displayName: file.filename,
              extension: file.extension,
              cloudFile: file,
              cloudState: state,
              onOpenExternal: () => openLocalFileExternal(
                localFile,
                file.filename,
                file.extension,
              ),
            ),
          ),
        );
        return;
      }

      await openLocalFileExternal(localFile, file.filename, file.extension);
    } catch (e) {
      SystemNoticeService.instance.show(
        'Could not open "${file.filename}": $e',
        type: SystemNoticeType.error,
      );
    }
  }
}
