import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:provider/provider.dart';
import '../screens/btx_studio_screen.dart';
import '../services/btx_package_service.dart';
import '../services/cloud_state.dart';
import '../services/social_media_download_service.dart';
import 'liquid_glass.dart';
import 'social_import_sheet.dart';

class IncomingShareDialog extends StatefulWidget {
  final List<SharedMediaFile> sharedFiles;

  const IncomingShareDialog({
    super.key,
    required this.sharedFiles,
  });

  static bool _isShowingFileSheet = false;

  static Future<void> show(
      BuildContext context, List<SharedMediaFile> files) async {
    if (files.isEmpty) return;

    // Route shared URLs / text from YouTube, FB, IG, X, TikTok, or web links directly to SocialMediaImportSheet
    final urls = <String>[];
    for (final f in files) {
      if (f.type == SharedMediaType.text || f.type == SharedMediaType.url) {
        urls.addAll(SocialMediaDownloadService.extractUrls(f.path));
      } else if (f.path.startsWith('http://') || f.path.startsWith('https://')) {
        urls.add(f.path);
      }
    }
    if (urls.isNotEmpty) {
      await SocialMediaImportSheet.show(context, initialUrl: urls.join('\n'));
      return;
    }

    if (_isShowingFileSheet) return;
    _isShowingFileSheet = true;
    try {
      await showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (ctx) => IncomingShareDialog(sharedFiles: files),
      );
    } finally {
      _isShowingFileSheet = false;
    }
  }

  @override
  State<IncomingShareDialog> createState() => _IncomingShareDialogState();
}

class _IncomingShareDialogState extends State<IncomingShareDialog> {
  bool _isVault = false;
  String? _selectedFolder;
  bool _isProcessing = false;

  @override
  Widget build(BuildContext context) {
    final state = Provider.of<CloudState>(context);
    final files = widget.sharedFiles;

    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF13131A),
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(
          top: BorderSide(color: Colors.white12, width: 1),
        ),
      ),
      padding: EdgeInsets.only(
        top: 20,
        left: 20,
        right: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 30,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFF3B82F6).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(CupertinoIcons.share_up,
                    color: Color(0xFF3B82F6), size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Save to Bytex Cloud',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.bold),
                    ),
                    Text(
                      '${files.length} files received from another app',
                      style:
                          const TextStyle(color: Colors.white54, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),

          // File List Preview
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 180),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: files.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (ctx, idx) {
                final f = files[idx];
                final name = f.path.split(Platform.pathSeparator).last;
                final fileObj = File(f.path);
                final sizeStr = fileObj.existsSync()
                    ? _formatBytes(fileObj.lengthSync())
                    : '';

                return LiquidGlass(
                  borderRadius: BorderRadius.circular(12),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(
                    children: [
                      Icon(
                        f.type == SharedMediaType.image
                            ? CupertinoIcons.photo
                            : f.type == SharedMediaType.video
                                ? CupertinoIcons.videocam_fill
                                : CupertinoIcons.doc_fill,
                        color: const Color(0xFF60A5FA),
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500),
                            ),
                            if (sizeStr.isNotEmpty)
                              Text(sizeStr,
                                  style: const TextStyle(
                                      color: Colors.white38, fontSize: 11)),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 16),

          // Target folder selection
          if (state.folders.isNotEmpty) ...[
            const Text(
              'Choose a destination folder:',
              style: TextStyle(
                  color: Colors.white70,
                  fontSize: 12,
                  fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white12),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String?>(
                  value: _selectedFolder,
                  isExpanded: true,
                  dropdownColor: const Color(0xFF1E1E28),
                  icon: const Icon(CupertinoIcons.chevron_down,
                      color: Colors.white54, size: 16),
                  hint: const Text('Automatic (group by file type)',
                      style: TextStyle(color: Colors.white54, fontSize: 13)),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('Automatic (category folder)',
                          style: TextStyle(color: Colors.white, fontSize: 13)),
                    ),
                    ...state.folders.map((folder) => DropdownMenuItem<String?>(
                          value: folder.name,
                          child: Text('📁 ${folder.name}',
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 13)),
                        )),
                  ],
                  onChanged: (val) => setState(() => _selectedFolder = val),
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],

          // Vault toggle
          LiquidGlass(
            borderRadius: BorderRadius.circular(12),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Row(
                  children: [
                    Icon(CupertinoIcons.lock_shield_fill,
                        color: Color(0xFFA855F7), size: 18),
                    SizedBox(width: 8),
                    Text('Save to Private Vault',
                        style: TextStyle(color: Colors.white, fontSize: 13)),
                  ],
                ),
                Switch(
                  value: _isVault,
                  activeTrackColor:
                      const Color(0xFFA855F7).withValues(alpha: 0.5),
                  activeThumbColor: const Color(0xFFA855F7),
                  onChanged: (v) => setState(() => _isVault = v),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Upload Button
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF3B82F6),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
                elevation: 0,
              ),
              onPressed: _isProcessing
                  ? null
                  : () async {
                      setState(() => _isProcessing = true);
                      Navigator.pop(context);

                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          backgroundColor: const Color(0xFF1E293B),
                          content: Row(
                            children: [
                              const CupertinoActivityIndicator(
                                  color: Colors.white),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  'Uploading ${files.length} files in the background…',
                                  style: const TextStyle(color: Colors.white),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );

                      for (var shared in files) {
                        try {
                          final file = File(shared.path);
                          if (file.existsSync()) {
                            final filename =
                                shared.path.split(Platform.pathSeparator).last;
                            await state.uploadFile(
                              file: file,
                              filename: filename,
                              isVault: _isVault,
                              folder: _selectedFolder,
                            );
                          }
                        } catch (e) {
                          debugPrint('Error uploading shared file: $e');
                        }
                      }
                    },
              child: _isProcessing
                  ? const CupertinoActivityIndicator(color: Colors.white)
                  : const Text(
                      'Upload to cloud now',
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
            ),
          ),
          if (_findBtxCandidate(files) != null) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              height: 46,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF60A5FA),
                  side: const BorderSide(color: Color(0xFF3B82F6)),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                ),
                icon: const Icon(CupertinoIcons.book_fill, size: 18),
                label: const Text(
                  'Import into CloudeX Learn (BTX)',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                ),
                onPressed: () {
                  final candidate = _findBtxCandidate(files)!;
                  final navContext = Navigator.of(context).context;
                  Navigator.pop(context);
                  BtxStudioScreen.launchImportFlowWithFile(
                    navContext,
                    File(candidate.path),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  SharedMediaFile? _findBtxCandidate(List<SharedMediaFile> files) {
    for (final f in files) {
      final lower = f.path.toLowerCase();
      if (lower.endsWith('.btx') || lower.endsWith('.zip')) {
        return f;
      }
      try {
        final file = File(f.path);
        if (file.existsSync() && file.lengthSync() >= 4) {
          final raf = file.openSync();
          final header = raf.readSync(4);
          raf.closeSync();
          if (BtxPackageService.isZipSignature(Uint8List.fromList(header))) {
            return f;
          }
        }
      } catch (_) {}
    }
    return null;
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }
}
