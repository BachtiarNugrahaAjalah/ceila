import 'package:ceila/core/database/app_database.dart';
import 'package:ceila/core/database/tables.dart';
import 'package:ceila/core/security/secure_key_store.dart';
import 'package:ceila/features/assistant/data/assistant_orchestrator.dart';
import 'package:ceila/features/assistant/data/assistant_settings_repository.dart';
import 'package:ceila/features/assistant/data/ceila_tool_registry.dart';
import 'package:ceila/features/assistant/data/llm_provider.dart';
import 'package:ceila/features/assistant/domain/entities/assistant_config.dart';
import 'package:ceila/features/entries/data/datasources/entries_local_datasource.dart';
import 'package:ceila/features/entries/data/repositories/entries_repository_impl.dart';
import 'package:ceila/features/reminders/data/reminder_service.dart';
import 'package:ceila/features/settings/data/settings_repository.dart';
import 'package:ceila/features/vehicles/data/repositories/vehicles_repository_impl.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemoryKeyStore implements SecureKeyStore {
  final Map<String, String> _data = {};

  @override
  Future<void> delete(String key) async => _data.remove(key);

  @override
  Future<String?> read(String key) async => _data[key];

  @override
  Future<void> write(String key, String value) async => _data[key] = value;
}

class _FakeLlmProvider implements LlmProvider {
  final List<Future<LlmResponse> Function()> handlers = [];

  @override
  Future<LlmResponse> generate({
    required AssistantConfig config,
    required String apiKey,
    required String systemPrompt,
    required List<LlmMessage> messages,
    required List<LlmToolDefinition> tools,
  }) {
    if (handlers.isEmpty) {
      return Future.value(const LlmResponse(text: 'Halo!'));
    }
    return handlers.removeAt(0)();
  }
}

void main() {
  late AppDatabase db;
  late _MemoryKeyStore keyStore;
  late AssistantSettingsRepository assistantSettings;
  late _FakeLlmProvider llm;
  late AssistantOrchestrator orchestrator;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory());
    keyStore = _MemoryKeyStore();
    assistantSettings = AssistantSettingsRepository(keyStore);
    llm = _FakeLlmProvider();
    final entriesRepo = EntriesRepositoryImpl(EntriesLocalDataSource(db));
    final vehiclesRepo = VehiclesRepositoryImpl(db);
    final reminders = ReminderService(db, SettingsRepository());
    final registry = CeilaToolRegistry(db, entriesRepo, vehiclesRepo, reminders);
    orchestrator = AssistantOrchestrator(
      db,
      assistantSettings,
      llm,
      registry,
      now: () => DateTime(2026, 12, 13, 10, 0),
    );
  });

  tearDown(() async {
    await db.close();
  });

  test('handles offline commands without an API key', () async {
    await orchestrator.sendUserMessage('keluar 30rb makan siang');

    final entries = await db.select(db.entries).get();
    expect(entries, hasLength(1));
    expect(entries.single.amount, 30000);

    final messages = await db.watchChatMessages().first;
    expect(messages, hasLength(2));
    final cards = AssistantActionCard.decodeList(messages.last.actionSummary);
    expect(cards.single.kind, 'saved_entry');
  });

  test('executes LLM tool call loop and persists action summary card', () async {
    await assistantSettings.saveConfig(
      provider: AssistantProviderKind.gemini,
      model: AssistantConfig.defaultGeminiModel,
    );
    await assistantSettings.saveApiKey(AssistantProviderKind.gemini, 'test-key');

    llm.handlers.add(
      () async => const LlmResponse(
        toolCalls: [
          LlmToolCall(
            id: 'c1',
            name: 'add_entry',
            arguments: {
              'type': 'expense',
              'title': 'Kopi susu',
              'amount': 22000,
              'category': 'Makan',
            },
          ),
        ],
      ),
    );
    llm.handlers.add(
      () async => const LlmResponse(
        text: 'Sudah Ceila catat pengeluaran Rp 22.000 untuk Kopi susu ya!',
      ),
    );

    await orchestrator.sendUserMessage('tadi aku beli kopi susu 22rb');

    final entries = await db.select(db.entries).get();
    expect(entries, hasLength(1));
    expect(entries.single.title, 'Kopi susu');

    final messages = await db.watchChatMessages().first;
    expect(messages.last.content, contains('Rp 22.000'));
    final cards = AssistantActionCard.decodeList(messages.last.actionSummary);
    expect(cards.single.kind, 'saved_entry');
  });

  test('requires explicit confirmation before deleting an entry', () async {
    await assistantSettings.saveConfig(provider: AssistantProviderKind.gemini);
    await assistantSettings.saveApiKey(AssistantProviderKind.gemini, 'test-key');

    final entryId = await db.addEntry(
      EntriesCompanion.insert(
        type: EntryType.task,
        title: 'Tugas uji coba',
      ),
    );

    llm.handlers.add(
      () async => LlmResponse(
        toolCalls: [
          LlmToolCall(
            id: 'd1',
            name: 'request_delete_entry',
            arguments: {'id': entryId},
          ),
        ],
      ),
    );
    llm.handlers.add(
      () async => const LlmResponse(
        text: 'Tekan tombol konfirmasi di bawah untuk menghapus ya.',
      ),
    );

    await orchestrator.sendUserMessage('hapus tugas uji coba');

    // Entry must NOT be deleted yet!
    expect(await db.select(db.entries).get(), hasLength(1));

    final messages = await db.watchChatMessages().first;
    final assistantMsg = messages.last;
    final card = AssistantActionCard.decodeList(assistantMsg.actionSummary).single;
    expect(card.needsConfirmation, isTrue);

    await orchestrator.confirmAction(
      messageId: assistantMsg.id,
      card: card,
      approved: true,
    );

    expect(await db.select(db.entries).get(), isEmpty);
  });

  test('falls back to offline command parser when LLM fails', () async {
    await assistantSettings.saveConfig(provider: AssistantProviderKind.gemini);
    await assistantSettings.saveApiKey(AssistantProviderKind.gemini, 'test-key');

    llm.handlers.add(() async => throw const LlmException('Tidak ada internet.'));

    await orchestrator.sendUserMessage('masuk 500rb freelance');

    final entries = await db.select(db.entries).get();
    expect(entries, hasLength(1));
    expect(entries.single.amount, 500000);
    final messages = await db.watchChatMessages().first;
    expect(messages.last.content, contains('diproses lokal'));
  });

  test('does not record twice when the AI fails after saving', () async {
    await assistantSettings.saveConfig(provider: AssistantProviderKind.gemini);
    await assistantSettings.saveApiKey(AssistantProviderKind.gemini, 'test-key');
    llm.handlers.add(
      () async => const LlmResponse(
        toolCalls: [
          LlmToolCall(
            id: 'c1',
            name: 'add_entry',
            arguments: {'type': 'expense', 'title': 'Kopi', 'amount': 25000},
          ),
        ],
      ),
    );
    llm.handlers.add(() async => throw const LlmException('Waktu habis.'));

    await orchestrator.sendUserMessage('keluar 25rb kopi');

    expect(await db.select(db.entries).get(), hasLength(1));
    final reply = (await db.watchChatMessages().first).last;
    expect(reply.role, ChatRole.assistant);
    expect(reply.content, contains('Waktu habis.'));
    final cards = AssistantActionCard.decodeList(reply.actionSummary);
    expect(cards.single.kind, 'saved_entry');
  });

  group('AI changes', () {
    Future<void> askTool(String name, Map<String, dynamic> arguments) async {
      await assistantSettings.saveConfig(
        provider: AssistantProviderKind.gemini,
      );
      await assistantSettings.saveApiKey(AssistantProviderKind.gemini, 'k');
      llm.handlers
        ..add(
          () async => LlmResponse(
            toolCalls: [LlmToolCall(id: 'x', name: name, arguments: arguments)],
          ),
        )
        ..add(() async => const LlmResponse(text: 'Oke.'));
      await orchestrator.sendUserMessage('tolong');
    }

    Future<int> addCoffee() => db.addEntry(
      EntriesCompanion.insert(
        type: EntryType.expense,
        title: 'Kopi',
        amount: const Value(25000),
      ),
    );

    test('update an entry only after confirmation', () async {
      final id = await addCoffee();
      await askTool('update_entry', {'id': id, 'amount': 50000});
      expect((await db.select(db.entries).getSingle()).amount, 25000);

      final message = (await db.watchChatMessages().first).last;
      final card = AssistantActionCard.decodeList(message.actionSummary).single;
      expect(card.needsConfirmation, isTrue);
      expect(card.subtitle, contains('Rp 25.000'));
      expect(card.subtitle, contains('Rp 50.000'));

      await orchestrator.confirmAction(
        messageId: message.id,
        card: card,
        approved: true,
      );
      final entry = await db.select(db.entries).getSingle();
      expect(entry.amount, 50000);
      expect(entry.title, 'Kopi');
    });

    test('leave the entry alone when the update is rejected', () async {
      final id = await addCoffee();
      await askTool('update_entry', {'id': id, 'title': 'Teh'});
      final message = (await db.watchChatMessages().first).last;

      await orchestrator.confirmAction(
        messageId: message.id,
        card: AssistantActionCard.decodeList(message.actionSummary).single,
        approved: false,
      );

      expect((await db.select(db.entries).getSingle()).title, 'Kopi');
    });

    test('are refused for a vehicle that does not exist', () async {
      await askTool('update_vehicle_km', {'vehicle_id': 99, 'current_km': 5});
      await askTool('add_entry', {
        'type': 'maintenance',
        'title': 'Oli',
        'vehicle_id': 99,
      });

      expect(await db.select(db.entries).get(), isEmpty);
      final messages = await db.watchChatMessages().first;
      expect(messages, hasLength(4));
      expect(messages.map((m) => m.actionSummary), everyElement(isNull));
    });
  });

  test('tells the user when something unexpected goes wrong', () async {
    await assistantSettings.saveConfig(provider: AssistantProviderKind.gemini);
    await assistantSettings.saveApiKey(AssistantProviderKind.gemini, 'k');
    llm.handlers.add(() async => throw StateError('rusak'));

    await expectLater(
      orchestrator.sendUserMessage('halo'),
      throwsA(isA<StateError>()),
    );

    final last = (await db.watchChatMessages().first).last;
    expect(last.role, ChatRole.assistant);
    expect(last.content, contains('kendala'));
  });
}
