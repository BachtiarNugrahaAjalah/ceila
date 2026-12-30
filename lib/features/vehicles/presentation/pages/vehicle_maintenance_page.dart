import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/di/injection.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/rolling_number.dart';
import '../../../entries/domain/entities/entry_entity.dart';
import '../../../entries/domain/repositories/entries_repository.dart';
import '../../../entries/presentation/bloc/entries_bloc.dart';
import '../../../entries/presentation/bloc/entries_event_state.dart';
import '../../../entries/presentation/widgets/entry_form_sheet.dart';
import '../../domain/entities/vehicle_entity.dart';
import '../bloc/vehicle_bloc.dart';
import '../bloc/vehicle_event_state.dart';
import 'vehicles_page.dart';

class VehicleMaintenancePage extends StatelessWidget {
  final int vehicleId;
  const VehicleMaintenancePage({super.key, required this.vehicleId});

  @override
  Widget build(BuildContext context) {
    final colors = CeilaColors.of(context);

    return BlocBuilder<VehicleBloc, VehicleState>(
      builder: (context, vehicleState) {
        VehicleEntity? vehicle;
        for (final v in vehicleState.vehicles) {
          if (v.id == vehicleId) {
            vehicle = v;
            break;
          }
        }
        if (vehicle == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Riwayat perawatan')),
            body: const Center(child: Text('Kendaraan tidak ditemukan.')),
          );
        }
        final currentVehicle = vehicle;

        return Scaffold(
          appBar: AppBar(
            title: Text(currentVehicle.name),
            actions: [
              IconButton(
                tooltip: 'Perbarui kilometer',
                icon: const Icon(Icons.speed_outlined),
                onPressed: () => showUpdateKmDialog(
                  context,
                  currentVehicle.id,
                  currentVehicle.currentKm,
                ),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => showEntryForm(
              context,
              initialType: EntryKind.maintenance,
              initialVehicleId: currentVehicle.id,
            ),
            icon: const Icon(Icons.add),
            label: const Text('Catat servis'),
          ),
          body: StreamBuilder<List<EntryEntity>>(
            stream: sl<EntriesRepository>().watchEntries(
              const WatchEntriesParams(types: [EntryKind.maintenance]),
            ),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting &&
                  !snapshot.hasData) {
                return Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(),
                      const SizedBox(height: 12),
                      Text(
                        'Memuat riwayat perawatan...',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                );
              }
              if (snapshot.hasError) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'Riwayat perawatan tidak dapat dimuat.',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                );
              }
              final history = (snapshot.data ?? const <EntryEntity>[])
                  .where((e) => e.vehicleId == currentVehicle.id)
                  .toList();
              final dueEntries = history
                  .where(
                    (e) => e.isMaintenanceDue(
                      vehicleCurrentKm: currentVehicle.currentKm,
                    ),
                  )
                  .toList();
              final soonEntries = history
                  .where(
                    (e) => e.isMaintenanceApproaching(
                      vehicleCurrentKm: currentVehicle.currentKm,
                    ),
                  )
                  .toList();

              return ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                children: [
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: colors.header,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Kilometer saat ini',
                                style: TextStyle(
                                  color: CeilaColors.onHeaderMuted,
                                  fontSize: 14,
                                ),
                              ),
                              const SizedBox(height: 2),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: RollingNumber(
                                  '${formatNumber(currentVehicle.currentKm)} km',
                                  style: const TextStyle(
                                    color: CeilaColors.onHeader,
                                    fontSize: 30,
                                    height: 1.2,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.5,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: CeilaColors.onHeader,
                            side: const BorderSide(
                              color: CeilaColors.onHeaderMuted,
                            ),
                          ),
                          onPressed: () => showUpdateKmDialog(
                            context,
                            currentVehicle.id,
                            currentVehicle.currentKm,
                          ),
                          child: const Text('Perbarui'),
                        ),
                      ],
                    ),
                  ),
                  if (dueEntries.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    _SectionHeader(
                      title: 'Jatuh tempo (${dueEntries.length})',
                      color: colors.expense.fg,
                    ),
                    for (final entry in dueEntries) ...[
                      _MaintenanceCard(
                        entry: entry,
                        tone: colors.expense,
                        statusLabel: 'Jatuh tempo',
                        statusIcon: Icons.warning_amber_rounded,
                      ),
                      const SizedBox(height: 8),
                    ],
                  ],
                  if (soonEntries.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    _SectionHeader(
                      title: 'Mendekati jadwal (${soonEntries.length})',
                      color: colors.maintenance.fg,
                    ),
                    for (final entry in soonEntries) ...[
                      _MaintenanceCard(
                        entry: entry,
                        tone: colors.maintenance,
                        statusLabel: 'Segera',
                        statusIcon: Icons.schedule,
                      ),
                      const SizedBox(height: 8),
                    ],
                  ],
                  const SizedBox(height: 16),
                  _SectionHeader(
                    title: 'Riwayat perawatan (${history.length})',
                  ),
                  if (history.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: colors.surface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: colors.border),
                      ),
                      child: Column(
                        children: [
                          CeilaIconBadge(
                            icon: Icons.build_outlined,
                            tone: colors.maintenance,
                            size: 48,
                            iconSize: 24,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'Belum ada catatan perawatan',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Catat ganti oli atau servis berkala untuk ${currentVehicle.name}.',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    )
                  else
                    for (final entry in history) ...[
                      _MaintenanceCard(entry: entry),
                      const SizedBox(height: 8),
                    ],
                ],
              );
            },
          ),
        );
      },
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final Color? color;
  const _SectionHeader({required this.title, this.color});

  @override
  Widget build(BuildContext context) {
    final colors = CeilaColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
          color: color ?? colors.textSecondary,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _MaintenanceCard extends StatelessWidget {
  final EntryEntity entry;
  final CeilaTone? tone;
  final String? statusLabel;
  final IconData? statusIcon;

  const _MaintenanceCard({
    required this.entry,
    this.tone,
    this.statusLabel,
    this.statusIcon,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CeilaColors.of(context);
    final details = [
      'Dicatat ${formatDateTime(entry.createdAt)}',
      if (entry.odometerKm != null)
        'Saat servis ${formatNumber(entry.odometerKm!)} km',
      if (entry.dueDate != null) 'Jadwal ${formatDateTime(entry.dueDate!)}',
      if (entry.nextKm != null) 'Berikutnya ${formatNumber(entry.nextKm!)} km',
    ];
    final hasSchedule = entry.dueDate != null || entry.nextKm != null;

    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: tone != null
              ? tone!.fg.withValues(alpha: 0.45)
              : colors.border,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => showEntryForm(context, existing: entry),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.title,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: tone?.fg,
                        decoration: entry.isDone
                            ? TextDecoration.lineThrough
                            : null,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      details.join(' • '),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    if (statusLabel != null && tone != null) ...[
                      const SizedBox(height: 8),
                      CeilaStatusTag(
                        label: statusLabel!,
                        tone: tone!,
                        icon: statusIcon,
                      ),
                    ],
                  ],
                ),
              ),
              if (hasSchedule && !entry.isDone)
                IconButton(
                  tooltip: 'Tandai jadwal selesai',
                  icon: Icon(Icons.check_circle_outline, color: colors.task.fg),
                  onPressed: () {
                    if (entry.id != null) {
                      context.read<EntriesBloc>().add(
                        TaskToggled(entry.id!, true),
                      );
                    }
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}
