import 'dart:convert';

import 'package:ceila/core/database/app_database.dart';
import 'package:ceila/core/database/tables.dart';
import 'package:ceila/features/backup/data/backup_service.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Each AppDatabase starts with the default vehicle "Kendaraan saya" (id 1).
  late AppDatabase source;
  late AppDatabase target;

  setUp(() {
    source = AppDatabase(NativeDatabase.memory());
    target = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await source.close();
    await target.close();
  });

  Future<int> addVehicle(AppDatabase db, String name) =>
      db.into(db.vehicles).insert(VehiclesCompanion.insert(name: name));

  Future<int> addEntry(
    AppDatabase db,
    EntryType type,
    String title, {
    int? vehicleId,
  }) => db
      .into(db.entries)
      .insert(
        EntriesCompanion.insert(
          type: type,
          title: title,
          vehicleId: Value(vehicleId),
        ),
      );

  Future<String> backupOf(AppDatabase db) async =>
      jsonEncode(await BackupService(db).buildBackup());

  test('restores vehicles and keeps entries linked to them', () async {
    final motor = await addVehicle(source, 'Motor');
    await addEntry(
      source,
      EntryType.maintenance,
      'Ganti oli',
      vehicleId: motor,
    );
    await addEntry(source, EntryType.expense, 'Bensin');
    await addEntry(target, EntryType.task, 'Catatan lama');

    final result = await BackupService(target)
        .restoreFromJson(await backupOf(source));

    expect(result.entries, 2);
    expect(result.vehicles, 2);
    final vehicles = await target.select(target.vehicles).get();
    expect(vehicles.map((v) => (v.id, v.name)), [
      (1, 'Kendaraan saya'),
      (motor, 'Motor'),
    ]);
    final entries = await target.select(target.entries).get();
    expect(entries.map((e) => e.title), ['Ganti oli', 'Bensin']);
    expect(entries.first.vehicleId, motor);
  });

  test('keeps exactly one default vehicle', () async {
    final motor = await addVehicle(source, 'Motor');
    await (source.update(source.vehicles))
        .write(const VehiclesCompanion(isDefault: Value(false)));
    await (source.update(source.vehicles)..where((t) => t.id.equals(motor)))
        .write(const VehiclesCompanion(isDefault: Value(true)));
    var backup = jsonDecode(await backupOf(source)) as Map<String, dynamic>;

    await BackupService(target).restoreFromJson(jsonEncode(backup));
    expect((await target.getDefaultVehicle()).id, motor);

    // A backup with no default vehicle falls back to the first one.
    for (final v in backup['vehicles'] as List) {
      (v as Map)['isDefault'] = false;
    }
    await BackupService(target).restoreFromJson(jsonEncode(backup));
    expect((await target.getDefaultVehicle()).id, 1);
  });

  test('a backup without vehicles keeps the current ones', () async {
    await addEntry(source, EntryType.maintenance, 'Servis', vehicleId: 1);
    final backup = jsonDecode(await backupOf(source)) as Map<String, dynamic>;
    backup.remove('vehicles');
    // Points at a vehicle that the target does not have.
    (backup['entries'] as List).add({
      ...((backup['entries'] as List).first as Map),
      'id': 99,
      'title': 'Kendaraan hilang',
      'vehicleId': 42,
    });
    final mobil = await addVehicle(target, 'Mobil');

    final result = await BackupService(target)
        .restoreFromJson(jsonEncode(backup));

    expect(result.vehicles, 0);
    final vehicles = await target.select(target.vehicles).get();
    expect(vehicles.map((v) => v.id), [1, mobil]);
    final entries = await target.select(target.entries).get();
    expect(entries.map((e) => (e.title, e.vehicleId)), [
      ('Servis', 1),
      ('Kendaraan hilang', null),
    ]);
  });

  group('rejects a bad file and leaves the data untouched', () {
    Future<void> expectRejected(String json, String message) async {
      await addEntry(target, EntryType.task, 'Tetap ada');

      await expectLater(
        BackupService(target).restoreFromJson(json),
        throwsA(
          isA<BackupFormatException>().having(
            (e) => e.message,
            'message',
            message,
          ),
        ),
      );
      final entries = await target.select(target.entries).get();
      expect(entries.map((e) => e.title), ['Tetap ada']);
    }

    test('not JSON', () {
      return expectRejected(
        'bukan json',
        'File bukan cadangan Ceila yang valid.',
      );
    });

    test('missing entries', () {
      return expectRejected(
        '{"version": 1}',
        'File bukan cadangan Ceila yang valid.',
      );
    });

    test('newer version', () {
      return expectRejected(
        '{"version": 2, "entries": []}',
        'Versi cadangan tidak didukung. Perbarui Ceila lalu coba lagi.',
      );
    });

    test('broken entry', () {
      return expectRejected(
        '{"version": 1, "entries": [{"id": 1, "type": "unknown"}]}',
        'Isi cadangan rusak atau tidak lengkap.',
      );
    });
  });
}
