import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/cloud_state.dart';
import '../services/appearance_service.dart';
import '../theme/app_tokens.dart';

enum HfConfigField { dataset, token, vault }

class HfConfigDialog extends StatefulWidget {
  final HfConfigField? focusField;

  const HfConfigDialog({super.key, this.focusField});

  @override
  State<HfConfigDialog> createState() => _HfConfigDialogState();
}

class _HfConfigDialogState extends State<HfConfigDialog> {
  late TextEditingController _tokenCtrl;
  late TextEditingController _repoCtrl;
  late TextEditingController _vaultRepoCtrl;
  late TextEditingController _sharingRepoCtrl;
  bool _isSaving = false;
  bool _isDetecting = false;
  bool _obscureToken = true;

  @override
  void initState() {
    super.initState();
    final state = Provider.of<CloudState>(context, listen: false);
    _tokenCtrl = TextEditingController(text: state.hfToken);
    _repoCtrl = TextEditingController(text: state.repoId);
    _vaultRepoCtrl = TextEditingController(
      text: state.hasCustomVaultRepo ? state.vaultRepoId : '',
    );
    _sharingRepoCtrl = TextEditingController(
      text: state.hasCustomSharingRepo ? state.sharingRepoId : '',
    );
  }

  @override
  void dispose() {
    _tokenCtrl.dispose();
    _repoCtrl.dispose();
    _vaultRepoCtrl.dispose();
    _sharingRepoCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleAutoDetectFromToken() async {
    final tok = _tokenCtrl.text.trim();
    if (tok.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: AppSemanticColors.error,
          content: Text('Paste your Hugging Face API Key first.'),
        ),
      );
      return;
    }
    setState(() => _isDetecting = true);
    try {
      final state = Provider.of<CloudState>(context, listen: false);
      final found = await state.provisionThreeRandomDatasets(tok);
      if (!mounted) return;
      setState(() {
        if ((found['phoneRepoId'] ?? '').isNotEmpty) {
          _repoCtrl.text = found['phoneRepoId']!;
        }
        if ((found['vaultRepoId'] ?? '').isNotEmpty) {
          _vaultRepoCtrl.text = found['vaultRepoId']!;
        }
      });
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppSemanticColors.success,
          content: Text(
            'Auto-detected 3 datasets: ${found['phoneRepoId']} · ${found['pcRepoId']} · ${found['vaultRepoId']}',
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppSemanticColors.error,
            content: Text('Auto-detect failed: $e'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isDetecting = false);
    }
  }

  Future<void> _handleSave() async {
    final state = Provider.of<CloudState>(context, listen: false);
    setState(() => _isSaving = true);
    try {
      final field = widget.focusField;
      if (field == HfConfigField.vault) {
        await state.setVaultRepoId(_vaultRepoCtrl.text.trim());
      } else if (field == HfConfigField.dataset) {
        await state.connectHuggingFace(
          state.hfToken,
          _repoCtrl.text.trim(),
        );
      } else if (field == HfConfigField.token) {
        await state.provisionThreeRandomDatasets(_tokenCtrl.text.trim());
      } else {
        await state.setVaultRepoId(_vaultRepoCtrl.text.trim());
        await state.setSharingRepoId(_sharingRepoCtrl.text.trim());
        await state.connectHuggingFace(
          _tokenCtrl.text.trim(),
          _repoCtrl.text.trim(),
        );
      }

      if (mounted) {
        Navigator.pop(context);
        final msg = switch (field) {
          HfConfigField.dataset => 'HF Dataset updated.',
          HfConfigField.token => 'HF API Key saved.',
          HfConfigField.vault => 'Vault Dataset updated.',
          null => 'Connected to Hugging Face datasets.',
        };
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppSemanticColors.success,
            content: Text(msg),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppSemanticColors.error,
            content: Text('Connection error: $e'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Widget _buildField({
    required AppPalette palette,
    required Color accent,
    required String label,
    required String hint,
    required TextEditingController controller,
    bool obscure = false,
    bool autofocus = false,
    Widget? suffixIcon,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: palette.secondaryText,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: controller,
          obscureText: obscure,
          autofocus: autofocus,
          style: TextStyle(color: palette.primaryText, fontSize: 13.5),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: TextStyle(color: palette.mutedText, fontSize: 13),
            filled: true,
            fillColor: palette.secondarySurface,
            suffixIcon: suffixIcon,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: palette.border),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: palette.border),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: accent),
            ),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final accent = context.watch<AppearanceService>().accentColor;
    final field = widget.focusField;

    final String title;
    final String subtitle;
    final IconData icon;
    switch (field) {
      case HfConfigField.dataset:
        title = 'HF Dataset';
        subtitle = 'Primary cloud storage repository';
        icon = CupertinoIcons.cloud_fill;
        break;
      case HfConfigField.token:
        title = 'HF API Key';
        subtitle = 'Hugging Face write access token';
        icon = CupertinoIcons.lock_fill;
        break;
      case HfConfigField.vault:
        title = 'Vault Dataset';
        subtitle = 'Optional separate repository for Private Vault';
        icon = CupertinoIcons.lock_shield_fill;
        break;
      case null:
        title = 'Hugging Face Storage';
        subtitle = 'Configure repositories & access token';
        icon = CupertinoIcons.cloud_upload_fill;
        break;
    }

    return Dialog(
      backgroundColor: palette.primarySurface,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: field == null ? 420 : 360),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, color: palette.primaryText, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            color: palette.primaryText,
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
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
              const SizedBox(height: 18),
              if (field == HfConfigField.token || field == null) ...[
                _buildField(
                  palette: palette,
                  accent: accent,
                  label: 'Access Token (Write)',
                  hint: 'hf_xxxxxxxxxxxxxxxxxxxx',
                  controller: _tokenCtrl,
                  obscure: _obscureToken,
                  autofocus: field == HfConfigField.token,
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscureToken
                          ? CupertinoIcons.eye_fill
                          : CupertinoIcons.eye_slash_fill,
                      size: 17,
                      color: palette.secondaryText,
                    ),
                    onPressed: () =>
                        setState(() => _obscureToken = !_obscureToken),
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: (_isSaving || _isDetecting)
                        ? null
                        : _handleAutoDetectFromToken,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      foregroundColor: accent,
                    ),
                    icon: _isDetecting
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CupertinoActivityIndicator(),
                          )
                        : const Icon(CupertinoIcons.sparkles, size: 15),
                    label: Text(
                      _isDetecting
                          ? 'Scanning HF account datasets...'
                          : 'Auto-Detect 3 Datasets from API Key',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                if (field == null) const SizedBox(height: 6),
              ],
              if (field == HfConfigField.dataset || field == null) ...[
                _buildField(
                  palette: palette,
                  accent: accent,
                  label: 'General Storage Dataset',
                  hint: 'username/dataset-name',
                  controller: _repoCtrl,
                  autofocus: field == HfConfigField.dataset,
                ),
                if (field == null) const SizedBox(height: 12),
              ],
              if (field == HfConfigField.vault || field == null) ...[
                _buildField(
                  palette: palette,
                  accent: accent,
                  label: 'Private Vault Dataset (Optional)',
                  hint: 'Leave empty to use encrypted vault/ in General Dataset',
                  controller: _vaultRepoCtrl,
                  autofocus: field == HfConfigField.vault,
                ),
                if (field == null) const SizedBox(height: 12),
              ],
              if (field == null)
                _buildField(
                  palette: palette,
                  accent: accent,
                  label: 'Central Sharing Dataset (Optional)',
                  hint: 'Leave empty to use default sharing repository',
                  controller: _sharingRepoCtrl,
                ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(
                        'Cancel',
                        style: TextStyle(color: palette.secondaryText),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: CupertinoButton(
                      color: accent,
                      borderRadius: BorderRadius.circular(12),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      onPressed: _isSaving ? null : _handleSave,
                      child: _isSaving
                          ? const CupertinoActivityIndicator(
                              color: Color(0xFF090A0E))
                          : Text(
                              field == null ? 'Save & Connect' : 'Save',
                              style: const TextStyle(
                                color: Color(0xFF090A0E),
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                              ),
                            ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
