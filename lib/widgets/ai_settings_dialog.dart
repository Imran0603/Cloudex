import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/ai_models.dart';
import '../services/cloud_state.dart';

/// AI Settings & Privacy Configuration Modal
class AiSettingsDialog extends StatefulWidget {
  const AiSettingsDialog({super.key});

  static void show(BuildContext context) {
    showDialog(
      context: context,
      builder: (_) => const AiSettingsDialog(),
    );
  }

  @override
  State<AiSettingsDialog> createState() => _AiSettingsDialogState();
}

class _AiSettingsDialogState extends State<AiSettingsDialog> {
  late TextEditingController _apiKeyCtrl;
  late TextEditingController _baseUrlCtrl;
  late TextEditingController _textModelCtrl;
  late AISettings _currentSettings;
  bool _obscureKey = true;

  @override
  void initState() {
    super.initState();
    final state = Provider.of<CloudState>(context, listen: false);
    _currentSettings = state.intelligenceService.settings;
    _apiKeyCtrl = TextEditingController(text: _currentSettings.apiKey);
    _baseUrlCtrl = TextEditingController(text: _currentSettings.baseUrl);
    _textModelCtrl = TextEditingController(text: _currentSettings.textModel);
  }

  @override
  void dispose() {
    _apiKeyCtrl.dispose();
    _baseUrlCtrl.dispose();
    _textModelCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveSettings() async {
    final state = Provider.of<CloudState>(context, listen: false);
    final updated = _currentSettings.copyWith(
      apiKey: _apiKeyCtrl.text.trim(),
      baseUrl: _baseUrlCtrl.text.trim(),
      textModel: _textModelCtrl.text.trim(),
    );
    await state.intelligenceService.updateSettings(updated);
    if (mounted) {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFF10B981),
          content: Text('Bytex Intelligence settings saved.'),
        ),
      );
    }
  }

  Future<void> _clearCache() async {
    final state = Provider.of<CloudState>(context, listen: false);
    await state.intelligenceService.clearAllAiCache();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFF3B82F6),
          content: Text('All AI cache data has been securely cleared.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = Provider.of<CloudState>(context);
    final usage = state.intelligenceService.usageStats;

    return Dialog(
      backgroundColor: const Color(0xFF141418),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF3B82F6).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(CupertinoIcons.sparkles,
                        color: Color(0xFF3B82F6), size: 20),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Bytex Intelligence',
                            style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 16)),
                        Text('ILMU AI by YTL AI Labs',
                            style:
                                TextStyle(color: Colors.white54, fontSize: 11)),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(CupertinoIcons.xmark,
                        color: Colors.white38, size: 20),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const Divider(color: Colors.white10),
              const SizedBox(height: 12),

              // Feature Toggles
              const Text(
                'CAPABILITIES & PRIVACY CONTROLS',
                style: TextStyle(
                    color: Colors.white38,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.5),
              ),
              const SizedBox(height: 8),

              _buildToggle(
                title: 'Enable Bytex Intelligence',
                subtitle: 'Use cloud AI with your files',
                value: _currentSettings.isAiEnabled,
                onChanged: (v) => setState(() => _currentSettings =
                    _currentSettings.copyWith(isAiEnabled: v)),
              ),
              _buildToggle(
                title: 'Semantic search & context',
                subtitle: 'Understand natural-language searches',
                value: _currentSettings.allowSemanticSearch,
                onChanged: (v) => setState(() => _currentSettings =
                    _currentSettings.copyWith(allowSemanticSearch: v)),
              ),
              _buildToggle(
                title: 'Image Understanding & OCR',
                subtitle: 'Extract receipt text and visual tags',
                value: _currentSettings.allowImageUnderstanding,
                onChanged: (v) => setState(() => _currentSettings =
                    _currentSettings.copyWith(allowImageUnderstanding: v)),
              ),
              _buildToggle(
                title: 'Document Analysis (PDF/Docs)',
                subtitle: 'Document summaries and Q&A',
                value: _currentSettings.allowDocumentIndexing,
                onChanged: (v) => setState(() => _currentSettings =
                    _currentSettings.copyWith(allowDocumentIndexing: v)),
              ),

              const SizedBox(height: 16),
              const Text(
                'ILMU API CONFIGURATION',
                style: TextStyle(
                    color: Colors.white38,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.5),
              ),
              const SizedBox(height: 10),

              // API Key field
              CupertinoTextField(
                controller: _apiKeyCtrl,
                obscureText: _obscureKey,
                placeholder: 'ILMU API Key (sk-...)',
                placeholderStyle:
                    const TextStyle(color: Colors.white38, fontSize: 12),
                style: const TextStyle(color: Colors.white, fontSize: 12),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.white12),
                ),
                suffix: IconButton(
                  icon: Icon(
                      _obscureKey
                          ? CupertinoIcons.eye_slash
                          : CupertinoIcons.eye,
                      color: Colors.white38,
                      size: 18),
                  onPressed: () => setState(() => _obscureKey = !_obscureKey),
                ),
              ),
              const SizedBox(height: 12),

              // Model Selection Chips
              const Text('ILMU AI MODEL',
                  style: TextStyle(
                      color: Colors.white38,
                      fontSize: 11,
                      fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _buildModelChip('ilmu-v3.1', 'ilmu-v3.1 (Flagship)'),
                  _buildModelChip('ilmu-mini-v3.3', 'ilmu-mini (Fast)'),
                  _buildModelChip('nemo-super', 'nemo-super (Thinking)'),
                  _buildModelChip(
                      'ilmu-nemo-nano', 'ilmu-nemo-nano (Multilingual)'),
                ],
              ),
              const SizedBox(height: 16),

              // Usage & Cache Stats
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.03),
                  borderRadius: BorderRadius.circular(14),
                  border:
                      Border.all(color: Colors.white.withValues(alpha: 0.06)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _buildStatItem('Requests', '${usage.totalRequests}'),
                    _buildStatItem('Cache Hits', '${usage.cacheHits}'),
                    _buildStatItem('Model', _currentSettings.textModel),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Clear Cache Button
              SizedBox(
                width: double.infinity,
                child: CupertinoButton(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  color: Colors.white.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(12),
                  onPressed: _clearCache,
                  child: const Text('Clear AI cache',
                      style: TextStyle(color: Colors.white70, fontSize: 12)),
                ),
              ),
              const SizedBox(height: 16),

              // Save Button
              SizedBox(
                width: double.infinity,
                child: CupertinoButton(
                  color: const Color(0xFF3B82F6),
                  borderRadius: BorderRadius.circular(14),
                  onPressed: _saveSettings,
                  child: const Text('Save settings',
                      style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 14)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildToggle({
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w600)),
                Text(subtitle,
                    style:
                        const TextStyle(color: Colors.white38, fontSize: 11)),
              ],
            ),
          ),
          CupertinoSwitch(
            value: value,
            activeTrackColor: const Color(0xFF3B82F6),
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }

  Widget _buildStatItem(String label, String value) {
    return Column(
      children: [
        Text(value,
            style: const TextStyle(
                color: Color(0xFF3B82F6),
                fontWeight: FontWeight.bold,
                fontSize: 13)),
        const SizedBox(height: 2),
        Text(label,
            style: const TextStyle(color: Colors.white38, fontSize: 10)),
      ],
    );
  }

  Widget _buildModelChip(String modelId, String label) {
    final isSelected = _textModelCtrl.text == modelId;
    return GestureDetector(
      onTap: () => setState(() => _textModelCtrl.text = modelId),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: isSelected
              ? const Color(0xFF0A84FF).withValues(alpha: 0.20)
              : Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected ? const Color(0xFF0A84FF) : Colors.white10,
            width: 0.8,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSelected ? const Color(0xFF0A84FF) : Colors.white70,
            fontSize: 11,
            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    );
  }
}
