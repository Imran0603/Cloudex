# CloudeX AI Core & CloudeX Task Architecture Guide

## 1. Architectural Boundaries

The CloudeX ecosystem separates shared AI infrastructure from product applications:

- **CloudeX AI Core (`packages/cloudex_ai_core`)**: Standalone, pure-Dart reusable library with zero dependency on Flutter UI, CloudeX Cloud, Cloudearn, Cloudhat, or CloudeX Task.
- **App Host (`lib/services/cloudex_ai_hub.dart` + `lib/screens/ai_core_settings_screen.dart`)**: Hosts the single `CloudexAiCore` instance under the user's CloudeX account settings, persists credentials in hardware-backed `FlutterSecureStorage`, and synchronizes zero-knowledge encrypted envelopes to `system/ai_vault_v1.enc.json`.
- **CloudeX Task (`lib/task/`)**: Separate personal productivity and project management product. Consumes `CloudexAiCore` via `CloudexAiHub` and integrates with CloudeX Cloud, Cloudearn, and Cloudhat through controlled reference bridges.

## 2. CloudeX AI Core Modules

| Module | Location | Responsibility |
| --- | --- | --- |
| Models & Contracts | `packages/cloudex_ai_core/lib/src/models/ai_models.dart` | Versioned request, response, model spec, credential, budget, usage, and security event types |
| Crypto & SSRF Guard | `packages/cloudex_ai_core/lib/src/security/ai_vault_crypto.dart` | PBKDF2-HMAC-SHA256 + `CLDXAIV1` authenticated encryption, secret redaction, SSRF endpoint validator |
| Provider Adapters | `packages/cloudex_ai_core/lib/src/providers/builtin_adapters.dart` | Modular adapters for Google Gemini, OpenAI, Anthropic, Groq, OpenRouter, Ollama, and Custom OpenAI-compatible endpoints |
| Provider / Model / Capability Registry | `packages/cloudex_ai_core/lib/src/registry/ai_registry.dart` | Single registration point for new providers and capability matching |
| Intelligent Model Router | `packages/cloudex_ai_core/lib/src/router/ai_model_router.dart` | Automatic model selection by task type, modality, context window, quality tier, health, budget, paid-provider policy, and privacy constraints |
| Encrypted Credential Vault | `packages/cloudex_ai_core/lib/src/vault/ai_credential_vault.dart` | Multi-provider, multi-key management, primary selection, rotation, revocation, device authorization, audit log |
| Usage & Cost Tracker | `packages/cloudex_ai_core/lib/src/usage/ai_usage_tracker.dart` | Centralized request/token tracking, clearly labeled estimated vs provider-reported cost, monthly budget alerts |
| Unified SDK Client | `packages/cloudex_ai_core/lib/src/cloudex_ai_core_client.dart` | `generateText`, `summarize`, `classify`, `reason`, `analyzeImage`, `analyzeDocument`, `generateStructuredData`, `generateQuiz`, `executeWorkflow` with automatic fallback and key rotation |

### Adding a New AI Provider

1. Implement `AiProviderAdapter` inside `packages/cloudex_ai_core`.
2. Register the adapter once in `AiProviderRegistry`.
3. Every product (CloudeX Cloud, Cloudearn, Cloudhat, CloudeX Task) automatically gains access to the new provider and its capabilities without any product-side changes.

## 3. Security & Connection Modes

1. **Client-side BYOK**: Device communicates directly with provider APIs. Servers never receive plaintext keys, while the local app runtime holds active keys in memory/secure storage.
2. **Hosted AI Gateway**: Requests route through a managed backend with encrypted-at-rest credentials, strict user isolation, and auditable access logs.
3. **Self-hosted AI Gateway**: Users operate their own gateway so provider credentials stay inside their infrastructure.
4. **Zero-Knowledge Sync (`CLDXAIV1`)**: Encrypted with PBKDF2-HMAC-SHA256 (12,000 iterations) + random 16-byte salt/nonce + HMAC-SHA256 authentication tag. Tampering or wrong passphrases fail verification immediately.
5. **SSRF Protection**: Custom remote endpoints must use HTTPS and cannot target loopback, cloud metadata (`169.254.169.254`), or private RFC1918 IP ranges (only local `ollama` permits loopback).

## 4. CloudeX Task Architecture

- **Models (`lib/task/models/task_models.dart`)**: `TaskItem`, `TaskProject`, `TaskGoal`, `TaskMilestone`, `FocusSession`, `TaskAutomationRule`, `AutomationExecutionLog`, `TaskAttachmentRef`, `TaskDependency`, `TaskRecurrence`.
- **Engines (`lib/task/engines/`)**:
  - `TaskDependencyEngine`: DFS cycle detection and incomplete blocker tracking.
  - `TaskRecurrenceEngine`: Daily, weekly, monthly, yearly, selected weekdays, custom intervals, and completion-based recurrence.
  - `TaskScheduleEngine`: Overlapping time-block conflict detection.
  - `TaskAnalyticsEngine`: Real computed completion rate, overdue count, estimated vs actual minutes, focus session statistics, and project progress.
  - `TaskAiAssistant`: Uses `CloudexAiCore` exclusively; all AI outputs are tagged draft proposals requiring explicit user approval, paired with workspace undo.
- **Persistence & Sync (`lib/task/services/task_store.dart`)**: Local `SharedPreferences` persistence + debounced cloud sync to `system/cloudex_tasks_v1.json` (hidden from user file browser by `CloudState.isSystemInternalFile`).
- **Ecosystem Bridges**:
  - **CloudeX Cloud**: `attachCloudFileRef` links files by reference without duplicating storage and blocks Private Vault files.
  - **Cloudearn**: `createTaskFromCloudearnActivity` creates personal study follow-up tasks while keeping XP and academic progress inside Cloudearn.
  - **Cloudhat**: `createTaskFromCloudhatMessage` captures authorized messages into the task inbox while keeping messaging inside Cloudhat.
