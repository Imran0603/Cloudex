import 'dart:async';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

enum NeuralVoiceEngineKind { vits, kokoro }

class LocalNeuralVoiceSpec {
  final String id;
  final String langCode; // ms | en | zh | ko | ja | th | ar
  final String languageName;
  final String voiceName;
  final String sizeLabel;
  final String archiveUrl;
  final NeuralVoiceEngineKind kind;
  final int defaultSpeakerId;
  final String samplePhrase;
  final String systemTtsLocale;

  const LocalNeuralVoiceSpec({
    required this.id,
    required this.langCode,
    required this.languageName,
    required this.voiceName,
    required this.sizeLabel,
    required this.archiveUrl,
    this.kind = NeuralVoiceEngineKind.vits,
    this.defaultSpeakerId = 0,
    required this.samplePhrase,
    required this.systemTtsLocale,
  });
}

class NeuralVoiceDownloadProgress {
  final String voiceId;
  final double progress; // 0..1
  final String status;

  const NeuralVoiceDownloadProgress({
    required this.voiceId,
    required this.progress,
    required this.status,
  });
}

/// Top-level isolate worker to decompress a `.tar.bz2` voice archive into [outDirPath].
void _extractTarBz2Isolate(Map<String, String> args) {
  final archivePath = args['archivePath']!;
  final outDirPath = args['outDirPath']!;
  final bytes = File(archivePath).readAsBytesSync();
  final tarBytes = BZip2Decoder().decodeBytes(bytes);
  final archive = TarDecoder().decodeBytes(tarBytes);

  for (final file in archive) {
    final cleanName = file.name.replaceAll('\\', '/');
    if (cleanName.contains('..')) continue;
    final outPath = '$outDirPath/$cleanName';
    if (file.isFile) {
      final f = File(outPath);
      f.parent.createSync(recursive: true);
      f.writeAsBytesSync(file.content as List<int>);
    } else {
      Directory(outPath).createSync(recursive: true);
    }
  }
}

/// 100% Offline 7-Language On-Device Local Neural TTS Engine (Sherpa-ONNX)
/// with automatic language detection, per-language download manager, and
/// seamless fallback to system `FlutterTts` when a neural pack isn't downloaded.
class LocalNeuralTtsService extends ChangeNotifier {
  LocalNeuralTtsService._();
  static final LocalNeuralTtsService instance = LocalNeuralTtsService._();

  static const String _releaseBase =
      'https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models';

  /// Curated lightweight neural voices for all 7 supported languages.
  static const List<LocalNeuralVoiceSpec> catalog = [
    LocalNeuralVoiceSpec(
      id: 'neural_ms',
      langCode: 'ms',
      languageName: 'Bahasa Melayu',
      voiceName: 'Nusantara Neural (INT8)',
      sizeLabel: '20 MB',
      archiveUrl: '$_releaseBase/vits-piper-id_ID-news_tts-medium-int8.tar.bz2',
      samplePhrase: 'Hai, saya CloudeX AI dengan suara neural tempatan.',
      systemTtsLocale: 'ms-MY',
    ),
    LocalNeuralVoiceSpec(
      id: 'neural_en',
      langCode: 'en',
      languageName: 'English',
      voiceName: 'Amy Neural (INT8)',
      sizeLabel: '20 MB',
      archiveUrl: '$_releaseBase/vits-piper-en_US-amy-low-int8.tar.bz2',
      samplePhrase: 'Hello, I am CloudeX AI running with a local neural voice.',
      systemTtsLocale: 'en-US',
    ),
    LocalNeuralVoiceSpec(
      id: 'neural_zh',
      langCode: 'zh',
      languageName: '中文 (Chinese)',
      voiceName: 'XiaoYa Neural (INT8)',
      sizeLabel: '13 MB',
      archiveUrl: '$_releaseBase/vits-piper-zh_CN-xiao_ya-medium-int8.tar.bz2',
      samplePhrase: '你好，我是本地神经网络语音助手。',
      systemTtsLocale: 'zh-CN',
    ),
    LocalNeuralVoiceSpec(
      id: 'neural_ko',
      langCode: 'ko',
      languageName: '한국어 (Korean)',
      voiceName: 'KSS Neural',
      sizeLabel: '63 MB',
      archiveUrl: '$_releaseBase/vits-mimic3-ko_KO-kss_low.tar.bz2',
      samplePhrase: '안녕하세요, 로컬 신경망 음성입니다.',
      systemTtsLocale: 'ko-KR',
    ),
    LocalNeuralVoiceSpec(
      id: 'neural_ja',
      langCode: 'ja',
      languageName: '日本語 (Japanese)',
      voiceName: 'Kokoro Neural (INT8)',
      sizeLabel: '126 MB',
      archiveUrl: '$_releaseBase/kokoro-int8-multi-lang-v1_0.tar.bz2',
      kind: NeuralVoiceEngineKind.kokoro,
      defaultSpeakerId: 37, // jf_alpha
      samplePhrase: 'こんにちは、ローカルニューラル音声です。',
      systemTtsLocale: 'ja-JP',
    ),
    LocalNeuralVoiceSpec(
      id: 'neural_th',
      langCode: 'th',
      languageName: 'ภาษาไทย (Thai)',
      voiceName: 'MMS Thai Neural',
      sizeLabel: '102 MB',
      archiveUrl: '$_releaseBase/vits-mms-tha.tar.bz2',
      samplePhrase: 'สวัสดีครับ นี่คือเสียงนิวรัลแบบออฟไลน์',
      systemTtsLocale: 'th-TH',
    ),
    LocalNeuralVoiceSpec(
      id: 'neural_ar',
      langCode: 'ar',
      languageName: 'العربية (Arabic)',
      voiceName: 'Kareem Neural (INT8)',
      sizeLabel: '20 MB',
      archiveUrl: '$_releaseBase/vits-piper-ar_JO-kareem-low-int8.tar.bz2',
      samplePhrase: 'مرحبا، أنا مساعد كلاوديكس بالصوت العصبي المحلي.',
      systemTtsLocale: 'ar-SA',
    ),
  ];

  final FlutterTts _systemTts = FlutterTts();
  final AudioPlayer _audioPlayer = AudioPlayer();

  bool _bindingsInitialized = false;
  bool _scanned = false;
  final Map<String, String> _installedDirs = {}; // voiceId -> root dir
  NeuralVoiceDownloadProgress? _activeDownload;
  http.Client? _downloadClient;

  sherpa.OfflineTts? _loadedTts;
  String? _loadedVoiceId;
  bool _isSpeaking = false;
  VoidCallback? _onSpeakDone;

  bool get isSpeaking => _isSpeaking;
  NeuralVoiceDownloadProgress? get activeDownload => _activeDownload;
  bool isDownloaded(String voiceId) => _installedDirs.containsKey(voiceId);
  int get downloadedCount => _installedDirs.length;

  Future<Directory> _voicesRootDir() async {
    final doc = await getApplicationDocumentsDirectory();
    final dir = Directory('${doc.path}/cloudex_neural_voices');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<void> refreshInstalledVoices() async {
    if (kIsWeb) return;
    try {
      final root = await _voicesRootDir();
      _installedDirs.clear();
      for (final spec in catalog) {
        final d = Directory('${root.path}/${spec.id}');
        if (await d.exists()) {
          final files = await _findVoiceFiles(d);
          if (files != null) {
            _installedDirs[spec.id] = d.path;
          }
        }
      }
      _scanned = true;
      notifyListeners();
    } catch (e) {
      debugPrint('LocalNeuralTtsService scan warning: $e');
    }
  }

  /// Auto-detects the language code (`ar`, `th`, `ko`, `ja`, `zh`, `ms`, `en`) of [text].
  static String detectLanguage(String text) {
    if (RegExp(r'[\u0600-\u06FF]').hasMatch(text)) return 'ar';
    if (RegExp(r'[\u0E00-\u0E7F]').hasMatch(text)) return 'th';
    if (RegExp(r'[\uAC00-\uD7AF\u1100-\u11FF]').hasMatch(text)) return 'ko';
    if (RegExp(r'[\u3040-\u309F\u30A0-\u30FF]').hasMatch(text)) return 'ja';
    if (RegExp(r'[\u4E00-\u9FFF]').hasMatch(text)) return 'zh';

    final lower = text.toLowerCase();
    final malayHits = RegExp(
      r'\b(aku|kau|awak|saya|boleh|tak|tidak|yang|untuk|dengan|ini|itu|ada|dari|dalam|kepada|sahaja|macam|mana|sudah|sedang|adalah|kerana|tetapi|atau|dan|hari|terkini|ringkas|bantu)\b',
    ).allMatches(lower).length;
    if (malayHits >= 2) return 'ms';
    return 'en';
  }

  /// Strips markdown, URLs, and citation tags so TTS reads cleanly & naturally.
  static String sanitizeForSpeech(String raw) {
    var t = raw
        .replaceAll(RegExp(r'https?:\/\/\S+'), '')
        .replaceAll(RegExp(r'\[\d+\]'), '')
        .replaceAll(RegExp(r'```[\s\S]*?```'), ' kod. ')
        .replaceAll(RegExp(r'[`*_#~>|]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (t.length > 1800) {
      t = t.substring(0, 1800).trim();
    }
    return t;
  }

  Future<void> downloadVoice(LocalNeuralVoiceSpec spec) async {
    if (kIsWeb) {
      throw UnsupportedError('Local neural voices require mobile/desktop.');
    }
    if (_activeDownload != null) {
      throw StateError('Muat turun suara lain sedang berjalan.');
    }

    final root = await _voicesRootDir();
    final targetDir = Directory('${root.path}/${spec.id}');
    final partFile = File('${root.path}/${spec.id}.tar.bz2.part');

    _activeDownload = NeuralVoiceDownloadProgress(
      voiceId: spec.id,
      progress: 0.0,
      status: 'Menghubungkan...',
    );
    notifyListeners();

    IOSink? sink;
    try {
      _downloadClient = http.Client();
      final req = http.Request('GET', Uri.parse(spec.archiveUrl));
      final res = await _downloadClient!
          .send(req)
          .timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) {
        throw StateError('Gagal muat turun (HTTP ${res.statusCode})');
      }

      final headerTotal = res.contentLength ?? 0;
      final mbMatch = RegExp(r'(\d+(?:\.\d+)?)').firstMatch(spec.sizeLabel);
      final estimatedTotal = mbMatch != null
          ? ((double.tryParse(mbMatch.group(1)!) ?? 20.0) * 1024 * 1024).round()
          : 20 * 1024 * 1024;
      final total = headerTotal > 0 ? headerTotal : estimatedTotal;
      int received = 0;
      int lastNotifyMs = 0;
      sink = partFile.openWrite();

      await for (final chunk in res.stream) {
        sink.add(chunk);
        received += chunk.length;
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        if (nowMs - lastNotifyMs >= 100) {
          lastNotifyMs = nowMs;
          final rawFrac = total > 0 ? (received / total).clamp(0.02, 0.99) : 0.1;
          final barProgress = (rawFrac * 0.85).clamp(0.02, 0.85);
          final pct = (barProgress * 100).round();
          final mb = (received / (1024 * 1024)).toStringAsFixed(1);
          final totalMb = (total / (1024 * 1024)).toStringAsFixed(1);
          _activeDownload = NeuralVoiceDownloadProgress(
            voiceId: spec.id,
            progress: barProgress,
            status: '$pct% · $mb / $totalMb MB',
          );
          notifyListeners();
        }
      }
      await sink.flush();
      await sink.close();
      sink = null;

      _activeDownload = NeuralVoiceDownloadProgress(
        voiceId: spec.id,
        progress: 0.90,
        status: 'Mengekstrak suara...',
      );
      notifyListeners();

      if (await targetDir.exists()) {
        await targetDir.delete(recursive: true);
      }
      await targetDir.create(recursive: true);

      await compute(_extractTarBz2Isolate, {
        'archivePath': partFile.path,
        'outDirPath': targetDir.path,
      });

      if (await partFile.exists()) {
        await partFile.delete();
      }

      final verified = await _findVoiceFiles(targetDir);
      if (verified == null) {
        throw StateError('Fail model ONNX tidak ditemui selepas ekstrak.');
      }

      _installedDirs[spec.id] = targetDir.path;
      _activeDownload = null;
      notifyListeners();
    } catch (e) {
      try {
        await sink?.close();
      } catch (_) {}
      try {
        if (await partFile.exists()) await partFile.delete();
      } catch (_) {}
      _activeDownload = null;
      notifyListeners();
      rethrow;
    } finally {
      _downloadClient?.close();
      _downloadClient = null;
    }
  }

  void cancelDownload() {
    _downloadClient?.close();
    _downloadClient = null;
    _activeDownload = null;
    notifyListeners();
  }

  Future<void> deleteVoice(LocalNeuralVoiceSpec spec) async {
    if (_loadedVoiceId == spec.id) {
      _disposeLoadedTts();
    }
    final dirPath = _installedDirs.remove(spec.id);
    if (dirPath != null) {
      try {
        final d = Directory(dirPath);
        if (await d.exists()) {
          await d.delete(recursive: true);
        }
      } catch (_) {}
    }
    notifyListeners();
  }

  void _disposeLoadedTts() {
    try {
      _loadedTts?.free();
    } catch (_) {}
    _loadedTts = null;
    _loadedVoiceId = null;
  }

  Future<void> stop() async {
    _onSpeakDone = null;
    _isSpeaking = false;
    try {
      await _audioPlayer.stop();
    } catch (_) {}
    try {
      await _systemTts.stop();
    } catch (_) {}
    notifyListeners();
  }

  /// Speaks [rawText] using the downloaded 100% offline Local Neural Voice for
  /// the detected language (or [forceLangCode]), falling back gracefully to
  /// system `FlutterTts` if that language's neural pack hasn't been downloaded.
  Future<void> speak(
    String rawText, {
    String? forceLangCode,
    VoidCallback? onComplete,
  }) async {
    final clean = sanitizeForSpeech(rawText);
    if (clean.isEmpty) {
      onComplete?.call();
      return;
    }
    await stop();
    if (!_scanned) {
      await refreshInstalledVoices();
    }

    final lang = forceLangCode ?? detectLanguage(clean);
    final spec = catalog.firstWhere(
      (v) => v.langCode == lang,
      orElse: () => catalog.first,
    );

    _isSpeaking = true;
    _onSpeakDone = onComplete;
    notifyListeners();

    final installedDir = _installedDirs[spec.id];
    if (!kIsWeb && installedDir != null) {
      final ok = await _speakWithSherpa(spec, installedDir, clean);
      if (ok) return;
    }

    // Fallback to system FlutterTts with matched locale
    await _speakWithSystemTts(spec.systemTtsLocale, clean);
  }

  Future<bool> _speakWithSherpa(
    LocalNeuralVoiceSpec spec,
    String dirPath,
    String text,
  ) async {
    try {
      if (!_bindingsInitialized) {
        sherpa.initBindings();
        _bindingsInitialized = true;
      }

      if (_loadedVoiceId != spec.id || _loadedTts == null) {
        _disposeLoadedTts();
        final files = await _findVoiceFiles(Directory(dirPath));
        if (files == null) return false;

        late final sherpa.OfflineTtsModelConfig modelConfig;
        if (spec.kind == NeuralVoiceEngineKind.kokoro) {
          modelConfig = sherpa.OfflineTtsModelConfig(
            kokoro: sherpa.OfflineTtsKokoroModelConfig(
              model: files.onnxPath,
              voices: files.voicesBinPath ?? '',
              tokens: files.tokensPath,
              dataDir: files.espeakDataDir ?? '',
              lexicon: files.lexiconPath ?? '',
            ),
            numThreads: 2,
            provider: 'cpu',
          );
        } else {
          modelConfig = sherpa.OfflineTtsModelConfig(
            vits: sherpa.OfflineTtsVitsModelConfig(
              model: files.onnxPath,
              tokens: files.tokensPath,
              lexicon: files.lexiconPath ?? '',
              dataDir: files.espeakDataDir ?? '',
            ),
            numThreads: 2,
            provider: 'cpu',
          );
        }
        _loadedTts = sherpa.OfflineTts(
          sherpa.OfflineTtsConfig(model: modelConfig),
        );
        _loadedVoiceId = spec.id;
      }

      final audio = _loadedTts!.generate(
        text: text,
        sid: spec.defaultSpeakerId,
        speed: 1.0,
      );
      if (audio.samples.isEmpty) return false;

      final tmp = await getTemporaryDirectory();
      final wavPath =
          '${tmp.path}/cloudex_neural_${DateTime.now().millisecondsSinceEpoch}.wav';
      final wrote = sherpa.writeWave(
        filename: wavPath,
        samples: audio.samples,
        sampleRate: audio.sampleRate,
      );
      if (!wrote) return false;

      late StreamSubscription<void> sub;
      sub = _audioPlayer.onPlayerComplete.listen((_) {
        sub.cancel();
        try {
          File(wavPath).deleteSync();
        } catch (_) {}
        _finishSpeaking();
      });

      await _audioPlayer.play(DeviceFileSource(wavPath));
      return true;
    } catch (e) {
      debugPrint('LocalNeuralTtsService sherpa error (${spec.id}): $e');
      return false;
    }
  }

  Future<void> _speakWithSystemTts(String locale, String text) async {
    try {
      _systemTts.setCompletionHandler(_finishSpeaking);
      _systemTts.setCancelHandler(_finishSpeaking);
      _systemTts.setErrorHandler((_) => _finishSpeaking());
      await _systemTts.setVolume(1.0);
      await _systemTts.setPitch(1.0);
      await _systemTts.setSpeechRate(0.52);

      // Match against actually installed system TTS locales so Android never silently drops speech
      final dynamic rawLangs = await _systemTts.getLanguages;
      final langs = rawLangs is Iterable
          ? rawLangs.map((e) => e.toString()).toList()
          : const <String>[];
      final prefix = locale.toLowerCase().split(RegExp(r'[-_]')).first;
      String? chosen;
      for (final l in langs) {
        final norm = l.toLowerCase().replaceAll('_', '-');
        if (norm == locale.toLowerCase()) {
          chosen = l;
          break;
        }
        if (chosen == null && norm.startsWith(prefix)) {
          chosen = l;
        }
      }
      if (chosen != null) {
        await _systemTts.setLanguage(chosen);
      } else if (langs.isNotEmpty) {
        await _systemTts.setLanguage(langs.first);
      } else {
        await _systemTts.setLanguage(locale);
      }
      await _systemTts.speak(text);
    } catch (_) {
      _finishSpeaking();
    }
  }

  void _finishSpeaking() {
    if (!_isSpeaking) return;
    _isSpeaking = false;
    final cb = _onSpeakDone;
    _onSpeakDone = null;
    notifyListeners();
    cb?.call();
  }

  Future<_DiscoveredVoiceFiles?> _findVoiceFiles(Directory root) async {
    String? onnxPath;
    String? tokensPath;
    String? voicesBinPath;
    String? lexiconPath;
    String? espeakDataDir;

    await for (final entity in root.list(recursive: true, followLinks: false)) {
      final path = entity.path;
      final name = path.split('/').last.toLowerCase();
      if (entity is Directory && name == 'espeak-ng-data') {
        espeakDataDir = path;
      } else if (entity is File) {
        if (name.endsWith('.onnx') && !name.contains('vocoder')) {
          // Prefer int8 quantized model if multiple exist
          if (onnxPath == null || name.contains('int8')) {
            onnxPath = path;
          }
        } else if (name == 'tokens.txt') {
          tokensPath = path;
        } else if (name == 'voices.bin') {
          voicesBinPath = path;
        } else if (name == 'lexicon.txt' || name.startsWith('lexicon-')) {
          lexiconPath ??= path;
        }
      }
    }

    if (onnxPath == null || tokensPath == null) return null;
    return _DiscoveredVoiceFiles(
      onnxPath: onnxPath,
      tokensPath: tokensPath,
      voicesBinPath: voicesBinPath,
      lexiconPath: lexiconPath,
      espeakDataDir: espeakDataDir,
    );
  }
}

class _DiscoveredVoiceFiles {
  final String onnxPath;
  final String tokensPath;
  final String? voicesBinPath;
  final String? lexiconPath;
  final String? espeakDataDir;

  const _DiscoveredVoiceFiles({
    required this.onnxPath,
    required this.tokensPath,
    this.voicesBinPath,
    this.lexiconPath,
    this.espeakDataDir,
  });
}
