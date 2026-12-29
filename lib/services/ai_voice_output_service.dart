import 'dart:async';

import 'package:flutter_tts/flutter_tts.dart';

/// Reads assistant answers with the device's installed speech engine.
/// Text stays on-device. Prosody comes from punctuation and paragraph breaks;
/// the platform voice itself controls how expressive the result can sound.
class AiVoiceOutputService {
  AiVoiceOutputService._();
  static final AiVoiceOutputService instance = AiVoiceOutputService._();

  final FlutterTts _tts = FlutterTts();
  Future<void>? _configuration;
  bool _isSpeaking = false;
  bool get isSpeaking => _isSpeaking;

  static final RegExp _malayMarkers = RegExp(
    r'\b(saya|aku|awak|kamu|yang|dan|untuk|dengan|kerana|sebab|boleh|tidak|tak|ini|itu|juga|akan|daripada|pada|sudah|belum|mereka|kita)\b',
    caseSensitive: false,
  );

  Future<void> _configure(String text, String? requestedLanguage) async {
    _configuration ??= () async {
      await _tts.awaitSpeakCompletion(true);
      await _tts.setVolume(1.0);
      await _tts.setPitch(1.0);
      await _tts.setSpeechRate(0.94);
    }();
    await _configuration;

    final wanted = requestedLanguage?.trim().isNotEmpty == true
        ? requestedLanguage!.trim().toLowerCase().split(RegExp(r'[-_]')).first
        : (_malayMarkers.hasMatch(text) ? 'ms' : 'en');
    final dynamic rawLanguages = await _tts.getLanguages;
    final languages = rawLanguages is Iterable
        ? rawLanguages.map((value) => value.toString()).toList()
        : <String>[];
    String? selected;
    for (final language in languages) {
      final normalized = language.toLowerCase().replaceAll('_', '-');
      if (normalized == wanted || normalized.startsWith('$wanted-')) {
        selected = language;
        if (normalized == (wanted == 'ms' ? 'ms-my' : 'en-us')) break;
      }
    }
    selected ??= languages.cast<String?>().firstWhere(
          (language) => language?.toLowerCase().startsWith('en') == true,
          orElse: () => languages.isEmpty ? null : languages.first,
        );
    if (selected != null) {
      await _tts.setLanguage(selected);
    }
  }

  String _cleanForSpeech(String text) {
    var clean = text
        .replaceAll(RegExp(r'```[\s\S]*?```'), ' ')
        .replaceAllMapped(
            RegExp(r'!\[([^\]]*)\]\([^)]+\)'),
            (match) =>
                match.group(1)?.isNotEmpty == true ? match.group(1)! : ' ')
        .replaceAllMapped(
            RegExp(r'\[([^\]]+)\]\([^)]+\)'), (match) => match.group(1) ?? ' ')
        .replaceAll(RegExp(r'[`*_~#>]'), '')
        .replaceAll(RegExp(r'^\s*(?:[-+*]|\d+[.)])\s+', multiLine: true), '')
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n');
    return clean
        .split(RegExp(r'\n{2,}'))
        .map((paragraph) => paragraph.replaceAll(RegExp(r'\s+'), ' ').trim())
        .where((paragraph) => paragraph.isNotEmpty)
        .join('\n\n');
  }

  List<String> _chunks(String paragraph) {
    const maxLength = 2200;
    if (paragraph.length <= maxLength) return [paragraph];
    final sentences = paragraph.split(RegExp(r'(?<=[.!?。！？])\s+'));
    final chunks = <String>[];
    var current = StringBuffer();
    for (final sentence in sentences) {
      if (current.length > 0 &&
          current.length + sentence.length + 1 > maxLength) {
        chunks.add(current.toString().trim());
        current = StringBuffer();
      }
      if (current.length > 0) current.write(' ');
      current.write(sentence);
    }
    if (current.length > 0) chunks.add(current.toString().trim());
    return chunks;
  }

  Future<void> speak(String text, {String? language}) async {
    final clean = _cleanForSpeech(text);
    if (clean.isEmpty) return;
    await stop();
    await _configure(clean, language);
    _isSpeaking = true;
    try {
      final paragraphs = clean.split('\n\n');
      for (var index = 0; index < paragraphs.length; index++) {
        for (final chunk in _chunks(paragraphs[index])) {
          await _tts.speak(chunk);
        }
        if (index < paragraphs.length - 1) {
          await Future<void>.delayed(const Duration(milliseconds: 260));
        }
      }
    } finally {
      _isSpeaking = false;
    }
  }

  Future<void> stop() async {
    _isSpeaking = false;
    await _tts.stop();
  }
}
