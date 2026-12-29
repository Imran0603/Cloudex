import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../services/ai_vision_service.dart';
import '../theme/app_theme.dart';
import '../widgets/ai_ask_dialog.dart';
import '../widgets/liquid_glass.dart';

class AiVisionAdminScreen extends StatefulWidget {
  final AiVisionService? service;

  const AiVisionAdminScreen({super.key, this.service});

  @override
  State<AiVisionAdminScreen> createState() => _AiVisionAdminScreenState();
}

class _AiVisionAdminScreenState extends State<AiVisionAdminScreen> {
  late final AiVisionService _vision;
  late String _selectedModel;
  late VisionProfile _defaultProfile;
  late int _maxUploadMb;
  late int _maxDimPx;
  late int _dailyLimit;
  late bool _fallbackEnabled;
  late bool _fallbackConsent;
  late TextEditingController _fallbackUrlCtrl;
  bool _saving = false;

  static const Color _blueAccent = Color(0xFF0A84FF);

  @override
  void initState() {
    super.initState();
    _vision = widget.service ?? AiVisionService.instance;
    _fallbackUrlCtrl = TextEditingController(text: _vision.fallbackEndpoint);
    _applyServiceValues();
    _vision.refreshStatusAndModels().then((_) {
      if (mounted) {
        setState(_applyServiceValues);
      }
    });
  }

  void _applyServiceValues() {
    _selectedModel = _vision.selectedModel;
    _defaultProfile = _vision.defaultProfile;
    _maxUploadMb = (_vision.maxUploadBytes / (1024 * 1024)).round().clamp(1, 10);
    _maxDimPx = _vision.maxDimensionPx.clamp(512, 2048);
    _dailyLimit = _vision.dailyNeuronLimit.clamp(500, 100000);
    _fallbackEnabled = _vision.fallbackEnabled;
    _fallbackConsent = _vision.fallbackConsent;
    if (_fallbackUrlCtrl.text != _vision.fallbackEndpoint) {
      _fallbackUrlCtrl.text = _vision.fallbackEndpoint;
    }
  }

  @override
  void dispose() {
    _fallbackUrlCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveConfig() async {
    if (_saving) return;
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _vision.updateAdminSettings(
        selectedModel: _selectedModel,
        defaultProfile: _defaultProfile,
        maxUploadBytes: _maxUploadMb * 1024 * 1024,
        maxDimensionPx: _maxDimPx,
        dailyNeuronLimit: _dailyLimit,
        fallbackEnabled: _fallbackEnabled,
        fallbackConsent: _fallbackConsent,
        fallbackEndpoint: _fallbackUrlCtrl.text.trim(),
      );
      if (mounted) {
        messenger.showSnackBar(
          const SnackBar(content: Text('AI Vision settings saved.')),
        );
      }
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final isDark = palette.isDark;
    final bg = isDark ? const Color(0xFF000000) : const Color(0xFFF2F3F7);
    final cardBg = isDark ? const Color(0xFF111217) : Colors.white;
    final border = Border.all(
      color: isDark
          ? Colors.white.withValues(alpha: 0.11)
          : Colors.black.withValues(alpha: 0.08),
    );

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        child: AnimatedBuilder(
          animation: _vision,
          builder: (context, _) {
            final quotaRatio = _vision.dailyNeuronLimit <= 0
                ? 0.0
                : (_vision.dailyNeuronsUsed / _vision.dailyNeuronLimit)
                    .clamp(0.0, 1.0);
            final models = _vision.models;
            final modelItems = models.isNotEmpty
                ? models
                : const [
                    VisionModelInfo(
                      modelId: '@cf/meta/llama-3.2-11b-vision-instruct',
                      displayName: 'Llama 3.2 11B Vision Instruct',
                    ),
                  ];
            final safeModel = modelItems.any((m) => m.modelId == _selectedModel)
                ? _selectedModel
                : modelItems.first.modelId;

            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
                  child: Row(
                    children: [
                      GestureDetector(
                        onTap: () => Navigator.of(context).pop(),
                        child: LiquidGlass(
                          materialLevel: 2,
                          blur: 18,
                          enableJellyFeedback: false,
                          borderRadius: BorderRadius.circular(999),
                          tintColor: cardBg.withValues(alpha: 0.88),
                          border: border,
                          padding: const EdgeInsets.all(10),
                          child: Icon(
                            CupertinoIcons.chevron_back,
                            color: palette.primaryText,
                            size: 19,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'AI Vision Management',
                              style: TextStyle(
                                color: palette.primaryText,
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              _vision.workerAiAvailable
                                  ? 'Cloudflare Workers AI · Free-First (10k Neurons/day)'
                                  : 'Workers AI binding offline',
                              style: TextStyle(
                                color: palette.mutedText,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: _blueAccent,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 8),
                        ),
                        onPressed: () => AiAskDialog.showVisionChat(context,
                            visionService: _vision),
                        icon: const Icon(CupertinoIcons.eye_fill, size: 15),
                        label: const Text('Test Vision',
                            style: TextStyle(fontSize: 12.5)),
                      ),
                    ],
                  ),
                ),
                if (_vision.errorMessage != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF59E0B).withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        _vision.errorMessage!,
                        style: TextStyle(
                            color: palette.primaryText, fontSize: 12),
                      ),
                    ),
                  ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
                    children: [
                      // Daily Quota Utilization Card
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(18),
                          border: border,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(CupertinoIcons.bolt_fill,
                                    color: _blueAccent, size: 18),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Daily Free Neurons Consumption',
                                    style: TextStyle(
                                      color: palette.primaryText,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                Text(
                                  '${_vision.dailyNeuronsUsed} / ${_vision.dailyNeuronLimit}',
                                  style: TextStyle(
                                    color: palette.primaryText,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            LinearProgressIndicator(
                              value: quotaRatio,
                              minHeight: 7,
                              borderRadius: BorderRadius.circular(999),
                              color: quotaRatio > 0.85
                                  ? Colors.redAccent
                                  : _blueAccent,
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 12,
                              runSpacing: 8,
                              children: [
                                _statPill('Total Req', '${_vision.totalRequests}', palette),
                                _statPill('Success', '${_vision.successfulRequests}', palette),
                                _statPill('Failed', '${_vision.failedRequests}', palette),
                                _statPill('Cache Hits', '${_vision.cacheHits}', palette),
                                _statPill('Images', '${_vision.totalImagesProcessed}', palette),
                                _statPill('Avg Latency', '${_vision.avgProcessingMs}ms', palette),
                                _statPill('Queued', '${_vision.queuedCount}', palette),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Configurable Settings
                      Material(
                        color: cardBg,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                          side: border.top,
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                            Text(
                              'VISION CONFIGURATION & SAFEGUARDS',
                              style: TextStyle(
                                color: palette.mutedText,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.6,
                              ),
                            ),
                            const SizedBox(height: 12),
                            DropdownButtonFormField<String>(
                              initialValue: safeModel,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Verified Vision Model',
                                border: OutlineInputBorder(),
                              ),
                              items: [
                                for (final m in modelItems)
                                  DropdownMenuItem(
                                    value: m.modelId,
                                    child: Text(
                                      '${m.displayName} ${m.supportsMultiImage ? "(Multi-Image)" : ""}',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                              ],
                              onChanged: (v) {
                                if (v != null) setState(() => _selectedModel = v);
                              },
                            ),
                            const SizedBox(height: 12),
                            DropdownButtonFormField<VisionProfile>(
                              initialValue: _defaultProfile,
                              decoration: const InputDecoration(
                                labelText: 'Default Processing Profile',
                                border: OutlineInputBorder(),
                              ),
                              items: const [
                                DropdownMenuItem(
                                  value: VisionProfile.fast,
                                  child: Text('FAST (768px · Low Neurons)'),
                                ),
                                DropdownMenuItem(
                                  value: VisionProfile.balanced,
                                  child: Text('BALANCED (1280px · Recommended)'),
                                ),
                                DropdownMenuItem(
                                  value: VisionProfile.highDetail,
                                  child: Text('HIGH DETAIL (2048px · OCR & Circuits)'),
                                ),
                              ],
                              onChanged: (v) {
                                if (v != null) setState(() => _defaultProfile = v);
                              },
                            ),
                            const SizedBox(height: 12),
                            Text('Max Upload Size: $_maxUploadMb MB',
                                style: TextStyle(color: palette.primaryText)),
                            Slider(
                              value: _maxUploadMb.toDouble(),
                              min: 1,
                              max: 10,
                              divisions: 9,
                              activeColor: _blueAccent,
                              onChanged: (v) =>
                                  setState(() => _maxUploadMb = v.round()),
                            ),
                            Text('Max Image Dimension: $_maxDimPx px',
                                style: TextStyle(color: palette.primaryText)),
                            Slider(
                              value: _maxDimPx.toDouble(),
                              min: 512,
                              max: 2048,
                              divisions: 6,
                              activeColor: _blueAccent,
                              onChanged: (v) =>
                                  setState(() => _maxDimPx = v.round()),
                            ),
                            Text('Daily Free Neuron Cap: $_dailyLimit Neurons',
                                style: TextStyle(color: palette.primaryText)),
                            Slider(
                              value: _dailyLimit.clamp(500, 100000).toDouble(),
                              min: 500,
                              max: 100000,
                              divisions: 199,
                              activeColor: _blueAccent,
                              onChanged: (v) =>
                                  setState(() => _dailyLimit = v.round()),
                            ),
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              activeThumbColor: _blueAccent,
                              title: Text('Enable Fallback Provider',
                                  style: TextStyle(color: palette.primaryText)),
                              value: _fallbackEnabled,
                              onChanged: (v) =>
                                  setState(() => _fallbackEnabled = v),
                            ),
                            if (_fallbackEnabled) ...[
                              CheckboxListTile(
                                contentPadding: EdgeInsets.zero,
                                value: _fallbackConsent,
                                activeColor: _blueAccent,
                                title: Text(
                                  'User Privacy Consent: Allow sending optimized images to configured external fallback endpoint when free Neurons are exhausted.',
                                  style: TextStyle(
                                      color: palette.mutedText, fontSize: 12),
                                ),
                                onChanged: (v) =>
                                    setState(() => _fallbackConsent = v == true),
                              ),
                              TextField(
                                controller: _fallbackUrlCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Authorized Fallback Vision URL',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                              const SizedBox(height: 10),
                            ],
                            SizedBox(
                              width: double.infinity,
                              child: FilledButton(
                                style: FilledButton.styleFrom(
                                    backgroundColor: _blueAccent),
                                onPressed: _saving ? null : _saveConfig,
                                child: Text(_saving
                                    ? 'Saving...'
                                    : 'Save AI Vision Settings'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                      const SizedBox(height: 16),

                      // Private History (with Delete)
                      Text(
                        'RECENT VISION ANALYSES (${_vision.history.length})',
                        style: TextStyle(
                          color: palette.mutedText,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (_vision.history.isEmpty)
                        Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: cardBg,
                            borderRadius: BorderRadius.circular(16),
                            border: border,
                          ),
                          child: Text(
                            'No image analyses recorded yet.',
                            style: TextStyle(color: palette.mutedText),
                          ),
                        )
                      else
                        for (final item in _vision.history)
                          Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: cardBg,
                              borderRadius: BorderRadius.circular(14),
                              border: border,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${item.mode.toUpperCase()} · ${item.prompt}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: palette.primaryText,
                                          fontWeight: FontWeight.w600,
                                          fontSize: 13.5,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${item.modelId} · ${item.profile} · ${item.neuronsConsumed} Neurons · ${item.processingMs}ms${item.cached ? " (Cached)" : ""}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            color: palette.mutedText,
                                            fontSize: 11.5),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Delete history',
                                  onPressed: () =>
                                      _vision.deleteHistoryItem(item.id),
                                  icon: const Icon(CupertinoIcons.trash,
                                      size: 17, color: Colors.redAccent),
                                ),
                              ],
                            ),
                          ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _statPill(String label, String val, AppPalette palette) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: palette.primaryText.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        '$label: $val',
        style: TextStyle(
          color: palette.primaryText,
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
