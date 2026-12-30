import 'package:flutter/foundation.dart';

import '../../../core/database/app_database.dart';
import '../../entries/data/datasources/entries_local_datasource.dart';
import '../../entries/data/models/entry_mapper.dart';
import '../../entries/data/repositories/entries_repository_impl.dart';
import '../../entries/domain/entities/entry_entity.dart';
import '../../entries/domain/repositories/entries_repository.dart';
import '../../reminders/data/reminder_service.dart';
import '../../settings/data/settings_repository.dart';

/// What the floating panel needs from the app's data.
abstract interface class QuickAddStore {
  Future<void> add(EntryEntity entry);

  /// Unfinished tasks, nearest due date first and undated ones last.
  Future<List<EntryEntity>> openTasks();

  Future<void> complete(int id);

  Future<void> close();
}

/// Uses the database directly, because the app itself may not be running.
class DatabaseQuickAddStore implements QuickAddStore {
  final AppDatabase _db;
  final ReminderService _reminders;
  final EntriesRepository _entries;

  DatabaseQuickAddStore(this._db, this._reminders)
    : _entries = EntriesRepositoryImpl(EntriesLocalDataSource(_db));

  factory DatabaseQuickAddStore.open() {
    final db = AppDatabase();
    return DatabaseQuickAddStore(db, ReminderService(db, SettingsRepository()));
  }

  @override
  Future<void> add(EntryEntity entry) async {
    final id = await _entries.addEntry(entry);
    await _tryReminder(
      () => _reminders.scheduleForEntry(entry.copyWith(id: id)),
    );
  }

  @override
  Future<List<EntryEntity>> openTasks() async {
    final rows = await _db.watchOpenTasks().first;
    final tasks = rows.map(entryFromRow).toList();
    final dated = tasks.where((t) => t.dueDate != null).toList()
      ..sort((a, b) => a.dueDate!.compareTo(b.dueDate!));
    return [...dated, ...tasks.where((t) => t.dueDate == null)];
  }

  @override
  Future<void> complete(int id) async {
    final next = await _entries.setTaskDone(id, true);
    await _tryReminder(() async {
      await _reminders.cancel(id);
      if (next != null) await _reminders.scheduleForEntry(next);
    });
  }

  /// The entry is already stored, so a reminder problem must not fail it.
  Future<void> _tryReminder(Future<void> Function() action) async {
    try {
      await action();
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stackTrace),
      );
    }
  }

  @override
  Future<void> close() => _db.close();
}
