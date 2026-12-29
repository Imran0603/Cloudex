import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../models/cloud_file.dart';
import '../screens/friends_sharing_screen.dart';
import '../services/appearance_service.dart';
import '../services/cloud_state.dart';
import '../theme/app_tokens.dart';
import 'ai_ask_dialog.dart';
import 'liquid_glass.dart';

/// Reusable File Information & Actions Sheet (Part 13.4 & Part 17.3).
class FileInformationSheet extends StatelessWidget {
  final CloudFile file;
  final CloudState state;
  final VoidCallback? onRenameRequested;
  final VoidCallback? onMoveFolderRequested;

  const FileInformationSheet({
    super.key,
    required this.file,
    required this.state,
    this.onRenameRequested,
    this.onMoveFolderRequested,
  });

  static Future<void> show(
    BuildContext context, {
    required CloudFile file,
    required CloudState state,
    VoidCallback? onRenameRequested,
    VoidCallback? onMoveFolderRequested,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => FileInformationSheet(
        file: file,
        state: state,
        onRenameRequested: onRenameRequested,
        onMoveFolderRequested: onMoveFolderRequested,
      ),
    );
  }

  String _formatDate(DateTime dt) {
    return DateFormat('dd MMM yyyy, HH:mm').format(dt);
  }

  Widget _buildMetaRow(AppPalette palette, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(
              label,
              style: TextStyle(
                color: palette.secondaryText,
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                color: palette.primaryText,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final accent = context.watch<AppearanceService>().accentColor;
    final aiConfigured = state.intelligenceService.isAiEnabled &&
        state.intelligenceService.settings.apiKey.trim().isNotEmpty;

    return LiquidGlass(
      materialLevel: 3,
      blur: 30,
      refractStrength: 15.0,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: palette.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      file.isImage
                          ? CupertinoIcons.photo
                          : file.isVideo
                              ? CupertinoIcons.film
                              : file.isAudio
                                  ? CupertinoIcons.music_note
                                  : CupertinoIcons.doc_text,
                      color: accent,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          file.filename,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.primaryText,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${file.extension.toUpperCase()} • ${file.formattedSize}',
                          style: TextStyle(
                            color: palette.secondaryText,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: palette.secondarySurface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: palette.border),
                ),
                child: Column(
                  children: [
                    _buildMetaRow(palette, 'Source', file.displaySourceLabel),
                    Divider(color: palette.border, height: 12),
                    _buildMetaRow(palette, 'File Path', file.path),
                    Divider(color: palette.border, height: 12),
                    _buildMetaRow(palette, 'MIME Type', file.mimeType),
                    Divider(color: palette.border, height: 12),
                    _buildMetaRow(
                      palette,
                      'Size',
                      '${file.formattedSize} (${file.size} bytes)',
                    ),
                    Divider(color: palette.border, height: 12),
                    _buildMetaRow(
                      palette,
                      'Repository',
                      file.isVault
                          ? 'Private Vault (${state.vaultRepoId})'
                          : 'General Storage (${state.repoId})',
                    ),
                    Divider(color: palette.border, height: 12),
                    _buildMetaRow(
                      palette,
                      'Security',
                      file.isVault
                          ? 'Client-Side AES-256-GCM'
                          : 'Standard Cloud Storage',
                    ),
                    Divider(color: palette.border, height: 12),
                    _buildMetaRow(
                      palette,
                      'Uploaded',
                      file.hasVerifiedDate
                          ? _formatDate(file.createdAt)
                          : 'Not available',
                    ),
                    if (file.hasVerifiedDate &&
                        file.modifiedAt != file.createdAt) ...[
                      Divider(color: palette.border, height: 12),
                      _buildMetaRow(
                        palette,
                        'Modified',
                        _formatDate(file.modifiedAt),
                      ),
                    ],
                    if (file.sha256 != null && file.sha256!.isNotEmpty) ...[
                      Divider(color: palette.border, height: 12),
                      _buildMetaRow(
                        palette,
                        'SHA-256',
                        file.sha256!.length > 16
                            ? '${file.sha256!.substring(0, 16)}...'
                            : file.sha256!,
                      ),
                    ],
                    if (file.duration != null) ...[
                      Divider(color: palette.border, height: 12),
                      _buildMetaRow(
                          palette, 'Duration', '${file.duration}s'),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _buildActionChip(
                    palette: palette,
                    accent: accent,
                    icon: CupertinoIcons.arrow_down_to_line,
                    label: 'Download',
                    onTap: () {
                      Navigator.pop(context);
                      state.downloadFileToDevice(file, context);
                    },
                  ),
                  _buildActionChip(
                    palette: palette,
                    accent: accent,
                    icon: CupertinoIcons.paperplane_fill,
                    label: 'Share with Friend',
                    onTap: () {
                      Navigator.pop(context);
                      Navigator.of(context).push(
                        CupertinoPageRoute(
                          builder: (_) =>
                              FriendsSharingScreen(initialFileToShare: file),
                        ),
                      );
                    },
                  ),
                  if (onRenameRequested != null)
                    _buildActionChip(
                      palette: palette,
                      accent: accent,
                      icon: CupertinoIcons.pencil,
                      label: 'Rename',
                      onTap: () {
                        Navigator.pop(context);
                        onRenameRequested!();
                      },
                    ),
                  if (onMoveFolderRequested != null)
                    _buildActionChip(
                      palette: palette,
                      accent: accent,
                      icon: CupertinoIcons.folder,
                      label: 'Move Folder',
                      onTap: () {
                        Navigator.pop(context);
                        onMoveFolderRequested!();
                      },
                    ),
                  _buildActionChip(
                    palette: palette,
                    accent: accent,
                    icon: file.isVault
                        ? CupertinoIcons.lock_open
                        : CupertinoIcons.lock_shield,
                    label: file.isVault ? 'Move Out of Vault' : 'Move to Vault',
                    onTap: () async {
                      Navigator.pop(context);
                      await state.toggleVault(file);
                    },
                  ),
                  if (aiConfigured)
                    _buildActionChip(
                      palette: palette,
                      accent: accent,
                      icon: CupertinoIcons.sparkles,
                      label: 'Ask AI',
                      onTap: () {
                        Navigator.pop(context);
                        AiAskDialog.show(context, file);
                      },
                    ),
                  _buildActionChip(
                    palette: palette,
                    accent: AppSemanticColors.error,
                    icon: CupertinoIcons.trash,
                    label: 'Move to Trash',
                    onTap: () async {
                      Navigator.pop(context);
                      await state.deleteFile(file, permanent: false);
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildActionChip({
    required AppPalette palette,
    required Color accent,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: palette.secondarySurface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: palette.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: accent, size: 15),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: palette.primaryText,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

