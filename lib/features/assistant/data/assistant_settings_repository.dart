import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/security/secure_key_store.dart';
import '../domain/entities/assistant_config.dart';

class AssistantSettingsRepository {
  static const _providerKey = 'assistant_provider';
  static const _geminiModelKey = 'assistant_gemini_model';
  static const _openAiModelKey = 'assistant_openai_model';
  static const _openAiBaseUrlKey = 'assistant_openai_base_url';
  static const _consentKey = 'assistant_data_consent';
  static const _geminiApiKey = 'assistant_gemini_api_key';
  static const _openAiApiKey = 'assistant_openai_api_key';

  final SecureKeyStore _secureStore;

  AssistantSettingsRepository(this._secureStore);

  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  Future<AssistantConfig> loadConfig() async {
    final prefs = await _prefs;
    final rawProvider = prefs.getString(_providerKey);
    final provider = switch (rawProvider) {
      'gemini' => AssistantProviderKind.gemini,
      'openAiCompatible' => AssistantProviderKind.openAiCompatible,
      _ => AssistantProviderKind.offline,
    };
    final model = switch (provider) {
      AssistantProviderKind.gemini =>
        prefs.getString(_geminiModelKey) ?? AssistantConfig.defaultGeminiModel,
      AssistantProviderKind.openAiCompatible =>
        prefs.getString(_openAiModelKey) ?? AssistantConfig.defaultOpenAiModel,
      AssistantProviderKind.offline => AssistantConfig.defaultGeminiModel,
    };
    final baseUrl =
        prefs.getString(_openAiBaseUrlKey) ??
        AssistantConfig.defaultOpenAiBaseUrl;
    final key = await getApiKey(provider);
    return AssistantConfig(
      provider: provider,
      model: AssistantConfig.retiredModels[model] ?? model,
      baseUrl: baseUrl,
      hasApiKey: key != null && key.trim().isNotEmpty,
    );
  }

  Future<void> saveConfig({
    required AssistantProviderKind provider,
    String? model,
    String? baseUrl,
  }) async {
    final prefs = await _prefs;
    await prefs.setString(_providerKey, provider.name);
    if (provider == AssistantProviderKind.gemini &&
        model != null &&
        model.trim().isNotEmpty) {
      await prefs.setString(_geminiModelKey, model.trim());
    } else if (provider == AssistantProviderKind.openAiCompatible) {
      if (model != null && model.trim().isNotEmpty) {
        await prefs.setString(_openAiModelKey, model.trim());
      }
      if (baseUrl != null && baseUrl.trim().isNotEmpty) {
        await prefs.setString(_openAiBaseUrlKey, baseUrl.trim());
      }
    }
  }

  /// Whether the user agreed to send their data to an AI provider.
  Future<bool> hasDataConsent() async =>
      (await _prefs).getBool(_consentKey) ?? false;

  Future<void> saveDataConsent() async =>
      (await _prefs).setBool(_consentKey, true);

  Future<String?> getApiKey(AssistantProviderKind provider) async {
    final secretKey = _secretKeyFor(provider);
    if (secretKey == null) return null;
    return _secureStore.read(secretKey);
  }

  Future<void> saveApiKey(AssistantProviderKind provider, String apiKey) async {
    final secretKey = _secretKeyFor(provider);
    if (secretKey == null) return;
    final trimmed = apiKey.trim();
    if (trimmed.isEmpty) {
      await _secureStore.delete(secretKey);
    } else {
      await _secureStore.write(secretKey, trimmed);
    }
  }

  String? _secretKeyFor(AssistantProviderKind provider) => switch (provider) {
    AssistantProviderKind.gemini => _geminiApiKey,
    AssistantProviderKind.openAiCompatible => _openAiApiKey,
    AssistantProviderKind.offline => null,
  };
}
