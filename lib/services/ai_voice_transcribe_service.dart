import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'backend_gateway_service.dart';

class AiTranscriptionResult {
  final String text;
  final String language;
  final String model;

  const AiTranscriptionResult({
    required this.text,
    required this.language,
    required this.model,
  });
}

/// 7-Language + Manglish Speech-to-Text via CloudeX Cloudflare Workers AI
/// (`@cf/openai/whisper-large-v3-turbo` with `@cf/openai/whisper` fallback).
///
/// Works reliably on EVERY Android device (including Xiaomi/HyperOS/China ROMs
/// where Google SpeechRecognizer fails with `error_no_match` or `error_client`).
class AiVoiceTranscribeService {
  AiVoiceTranscribeService._();
  static final AiVoiceTranscribeService instance = AiVoiceTranscribeService._();

  Future<AiTranscriptionResult?> transcribeAudioFile(
    String filePath, {
    String language = 'auto',
  }) async {
    try {
      final file = File(filePath);
      if (!await file.exists()) return null;
      final bytes = await file.readAsBytes();
      if (bytes.length < 400 || bytes.length > 10 * 1024 * 1024) return null;

      final baseUrl = BackendGatewayService.instance.cloudflareWorkerUrl
          .trim()
          .replaceAll(RegExp(r'/+$'), '');
      if (baseUrl.isEmpty) return null;

      final res = await http
          .post(
            Uri.parse('$baseUrl/api/ai/transcribe'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'audioBase64': base64Encode(bytes),
              if (language.isNotEmpty && language != 'auto') 'language': language,
            }),
          )
          .timeout(const Duration(seconds: 25));

      if (res.statusCode != 200) return null;
      final decoded = jsonDecode(res.body);
      if (decoded is! Map || decoded['ok'] != true) return null;
      final text = (decoded['text'] ?? '').toString().trim();
      if (text.isEmpty) return null;

      return AiTranscriptionResult(
        text: text,
        language: (decoded['language'] ?? language).toString(),
        model: (decoded['model'] ?? 'whisper').toString(),
      );
    } catch (_) {
      return null;
    }
  }
}
