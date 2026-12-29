import 'dart:convert';
import 'dart:typed_data';
import 'package:cloudex/screens/ai_vision_admin_screen.dart';
import 'package:cloudex/services/ai_vision_service.dart';
import 'package:cloudex/widgets/ai_ask_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  http.Response utf8Json(Object data, [int status = 200]) => http.Response(
        jsonEncode(data),
        status,
        headers: const {'content-type': 'application/json; charset=utf-8'},
      );

  MockClient buildMockVisionClient() {
    return MockClient((req) async {
      final path = req.url.path;
      if (req.method == 'GET' && path == '/api/ai/vision/models') {
        return utf8Json({
          'ok': true,
          'models': [
            {
              'model_id': '@cf/meta/llama-3.2-11b-vision-instruct',
              'display_name': 'Llama 3.2 11B Vision Instruct',
              'supports_multi_image': 0,
              'max_images': 1,
              'free_tier_eligible': 1,
              'verified': 1,
            },
            {
              'model_id': '@cf/meta/llama-4-scout-17b-16e-instruct',
              'display_name': 'Llama 4 Scout 17B Multimodal',
              'supports_multi_image': 1,
              'max_images': 4,
              'free_tier_eligible': 1,
              'verified': 1,
            },
          ],
        });
      }

      if (req.method == 'GET' &&
          (path == '/api/ai/vision/usage' || path == '/api/ai/vision/status')) {
        return utf8Json({
          'ok': true,
          'workerAiAvailable': true,
          'dailyNeuronsUsed': 720,
          'settings': {
            'selectedModel': '@cf/meta/llama-3.2-11b-vision-instruct',
            'defaultProfile': 'BALANCED',
            'maxUploadBytes': 6291456,
            'maxDimensionPx': 2048,
            'dailyNeuronLimit': 10000,
            'fallbackEnabled': false,
            'fallbackConsent': false,
            'fallbackEndpoint': '',
          },
          'stats': {
            'totalRequests': 5,
            'successfulRequests': 4,
            'failedRequests': 1,
            'cacheHits': 2,
            'avgProcessingMs': 410,
            'totalImagesProcessed': 6,
            'queuedCount': 0,
          },
          'history': [
            {
              'id': 'vis_1',
              'mode': 'ocr',
              'prompt': 'Read circuit text',
              'provider': 'cloudflare_workers_ai',
              'model_id': '@cf/meta/llama-3.2-11b-vision-instruct',
              'profile': 'HIGH_DETAIL',
              'image_count': 1,
              'neurons_consumed': 420,
              'processing_ms': 490,
              'cached': 0,
              'status': 'completed',
              'result_text': 'R1 = 10k Ohm, VCC = 5V',
              'created_at': 1700000000000,
            },
          ],
        });
      }

      if (req.method == 'POST' && path == '/api/ai/vision/analyze') {
        return utf8Json({
          'ok': true,
          'id': 'vis_new',
          'cached': false,
          'provider': 'cloudflare_workers_ai',
          'modelId': '@cf/meta/llama-3.2-11b-vision-instruct',
          'profile': 'BALANCED',
          'estimatedNeurons': 240,
          'neuronsConsumed': 240,
          'processingMs': 380,
          'resultText': 'This is an Arduino Uno wired with a 220-ohm resistor and LED.',
        });
      }

      if (req.method == 'POST' && path == '/api/ai/vision/ocr') {
        return utf8Json({
          'ok': true,
          'id': 'vis_ocr_1',
          'cached': false,
          'provider': 'cloudflare_workers_ai',
          'modelId': '@cf/meta/llama-3.2-11b-vision-instruct',
          'profile': 'HIGH_DETAIL',
          'neuronsConsumed': 420,
          'processingMs': 510,
          'resultText': 'E = mc^2',
          'structured': {'ocrText': 'E = mc^2', 'hasMath': true},
        });
      }

      if (req.method == 'POST' && path == '/api/ai/vision/compare') {
        return utf8Json({
          'ok': true,
          'id': 'vis_cmp_1',
          'cached': false,
          'provider': 'cloudflare_workers_ai',
          'modelId': '@cf/meta/llama-4-scout-17b-16e-instruct',
          'profile': 'BALANCED',
          'neuronsConsumed': 480,
          'processingMs': 610,
          'resultText': 'Image 1 has a red LED; Image 2 replaced it with a buzzer.',
        });
      }

      if (req.method == 'DELETE' && path == '/api/ai/vision/history/vis_1') {
        return utf8Json({'ok': true, 'deletedId': 'vis_1'});
      }

      return utf8Json({'ok': false, 'error': 'Unhandled route'}, 404);
    });
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('Magic-bytes MIME validation & Neuron estimator behave accurately', () {
    final jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0, 0, 0, 0, 0, 0, 0, 0]);
    final png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0]);
    final webp = Uint8List.fromList([0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0, 0x57, 0x45, 0x42, 0x50]);
    final gif = Uint8List.fromList([0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 0, 0, 0, 0, 0, 0]);
    final heic = Uint8List.fromList([0, 0, 0, 24, 0x66, 0x74, 0x79, 0x70, 0x68, 0x65, 0x69, 0x63]);
    final garbage = Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]);

    expect(AiVisionService.detectImageMimeFromBytes(jpeg), 'image/jpeg');
    expect(AiVisionService.detectImageMimeFromBytes(png), 'image/png');
    expect(AiVisionService.detectImageMimeFromBytes(webp), 'image/webp');
    expect(AiVisionService.detectImageMimeFromBytes(gif), 'image/gif');
    expect(AiVisionService.detectImageMimeFromBytes(heic), 'image/heic');
    expect(AiVisionService.detectImageMimeFromBytes(garbage), isNull);

    expect(
      AiVisionService.estimateNeurons(profile: VisionProfile.fast, imageCount: 1),
      140,
    );
    expect(
      AiVisionService.estimateNeurons(profile: VisionProfile.balanced, imageCount: 2),
      480,
    );
    expect(
      AiVisionService.estimateNeurons(profile: VisionProfile.highDetail, imageCount: 1),
      420,
    );
  });

  test('AiVisionService analyze, compare, ocr & deleteHistoryItem work end-to-end', () async {
    final service = AiVisionService(client: buildMockVisionClient());
    await service.refreshStatusAndModels();

    expect(service.errorMessage, isNull);
    expect(service.models.length, 2);
    expect(service.dailyNeuronsUsed, 720);
    expect(service.history.length, 1);

    final pngBytes = Uint8List.fromList([
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0, 1, 2, 3, 4
    ]);
    final img1 = await service.processImageBytes(bytes: pngBytes, filename: 'circuit.png');
    final img2 = await service.processImageBytes(bytes: pngBytes, filename: 'circuit2.png');

    final analyzeRes = await service.analyze(
      images: [img1],
      prompt: 'Explain this circuit.',
      profile: VisionProfile.balanced,
    );
    expect(analyzeRes.resultText, contains('Arduino Uno'));
    expect(analyzeRes.neuronsConsumed, 240);

    final ocrRes = await service.runOcr(images: [img1]);
    expect(ocrRes.structured['hasMath'], true);
    expect(ocrRes.resultText, 'E = mc^2');

    final cmpRes = await service.compare(
      images: [img1, img2],
      prompt: 'Compare these circuits',
    );
    expect(cmpRes.resultText, contains('buzzer'));

    await service.deleteHistoryItem('vis_1');
    expect(service.history, isEmpty);
  });

  testWidgets('AiVisionAdminScreen and AiAskDialog Vision UI render cleanly in Dark & Light modes',
      (tester) async {
    final service = AiVisionService(client: buildMockVisionClient());

    await tester.binding.setSurfaceSize(const Size(1280, 800));
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: AiVisionAdminScreen(service: service),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('AI Vision Management'), findsOneWidget);
    expect(find.text('Daily Free Neurons Consumption'), findsOneWidget);
    expect(find.text('Save AI Vision Settings'), findsOneWidget);

    await tester.binding.setSurfaceSize(const Size(390, 844));
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.light(),
        home: Scaffold(body: AiAskDialog(visionService: service)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('CloudeX AI Vision'), findsOneWidget);
    expect(find.text('Read Text (OCR)'), findsOneWidget);
  });
}
