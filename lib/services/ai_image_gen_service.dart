import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'ai_web_search_service.dart';
import 'backend_gateway_service.dart';

class AiGeneratedImageResult {
  final String prompt;
  final String localPath;
  final String model;
  final AiRichMediaCard card;

  const AiGeneratedImageResult({
    required this.prompt,
    required this.localPath,
    required this.model,
    required this.card,
  });
}

/// Text-to-Image generator for CloudeX AI Chat backed by Cloudflare Workers AI
/// (`POST /api/ai/image-gen` -> Flux-1 Schnell / SDXL) with local file caching
/// so generated images render instantly and can be saved to Cloud Storage.
class AiImageGenService {
  AiImageGenService._();
  static final AiImageGenService instance = AiImageGenService._();

  static final RegExp _drawRegex = RegExp(
    r'^(?:tolong\s+|boleh\s+|sila\s+)?(?:lukis(?:kan)?|jana\s+gambar|buat\s+gambar|cipta\s+gambar|generate\s+(?:an?\s+)?image|draw|create\s+(?:an?\s+)?image|imagine)\s+(?:gambar\s+|of\s+|tentang\s+)?(.+)',
    caseSensitive: false,
  );

  /// Extracts the image prompt if the user is asking AI to draw/generate an image.
  static String? extractImagePrompt(String userPrompt) {
    final m = _drawRegex.firstMatch(userPrompt.trim());
    if (m == null) return null;
    final p = (m.group(1) ?? '').trim();
    return p.length >= 3 ? p : null;
  }

  Future<AiGeneratedImageResult?> generateImage(String prompt) async {
    try {
      final baseUrl = BackendGatewayService.instance.cloudflareWorkerUrl
          .replaceAll(RegExp(r'/+$'), '');
      final res = await http
          .post(
            Uri.parse('$baseUrl/api/ai/image-gen'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({'prompt': prompt}),
          )
          .timeout(const Duration(seconds: 28));
      if (res.statusCode != 200) return null;
      final decoded = jsonDecode(res.body);
      if (decoded is! Map || decoded['ok'] != true) return null;
      final b64 = (decoded['imageBase64'] ?? '').toString().trim();
      if (b64.isEmpty) return null;
      final model = (decoded['model'] ?? 'flux-1-schnell').toString();

      final bytes = base64Decode(b64);
      final dir = await getTemporaryDirectory();
      final outDir = Directory('${dir.path}/cloudex_ai_images');
      if (!outDir.existsSync()) outDir.createSync(recursive: true);
      final ts = DateTime.now().millisecondsSinceEpoch;
      final file = File('${outDir.path}/cx_ai_$ts.png');
      await file.writeAsBytes(bytes, flush: true);

      return AiGeneratedImageResult(
        prompt: prompt,
        localPath: file.path,
        model: model,
        card: AiRichMediaCard(
          type: 'photo',
          title: prompt.length > 64 ? '${prompt.substring(0, 64)}...' : prompt,
          subtitle: 'AI Image · $model',
          url: 'file://${file.path}',
          thumbnailUrl: 'file://${file.path}',
          fileId: file.path,
        ),
      );
    } catch (_) {
      return null;
    }
  }
}
