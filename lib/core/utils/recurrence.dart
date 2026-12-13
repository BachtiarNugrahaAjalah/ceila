import '../database/tables.dart';

/// Computes the next due date for a recurring task.
///
/// For monthly recurrences, clamps the day to the last day of the target month
/// (e.g. Jan 31 -> Feb 28 or Feb 29 on leap years) instead of overflowing into
/// the following month.
DateTime nextRecurrenceDate(DateTime dueDate, RecurrenceRule rule) {
  switch (rule) {
    case RecurrenceRule.daily:
      return DateTime(
        dueDate.year,
        dueDate.month,
        dueDate.day + 1,
        dueDate.hour,
        dueDate.minute,
        dueDate.second,
        dueDate.millisecond,
        dueDate.microsecond,
      );
    case RecurrenceRule.weekly:
      return DateTime(
        dueDate.year,
        dueDate.month,
        dueDate.day + 7,
        dueDate.hour,
        dueDate.minute,
        dueDate.second,
        dueDate.millisecond,
        dueDate.microsecond,
      );
    case RecurrenceRule.monthly:
      final targetMonthIndex = dueDate.month; // 1-based next month offset
      final year = dueDate.year + (targetMonthIndex ~/ 12);
      final month = (targetMonthIndex % 12) + 1;
      final lastDayOfTargetMonth = DateTime(year, month + 1, 0).day;
      final day = dueDate.day <= lastDayOfTargetMonth
          ? dueDate.day
          : lastDayOfTargetMonth;
      return DateTime(
        year,
        month,
        day,
        dueDate.hour,
        dueDate.minute,
        dueDate.second,
        dueDate.millisecond,
        dueDate.microsecond,
      );
  }
}
