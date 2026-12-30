import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/di/injection.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/rolling_number.dart';
import '../../../finance/presentation/bloc/finance_bloc.dart';
import '../../../finance/presentation/bloc/finance_event_state.dart';
import '../../../notification_capture/data/transaction_capture_service.dart';
import '../../../settings/presentation/pages/settings_page.dart';
import '../../../vehicles/domain/entities/vehicle_entity.dart';
import '../../../vehicles/presentation/bloc/vehicle_bloc.dart';
import '../../domain/entities/entry_entity.dart';
import '../bloc/entries_bloc.dart';
import '../bloc/entries_event_state.dart';
import '../entry_sections.dart';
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
  DateTime _today = DateTime.now();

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
      _refreshDay();
    }
  }

  /// Updates the date and due labels, and the month balance on a new day.
  void _refreshDay() {
    final now = DateTime.now();
    if (!DateUtils.isSameDay(now, _today)) {
      context.read<FinanceSummaryBloc>().add(const FinanceSummaryStarted());
    }
    setState(() => _today = now);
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

    return Scaffold(
      body: BlocBuilder<EntriesBloc, EntriesState>(
        builder: (context, state) {
          final vehiclesById = {
            for (final v in context.watch<VehicleBloc>().state.vehicles)
              v.id: v,
          };

          return CustomScrollView(
            slivers: [
              SliverAppBar(
                pinned: true,
                title: Text(formatLongDate(DateTime.now())),
                actions: [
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
              SliverToBoxAdapter(child: _buildHeader(colors)),
              SliverToBoxAdapter(child: _buildFilters(context, state)),
              ..._buildBody(context, state, vehiclesById, colors),
            ],
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        // Every tab stays mounted, so two buttons must not share a hero tag.
        heroTag: null,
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

  Widget _buildHeader(CeilaColors colors) {
    return ColoredBox(
      color: colors.header,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _MonthBalance(),
            const SizedBox(height: 18),
            TextField(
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
          ],
        ),
      ),
    );
  }

  Widget _buildFilters(BuildContext context, EntriesState state) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      child: Row(
        children: [
          for (final tab in EntriesTab.values) ...[
            _FilterTabButton(
              label: _tabLabel(tab),
              selected: state.tab == tab,
              onTap: () =>
                  context.read<EntriesBloc>().add(EntriesTabChanged(tab)),
            ),
            if (tab != EntriesTab.values.last) const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }

  List<Widget> _buildBody(
    BuildContext context,
    EntriesState state,
    Map<int, VehicleEntity> vehiclesById,
    CeilaColors colors,
  ) {
    if (state.loading) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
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
          ),
        ),
      ];
    }

    if (state.error != null) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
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
          ),
        ),
      ];
    }

    if (state.entries.isEmpty) {
      final hasQuery = state.query.trim().isNotEmpty;
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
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
          ),
        ),
      ];
    }

    final now = DateTime.now();
    final sections = buildEntrySections(
      state.entries,
      vehicleKm: {for (final v in vehiclesById.values) v.id: v.currentKm},
      now: now,
    );

    return [
      if (sections.attention.isNotEmpty)
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          sliver: SliverToBoxAdapter(
            child: _AttentionBlock(
              entries: sections.attention,
              vehiclesById: vehiclesById,
              now: now,
            ),
          ),
        ),
      for (final day in sections.days) ...[
        SliverToBoxAdapter(
          child: _DayHeading(day: day, now: now),
        ),
        SliverList.separated(
          itemCount: day.entries.length,
          separatorBuilder: (_, _) => const Divider(indent: 68, endIndent: 16),
          itemBuilder: (context, index) => _EntryRow(
            entry: day.entries[index],
            vehicle: vehiclesById[day.entries[index].vehicleId],
          ),
        ),
      ],
      const SliverPadding(padding: EdgeInsets.only(bottom: 96)),
    ];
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

/// What is left of this month's money, whatever period the money tab shows.
class _MonthBalance extends StatelessWidget {
  const _MonthBalance();

  @override
  Widget build(BuildContext context) {
    final state = context.watch<FinanceSummaryBloc>().state;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Sisa uang bulan ini',
          style: TextStyle(color: CeilaColors.onHeaderMuted, fontSize: 14),
        ),
        const SizedBox(height: 2),
        if (state.error != null)
          const Text(
            'Tidak dapat dimuat',
            style: TextStyle(
              color: CeilaColors.onHeader,
              fontSize: 20,
              fontWeight: FontWeight.w700,
            ),
          )
        else
          FittedBox(
            fit: BoxFit.scaleDown,
            child: RollingNumber(
              formatRupiah(state.monthBalance),
              style: const TextStyle(
                color: CeilaColors.onHeader,
                fontSize: 38,
                height: 1.2,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
              ),
            ),
          ),
      ],
    );
  }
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
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? scheme.primary : colors.surfaceSubtle,
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(22),
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            alignment: Alignment.center,
            child: Text(
              label,
              style: TextStyle(
                color: selected ? scheme.onPrimary : colors.textSecondary,
                fontWeight: FontWeight.w600,
                fontSize: 14,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The one loud element on the page: late tasks and services that are due.
class _AttentionBlock extends StatefulWidget {
  final List<EntryEntity> entries;
  final Map<int, VehicleEntity> vehiclesById;
  final DateTime now;

  const _AttentionBlock({
    required this.entries,
    required this.vehiclesById,
    required this.now,
  });

  @override
  State<_AttentionBlock> createState() => _AttentionBlockState();
}

class _AttentionBlockState extends State<_AttentionBlock> {
  static const _collapsedCount = 4;

  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final hidden = _expanded ? 0 : widget.entries.length - _collapsedCount;
    final visible = hidden > 0
        ? widget.entries.take(_collapsedCount)
        : widget.entries;
    return Material(
      color: CeilaColors.signal,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Text(
                'Perlu perhatian',
                style: TextStyle(
                  color: CeilaColors.onSignal,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            for (final entry in visible)
              _AttentionRow(
                entry: entry,
                vehicle: widget.vehiclesById[entry.vehicleId],
                now: widget.now,
              ),
            if (hidden > 0)
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: CeilaColors.onSignal,
                ),
                onPressed: () => setState(() => _expanded = true),
                child: Text('Tampilkan $hidden lainnya'),
              ),
          ],
        ),
      ),
    );
  }
}

class _AttentionRow extends StatelessWidget {
  final EntryEntity entry;
  final VehicleEntity? vehicle;
  final DateTime now;

  const _AttentionRow({required this.entry, this.vehicle, required this.now});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => showEntryForm(context, existing: entry),
      onLongPress: () => _confirmDeleteEntry(context, entry),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 2, 16, 2),
        child: Row(
          children: [
            SizedBox.square(
              dimension: 48,
              child: entry.type == EntryKind.task
                  ? Checkbox(
                      value: entry.isDone,
                      side: const BorderSide(
                        color: CeilaColors.onSignal,
                        width: 2,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(6),
                      ),
                      onChanged: (v) => context.read<EntriesBloc>().add(
                        TaskToggled(entry.id!, v ?? false),
                      ),
                    )
                  : const Icon(
                      Icons.build_outlined,
                      size: 20,
                      color: CeilaColors.onSignal,
                    ),
            ),
            Expanded(
              flex: 3,
              child: Text(
                vehicle == null
                    ? entry.title
                    : '${entry.title}, ${vehicle!.name}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: CeilaColors.onSignal,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: Text(
                attentionLabel(entry, vehicleKm: vehicle?.currentKm, now: now),
                textAlign: TextAlign.end,
                style: const TextStyle(
                  color: CeilaColors.onSignal,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DayHeading extends StatelessWidget {
  final EntryDay day;
  final DateTime now;

  const _DayHeading({required this.day, required this.now});

  @override
  Widget build(BuildContext context) {
    final colors = CeilaColors.of(context);
    final balance = day.balance;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              formatDayHeading(day.day, now),
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
          ),
          if (balance != null)
            Text(
              balance > 0 ? '+${formatRupiah(balance)}' : formatRupiah(balance),
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
        ],
      ),
    );
  }
}

class _EntryRow extends StatelessWidget {
  final EntryEntity entry;
  final VehicleEntity? vehicle;

  const _EntryRow({required this.entry, this.vehicle});

  @override
  Widget build(BuildContext context) {
    final colors = CeilaColors.of(context);
    final small = Theme.of(context).textTheme.bodySmall;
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

    return InkWell(
      onTap: () => showEntryForm(context, existing: entry),
      onLongPress: () => _confirmDeleteEntry(context, entry),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        child: Row(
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
                          : colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _subtitleText(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: small,
                  ),
                  if (entry.note != null && entry.note!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      entry.note!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: small,
                    ),
                  ],
                  if (recurrenceLabel != null) ...[
                    const SizedBox(height: 6),
                    CeilaStatusTag(
                      label: recurrenceLabel,
                      tone: colors.task,
                      icon: Icons.repeat,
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
                  fontSize: 15,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: entry.type == EntryKind.income
                      ? colors.income.fg
                      : colors.textPrimary,
                ),
              ),
            ],
          ],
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
      case EntryKind.expense:
        final category = entry.category;
        if (category != null && category.isNotEmpty) return category;
        return entry.type == EntryKind.income ? 'Pemasukan' : 'Pengeluaran';
      case EntryKind.maintenance:
        final details = [
          if (vehicle != null) vehicle!.name,
          if (entry.dueDate != null) 'Jadwal ${formatDateTime(entry.dueDate!)}',
          if (entry.nextKm != null)
            'Berikutnya ${formatNumber(entry.nextKm!)} km',
          if (entry.odometerKm != null) '${formatNumber(entry.odometerKm!)} km',
        ];
        return details.isEmpty ? 'Perawatan kendaraan' : details.join(', ');
    }
  }
}

Future<void> _confirmDeleteEntry(
  BuildContext context,
  EntryEntity entry,
) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Hapus catatan?'),
      content: Text(
        'Hapus "${entry.title}"? Tindakan ini tidak bisa dibatalkan.',
      ),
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
