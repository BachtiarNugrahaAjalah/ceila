import 'dart:convert';

import 'package:ceila/features/entries/domain/entities/entry_entity.dart';
import 'package:ceila/features/entries/domain/repositories/entries_repository.dart';
import 'package:ceila/features/entries/domain/usecases/entry_usecases.dart';
import 'package:ceila/features/notification_capture/data/transaction_capture_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockEntriesRepository extends Mock implements EntriesRepository {}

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

    test('allows a missing amount only for a draft', () {
      final raw = {'type': 'expense', 'title': 'Pembayaran DANA'};
      expect(TransactionCaptureService.parseTransactionMap(raw), isNull);
      final draft = TransactionCaptureService.parseTransactionMap(
        raw,
        requireAmount: false,
      );
      expect(draft!.title, 'Pembayaran DANA');
      expect(draft.amount, isNull);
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

  group('TransactionCaptureService.drainPending', () {
    const channel = MethodChannel('ceila/tx_capture');
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    late _MockEntriesRepository repository;
    late List<Map<String, Object>> queue;

    Map<String, Object> tx(String id, {int amount = 1000}) => {
      'id': id,
      'type': 'expense',
      'title': id,
      'amount': amount,
    };

    setUpAll(() {
      registerFallbackValue(
        EntryEntity(
          type: EntryKind.expense,
          title: 'x',
          createdAt: DateTime(2026),
        ),
      );
    });

    setUp(() {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      repository = _MockEntriesRepository();
      queue = [];
      // Stands in for the native queue in TransactionCaptureBridge.
      binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        switch (call.method) {
          case 'getPendingTransactions':
            return jsonEncode(queue);
          case 'removePendingTransaction':
            final id = (call.arguments as Map)['id'];
            queue.removeWhere((item) => item['id'] == id);
            return null;
        }
        throw MissingPluginException(call.method);
      });
    });

    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
      binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    });

    test('keeps a transaction queued when saving it fails', () async {
      queue = [tx('gagal'), tx('sukses')];
      when(() => repository.addEntry(any())).thenAnswer((call) async {
        final entry = call.positionalArguments.single as EntryEntity;
        if (entry.title == 'gagal') throw Exception('database error');
        return 1;
      });
      final previousOnError = FlutterError.onError;
      final errors = <FlutterErrorDetails>[];
      FlutterError.onError = errors.add;
      addTearDown(() => FlutterError.onError = previousOnError);

      final saved = await TransactionCaptureService(
        AddEntry(repository),
      ).drainPending();

      expect(saved, 1);
      expect(queue.map((item) => item['id']), ['gagal']);
      expect(errors, hasLength(1));
    });

    test('drops invalid transactions from the queue', () async {
      queue = [tx('nol', amount: 0)];

      final saved = await TransactionCaptureService(
        AddEntry(repository),
      ).drainPending();

      expect(saved, 0);
      expect(queue, isEmpty);
    });
  });
}
