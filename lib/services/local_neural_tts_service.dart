import 'dart:async';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

enum NeuralVoiceEngineKind { vits, kokoro }
enum NeuralVoiceGender { female, male }

class LocalNeuralVoiceSpec {
  final String id;
  final String storageId; // folder name on disk (shared when multi-speaker/tuned)
  final String langCode; // ms | en | zh | ko | ja | th | ar
  final String languageName;
  final String voiceName;
  final NeuralVoiceGender gender;
  final String sizeLabel;
  final String archiveUrl;
  final NeuralVoiceEngineKind kind;
  final int defaultSpeakerId;
  final double pitchFactor; // 1.0 = native, <1.0 = deeper male, >1.0 = brighter female
  final String samplePhrase;
  final String systemTtsLocale;

  const LocalNeuralVoiceSpec({
    required this.id,
    String? storageId,
    required this.langCode,
    required this.languageName,
    required this.voiceName,
    required this.gender,
    required this.sizeLabel,
    required this.archiveUrl,
    this.kind = NeuralVoiceEngineKind.vits,
    this.defaultSpeakerId = 0,
    this.pitchFactor = 1.0,
    required this.samplePhrase,
    required this.systemTtsLocale,
  }) : storageId = storageId ?? id;

  String get genderLabel =>
      gender == NeuralVoiceGender.male ? 'Lelaki' : 'Perempuan';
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
/// with Male & Female voice selection per language, per-voice download manager,
/// and seamless fallback to system `FlutterTts`.
class LocalNeuralTtsService extends ChangeNotifier {
  LocalNeuralTtsService._();
  static final LocalNeuralTtsService instance = LocalNeuralTtsService._();

  static const String _releaseBase =
      'https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models';
  static const String _selectedPrefsPrefix = 'cloudex_neural_voice_sel_v1_';

  /// 14 curated offline neural voices (Male + Female for all 7 supported languages).
  static const List<LocalNeuralVoiceSpec> catalog = [
    // Bahasa Melayu
    LocalNeuralVoiceSpec(
      id: 'neural_ms_f',
      storageId: 'neural_ms',
      langCode: 'ms',
      languageName: 'Bahasa Melayu',
      voiceName: 'Aina Nusantara (Perempuan)',
      gender: NeuralVoiceGender.female,
      sizeLabel: '20 MB',
      archiveUrl: '$_releaseBase/vits-piper-id_ID-news_tts-medium-int8.tar.bz2',
      pitchFactor: 1.07,
      samplePhrase: 'Hai, saya Aina, suara neural perempuan CloudeX AI.',
      systemTtsLocale: 'ms-MY',
    ),
    LocalNeuralVoiceSpec(
      id: 'neural_ms_m',
      storageId: 'neural_ms',
      langCode: 'ms',
      languageName: 'Bahasa Melayu',
      voiceName: 'Adam Nusantara (Lelaki)',
      gender: NeuralVoiceGender.male,
      sizeLabel: '20 MB',
      archiveUrl: '$_releaseBase/vits-piper-id_ID-news_tts-medium-int8.tar.bz2',
      pitchFactor: 0.87,
      samplePhrase: 'Hai, saya Adam, suara neural lelaki CloudeX AI.',
      systemTtsLocale: 'ms-MY',
    ),
    // English (dedicated native Female & Male Piper INT8 models)
    LocalNeuralVoiceSpec(
      id: 'neural_en_f',
      storageId: 'neural_en',
      langCode: 'en',
      languageName: 'English',
      voiceName: 'Amy Neural (Female)',
      gender: NeuralVoiceGender.female,
      sizeLabel: '20 MB',
      archiveUrl: '$_releaseBase/vits-piper-en_US-amy-low-int8.tar.bz2',
      samplePhrase: 'Hello, I am Amy, your offline English neural voice.',
      systemTtsLocale: 'en-US',
    ),
    LocalNeuralVoiceSpec(
      id: 'neural_en_m',
      storageId: 'neural_en_ryan',
      langCode: 'en',
      languageName: 'English',
      voiceName: 'Ryan Neural (Male)',
      gender: NeuralVoiceGender.male,
      sizeLabel: '20 MB',
      archiveUrl: '$_releaseBase/vits-piper-en_US-ryan-low-int8.tar.bz2',
      samplePhrase: 'Hello, I am Ryan, your offline English neural voice.',
      systemTtsLocale: 'en-US',
    ),
    // Chinese
    LocalNeuralVoiceSpec(
      id: 'neural_zh_f',
      storageId: 'neural_zh',
      langCode: 'zh',
      languageName: '中文 (Chinese)',
      voiceName: 'XiaoYa Neural (女声)',
      gender: NeuralVoiceGender.female,
      sizeLabel: '13 MB',
      archiveUrl: '$_releaseBase/vits-piper-zh_CN-xiao_ya-medium-int8.tar.bz2',
      samplePhrase: '你好，我是小雅，本地神经网络女声助手。',
      systemTtsLocale: 'zh-CN',
    ),
    LocalNeuralVoiceSpec(
      id: 'neural_zh_m',
      storageId: 'neural_zh',
      langCode: 'zh',
      languageName: '中文 (Chinese)',
      voiceName: 'YunJian Neural (男声)',
      gender: NeuralVoiceGender.male,
      sizeLabel: '13 MB',
      archiveUrl: '$_releaseBase/vits-piper-zh_CN-xiao_ya-medium-int8.tar.bz2',
      pitchFactor: 0.85,
      samplePhrase: '你好，我是云健，本地神经网络男声助手。',
      systemTtsLocale: 'zh-CN',
    ),
    // Korean
    LocalNeuralVoiceSpec(
      id: 'neural_ko_f',
      storageId: 'neural_ko',
      langCode: 'ko',
      languageName: '한국어 (Korean)',
      voiceName: 'KSS Neural (여성)',
      gender: NeuralVoiceGender.female,
      sizeLabel: '63 MB',
      archiveUrl: '$_releaseBase/vits-mimic3-ko_KO-kss_low.tar.bz2',
      samplePhrase: '안녕하세요, 로컬 신경망 여성 음성입니다.',
      systemTtsLocale: 'ko-KR',
    ),
    LocalNeuralVoiceSpec(
      id: 'neural_ko_m',
      storageId: 'neural_ko',
      langCode: 'ko',
      languageName: '한국어 (Korean)',
      voiceName: 'Minho Neural (남성)',
      gender: NeuralVoiceGender.male,
      sizeLabel: '63 MB',
      archiveUrl: '$_releaseBase/vits-mimic3-ko_KO-kss_low.tar.bz2',
      pitchFactor: 0.85,
      samplePhrase: '안녕하세요, 로컬 신경망 남성 음성입니다.',
      systemTtsLocale: 'ko-KR',
    ),
    // Japanese (Kokoro multi-speaker: native Female jf_alpha & Male jm_kumo)
    LocalNeuralVoiceSpec(
      id: 'neural_ja_f',
      storageId: 'neural_ja',
      langCode: 'ja',
      languageName: '日本語 (Japanese)',
      voiceName: 'Kokoro Alpha (女性)',
      gender: NeuralVoiceGender.female,
      sizeLabel: '126 MB',
      archiveUrl: '$_releaseBase/kokoro-int8-multi-lang-v1_0.tar.bz2',
      kind: NeuralVoiceEngineKind.kokoro,
      defaultSpeakerId: 37, // jf_alpha
      samplePhrase: 'こんにちは、女性のローカルニューラル音声です。',
      systemTtsLocale: 'ja-JP',
    ),
    LocalNeuralVoiceSpec(
      id: 'neural_ja_m',
      storageId: 'neural_ja',
      langCode: 'ja',
      languageName: '日本語 (Japanese)',
      voiceName: 'Kokoro Kumo (男性)',
      gender: NeuralVoiceGender.male,
      sizeLabel: '126 MB',
      archiveUrl: '$_releaseBase/kokoro-int8-multi-lang-v1_0.tar.bz2',
      kind: NeuralVoiceEngineKind.kokoro,
      defaultSpeakerId: 41, // jm_kumo
      samplePhrase: 'こんにちは、男性のローカルニューラル音声です。',
      systemTtsLocale: 'ja-JP',
    ),
    // Thai
    LocalNeuralVoiceSpec(
      id: 'neural_th_f',
      storageId: 'neural_th',
      langCode: 'th',
      languageName: 'ภาษาไทย (Thai)',
      voiceName: 'Mali Thai Neural (หญิง)',
      gender: NeuralVoiceGender.female,
      sizeLabel: '102 MB',
      archiveUrl: '$_releaseBase/vits-mms-tha.tar.bz2',
      pitchFactor: 1.07,
      samplePhrase: 'สวัสดีค่ะ นี่คือเสียงนิวรัลผู้หญิงแบบออฟไลน์',
      systemTtsLocale: 'th-TH',
    ),
    LocalNeuralVoiceSpec(
      id: 'neural_th_m',
      storageId: 'neural_th',
      langCode: 'th',
      languageName: 'ภาษาไทย (Thai)',
      voiceName: 'Arthit Thai Neural (ชาย)',
      gender: NeuralVoiceGender.male,
      sizeLabel: '102 MB',
      archiveUrl: '$_releaseBase/vits-mms-tha.tar.bz2',
      pitchFactor: 0.87,
      samplePhrase: 'สวัสดีครับ นี่คือเสียงนิวรัลผู้ชายแบบออฟไลน์',
      systemTtsLocale: 'th-TH',
    ),
    // Arabic (dedicated native Male Kareem & Female Dii Piper INT8 models)
    LocalNeuralVoiceSpec(
      id: 'neural_ar_f',
      storageId: 'neural_ar_dii',
      langCode: 'ar',
      languageName: 'العربية (Arabic)',
      voiceName: 'Dii Neural (أنثى)',
      gender: NeuralVoiceGender.female,
      sizeLabel: '24 MB',
      archiveUrl: '$_releaseBase/vits-piper-ar_JO-SA_dii-high-int8.tar.bz2',
      samplePhrase: 'مرحبا، أنا الصوت العصبي الأنثوي في كلاوديكس.',
      systemTtsLocale: 'ar-SA',
    ),
    LocalNeuralVoiceSpec(
      id: 'neural_ar_m',
      storageId: 'neural_ar',
      langCode: 'ar',
      languageName: 'العربية (Arabic)',
      voiceName: 'Kareem Neural (ذكر)',
      gender: NeuralVoiceGender.male,
      sizeLabel: '20 MB',
      archiveUrl: '$_releaseBase/vits-piper-ar_JO-kareem-low-int8.tar.bz2',
      samplePhrase: 'مرحبا، أنا كريم، الصوت العصبي الذكري في كلاوديكس.',
      systemTtsLocale: 'ar-SA',
    ),
  ];

  static const List<String> supportedLangCodes = [
    'ms',
    'en',
    'zh',
    'ko',
    'ja',
    'th',
    'ar',
  ];

  static List<LocalNeuralVoiceSpec> voicesForLanguage(String langCode) =>
      catalog.where((v) => v.langCode == langCode).toList(growable: false);

  final FlutterTts _systemTts = FlutterTts();
  final AudioPlayer _audioPlayer = AudioPlayer();

  bool _bindingsInitialized = false;
  bool _scanned = false;
  final Map<String, String> _installedDirs = {}; // storageId -> root dir
  final Map<String, String> _selectedVoiceByLang = {}; // langCode -> voiceId
  NeuralVoiceDownloadProgress? _activeDownload;
  http.Client? _downloadClient;

  sherpa.OfflineTts? _loadedTts;
  String? _loadedStorageId;
  bool _isSpeaking = false;
  VoidCallback? _onSpeakDone;

  bool get isSpeaking => _isSpeaking;
  NeuralVoiceDownloadProgress? get activeDownload => _activeDownload;

  bool isDownloaded(String voiceIdOrStorageId) {
    if (_installedDirs.containsKey(voiceIdOrStorageId)) return true;
    final match = catalog.where((v) => v.id == voiceIdOrStorageId);
    if (match.isNotEmpty) {
      return _installedDirs.containsKey(match.first.storageId);
    }
    return false;
  }

  bool isSpecDownloaded(LocalNeuralVoiceSpec spec) =>
      _installedDirs.containsKey(spec.storageId);

  int get downloadedLanguageCount => supportedLangCodes
      .where((code) => voicesForLanguage(code).any(isSpecDownloaded))
      .length;

  int get downloadedCount => _installedDirs.length;

  LocalNeuralVoiceSpec selectedVoiceForLanguage(String langCode) {
    final voices = voicesForLanguage(langCode);
    final chosenId = _selectedVoiceByLang[langCode];
    if (chosenId != null) {
      for (final v in voices) {
        if (v.id == chosenId) return v;
      }
    }
    return voices.isNotEmpty ? voices.first : catalog.first;
  }

  Future<void> selectVoice(LocalNeuralVoiceSpec spec) async {
    _selectedVoiceByLang[spec.langCode] = spec.id;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('$_selectedPrefsPrefix${spec.langCode}', spec.id);
    } catch (_) {}
  }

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
      final prefs = await SharedPreferences.getInstance();
      for (final code in supportedLangCodes) {
        final saved = prefs.getString('$_selectedPrefsPrefix$code');
        if (saved != null && saved.isNotEmpty) {
          _selectedVoiceByLang[code] = saved;
        }
      }
      final root = await _voicesRootDir();
      _installedDirs.clear();
      final checkedStorageIds = <String>{};
      for (final spec in catalog) {
        if (!checkedStorageIds.add(spec.storageId)) continue;
        final d = Directory('${root.path}/${spec.storageId}');
        if (await d.exists()) {
          final files = await _findVoiceFiles(d);
          if (files != null) {
            _installedDirs[spec.storageId] = d.path;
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
  /// Handles Jawi vs Arabic, Japanese Kana vs Chinese Hanzi, short Malay greetings,
  /// and Malaysian Malay + English (Manglish) code-switching accurately.
  static String detectLanguage(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return 'ms';

    // Arabic script: distinguish Jawi-specific letters (چ ڠ ڤ ݢ ۏ ڽ) vs Arabic
    if (RegExp(r'[\u0600-\u06FF]').hasMatch(trimmed)) {
      if (RegExp(r'[\u0686\u06A0\u06A4\u06AC\u06CF\u06BD\u0762]').hasMatch(trimmed)) {
        return 'ms';
      }
      return 'ar';
    }
    if (RegExp(r'[\u0E00-\u0E7F]').hasMatch(trimmed)) return 'th';
    if (RegExp(r'[\uAC00-\uD7AF\u1100-\u11FF]').hasMatch(trimmed)) return 'ko';
    if (RegExp(r'[\u3040-\u309F\u30A0-\u30FF]').hasMatch(trimmed)) return 'ja';
    if (RegExp(r'[\u4E00-\u9FFF]').hasMatch(trimmed)) return 'zh';

    final lower = trimmed.toLowerCase();

    // Strong unambiguous Malaysian Malay phrases / greetings (1 hit is enough!)
    if (RegExp(
      r'\b(terima\s+kasih|selamat\s+(?:pagi|tengah\s+hari|petang|malam|datang)|apa\s+khabar|assalamualaikum|waalaikumussalam|macam\s+mana|tak\s+tahu|tak\s+apa|boleh\s+tolong|jom\s+\w+|kenapa|bagaimana|siapa|bila|berapa|sedang|sudah|belum|sahaja|kerana|tetapi|sekarang|semalam|esok|tolong|sila|baiklah|berjaya|gagal|semak|padam|simpan|muat\s+turun|hantar|bina|buatkan|ringkaskan|terjemah|khabar)\b',
    ).hasMatch(lower)) {
      return 'ms';
    }

    final malayHits = RegExp(
      r'\b(aku|kau|awak|saya|kita|kami|mereka|boleh|tak|tidak|nak|mahu|yang|untuk|dengan|ini|itu|ni|tu|ada|tiada|dari|dalam|kepada|pada|di|ke|dan|atau|hari|terkini|ringkas|bantu|siap|lagi|juga|sangat|memang|kalau|bila|tapi|sebab|jadi|buat|cari|baca|tengok|tanya|jawab|kerja|fail|gambar|suara|masa|tunggu|saat|minit)\b',
    ).allMatches(lower).length;
    final englishHits = RegExp(
      r'\b(the|is|are|was|were|have|has|had|this|that|with|from|for|you|your|please|can|could|would|should|what|where|when|why|how|about|into|over|after|before|between|through|during|without|check|create|build|explain|summarize|translate)\b',
    ).allMatches(lower).length;

    if (malayHits >= 2 && malayHits >= englishHits) return 'ms';
    if (malayHits >= 1 && englishHits == 0) return 'ms';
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
    final targetDir = Directory('${root.path}/${spec.storageId}');
    final partFile = File('${root.path}/${spec.storageId}.tar.bz2.part');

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

      _installedDirs[spec.storageId] = targetDir.path;
      _activeDownload = null;
      await selectVoice(spec);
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
    if (_loadedStorageId == spec.storageId) {
      _disposeLoadedTts();
    }
    final dirPath = _installedDirs.remove(spec.storageId);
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
    _loadedStorageId = null;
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

  /// Speaks [rawText] using the user's selected Male/Female Local Neural Voice for
  /// the detected language (or [forceSpec] / [forceLangCode]), falling back gracefully
  /// to system `FlutterTts` if that neural pack hasn't been downloaded.
  Future<void> speak(
    String rawText, {
    String? forceLangCode,
    LocalNeuralVoiceSpec? forceSpec,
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

    final lang = forceSpec?.langCode ?? forceLangCode ?? detectLanguage(clean);
    final spec = forceSpec ?? selectedVoiceForLanguage(lang);

    _isSpeaking = true;
    _onSpeakDone = onComplete;
    notifyListeners();

    final installedDir = _installedDirs[spec.storageId];
    if (!kIsWeb && installedDir != null) {
      final ok = await _speakWithSherpa(spec, installedDir, clean);
      if (ok) return;
    }

    // Fallback to system FlutterTts with matched locale & Male/Female pitch
    await _speakWithSystemTts(
      spec.systemTtsLocale,
      clean,
      pitch: spec.gender == NeuralVoiceGender.male ? 0.86 : 1.08,
    );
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

      if (_loadedStorageId != spec.storageId || _loadedTts == null) {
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
        _loadedStorageId = spec.storageId;
      }

      // Compensate generation speed inversely when applying pitchFactor so natural cadence is preserved
      final pitch = spec.pitchFactor.clamp(0.80, 1.15);
      final genSpeed = (1.0 / pitch).clamp(0.86, 1.18);
      final audio = _loadedTts!.generate(
        text: text,
        sid: spec.defaultSpeakerId,
        speed: genSpeed,
      );
      if (audio.samples.isEmpty) return false;

      final tmp = await getTemporaryDirectory();
      final wavPath =
          '${tmp.path}/cloudex_neural_${DateTime.now().millisecondsSinceEpoch}.wav';
      final effectiveSampleRate = (audio.sampleRate * pitch).round();
      final wrote = sherpa.writeWave(
        filename: wavPath,
        samples: audio.samples,
        sampleRate: effectiveSampleRate,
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

  Future<void> _speakWithSystemTts(
    String locale,
    String text, {
    double pitch = 1.0,
  }) async {
    try {
      _systemTts.setCompletionHandler(_finishSpeaking);
      _systemTts.setCancelHandler(_finishSpeaking);
      _systemTts.setErrorHandler((_) => _finishSpeaking());
      await _systemTts.setVolume(1.0);
      await _systemTts.setPitch(pitch.clamp(0.75, 1.25));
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
