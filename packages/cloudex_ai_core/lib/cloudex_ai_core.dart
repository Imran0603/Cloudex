/// CloudeX AI Core v1.0.0
///
/// Independent, product-agnostic multi-provider AI infrastructure library.
/// Consumed by CloudeX Cloud, Cloudearn, Cloudhat, CloudeX Task, or any
/// self-hosted / open-source client without duplicating provider integrations.
library cloudex_ai_core;

export 'src/models/ai_models.dart';
export 'src/security/ai_vault_crypto.dart';
export 'src/providers/ai_provider_adapter.dart';
export 'src/providers/builtin_adapters.dart';
export 'src/registry/ai_registry.dart';
export 'src/router/ai_model_router.dart';
export 'src/vault/ai_credential_vault.dart';
export 'src/usage/ai_usage_tracker.dart';
export 'src/memory/ai_shared_brain.dart';
export 'src/cloudex_ai_core_client.dart';
