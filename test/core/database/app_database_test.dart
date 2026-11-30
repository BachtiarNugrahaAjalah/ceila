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
}
