import 'package:ceila/core/di/injection.dart';
import 'package:ceila/core/security/secure_key_store.dart';
import 'package:ceila/core/theme/app_theme.dart';
import 'package:ceila/features/assistant/data/assistant_orchestrator.dart';
import 'package:ceila/features/assistant/data/assistant_settings_repository.dart';
import 'package:ceila/features/assistant/domain/entities/assistant_config.dart';
import 'package:ceila/features/assistant/presentation/bloc/assistant_bloc.dart';
import 'package:ceila/features/assistant/presentation/bloc/assistant_event_state.dart';
import 'package:ceila/features/assistant/presentation/pages/assistant_settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockOrchestrator extends Mock implements AssistantOrchestrator {}

class _MockBloc extends Mock implements AssistantBloc {}

class _MemoryKeyStore implements SecureKeyStore {
  final Map<String, String> _data = {};
  @override
  Future<void> delete(String key) async => _data.remove(key);
  @override
  Future<String?> read(String key) async => _data[key];
  @override
  Future<void> write(String key, String value) async => _data[key] = value;
}

void main() {
  late AssistantSettingsRepository repository;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    repository = AssistantSettingsRepository(_MemoryKeyStore());
    sl.registerSingleton<AssistantSettingsRepository>(repository);
    sl.registerSingleton<AssistantOrchestrator>(_MockOrchestrator());
  });

  tearDown(() => sl.reset());

  Future<void> saveGemini(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 3000);
    addTearDown(tester.view.reset);
    final bloc = _MockBloc();
    when(() => bloc.state).thenReturn(const AssistantState());
    when(() => bloc.stream).thenAnswer((_) => const Stream.empty());
    await tester.pumpWidget(
      MaterialApp(
        theme: CeilaTheme.light(),
        home: BlocProvider<AssistantBloc>.value(
          value: bloc,
          child: const AssistantSettingsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gemini'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'kunci');
    await tester.tap(find.text('Simpan pengaturan AI'));
    await tester.pumpAndSettle();
  }

  testWidgets('does not turn the AI on without consent', (tester) async {
    await saveGemini(tester);
    expect(find.text('Kirim data ke layanan AI?'), findsOneWidget);

    await tester.tap(find.text('Batal'));
    await tester.pumpAndSettle();

    final config = await repository.loadConfig();
    expect(config.provider, AssistantProviderKind.offline);
  });

  testWidgets('asks for consent once', (tester) async {
    await saveGemini(tester);
    await tester.tap(find.text('Setuju'));
    await tester.pumpAndSettle();
    expect((await repository.loadConfig()).isAiReady, isTrue);

    await tester.tap(find.text('Simpan pengaturan AI'));
    await tester.pumpAndSettle();
    expect(find.text('Kirim data ke layanan AI?'), findsNothing);
  });
}
