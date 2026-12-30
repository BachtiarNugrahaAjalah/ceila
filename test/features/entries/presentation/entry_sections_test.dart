import 'package:ceila/features/entries/domain/entities/entry_entity.dart';
import 'package:ceila/features/entries/presentation/entry_sections.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 30, 10);
  var nextId = 0;

  EntryEntity entry(
    EntryKind type, {
    DateTime? created,
    DateTime? due,
    int? amount,
    int? nextKm,
    bool done = false,
  }) => EntryEntity(
    id: ++nextId,
    type: type,
    title: 'e',
    createdAt: created ?? now,
    dueDate: due,
    amount: amount,
    nextKm: nextKm,
    vehicleId: type == EntryKind.maintenance ? 1 : null,
    isDone: done,
  );

  test('pulls out what needs attention, most urgent first', () {
    final tonight = entry(EntryKind.task, due: DateTime(2026, 12, 30, 20));
    final late = entry(EntryKind.task, due: DateTime(2026, 12, 28));
    final nearKm = entry(EntryKind.maintenance, nextKm: 12300);
    final tomorrow = entry(EntryKind.task, due: DateTime(2026, 12, 31));
    final done = entry(EntryKind.task, due: DateTime(2026, 12, 1), done: true);

    final sections = buildEntrySections(
      [tonight, late, nearKm, tomorrow, done],
      vehicleKm: {1: 12000},
      now: now,
    );

    expect(sections.attention, [late, tonight, nearKm]);
    expect(sections.days.single.entries, [tomorrow, done]);
  });

  test('groups the rest by day with the money balance of each day', () {
    final yesterday = DateTime(2026, 12, 29, 23, 59);
    final sections = buildEntrySections(
      [
        entry(EntryKind.expense, amount: 25000),
        entry(EntryKind.income, amount: 10000),
        entry(EntryKind.task, created: yesterday),
      ],
      vehicleKm: const {},
      now: now,
    );

    expect(sections.days.map((d) => d.day), [
      DateTime(2026, 12, 30),
      DateTime(2026, 12, 29),
    ]);
    expect(sections.days.map((d) => d.balance), [-15000, null]);
  });

  test('says why an entry needs attention', () {
    String label(EntryEntity e, [int? km]) =>
        attentionLabel(e, vehicleKm: km, now: now);

    expect(
      label(entry(EntryKind.task, due: DateTime(2026, 12, 30, 9))),
      'Terlambat',
    );
    expect(
      label(entry(EntryKind.task, due: DateTime(2026, 12, 30, 20))),
      'Hari ini, 20:00',
    );
    expect(
      label(entry(EntryKind.maintenance, nextKm: 100), 300),
      'Lewat 200 km',
    );
    expect(
      label(entry(EntryKind.maintenance, nextKm: 300), 100),
      '200 km lagi',
    );
    expect(
      label(entry(EntryKind.maintenance, due: DateTime(2026, 12, 29))),
      'Jatuh tempo',
    );
    expect(
      label(entry(EntryKind.maintenance, due: DateTime(2026, 12, 31, 8))),
      'Besok',
    );
    expect(
      label(entry(EntryKind.maintenance, due: DateTime(2027, 1, 2))),
      '3 hari lagi',
    );
  });
}
