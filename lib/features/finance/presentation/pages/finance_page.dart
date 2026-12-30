import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/rolling_number.dart';
import '../bloc/finance_bloc.dart';
import '../bloc/finance_event_state.dart';

class FinanceSummaryPage extends StatelessWidget {
  const FinanceSummaryPage({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = CeilaColors.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Ringkasan keuangan')),
      body: BlocBuilder<FinanceSummaryBloc, FinanceSummaryState>(
        // Keep the old numbers while a new period loads, so they roll over.
        buildWhen: (previous, next) =>
            !next.loading || previous.loading || previous.error != null,
        builder: (context, state) {
          if (state.loading) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 12),
                  Text(
                    'Menghitung ringkasan...',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            );
          }
          if (state.error != null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CeilaIconBadge(
                      icon: Icons.error_outline,
                      tone: colors.expense,
                      size: 52,
                      iconSize: 26,
                    ),
                    const SizedBox(height: 14),
                    Text(
                      state.error!,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () => context.read<FinanceSummaryBloc>().add(
                        const FinanceSummaryStarted(),
                      ),
                      child: const Text('Coba lagi'),
                    ),
                  ],
                ),
              ),
            );
          }

          final totalFlow = state.totalIncome + state.totalExpense;
          final incomeRatio = totalFlow == 0
              ? 0.0
              : state.totalIncome / totalFlow;

          return ListView(
            padding: EdgeInsets.zero,
            children: [
              _BalanceBlock(
                label: 'Saldo ${_periodLabel(state.period)}',
                balance: state.balance,
                incomeRatio: totalFlow == 0 ? null : incomeRatio,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SegmentedButton<FinancePeriod>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: FinancePeriod.today,
                          label: Text('Hari ini'),
                        ),
                        ButtonSegment(
                          value: FinancePeriod.week,
                          label: Text('7 hari'),
                        ),
                        ButtonSegment(
                          value: FinancePeriod.month,
                          label: Text('Bulan'),
                        ),
                        ButtonSegment(
                          value: FinancePeriod.all,
                          label: Text('Semua'),
                        ),
                      ],
                      selected: {state.period},
                      onSelectionChanged: (selection) {
                        context.read<FinanceSummaryBloc>().add(
                          FinanceSummaryPeriodChanged(selection.first),
                        );
                      },
                    ),
                    const SizedBox(height: 12),
                    _FlowRow(
                      label: 'Pemasukan',
                      value: state.totalIncome,
                      icon: Icons.arrow_downward_rounded,
                      tone: colors.income,
                    ),
                    const Divider(indent: 52),
                    _FlowRow(
                      label: 'Pengeluaran',
                      value: state.totalExpense,
                      icon: Icons.arrow_upward_rounded,
                      tone: colors.expense,
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  String _periodLabel(FinancePeriod period) => switch (period) {
    FinancePeriod.today => 'hari ini',
    FinancePeriod.week => '7 hari terakhir',
    FinancePeriod.month => 'bulan ini',
    FinancePeriod.all => 'keseluruhan',
  };
}

class _BalanceBlock extends StatelessWidget {
  final String label;
  final int balance;

  /// Share of income in all money moved; null when nothing moved.
  final double? incomeRatio;

  const _BalanceBlock({
    required this.label,
    required this.balance,
    required this.incomeRatio,
  });

  @override
  Widget build(BuildContext context) {
    const muted = TextStyle(color: CeilaColors.onHeaderMuted, fontSize: 14);
    final ratio = incomeRatio;
    final incomePercent = ((ratio ?? 0) * 100).round();
    return ColoredBox(
      color: CeilaColors.of(context).header,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: muted),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: RollingNumber(
                formatRupiah(balance),
                style: const TextStyle(
                  color: CeilaColors.onHeader,
                  fontSize: 38,
                  height: 1.2,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                ),
              ),
            ),
            const SizedBox(height: 16),
            if (ratio == null)
              const Text('Belum ada transaksi pada periode ini.', style: muted)
            else ...[
              SizedBox(
                height: 10,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (ratio > 0) _bar(ratio, CeilaColors.incomeOnHeader),
                    if (ratio > 0 && ratio < 1) const SizedBox(width: 3),
                    if (ratio < 1) _bar(1 - ratio, CeilaColors.expenseOnHeader),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Pemasukan $incomePercent%, pengeluaran ${100 - incomePercent}%',
                style: muted,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _bar(double share, Color color) => Expanded(
    flex: (share * 1000).round().clamp(1, 1000),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(5),
      ),
    ),
  );
}

class _FlowRow extends StatelessWidget {
  final String label;
  final int value;
  final IconData icon;
  final CeilaTone tone;

  const _FlowRow({
    required this.label,
    required this.value,
    required this.icon,
    required this.tone,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        children: [
          CeilaIconBadge(icon: icon, tone: tone),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: RollingNumber(
                formatRupiah(value),
                style: TextStyle(
                  color: tone.fg,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
