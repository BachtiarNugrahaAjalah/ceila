import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/di/injection.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/rolling_number.dart';
import '../../../settings/data/settings_repository.dart';
import '../../domain/entities/vehicle_entity.dart';
import '../bloc/vehicle_bloc.dart';
import '../bloc/vehicle_event_state.dart';
import 'vehicle_maintenance_page.dart';

Future<bool> showUpdateKmDialog(
  BuildContext context,
  int id,
  int current,
) async {
  final km = await showDialog<int>(
    context: context,
    builder: (_) => _UpdateKmDialog(initialKm: current),
  );
  if (km != null && context.mounted) {
    context.read<VehicleBloc>().add(VehicleUpdateKmRequested(id, km));
    return true;
  }
  return false;
}

class VehiclesPage extends StatefulWidget {
  const VehiclesPage({super.key});

  @override
  State<VehiclesPage> createState() => _VehiclesPageState();
}

class _VehiclesPageState extends State<VehiclesPage> {
  static const _kmReminderInterval = Duration(days: 14);

  final _name = TextEditingController();
  DateTime? _lastKmUpdatedAt;
  bool _checkedKmReminder = false;

  @override
  void initState() {
    super.initState();
    _loadKmTimestamp();
  }

  Future<void> _loadKmTimestamp() async {
    final last = await sl<SettingsRepository>().getLastKmUpdatedAt();
    if (!mounted) return;
    setState(() {
      _lastKmUpdatedAt = last;
      _checkedKmReminder = true;
    });
  }

  bool get _shouldPromptKmUpdate {
    if (!_checkedKmReminder) return false;
    final last = _lastKmUpdatedAt;
    if (last == null) return true;
    return DateTime.now().difference(last) >= _kmReminderInterval;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = CeilaColors.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Kendaraan')),
      floatingActionButton: FloatingActionButton.extended(
        // Every tab stays mounted, so two buttons must not share a hero tag.
        heroTag: null,
        onPressed: () => _showAddDialog(context),
        icon: const Icon(Icons.add),
        label: const Text('Tambah'),
      ),
      body: BlocBuilder<VehicleBloc, VehicleState>(
        builder: (context, state) {
          if (state.loading) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 12),
                  Text(
                    'Memuat kendaraan...',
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
                      onPressed: () => context.read<VehicleBloc>().add(
                        const VehiclesStarted(),
                      ),
                      child: const Text('Coba lagi'),
                    ),
                  ],
                ),
              ),
            );
          }
          if (state.vehicles.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CeilaIconBadge(
                      icon: Icons.two_wheeler,
                      tone: colors.maintenance,
                      size: 56,
                      iconSize: 28,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Belum ada kendaraan',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Tambahkan motor atau mobil untuk memantau kilometer dan jadwal servis.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 18),
                    FilledButton.icon(
                      onPressed: () => _showAddDialog(context),
                      icon: const Icon(Icons.add),
                      label: const Text('Tambah kendaraan'),
                    ),
                  ],
                ),
              ),
            );
          }

          final showKmPrompt = _shouldPromptKmUpdate;
          final defaultVehicle = state.vehicles
              .where((v) => v.isDefault)
              .firstOrNull;

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            children: [
              if (showKmPrompt && defaultVehicle != null) ...[
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: CeilaColors.signal,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.speed_outlined,
                        color: CeilaColors.onSignal,
                        size: 24,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Perbarui kilometer kendaraan',
                              style: TextStyle(
                                color: CeilaColors.onSignal,
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _lastKmUpdatedAt == null
                                  ? 'Catat kilometer terkini agar jadwal servis akurat.'
                                  : 'Terakhir diperbarui ${formatDateTime(_lastKmUpdatedAt!)}.',
                              style: TextStyle(
                                color: CeilaColors.onSignal,
                                fontSize: 12.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: CeilaColors.onSignal,
                          foregroundColor: CeilaColors.signal,
                          minimumSize: const Size(44, 40),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        onPressed: () async {
                          final updated = await showUpdateKmDialog(
                            context,
                            defaultVehicle.id,
                            defaultVehicle.currentKm,
                          );
                          if (updated && mounted) {
                            setState(() => _lastKmUpdatedAt = DateTime.now());
                          }
                        },
                        child: const Text('Perbarui'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
              ],
              for (var i = 0; i < state.vehicles.length; i++) ...[
                _VehicleCard(
                  vehicle: state.vehicles[i],
                  defaultName: defaultVehicle?.name,
                  onOpenHistory: () async {
                    await Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => VehicleMaintenancePage(
                          vehicleId: state.vehicles[i].id,
                        ),
                      ),
                    );
                    // The kilometers may have been updated there.
                    if (mounted) await _loadKmTimestamp();
                  },
                  onUpdateKm: () async {
                    final updated = await showUpdateKmDialog(
                      context,
                      state.vehicles[i].id,
                      state.vehicles[i].currentKm,
                    );
                    if (updated && mounted) {
                      setState(() => _lastKmUpdatedAt = DateTime.now());
                    }
                  },
                  onSetDefault: () => context.read<VehicleBloc>().add(
                    VehicleSetDefaultRequested(state.vehicles[i].id),
                  ),
                  onDelete: () => _confirmDelete(
                    context,
                    vehicle: state.vehicles[i],
                    defaultName: defaultVehicle?.name,
                  ),
                ),
                if (i != state.vehicles.length - 1) const SizedBox(height: 10),
              ],
            ],
          );
        },
      ),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context, {
    required VehicleEntity vehicle,
    required String? defaultName,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Hapus ${vehicle.name}?'),
        content: Text(
          'Catatan perawatan kendaraan ini akan dipindah ke '
          '${defaultName ?? 'kendaraan default'}.',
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
      context.read<VehicleBloc>().add(VehicleDeleteRequested(vehicle.id));
    }
  }

  Future<void> _showAddDialog(BuildContext context) async {
    _name.clear();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Tambah kendaraan'),
        content: TextField(
          controller: _name,
          maxLength: 60,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Nama kendaraan',
            hintText: 'Contoh: Vario 160',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
    final name = _name.text.trim();
    if (ok == true && name.isNotEmpty && name.length <= 60 && context.mounted) {
      context.read<VehicleBloc>().add(VehicleAddRequested(name));
    }
  }
}

class _VehicleCard extends StatelessWidget {
  final VehicleEntity vehicle;
  final String? defaultName;
  final VoidCallback onOpenHistory;
  final VoidCallback onUpdateKm;
  final VoidCallback onSetDefault;
  final VoidCallback onDelete;

  const _VehicleCard({
    required this.vehicle,
    required this.defaultName,
    required this.onOpenHistory,
    required this.onUpdateKm,
    required this.onSetDefault,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CeilaColors.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpenHistory,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CeilaIconBadge(
                    icon: Icons.two_wheeler,
                    tone: vehicle.isDefault ? colors.task : colors.maintenance,
                    size: 42,
                    iconSize: 21,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                vehicle.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                            if (vehicle.isDefault) ...[
                              const SizedBox(width: 8),
                              CeilaStatusTag(
                                label: 'Default',
                                tone: colors.task,
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right, color: colors.textSecondary),
                ],
              ),
              const SizedBox(height: 12),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: RollingNumber(
                  '${formatNumber(vehicle.currentKm)} km',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 30,
                    height: 1.2,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              const Divider(),
              const SizedBox(height: 4),
              Row(
                children: [
                  TextButton.icon(
                    onPressed: onUpdateKm,
                    icon: const Icon(Icons.speed_outlined, size: 18),
                    label: const Text('Perbarui km'),
                  ),
                  const Spacer(),
                  if (!vehicle.isDefault)
                    IconButton(
                      icon: const Icon(Icons.star_outline),
                      tooltip: 'Jadikan default',
                      onPressed: onSetDefault,
                    ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline),
                    tooltip: vehicle.isDefault
                        ? 'Kendaraan default tidak bisa dihapus'
                        : 'Hapus kendaraan',
                    onPressed: vehicle.isDefault ? null : onDelete,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UpdateKmDialog extends StatefulWidget {
  final int initialKm;
  const _UpdateKmDialog({required this.initialKm});

  @override
  State<_UpdateKmDialog> createState() => _UpdateKmDialogState();
}

class _UpdateKmDialogState extends State<_UpdateKmDialog> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialKm.toString());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Perbarui kilometer'),
      content: Form(
        key: _form,
        child: TextFormField(
          controller: _controller,
          decoration: const InputDecoration(
            labelText: 'Kilometer saat ini',
            suffixText: 'km',
          ),
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          validator: (value) {
            if (value == null || value.trim().isEmpty) {
              return 'Kilometer wajib diisi';
            }
            if (int.tryParse(value.trim()) == null) {
              return 'Angka terlalu besar';
            }
            return null;
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: () {
            if (!_form.currentState!.validate()) return;
            Navigator.pop(context, int.parse(_controller.text.trim()));
          },
          child: const Text('Simpan'),
        ),
      ],
    );
  }
}
