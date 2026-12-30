import 'package:ceila/core/utils/formatters.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('formatNumber', () {
    test('formats zero, small, large, and negative numbers', () {
      expect(formatNumber(0), '0');
      expect(formatNumber(950), '950');
      expect(formatNumber(1500), '1.500');
      expect(formatNumber(1250000), '1.250.000');
      expect(formatNumber(-42500), '-42.500');
    });
  });

  group('formatRupiah', () {
    test('formats positive, zero, and negative amounts', () {
      expect(formatRupiah(0), 'Rp 0');
      expect(formatRupiah(150000), 'Rp 150.000');
      expect(formatRupiah(-25000), '-Rp 25.000');
    });
  });

  group('formatDateTime', () {
    test('uses Indonesian month abbreviations and zero-padded time', () {
      expect(formatDateTime(DateTime(2026, 5, 3, 7, 5)), '3 Mei 2026, 07:05');
      expect(
        formatDateTime(DateTime(2026, 8, 17, 14, 30)),
        '17 Agu 2026, 14:30',
      );
      expect(
        formatDateTime(DateTime(2026, 12, 13, 9, 0), includeYear: false),
        '13 Des, 09:00',
      );
    });
  });

  test('formatLongDate and formatDayHeading use Indonesian names', () {
    final now = DateTime(2026, 12, 30, 10);
    expect(formatLongDate(now), 'Rabu, 30 Desember');
    expect(formatDayHeading(now, now), 'Hari ini');
    expect(formatDayHeading(DateTime(2026, 12, 29), now), 'Kemarin');
    expect(
      formatDayHeading(DateTime(2026, 12, 27), now),
      'Minggu, 27 Desember',
    );
    expect(
      formatDayHeading(DateTime(2025, 1, 2), now),
      'Kamis, 2 Januari 2025',
    );
  });
}
