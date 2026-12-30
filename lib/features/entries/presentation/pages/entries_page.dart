import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/di/injection.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formatters.dart';
import '../../../finance/presentation/pages/finance_page.dart';
import '../../../notification_capture/data/transaction_capture_service.dart';
import '../../../settings/presentation/pages/settings_page.dart';
import '../../../vehicles/domain/entities/vehicle_entity.dart';
import '../../../vehicles/presentation/bloc/vehicle_bloc.dart';
import '../../../vehicles/presentation/pages/vehicles_page.dart';
import '../../domain/entities/entry_entity.dart';
import '../bloc/entries_bloc.dart';
import '../bloc/entries_event_state.dart';
import '../widgets/entry_form_sheet.dart';

class EntriesPage extends StatefulWidget {
  const EntriesPage({super.key});

  @override
  State<EntriesPage> createState() => _EntriesPageState();
}

class _EntriesPageState extends State<EntriesPage> with WidgetsBindingObserver {
  static const _searchDebounceDuration = Duration(milliseconds: 250);

  final _search = TextEditingController();
  final _txCapture = sl<TransactionCaptureService>();
  Timer? _searchDebounce;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _txCapture.pendingDraft.addListener(_handlePendingDraft);
    WidgetsBinding.instance.addPostFrameCallback((_) => _handlePendingDraft());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_txCapture.drainPending());
      unawaited(_txCapture.checkDraft());
    }
  }

  void _handlePendingDraft() {
    if (!mounted) return;
    final draft = _txCapture.pendingDraft.value;
    if (draft == null) return;
    _txCapture.clearDraft();
    unawaited(showEntryForm(context, prefill: draft));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _txCapture.pendingDraft.removeListener(_handlePendingDraft);
    _searchDebounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    setState(() {});
    _searchDebounce?.cancel();
    _searchDebounce = Timer(_searchDebounceDuration, () {
      if (!mounted) return;
      context.read<EntriesBloc>().add(EntriesQueryChanged(value));
    });
  }

  void _clearSearch() {
    _searchDebounce?.cancel();
    _search.clear();
    context.read<EntriesBloc>().add(const EntriesQueryChanged(''));
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final colors = CeilaColors.of(context);
    final reducedMotion = MediaQuery.disableAnimationsOf(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Ceila'),
        actions: [
          IconButton(
            tooltip: 'Ringkasan keuangan',
            icon: const Icon(Icons.account_balance_wallet_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const FinanceSummaryPage()),
            ),
          ),
          IconButton(
            tooltip: 'Kendaraan',
            icon: const Icon(Icons.directions_car_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const VehiclesPage()),
            ),
          ),
          IconButton(
            tooltip: 'Pengaturan',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const SettingsPage()),
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: BlocBuilder<EntriesBloc, EntriesState>(
        builder: (context, state) {
          final vehiclesById = {
            for (final v in context.watch<VehicleBloc>().state.vehicles)
              v.id: v,
          };

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                child: TextField(
                  controller: _search,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: 'Cari judul atau catatan',
                    prefixIcon: Icon(Icons.search, color: colors.textSecondary),
                    suffixIcon: _search.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Hapus pencarian',
                            icon: const Icon(Icons.clear),
                            onPressed: _clearSearch,
                          ),
                  ),
                  onChanged: _onSearchChanged,
                ),
              ),
              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    for (final tab in EntriesTab.values) ...[
                      _FilterTabButton(
                        label: _tabLabel(tab),
                        selected: state.tab == tab,
                        onTap: () => context.read<EntriesBloc>().add(
                          EntriesTabChanged(tab),
                        ),
                      ),
                      if (tab != EntriesTab.values.last)
                        const SizedBox(width: 8),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: AnimatedSwitcher(
                  duration: reducedMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  child: _buildBody(context, state, vehiclesById, colors),
                ),
              ),
            ],
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showEntryForm(
          context,
          initialType: _defaultEntryKindForTab(
            context.read<EntriesBloc>().state.tab,
          ),
        ),
        icon: const Icon(Icons.add),
        label: const Text('Catat'),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    EntriesState state,
    Map<int, VehicleEntity> vehiclesById,
    CeilaColors colors,
  ) {
    if (state.loading) {
      return Center(
        key: const ValueKey('loading'),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 12),
            Text(
              'Memuat catatan...',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      );
    }

    if (state.error != null) {
      return Center(
        key: const ValueKey('error'),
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
                onPressed: () =>
                    context.read<EntriesBloc>().add(const EntriesStarted()),
                child: const Text('Coba lagi'),
              ),
            ],
          ),
        ),
      );
    }

    if (state.entries.isEmpty) {
      final hasQuery = state.query.trim().isNotEmpty;
      return Center(
        key: ValueKey('empty_${state.tab.name}_$hasQuery'),
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CeilaIconBadge(
                icon: hasQuery ? Icons.search_off : _tabIcon(state.tab),
                tone: _tabTone(state.tab, colors),
                size: 56,
                iconSize: 28,
              ),
              const SizedBox(height: 16),
              Text(
                hasQuery
                    ? 'Tidak ada catatan untuk "${state.query.trim()}"'
                    : _emptyHeadline(state.tab),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 6),
              Text(
                hasQuery
                    ? 'Coba kata kunci lain atau hapus pencarian.'
                    : _emptySubtitle(state.tab),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 18),
              if (hasQuery)
                OutlinedButton(
                  onPressed: _clearSearch,
                  child: const Text('Hapus pencarian'),
                )
              else
                FilledButton.icon(
                  onPressed: () => showEntryForm(
                    context,
                    initialType: _defaultEntryKindForTab(state.tab),
                  ),
                  icon: const Icon(Icons.add),
                  label: const Text('Tambah catatan'),
                ),
            ],
          ),
        ),
      );
    }

    var overdueCount = 0;
    var dueMaintenanceCount = 0;
    for (final entry in state.entries) {
      if (entry.isOverdue) overdueCount++;
      final vehicle = entry.vehicleId == null
          ? null
          : vehiclesById[entry.vehicleId];
      if (entry.isMaintenanceDue(vehicleCurrentKm: vehicle?.currentKm)) {
        dueMaintenanceCount++;
      }
    }
    final hasAlerts = overdueCount > 0 || dueMaintenanceCount > 0;

    return ListView.separated(
      key: ValueKey('list_${state.tab.name}'),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
      itemCount: state.entries.length + (hasAlerts ? 1 : 0),
      separatorBuilder: (context, index) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        if (hasAlerts && index == 0) {
          return _AttentionStrip(
            overdueCount: overdueCount,
            dueMaintenanceCount: dueMaintenanceCount,
          );
        }
        final entry = state.entries[hasAlerts ? index - 1 : index];
        return _EntryCard(
          entry: entry,
          vehicle: entry.vehicleId == null
              ? null
              : vehiclesById[entry.vehicleId],
        );
      },
    );
  }

  String _tabLabel(EntriesTab tab) => switch (tab) {
    EntriesTab.all => 'Semua',
    EntriesTab.tasks => 'Tugas',
    EntriesTab.finance => 'Keuangan',
    EntriesTab.maintenance => 'Perawatan',
  };

  IconData _tabIcon(EntriesTab tab) => switch (tab) {
    EntriesTab.all => Icons.notes_rounded,
    EntriesTab.tasks => Icons.check_circle_outline,
    EntriesTab.finance => Icons.account_balance_wallet_outlined,
    EntriesTab.maintenance => Icons.build_outlined,
  };

  CeilaTone _tabTone(EntriesTab tab, CeilaColors colors) => switch (tab) {
    EntriesTab.all => colors.task,
    EntriesTab.tasks => colors.task,
    EntriesTab.finance => colors.income,
    EntriesTab.maintenance => colors.maintenance,
  };

  EntryKind _defaultEntryKindForTab(EntriesTab tab) => switch (tab) {
    EntriesTab.all => EntryKind.task,
    EntriesTab.tasks => EntryKind.task,
    EntriesTab.finance => EntryKind.expense,
    EntriesTab.maintenance => EntryKind.maintenance,
  };

  String _emptyHeadline(EntriesTab tab) => switch (tab) {
    EntriesTab.all => 'Belum ada catatan',
    EntriesTab.tasks => 'Belum ada tugas',
    EntriesTab.finance => 'Belum ada catatan keuangan',
    EntriesTab.maintenance => 'Belum ada catatan perawatan',
  };

  String _emptySubtitle(EntriesTab tab) => switch (tab) {
    EntriesTab.all =>
      'Catat tugas, pengeluaran, pemasukan, atau jadwal servis di satu tempat.',
    EntriesTab.tasks => 'Tambahkan tugas beserta tenggat agar tidak terlewat.',
    EntriesTab.finance =>
      'Catat pemasukan dan pengeluaran harian untuk memantau saldo.',
    EntriesTab.maintenance =>
      'Simpan riwayat ganti oli atau servis beserta jadwal berikutnya.',
  };
}

class _FilterTabButton extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _FilterTabButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CeilaColors.of(context);
    return Material(
      color: selected ? colors.task.bg : colors.surface,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? colors.task.fg : colors.border,
              width: selected ? 1.4 : 1,
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              color: selected ? colors.task.fg : colors.textSecondary,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              fontSize: 14,
            ),
          ),
        ),
      ),
    );
  }
}

class _AttentionStrip extends StatelessWidget {
  final int overdueCount;
  final int dueMaintenanceCount;

  const _AttentionStrip({
    required this.overdueCount,
    required this.dueMaintenanceCount,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CeilaColors.of(context);
    final tone = overdueCount > 0 ? colors.expense : colors.maintenance;
    final parts = [
      if (overdueCount > 0) '$overdueCount tugas terlambat',
      if (dueMaintenanceCount > 0) '$dueMaintenanceCount servis jatuh tempo',
    ];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: tone.bg,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(Icons.warning_amber_rounded, color: tone.fg, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              parts.join(' • '),
              style: TextStyle(
                color: tone.fg,
                fontWeight: FontWeight.w600,
                fontSize: 13.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EntryCard extends StatelessWidget {
  final EntryEntity entry;
  final VehicleEntity? vehicle;

  const _EntryCard({required this.entry, this.vehicle});

  @override
  Widget build(BuildContext context) {
    final colors = CeilaColors.of(context);
    final overdue = entry.isOverdue;
    final maintenanceDue = entry.isMaintenanceDue(
      vehicleCurrentKm: vehicle?.currentKm,
    );
    final maintenanceSoon = entry.isMaintenanceApproaching(
      vehicleCurrentKm: vehicle?.currentKm,
    );
    final recurrenceLabel =
        entry.reminderMode == TaskReminderMode.recurringTask &&
            entry.recurrenceRule != null
        ? switch (entry.recurrenceRule!) {
            TaskRecurrence.daily => 'Harian',
            TaskRecurrence.weekly => 'Mingguan',
            TaskRecurrence.monthly => 'Bulanan',
          }
        : null;

    final isFinance =
        entry.type == EntryKind.income || entry.type == EntryKind.expense;
    final cardBorderColor = (overdue || maintenanceDue)
        ? colors.expense.fg.withValues(alpha: 0.45)
        : colors.border;

    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: cardBorderColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => showEntryForm(context, existing: entry),
        onLongPress: () => _confirmDelete(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _buildLeading(context, colors),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontSize: 15.5,
                        decoration: entry.isDone
                            ? TextDecoration.lineThrough
                            : null,
                        color: entry.isDone
                            ? colors.textSecondary
                            : (overdue || maintenanceDue)
                            ? colors.expense.fg
                            : colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _subtitleText(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    if (entry.note != null && entry.note!.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        entry.note!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                    if (overdue ||
                        maintenanceDue ||
                        maintenanceSoon ||
                        recurrenceLabel != null) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          if (overdue)
                            CeilaStatusTag(
                              label: 'Terlambat',
                              tone: colors.expense,
                              icon: Icons.warning_amber_rounded,
                            ),
                          if (maintenanceDue)
                            CeilaStatusTag(
                              label: 'Jatuh tempo',
                              tone: colors.expense,
                              icon: Icons.warning_amber_rounded,
                            ),
                          if (maintenanceSoon)
                            CeilaStatusTag(
                              label: 'Segera servis',
                              tone: colors.maintenance,
                              icon: Icons.schedule,
                            ),
                          if (recurrenceLabel != null)
                            CeilaStatusTag(
                              label: recurrenceLabel,
                              tone: colors.task,
                              icon: Icons.repeat,
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              if (isFinance) ...[
                const SizedBox(width: 10),
                Text(
                  '${entry.type == EntryKind.income ? '+' : '-'}${formatRupiah(entry.amount ?? 0)}',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14.5,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: entry.type == EntryKind.income
                        ? colors.income.fg
                        : colors.expense.fg,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLeading(BuildContext context, CeilaColors colors) {
    if (entry.type == EntryKind.task) {
      return SizedBox(
        width: 40,
        height: 40,
        child: Checkbox(
          value: entry.isDone,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
          onChanged: (v) => context.read<EntriesBloc>().add(
            TaskToggled(entry.id!, v ?? false),
          ),
        ),
      );
    }
    return switch (entry.type) {
      EntryKind.income => CeilaIconBadge(
        icon: Icons.arrow_downward_rounded,
        tone: colors.income,
      ),
      EntryKind.expense => CeilaIconBadge(
        icon: Icons.arrow_upward_rounded,
        tone: colors.expense,
      ),
      EntryKind.maintenance => CeilaIconBadge(
        icon: Icons.build_outlined,
        tone: colors.maintenance,
      ),
      EntryKind.task => const SizedBox.shrink(),
    };
  }

  String _subtitleText() {
    switch (entry.type) {
      case EntryKind.task:
        return entry.dueDate == null
            ? 'Tugas'
            : 'Tenggat ${formatDateTime(entry.dueDate!)}';
      case EntryKind.income:
        return [
          'Pemasukan',
          if (entry.category != null && entry.category!.isNotEmpty)
            entry.category!,
        ].join(' • ');
      case EntryKind.expense:
        return [
          'Pengeluaran',
          if (entry.category != null && entry.category!.isNotEmpty)
            entry.category!,
        ].join(' • ');
      case EntryKind.maintenance:
        final details = [
          if (vehicle != null) vehicle!.name,
          if (entry.dueDate != null)
            'Jadwal ${formatDateTime(entry.dueDate!)}',
          if (entry.nextKm != null)
            'Berikutnya ${formatNumber(entry.nextKm!)} km',
          if (entry.odometerKm != null)
            '${formatNumber(entry.odometerKm!)} km',
        ];
        return details.isEmpty ? 'Perawatan kendaraan' : details.join(' • ');
    }
  }

  Future<void> _confirmDelete(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Hapus catatan?'),
        content: Text('Hapus "${entry.title}"? Tindakan ini tidak bisa dibatalkan.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      context.read<EntriesBloc>().add(EntryDeleted(entry.id!));
    }
  }
}
