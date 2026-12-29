import 'dart:async';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import '../models/cloud_file.dart';
import '../screens/ai_vision_admin_screen.dart';
import '../services/ai_vision_service.dart';
import '../services/ai_voice_output_service.dart';
import '../services/cloud_state.dart';
import 'ai_settings_dialog.dart';

/// Multimodal CloudeX AI Sheet: Supports both Document Intelligence (ILMU AI)
/// and Cloudflare Workers AI Vision (Image Understanding, OCR, Circuit/Formula/UI
/// analysis, Multi-Image Compare, and Follow-Up Questions).
class AiAskDialog extends StatefulWidget {
  final CloudFile? file;
  final AiVisionService? visionService;

  const AiAskDialog({
    super.key,
    this.file,
    this.visionService,
  });

  static void show(BuildContext context, CloudFile file) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AiAskDialog(file: file),
    );
  }

  static void showVisionChat(
    BuildContext context, {
    AiVisionService? visionService,
  }) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AiAskDialog(visionService: visionService),
    );
  }

  @override
  State<AiAskDialog> createState() => _AiAskDialogState();
}

class _AiAskDialogState extends State<AiAskDialog> {
  final TextEditingController _queryCtrl = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<Map<String, dynamic>> _messages = [];
  final List<ProcessedVisionImage> _attachedImages = [];
  final List<ProcessedVisionImage> _lastSentImages = [];
  late final AiVisionService _vision;

  VisionProfile _profile = VisionProfile.balanced;
  bool _isLoading = false;
  bool _isPreparingImages = false;
  String _processingStatus = '';
  int? _speakingMessageIndex;

  @override
  void initState() {
    super.initState();
    _vision = widget.visionService ?? AiVisionService.instance;
    _profile = _vision.defaultProfile;

    final file = widget.file;
    if (file != null && file.aiSummary != null && file.aiSummary!.isNotEmpty) {
      _messages.add({
        'role': 'ai',
        'content': file.aiSummary!,
        'source': 'Automatic summary',
      });
    }
    if (file != null && file.mimeType.startsWith('image/')) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _preloadCloudImage(file));
    }
  }

  Future<void> _preloadCloudImage(CloudFile file) async {
    if (!mounted) return;
    setState(() {
      _isPreparingImages = true;
      _processingStatus = 'Loading ${file.filename} for Vision...';
    });
    try {
      final state = Provider.of<CloudState>(context, listen: false);
      final headers = <String, String>{};
      if (state.hfToken.trim().isNotEmpty) {
        headers['Authorization'] = 'Bearer ${state.hfToken.trim()}';
      }
      final res = await http
          .get(Uri.parse(file.downloadUrl), headers: headers)
          .timeout(const Duration(seconds: 25));
      if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
        final processed = await _vision.processImageBytes(
          bytes: res.bodyBytes,
          filename: file.filename,
        );
        if (mounted) {
          setState(() => _attachedImages.add(processed));
        }
      }
    } catch (_) {
    } finally {
      if (mounted) {
        setState(() {
          _isPreparingImages = false;
          _processingStatus = '';
        });
      }
    }
  }

  @override
  void dispose() {
    if (_speakingMessageIndex != null) {
      unawaited(AiVoiceOutputService.instance.stop());
    }
    _queryCtrl.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _toggleReadAloud(int index, String text) async {
    final voice = AiVoiceOutputService.instance;
    if (_speakingMessageIndex == index) {
      await voice.stop();
      if (mounted) setState(() => _speakingMessageIndex = null);
      return;
    }
    setState(() => _speakingMessageIndex = index);
    try {
      await voice.speak(text);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Speech playback is unavailable. Check that a device voice is installed.',
            ),
          ),
        );
      }
    } finally {
      if (mounted && _speakingMessageIndex == index) {
        setState(() => _speakingMessageIndex = null);
      }
    }
  }

  Future<void> _pickImages() async {
    if (_isPreparingImages || _isLoading) return;
    final res = await FilePicker.platform.pickFiles(
      type: FileType.image,
      allowMultiple: true,
    );
    if (res == null || res.files.isEmpty) return;

    setState(() {
      _isPreparingImages = true;
      _processingStatus = 'Optimizing image(s) (${_profile.apiValue})...';
    });

    try {
      for (final f in res.files) {
        if (_attachedImages.length >= 4) break;
        ProcessedVisionImage processed;
        if (f.path != null && f.path!.isNotEmpty) {
          processed = await _vision.processImageFile(
            File(f.path!),
            profile: _profile,
          );
        } else if (f.bytes != null) {
          processed = await _vision.processImageBytes(
            bytes: f.bytes!,
            filename: f.name,
            profile: _profile,
          );
        } else {
          continue;
        }
        // Duplicate detection inside attachment tray
        final dup = _attachedImages
            .any((existing) => existing.sha256Hex == processed.sha256Hex);
        if (!dup && mounted) {
          setState(() => _attachedImages.add(processed));
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isPreparingImages = false;
          _processingStatus = '';
        });
      }
    }
  }

  bool get _hasVisualContext =>
      _attachedImages.isNotEmpty || _lastSentImages.isNotEmpty;

  Future<void> _runVisionPrompt(String promptText,
      {String mode = 'analyze'}) async {
    final activeImgs = _attachedImages.isNotEmpty
        ? List<ProcessedVisionImage>.from(_attachedImages)
        : List<ProcessedVisionImage>.from(_lastSentImages);
    if (activeImgs.isEmpty) return;

    final usedFreshAttachments = _attachedImages.isNotEmpty;
    if (usedFreshAttachments) {
      _lastSentImages
        ..clear()
        ..addAll(_attachedImages);
      _attachedImages.clear();
    }

    setState(() {
      _messages.add({
        'role': 'user',
        'content': promptText,
        'imageCount': usedFreshAttachments ? activeImgs.length : 0,
      });
      _isLoading = true;
      _processingStatus = mode == 'ocr'
          ? 'Running OCR extraction...'
          : mode == 'compare'
              ? 'Comparing ${activeImgs.length} images...'
              : 'Analyzing visual content...';
    });
    _scrollToBottom();

    try {
      late VisionAnalysisResult result;
      if (mode == 'ocr') {
        result = await _vision.runOcr(
          images: activeImgs,
          prompt: promptText,
          profile: _profile,
        );
      } else if (mode == 'compare' && activeImgs.length >= 2) {
        result = await _vision.compare(
          images: activeImgs,
          prompt: promptText,
          profile: _profile,
        );
      } else {
        result = await _vision.analyze(
          images: activeImgs,
          prompt: promptText,
          profile: _profile,
        );
      }

      final cacheBadge = result.cached ? ' · Cache Hit' : '';
      final srcLabel =
          '${result.modelId} · ${result.profile} · ${result.neuronsConsumed} Neurons · ${result.processingMs}ms$cacheBadge';
      _messages.add({
        'role': 'ai',
        'content': result.resultText,
        'source': srcLabel,
      });
    } catch (e) {
      _messages.add({
        'role': 'ai',
        'content':
            'AI Vision could not process this request (${e.toString().replaceFirst('Exception: ', '')}).',
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _processingStatus = '';
        });
        _scrollToBottom();
      }
    }
  }

  Future<void> _handleQuickAction(String type) async {
    if (_hasVisualContext) {
      switch (type) {
        case 'describe':
          await _runVisionPrompt(
              'What is in this picture? Describe everything clearly.');
          return;
        case 'circuit':
          await _runVisionPrompt(
              'Identify the electronic components or circuit shown here and explain how it works.');
          return;
        case 'ocr':
          await _runVisionPrompt(
              'Read and extract all text cleanly (English/Bahasa Melayu/numbers/tables).',
              mode: 'ocr');
          return;
        case 'math':
          await _runVisionPrompt(
              'Identify and explain the mathematical formula or equation step by step.');
          return;
        case 'ui_bug':
          await _runVisionPrompt(
              'Analyze this screenshot and point out any errors, issues, or UI problems.');
          return;
        case 'compare':
          await _runVisionPrompt(
              'Compare these images and list similarities and differences.',
              mode: 'compare');
          return;
      }
    }

    if (widget.file == null || !mounted) return;
    final state = Provider.of<CloudState>(context, listen: false);
    setState(() {
      _isLoading = true;
      _processingStatus = 'Analyzing document with ILMU AI...';
    });

    try {
      String response = '';
      if (type == 'summary') {
        _messages.add({'role': 'user', 'content': 'Summarize this document.'});
        response = await state.intelligenceService
            .summarizeDocument(file: widget.file!);
        await state.saveMediaMeta(widget.file!.path, aiSummary: response);
      } else if (type == 'keypoints') {
        _messages.add({
          'role': 'user',
          'content':
              'What are the key points or important terms in this document?',
        });
        response = await state.intelligenceService.askDocument(
          file: widget.file!,
          question: 'List the key points and important terms in this document.',
        );
      }
      _messages.add({
        'role': 'ai',
        'content': response,
        'source': 'Source: Document ${widget.file!.filename}',
      });
    } catch (e) {
      _messages.add({
        'role': 'ai',
        'content':
            'Bytex Intelligence could not process this document right now ($e).'
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _processingStatus = '';
        });
        _scrollToBottom();
      }
    }
  }

  Future<void> _handleAsk() async {
    final text = _queryCtrl.text.trim();
    if (_isLoading) return;
    if (text.isEmpty && _attachedImages.isEmpty) return;

    _queryCtrl.clear();

    if (_hasVisualContext) {
      final prompt =
          text.isNotEmpty ? text : 'Describe what is shown in this image.';
      final activeCount = _attachedImages.isNotEmpty
          ? _attachedImages.length
          : _lastSentImages.length;
      final mode = activeCount >= 2 && prompt.toLowerCase().contains('compare')
          ? 'compare'
          : 'analyze';
      await _runVisionPrompt(prompt, mode: mode);
      return;
    }

    if (widget.file == null) {
      setState(() {
        _messages.add({'role': 'user', 'content': text});
        _messages.add({
          'role': 'ai',
          'content':
              'Tap the photo button below to upload 1 or more images for CloudeX AI Vision analysis.',
        });
      });
      _scrollToBottom();
      return;
    }

    final state = Provider.of<CloudState>(context, listen: false);
    setState(() {
      _messages.add({'role': 'user', 'content': text});
      _isLoading = true;
      _processingStatus = 'Analyzing document with ILMU AI...';
    });
    _scrollToBottom();

    try {
      final answer = await state.intelligenceService.askDocument(
        file: widget.file!,
        question: text,
      );
      _messages.add({
        'role': 'ai',
        'content': answer,
        'source': 'Based on context from ${widget.file!.filename}',
      });
    } catch (e) {
      _messages.add({
        'role': 'ai',
        'content': 'Could not get a response ($e).',
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _processingStatus = '';
        });
        _scrollToBottom();
      }
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    CloudState? state;
    try {
      state = Provider.of<CloudState>(context);
    } catch (_) {}
    final hasIlmuKey =
        state?.intelligenceService.settings.apiKey.trim().isNotEmpty ?? false;
    final showIlmuWarning = widget.file != null &&
        !widget.file!.mimeType.startsWith('image/') &&
        !hasIlmuKey &&
        !_hasVisualContext;
    final estNeurons = AiVisionService.estimateNeurons(
      profile: _profile,
      imageCount: _attachedImages.isNotEmpty ? _attachedImages.length : 1,
    );

    return Container(
      height: MediaQuery.of(context).size.height * 0.88,
      decoration: BoxDecoration(
        color: const Color(0xFF141418),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
      ),
      child: Column(
        children: [
          // Header Bar
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 12, 10),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0A84FF).withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    _hasVisualContext || widget.file == null
                        ? CupertinoIcons.eye_fill
                        : CupertinoIcons.doc_text_search,
                    color: const Color(0xFF0A84FF),
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.file?.filename ?? 'CloudeX AI Vision',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 14),
                      ),
                      Text(
                        '${_vision.selectedModel.split('/').last} · Free-First · ~$estNeurons Neurons',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white54, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(CupertinoIcons.chart_bar_alt_fill,
                      color: Color(0xFF0A84FF), size: 19),
                  tooltip: 'AI Vision Admin Dashboard',
                  onPressed: () {
                    Navigator.of(context).push(
                      CupertinoPageRoute(
                        builder: (_) => const AiVisionAdminScreen(),
                      ),
                    );
                  },
                ),
                if (widget.file != null &&
                    !widget.file!.mimeType.startsWith('image/'))
                  IconButton(
                    icon: const Icon(CupertinoIcons.slider_horizontal_3,
                        color: Color(0xFF0A84FF), size: 19),
                    tooltip: 'ILMU AI settings',
                    onPressed: () => showDialog(
                      context: context,
                      builder: (_) => const AiSettingsDialog(),
                    ),
                  ),
                IconButton(
                  icon: const Icon(CupertinoIcons.xmark_circle_fill,
                      color: Colors.white38, size: 22),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),

          const Divider(color: Colors.white10, height: 1),

          if (showIlmuWarning)
            Container(
              margin: const EdgeInsets.fromLTRB(16, 10, 16, 4),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFF59E0B).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    color: const Color(0xFFF59E0B).withValues(alpha: 0.3)),
              ),
              child: const Row(
                children: [
                  Icon(CupertinoIcons.exclamationmark_triangle_fill,
                      color: Color(0xFFF59E0B), size: 18),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Document QA uses ILMU AI key (Settings) or upload images below for free Workers AI Vision.',
                      style: TextStyle(color: Color(0xFFFCD34D), fontSize: 11),
                    ),
                  ),
                ],
              ),
            ),

          // Vision Processing Profile Selector + Quick Action Pills
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                if (_hasVisualContext || widget.file == null) ...[
                  for (final p in VisionProfile.values) ...[
                    GestureDetector(
                      onTap: _isLoading
                          ? null
                          : () => setState(() => _profile = p),
                      child: Container(
                        margin: const EdgeInsets.only(right: 6),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 7),
                        decoration: BoxDecoration(
                          color: _profile == p
                              ? const Color(0xFF0A84FF)
                              : Colors.white.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          p == VisionProfile.fast
                              ? 'Fast'
                              : p == VisionProfile.highDetail
                                  ? 'High Detail'
                                  : 'Balanced',
                          style: TextStyle(
                            color:
                                _profile == p ? Colors.white : Colors.white70,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(width: 4),
                  _buildActionChip(
                    label: 'Describe',
                    icon: CupertinoIcons.eye,
                    onTap: () => _handleQuickAction('describe'),
                  ),
                  const SizedBox(width: 6),
                  _buildActionChip(
                    label: 'Read Text (OCR)',
                    icon: CupertinoIcons.doc_text_viewfinder,
                    onTap: () => _handleQuickAction('ocr'),
                  ),
                  const SizedBox(width: 6),
                  _buildActionChip(
                    label: 'Explain Circuit',
                    icon: CupertinoIcons.bolt,
                    onTap: () => _handleQuickAction('circuit'),
                  ),
                  const SizedBox(width: 6),
                  _buildActionChip(
                    label: 'Math Formula',
                    icon: CupertinoIcons.function,
                    onTap: () => _handleQuickAction('math'),
                  ),
                  const SizedBox(width: 6),
                  _buildActionChip(
                    label: 'Find Error',
                    icon: CupertinoIcons.ant,
                    onTap: () => _handleQuickAction('ui_bug'),
                  ),
                  if ((_attachedImages.length >= 2) ||
                      (_lastSentImages.length >= 2)) ...[
                    const SizedBox(width: 6),
                    _buildActionChip(
                      label: 'Compare',
                      icon: CupertinoIcons.square_split_2x1,
                      onTap: () => _handleQuickAction('compare'),
                    ),
                  ],
                ] else ...[
                  _buildActionChip(
                    label: 'Summary',
                    icon: CupertinoIcons.sparkles,
                    onTap: () => _handleQuickAction('summary'),
                  ),
                  const SizedBox(width: 8),
                  _buildActionChip(
                    label: 'Key points',
                    icon: CupertinoIcons.list_bullet,
                    onTap: () => _handleQuickAction('keypoints'),
                  ),
                ],
              ],
            ),
          ),

          // Messages List
          Expanded(
            child: _messages.isEmpty && !_isLoading && !_isPreparingImages
                ? _buildInitialPlaceholder()
                : ListView.builder(
                    controller: _scrollController,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    itemCount: _messages.length +
                        ((_isLoading || _isPreparingImages) ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index == _messages.length &&
                          (_isLoading || _isPreparingImages)) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Row(
                            children: [
                              const CupertinoActivityIndicator(
                                  color: Color(0xFF0A84FF)),
                              const SizedBox(width: 12),
                              Text(
                                  _processingStatus.isNotEmpty
                                      ? _processingStatus
                                      : 'Analyzing with CloudeX AI...',
                                  style: const TextStyle(
                                      color: Colors.white54, fontSize: 12)),
                            ],
                          ),
                        );
                      }

                      final msg = _messages[index];
                      final isUser = msg['role'] == 'user';
                      final source = msg['source']?.toString();
                      final imgCount = (msg['imageCount'] as int?) ?? 0;

                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Column(
                          crossAxisAlignment: isUser
                              ? CrossAxisAlignment.end
                              : CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 16, vertical: 12),
                              constraints: BoxConstraints(
                                  maxWidth:
                                      MediaQuery.of(context).size.width * 0.85),
                              decoration: BoxDecoration(
                                color: isUser
                                    ? const Color(0xFF0A84FF)
                                        .withValues(alpha: 0.25)
                                    : Colors.white.withValues(alpha: 0.05),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: isUser
                                      ? const Color(0xFF0A84FF)
                                          .withValues(alpha: 0.4)
                                      : Colors.white.withValues(alpha: 0.08),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (imgCount > 0)
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 6),
                                      child: Text(
                                        'Attached $imgCount ${imgCount == 1 ? 'image' : 'images'}',
                                        style: const TextStyle(
                                          color: Color(0xFF60A5FA),
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  SelectableText(
                                    (msg['content'] ?? '').toString(),
                                    style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 13,
                                        height: 1.45),
                                  ),
                                ],
                              ),
                            ),
                            if (source != null && !isUser) ...[
                              const SizedBox(height: 4),
                              Padding(
                                padding: const EdgeInsets.only(left: 4),
                                child: Text(
                                  source,
                                  style: const TextStyle(
                                      color: Colors.white38, fontSize: 10),
                                ),
                              ),
                            ],
                            if (!isUser)
                              Align(
                                alignment: Alignment.centerLeft,
                                child: CupertinoButton(
                                  minimumSize: const Size(0, 44),
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 8),
                                  onPressed: () => _toggleReadAloud(
                                    index,
                                    (msg['content'] ?? '').toString(),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        _speakingMessageIndex == index
                                            ? CupertinoIcons.speaker_slash_fill
                                            : CupertinoIcons.speaker_2_fill,
                                        size: 15,
                                        color: _speakingMessageIndex == index
                                            ? const Color(0xFF60A5FA)
                                            : Colors.white54,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        _speakingMessageIndex == index
                                            ? 'Stop reading'
                                            : 'Read aloud',
                                        style: TextStyle(
                                          color: _speakingMessageIndex == index
                                              ? const Color(0xFF60A5FA)
                                              : Colors.white54,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
          ),

          // Attached Image Previews with Remove Button
          if (_attachedImages.isNotEmpty)
            Container(
              height: 82,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: const BoxDecoration(
                color: Color(0xFF0F0F12),
                border: Border(top: BorderSide(color: Colors.white10)),
              ),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _attachedImages.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, idx) {
                  final img = _attachedImages[idx];
                  return Stack(
                    clipBehavior: Clip.none,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: img.localPreviewPath != null &&
                                File(img.localPreviewPath!).existsSync()
                            ? Image.file(
                                File(img.localPreviewPath!),
                                width: 64,
                                height: 64,
                                fit: BoxFit.cover,
                              )
                            : Container(
                                width: 64,
                                height: 64,
                                color: Colors.white10,
                                child: const Icon(CupertinoIcons.photo,
                                    color: Colors.white70),
                              ),
                      ),
                      if (img.savedPercent > 0)
                        Positioned(
                          left: 2,
                          bottom: 2,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 4, vertical: 1),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.72),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              '-${img.savedPercent.round()}%',
                              style: const TextStyle(
                                color: Color(0xFF4ADE80),
                                fontSize: 9,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      Positioned(
                        right: -4,
                        top: -4,
                        child: GestureDetector(
                          onTap: () =>
                              setState(() => _attachedImages.removeAt(idx)),
                          child: Container(
                            padding: const EdgeInsets.all(2),
                            decoration: const BoxDecoration(
                              color: Color(0xFF1F2937),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              CupertinoIcons.xmark,
                              size: 12,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),

          // Input field + Upload Image button
          Container(
            padding: EdgeInsets.fromLTRB(
                12, 8, 12, MediaQuery.of(context).viewInsets.bottom + 14),
            decoration: const BoxDecoration(
              color: Color(0xFF0F0F12),
              border: Border(top: BorderSide(color: Colors.white10)),
            ),
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Attach image(s)',
                  onPressed:
                      (_isLoading || _isPreparingImages) ? null : _pickImages,
                  icon: const Icon(
                    CupertinoIcons.photo_on_rectangle,
                    color: Color(0xFF0A84FF),
                    size: 22,
                  ),
                ),
                Expanded(
                  child: CupertinoTextField(
                    controller: _queryCtrl,
                    placeholder: _hasVisualContext
                        ? 'Ask about the image(s) (circuit, OCR, formula)...'
                        : 'Ask a question or attach image(s)…',
                    placeholderStyle:
                        const TextStyle(color: Colors.white38, fontSize: 13),
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                          color: Colors.white.withValues(alpha: 0.10)),
                    ),
                    onSubmitted: (_) => _handleAsk(),
                  ),
                ),
                const SizedBox(width: 8),
                CupertinoButton(
                  padding: const EdgeInsets.all(10),
                  color: const Color(0xFF0A84FF),
                  borderRadius: BorderRadius.circular(20),
                  onPressed: _isLoading ? null : _handleAsk,
                  child: const Icon(CupertinoIcons.arrow_up,
                      color: Colors.white, size: 18),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionChip({
    required String label,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: _isLoading ? null : onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: const Color(0xFF0A84FF), size: 14),
            const SizedBox(width: 6),
            Text(label,
                style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 12,
                    fontWeight: FontWeight.w500)),
          ],
        ),
      ),
    );
  }

  Widget _buildInitialPlaceholder() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.04),
                shape: BoxShape.circle,
              ),
              child: const Icon(CupertinoIcons.eye_fill,
                  color: Colors.white38, size: 28),
            ),
            const SizedBox(height: 12),
            const Text(
              'CloudeX Multimodal AI',
              style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 14),
            ),
            const SizedBox(height: 6),
            const Text(
              'Upload photos, screenshots, circuits, formulas, or handwritten notes and ask anything.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white54, fontSize: 11.5),
            ),
          ],
        ),
      ),
    );
  }
}
