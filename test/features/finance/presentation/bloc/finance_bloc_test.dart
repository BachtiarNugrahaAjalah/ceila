import 'dart:async';

import 'package:ceila/features/entries/domain/entities/entry_entity.dart';
import 'package:ceila/features/entries/domain/repositories/entries_repository.dart';
import 'package:ceila/features/finance/presentation/bloc/finance_bloc.dart';
import 'package:ceila/features/finance/presentation/bloc/finance_event_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockEntriesRepository extends Mock implements EntriesRepository {}

void main() {
  late _MockEntriesRepository repository;
  late StreamController<List<EntryEntity>> controller;
  late FinanceSummaryBloc bloc;

  final fixedNow = DateTime(2026, 12, 13, 15, 0);

  final sampleEntries = [
    EntryEntity(
      id: 1,
      type: EntryKind.income,
      title: 'Gaji hari ini',
      createdAt: DateTime(2026, 12, 13, 9, 0),
      amount: 100000,
    ),
    EntryEntity(
      id: 2,
      type: EntryKind.expense,
      title: 'Makan 3 hari lalu',
      createdAt: DateTime(2026, 12, 10, 12, 0),
      amount: 40000,
    ),
    EntryEntity(
      id: 3,
      type: EntryKind.expense,
      title: 'Belanja awal bulan',
      createdAt: DateTime(2026, 12, 1, 10, 0),
      amount: 25000,
    ),
    EntryEntity(
      id: 4,
      type: EntryKind.income,
      title: 'Bonus bulan lalu',
      createdAt: DateTime(2026, 11, 15, 10, 0),
      amount: 500000,
    ),
  ];

  setUpAll(() {
    registerFallbackValue(const WatchEntriesParams());
  });

  setUp(() {
    repository = _MockEntriesRepository();
    controller = StreamController<List<EntryEntity>>.broadcast();
    when(
      () => repository.watchEntries(any()),
    ).thenAnswer((_) => controller.stream);
    bloc = FinanceSummaryBloc(repository, now: () => fixedNow);
  });

  tearDown(() async {
    await bloc.close();
    await controller.close();
  });

  test('computes month summary by default and updates on period changes', () async {
    bloc.add(const FinanceSummaryStarted());
    await Future<void>.delayed(Duration.zero); // let the bloc subscribe
    controller.add(sampleEntries);
    await Future<void>.delayed(Duration.zero);

    expect(bloc.state.loading, isFalse);
    expect(bloc.state.totalIncome, 100000);
    expect(bloc.state.totalExpense, 65000);
    expect(bloc.state.balance, 35000);

    bloc.add(const FinanceSummaryPeriodChanged(FinancePeriod.today));
    await Future<void>.delayed(Duration.zero);
    controller.add(sampleEntries);
    await Future<void>.delayed(Duration.zero);

    expect(bloc.state.totalIncome, 100000);
    expect(bloc.state.totalExpense, 0);
    expect(bloc.state.balance, 100000);
    expect(bloc.state.monthBalance, 35000);

    bloc.add(const FinanceSummaryPeriodChanged(FinancePeriod.week));
    await Future<void>.delayed(Duration.zero);
    controller.add(sampleEntries);
    await Future<void>.delayed(Duration.zero);

    expect(bloc.state.totalIncome, 100000);
    expect(bloc.state.totalExpense, 40000);
    expect(bloc.state.balance, 60000);

    bloc.add(const FinanceSummaryPeriodChanged(FinancePeriod.all));
    await Future<void>.delayed(Duration.zero);
    controller.add(sampleEntries);
    await Future<void>.delayed(Duration.zero);

    expect(bloc.state.totalIncome, 600000);
    expect(bloc.state.totalExpense, 65000);
    expect(bloc.state.balance, 535000);
  });

  test('emits error state when finance stream fails', () async {
    bloc.add(const FinanceSummaryStarted());
    await Future<void>.delayed(Duration.zero); // let the bloc subscribe
    controller.addError(Exception('db error'));
    await Future<void>.delayed(Duration.zero);

    expect(bloc.state.loading, isFalse);
    expect(bloc.state.error, isNotNull);
  });
}
