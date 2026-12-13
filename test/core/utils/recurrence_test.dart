import 'package:ceila/core/database/tables.dart';
import 'package:ceila/core/utils/recurrence.dart';
import 'package:ceila/features/entries/domain/entities/entry_entity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('nextRecurrenceDate', () {
    test('adds 1 day for daily and 7 days for weekly', () {
      final start = DateTime(2026, 12, 13, 8, 30);
      expect(
        nextRecurrenceDate(start, RecurrenceRule.daily),
        DateTime(2026, 12, 14, 8, 30),
      );
      expect(
        nextRecurrenceDate(start, RecurrenceRule.weekly),
        DateTime(2026, 12, 20, 8, 30),
      );
    });

    test('handles month rollover and end-of-month clamping', () {
      expect(
        nextRecurrenceDate(DateTime(2026, 12, 15, 9, 0), RecurrenceRule.monthly),
        DateTime(2027, 1, 15, 9, 0),
      );
      expect(
        nextRecurrenceDate(DateTime(2026, 1, 31, 9, 0), RecurrenceRule.monthly),
        DateTime(2026, 2, 28, 9, 0),
      );
      expect(
        nextRecurrenceDate(DateTime(2028, 1, 31, 9, 0), RecurrenceRule.monthly),
        DateTime(2028, 2, 29, 9, 0),
      );
    });
  });

  group('EntryEntity maintenance due status', () {
    final now = DateTime(2026, 12, 13, 12, 0);

    test('marks maintenance due by date or vehicle km', () {
      final byDate = EntryEntity(
        id: 1,
        type: EntryKind.maintenance,
        title: 'Ganti oli',
        createdAt: DateTime(2026, 10, 1),
        dueDate: DateTime(2026, 12, 10, 9, 0),
        nextKm: 15000,
      );
      expect(byDate.isMaintenanceDue(vehicleCurrentKm: 12000, now: now), isTrue);

      final byKm = EntryEntity(
        id: 2,
        type: EntryKind.maintenance,
        title: 'Servis rutin',
        createdAt: DateTime(2026, 10, 1),
        dueDate: DateTime(2027, 2, 1, 9, 0),
        nextKm: 15000,
      );
      expect(byKm.isMaintenanceDue(vehicleCurrentKm: 15000, now: now), isTrue);
      expect(byKm.isMaintenanceDue(vehicleCurrentKm: 14400, now: now), isFalse);
      expect(
        byKm.isMaintenanceApproaching(vehicleCurrentKm: 14600, now: now),
        isTrue,
      );

      final completed = byKm.copyWith(isDone: true);
      expect(
        completed.isMaintenanceDue(vehicleCurrentKm: 20000, now: now),
        isFalse,
      );
    });

    test('marks maintenance approaching within 7 days', () {
      final soon = EntryEntity(
        id: 3,
        type: EntryKind.maintenance,
        title: 'Cek rem',
        createdAt: DateTime(2026, 10, 1),
        dueDate: DateTime(2026, 12, 18, 9, 0),
      );
      expect(soon.isMaintenanceDue(now: now), isFalse);
      expect(soon.isMaintenanceApproaching(now: now), isTrue);
    });
  });
}
