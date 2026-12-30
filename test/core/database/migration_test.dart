import 'package:ceila/core/database/app_database.dart';
import 'package:ceila/core/database/tables.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// The schema shipped as version 1, before vehicle_id had a foreign key.
const _v1Schema = [
  'CREATE TABLE "vehicles" ("id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, '
      '"name" TEXT NOT NULL, "current_km" INTEGER NOT NULL DEFAULT 0, '
      '"is_default" INTEGER NOT NULL DEFAULT 0 CHECK ("is_default" IN (0, 1)))',
  'CREATE TABLE "entries" ("id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, '
      '"type" TEXT NOT NULL, "title" TEXT NOT NULL, "note" TEXT NULL, '
      '"created_at" INTEGER NOT NULL DEFAULT '
      "(CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)), "
      '"due_date" INTEGER NULL, "is_done" INTEGER NOT NULL DEFAULT 0 '
      'CHECK ("is_done" IN (0, 1)), "reminder_mode" TEXT NULL, '
      '"recurrence_rule" TEXT NULL, "amount" INTEGER NULL, '
      '"category" TEXT NULL, "vehicle_id" INTEGER NULL, '
      '"odometer_km" INTEGER NULL, "next_km" INTEGER NULL)',
];

const _v2Tables = [
  'CREATE TABLE "chat_messages" ("id" INTEGER NOT NULL PRIMARY KEY '
      'AUTOINCREMENT, "role" TEXT NOT NULL, "content" TEXT NOT NULL, '
      '"action_summary" TEXT NULL, "created_at" INTEGER NOT NULL DEFAULT '
      "(CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)))",
  'CREATE TABLE "assistant_memories" ("id" INTEGER NOT NULL PRIMARY KEY '
      'AUTOINCREMENT, "key" TEXT NOT NULL, "content" TEXT NOT NULL, '
      '"category" TEXT NOT NULL DEFAULT \'fact\', '
      '"updated_at" INTEGER NOT NULL DEFAULT '
      "(CAST(strftime('%s', CURRENT_TIMESTAMP) AS INTEGER)))",
  "INSERT INTO chat_messages (role, content) VALUES ('user', 'halo')",
];

const _data = [
  "INSERT INTO vehicles VALUES (1, 'Vario', 12000, 1), (2, 'Avanza', 500, 0)",
  'INSERT INTO entries (id, type, title, amount, created_at) '
      "VALUES (1, 'expense', 'Kopi', 25000, 1780000000)",
  'INSERT INTO entries (id, type, title, vehicle_id, next_km) '
      "VALUES (2, 'maintenance', 'Oli', 2, 15000)",
  // Points at a vehicle that no longer exists.
  "INSERT INTO entries (id, type, title, vehicle_id) VALUES (3, 'maintenance', 'Ban', 99)",
];

void main() {
  for (final version in [1, 2]) {
    test('upgrades version $version without losing data', () async {
      final db = AppDatabase(
        NativeDatabase.memory(
          setup: (raw) {
            for (final sql in [
              ..._v1Schema,
              if (version == 2) ..._v2Tables,
              ..._data,
              'PRAGMA user_version = $version',
            ]) {
              raw.execute(sql);
            }
          },
        ),
      );
      addTearDown(db.close);

      final entries = await db.select(db.entries).get();
      expect(entries.map((e) => e.title), ['Kopi', 'Oli', 'Ban']);
      expect(entries[0].amount, 25000);
      expect(
        entries[0].createdAt,
        DateTime.fromMillisecondsSinceEpoch(1780000000000),
      );
      expect(entries[1].vehicleId, 2);
      expect(entries[1].nextKm, 15000);
      // Orphans move to the default vehicle, as when a vehicle is deleted.
      expect(entries[2].vehicleId, 1);
      expect(await db.select(db.vehicles).get(), hasLength(2));
      expect(
        await db.watchChatMessages().first,
        hasLength(version == 2 ? 1 : 0),
      );

      await expectLater(
        db.addEntry(
          EntriesCompanion.insert(
            type: EntryType.maintenance,
            title: 'Salah',
            vehicleId: const Value(99),
          ),
        ),
        throwsA(anything),
      );
    });
  }
}
