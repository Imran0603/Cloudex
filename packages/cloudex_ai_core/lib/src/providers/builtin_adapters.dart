import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/ai_models.dart';
import '../security/ai_vault_crypto.dart';
import 'ai_provider_adapter.dart';

Map<String, dynamic>? _tryParseStructuredJson(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  String candidate = trimmed;
  final fence = RegExp(r'```(?:json)?\s*([\s\S]*?)```').firstMatch(trimmed);
  if (fence != null) {
    candidate = fence.group(1)?.trim() ?? trimmed;
  }
  try {
    final decoded = jsonDecode(candidate);
    if (decoded is Map<String, dynamic>) return decoded;
    if (decoded is List) return {'items': decoded};
  } catch (_) {}
  return null;
}

AiCoreException _classifyHttpFailure(int statusCode, String body, String provider) {
  final safeBody = AiEndpointSecurity.redactSecrets(body);
  final snippet =
      safeBody.length > 180 ? '${safeBody.substring(0, 180)}...' : safeBody;
  if (statusCode == 401 || statusCode == 403) {
    return AiCoreException(
      AiFailureKind.unauthorized,
      '$provider rejected credentials (HTTP $statusCode).',
    );
  }
  if (statusCode == 429) {
    return AiCoreException(
      AiFailureKind.rateLimited,
      '$provider rate limit exceeded (HTTP 429).',
    );
  }
  if (statusCode == 408 || statusCode == 504) {
    return AiCoreException(
      AiFailureKind.timeout,
      '$provider request timed out (HTTP $statusCode).',
    );
  }
  return AiCoreException(
    AiFailureKind.providerError,
    '$provider returned HTTP $statusCode: $snippet',
  );
}

int? _parseHeaderInt(Map<String, String> lowerHeaders, List<String> keys) {
  for (final k in keys) {
    final raw = lowerHeaders[k]?.trim();
    if (raw != null && raw.isNotEmpty) {
      final parsed = int.tryParse(raw.replaceAll(',', ''));
      if (parsed != null) return parsed;
    }
  }
  return null;
}

/// Parses real provider rate-limit headers from OpenAI, Groq, OpenRouter,
/// and Anthropic responses into a normalized [AiQuotaSnapshot].
AiQuotaSnapshot? parseRateLimitHeaders(
  Map<String, String> headers, {
  required String providerId,
  required String credentialId,
  int? modelInputTokenLimit,
  int? modelOutputTokenLimit,
  String sourceLabel = 'Live API Headers',
}) {
  final lower = <String, String>{
    for (final e in headers.entries) e.key.toLowerCase(): e.value,
  };
  final tokLimit = _parseHeaderInt(lower, const [
    'x-ratelimit-limit-tokens',
    'anthropic-ratelimit-tokens-limit',
    'x-ratelimit-limit-tokens-minute',
  ]);
  final tokRem = _parseHeaderInt(lower, const [
    'x-ratelimit-remaining-tokens',
    'anthropic-ratelimit-tokens-remaining',
    'x-ratelimit-remaining-tokens-minute',
  ]);
  final reqLimit = _parseHeaderInt(lower, const [
    'x-ratelimit-limit-requests',
    'anthropic-ratelimit-requests-limit',
  ]);
  final reqRem = _parseHeaderInt(lower, const [
    'x-ratelimit-remaining-requests',
    'anthropic-ratelimit-requests-remaining',
  ]);
  final resetHint = lower['x-ratelimit-reset-tokens'] ??
      lower['anthropic-ratelimit-tokens-reset'] ??
      lower['x-ratelimit-reset-requests'] ??
      lower['retry-after'];

  if (tokLimit == null &&
      tokRem == null &&
      reqLimit == null &&
      reqRem == null &&
      modelInputTokenLimit == null) {
    return null;
  }

  return AiQuotaSnapshot(
    providerId: providerId,
    credentialId: credentialId,
    tokenLimitPerMin: tokLimit,
    tokensRemainingPerMin: tokRem,
    requestLimitPerMin: reqLimit,
    requestsRemainingPerMin: reqRem,
    resetHint: resetHint,
    modelInputTokenLimit: modelInputTokenLimit,
    modelOutputTokenLimit: modelOutputTokenLimit,
    sourceLabel: sourceLabel,
    fetchedAt: DateTime.now(),
  );
}

/// 1. Google Gemini Adapter (Generative Language REST API)
class GoogleGeminiAdapter extends AiProviderAdapter {
  @override
  String get providerId => 'gemini';
  @override
  String get providerName => 'Google Gemini';
  @override
  String get authMethod => 'api_key';
  @override
  String get defaultEndpoint => 'https://generativelanguage.googleapis.com/v1beta';

  @override
  List<AiModelSpec> get models => const [
        AiModelSpec(
          modelId: 'gemini-2.5-flash',
          providerId: 'gemini',
          displayName: 'Gemini 2.5 Flash',
          contextWindow: 1000000,
          maxOutputTokens: 8192,
          supportedModalities: {
            AiModality.text,
            AiModality.image,
            AiModality.document,
            AiModality.audio,
            AiModality.structuredJson,
          },
          supportsStructuredOutput: true,
          supportsToolCalling: true,
          estimatedInputCostPer1MUsd: 0.15,
          estimatedOutputCostPer1MUsd: 0.60,
          qualityTier: AiQualityTier.efficient,
          isFreeTier: true,
          requestsPerMinuteLimit: 15,
        ),
        AiModelSpec(
          modelId: 'gemini-2.5-pro',
          providerId: 'gemini',
          displayName: 'Gemini 2.5 Pro',
          contextWindow: 1000000,
          maxOutputTokens: 8192,
          supportedModalities: {
            AiModality.text,
            AiModality.image,
            AiModality.document,
            AiModality.audio,
            AiModality.structuredJson,
          },
          supportsStructuredOutput: true,
          supportsToolCalling: true,
          estimatedInputCostPer1MUsd: 1.25,
          estimatedOutputCostPer1MUsd: 5.00,
          qualityTier: AiQualityTier.reasoning,
          isFreeTier: false,
        ),
      ];

  @override
  Future<bool> validateCredential(
    AiProviderCredential credential, {
    http.Client? client,
  }) async {
    if (credential.apiKey.trim().length < 12) return false;
    final c = client ?? http.Client();
    try {
      final uri = Uri.parse(
          '$defaultEndpoint/models?key=${Uri.encodeQueryComponent(credential.apiKey.trim())}');
      final res = await c.get(uri).timeout(const Duration(seconds: 8));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    } finally {
      if (client == null) c.close();
    }
  }

  @override
  Future<AiQuotaSnapshot?> fetchQuota(
    AiProviderCredential credential, {
    http.Client? client,
  }) async {
    if (credential.apiKey.trim().length < 12) return null;
    final c = client ?? http.Client();
    try {
      final uri = Uri.parse(
        '$defaultEndpoint/models?key=${Uri.encodeQueryComponent(credential.apiKey.trim())}',
      );
      final res = await c.get(uri).timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return null;
      final decoded = jsonDecode(res.body);
      final list =
          (decoded is Map ? decoded['models'] : null) as List? ?? const [];
      final target = credential.preferredModelId ?? 'gemini-2.5-flash';
      Map<String, dynamic>? matched;
      for (final item in list) {
        if (item is Map<String, dynamic>) {
          final name = (item['name'] ?? '').toString();
          if (name.endsWith('/$target') || name == target) {
            matched = item;
            break;
          }
          if (matched == null && name.contains('gemini-2.5-flash')) {
            matched = item;
          }
        }
      }
      final inLimit = (matched?['inputTokenLimit'] as num?)?.toInt() ?? 1048576;
      final outLimit = (matched?['outputTokenLimit'] as num?)?.toInt() ?? 65536;
      return AiQuotaSnapshot(
        providerId: providerId,
        credentialId: credential.id,
        modelInputTokenLimit: inLimit,
        modelOutputTokenLimit: outLimit,
        requestLimitPerMin: 15,
        tierLabel: 'Google AI Studio API',
        sourceLabel: 'Gemini Models API',
        fetchedAt: DateTime.now(),
      );
    } catch (_) {
      return null;
    } finally {
      if (client == null) c.close();
    }
  }

  @override
  Future<AiAdapterCallResult> execute({
    required AiRequest request,
    required AiModelSpec model,
    required AiProviderCredential credential,
    required http.Client client,
  }) async {
    final uri = Uri.parse(
      '$defaultEndpoint/models/${model.modelId}:generateContent?key=${Uri.encodeQueryComponent(credential.apiKey.trim())}',
    );
    final parts = <Map<String, dynamic>>[
      {'text': request.prompt},
      for (final att in request.attachments)
        {
          'inline_data': {
            'mime_type': att.mimeType,
            'data': att.base64Data,
          }
        },
    ];
    final body = <String, dynamic>{
      'contents': [
        {'role': 'user', 'parts': parts}
      ],
      if (request.systemPrompt != null && request.systemPrompt!.trim().isNotEmpty)
        'systemInstruction': {
          'parts': [
            {'text': request.systemPrompt}
          ]
        },
      'generationConfig': {
        'temperature': request.temperature,
        'maxOutputTokens': request.maxOutputTokens.clamp(64, model.maxOutputTokens),
        if (request.requireStructuredOutput) 'responseMimeType': 'application/json',
      },
    };

    final res = await client
        .post(
          uri,
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 45));

    if (res.statusCode != 200) {
      throw _classifyHttpFailure(res.statusCode, res.body, providerName);
    }
    final decoded = jsonDecode(res.body) as Map<String, dynamic>;
    final candidates = decoded['candidates'] as List?;
    final first = (candidates != null && candidates.isNotEmpty)
        ? candidates.first as Map<String, dynamic>
        : null;
    final content = first?['content'] as Map<String, dynamic>?;
    final outParts = content?['parts'] as List? ?? const [];
    final text = outParts
        .whereType<Map>()
        .map((p) => (p['text'] ?? '').toString())
        .join('')
        .trim();

    final usage = decoded['usageMetadata'] as Map<String, dynamic>?;
    final inTok = (usage?['promptTokenCount'] as num?)?.toInt() ??
        request.estimatedInputTokens;
    final outTok = (usage?['candidatesTokenCount'] as num?)?.toInt() ??
        (text.length ~/ 4).clamp(1, 8192);

    return AiAdapterCallResult(
      text: text,
      structuredData:
          request.requireStructuredOutput ? _tryParseStructuredJson(text) : null,
      inputTokens: inTok,
      outputTokens: outTok,
      quotaSnapshot: AiQuotaSnapshot(
        providerId: providerId,
        credentialId: credential.id,
        modelInputTokenLimit: model.contextWindow,
        modelOutputTokenLimit: model.maxOutputTokens,
        requestLimitPerMin: model.requestsPerMinuteLimit,
        sourceLabel: 'Gemini Usage Metadata',
        fetchedAt: DateTime.now(),
      ),
    );
  }
}

/// Shared base for OpenAI-compatible Chat Completions providers
/// (OpenAI, Groq, OpenRouter, Ollama, and Custom endpoints).
abstract class OpenAiCompatibleAdapter extends AiProviderAdapter {
  Map<String, String> extraHeaders(AiProviderCredential credential) => const {};

  String resolveBaseUrl(AiProviderCredential credential) {
    final custom = credential.customEndpoint?.trim();
    if (custom != null && custom.isNotEmpty) {
      final err = AiEndpointSecurity.validateEndpointUrl(
        custom,
        allowLocalhost: isLocalProvider,
      );
      if (err != null) {
        throw AiCoreException(AiFailureKind.ssrfBlocked, err);
      }
      return custom.endsWith('/') ? custom.substring(0, custom.length - 1) : custom;
    }
    return defaultEndpoint;
  }

  @override
  Future<bool> validateCredential(
    AiProviderCredential credential, {
    http.Client? client,
  }) async {
    if (!isLocalProvider && credential.apiKey.trim().length < 8) return false;
    final c = client ?? http.Client();
    try {
      final base = resolveBaseUrl(credential);
      final headers = <String, String>{
        'Accept': 'application/json',
        if (credential.apiKey.trim().isNotEmpty)
          'Authorization': 'Bearer ${credential.apiKey.trim()}',
        ...extraHeaders(credential),
      };
      final uri = Uri.parse('$base/models');
      final res =
          await c.get(uri, headers: headers).timeout(const Duration(seconds: 8));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    } finally {
      if (client == null) c.close();
    }
  }

  @override
  Future<AiQuotaSnapshot?> fetchQuota(
    AiProviderCredential credential, {
    http.Client? client,
  }) async {
    if (!isLocalProvider && credential.apiKey.trim().length < 8) return null;
    final c = client ?? http.Client();
    try {
      final base = resolveBaseUrl(credential);
      final headers = <String, String>{
        'Accept': 'application/json',
        if (credential.apiKey.trim().isNotEmpty)
          'Authorization': 'Bearer ${credential.apiKey.trim()}',
        ...extraHeaders(credential),
      };
      final res = await c
          .get(Uri.parse('$base/models'), headers: headers)
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return null;
      final defaultModel = models.isNotEmpty ? models.first : null;
      return parseRateLimitHeaders(
            res.headers,
            providerId: providerId,
            credentialId: credential.id,
            modelInputTokenLimit: defaultModel?.contextWindow,
            modelOutputTokenLimit: defaultModel?.maxOutputTokens,
            sourceLabel:
                isLocalProvider ? 'Local Runtime' : '$providerName API Headers',
          ) ??
          AiQuotaSnapshot(
            providerId: providerId,
            credentialId: credential.id,
            modelInputTokenLimit: defaultModel?.contextWindow,
            modelOutputTokenLimit: defaultModel?.maxOutputTokens,
            tierLabel: isLocalProvider ? 'Unlimited Local' : 'Active Key',
            sourceLabel: '$providerName Models API',
            fetchedAt: DateTime.now(),
          );
    } catch (_) {
      return null;
    } finally {
      if (client == null) c.close();
    }
  }

  @override
  Future<AiAdapterCallResult> execute({
    required AiRequest request,
    required AiModelSpec model,
    required AiProviderCredential credential,
    required http.Client client,
  }) async {
    final base = resolveBaseUrl(credential);
    final uri = Uri.parse('$base/chat/completions');

    final userContent = request.attachments.isEmpty
        ? request.prompt
        : <Map<String, dynamic>>[
            {'type': 'text', 'text': request.prompt},
            for (final att in request.attachments)
              if (att.mimeType.startsWith('image/'))
                {
                  'type': 'image_url',
                  'image_url': {
                    'url': 'data:${att.mimeType};base64,${att.base64Data}',
                  }
                }
              else
                {
                  'type': 'text',
                  'text':
                      '[Attached ${att.filename ?? att.mimeType} (${att.base64Data.length} base64 chars)]',
                },
          ];

    final messages = <Map<String, dynamic>>[
      if (request.systemPrompt != null && request.systemPrompt!.trim().isNotEmpty)
        {'role': 'system', 'content': request.systemPrompt},
      {'role': 'user', 'content': userContent},
    ];

    final body = <String, dynamic>{
      'model': model.modelId,
      'messages': messages,
      'temperature': request.temperature,
      'max_tokens': request.maxOutputTokens.clamp(64, model.maxOutputTokens),
      if (request.requireStructuredOutput && model.supportsStructuredOutput)
        'response_format': {'type': 'json_object'},
    };

    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (credential.apiKey.trim().isNotEmpty)
        'Authorization': 'Bearer ${credential.apiKey.trim()}',
      ...extraHeaders(credential),
    };

    final res = await client
        .post(uri, headers: headers, body: jsonEncode(body))
        .timeout(const Duration(seconds: 45));

    if (res.statusCode != 200) {
      throw _classifyHttpFailure(res.statusCode, res.body, providerName);
    }

    final decoded = jsonDecode(res.body) as Map<String, dynamic>;
    final choices = decoded['choices'] as List?;
    final first = (choices != null && choices.isNotEmpty)
        ? choices.first as Map<String, dynamic>
        : null;
    final msg = first?['message'] as Map<String, dynamic>?;
    final text = (msg?['content'] ?? '').toString().trim();

    final usage = decoded['usage'] as Map<String, dynamic>?;
    final inTok = (usage?['prompt_tokens'] as num?)?.toInt() ??
        request.estimatedInputTokens;
    final outTok = (usage?['completion_tokens'] as num?)?.toInt() ??
        (text.length ~/ 4).clamp(1, 8192);
    final reportedCost = (usage?['cost'] as num?)?.toDouble();

    return AiAdapterCallResult(
      text: text,
      structuredData:
          request.requireStructuredOutput ? _tryParseStructuredJson(text) : null,
      inputTokens: inTok,
      outputTokens: outTok,
      providerReportedCostUsd: reportedCost,
      quotaSnapshot: parseRateLimitHeaders(
        res.headers,
        providerId: providerId,
        credentialId: credential.id,
        modelInputTokenLimit: model.contextWindow,
        modelOutputTokenLimit: model.maxOutputTokens,
        sourceLabel: '$providerName Live Headers',
      ),
    );
  }
}

/// 2. OpenAI Adapter
class OpenAiAdapter extends OpenAiCompatibleAdapter {
  @override
  String get providerId => 'openai';
  @override
  String get providerName => 'OpenAI';
  @override
  String get authMethod => 'bearer_token';
  @override
  String get defaultEndpoint => 'https://api.openai.com/v1';

  @override
  List<AiModelSpec> get models => const [
        AiModelSpec(
          modelId: 'gpt-4o-mini',
          providerId: 'openai',
          displayName: 'GPT-4o mini',
          contextWindow: 128000,
          maxOutputTokens: 16384,
          supportedModalities: {
            AiModality.text,
            AiModality.image,
            AiModality.structuredJson,
          },
          supportsStructuredOutput: true,
          supportsToolCalling: true,
          estimatedInputCostPer1MUsd: 0.15,
          estimatedOutputCostPer1MUsd: 0.60,
          qualityTier: AiQualityTier.efficient,
        ),
        AiModelSpec(
          modelId: 'gpt-4o',
          providerId: 'openai',
          displayName: 'GPT-4o',
          contextWindow: 128000,
          maxOutputTokens: 16384,
          supportedModalities: {
            AiModality.text,
            AiModality.image,
            AiModality.document,
            AiModality.structuredJson,
          },
          supportsStructuredOutput: true,
          supportsToolCalling: true,
          estimatedInputCostPer1MUsd: 2.50,
          estimatedOutputCostPer1MUsd: 10.00,
          qualityTier: AiQualityTier.reasoning,
        ),
      ];
}

/// 3. Anthropic Claude Adapter (Messages API)
class AnthropicAdapter extends AiProviderAdapter {
  @override
  String get providerId => 'anthropic';
  @override
  String get providerName => 'Anthropic';
  @override
  String get authMethod => 'api_key';
  @override
  String get defaultEndpoint => 'https://api.anthropic.com/v1';

  @override
  List<AiModelSpec> get models => const [
        AiModelSpec(
          modelId: 'claude-3-5-haiku-latest',
          providerId: 'anthropic',
          displayName: 'Claude 3.5 Haiku',
          contextWindow: 200000,
          maxOutputTokens: 8192,
          supportedModalities: {
            AiModality.text,
            AiModality.image,
            AiModality.structuredJson,
          },
          supportsStructuredOutput: true,
          supportsToolCalling: true,
          estimatedInputCostPer1MUsd: 0.80,
          estimatedOutputCostPer1MUsd: 4.00,
          qualityTier: AiQualityTier.efficient,
        ),
        AiModelSpec(
          modelId: 'claude-3-7-sonnet-latest',
          providerId: 'anthropic',
          displayName: 'Claude 3.7 Sonnet',
          contextWindow: 200000,
          maxOutputTokens: 8192,
          supportedModalities: {
            AiModality.text,
            AiModality.image,
            AiModality.document,
            AiModality.structuredJson,
          },
          supportsStructuredOutput: true,
          supportsToolCalling: true,
          estimatedInputCostPer1MUsd: 3.00,
          estimatedOutputCostPer1MUsd: 15.00,
          qualityTier: AiQualityTier.reasoning,
        ),
      ];

  @override
  Future<bool> validateCredential(
    AiProviderCredential credential, {
    http.Client? client,
  }) async {
    if (credential.apiKey.trim().length < 12) return false;
    final c = client ?? http.Client();
    try {
      final res = await c.get(
        Uri.parse('$defaultEndpoint/models'),
        headers: {
          'x-api-key': credential.apiKey.trim(),
          'anthropic-version': '2023-06-01',
        },
      ).timeout(const Duration(seconds: 8));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    } finally {
      if (client == null) c.close();
    }
  }

  @override
  Future<AiQuotaSnapshot?> fetchQuota(
    AiProviderCredential credential, {
    http.Client? client,
  }) async {
    if (credential.apiKey.trim().length < 12) return null;
    final c = client ?? http.Client();
    try {
      final res = await c.get(
        Uri.parse('$defaultEndpoint/models'),
        headers: {
          'x-api-key': credential.apiKey.trim(),
          'anthropic-version': '2023-06-01',
        },
      ).timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return null;
      return parseRateLimitHeaders(
            res.headers,
            providerId: providerId,
            credentialId: credential.id,
            modelInputTokenLimit: 200000,
            modelOutputTokenLimit: 8192,
            sourceLabel: 'Anthropic API Headers',
          ) ??
          AiQuotaSnapshot(
            providerId: providerId,
            credentialId: credential.id,
            modelInputTokenLimit: 200000,
            modelOutputTokenLimit: 8192,
            sourceLabel: 'Anthropic Models API',
            fetchedAt: DateTime.now(),
          );
    } catch (_) {
      return null;
    } finally {
      if (client == null) c.close();
    }
  }

  @override
  Future<AiAdapterCallResult> execute({
    required AiRequest request,
    required AiModelSpec model,
    required AiProviderCredential credential,
    required http.Client client,
  }) async {
    final contentBlocks = <Map<String, dynamic>>[
      {'type': 'text', 'text': request.prompt},
      for (final att in request.attachments)
        if (att.mimeType.startsWith('image/'))
          {
            'type': 'image',
            'source': {
              'type': 'base64',
              'media_type': att.mimeType,
              'data': att.base64Data,
            },
          },
    ];

    final body = <String, dynamic>{
      'model': model.modelId,
      'max_tokens': request.maxOutputTokens.clamp(64, model.maxOutputTokens),
      'temperature': request.temperature,
      if (request.systemPrompt != null && request.systemPrompt!.trim().isNotEmpty)
        'system': request.systemPrompt,
      'messages': [
        {'role': 'user', 'content': contentBlocks},
      ],
    };

    final res = await client
        .post(
          Uri.parse('$defaultEndpoint/messages'),
          headers: {
            'Content-Type': 'application/json',
            'x-api-key': credential.apiKey.trim(),
            'anthropic-version': '2023-06-01',
          },
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 45));

    if (res.statusCode != 200) {
      throw _classifyHttpFailure(res.statusCode, res.body, providerName);
    }
    final decoded = jsonDecode(res.body) as Map<String, dynamic>;
    final blocks = decoded['content'] as List? ?? const [];
    final text = blocks
        .whereType<Map>()
        .where((b) => b['type'] == 'text')
        .map((b) => (b['text'] ?? '').toString())
        .join('')
        .trim();

    final usage = decoded['usage'] as Map<String, dynamic>?;
    final inTok =
        (usage?['input_tokens'] as num?)?.toInt() ?? request.estimatedInputTokens;
    final outTok = (usage?['output_tokens'] as num?)?.toInt() ??
        (text.length ~/ 4).clamp(1, 8192);

    return AiAdapterCallResult(
      text: text,
      structuredData:
          request.requireStructuredOutput ? _tryParseStructuredJson(text) : null,
      inputTokens: inTok,
      outputTokens: outTok,
      quotaSnapshot: parseRateLimitHeaders(
        res.headers,
        providerId: providerId,
        credentialId: credential.id,
        modelInputTokenLimit: model.contextWindow,
        modelOutputTokenLimit: model.maxOutputTokens,
        sourceLabel: 'Anthropic Live Headers',
      ),
    );
  }
}

/// 4. Groq Adapter (Ultra-low-latency LPU inference)
class GroqAdapter extends OpenAiCompatibleAdapter {
  @override
  String get providerId => 'groq';
  @override
  String get providerName => 'Groq';
  @override
  String get authMethod => 'bearer_token';
  @override
  String get defaultEndpoint => 'https://api.groq.com/openai/v1';

  @override
  List<AiModelSpec> get models => const [
        AiModelSpec(
          modelId: 'llama-3.1-8b-instant',
          providerId: 'groq',
          displayName: 'Llama 3.1 8B Instant',
          contextWindow: 128000,
          maxOutputTokens: 8192,
          supportedModalities: {AiModality.text, AiModality.structuredJson},
          supportsStructuredOutput: true,
          supportsToolCalling: true,
          estimatedInputCostPer1MUsd: 0.05,
          estimatedOutputCostPer1MUsd: 0.08,
          qualityTier: AiQualityTier.efficient,
          isFreeTier: true,
        ),
        AiModelSpec(
          modelId: 'llama-3.3-70b-versatile',
          providerId: 'groq',
          displayName: 'Llama 3.3 70B Versatile',
          contextWindow: 128000,
          maxOutputTokens: 8192,
          supportedModalities: {AiModality.text, AiModality.structuredJson},
          supportsStructuredOutput: true,
          supportsToolCalling: true,
          estimatedInputCostPer1MUsd: 0.59,
          estimatedOutputCostPer1MUsd: 0.79,
          qualityTier: AiQualityTier.reasoning,
          isFreeTier: true,
        ),
      ];
}

/// 5. OpenRouter Adapter
class OpenRouterAdapter extends OpenAiCompatibleAdapter {
  @override
  String get providerId => 'openrouter';
  @override
  String get providerName => 'OpenRouter';
  @override
  String get authMethod => 'bearer_token';
  @override
  String get defaultEndpoint => 'https://openrouter.ai/api/v1';

  @override
  Map<String, String> extraHeaders(AiProviderCredential credential) => const {
        'HTTP-Referer': 'https://cloudex.bytex.work',
        'X-Title': 'CloudeX AI Core',
      };

  @override
  Future<AiQuotaSnapshot?> fetchQuota(
    AiProviderCredential credential, {
    http.Client? client,
  }) async {
    if (credential.apiKey.trim().length < 8) return null;
    final c = client ?? http.Client();
    try {
      final res = await c.get(
        Uri.parse('$defaultEndpoint/auth/key'),
        headers: {
          'Authorization': 'Bearer ${credential.apiKey.trim()}',
          ...extraHeaders(credential),
        },
      ).timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) {
        return super.fetchQuota(credential, client: c);
      }
      final decoded = jsonDecode(res.body);
      final data =
          (decoded is Map ? decoded['data'] : null) as Map<String, dynamic>?;
      if (data == null) return super.fetchQuota(credential, client: c);
      final limit = (data['limit'] as num?)?.toDouble();
      final usage = (data['usage'] as num?)?.toDouble();
      final remaining = (data['limit_remaining'] as num?)?.toDouble() ??
          (limit != null && usage != null
              ? (limit - usage).clamp(0.0, limit)
              : null);
      final isFree = data['is_free_tier'] == true;
      return AiQuotaSnapshot(
        providerId: providerId,
        credentialId: credential.id,
        creditLimitUsd: limit,
        creditUsedUsd: usage,
        creditRemainingUsd: remaining,
        modelInputTokenLimit: 1000000,
        modelOutputTokenLimit: 8192,
        tierLabel: isFree ? 'Free Tier' : 'Paid Credits',
        sourceLabel: 'OpenRouter Key API',
        fetchedAt: DateTime.now(),
      );
    } catch (_) {
      return super.fetchQuota(credential, client: c);
    } finally {
      if (client == null) c.close();
    }
  }

  @override
  List<AiModelSpec> get models => const [
        AiModelSpec(
          modelId: 'google/gemini-2.5-flash',
          providerId: 'openrouter',
          displayName: 'OpenRouter · Gemini 2.5 Flash',
          contextWindow: 1000000,
          maxOutputTokens: 8192,
          supportedModalities: {
            AiModality.text,
            AiModality.image,
            AiModality.structuredJson,
          },
          supportsStructuredOutput: true,
          supportsToolCalling: true,
          estimatedInputCostPer1MUsd: 0.15,
          estimatedOutputCostPer1MUsd: 0.60,
          qualityTier: AiQualityTier.balanced,
        ),
        AiModelSpec(
          modelId: 'deepseek/deepseek-r1',
          providerId: 'openrouter',
          displayName: 'OpenRouter · DeepSeek R1',
          contextWindow: 128000,
          maxOutputTokens: 8192,
          supportedModalities: {AiModality.text, AiModality.structuredJson},
          supportsStructuredOutput: true,
          estimatedInputCostPer1MUsd: 0.55,
          estimatedOutputCostPer1MUsd: 2.19,
          qualityTier: AiQualityTier.reasoning,
        ),
      ];
}

/// 6. Ollama Adapter (Local / Private self-hosted inference)
class OllamaAdapter extends OpenAiCompatibleAdapter {
  @override
  String get providerId => 'ollama';
  @override
  String get providerName => 'Ollama (Local)';
  @override
  String get authMethod => 'local_none';
  @override
  bool get isLocalProvider => true;
  @override
  String get defaultEndpoint => 'http://127.0.0.1:11434/v1';

  @override
  List<AiModelSpec> get models => const [
        AiModelSpec(
          modelId: 'llama3.2',
          providerId: 'ollama',
          displayName: 'Ollama · Llama 3.2 (Local)',
          contextWindow: 65536,
          maxOutputTokens: 4096,
          supportedModalities: {AiModality.text, AiModality.structuredJson},
          supportsStructuredOutput: true,
          estimatedInputCostPer1MUsd: 0.0,
          estimatedOutputCostPer1MUsd: 0.0,
          qualityTier: AiQualityTier.balanced,
          isFreeTier: true,
        ),
        AiModelSpec(
          modelId: 'qwen2.5:14b',
          providerId: 'ollama',
          displayName: 'Ollama · Qwen 2.5 14B (Local)',
          contextWindow: 65536,
          maxOutputTokens: 4096,
          supportedModalities: {AiModality.text, AiModality.structuredJson},
          supportsStructuredOutput: true,
          estimatedInputCostPer1MUsd: 0.0,
          estimatedOutputCostPer1MUsd: 0.0,
          qualityTier: AiQualityTier.reasoning,
          isFreeTier: true,
        ),
      ];
}

/// 7. Custom OpenAI-Compatible Endpoint Adapter (SSRF-protected)
class CustomOpenAiCompatibleAdapter extends OpenAiCompatibleAdapter {
  @override
  String get providerId => 'custom';
  @override
  String get providerName => 'Custom OpenAI-Compatible';
  @override
  String get authMethod => 'bearer_token';
  @override
  bool get requiresCustomEndpoint => true;
  @override
  String get defaultEndpoint => 'https://api.example.com/v1';

  @override
  List<AiModelSpec> get models => const [
        AiModelSpec(
          modelId: 'custom-default',
          providerId: 'custom',
          displayName: 'Custom Endpoint Model',
          contextWindow: 128000,
          maxOutputTokens: 8192,
          supportedModalities: {AiModality.text, AiModality.structuredJson},
          supportsStructuredOutput: true,
          supportsToolCalling: true,
          estimatedInputCostPer1MUsd: 0.0,
          estimatedOutputCostPer1MUsd: 0.0,
          qualityTier: AiQualityTier.balanced,
          isFreeTier: true,
        ),
      ];
}

/// 8. Cloudflare Workers AI Adapter (Direct Account ID + API Token OR CRP Pool Bridge)
class CloudflareWorkersAiAdapter extends OpenAiCompatibleAdapter {
  /// Optional app-injected header provider for CRP-linked Cloudflare credentials.
  /// Returns live authenticated Worker headers (Authorization + X-CloudeX-Id + X-CRP-CF-Account-Id).
  static Map<String, String> Function(String? cfAccountId)? crpAuthHeadersProvider;

  /// Optional app-injected CRP Worker base URL provider (defaults to https://cloudex.bytex.work).
  static String Function()? crpBaseUrlProvider;

  static const String crpKeyPrefix = 'crp_pool:';

  @override
  String get providerId => 'cloudflare_ai';
  @override
  String get providerName => 'Cloudflare Workers AI';
  @override
  String get authMethod => 'bearer_token';
  @override
  bool get requiresCustomEndpoint => true;
  @override
  String get defaultEndpoint => 'https://cloudex.bytex.work/api/crp/ai/v1';

  @override
  List<AiModelSpec> get models => const [
        AiModelSpec(
          modelId: '@cf/meta/llama-3.3-70b-instruct-fp8-fast',
          providerId: 'cloudflare_ai',
          displayName: 'Cloudflare · Llama 3.3 70B Fast',
          contextWindow: 128000,
          maxOutputTokens: 4096,
          supportedModalities: {AiModality.text, AiModality.structuredJson},
          supportsStructuredOutput: true,
          supportsToolCalling: true,
          estimatedInputCostPer1MUsd: 0.0,
          estimatedOutputCostPer1MUsd: 0.0,
          qualityTier: AiQualityTier.reasoning,
          isFreeTier: true,
        ),
        AiModelSpec(
          modelId: '@cf/meta/llama-3.1-8b-instruct-fast',
          providerId: 'cloudflare_ai',
          displayName: 'Cloudflare · Llama 3.1 8B Fast',
          contextWindow: 128000,
          maxOutputTokens: 4096,
          supportedModalities: {AiModality.text, AiModality.structuredJson},
          supportsStructuredOutput: true,
          estimatedInputCostPer1MUsd: 0.0,
          estimatedOutputCostPer1MUsd: 0.0,
          qualityTier: AiQualityTier.efficient,
          isFreeTier: true,
        ),
        AiModelSpec(
          modelId: '@cf/qwen/qwen2.5-coder-32b-instruct',
          providerId: 'cloudflare_ai',
          displayName: 'Cloudflare · Qwen 2.5 Coder 32B',
          contextWindow: 32768,
          maxOutputTokens: 4096,
          supportedModalities: {AiModality.text, AiModality.structuredJson},
          supportsStructuredOutput: true,
          estimatedInputCostPer1MUsd: 0.0,
          estimatedOutputCostPer1MUsd: 0.0,
          qualityTier: AiQualityTier.balanced,
          isFreeTier: true,
        ),
        AiModelSpec(
          modelId: '@cf/meta/llama-3.2-11b-vision-instruct',
          providerId: 'cloudflare_ai',
          displayName: 'Cloudflare · Llama 3.2 11B Vision',
          contextWindow: 128000,
          maxOutputTokens: 2048,
          supportedModalities: {
            AiModality.text,
            AiModality.image,
            AiModality.structuredJson,
          },
          supportsStructuredOutput: true,
          estimatedInputCostPer1MUsd: 0.0,
          estimatedOutputCostPer1MUsd: 0.0,
          qualityTier: AiQualityTier.balanced,
          isFreeTier: true,
        ),
      ];

  bool _isCrpLinked(AiProviderCredential credential) =>
      credential.apiKey.trim().startsWith(crpKeyPrefix);

  String? _extractCfAccountId(AiProviderCredential credential) {
    final key = credential.apiKey.trim();
    if (key.startsWith(crpKeyPrefix)) {
      final id = key.substring(crpKeyPrefix.length).trim();
      if (id.isNotEmpty) return id;
    }
    final ep = credential.customEndpoint?.trim() ?? '';
    if (ep.isEmpty) return null;
    if (!ep.startsWith('http://') && !ep.startsWith('https://')) {
      return ep;
    }
    final m = RegExp(r'/accounts/([^/]+)/').firstMatch(ep);
    return m?.group(1);
  }

  @override
  String resolveBaseUrl(AiProviderCredential credential) {
    if (_isCrpLinked(credential)) {
      final workerBase = (crpBaseUrlProvider?.call() ?? 'https://cloudex.bytex.work')
          .replaceAll(RegExp(r'/+$'), '');
      return '$workerBase/api/crp/ai/v1';
    }
    final raw = credential.customEndpoint?.trim() ?? '';
    if (raw.isEmpty) {
      throw const AiCoreException(
        AiFailureKind.unauthorized,
        'Cloudflare Account ID is required.',
      );
    }
    if (raw.startsWith('http://') || raw.startsWith('https://')) {
      final err = AiEndpointSecurity.validateEndpointUrl(raw);
      if (err != null) {
        throw AiCoreException(AiFailureKind.ssrfBlocked, err);
      }
      return raw.endsWith('/') ? raw.substring(0, raw.length - 1) : raw;
    }
    // User provided a raw 32-char Cloudflare Account ID
    return 'https://api.cloudflare.com/client/v4/accounts/${Uri.encodeComponent(raw)}/ai/v1';
  }

  @override
  Map<String, String> extraHeaders(AiProviderCredential credential) {
    if (_isCrpLinked(credential)) {
      final cfId = _extractCfAccountId(credential);
      return crpAuthHeadersProvider?.call(cfId) ?? const {};
    }
    return const {};
  }

  @override
  Future<bool> validateCredential(
    AiProviderCredential credential, {
    http.Client? client,
  }) async {
    if (_isCrpLinked(credential)) {
      return super.validateCredential(credential, client: client);
    }
    final cfId = _extractCfAccountId(credential);
    if (cfId == null || cfId.isEmpty || credential.apiKey.trim().length < 8) {
      return false;
    }
    final c = client ?? http.Client();
    try {
      final uri = Uri.parse(
        'https://api.cloudflare.com/client/v4/accounts/${Uri.encodeComponent(cfId)}/ai/models/search?per_page=1',
      );
      final res = await c.get(uri, headers: {
        'Accept': 'application/json',
        'Authorization': 'Bearer ${credential.apiKey.trim()}',
      }).timeout(const Duration(seconds: 10));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    } finally {
      if (client == null) c.close();
    }
  }

  @override
  Future<AiQuotaSnapshot?> fetchQuota(
    AiProviderCredential credential, {
    http.Client? client,
  }) async {
    final c = client ?? http.Client();
    final defaultModel = models.isNotEmpty ? models.first : null;
    try {
      if (_isCrpLinked(credential)) {
        final base = resolveBaseUrl(credential);
        final res = await c.get(
          Uri.parse('$base/models'),
          headers: {
            'Accept': 'application/json',
            ...extraHeaders(credential),
          },
        ).timeout(const Duration(seconds: 10));
        if (res.statusCode != 200) return null;
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        final poolCount = (body['crpPoolAccounts'] as num?)?.toInt() ?? 1;
        final remUnits = (body['crpRemainingUnits'] as num?)?.toInt();
        return AiQuotaSnapshot(
          providerId: providerId,
          credentialId: credential.id,
          modelInputTokenLimit: defaultModel?.contextWindow,
          modelOutputTokenLimit: defaultModel?.maxOutputTokens,
          tierLabel: 'CRP Pool ($poolCount CF)',
          sourceLabel: remUnits != null
              ? 'CRP Workers AI · $remUnits units left'
              : 'CRP Workers AI Pool',
          fetchedAt: DateTime.now(),
        );
      }

      final ok = await validateCredential(credential, client: c);
      if (!ok) return null;
      return AiQuotaSnapshot(
        providerId: providerId,
        credentialId: credential.id,
        modelInputTokenLimit: defaultModel?.contextWindow,
        modelOutputTokenLimit: defaultModel?.maxOutputTokens,
        tierLabel: 'Workers AI Free (10K Neurons/day)',
        sourceLabel: 'Cloudflare Workers AI',
        fetchedAt: DateTime.now(),
      );
    } catch (_) {
      return null;
    } finally {
      if (client == null) c.close();
    }
  }
}

/// 9. On-Device Local AI Adapter (MediaPipe / LiteRT LLM Inference)
/// Runs open-source `.task` / `.bin` models (Gemma 3 1B, Gemma 2 2B, Qwen 2.5,
/// Phi-3) directly on the user's Android device with zero internet required.
class LocalOnDeviceAiAdapter extends AiProviderAdapter {
  /// Injected by the Flutter app host (`CloudexAiHub`) to call native Android
  /// MediaPipe `LlmInference` via MethodChannel.
  static Future<String> Function({
    required String modelPath,
    required String prompt,
    String? systemPrompt,
    List<Map<String, String>> history,
    String? imagePath,
    double temperature,
    int maxTokens,
  })? localInferenceInvoker;

  /// Optional native validator checking that the model file exists & is readable.
  static Future<bool> Function(String modelPath)? localModelValidator;

  /// Optional multi-model auto-selector: when the user has downloaded multiple
  /// local `.task`/`.bin` models (e.g., Coding, Reasoning, Multilingual, Fast),
  /// this callback picks the best downloaded model for the incoming task.
  static Future<({String modelPath, String modelName, String reason})?>
      Function({
    required AiTaskType taskType,
    required String prompt,
    String? systemPrompt,
    required String fallbackModelPath,
  })? localModelAutoSelector;

  @override
  String get providerId => 'local_on_device';
  @override
  String get providerName => 'On-Device Local AI (Offline)';
  @override
  String get authMethod => 'local_none';
  @override
  bool get isLocalProvider => true;
  @override
  bool get requiresCustomEndpoint => true;
  @override
  String get defaultEndpoint => '';

  @override
  List<AiModelSpec> get models => const [
        AiModelSpec(
          modelId: 'local-on-device-llm',
          providerId: 'local_on_device',
          displayName: 'On-Device LLM (.litertlm / .task / .bin)',
          contextWindow: 4096,
          maxOutputTokens: 1024,
          supportedModalities: {
            AiModality.text,
            AiModality.image,
            AiModality.structuredJson,
          },
          supportsStructuredOutput: true,
          supportsToolCalling: false,
          supportsStreaming: true,
          qualityTier: AiQualityTier.balanced,
          isFreeTier: true,
        ),
      ];

  String _resolveModelPath(AiProviderCredential credential) {
    final ep = (credential.customEndpoint ?? '').trim();
    if (ep.isNotEmpty) return ep;
    return credential.apiKey.trim();
  }

  @override
  Future<bool> validateCredential(
    AiProviderCredential credential, {
    http.Client? client,
  }) async {
    final path = _resolveModelPath(credential);
    if (path.isEmpty) return false;
    final validator = localModelValidator;
    if (validator != null) {
      return await validator(path);
    }
    final lower = path.toLowerCase();
    return lower.endsWith('.litertlm') ||
        lower.endsWith('.task') ||
        lower.endsWith('.bin');
  }

  @override
  Future<AiQuotaSnapshot?> fetchQuota(
    AiProviderCredential credential, {
    http.Client? client,
  }) async {
    final ok = await validateCredential(credential, client: client);
    if (!ok) return null;
    final path = _resolveModelPath(credential);
    final fileName = path.split('/').last;
    return AiQuotaSnapshot(
      providerId: providerId,
      credentialId: credential.id,
      modelInputTokenLimit: 4096,
      modelOutputTokenLimit: 1024,
      tierLabel: '100% Offline · Unlimited',
      sourceLabel: 'On-Device ($fileName)',
      fetchedAt: DateTime.now(),
    );
  }

  @override
  Future<AiAdapterCallResult> execute({
    required AiRequest request,
    required AiModelSpec model,
    required AiProviderCredential credential,
    required http.Client client,
  }) async {
    final invoker = localInferenceInvoker;
    if (invoker == null) {
      throw const AiCoreException(
        AiFailureKind.providerError,
        'On-Device Local AI runtime is only available on Android devices.',
      );
    }
    var modelPath = _resolveModelPath(credential);
    final autoSelector = localModelAutoSelector;
    if (autoSelector != null) {
      final picked = await autoSelector(
        taskType: request.taskType,
        prompt: request.prompt,
        systemPrompt: request.systemPrompt,
        fallbackModelPath: modelPath,
      );
      if (picked != null && picked.modelPath.trim().isNotEmpty) {
        modelPath = picked.modelPath.trim();
      }
    }
    if (modelPath.isEmpty) {
      throw const AiCoreException(
        AiFailureKind.unauthorized,
        'No local model file (.litertlm / .task / .bin) selected. Download or import a model in AI Core Settings.',
      );
    }

    final text = await invoker(
      modelPath: modelPath,
      prompt: request.prompt,
      systemPrompt: request.systemPrompt,
      history: request.conversationHistory,
      imagePath: request.localImagePath,
      temperature: request.temperature,
      maxTokens: request.maxOutputTokens.clamp(128, 1024),
    );
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      throw const AiCoreException(
        AiFailureKind.invalidResponse,
        'On-Device Local AI returned an empty response.',
      );
    }
    final inTok = ((request.prompt.length + (request.systemPrompt?.length ?? 0)) / 4).ceil();
    final outTok = (trimmed.length / 4).ceil();
    return AiAdapterCallResult(
      text: trimmed,
      structuredData: request.requireStructuredOutput
          ? _tryParseStructuredJson(trimmed)
          : null,
      inputTokens: inTok,
      outputTokens: outTok,
    );
  }
}
