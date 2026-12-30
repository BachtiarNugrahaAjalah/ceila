import '../../../core/utils/formatters.dart';
import '../domain/entities/entry_entity.dart';

/// Entries created on one day, with the money balance of that day
/// (null when the day has no income or expense).
class EntryDay {
  final DateTime day;
  final List<EntryEntity> entries;
  final int? balance;

  const EntryDay(this.day, this.entries, this.balance);
}

class EntrySections {
  final List<EntryEntity> attention;
  final List<EntryDay> days;

  const EntrySections(this.attention, this.days);
}

DateTime _dayOf(DateTime d) => DateTime(d.year, d.month, d.day);

/// Lower is more urgent; null means the entry can wait.
int? _urgency(EntryEntity entry, int? vehicleKm, DateTime now) {
  final due = entry.dueDate;
  if (entry.type == EntryKind.task && !entry.isDone && due != null) {
    if (due.isBefore(now)) return 0;
    if (_dayOf(due) == _dayOf(now)) return 1;
  }
  if (entry.isMaintenanceDue(vehicleCurrentKm: vehicleKm, now: now)) return 0;
  if (entry.isMaintenanceApproaching(vehicleCurrentKm: vehicleKm, now: now)) {
    return 2;
  }
  return null;
}

/// Splits [entries] into what needs attention now, most urgent first, and the
/// rest grouped by the day they were created, newest first.
EntrySections buildEntrySections(
  List<EntryEntity> entries, {
  required Map<int, int> vehicleKm,
  required DateTime now,
}) {
  final urgent = <(int, int, EntryEntity)>[];
  final byDay = <DateTime, List<EntryEntity>>{};
  for (final (index, entry) in entries.indexed) {
    final urgency = _urgency(entry, vehicleKm[entry.vehicleId], now);
    if (urgency != null) {
      urgent.add((urgency, index, entry));
    } else {
      byDay.putIfAbsent(_dayOf(entry.createdAt), () => []).add(entry);
    }
  }

  urgent.sort((a, b) {
    if (a.$1 != b.$1) return a.$1.compareTo(b.$1);
    final aDue = a.$3.dueDate;
    final bDue = b.$3.dueDate;
    if (aDue != null && bDue != null && aDue != bDue) {
      return aDue.compareTo(bDue);
    }
    return a.$2.compareTo(b.$2);
  });

  final days = byDay.keys.toList()..sort((a, b) => b.compareTo(a));
  return EntrySections(
    [for (final item in urgent) item.$3],
    [for (final day in days) EntryDay(day, byDay[day]!, _balance(byDay[day]!))],
  );
}

int? _balance(List<EntryEntity> entries) {
  int? total;
  for (final entry in entries) {
    if (entry.type == EntryKind.income) {
      total = (total ?? 0) + (entry.amount ?? 0);
    } else if (entry.type == EntryKind.expense) {
      total = (total ?? 0) - (entry.amount ?? 0);
    }
  }
  return total;
}

/// Short reason an entry is in the attention section.
String attentionLabel(
  EntryEntity entry, {
  required int? vehicleKm,
  required DateTime now,
}) {
  final due = entry.dueDate;
  if (entry.type == EntryKind.task) {
    if (due == null || due.isBefore(now)) return 'Terlambat';
    return 'Hari ini, ${formatTime(due)}';
  }
  final kmLeft = entry.nextKm == null || vehicleKm == null
      ? null
      : entry.nextKm! - vehicleKm;
  if (kmLeft != null && kmLeft < 0) return 'Lewat ${formatNumber(-kmLeft)} km';
  if (kmLeft == 0 || (due != null && !due.isAfter(now))) return 'Jatuh tempo';
  if (kmLeft != null && kmLeft <= 500) return '${formatNumber(kmLeft)} km lagi';
  if (due == null) return 'Segera servis';
  // Rounded because a day can be 23 or 25 hours long where clocks change.
  final days = (_dayOf(due).difference(_dayOf(now)).inHours / 24).round();
  return switch (days) {
    0 => 'Hari ini',
    1 => 'Besok',
    _ => '$days hari lagi',
  };
}
