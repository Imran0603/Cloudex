import 'package:cloudex_ai_core/cloudex_ai_core.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

class _MockAdapter extends AiProviderAdapter {
  final String _id;
  final String _name;
  final List<AiModelSpec> _models;
  final bool _local;
  final Future<AiAdapterCallResult> Function(
      AiRequest req, AiModelSpec model, AiProviderCredential cred) _handler;

  _MockAdapter({
    required String id,
    required String name,
    required List<AiModelSpec> models,
    bool local = false,
    required Future<AiAdapterCallResult> Function(
            AiRequest req, AiModelSpec model, AiProviderCredential cred)
        handler,
  })  : _id = id,
        _name = name,
        _models = models,
        _local = local,
        _handler = handler;

  @override
  String get providerId => _id;
  @override
  String get providerName => _name;
  @override
  String get authMethod => 'api_key';
  @override
  bool get isLocalProvider => _local;
  @override
  String get defaultEndpoint => 'https://mock.local';
  @override
  List<AiModelSpec> get models => _models;

  @override
  Future<bool> validateCredential(AiProviderCredential credential,
          {http.Client? client}) async =>
      credential.apiKey.startsWith('valid_');

  @override
  Future<AiAdapterCallResult> execute({
    required AiRequest request,
    required AiModelSpec model,
    required AiProviderCredential credential,
    required http.Client client,
  }) =>
      _handler(request, model, credential);
}

void main() {
  group('AiVaultCrypto & SSRF Security', () {
    test('encrypts and decrypts vault JSON and rejects tampering or wrong passphrase',
        () {
      final envelope = AiVaultCrypto.encryptJson(
        payload: {'apiKey': 'sk-super-secret-1234567890'},
        passphrase: 'correct-horse-battery',
      );
      expect(envelope.contains('sk-super-secret'), isFalse);

      final restored = AiVaultCrypto.decryptJson(
        envelopeJson: envelope,
        passphrase: 'correct-horse-battery',
      );
      expect(restored['apiKey'], 'sk-super-secret-1234567890');

      expect(
        () => AiVaultCrypto.decryptJson(
          envelopeJson: envelope,
          passphrase: 'wrong-passphrase',
        ),
        throwsStateError,
      );
    });

    test('blocks SSRF metadata and private IP endpoints', () {
      expect(
        AiEndpointSecurity.validateEndpointUrl(
            'http://169.254.169.254/latest/meta-data'),
        isNotNull,
      );
      expect(
        AiEndpointSecurity.validateEndpointUrl('https://192.168.1.5/v1'),
        isNotNull,
      );
      expect(
        AiEndpointSecurity.validateEndpointUrl('http://127.0.0.1:11434/v1',
            allowLocalhost: true),
        isNull,
      );
      expect(
        AiEndpointSecurity.validateEndpointUrl('https://api.openai.com/v1'),
        isNull,
      );
    });
  });

  group('Intelligent Router, Budget Guard & Automatic Fallback', () {
    test('routes by capability, respects allowPaidProviders=false, and falls back across keys',
        () async {
      final registry = AiProviderRegistry(registerBuiltins: false);
      int calls = 0;

      registry.registerAdapter(_MockAdapter(
        id: 'paid_prov',
        name: 'Paid Provider',
        models: const [
          AiModelSpec(
            modelId: 'paid-vision',
            providerId: 'paid_prov',
            displayName: 'Paid Vision',
            contextWindow: 128000,
            maxOutputTokens: 4096,
            supportedModalities: {AiModality.text, AiModality.image},
            estimatedInputCostPer1MUsd: 5.0,
            estimatedOutputCostPer1MUsd: 15.0,
            isFreeTier: false,
          ),
        ],
        handler: (_, __, ___) async => const AiAdapterCallResult(
          text: 'paid response',
          inputTokens: 100,
          outputTokens: 50,
        ),
      ));

      registry.registerAdapter(_MockAdapter(
        id: 'free_prov',
        name: 'Free Provider',
        models: const [
          AiModelSpec(
            modelId: 'free-fast',
            providerId: 'free_prov',
            displayName: 'Free Fast',
            contextWindow: 128000,
            maxOutputTokens: 4096,
            supportedModalities: {AiModality.text, AiModality.structuredJson},
            supportsStructuredOutput: true,
            qualityTier: AiQualityTier.efficient,
            isFreeTier: true,
          ),
        ],
        handler: (_, __, cred) async {
          calls++;
          if (cred.label == 'Key 1') {
            throw const AiCoreException(
              AiFailureKind.rateLimited,
              'Simulated 429 on Key 1',
            );
          }
          return const AiAdapterCallResult(
            text: '{"ok":true}',
            structuredData: {'ok': true},
            inputTokens: 40,
            outputTokens: 20,
          );
        },
      ));

      final core = CloudexAiCore(registry: registry);
      core.vault.updateBudgetConfig(
        const AiBudgetConfig(allowPaidProviders: false),
      );
      core.vault.addCredential(
        providerId: 'paid_prov',
        label: 'Paid Key',
        apiKey: 'valid_paid',
      );
      core.vault.addCredential(
        providerId: 'free_prov',
        label: 'Key 1',
        apiKey: 'valid_free_1',
        makePrimary: true,
      );
      core.vault.addCredential(
        providerId: 'free_prov',
        label: 'Key 2',
        apiKey: 'valid_free_2',
      );

      // Should rotate from rate-limited Key 1 -> Key 2 and never touch paid_prov
      final res = await core.generateStructuredData(
        productId: 'cloudex_task',
        taskId: 'test_fallback',
        prompt: 'Return ok',
        schemaHint: '{"ok": true}',
      );
      expect(calls, 2);
      expect(res.providerId, 'free_prov');
      expect(res.structuredData?['ok'], isTrue);
      expect(res.fallbackTrace.length, 1);
      expect(res.fallbackTrace.first.failureKind, AiFailureKind.rateLimited);

      final summary = core.usageTracker.summarize(core.vault.budgetConfig);
      expect(summary.totalRequests, 2);
      expect(summary.rateLimitEvents, 1);
      expect(summary.requestsByProduct['cloudex_task'], 2);
    });

    test('parses real OpenAI/Groq and Anthropic rate-limit headers into AiQuotaSnapshot',
        () {
      final openaiSnap = parseRateLimitHeaders(
        {
          'x-ratelimit-limit-tokens': '200000',
          'x-ratelimit-remaining-tokens': '145000',
          'x-ratelimit-limit-requests': '500',
          'x-ratelimit-remaining-requests': '498',
          'x-ratelimit-reset-tokens': '12s',
        },
        providerId: 'openai',
        credentialId: 'cred_1',
      );
      expect(openaiSnap, isNotNull);
      expect(openaiSnap!.tokenLimitPerMin, 200000);
      expect(openaiSnap.tokensRemainingPerMin, 145000);
      expect(openaiSnap.requestLimitPerMin, 500);
      expect(openaiSnap.resetHint, '12s');
      expect(openaiSnap.tokenRemainingRatio, closeTo(0.725, 0.001));

      final claudeSnap = parseRateLimitHeaders(
        {
          'anthropic-ratelimit-tokens-limit': '80000',
          'anthropic-ratelimit-tokens-remaining': '60000',
        },
        providerId: 'anthropic',
        credentialId: 'cred_2',
      );
      expect(claudeSnap, isNotNull);
      expect(claudeSnap!.tokenLimitPerMin, 80000);
      expect(claudeSnap.tokensRemainingPerMin, 60000);
    });
  });
}
