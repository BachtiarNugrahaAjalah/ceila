import 'dart:convert';

import 'package:drift/drift.dart' show Value;

import '../../../core/database/app_database.dart';
import '../../../core/database/tables.dart';
import '../../../core/utils/formatters.dart';
import '../../entries/domain/entities/entry_entity.dart';
import '../domain/entities/assistant_config.dart';
import 'assistant_settings_repository.dart';
import 'ceila_tool_registry.dart';
import 'llm_provider.dart';
import 'offline_command_parser.dart';

class AssistantOrchestrator {
  static const _maxToolRounds = 4;

  final AppDatabase _db;
  final AssistantSettingsRepository _settings;
  final LlmProvider _llm;
  final CeilaToolRegistry _tools;
  final DateTime Function() _now;

  AssistantOrchestrator(
    this._db,
    this._settings,
    this._llm,
    this._tools, {
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  Future<void> sendUserMessage(
    String rawText, {
    void Function(String status)? onStatus,
  }) async {
    final text = rawText.trim();
    if (text.isEmpty) return;

    await _db.addChatMessage(role: ChatRole.user, content: text);
    final config = await _settings.loadConfig();
    final apiKey = await _settings.getApiKey(config.provider);

    if (!config.isAiReady || apiKey == null || apiKey.trim().isEmpty) {
      onStatus?.call('Memproses secara lokal...');
      await _handleOffline(text);
      return;
    }

    try {
      await _handleWithLlm(
        config: config,
        apiKey: apiKey.trim(),
        onStatus: onStatus,
      );
    } on LlmException catch (error) {
      // Fall back to the local command parser if the user's message is a
      // structured command; otherwise explain the connection/API issue clearly.
      final handledLocally = await _tryHandleOfflineFallback(
        text,
        fallbackReason: error.message,
      );
      if (!handledLocally) {
        await _db.addChatMessage(
          role: ChatRole.assistant,
          content:
              'Maaf, Ceila belum bisa terhubung ke AI sekarang (${error.message}). '
              'Kalau mau tetap mencatat cepat secara offline, coba format seperti "keluar 25rb kopi" atau "tugas bayar wifi besok 09:00".',
        );
      }
    } on Object {
      await _db.addChatMessage(
        role: ChatRole.assistant,
        content:
            'Maaf, ada kendala saat memproses pesanmu. Cek dulu daftar catatanmu sebelum mengirim ulang.',
      );
      rethrow;
    }
  }

  Future<String> testConnection({
    required AssistantConfig config,
    required String apiKey,
  }) async {
    final response = await _llm.generate(
      config: config,
      apiKey: apiKey.trim(),
      systemPrompt:
          'Kamu adalah Ceila. Balas singkat maksimal 1 kalimat dalam Bahasa Indonesia: "Halo, Ceila siap membantu kamu."',
      messages: const [LlmMessage.user('Tes koneksi')],
      tools: const [],
    );
    return response.text.isEmpty
        ? 'Koneksi berhasil.'
        : response.text;
  }

  Future<void> confirmAction({
    required int messageId,
    required AssistantActionCard card,
    required bool approved,
  }) async {
    final row = await (_db.select(
      _db.chatMessages,
    )..where((t) => t.id.equals(messageId))).getSingleOrNull();
    if (row != null) {
      final cards = AssistantActionCard.decodeList(row.actionSummary);
      final updatedCards = [
        for (final c in cards)
          c == card ? c.copyWith(resolved: true) : c,
      ];
      await (_db.update(
        _db.chatMessages,
      )..where((t) => t.id.equals(messageId))).write(
        ChatMessagesCompanion(
          actionSummary: Value(AssistantActionCard.encodeList(updatedCards)),
        ),
      );
    }

    if (!approved) {
      await _db.addChatMessage(
        role: ChatRole.assistant,
        content: 'Oke, dibatalkan ya. Data kamu tetap aman.',
      );
      return;
    }

    final targetId = card.targetId;
    if (targetId == null) return;
    if (card.kind == 'confirm_delete_entry') {
      await _tools.executeConfirmedDeleteEntry(targetId);
      await _db.addChatMessage(
        role: ChatRole.assistant,
        content: 'Sip, catatan sudah Ceila hapus.',
        actionSummary: AssistantActionCard.encodeList([
          AssistantActionCard(
            kind: 'deleted_entry',
            title: card.title.replaceFirst('Hapus ', '').replaceAll('?', ''),
            subtitle: 'Catatan dihapus',
            targetId: targetId,
            resolved: true,
          ),
        ]),
      );
    } else if (card.kind == 'confirm_update_entry') {
      final updated = await _tools.executeConfirmedUpdateEntry(
        targetId,
        card.changes ?? const {},
      );
      await _db.addChatMessage(
        role: ChatRole.assistant,
        content: updated == null
            ? 'Catatan itu sudah tidak ada, jadi tidak ada yang diubah.'
            : 'Sip, catatan sudah Ceila perbarui.',
        actionSummary: updated == null
            ? null
            : AssistantActionCard.encodeList([
                AssistantActionCard(
                  kind: 'updated_entry',
                  title: updated.title,
                  subtitle: 'Catatan diperbarui',
                  targetId: targetId,
                ),
              ]),
      );
    } else if (card.kind == 'confirm_delete_memory') {
      await _tools.executeConfirmedDeleteMemory(targetId);
      await _db.addChatMessage(
        role: ChatRole.assistant,
        content: 'Oke, memori itu sudah Ceila lupakan.',
        actionSummary: AssistantActionCard.encodeList([
          AssistantActionCard(
            kind: 'deleted_memory',
            title: 'Memori dihapus',
            subtitle: card.subtitle,
            targetId: targetId,
            resolved: true,
          ),
        ]),
      );
    }
  }

  Future<void> _handleWithLlm({
    required AssistantConfig config,
    required String apiKey,
    void Function(String status)? onStatus,
  }) async {
    final now = _now();
    final memories = await _db.getMemories(limit: 20);
    final systemPrompt = _buildSystemPrompt(now, memories);

    final history = await _db.getRecentChatMessages(limit: 14);
    final conversation = <LlmMessage>[
      for (final m in history)
        if (m.role == ChatRole.user)
          LlmMessage.user(m.content)
        else
          LlmMessage.assistant(text: m.content),
    ];

    final emittedCards = <AssistantActionCard>[];
    String finalReply = '';

    for (var round = 0; round < _maxToolRounds; round++) {
      onStatus?.call(
        round == 0 ? 'Ceila sedang berpikir...' : 'Ceila sedang menyusun jawaban...',
      );
      final LlmResponse response;
      try {
        response = await _llm.generate(
          config: config,
          apiKey: apiKey,
          systemPrompt: systemPrompt,
          messages: conversation,
          tools: _tools.definitions,
        );
      } on LlmException catch (error) {
        // Once a tool has acted, falling back to the local parser would run
        // the same request twice.
        if (emittedCards.isEmpty) rethrow;
        finalReply =
            'Koneksi ke AI terputus sebelum Ceila selesai menjawab '
            '(${error.message}). Yang sempat diproses ada di bawah ini.';
        break;
      }

      if (!response.hasToolCalls) {
        finalReply = response.text;
        break;
      }

      conversation.add(
        LlmMessage.assistant(
          text: response.text,
          toolCalls: response.toolCalls,
          providerContent: response.providerContent,
        ),
      );

      for (final call in response.toolCalls) {
        onStatus?.call(_toolStatusLabel(call.name));
        final result = await _tools.execute(
          call.name,
          call.arguments,
          now: now,
        );
        if (result.card != null) {
          emittedCards.add(result.card!);
        }
        conversation.add(
          LlmMessage.tool(
            toolCallId: call.id,
            toolName: call.name,
            resultJson: result.jsonPayload,
          ),
        );
      }
    }

    if (finalReply.trim().isEmpty) {
      finalReply = emittedCards.isNotEmpty
          ? 'Sip, sudah Ceila proses ya!'
          : 'Maaf, Ceila belum dapat jawaban yang jelas. Coba ulangi lagi ya.';
    }

    await _db.addChatMessage(
      role: ChatRole.assistant,
      content: finalReply.trim(),
      actionSummary: AssistantActionCard.encodeList(emittedCards),
    );
  }

  Future<void> _handleOffline(String text) async {
    final handled = await _tryHandleOfflineFallback(text);
    if (!handled) {
      await _db.addChatMessage(
        role: ChatRole.assistant,
        content: OfflineCommandParser.helpHint(),
      );
    }
  }

  Future<bool> _tryHandleOfflineFallback(
    String text, {
    String? fallbackReason,
  }) async {
    final now = _now();
    final parsed = OfflineCommandParser.parse(text, now: now);
    if (parsed == null) return false;

    final notePrefix = fallbackReason == null
        ? ''
        : '(AI sedang tidak terjangkau, diproses lokal)\n';

    switch (parsed) {
      case OfflineAddEntryCommand():
        final res = await _tools.execute('add_entry', {
          'type': parsed.type.name,
          'title': parsed.title,
          if (parsed.amount != null) 'amount': parsed.amount,
          if (parsed.category != null) 'category': parsed.category,
          if (parsed.dueDate != null)
            'due_date': parsed.dueDate!.toIso8601String(),
        }, now: now);
        final reply = switch (parsed.type) {
          EntryKind.expense =>
            '${notePrefix}Sip, Ceila catat pengeluaran ${formatRupiah(parsed.amount ?? 0)} untuk "${parsed.title}".',
          EntryKind.income =>
            '${notePrefix}Mantap, pemasukan ${formatRupiah(parsed.amount ?? 0)} ("${parsed.title}") sudah dicatat.',
          EntryKind.task =>
            '${notePrefix}Oke, tugas "${parsed.title}" (${OfflineCommandParser.formatDueNote(parsed.dueDate)}) sudah masuk daftar kamu.',
          EntryKind.maintenance =>
            '${notePrefix}Catatan perawatan "${parsed.title}" sudah disimpan.',
        };
        await _db.addChatMessage(
          role: ChatRole.assistant,
          content: reply,
          actionSummary: res.card == null
              ? null
              : AssistantActionCard.encodeList([res.card!]),
        );
        return true;

      case OfflineSaveMemoryCommand():
        final res = await _tools.execute('save_memory', {
          'key': parsed.key,
          'content': parsed.content,
          'category': parsed.category.name,
        }, now: now);
        await _db.addChatMessage(
          role: ChatRole.assistant,
          content: '${notePrefix}Siap, Ceila ingat itu: "${parsed.content}".',
          actionSummary: res.card == null
              ? null
              : AssistantActionCard.encodeList([res.card!]),
        );
        return true;

      case OfflineQueryCommand():
        return _runOfflineQuery(parsed.kind, now, notePrefix);
    }
  }

  Future<bool> _runOfflineQuery(
    OfflineQueryKind kind,
    DateTime now,
    String prefix,
  ) async {
    switch (kind) {
      case OfflineQueryKind.financeMonth:
        final res = await _tools.execute(
          'get_finance_summary',
          const {'period': 'month'},
          now: now,
        );
        final data = jsonDecode(res.jsonPayload) as Map<String, dynamic>;
        final income = (data['total_income'] as num).toInt();
        final expense = (data['total_expense'] as num).toInt();
        final balance = (data['balance'] as num).toInt();
        final categories = (data['expense_by_category'] as List)
            .whereType<Map>()
            .take(3)
            .map((c) => '${c['category']}: ${formatRupiah((c['amount'] as num).toInt())}')
            .join(', ');
        final reply = StringBuffer(
          '${prefix}Ringkasan keuangan bulan ini:\n'
          '• Pemasukan: ${formatRupiah(income)}\n'
          '• Pengeluaran: ${formatRupiah(expense)}\n'
          '• Saldo: ${formatRupiah(balance)}',
        );
        if (categories.isNotEmpty) {
          reply.write('\nPengeluaran terbesar: $categories.');
        }
        await _db.addChatMessage(
          role: ChatRole.assistant,
          content: reply.toString(),
        );
        return true;

      case OfflineQueryKind.overdueTasks:
      case OfflineQueryKind.openTasks:
        final onlyOverdue = kind == OfflineQueryKind.overdueTasks;
        final res = await _tools.execute('search_entries', {
          'type': 'task',
          'only_open': true,
          'only_overdue': onlyOverdue,
          'limit': 8,
        }, now: now);
        final data = jsonDecode(res.jsonPayload) as Map<String, dynamic>;
        final items = (data['items'] as List).whereType<Map>().toList();
        if (items.isEmpty) {
          await _db.addChatMessage(
            role: ChatRole.assistant,
            content: onlyOverdue
                ? '${prefix}Aman, tidak ada tugas yang terlambat sekarang.'
                : '${prefix}Semua tugas kamu sudah beres, tidak ada yang masih terbuka.',
          );
          return true;
        }
        final lines = items.map((e) {
          final due = e['dueDate'] is String
              ? DateTime.tryParse(e['dueDate'] as String)
              : null;
          return due == null
              ? '• ${e['title']}'
              : '• ${e['title']} (${formatDateTime(due)})';
        }).join('\n');
        await _db.addChatMessage(
          role: ChatRole.assistant,
          content:
              '$prefix${onlyOverdue ? 'Tugas yang terlambat' : 'Tugas yang belum selesai'} (${items.length}):\n$lines',
        );
        return true;

      case OfflineQueryKind.vehicles:
        final res = await _tools.execute(
          'get_vehicles_status',
          const {},
          now: now,
        );
        final data = jsonDecode(res.jsonPayload) as Map<String, dynamic>;
        final vehicles = (data['vehicles'] as List).whereType<Map>().toList();
        if (vehicles.isEmpty) {
          await _db.addChatMessage(
            role: ChatRole.assistant,
            content: '${prefix}Belum ada kendaraan yang terdaftar di Ceila.',
          );
          return true;
        }
        final buf = StringBuffer('${prefix}Status kendaraan kamu:\n');
        for (final v in vehicles) {
          final due = (v['due_maintenance'] as List).length;
          final soon = (v['approaching_maintenance'] as List).length;
          buf.write('• ${v['name']} (${formatNumber((v['current_km'] as num).toInt())} km)');
          if (due > 0) {
            buf.write(' - $due servis jatuh tempo');
          } else if (soon > 0) {
            buf.write(' - $soon servis mendekati jadwal');
          } else {
            buf.write(' - aman');
          }
          buf.writeln();
        }
        await _db.addChatMessage(
          role: ChatRole.assistant,
          content: buf.toString().trim(),
        );
        return true;
    }
  }

  String _buildSystemPrompt(DateTime now, List<AssistantMemory> memories) {
    final memoryBlock = memories.isEmpty
        ? 'Belum ada memori pribadi tersimpan.'
        : memories.map((m) => '- [${m.category.name}] ${m.content}').join('\n');
    return '''
Kamu adalah Ceila, asisten pribadi pemilik HP ini.
Gaya bicara: santai, akrab, hangat, ringkas, dan praktis dalam Bahasa Indonesia. Panggil dirimu "Ceila" dan pengguna "kamu". Jangan gunakan tanda pisah panjang (em dash).
Waktu lokal sekarang: ${now.toIso8601String()} (${formatDateTime(now)}).

Aturan penting:
1. Selalu gunakan tool lokal yang tersedia untuk membaca atau mengubah data nyata pengguna (tugas, keuangan, kendaraan, memori). Jangan mengarang angka, saldo, atau jadwal.
2. Untuk menghapus catatan atau memori, panggil request_delete_entry atau request_delete_memory lalu minta kamu mengonfirmasi lewat tombol di kartu chat. Perubahan lewat update_entry juga baru disimpan setelah dikonfirmasi. Jangan pernah mengklaim data sudah terhapus atau berubah sebelum dikonfirmasi.
3. Jika pengguna menyebut fakta pribadi penting (kendaraan utama, tanggal gajian, preferensi, kebiasaan), tawarkan atau simpan ke memori lewat save_memory.
4. Jawab ringkas, langsung ke inti, dan format nominal uang sebagai Rupiah (contoh: Rp 25.000).

Memori pribadi tentang pengguna:
$memoryBlock
''';
  }

  String _toolStatusLabel(String toolName) => switch (toolName) {
    'add_entry' => 'Ceila sedang menyimpan catatan...',
    'search_entries' => 'Ceila sedang mencari catatanmu...',
    'complete_task' => 'Ceila sedang menandai tugas selesai...',
    'update_entry' => 'Ceila sedang memperbarui catatan...',
    'get_finance_summary' => 'Ceila sedang menghitung keuanganmu...',
    'get_vehicles_status' => 'Ceila sedang mengecek status kendaraan...',
    'update_vehicle_km' => 'Ceila sedang memperbarui kilometer...',
    'save_memory' => 'Ceila sedang menyimpan memori...',
    'list_memories' => 'Ceila sedang mengingat catatan pribadimu...',
    _ => 'Ceila sedang memproses...',
  };
}
