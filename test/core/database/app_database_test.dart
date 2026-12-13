import 'package:ceila/core/database/app_database.dart';
import 'package:ceila/core/database/tables.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase database;

  setUp(() {
    database = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await database.close();
  });

  test('watchOpenTasks returns unfinished tasks only', () async {
    await database
        .into(database.entries)
        .insert(
          EntriesCompanion.insert(type: EntryType.task, title: 'Open task'),
        );
    await database
        .into(database.entries)
        .insert(
          EntriesCompanion.insert(
            type: EntryType.task,
            title: 'Completed task',
            isDone: const Value(true),
          ),
        );
    await database
        .into(database.entries)
        .insert(
          EntriesCompanion.insert(type: EntryType.income, title: 'Income'),
        );

    final tasks = await database.watchOpenTasks().first;

    expect(tasks.map((task) => task.title), ['Open task']);
  });

  group('watchEntries search', () {
    setUp(() async {
      await database.into(database.entries).insert(
            EntriesCompanion.insert(
              type: EntryType.expense,
              title: 'Diskon 50% kopi',
              note: const Value('Promo akhir pekan'),
            ),
          );
      await database.into(database.entries).insert(
            EntriesCompanion.insert(
              type: EntryType.task,
              title: 'Bayar_listrik',
              note: const Value('Tagihan bulan ini'),
            ),
          );
      await database.into(database.entries).insert(
            EntriesCompanion.insert(
              type: EntryType.task,
              title: 'Beli beras',
            ),
          );
    });

    test('matches title and note case-insensitively', () async {
      final byTitle = await database.watchEntries(query: 'KOPI').first;
      expect(byTitle.map((e) => e.title), ['Diskon 50% kopi']);

      final byNote = await database.watchEntries(query: 'TAGIHAN').first;
      expect(byNote.map((e) => e.title), ['Bayar_listrik']);
    });

    test('treats % and _ as literal characters, not SQL wildcards', () async {
      final percent = await database.watchEntries(query: '%').first;
      expect(percent.map((e) => e.title), ['Diskon 50% kopi']);

      final underscore = await database.watchEntries(query: '_').first;
      expect(underscore.map((e) => e.title), ['Bayar_listrik']);
    });
  });

  group('deleteVehicle', () {
    // A fresh database has the default vehicle "Kendaraan saya" (id 1).
    late int motor;
    late int mobil;

    Future<int> addMaintenance(String title, int vehicleId) => database
        .into(database.entries)
        .insert(
          EntriesCompanion.insert(
            type: EntryType.maintenance,
            title: title,
            vehicleId: Value(vehicleId),
          ),
        );

    Future<Map<String, int?>> vehicleOfEntries() async => {
      for (final e in await database.select(database.entries).get())
        e.title: e.vehicleId,
    };

    setUp(() async {
      motor = await database
          .into(database.vehicles)
          .insert(VehiclesCompanion.insert(name: 'Motor'));
      mobil = await database
          .into(database.vehicles)
          .insert(VehiclesCompanion.insert(name: 'Mobil'));
    });

    test('moves the entries to the default vehicle', () async {
      await addMaintenance('Ganti oli motor', motor);
      await addMaintenance('Servis motor', motor);
      await addMaintenance('Servis mobil', mobil);

      final moved = await database.deleteVehicle(motor);

      expect(moved, 2);
      expect(await vehicleOfEntries(), {
        'Ganti oli motor': 1,
        'Servis motor': 1,
        'Servis mobil': mobil,
      });
      final vehicles = await database.select(database.vehicles).get();
      expect(vehicles.map((v) => v.name), ['Kendaraan saya', 'Mobil']);
    });

    test('works for a vehicle without entries', () async {
      expect(await database.deleteVehicle(mobil), 0);
      final vehicles = await database.select(database.vehicles).get();
      expect(vehicles.map((v) => v.id), [1, motor]);
    });

    test('refuses to delete the default vehicle', () async {
      await addMaintenance('Servis', 1);

      await expectLater(database.deleteVehicle(1), throwsStateError);

      expect(await vehicleOfEntries(), {'Servis': 1});
      expect(await database.select(database.vehicles).get(), hasLength(3));
    });
  });

  group('completeTask & recurring tasks', () {
    test('marks normal task done without spawning a new entry', () async {
      final id = await database.into(database.entries).insert(
            EntriesCompanion.insert(
              type: EntryType.task,
              title: 'Beli galon',
              dueDate: Value(DateTime(2026, 12, 14, 9, 0)),
              reminderMode: const Value(ReminderMode.repeatReminder),
            ),
          );

      final spawned = await database.completeTask(id);

      expect(spawned, isNull);
      final all = await database.select(database.entries).get();
      expect(all, hasLength(1));
      expect(all.single.isDone, isTrue);
    });

    test('spawns next occurrence once when completing a recurring task', () async {
      final id = await database.into(database.entries).insert(
            EntriesCompanion.insert(
              type: EntryType.task,
              title: 'Bayar WiFi',
              dueDate: Value(DateTime(2026, 1, 31, 10, 0)),
              reminderMode: const Value(ReminderMode.recurringTask),
              recurrenceRule: const Value(RecurrenceRule.monthly),
            ),
          );

      final spawned = await database.completeTask(id);
      expect(spawned, isNotNull);
      expect(spawned!.title, 'Bayar WiFi');
      expect(spawned.isDone, isFalse);
      expect(spawned.dueDate, DateTime(2026, 2, 28, 10, 0));
      expect(spawned.reminderMode, ReminderMode.recurringTask);
      expect(spawned.recurrenceRule, RecurrenceRule.monthly);

      // Completing the already-done task again does not spawn a duplicate.
      expect(await database.completeTask(id), isNull);
      final all = await database.select(database.entries).get();
      expect(all, hasLength(2));
    });

    test('getOverdueTasks excludes recurringTask mode', () async {
      final now = DateTime(2026, 12, 13, 12, 0);
      await database.into(database.entries).insert(
            EntriesCompanion.insert(
              type: EntryType.task,
              title: 'Pengingat berulang',
              dueDate: Value(now.subtract(const Duration(hours: 2))),
              reminderMode: const Value(ReminderMode.repeatReminder),
            ),
          );
      await database.into(database.entries).insert(
            EntriesCompanion.insert(
              type: EntryType.task,
              title: 'Tugas rutin',
              dueDate: Value(now.subtract(const Duration(hours: 2))),
              reminderMode: const Value(ReminderMode.recurringTask),
              recurrenceRule: const Value(RecurrenceRule.daily),
            ),
          );

      final overdue = await database.getOverdueTasks(now);
      expect(overdue.map((e) => e.title), ['Pengingat berulang']);
    });
  });
}
