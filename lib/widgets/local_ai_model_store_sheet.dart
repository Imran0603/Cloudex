import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/cloud_state.dart';
import '../services/cloudex_ai_hub.dart';
import '../services/local_ai_model_store.dart';
import '../services/system_notice_service.dart';
import '../theme/app_tokens.dart';

/// Categorized In-App On-Device AI Model Store.
/// Lists 22+ lightweight open-source LLMs by category with search, intelligence
/// rating, speed, RAM requirement, capabilities, 1-tap streaming download
/// (powered by CloudeX Shared HF Proxy for gated models), and custom HF repo import.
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
  final TextEditingController _searchCtrl = TextEditingController();
  LocalAiModelCategory? _selectedCategory; // null = Semua
  bool _recommendedOnly = true;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _store.refreshDownloadedModels();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String _activeLocalPath() {
    final cred = _hub.core.vault.allCredentials
        .where((c) => c.providerId == 'local_on_device')
        .firstOrNull;
    return (cred?.customEndpoint ?? '').trim();
  }

  bool get _queryLooksLikeHfRepo =>
      RegExp(r'^[a-zA-Z0-9._-]+/[a-zA-Z0-9._-]+$').hasMatch(_query.trim());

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
      SystemNoticeService.instance.show(
        msg,
        type: msg.contains('dibatalkan')
            ? SystemNoticeType.info
            : SystemNoticeType.error,
      );
    }
  }

  Future<void> _downloadCustomRepo(String repoId) async {
    final hfToken = Provider.of<CloudState>(context, listen: false).hfToken;
    try {
      await _store.downloadCustomRepo(repoId, hfToken: hfToken);
      if (!mounted) return;
      SystemNoticeService.instance.show(
        'Model $repoId siap dimuat turun & diaktifkan!',
        type: SystemNoticeType.success,
      );
    } catch (e) {
      if (!mounted) return;
      SystemNoticeService.instance.show(
        e.toString().replaceFirst('Bad state: ', ''),
        type: SystemNoticeType.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    const localColor = Color(0xFF10B981);
    final rec = LocalAiModelStore.getDeviceRecommendation();

    return AnimatedBuilder(
      animation: Listenable.merge([_store, _hub]),
      builder: (context, _) {
        final activePath = _activeLocalPath();
        final q = _query.trim().toLowerCase();
        final filtered = LocalAiModelStore.catalog.where((m) {
          if (q.isEmpty) {
            if (_recommendedOnly) {
              return rec.recommendedModelIds.contains(m.id);
            }
            if (_selectedCategory != null && m.category != _selectedCategory) {
              return false;
            }
            return true;
          }
          return m.name.toLowerCase().contains(q) ||
              m.publisher.toLowerCase().contains(q) ||
              m.summary.toLowerCase().contains(q) ||
              m.repoId.toLowerCase().contains(q) ||
              m.capabilities.any((c) => c.toLowerCase().contains(q));
        }).toList()
          ..sort((a, b) {
            final aRec = rec.recommendedModelIds.contains(a.id) ? 0 : 1;
            final bRec = rec.recommendedModelIds.contains(b.id) ? 0 : 1;
            if (aRec != bRec) return aRec.compareTo(bRec);
            return b.intelligenceScore.compareTo(a.intelligenceScore);
          });

        return Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.92,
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
                  padding: const EdgeInsets.fromLTRB(18, 12, 12, 8),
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
                              '${LocalAiModelStore.catalog.length} model offline · Guna Shared Proxy CloudeX',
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
                // Hardware-aware device recommendation banner
                Container(
                  margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: localColor.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(
                      color: localColor.withValues(alpha: 0.32),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.only(top: 1),
                        child: Icon(
                          CupertinoIcons.device_phone_portrait,
                          size: 17,
                          color: localColor,
                        ),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Spec Phone: ${rec.tierTitle} · ${rec.cpuCores} Core',
                              style: const TextStyle(
                                color: localColor,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              rec.advice,
                              style: TextStyle(
                                color: palette.secondaryText,
                                fontSize: 11.5,
                                height: 1.32,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: TextField(
                    controller: _searchCtrl,
                    onChanged: (v) => setState(() => _query = v),
                    decoration: InputDecoration(
                      isDense: true,
                      prefixIcon: Icon(
                        CupertinoIcons.search,
                        size: 18,
                        color: palette.mutedText,
                      ),
                      suffixIcon: _query.isNotEmpty
                          ? IconButton(
                              icon: Icon(
                                CupertinoIcons.clear_circled_solid,
                                size: 18,
                                color: palette.mutedText,
                              ),
                              onPressed: () {
                                _searchCtrl.clear();
                                setState(() => _query = '');
                              },
                            )
                          : null,
                      hintText:
                          'Cari model (Gemma, Qwen, Coding, BM) atau paste repo owner/model...',
                      hintStyle: TextStyle(
                        color: palette.mutedText,
                        fontSize: 12.5,
                      ),
                      filled: true,
                      fillColor: palette.secondarySurface,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: palette.border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: palette.border),
                      ),
                    ),
                  ),
                ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: Row(
                    children: [
                      _categoryChip(
                        palette,
                        label: '★ Untuk Phone Ini (${rec.recommendedModelIds.length})',
                        selected: _recommendedOnly && _selectedCategory == null,
                        color: localColor,
                        onTap: () => setState(() {
                          _recommendedOnly = true;
                          _selectedCategory = null;
                        }),
                      ),
                      const SizedBox(width: 8),
                      _categoryChip(
                        palette,
                        label: 'Semua (${LocalAiModelStore.catalog.length})',
                        selected: !_recommendedOnly && _selectedCategory == null,
                        color: localColor,
                        onTap: () => setState(() {
                          _recommendedOnly = false;
                          _selectedCategory = null;
                        }),
                      ),
                      const SizedBox(width: 8),
                      for (final cat in LocalAiModelCategory.values) ...[
                        _categoryChip(
                          palette,
                          label:
                              '${LocalAiModelStore.categoryTitle(cat)} (${LocalAiModelStore.catalog.where((m) => m.category == cat).length})',
                          selected: !_recommendedOnly && _selectedCategory == cat,
                          color: localColor,
                          onTap: () => setState(() {
                            _recommendedOnly = false;
                            _selectedCategory = cat;
                          }),
                        ),
                        const SizedBox(width: 8),
                      ],
                    ],
                  ),
                ),
                Divider(height: 1, color: palette.border),
                Expanded(
                  child: filtered.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  CupertinoIcons.cube_box,
                                  size: 38,
                                  color: palette.mutedText,
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  _queryLooksLikeHfRepo
                                      ? 'Muat turun terus dari Hugging Face?'
                                      : 'Tiada model sepadan dengan "$_query".',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: palette.primaryText,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (_queryLooksLikeHfRepo) ...[
                                  const SizedBox(height: 10),
                                  FilledButton.icon(
                                    style: FilledButton.styleFrom(
                                      backgroundColor: localColor,
                                      foregroundColor: Colors.white,
                                    ),
                                    onPressed: _store.isDownloading
                                        ? null
                                        : () => _downloadCustomRepo(_query),
                                    icon: const Icon(
                                      CupertinoIcons.arrow_down_circle_fill,
                                      size: 16,
                                    ),
                                    label: Text('Download ${_query.trim()}'),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                          itemCount: filtered.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 12),
                          itemBuilder: (_, index) {
                            final spec = filtered[index];
                            return _buildModelCard(
                              palette,
                              spec,
                              rec: rec,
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
    required LocalAiDeviceRecommendation rec,
    required Color localColor,
    required String activePath,
  }) {
    final downloadedPath = _store.downloadedPathFor(spec.id);
    final isDownloaded = downloadedPath != null;
    final isActive = isDownloaded && activePath == downloadedPath;
    final isDeviceRecommended = rec.recommendedModelIds.contains(spec.id);
    final isTooHeavy = rec.ramGb < spec.minRamGb;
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
              : (isDeviceRecommended
                  ? palette.primaryAccent.withValues(alpha: 0.45)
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
                        else if (isDeviceRecommended)
                          _badge('★ SESUAI PHONE INI', palette.primaryAccent)
                        else if (isTooHeavy)
                          _badge(
                            '⚠️ BERAT (${spec.minRamLabel})',
                            AppSemanticColors.warning,
                          ),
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
