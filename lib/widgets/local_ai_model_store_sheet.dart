import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/cloud_state.dart';
import '../services/cloudex_ai_hub.dart';
import '../services/local_ai_model_store.dart';
import '../services/system_notice_service.dart';
import '../theme/app_tokens.dart';

/// Categorized In-App On-Device AI Model Store.
/// Lists lightweight open-source LLMs by category with intelligence rating,
/// speed, RAM requirement, capabilities, and 1-tap streaming download.
class LocalAiModelStoreSheet extends StatefulWidget {
  const LocalAiModelStoreSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const LocalAiModelStoreSheet(),
    );
  }

  @override
  State<LocalAiModelStoreSheet> createState() => _LocalAiModelStoreSheetState();
}

class _LocalAiModelStoreSheetState extends State<LocalAiModelStoreSheet> {
  final LocalAiModelStore _store = LocalAiModelStore.instance;
  final CloudexAiHub _hub = CloudexAiHub.instance;
  LocalAiModelCategory? _selectedCategory; // null = Semua

  @override
  void initState() {
    super.initState();
    _store.refreshDownloadedModels();
  }

  String _activeLocalPath() {
    final cred = _hub.core.vault.allCredentials
        .where((c) => c.providerId == 'local_on_device')
        .firstOrNull;
    return (cred?.customEndpoint ?? '').trim();
  }

  Future<void> _downloadModel(LocalAiModelSpec spec) async {
    final hfToken = Provider.of<CloudState>(context, listen: false).hfToken;
    try {
      await _store.downloadAndActivate(spec, hfToken: hfToken);
      if (!mounted) return;
      SystemNoticeService.instance.show(
        '${spec.name} siap dimuat turun & diaktifkan secara offline!',
        type: SystemNoticeType.success,
      );
    } catch (e) {
      if (!mounted) return;
      final msg = e.toString().replaceFirst('Bad state: ', '');
      if (msg.contains('dibatalkan')) {
        SystemNoticeService.instance.show(
          msg,
          type: SystemNoticeType.info,
        );
      } else {
        SystemNoticeService.instance.show(
          msg,
          type: SystemNoticeType.error,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    const localColor = Color(0xFF10B981);

    return AnimatedBuilder(
      animation: Listenable.merge([_store, _hub]),
      builder: (context, _) {
        final activePath = _activeLocalPath();
        final filtered = _selectedCategory == null
            ? LocalAiModelStore.catalog
            : LocalAiModelStore.catalog
                .where((m) => m.category == _selectedCategory)
                .toList();

        return Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.90,
          ),
          decoration: BoxDecoration(
            color: palette.primarySurface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: palette.border,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 14, 14, 8),
                  child: Row(
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: localColor.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          CupertinoIcons.cloud_download_fill,
                          color: localColor,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'On-Device AI Model Store',
                              style: TextStyle(
                                color: palette.primaryText,
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              '${LocalAiModelStore.catalog.length} model open-source offline · Pilih ikut RAM & kegunaan',
                              style: TextStyle(
                                color: palette.mutedText,
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(context),
                        icon: Icon(
                          CupertinoIcons.xmark_circle_fill,
                          color: palette.mutedText,
                          size: 22,
                        ),
                      ),
                    ],
                  ),
                ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
                  child: Row(
                    children: [
                      _categoryChip(
                        palette,
                        label: 'Semua (${LocalAiModelStore.catalog.length})',
                        selected: _selectedCategory == null,
                        color: localColor,
                        onTap: () => setState(() => _selectedCategory = null),
                      ),
                      const SizedBox(width: 8),
                      for (final cat in LocalAiModelCategory.values) ...[
                        _categoryChip(
                          palette,
                          label: LocalAiModelStore.categoryTitle(cat),
                          selected: _selectedCategory == cat,
                          color: localColor,
                          onTap: () => setState(() => _selectedCategory = cat),
                        ),
                        const SizedBox(width: 8),
                      ],
                    ],
                  ),
                ),
                Divider(height: 1, color: palette.border),
                Expanded(
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 12),
                    itemBuilder: (_, index) {
                      final spec = filtered[index];
                      return _buildModelCard(
                        palette,
                        spec,
                        localColor: localColor,
                        activePath: activePath,
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _categoryChip(
    AppPalette palette, {
    required String label,
    required bool selected,
    required Color color,
    required VoidCallback onTap,
  }) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      selectedColor: color,
      labelStyle: TextStyle(
        color: selected ? Colors.white : palette.primaryText,
        fontSize: 12,
        fontWeight: FontWeight.w700,
      ),
      onSelected: (_) => onTap(),
    );
  }

  Widget _buildModelCard(
    AppPalette palette,
    LocalAiModelSpec spec, {
    required Color localColor,
    required String activePath,
  }) {
    final downloadedPath = _store.downloadedPathFor(spec.id);
    final isDownloaded = downloadedPath != null;
    final isActive = isDownloaded && activePath == downloadedPath;
    final dl = _store.activeDownload;
    final isDownloadingThis = dl != null && dl.modelId == spec.id;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.secondarySurface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isActive
              ? localColor.withValues(alpha: 0.65)
              : (spec.recommended
                  ? palette.primaryAccent.withValues(alpha: 0.35)
                  : palette.border),
          width: isActive ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          spec.name,
                          style: TextStyle(
                            color: palette.primaryText,
                            fontWeight: FontWeight.w800,
                            fontSize: 14.5,
                          ),
                        ),
                        if (isActive)
                          _badge('AKTIF', localColor)
                        else if (spec.recommended)
                          _badge('DISYORKAN', palette.primaryAccent),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${spec.publisher} · ${LocalAiModelStore.categoryTitle(spec.category)}',
                      style: TextStyle(
                        color: palette.mutedText,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: palette.elevatedSurface,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  spec.approxSizeLabel,
                  style: TextStyle(
                    color: palette.primaryText,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            spec.summary,
            style: TextStyle(
              color: palette.secondaryText,
              fontSize: 12.5,
              height: 1.38,
            ),
          ),
          const SizedBox(height: 10),
          // Intelligence, Speed, RAM strip
          Row(
            children: [
              Text(
                'Kepandaian:',
                style: TextStyle(
                  color: palette.mutedText,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 6),
              for (int i = 1; i <= 5; i++)
                Container(
                  width: 14,
                  height: 5,
                  margin: const EdgeInsets.only(right: 3),
                  decoration: BoxDecoration(
                    color: i <= spec.intelligenceScore
                        ? localColor
                        : palette.border,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              const Spacer(),
              Text(
                '${spec.speedLabel} · ${spec.minRamLabel}',
                style: TextStyle(
                  color: palette.mutedText,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          // Capabilities chips
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final cap in spec.capabilities)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3.5,
                  ),
                  decoration: BoxDecoration(
                    color: palette.elevatedSurface,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: palette.border),
                  ),
                  child: Text(
                    cap,
                    style: TextStyle(
                      color: palette.secondaryText,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
          if (spec.requiresHfLicense) ...[
            const SizedBox(height: 7),
            Text(
              'Nota: Perlukan HF API Key di Settings + klik Agree lesen di Hugging Face.',
              style: TextStyle(
                color: AppSemanticColors.warning,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 12),
          if (isDownloadingThis) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: dl.fraction,
                minHeight: 6,
                backgroundColor: palette.border,
                valueColor: AlwaysStoppedAnimation<Color>(localColor),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Memuat turun... ${dl.statusText}',
                    style: TextStyle(
                      color: palette.secondaryText,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: _store.cancelDownload,
                  child: const Text(
                    'Batal',
                    style: TextStyle(
                      color: AppSemanticColors.error,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ] else ...[
            Row(
              children: [
                Expanded(
                  child: isActive
                      ? OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: localColor,
                            side: BorderSide(
                              color: localColor.withValues(alpha: 0.5),
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: null,
                          icon: const Icon(
                            CupertinoIcons.checkmark_seal_fill,
                            size: 16,
                          ),
                          label: const Text(
                            'Sedang Aktif (Offline)',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        )
                      : isDownloaded
                          ? FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: localColor,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              onPressed: () async {
                                await _store.activateDownloaded(spec);
                                if (!mounted) return;
                                SystemNoticeService.instance.show(
                                  '${spec.name} kini aktif untuk Offline AI.',
                                  type: SystemNoticeType.success,
                                );
                              },
                              icon: const Icon(
                                CupertinoIcons.checkmark_circle_fill,
                                size: 16,
                              ),
                              label: const Text(
                                'Guna Model Ini',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                            )
                          : FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: localColor,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              onPressed: _store.isDownloading
                                  ? null
                                  : () => _downloadModel(spec),
                              icon: const Icon(
                                CupertinoIcons.arrow_down_circle_fill,
                                size: 16,
                              ),
                              label: Text(
                                'Download (${spec.approxSizeLabel})',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                ),
                if (isDownloaded) ...[
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: 'Padam fail model dari phone',
                    onPressed: () async {
                      await _store.deleteDownloaded(spec);
                      if (!mounted) return;
                      SystemNoticeService.instance.show(
                        'Fail ${spec.name} dipadam dari storage.',
                        type: SystemNoticeType.info,
                      );
                    },
                    icon: const Icon(
                      CupertinoIcons.trash,
                      color: AppSemanticColors.error,
                      size: 19,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _badge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 9.5,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}
