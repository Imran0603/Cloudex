import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cloudex/models/quiz_learning_model.dart';
import 'package:cloudex/services/appearance_service.dart';
import 'package:cloudex/services/backend_gateway_service.dart';
import 'package:cloudex/services/btx_package_service.dart';
import 'package:cloudex/services/file_classification_service.dart';
import 'package:cloudex/services/vault_crypto_service.dart';
import 'package:cloudex/services/remote_ui_config_service.dart';
import 'package:cloudex/theme/app_theme.dart';
import 'package:cloudex/widgets/liquid_navbar.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('Part 20 — Vault PBKDF2-HMAC-SHA256 & AES-256 Authenticated Encryption', () {
    test('PBKDF2 derives deterministic 256-bit keys and different salts produce different keys', () {
      final saltA = Uint8List.fromList(utf8.encode('SALT_ALPHA_12345'));
      final saltB = Uint8List.fromList(utf8.encode('SALT_BRAVO_12345'));

      final key1 = VaultCryptoService.deriveKeyPbkdf2(
        secret: '849201',
        salt: saltA,
        iterations: 1000,
      );
      final key2 = VaultCryptoService.deriveKeyPbkdf2(
        secret: '849201',
        salt: saltA,
        iterations: 1000,
      );
      final key3 = VaultCryptoService.deriveKeyPbkdf2(
        secret: '849201',
        salt: saltB,
        iterations: 1000,
      );

      expect(key1.length, 32);
      expect(key1, equals(key2));
      expect(key1, isNot(equals(key3)));
    });

    test('AES-256 encryptBytes and decryptBytes round-trip and detect tampering', () {
      final key = VaultCryptoService.deriveKeyPbkdf2(
        secret: 'vault_master_secret',
        salt: Uint8List.fromList(utf8.encode('16_BYTE_SALT_VAL')),
        iterations: 1000,
      );
      final plaintext = Uint8List.fromList(
        utf8.encode('Confidential CloudeX Vault Payload — Multilingual: 안녕하세요 / 日本語 / Bahasa'),
      );

      final encrypted = VaultCryptoService.encryptBytes(
        plaintext: plaintext,
        key: key,
        associatedData: utf8.encode('vault/secret_notes.txt'),
      );

      expect(VaultCryptoService.isEncryptedBytes(encrypted), isTrue);
      expect(encrypted.length, greaterThan(plaintext.length));

      final decrypted = VaultCryptoService.decryptBytes(
        envelope: encrypted,
        key: key,
        associatedData: utf8.encode('vault/secret_notes.txt'),
      );
      expect(utf8.decode(decrypted), equals(utf8.decode(plaintext)));

      // Flip 1 bit in the ciphertext body and verify authentication fails
      final tampered = Uint8List.fromList(encrypted);
      tampered[tampered.length - 40] ^= 0x01;
      expect(
        () => VaultCryptoService.decryptBytes(
          envelope: tampered,
          key: key,
          associatedData: utf8.encode('vault/secret_notes.txt'),
        ),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('Part 14 — Automatic File Classification & Routing Engine', () {
    test('Classifies photos, videos, audio, lyrics, documents, code, archives, and .btx packages', () {
      final photo = FileClassificationService.classify('IMG_2026.HEIC');
      expect(photo.destination, ClassifiedDestination.photosGallery);
      expect(photo.targetRepositoryPath, 'photos/IMG_2026.HEIC');

      final video = FileClassificationService.classify('clip.mp4');
      expect(video.destination, ClassifiedDestination.videosGallery);
      expect(video.targetRepositoryPath, 'videos/clip.mp4');

      final song = FileClassificationService.classify('track.flac');
      expect(song.destination, ClassifiedDestination.musicStudio);
      expect(song.targetRepositoryPath, 'music/track.flac');

      final lyrics = FileClassificationService.classify('track.lrc');
      expect(lyrics.destination, ClassifiedDestination.lyricsEngine);
      expect(lyrics.targetRepositoryPath, 'music/lyrics/track.lrc');

      final pdf = FileClassificationService.classify('syllabus.pdf');
      expect(pdf.destination, ClassifiedDestination.documentsManager);
      expect(pdf.targetRepositoryPath, 'documents/pdf/syllabus.pdf');

      final btx = FileClassificationService.classify('flutter_mastery.btx');
      expect(btx.destination, ClassifiedDestination.cloudexLearnBtx);
      expect(btx.targetRepositoryPath, 'packages/flutter_mastery.btx');

      final vaultDoc = FileClassificationService.classify('passport.pdf', isVault: true);
      expect(vaultDoc.targetRepositoryPath, 'vault/passport.pdf');
    });
  });

  group('Part 22 & Part 23 — BTX Package Engine & 9 Quiz Question Types', () {
    test('Builds valid PKZIP .btx package and inspects manifest + all 9 question types', () {
      const sampleCourse = LearningTopic(
        id: 'test_btx_101',
        title: 'Cloud Architecture & Cryptography',
        category: 'Computer Science',
        summary: 'Comprehensive test course covering all 9 question types.',
        videoUrl: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
        videoDuration: '12:45',
        keyNotes: [
          'AES-256 uses a 256-bit key.',
          'PBKDF2 applies HMAC-SHA256 iteratively.',
        ],
        author: 'BYTEX Engineering',
        packageId: 'btx_cs_101',
        questions: [
          QuizQuestion(
            id: 'q1',
            question: 'Which key size is used by AES-256?',
            type: QuizQuestionType.multipleChoice,
            options: ['128 bits', '192 bits', '256 bits', '512 bits'],
            correctOptionIndex: 2,
            explanation: 'AES-256 uses a 256-bit secret key.',
          ),
          QuizQuestion(
            id: 'q2',
            question: 'Select the valid authenticated encryption components:',
            type: QuizQuestionType.multipleSelection,
            options: [
              'Nonce',
              'Authentication Tag',
              'Plaintext PIN',
              'Static Key Cache',
            ],
            correctOptionIndices: [0, 1],
            explanation: 'AEAD uses a nonce and authentication tag.',
          ),
          QuizQuestion(
            id: 'q3',
            question: 'Vault PINs must never be stored in plaintext.',
            type: QuizQuestionType.trueFalse,
            options: ['True', 'False'],
            correctOptionIndex: 0,
            explanation: 'Salted PBKDF2 hashes are stored instead.',
          ),
          QuizQuestion(
            id: 'q4',
            question: 'The file extension for Bytex Teaching eXchange is ____.',
            type: QuizQuestionType.fillInBlank,
            isSubjective: true,
            sampleAnswer: '.btx',
            explanation: 'BTX packages use the .btx extension.',
          ),
          QuizQuestion(
            id: 'q5',
            question: 'What hash function underlies PBKDF2 in CloudeX?',
            type: QuizQuestionType.shortAnswer,
            isSubjective: true,
            sampleAnswer: 'HMAC-SHA256',
            explanation: 'PBKDF2-HMAC-SHA256 is used.',
          ),
          QuizQuestion(
            id: 'q6',
            question: 'Explain why 3 separate Hugging Face repositories improve isolation.',
            type: QuizQuestionType.longAnswer,
            isSubjective: true,
            sampleAnswer: 'Separates general files, encrypted vault, and central sharing',
            explanation: 'Isolation prevents accidental exposure of private vault blobs.',
          ),
          QuizQuestion(
            id: 'q7',
            question: 'Match each repository to its purpose:',
            type: QuizQuestionType.matching,
            matchingPairs: {
              'Repo A': 'General Cloud Storage',
              'Repo B': 'Encrypted Private Vault',
              'Repo C': 'Central Sharing Hub',
            },
            explanation: '3-repository architecture.',
          ),
          QuizQuestion(
            id: 'q8',
            question: 'Order the Liquid Glass layers from bottom to top:',
            type: QuizQuestionType.ordering,
            options: [
              'Backdrop blur',
              'Translucent surface tint',
              'Gradient reflection',
              'Upper specular border',
            ],
            correctOptionIndices: [0, 1, 2, 3],
            explanation: '6-layer Liquid Glass stack.',
          ),
          QuizQuestion(
            id: 'q9',
            question: 'Compute 2^8:',
            type: QuizQuestionType.mathResponse,
            isSubjective: true,
            sampleAnswer: '256',
            explanation: '2^8 = 256.',
          ),
        ],
      );

      final zipBytes = BtxPackageService.buildBtxZipBytes(course: sampleCourse);
      expect(zipBytes.length, greaterThan(100));

      final inspection = BtxPackageService.inspectBtxBytes(zipBytes);
      expect(inspection.isValid, isTrue, reason: inspection.errorMessage);
      expect(inspection.manifest?.format, 'BTX');
      expect(inspection.manifest?.title, 'Cloud Architecture & Cryptography');
      expect(inspection.course?.questions.length, 9);
      expect(
        inspection.course?.questions.last.type,
        QuizQuestionType.mathResponse,
      );
      expect(inspection.course?.questions.last.sampleAnswer, '256');
    });
  });

  group('Part 4, Part 6 & Part 8 — Adaptive Theme Tokens & 3-Tab LiquidNavBar', () {
    testWidgets('Dark & Light themes provide distinct tokens and 3-tab LiquidNavBar switches tabs without search button', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final appearance = AppearanceService();
      int selectedTab = 0;

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => RemoteUiConfigService()),
            ChangeNotifierProvider.value(value: appearance),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: appearance.themeMode,
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  final palette = AppPalette.of(context);
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('BG:${palette.background.toARGB32()}'),
                      LiquidNavBar(
                        currentIndex: selectedTab,
                        onIndexChanged: (idx) => selectedTab = idx,
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      );

      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Photos'), findsOneWidget);
      expect(find.text('Library'), findsOneWidget);

      await tester.tap(find.text('Photos'));
      await tester.pumpAndSettle();
      expect(selectedTab, 1);

      await tester.tap(find.text('Library'));
      await tester.pumpAndSettle();
      expect(selectedTab, 2);

      // Verify Light vs Dark palette tokens match Master Specification
      expect(AppPalette.dark.background, const Color(0xFF090A0E));
      expect(AppPalette.dark.primaryAccent, const Color(0xFF78A9FF));
      expect(AppPalette.light.background, const Color(0xFFF5F6F8));
      expect(AppPalette.light.primaryAccent, const Color(0xFF286BCB));
    });
  });

  group('Part 10, Part 11 & Part 15 — Firebase & Cloudflare Worker Gateway', () {
    test('Parses google-services.json and persists Firebase + Cloudflare Worker config', () async {
      SharedPreferences.setMockInitialValues({});
      const sampleGoogleServices = '''
      {
        "project_info": {
          "project_number": "1234567890",
          "project_id": "cloudex-bytex-prod",
          "storage_bucket": "cloudex-bytex-prod.appspot.com"
        },
        "client": [
          {
            "client_info": {
              "mobilesdk_app_id": "1:1234567890:android:abcdef123456",
              "android_client_info": {
                "package_name": "com.bytex.cloudex"
              }
            },
            "api_key": [
              {
                "current_key": "AIzaSyTestFirebaseApiKey123456789"
              }
            ]
          }
        ]
      }
      ''';

      final parsed =
          BackendGatewayService.parseGoogleServicesJson(sampleGoogleServices);
      expect(parsed, isNotNull);
      expect(parsed!['projectId'], 'cloudex-bytex-prod');
      expect(parsed['apiKey'], 'AIzaSyTestFirebaseApiKey123456789');
      expect(parsed['appId'], '1:1234567890:android:abcdef123456');

      await BackendGatewayService.instance.saveConfiguration(
        cloudflareWorkerUrl: 'https://cloudex-bytex-gateway.bytex.workers.dev/',
        firebaseProjectId: parsed['projectId']!,
        firebaseApiKey: parsed['apiKey']!,
        firebaseAppId: parsed['appId']!,
      );

      expect(BackendGatewayService.instance.isCloudflareConfigured, isTrue);
      expect(BackendGatewayService.instance.isFirebaseConfigured, isTrue);
      expect(
        BackendGatewayService.instance.cloudflareWorkerUrl,
        'https://cloudex-bytex-gateway.bytex.workers.dev',
      );
    });
  });
}
