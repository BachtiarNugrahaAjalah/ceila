import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/foundation.dart';

import '../utils/recurrence.dart';
import 'tables.dart';

part 'app_database.g.dart';

QueryExecutor _openDatabase() {
  if (kIsWeb) {
    return driftDatabase(
      name: 'ceila',
      web: DriftWebOptions(
        sqlite3Wasm: Uri.parse('sqlite3.wasm'),
        driftWorker: Uri.parse('drift_worker.js'),
      ),
    );
  }

  // Background isolates (hourly reminder check, notification actions) open
  // the database too. Sharing one connection keeps the UI's streams updated
  // when they write.
  return driftDatabase(
    name: 'ceila',
    native: const DriftNativeOptions(shareAcrossIsolates: true),
  );
}

@DriftDatabase(tables: [Vehicles, Entries, ChatMessages, AssistantMemories])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openDatabase());

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await into(vehicles).insert(
        VehiclesCompanion.insert(
          name: 'Kendaraan saya',
          isDefault: const Value(true),
        ),
      );
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.createTable(chatMessages);
        await m.createTable(assistantMemories);
      }
      if (from < 3) {
        // Versions 1 and 2 were created without the vehicle_id foreign key.
        // Move orphans to the default vehicle, then rebuild the table with it.
        await customStatement(
          'UPDATE entries SET vehicle_id = '
          '(SELECT id FROM vehicles WHERE is_default = 1 LIMIT 1) '
          'WHERE vehicle_id NOT IN (SELECT id FROM vehicles)',
        );
        await m.alterTable(TableMigration(entries));
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  Stream<List<Entry>> watchEntries({List<EntryType>? types, String? query}) {
    final q = select(entries)..orderBy([(t) => OrderingTerm.desc(t.createdAt)]);

    if (types != null && types.isNotEmpty) {
      q.where((t) => t.type.isInValues(types));
    }

    final text = query?.trim() ?? '';
    if (text.isNotEmpty) {
      // Escape LIKE wildcards so "%" and "_" match literally.
      final escaped = text.toLowerCase().replaceAllMapped(
        RegExp(r'[\\%_]'),
        (m) => '\\${m[0]}',
      );
      final pattern = '%$escaped%';
      q.where(
        (t) =>
            t.title.lower().like(pattern, escapeChar: r'\') |
            (t.note.isNotNull() &
                t.note.lower().like(pattern, escapeChar: r'\')),
      );
    }

    return q.watch();
  }

  Future<int> addEntry(EntriesCompanion entry) => into(entries).insert(entry);

  Future<bool> updateEntry(Entry entry) => update(entries).replace(entry);

  Future<int> deleteEntry(int id) =>
      (delete(entries)..where((t) => t.id.equals(id))).go();

  Future<int> setTaskDone(int id, bool done) {
    return (update(entries)..where((t) => t.id.equals(id))).write(
      EntriesCompanion(isDone: Value(done)),
    );
  }

  /// Marks a task done and, if it is an unfinished recurring task with a due
  /// date and recurrence rule, inserts the next occurrence atomically.
  ///
  /// Occurrences that were already missed at [now] are skipped, so the next one
  /// can still be reminded about. Completing the task again after undoing it
  /// does not create a second copy.
  ///
  /// Returns the newly created recurring [Entry], or `null` if none was
  /// spawned.
  Future<Entry?> completeTask(int id, {DateTime? now}) {
    return transaction(() async {
      final existing = await (select(entries)
            ..where((t) => t.id.equals(id)))
          .getSingleOrNull();
      if (existing == null) return null;
      final wasDone = existing.isDone;
      await (update(entries)..where((t) => t.id.equals(id))).write(
        const EntriesCompanion(isDone: Value(true)),
      );
      if (wasDone ||
          existing.type != EntryType.task ||
          existing.reminderMode != ReminderMode.recurringTask ||
          existing.recurrenceRule == null ||
          existing.dueDate == null) {
        return null;
      }
      final rule = existing.recurrenceRule!;
      final current = now ?? DateTime.now();
      final occurrences = [nextRecurrenceDate(existing.dueDate!, rule)];
      while (!occurrences.last.isAfter(current)) {
        occurrences.add(nextRecurrenceDate(occurrences.last, rule));
      }
      final alreadySpawned =
          await (select(entries)
                ..where(
                  (t) =>
                      t.type.equalsValue(EntryType.task) &
                      t.title.equals(existing.title) &
                      t.reminderMode.equalsValue(ReminderMode.recurringTask) &
                      t.recurrenceRule.equalsValue(rule) &
                      t.dueDate.isIn(occurrences),
                )
                ..limit(1))
              .getSingleOrNull();
      if (alreadySpawned != null) return null;
      final nextId = await into(entries).insert(
        EntriesCompanion.insert(
          type: EntryType.task,
          title: existing.title,
          note: Value(existing.note),
          dueDate: Value(occurrences.last),
          reminderMode: const Value(ReminderMode.recurringTask),
          recurrenceRule: Value(rule),
        ),
      );
      return (select(entries)..where((t) => t.id.equals(nextId))).getSingle();
    });
  }

  /// Unfinished tasks whose due date is before [now] and whose reminder mode
  /// repeats hourly (default / [ReminderMode.repeatReminder]).
  Future<List<Entry>> getOverdueTasks(DateTime now) {
    final q = select(entries)
      ..where(
        (t) =>
            t.type.equalsValue(EntryType.task) &
            t.isDone.equals(false) &
            t.dueDate.isSmallerThanValue(now) &
            (t.reminderMode.isNull() |
                t.reminderMode.equalsValue(ReminderMode.repeatReminder)),
      )
      ..orderBy([(t) => OrderingTerm.asc(t.dueDate)]);
    return q.get();
  }

  /// Unfinished entries of any type whose due date is after [now].
  Future<List<Entry>> getUpcomingDueEntries(DateTime now) {
    final q = select(entries)
      ..where((t) => t.isDone.equals(false) & t.dueDate.isBiggerThanValue(now))
      ..orderBy([(t) => OrderingTerm.asc(t.dueDate)]);
    return q.get();
  }

  Stream<List<Entry>> watchOpenTasks() {
    final q = select(entries)
      ..where(
        (t) => t.type.equalsValue(EntryType.task) & t.isDone.equals(false),
      )
      ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]);
    return q.watch();
  }

  Future<Vehicle> getDefaultVehicle() {
    return (select(vehicles)
          ..where((t) => t.isDefault.equals(true))
          ..limit(1))
        .getSingle();
  }

  /// Deletes a vehicle and moves its entries to the default vehicle, so the
  /// service history is kept and the foreign key stays valid.
  ///
  /// Returns how many entries were moved. Throws [StateError] for the default
  /// vehicle, which must stay because new maintenance entries use it.
  Future<int> deleteVehicle(int id) {
    return transaction(() async {
      final defaultVehicle = await getDefaultVehicle();
      if (defaultVehicle.id == id) {
        throw StateError('The default vehicle cannot be deleted.');
      }
      final moved =
          await (update(entries)..where((t) => t.vehicleId.equals(id))).write(
            EntriesCompanion(vehicleId: Value(defaultVehicle.id)),
          );
      await (delete(vehicles)..where((t) => t.id.equals(id))).go();
      return moved;
    });
  }

  /// The newest [limit] messages, oldest first.
  Stream<List<ChatMessage>> watchChatMessages({int limit = 100}) {
    final q = select(chatMessages)
      ..orderBy([(t) => OrderingTerm.desc(t.id)])
      ..limit(limit);
    return q.watch().map((rows) => rows.reversed.toList());
  }

  Future<List<ChatMessage>> getRecentChatMessages({int limit = 16}) async {
    final rows = await (select(chatMessages)
          ..orderBy([(t) => OrderingTerm.desc(t.id)])
          ..limit(limit))
        .get();
    return rows.reversed.toList();
  }

  Future<int> addChatMessage({
    required ChatRole role,
    required String content,
    String? actionSummary,
  }) {
    return into(chatMessages).insert(
      ChatMessagesCompanion.insert(
        role: role,
        content: content,
        actionSummary: Value(actionSummary),
      ),
    );
  }

  Future<int> clearChatMessages() => delete(chatMessages).go();

  Stream<List<AssistantMemory>> watchMemories() {
    final q = select(assistantMemories)
      ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]);
    return q.watch();
  }

  Future<List<AssistantMemory>> getMemories({int limit = 25}) {
    final q = select(assistantMemories)
      ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)])
      ..limit(limit);
    return q.get();
  }

  Future<int> upsertMemory({
    required String key,
    required String content,
    MemoryCategory category = MemoryCategory.fact,
  }) {
    final normalizedKey = key.trim().toLowerCase();
    return transaction(() async {
      final existing = await (select(assistantMemories)
            ..where((t) => t.key.equals(normalizedKey))
            ..limit(1))
          .getSingleOrNull();
      final now = DateTime.now();
      if (existing != null) {
        await (update(assistantMemories)
              ..where((t) => t.id.equals(existing.id)))
            .write(
              AssistantMemoriesCompanion(
                content: Value(content.trim()),
                category: Value(category),
                updatedAt: Value(now),
              ),
            );
        return existing.id;
      }
      return into(assistantMemories).insert(
        AssistantMemoriesCompanion.insert(
          key: normalizedKey,
          content: content.trim(),
          category: Value(category),
          updatedAt: Value(now),
        ),
      );
    });
  }

  Future<int> deleteMemory(int id) =>
      (delete(assistantMemories)..where((t) => t.id.equals(id))).go();
}
