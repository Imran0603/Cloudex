import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../services/local_neural_tts_service.dart';
import '../services/system_notice_service.dart';
import '../theme/app_tokens.dart';

/// Clean iOS-style bottom sheet for selecting (Perempuan / Lelaki), downloading,
/// testing, and deleting 100% offline 7-language Local Neural TTS Voices.
class LocalNeuralVoiceSheet extends StatefulWidget {
  const LocalNeuralVoiceSheet({super.key});

  static Future<void> show(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor:
          isDark ? const Color(0xFF1C1C1E) : const Color(0xFFF2F2F7),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => const LocalNeuralVoiceSheet(),
    );
  }

  @override
  State<LocalNeuralVoiceSheet> createState() => _LocalNeuralVoiceSheetState();
}

class _LocalNeuralVoiceSheetState extends State<LocalNeuralVoiceSheet> {
  final LocalNeuralTtsService _tts = LocalNeuralTtsService.instance;
  String? _testingVoiceId;

  @override
  void initState() {
    super.initState();
    _tts.refreshInstalledVoices();
    _tts.addListener(_onChanged);
  }

  @override
  void dispose() {
    _tts.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _download(LocalNeuralVoiceSpec spec) async {
    try {
      await _tts.downloadVoice(spec);
      SystemNoticeService.instance.show(
        'Suara ${spec.voiceName} siap',
        type: SystemNoticeType.success,
      );
    } catch (e) {
      SystemNoticeService.instance.show(
        'Gagal muat turun suara',
        type: SystemNoticeType.error,
      );
    }
  }

  Future<void> _testVoice(LocalNeuralVoiceSpec spec) async {
    if (_testingVoiceId == spec.id) {
      await _tts.stop();
      if (mounted) setState(() => _testingVoiceId = null);
      return;
    }
    setState(() => _testingVoiceId = spec.id);
    await _tts.speak(
      spec.samplePhrase,
      forceSpec: spec,
      onComplete: () {
        if (mounted) setState(() => _testingVoiceId = null);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF2C2C2E) : Colors.white;
    final hairline = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : Colors.black.withValues(alpha: 0.08);
    final activeDl = _tts.activeDownload;

    return DraggableScrollableSheet(
      initialChildSize: 0.80,
      minChildSize: 0.5,
      maxChildSize: 0.94,
      expand: false,
      builder: (_, scrollCtrl) => SafeArea(
        top: false,
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: palette.mutedText.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 14, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Local Neural Voices',
                          style: TextStyle(
                            color: palette.primaryText,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Pilih suara Perempuan atau Lelaki untuk 7 bahasa (${_tts.downloadedLanguageCount}/7 dipasang)',
                          style: TextStyle(
                            color: palette.mutedText,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(CupertinoIcons.xmark_circle_fill,
                        color: palette.mutedText, size: 22),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                controller: scrollCtrl,
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                children: [
                  Container(
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: hairline),
                    ),
                    child: Column(
                      children: [
                        for (int i = 0;
                            i < LocalNeuralTtsService.supportedLangCodes.length;
                            i++) ...[
                          _buildLanguageGroupRow(
                            palette,
                            isDark,
                            hairline,
                            LocalNeuralTtsService.supportedLangCodes[i],
                            activeDl,
                          ),
                          if (i <
                              LocalNeuralTtsService.supportedLangCodes.length -
                                  1)
                            Divider(height: 0.5, indent: 16, color: hairline),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Text(
                      'Setiap bahasa menyediakan pilihan suara Perempuan dan Lelaki. CloudeX AI mengesan bahasa jawapan secara automatik dan menggunakan suara pilihan anda 100% offline.',
                      style: TextStyle(
                        color: palette.mutedText,
                        fontSize: 12,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLanguageGroupRow(
    AppPalette palette,
    bool isDark,
    Color hairline,
    String langCode,
    NeuralVoiceDownloadProgress? activeDl,
  ) {
    final voices = LocalNeuralTtsService.voicesForLanguage(langCode);
    if (voices.isEmpty) return const SizedBox.shrink();
    final selected = _tts.selectedVoiceForLanguage(langCode);
    final downloaded = _tts.isSpecDownloaded(selected);
    final isThisDownloading = activeDl != null &&
        voices.any((v) => v.id == activeDl.voiceId);
    final anyDownloading = activeDl != null;
    final isTesting = _testingVoiceId == selected.id;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          selected.languageName,
                          style: TextStyle(
                            color: palette.primaryText,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          selected.sizeLabel,
                          style: TextStyle(
                            color: palette.mutedText,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      downloaded
                          ? '${selected.voiceName} · Dipasang'
                          : selected.voiceName,
                      style: TextStyle(
                        color: downloaded
                            ? const Color(0xFF30D158)
                            : palette.mutedText,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              if (isThisDownloading)
                TextButton(
                  onPressed: _tts.cancelDownload,
                  child: const Text(
                    'Batal',
                    style: TextStyle(color: Color(0xFFFF453A), fontSize: 13),
                  ),
                )
              else if (downloaded) ...[
                IconButton(
                  tooltip: isTesting ? 'Henti' : 'Cuba suara',
                  icon: Icon(
                    isTesting
                        ? CupertinoIcons.stop_circle_fill
                        : CupertinoIcons.play_circle,
                    color: palette.primaryText,
                    size: 22,
                  ),
                  onPressed: () => _testVoice(selected),
                ),
                IconButton(
                  tooltip: 'Padam suara',
                  icon: Icon(
                    CupertinoIcons.trash,
                    color: palette.mutedText,
                    size: 18,
                  ),
                  onPressed: () => _tts.deleteVoice(selected),
                ),
              ] else
                FilledButton.tonal(
                  onPressed: anyDownloading ? null : () => _download(selected),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 6),
                    minimumSize: const Size(0, 32),
                  ),
                  child: const Text(
                    'Muat Turun',
                    style:
                        TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          // Perempuan | Lelaki selector chips
          Row(
            children: [
              for (int i = 0; i < voices.length; i++) ...[
                Expanded(
                  child: GestureDetector(
                    onTap: () => _tts.selectVoice(voices[i]),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 140),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 7),
                      decoration: BoxDecoration(
                        color: selected.id == voices[i].id
                            ? palette.primaryAccent
                                .withValues(alpha: isDark ? 0.22 : 0.12)
                            : (isDark
                                ? Colors.white.withValues(alpha: 0.05)
                                : Colors.black.withValues(alpha: 0.04)),
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(
                          color: selected.id == voices[i].id
                              ? palette.primaryAccent
                              : hairline,
                          width: selected.id == voices[i].id ? 1.3 : 1.0,
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            voices[i].gender == NeuralVoiceGender.male
                                ? CupertinoIcons.person_fill
                                : CupertinoIcons.person,
                            size: 13,
                            color: selected.id == voices[i].id
                                ? palette.primaryAccent
                                : palette.secondaryText,
                          ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              voices[i].genderLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: selected.id == voices[i].id
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: selected.id == voices[i].id
                                    ? palette.primaryAccent
                                    : palette.secondaryText,
                              ),
                            ),
                          ),
                          if (_tts.isSpecDownloaded(voices[i])) ...[
                            const SizedBox(width: 4),
                            const Icon(
                              CupertinoIcons.checkmark_circle_fill,
                              size: 12,
                              color: Color(0xFF30D158),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                if (i < voices.length - 1) const SizedBox(width: 8),
              ],
            ],
          ),
          if (isThisDownloading) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: activeDl.progress > 0.01 ? activeDl.progress : null,
                minHeight: 6,
                backgroundColor: palette.mutedText.withValues(alpha: 0.22),
                valueColor:
                    AlwaysStoppedAnimation<Color>(palette.primaryAccent),
              ),
            ),
            const SizedBox(height: 5),
            Row(
              children: [
                Expanded(
                  child: Text(
                    activeDl.status,
                    style: TextStyle(
                      color: palette.secondaryText,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                if (activeDl.progress > 0.01)
                  Text(
                    '${(activeDl.progress * 100).round()}%',
                    style: TextStyle(
                      color: palette.primaryAccent,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
