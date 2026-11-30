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

  // Background isolates (hourly reminder check, notification actions) open
  // the database too. Sharing one connection keeps the UI's streams updated
  // when they write.
  return driftDatabase(
    name: 'ceila',
    native: const DriftNativeOptions(shareAcrossIsolates: true),
  );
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

  /// Unfinished tasks whose due date is before [now].
  Future<List<Entry>> getOverdueTasks(DateTime now) {
    final q = select(entries)
      ..where(
        (t) =>
            t.type.equalsValue(EntryType.task) &
            t.isDone.equals(false) &
            t.dueDate.isSmallerThanValue(now),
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
}
