import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/foundation.dart';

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

  return driftDatabase(name: 'ceila');
}

@DriftDatabase(tables: [Vehicles, Entries])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openDatabase());

  @override
  int get schemaVersion => 1;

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
      final like = '%$text%';
      q.where((t) => t.title.like(like) | t.note.like(like));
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

  Stream<List<Entry>> watchOverdueTasks() {
    final now = DateTime.now();
    final q = select(entries)
      ..where(
        (t) =>
            t.type.equalsValue(EntryType.task) &
            t.isDone.equals(false) &
            t.dueDate.isSmallerThanValue(now),
      )
      ..orderBy([(t) => OrderingTerm.asc(t.dueDate)]);
    return q.watch();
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
}
