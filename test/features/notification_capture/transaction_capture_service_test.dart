import 'package:ceila/features/entries/domain/entities/entry_entity.dart';
import 'package:ceila/features/notification_capture/data/transaction_capture_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('TransactionCaptureService.parseTransactionMap', () {
    test('parses valid expense and income payloads', () {
      final expense = TransactionCaptureService.parseTransactionMap({
        'type': 'expense',
        'title': 'Kopi Kenangan',
        'amount': 25000,
        'category': 'Makan',
        'note': 'Sumber: GoPay',
        'createdAt': DateTime(2026, 12, 13, 16, 40).millisecondsSinceEpoch,
      });

      expect(expense, isNotNull);
      expect(expense!.type, EntryKind.expense);
      expect(expense.title, 'Kopi Kenangan');
      expect(expense.amount, 25000);
      expect(expense.category, 'Makan');
      expect(expense.note, 'Sumber: GoPay');
      expect(expense.id, isNull);

      final income = TransactionCaptureService.parseTransactionMap({
        'type': 'income',
        'title': 'Terima dari BUDI',
        'amount': 1500000,
        'category': 'Lainnya',
      });
      expect(income, isNotNull);
      expect(income!.type, EntryKind.income);
      expect(income.amount, 1500000);
    });

    test('rejects invalid type, empty title, or non-positive amount', () {
      expect(
        TransactionCaptureService.parseTransactionMap({
          'type': 'task',
          'title': 'Salah',
          'amount': 1000,
        }),
        isNull,
      );
      expect(
        TransactionCaptureService.parseTransactionMap({
          'type': 'expense',
          'title': '   ',
          'amount': 1000,
        }),
        isNull,
      );
      expect(
        TransactionCaptureService.parseTransactionMap({
          'type': 'expense',
          'title': 'Nol',
          'amount': 0,
        }),
        isNull,
      );
    });

    test('truncates overly long titles to 120 characters', () {
      final entry = TransactionCaptureService.parseTransactionMap({
        'type': 'expense',
        'title': 'A' * 150,
        'amount': 50000,
      });

      expect(entry, isNotNull);
      expect(entry!.title.length, 120);
    });
  });
}
