import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../entries/domain/entities/entry_entity.dart';
import '../../../entries/domain/repositories/entries_repository.dart';
import 'finance_event_state.dart';

class FinanceSummaryBloc
    extends Bloc<FinanceSummaryEvent, FinanceSummaryState> {
  final EntriesRepository _repository;
  final DateTime Function() _now;
  StreamSubscription<List<EntryEntity>>? _sub;

  FinanceSummaryBloc(this._repository, {DateTime Function()? now})
    : _now = now ?? DateTime.now,
      super(const FinanceSummaryState()) {
    on<FinanceSummaryStarted>(_onStarted);
    on<FinanceSummaryPeriodChanged>(_onPeriod);
    on<_FinanceCalculated>(_onCalculated);
    on<_FinanceLoadFailed>(_onLoadFailed);
  }

  Future<void> _onStarted(
    FinanceSummaryStarted event,
    Emitter<FinanceSummaryState> emit,
  ) async {
    emit(state.copyWith(loading: true, clearError: true));
    await _resubscribe();
  }

  Future<void> _onPeriod(
    FinanceSummaryPeriodChanged event,
    Emitter<FinanceSummaryState> emit,
  ) async {
    emit(state.copyWith(period: event.period, loading: true, clearError: true));
    await _resubscribe();
  }

  Future<void> _resubscribe() async {
    await _sub?.cancel();
    _sub = _repository
        .watchEntries(
          const WatchEntriesParams(
            types: [EntryKind.income, EntryKind.expense],
          ),
        )
        .listen(
          (entries) {
            final (income, expense) = _totals(entries, state.period);
            final month = _totals(entries, FinancePeriod.month);
            add(_FinanceCalculated(income, expense, month.$1 - month.$2));
          },
          onError: (Object error, StackTrace stackTrace) {
            addError(error, stackTrace);
            add(const _FinanceLoadFailed());
          },
        );
  }

  (int, int) _totals(List<EntryEntity> entries, FinancePeriod period) {
    var income = 0;
    var expense = 0;
    for (final e in entries) {
      if (!_inPeriod(e.createdAt, period)) continue;
      if (e.type == EntryKind.income) income += e.amount ?? 0;
      if (e.type == EntryKind.expense) expense += e.amount ?? 0;
    }
    return (income, expense);
  }

  Future<void> _onCalculated(
    _FinanceCalculated event,
    Emitter<FinanceSummaryState> emit,
  ) async {
    emit(
      state.copyWith(
        totalIncome: event.income,
        totalExpense: event.expense,
        balance: event.income - event.expense,
        monthBalance: event.monthBalance,
        loading: false,
        clearError: true,
      ),
    );
  }

  void _onLoadFailed(
    _FinanceLoadFailed event,
    Emitter<FinanceSummaryState> emit,
  ) {
    emit(
      state.copyWith(
        loading: false,
        error: 'Ringkasan keuangan tidak dapat dimuat. Coba lagi.',
      ),
    );
  }

  bool _inPeriod(DateTime created, FinancePeriod p) {
    final now = _now();
    switch (p) {
      case FinancePeriod.today:
        return created.year == now.year &&
            created.month == now.month &&
            created.day == now.day;
      case FinancePeriod.week:
        final weekAgo = now.subtract(const Duration(days: 7));
        return !created.isBefore(weekAgo);
      case FinancePeriod.month:
        return created.year == now.year && created.month == now.month;
      case FinancePeriod.all:
        return true;
    }
  }

  @override
  Future<void> close() async {
    await _sub?.cancel();
    return super.close();
  }
}

class _FinanceCalculated extends FinanceSummaryEvent {
  final int income;
  final int expense;
  final int monthBalance;
  const _FinanceCalculated(this.income, this.expense, this.monthBalance);
  @override
  List<Object?> get props => [income, expense, monthBalance];
}

class _FinanceLoadFailed extends FinanceSummaryEvent {
  const _FinanceLoadFailed();
}
