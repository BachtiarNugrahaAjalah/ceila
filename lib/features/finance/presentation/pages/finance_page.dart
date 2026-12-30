import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formatters.dart';
import '../bloc/finance_bloc.dart';
import '../bloc/finance_event_state.dart';

class FinanceSummaryPage extends StatelessWidget {
  const FinanceSummaryPage({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = CeilaColors.of(context);
    final reducedMotion = MediaQuery.disableAnimationsOf(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Ringkasan keuangan')),
      body: BlocBuilder<FinanceSummaryBloc, FinanceSummaryState>(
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
          final balanceTone = state.balance < 0 ? colors.expense : colors.task;

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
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
              const SizedBox(height: 18),
              AnimatedSwitcher(
                duration: reducedMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 200),
                child: Column(
                  key: ValueKey(
                    '${state.period.name}_${state.totalIncome}_${state.totalExpense}',
                  ),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: colors.surface,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: colors.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              CeilaIconBadge(
                                icon: Icons.account_balance_wallet_outlined,
                                tone: balanceTone,
                                size: 38,
                                iconSize: 19,
                              ),
                              const SizedBox(width: 10),
                              Text(
                                'Saldo ${_periodLabel(state.period)}',
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(fontWeight: FontWeight.w600),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              formatRupiah(state.balance),
                              style: Theme.of(context).textTheme.headlineSmall
                                  ?.copyWith(
                                    fontSize: 30,
                                    fontWeight: FontWeight.w800,
                                    color: state.balance < 0
                                        ? colors.expense.fg
                                        : colors.textPrimary,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          if (totalFlow > 0) ...[
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: SizedBox(
                                height: 8,
                                child: Row(
                                  children: [
                                    if (state.totalIncome > 0)
                                      Expanded(
                                        flex: (incomeRatio * 1000)
                                            .round()
                                            .clamp(1, 1000),
                                        child: ColoredBox(
                                          color: colors.income.fg,
                                        ),
                                      ),
                                    if (state.totalIncome > 0 &&
                                        state.totalExpense > 0)
                                      const SizedBox(width: 3),
                                    if (state.totalExpense > 0)
                                      Expanded(
                                        flex: ((1 - incomeRatio) * 1000)
                                            .round()
                                            .clamp(1, 1000),
                                        child: ColoredBox(
                                          color: colors.expense.fg,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Pemasukan ${(incomeRatio * 100).round()}% • Pengeluaran ${100 - (incomeRatio * 100).round()}%',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ] else
                            Text(
                              'Belum ada transaksi pada periode ${_periodLabel(state.period)}.',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: _MetricTile(
                            label: 'Pemasukan',
                            value: state.totalIncome,
                            icon: Icons.arrow_downward_rounded,
                            tone: colors.income,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _MetricTile(
                            label: 'Pengeluaran',
                            value: state.totalExpense,
                            icon: Icons.arrow_upward_rounded,
                            tone: colors.expense,
                          ),
                        ),
                      ],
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

class _MetricTile extends StatelessWidget {
  final String label;
  final int value;
  final IconData icon;
  final CeilaTone tone;

  const _MetricTile({
    required this.label,
    required this.value,
    required this.icon,
    required this.tone,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tone.bg,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: tone.fg, size: 18),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: tone.fg,
                    fontWeight: FontWeight.w600,
                    fontSize: 13.5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              formatRupiah(value),
              style: TextStyle(
                color: tone.fg,
                fontWeight: FontWeight.w800,
                fontSize: 19,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
