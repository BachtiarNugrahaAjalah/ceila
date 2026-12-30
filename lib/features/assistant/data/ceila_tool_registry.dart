import 'dart:convert';

import '../../../core/database/app_database.dart';
import '../../../core/database/tables.dart';
import '../../../core/utils/formatters.dart';
import '../../entries/domain/entities/entry_entity.dart';
import '../../entries/domain/repositories/entries_repository.dart';
import '../../reminders/data/reminder_service.dart';
import '../../vehicles/domain/repositories/vehicles_repository.dart';
import '../domain/entities/assistant_config.dart';
import 'llm_provider.dart';

class ToolExecutionResult {
  final String jsonPayload;
  final AssistantActionCard? card;

  const ToolExecutionResult({required this.jsonPayload, this.card});
}

class CeilaToolRegistry {
  final AppDatabase _db;
  final EntriesRepository _entriesRepo;
  final VehiclesRepository _vehiclesRepo;
  final ReminderService _reminders;

  CeilaToolRegistry(
    this._db,
    this._entriesRepo,
    this._vehiclesRepo,
    this._reminders,
  );

  List<LlmToolDefinition> get definitions => const [
    LlmToolDefinition(
      name: 'add_entry',
      description:
          'Menambah catatan baru di Ceila (task, income, expense, atau maintenance).',
      parameters: {
        'type': 'object',
        'properties': {
          'type': {
            'type': 'string',
            'enum': ['task', 'income', 'expense', 'maintenance'],
            'description': 'Jenis catatan.',
          },
          'title': {'type': 'string', 'description': 'Judul singkat (1-120 karakter).'},
          'note': {'type': 'string', 'description': 'Catatan tambahan opsional.'},
          'due_date': {
            'type': 'string',
            'description': 'Tanggal & jam ISO-8601 lokal (misal 2026-12-14T09:00:00), opsional.',
          },
          'reminder_mode': {
            'type': 'string',
            'enum': ['repeatReminder', 'recurringTask'],
          },
          'recurrence_rule': {
            'type': 'string',
            'enum': ['daily', 'weekly', 'monthly'],
          },
          'amount': {
            'type': 'integer',
            'description': 'Nominal Rupiah bulat (wajib untuk income/expense).',
          },
          'category': {'type': 'string', 'description': 'Kategori keuangan opsional.'},
          'vehicle_id': {'type': 'integer', 'description': 'ID kendaraan opsional.'},
          'odometer_km': {'type': 'integer', 'description': 'Kilometer saat servis.'},
          'next_km': {'type': 'integer', 'description': 'Target km servis berikutnya.'},
        },
        'required': ['type', 'title'],
      },
    ),
    LlmToolDefinition(
      name: 'search_entries',
      description:
          'Mencari dan melihat daftar catatan berdasarkan tipe, kata kunci, atau status.',
      parameters: {
        'type': 'object',
        'properties': {
          'type': {
            'type': 'string',
            'enum': ['all', 'task', 'income', 'expense', 'maintenance'],
          },
          'query': {'type': 'string', 'description': 'Kata kunci judul/catatan.'},
          'only_open': {
            'type': 'boolean',
            'description': 'Jika true, hanya tampilkan tugas/jadwal yang belum selesai.',
          },
          'only_overdue': {
            'type': 'boolean',
            'description': 'Jika true, hanya tampilkan tugas yang terlambat.',
          },
          'limit': {'type': 'integer', 'description': 'Maksimum jumlah hasil (default 15).'},
        },
      },
    ),
    LlmToolDefinition(
      name: 'complete_task',
      description:
          'Menandai tugas selesai berdasarkan id (otomatis membuat jadwal berikutnya jika tugas rutin).',
      parameters: {
        'type': 'object',
        'properties': {
          'id': {'type': 'integer', 'description': 'ID entri tugas.'},
        },
        'required': ['id'],
      },
    ),
    LlmToolDefinition(
      name: 'update_entry',
      description:
          'Mengusulkan perubahan judul, nominal, kategori, tenggat, atau catatan dari entri yang sudah ada. Perubahan baru disimpan setelah pengguna menekan konfirmasi.',
      parameters: {
        'type': 'object',
        'properties': {
          'id': {'type': 'integer', 'description': 'ID entri yang akan diubah.'},
          'title': {'type': 'string'},
          'note': {'type': 'string'},
          'amount': {'type': 'integer'},
          'category': {'type': 'string'},
          'due_date': {'type': 'string'},
        },
        'required': ['id'],
      },
    ),
    LlmToolDefinition(
      name: 'request_delete_entry',
      description:
          'Meminta konfirmasi pengguna sebelum menghapus catatan. Jangan pernah menganggap entri sudah terhapus sebelum pengguna menekan konfirmasi.',
      parameters: {
        'type': 'object',
        'properties': {
          'id': {'type': 'integer', 'description': 'ID entri yang akan dihapus.'},
        },
        'required': ['id'],
      },
    ),
    LlmToolDefinition(
      name: 'get_finance_summary',
      description:
          'Menghitung ringkasan pemasukan, pengeluaran, saldo, dan rincian pengeluaran per kategori.',
      parameters: {
        'type': 'object',
        'properties': {
          'period': {
            'type': 'string',
            'enum': ['today', 'week', 'month', 'last_month', 'all'],
            'description': 'Rentang waktu ringkasan.',
          },
        },
      },
    ),
    LlmToolDefinition(
      name: 'get_vehicles_status',
      description:
          'Melihat daftar kendaraan, odometer saat ini, serta jadwal servis yang jatuh tempo atau mendekati jadwal.',
      parameters: {'type': 'object', 'properties': {}},
    ),
    LlmToolDefinition(
      name: 'update_vehicle_km',
      description: 'Memperbarui kilometer (odometer) sebuah kendaraan.',
      parameters: {
        'type': 'object',
        'properties': {
          'vehicle_id': {'type': 'integer'},
          'current_km': {'type': 'integer'},
        },
        'required': ['vehicle_id', 'current_km'],
      },
    ),
    LlmToolDefinition(
      name: 'save_memory',
      description:
          'Menyimpan fakta, kebiasaan, atau preferensi pribadi pengguna agar diingat Ceila di percakapan berikutnya.',
      parameters: {
        'type': 'object',
        'properties': {
          'key': {
            'type': 'string',
            'description': 'Kunci singkat unik (mis. motor_utama, tanggal_gajian).',
          },
          'content': {
            'type': 'string',
            'description': 'Isi fakta atau preferensi (maks 280 karakter).',
          },
          'category': {
            'type': 'string',
            'enum': ['preference', 'fact', 'habit', 'finance', 'vehicle'],
          },
        },
        'required': ['key', 'content'],
      },
    ),
    LlmToolDefinition(
      name: 'list_memories',
      description: 'Melihat daftar memori pribadi yang tersimpan di Ceila.',
      parameters: {'type': 'object', 'properties': {}},
    ),
    LlmToolDefinition(
      name: 'request_delete_memory',
      description: 'Meminta konfirmasi pengguna sebelum menghapus suatu memori pribadi.',
      parameters: {
        'type': 'object',
        'properties': {
          'id': {'type': 'integer', 'description': 'ID memori.'},
        },
        'required': ['id'],
      },
    ),
  ];

  Future<ToolExecutionResult> execute(
    String name,
    Map<String, dynamic> args, {
    DateTime? now,
  }) async {
    final current = now ?? DateTime.now();
    switch (name) {
      case 'add_entry':
        return _addEntry(args, current);
      case 'search_entries':
        return _searchEntries(args, current);
      case 'complete_task':
        return _completeTask(args);
      case 'update_entry':
        return _updateEntry(args);
      case 'request_delete_entry':
        return _requestDeleteEntry(args);
      case 'get_finance_summary':
        return _getFinanceSummary(args, current);
      case 'get_vehicles_status':
        return _getVehiclesStatus(current);
      case 'update_vehicle_km':
        return _updateVehicleKm(args);
      case 'save_memory':
        return _saveMemory(args);
      case 'list_memories':
        return _listMemories();
      case 'request_delete_memory':
        return _requestDeleteMemory(args);
      default:
        return ToolExecutionResult(
          jsonPayload: jsonEncode({'error': 'Tool tidak dikenal: $name'}),
        );
    }
  }

  Future<ToolExecutionResult> _addEntry(
    Map<String, dynamic> args,
    DateTime now,
  ) async {
    final type = _parseEntryKind(args['type']);
    final rawTitle = args['title'];
    if (type == null || rawTitle is! String || rawTitle.trim().isEmpty) {
      return ToolExecutionResult(
        jsonPayload: jsonEncode({'error': 'Tipe dan judul wajib diisi.'}),
      );
    }
    final title = rawTitle.trim().length > 120
        ? rawTitle.trim().substring(0, 120)
        : rawTitle.trim();
    final amount = _asInt(args['amount']);
    if ((type == EntryKind.income || type == EntryKind.expense) &&
        (amount == null || amount <= 0)) {
      return ToolExecutionResult(
        jsonPayload: jsonEncode({'error': 'Nominal Rupiah harus lebih dari 0.'}),
      );
    }
    final dueDate = args['due_date'] is String
        ? DateTime.tryParse(args['due_date'] as String)
        : null;
    final reminderMode = switch (args['reminder_mode']) {
      'recurringTask' => TaskReminderMode.recurringTask,
      'repeatReminder' => TaskReminderMode.repeatReminder,
      _ => type == EntryKind.task ? TaskReminderMode.repeatReminder : null,
    };
    final recurrenceRule = switch (args['recurrence_rule']) {
      'daily' => TaskRecurrence.daily,
      'weekly' => TaskRecurrence.weekly,
      'monthly' => TaskRecurrence.monthly,
      _ => null,
    };

    final requestedVehicleId = _asInt(args['vehicle_id']);
    if (requestedVehicleId != null &&
        !await _vehicleExists(requestedVehicleId)) {
      return ToolExecutionResult(
        jsonPayload: jsonEncode({
          'error': 'Kendaraan #$requestedVehicleId tidak ditemukan.',
        }),
      );
    }

    final entry = EntryEntity(
      type: type,
      title: title,
      note: _asText(args['note']),
      createdAt: now,
      dueDate: dueDate,
      reminderMode: reminderMode,
      recurrenceRule: reminderMode == TaskReminderMode.recurringTask
          ? recurrenceRule
          : null,
      amount: amount,
      category: _asText(args['category']),
      vehicleId: requestedVehicleId,
      odometerKm: _asInt(args['odometer_km']),
      nextKm: _asInt(args['next_km']),
    );

    final id = await _entriesRepo.addEntry(entry);
    try {
      await _reminders.scheduleForEntry(entry.copyWith(id: id));
    } on Object {
      // Ignore platform reminder errors in non-Android/test environments.
    }

    if (type == EntryKind.maintenance && entry.odometerKm != null) {
      final vehicleId =
          entry.vehicleId ?? (await _vehiclesRepo.getDefaultVehicle()).id;
      final vehicles = await _vehiclesRepo.watchVehicles().first;
      for (final v in vehicles) {
        if (v.id == vehicleId && entry.odometerKm! > v.currentKm) {
          await _vehiclesRepo.updateKm(vehicleId, entry.odometerKm!);
          break;
        }
      }
    }

    final subtitle = switch (type) {
      EntryKind.income => 'Pemasukan • ${formatRupiah(amount ?? 0)}',
      EntryKind.expense => 'Pengeluaran • ${formatRupiah(amount ?? 0)}',
      EntryKind.task =>
        dueDate == null ? 'Tugas' : 'Tenggat ${formatDateTime(dueDate)}',
      EntryKind.maintenance => [
        if (dueDate != null) 'Jadwal ${formatDateTime(dueDate)}',
        if (entry.nextKm != null) 'Berikutnya ${formatNumber(entry.nextKm!)} km',
      ].join(' • '),
    };

    return ToolExecutionResult(
      jsonPayload: jsonEncode({
        'ok': true,
        'id': id,
        'type': type.name,
        'title': title,
        'amount': amount,
        'dueDate': dueDate?.toIso8601String(),
      }),
      card: AssistantActionCard(
        kind: 'saved_entry',
        title: title,
        subtitle: subtitle.isEmpty ? 'Perawatan kendaraan' : subtitle,
        targetId: id,
      ),
    );
  }

  Future<ToolExecutionResult> _searchEntries(
    Map<String, dynamic> args,
    DateTime now,
  ) async {
    final rawType = args['type'];
    final types = switch (rawType) {
      'task' => const [EntryKind.task],
      'income' => const [EntryKind.income],
      'expense' => const [EntryKind.expense],
      'maintenance' => const [EntryKind.maintenance],
      _ => null,
    };
    final query = _asText(args['query']);
    final onlyOpen = args['only_open'] == true;
    final onlyOverdue = args['only_overdue'] == true;
    final limit = (_asInt(args['limit']) ?? 15).clamp(1, 30);

    var items = await _entriesRepo
        .watchEntries(WatchEntriesParams(types: types, query: query))
        .first;
    if (onlyOpen) {
      items = items.where((e) => !e.isDone).toList();
    }
    if (onlyOverdue) {
      items = items
          .where(
            (e) =>
                e.type == EntryKind.task &&
                !e.isDone &&
                e.dueDate != null &&
                e.dueDate!.isBefore(now),
          )
          .toList();
    }
    final sliced = items.take(limit).toList();
    return ToolExecutionResult(
      jsonPayload: jsonEncode({
        'count': sliced.length,
        'total_matching': items.length,
        'items': [
          for (final e in sliced)
            {
              'id': e.id,
              'type': e.type.name,
              'title': e.title,
              'isDone': e.isDone,
              if (e.amount != null) 'amount': e.amount,
              if (e.category != null) 'category': e.category,
              if (e.dueDate != null) 'dueDate': e.dueDate!.toIso8601String(),
              if (e.note != null) 'note': e.note,
            },
        ],
      }),
    );
  }

  Future<ToolExecutionResult> _completeTask(Map<String, dynamic> args) async {
    final id = _asInt(args['id']);
    if (id == null) {
      return ToolExecutionResult(
        jsonPayload: jsonEncode({'error': 'ID tugas tidak valid.'}),
      );
    }
    final all = await _entriesRepo.watchEntries(const WatchEntriesParams()).first;
    EntryEntity? target;
    for (final e in all) {
      if (e.id == id) {
        target = e;
        break;
      }
    }
    if (target == null) {
      return ToolExecutionResult(
        jsonPayload: jsonEncode({'error': 'Tugas dengan ID $id tidak ditemukan.'}),
      );
    }
    final spawned = await _entriesRepo.setTaskDone(id, true);
    try {
      await _reminders.cancel(id);
      if (spawned != null) {
        await _reminders.scheduleForEntry(spawned);
      }
    } on Object {
      // Ignore platform reminder errors in tests.
    }

    return ToolExecutionResult(
      jsonPayload: jsonEncode({
        'ok': true,
        'id': id,
        'title': target.title,
        if (spawned != null) 'next_due_date': spawned.dueDate?.toIso8601String(),
      }),
      card: AssistantActionCard(
        kind: 'completed_task',
        title: target.title,
        subtitle: spawned?.dueDate != null
            ? 'Selesai • Jadwal berikutnya ${formatDateTime(spawned!.dueDate!)}'
            : 'Tugas ditandai selesai',
        targetId: id,
      ),
    );
  }

  Future<ToolExecutionResult> _updateEntry(Map<String, dynamic> args) async {
    final id = _asInt(args['id']);
    if (id == null) {
      return ToolExecutionResult(
        jsonPayload: jsonEncode({'error': 'ID entri tidak valid.'}),
      );
    }
    final existing = await _findEntry(id);
    if (existing == null) {
      return ToolExecutionResult(
        jsonPayload: jsonEncode({'error': 'Entri #$id tidak ditemukan.'}),
      );
    }
    final title = _asText(args['title']);
    final note = _asText(args['note']);
    final amount = _asInt(args['amount']);
    final category = _asText(args['category']);
    final rawDueDate = _asText(args['due_date']);
    final dueDate = rawDueDate == null ? null : DateTime.tryParse(rawDueDate);
    if ((title != null && title.length > 120) ||
        (amount != null && amount <= 0) ||
        (rawDueDate != null && dueDate == null)) {
      return ToolExecutionResult(
        jsonPayload: jsonEncode({
          'error':
              'Judul maksimal 120 karakter, nominal lebih dari 0, dan tenggat berformat ISO-8601.',
        }),
      );
    }
    final changes = <String, dynamic>{
      'title': ?title,
      'note': ?note,
      'amount': ?amount,
      'category': ?category,
      if (dueDate != null) 'due_date': dueDate.toIso8601String(),
    };
    if (changes.isEmpty) {
      return ToolExecutionResult(
        jsonPayload: jsonEncode({'error': 'Tidak ada perubahan yang diminta.'}),
      );
    }
    String change(String label, String? before, String after) =>
        '$label: ${before ?? '-'} → $after';
    return ToolExecutionResult(
      jsonPayload: jsonEncode({
        'requires_confirmation': true,
        'id': id,
        'changes': changes,
        'message':
            'Perubahan BELUM disimpan. Minta pengguna menekan tombol Simpan perubahan pada kartu di chat.',
      }),
      card: AssistantActionCard(
        kind: 'confirm_update_entry',
        title: 'Ubah "${existing.title}"?',
        subtitle: [
          if (title != null) change('Judul', existing.title, title),
          if (amount != null)
            change(
              'Nominal',
              existing.amount == null ? null : formatRupiah(existing.amount!),
              formatRupiah(amount),
            ),
          if (category != null) change('Kategori', existing.category, category),
          if (dueDate != null)
            change(
              'Tenggat',
              existing.dueDate == null
                  ? null
                  : formatDateTime(existing.dueDate!),
              formatDateTime(dueDate),
            ),
          if (note != null) change('Catatan', existing.note, note),
        ].join('\n'),
        targetId: id,
        changes: changes,
      ),
    );
  }

  Future<EntryEntity?> _findEntry(int id) async {
    final all = await _entriesRepo
        .watchEntries(const WatchEntriesParams())
        .first;
    for (final entry in all) {
      if (entry.id == id) return entry;
    }
    return null;
  }

  Future<bool> _vehicleExists(int id) async {
    final vehicles = await _vehiclesRepo.watchVehicles().first;
    return vehicles.any((v) => v.id == id);
  }

  /// Applies the [changes] of a confirmed `confirm_update_entry` card.
  /// Returns `null` when the entry no longer exists.
  Future<EntryEntity?> executeConfirmedUpdateEntry(
    int id,
    Map<String, dynamic> changes,
  ) async {
    final existing = await _findEntry(id);
    if (existing == null) return null;
    final dueDate = _asText(changes['due_date']);
    final updated = existing.copyWith(
      title: _asText(changes['title']),
      note: _asText(changes['note']),
      amount: _asInt(changes['amount']),
      category: _asText(changes['category']),
      dueDate: dueDate == null ? null : DateTime.tryParse(dueDate),
    );
    await _entriesRepo.updateEntry(updated);
    try {
      await _reminders.cancel(id);
      await _reminders.scheduleForEntry(updated);
    } on Object {
      // Ignore platform reminder errors in tests.
    }
    return updated;
  }

  Future<ToolExecutionResult> _requestDeleteEntry(
    Map<String, dynamic> args,
  ) async {
    final id = _asInt(args['id']);
    if (id == null) {
      return ToolExecutionResult(
        jsonPayload: jsonEncode({'error': 'ID entri tidak valid.'}),
      );
    }
    final all = await _entriesRepo.watchEntries(const WatchEntriesParams()).first;
    EntryEntity? target;
    for (final e in all) {
      if (e.id == id) {
        target = e;
        break;
      }
    }
    if (target == null) {
      return ToolExecutionResult(
        jsonPayload: jsonEncode({'error': 'Entri #$id tidak ditemukan.'}),
      );
    }
    return ToolExecutionResult(
      jsonPayload: jsonEncode({
        'requires_confirmation': true,
        'id': id,
        'title': target.title,
        'message':
            'Minta pengguna menekan tombol Konfirmasi hapus pada kartu di chat.',
      }),
      card: AssistantActionCard(
        kind: 'confirm_delete_entry',
        title: 'Hapus "${target.title}"?',
        subtitle: 'Konfirmasi untuk menghapus catatan ini secara permanen.',
        targetId: id,
      ),
    );
  }

  Future<ToolExecutionResult> _getFinanceSummary(
    Map<String, dynamic> args,
    DateTime now,
  ) async {
    final period = args['period'] is String ? args['period'] as String : 'month';
    final entries = await _entriesRepo
        .watchEntries(
          const WatchEntriesParams(types: [EntryKind.income, EntryKind.expense]),
        )
        .first;
    final filtered = entries.where((e) => _inPeriod(e.createdAt, period, now));
    var income = 0;
    var expense = 0;
    final expenseByCategory = <String, int>{};

    for (final e in filtered) {
      final amount = e.amount ?? 0;
      if (e.type == EntryKind.income) {
        income += amount;
      } else {
        expense += amount;
        final cat = (e.category == null || e.category!.trim().isEmpty)
            ? 'Lainnya'
            : e.category!.trim();
        expenseByCategory[cat] = (expenseByCategory[cat] ?? 0) + amount;
      }
    }
    final sortedCategories = expenseByCategory.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return ToolExecutionResult(
      jsonPayload: jsonEncode({
        'period': period,
        'total_income': income,
        'total_expense': expense,
        'balance': income - expense,
        'expense_by_category': [
          for (final entry in sortedCategories)
            {'category': entry.key, 'amount': entry.value},
        ],
      }),
    );
  }

  Future<ToolExecutionResult> _getVehiclesStatus(DateTime now) async {
    final vehicles = await _vehiclesRepo.watchVehicles().first;
    final maintEntries = await _entriesRepo
        .watchEntries(const WatchEntriesParams(types: [EntryKind.maintenance]))
        .first;
    final result = [
      for (final v in vehicles)
        {
          'id': v.id,
          'name': v.name,
          'current_km': v.currentKm,
          'is_default': v.isDefault,
          'due_maintenance': [
            for (final e in maintEntries.where(
              (m) =>
                  m.vehicleId == v.id &&
                  m.isMaintenanceDue(vehicleCurrentKm: v.currentKm, now: now),
            ))
              {
                'id': e.id,
                'title': e.title,
                'due_date': e.dueDate?.toIso8601String(),
                'next_km': e.nextKm,
              },
          ],
          'approaching_maintenance': [
            for (final e in maintEntries.where(
              (m) =>
                  m.vehicleId == v.id &&
                  m.isMaintenanceApproaching(
                    vehicleCurrentKm: v.currentKm,
                    now: now,
                  ),
            ))
              {
                'id': e.id,
                'title': e.title,
                'due_date': e.dueDate?.toIso8601String(),
                'next_km': e.nextKm,
              },
          ],
        },
    ];
    return ToolExecutionResult(jsonPayload: jsonEncode({'vehicles': result}));
  }

  Future<ToolExecutionResult> _updateVehicleKm(
    Map<String, dynamic> args,
  ) async {
    final vehicleId = _asInt(args['vehicle_id']);
    final currentKm = _asInt(args['current_km']);
    if (vehicleId == null || currentKm == null || currentKm < 0) {
      return ToolExecutionResult(
        jsonPayload: jsonEncode({'error': 'ID kendaraan atau km tidak valid.'}),
      );
    }
    if (!await _vehicleExists(vehicleId)) {
      return ToolExecutionResult(
        jsonPayload: jsonEncode({
          'error': 'Kendaraan #$vehicleId tidak ditemukan.',
        }),
      );
    }
    await _vehiclesRepo.updateKm(vehicleId, currentKm);
    return ToolExecutionResult(
      jsonPayload: jsonEncode({
        'ok': true,
        'vehicle_id': vehicleId,
        'current_km': currentKm,
      }),
      card: AssistantActionCard(
        kind: 'updated_km',
        title: 'Odometer diperbarui',
        subtitle: '${formatNumber(currentKm)} km',
        targetId: vehicleId,
      ),
    );
  }

  Future<ToolExecutionResult> _saveMemory(Map<String, dynamic> args) async {
    final rawKey = _asText(args['key']);
    final rawContent = _asText(args['content']);
    if (rawKey == null || rawContent == null) {
      return ToolExecutionResult(
        jsonPayload: jsonEncode({'error': 'Kunci dan isi memori wajib diisi.'}),
      );
    }
    final category = switch (args['category']) {
      'preference' => MemoryCategory.preference,
      'habit' => MemoryCategory.habit,
      'finance' => MemoryCategory.finance,
      'vehicle' => MemoryCategory.vehicle,
      _ => MemoryCategory.fact,
    };
    final id = await _db.upsertMemory(
      key: rawKey.length > 60 ? rawKey.substring(0, 60) : rawKey,
      content: rawContent.length > 280
          ? rawContent.substring(0, 280)
          : rawContent,
      category: category,
    );
    return ToolExecutionResult(
      jsonPayload: jsonEncode({'ok': true, 'id': id, 'key': rawKey}),
      card: AssistantActionCard(
        kind: 'saved_memory',
        title: 'Memori disimpan',
        subtitle: rawContent,
        targetId: id,
      ),
    );
  }

  Future<ToolExecutionResult> _listMemories() async {
    final rows = await _db.getMemories();
    return ToolExecutionResult(
      jsonPayload: jsonEncode({
        'memories': [
          for (final m in rows)
            {
              'id': m.id,
              'key': m.key,
              'content': m.content,
              'category': m.category.name,
            },
        ],
      }),
    );
  }

  Future<ToolExecutionResult> _requestDeleteMemory(
    Map<String, dynamic> args,
  ) async {
    final id = _asInt(args['id']);
    if (id == null) {
      return ToolExecutionResult(
        jsonPayload: jsonEncode({'error': 'ID memori tidak valid.'}),
      );
    }
    final rows = await _db.getMemories(limit: 100);
    AssistantMemory? target;
    for (final m in rows) {
      if (m.id == id) {
        target = m;
        break;
      }
    }
    if (target == null) {
      return ToolExecutionResult(
        jsonPayload: jsonEncode({'error': 'Memori #$id tidak ditemukan.'}),
      );
    }
    return ToolExecutionResult(
      jsonPayload: jsonEncode({
        'requires_confirmation': true,
        'id': id,
        'content': target.content,
      }),
      card: AssistantActionCard(
        kind: 'confirm_delete_memory',
        title: 'Hapus memori ini?',
        subtitle: target.content,
        targetId: id,
      ),
    );
  }

  Future<void> executeConfirmedDeleteEntry(int id) async {
    await _entriesRepo.deleteEntry(id);
    try {
      await _reminders.cancel(id);
    } on Object {
      // Ignore platform reminder errors in tests.
    }
  }

  Future<void> executeConfirmedDeleteMemory(int id) async {
    await _db.deleteMemory(id);
  }

  bool _inPeriod(DateTime created, String period, DateTime now) {
    switch (period) {
      case 'today':
        return created.year == now.year &&
            created.month == now.month &&
            created.day == now.day;
      case 'week':
        return !created.isBefore(now.subtract(const Duration(days: 7)));
      case 'month':
        return created.year == now.year && created.month == now.month;
      case 'last_month':
        final prevMonth = DateTime(now.year, now.month - 1);
        return created.year == prevMonth.year &&
            created.month == prevMonth.month;
      case 'all':
        return true;
      default:
        return created.year == now.year && created.month == now.month;
    }
  }

  EntryKind? _parseEntryKind(Object? raw) => switch (raw) {
    'task' => EntryKind.task,
    'income' => EntryKind.income,
    'expense' => EntryKind.expense,
    'maintenance' => EntryKind.maintenance,
    _ => null,
  };

  int? _asInt(Object? raw) {
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    if (raw is String) return int.tryParse(raw.trim());
    return null;
  }

  String? _asText(Object? raw) =>
      raw is String && raw.trim().isNotEmpty ? raw.trim() : null;
}
