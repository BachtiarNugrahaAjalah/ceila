const _monthsId = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'Mei',
  'Jun',
  'Jul',
  'Agu',
  'Sep',
  'Okt',
  'Nov',
  'Des',
];

const _fullMonthsId = [
  'Januari',
  'Februari',
  'Maret',
  'April',
  'Mei',
  'Juni',
  'Juli',
  'Agustus',
  'September',
  'Oktober',
  'November',
  'Desember',
];

const _weekdaysId = [
  'Senin',
  'Selasa',
  'Rabu',
  'Kamis',
  'Jumat',
  'Sabtu',
  'Minggu',
];

/// Formats a date with its weekday (e.g. `Rabu, 30 Desember`).
String formatLongDate(DateTime date) =>
    '${_weekdaysId[date.weekday - 1]}, ${date.day} '
    '${_fullMonthsId[date.month - 1]}';

/// Formats a day relative to [now]: `Hari ini`, `Kemarin`, or the long date,
/// with the year when it is not the current one.
String formatDayHeading(DateTime date, DateTime now) {
  final day = DateTime(date.year, date.month, date.day);
  if (day == DateTime(now.year, now.month, now.day)) return 'Hari ini';
  if (day == DateTime(now.year, now.month, now.day - 1)) return 'Kemarin';
  final text = formatLongDate(date);
  return date.year == now.year ? text : '$text ${date.year}';
}

/// Formats the time of day (e.g. `14:55`).
String formatTime(DateTime dateTime) =>
    '${dateTime.hour.toString().padLeft(2, '0')}:'
    '${dateTime.minute.toString().padLeft(2, '0')}';

/// Formats an integer with Indonesian dot thousand separators (e.g. `150.000`).
String formatNumber(int value) {
  final isNegative = value < 0;
  final digits = value.abs().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    final remaining = digits.length - i;
    if (i > 0 && remaining % 3 == 0) {
      buffer.write('.');
    }
    buffer.write(digits[i]);
  }
  return isNegative ? '-$buffer' : '$buffer';
}

/// Formats an integer amount in Rupiah (e.g. `Rp 150.000`, `-Rp 50.000`).
String formatRupiah(int amount) {
  if (amount < 0) {
    return '-Rp ${formatNumber(amount.abs())}';
  }
  return 'Rp ${formatNumber(amount)}';
}

/// Formats a [DateTime] with Indonesian short month names
/// (e.g. `13 Des 2026, 14:55` or `13 Des, 14:55`).
String formatDateTime(DateTime dateTime, {bool includeYear = true}) {
  final month = _monthsId[dateTime.month - 1];
  final time = formatTime(dateTime);
  if (includeYear) {
    return '${dateTime.day} $month ${dateTime.year}, $time';
  }
  return '${dateTime.day} $month, $time';
}
