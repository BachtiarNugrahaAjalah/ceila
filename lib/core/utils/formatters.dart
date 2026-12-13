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
  final hour = dateTime.hour.toString().padLeft(2, '0');
  final minute = dateTime.minute.toString().padLeft(2, '0');
  if (includeYear) {
    return '${dateTime.day} $month ${dateTime.year}, $hour:$minute';
  }
  return '${dateTime.day} $month, $hour:$minute';
}
