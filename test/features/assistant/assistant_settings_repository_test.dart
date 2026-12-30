import 'package:ceila/core/security/secure_key_store.dart';
import 'package:ceila/features/assistant/data/assistant_settings_repository.dart';
import 'package:ceila/features/assistant/domain/entities/assistant_config.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('replaces saved models that the providers have retired', () async {
    SharedPreferences.setMockInitialValues({
      'assistant_provider': 'openAiCompatible',
      'assistant_openai_model': 'llama-3.3-70b-versatile',
      'assistant_gemini_model': 'gemini-2.5-flash',
    });
    final repository = AssistantSettingsRepository(AndroidSecureKeyStore());

    expect(
      (await repository.loadConfig()).model,
      AssistantConfig.defaultOpenAiModel,
    );
    await repository.saveConfig(provider: AssistantProviderKind.gemini);
    expect(
      (await repository.loadConfig()).model,
      AssistantConfig.defaultGeminiModel,
    );
  });

  test('keeps a custom model', () async {
    SharedPreferences.setMockInitialValues({
      'assistant_provider': 'gemini',
      'assistant_gemini_model': 'model-pilihanku',
    });
    final repository = AssistantSettingsRepository(AndroidSecureKeyStore());

    expect((await repository.loadConfig()).model, 'model-pilihanku');
  });

  test('only accepts unencrypted base URLs on the local network', () {
    for (final url in [
      'https://api.groq.com/openai/v1',
      'http://localhost:11434/v1',
      'http://192.168.1.5:11434/v1',
      'http://172.20.0.2/v1',
    ]) {
      expect(AssistantConfig.baseUrlError(url), isNull, reason: url);
    }
    for (final url in [
      'http://api.groq.com/openai/v1',
      'http://10.evil.com/v1',
      'http://172.40.0.2/v1',
      'api.groq.com/openai/v1',
      'bukan url',
      '',
    ]) {
      expect(AssistantConfig.baseUrlError(url), isNotNull, reason: url);
    }
  });
}
