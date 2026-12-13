import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formatters.dart';
import '../../../vehicles/domain/entities/vehicle_entity.dart';
import '../../../vehicles/presentation/bloc/vehicle_bloc.dart';
import '../../../vehicles/presentation/bloc/vehicle_event_state.dart';
import '../../domain/entities/entry_entity.dart';
import '../bloc/entries_bloc.dart';
import '../bloc/entries_event_state.dart';

const expenseCategoryPresets = [
  'Makan',
  'Transportasi',
  'Belanja',
  'Tagihan',
  'Servis',
  'Lainnya',
];

const incomeCategoryPresets = ['Gaji', 'Freelance', 'Bonus', 'Lainnya'];

Future<void> showEntryForm(
  BuildContext context, {
  EntryEntity? existing,
  EntryEntity? prefill,
  EntryKind? initialType,
  int? initialVehicleId,
}) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => MultiBlocProvider(
      providers: [
        BlocProvider.value(value: context.read<EntriesBloc>()),
        BlocProvider.value(value: context.read<VehicleBloc>()),
      ],
      child: EntryFormSheet(
        existing: existing,
        prefill: prefill,
        initialType: initialType,
        initialVehicleId: initialVehicleId,
      ),
    ),
  );
}

class EntryFormSheet extends StatefulWidget {
  final EntryEntity? existing;
  final EntryEntity? prefill;
  final EntryKind? initialType;
  final int? initialVehicleId;

  const EntryFormSheet({
    super.key,
    this.existing,
    this.prefill,
    this.initialType,
    this.initialVehicleId,
  });

  @override
  State<EntryFormSheet> createState() => _EntryFormSheetState();
}

class _EntryFormSheetState extends State<EntryFormSheet> {
  final _form = GlobalKey<FormState>();
  late EntryKind _type;
  late final TextEditingController _title;
  late final TextEditingController _note;
  late final TextEditingController _amount;
  late final TextEditingController _category;
  late final TextEditingController _odometer;
  late final TextEditingController _nextKm;
  DateTime? _dueDate;
  String? _dueDateError;
  late TaskReminderMode _reminderMode;
  late TaskRecurrence _recurrenceRule;
  int? _vehicleId;
  late bool _isDone;

  @override
  void initState() {
    super.initState();
    final e = widget.existing ?? widget.prefill;
    _type = e?.type ?? widget.initialType ?? EntryKind.task;
    _title = TextEditingController(text: e?.title ?? '');
    _note = TextEditingController(text: e?.note ?? '');
    _amount = TextEditingController(text: e?.amount?.toString() ?? '');
    _category = TextEditingController(text: e?.category ?? '');
    _odometer = TextEditingController(text: e?.odometerKm?.toString() ?? '');
    _nextKm = TextEditingController(text: e?.nextKm?.toString() ?? '');
    _dueDate = e?.dueDate;
    _reminderMode = e?.reminderMode ?? TaskReminderMode.repeatReminder;
    _recurrenceRule = e?.recurrenceRule ?? TaskRecurrence.weekly;
    _vehicleId = e?.vehicleId ?? widget.initialVehicleId;
    _isDone = e?.isDone ?? false;
  }

  @override
  void dispose() {
    _title.dispose();
    _note.dispose();
    _amount.dispose();
    _category.dispose();
    _odometer.dispose();
    _nextKm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final colors = CeilaColors.of(context);
    final vehicles = context.watch<VehicleBloc>().state.vehicles;
    final selectedVehicleId = _resolveVehicleId(vehicles);

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottom),
      child: Form(
        key: _form,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.existing == null
                          ? 'Catatan baru'
                          : 'Ubah catatan',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Tutup',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _buildTypeSelector(colors),
              const SizedBox(height: 14),
              TextFormField(
                controller: _title,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Judul'),
                maxLength: 120,
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'Judul wajib diisi'
                    : null,
              ),
              const SizedBox(height: 6),
              TextFormField(
                controller: _note,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Catatan (opsional)',
                ),
                maxLines: 2,
              ),
              AnimatedSize(
                duration: reducedMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_type == EntryKind.task ||
                        _type == EntryKind.maintenance) ...[
                      const SizedBox(height: 12),
                      _dateField(context, colors),
                      if (_dueDateError != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 6, left: 4),
                          child: Text(
                            _dueDateError!,
                            style: TextStyle(
                              color: colors.expense.fg,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                    ],
                    if (_type == EntryKind.task) ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<TaskReminderMode>(
                        initialValue: _reminderMode,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Mode tugas',
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: TaskReminderMode.repeatReminder,
                            child: Text(
                              'Pengingat berulang (tiap jam)',
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1,
                            ),
                          ),
                          DropdownMenuItem(
                            value: TaskReminderMode.recurringTask,
                            child: Text(
                              'Tugas rutin berulang',
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1,
                            ),
                          ),
                        ],
                        onChanged: (value) {
                          if (value == null) return;
                          setState(() {
                            _reminderMode = value;
                            if (_reminderMode !=
                                TaskReminderMode.recurringTask) {
                              _dueDateError = null;
                            }
                          });
                        },
                      ),
                      if (_reminderMode == TaskReminderMode.recurringTask) ...[
                        const SizedBox(height: 12),
                        DropdownButtonFormField<TaskRecurrence>(
                          initialValue: _recurrenceRule,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Frekuensi',
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: TaskRecurrence.daily,
                              child: Text('Harian'),
                            ),
                            DropdownMenuItem(
                              value: TaskRecurrence.weekly,
                              child: Text('Mingguan'),
                            ),
                            DropdownMenuItem(
                              value: TaskRecurrence.monthly,
                              child: Text('Bulanan'),
                            ),
                          ],
                          onChanged: (value) {
                            if (value != null) {
                              setState(() => _recurrenceRule = value);
                            }
                          },
                        ),
                      ],
                    ],
                    if (_type == EntryKind.income ||
                        _type == EntryKind.expense) ...[
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _amount,
                        decoration: const InputDecoration(
                          labelText: 'Nominal (Rp)',
                          prefixText: 'Rp ',
                        ),
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        validator: _validateRequiredInt,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _category,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(
                          labelText: 'Kategori (opsional)',
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final preset in _categoryPresets)
                            ChoiceChip(
                              label: Text(preset),
                              selected: _category.text.trim() == preset,
                              onSelected: (_) => setState(() {
                                _category.text = preset;
                              }),
                            ),
                        ],
                      ),
                    ],
                    if (_type == EntryKind.maintenance) ...[
                      if (vehicles.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        DropdownButtonFormField<int>(
                          key: ValueKey(selectedVehicleId),
                          initialValue: selectedVehicleId,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Kendaraan',
                          ),
                          items: vehicles
                              .map(
                                (v) => DropdownMenuItem(
                                  value: v.id,
                                  child: Text(
                                    v.isDefault
                                        ? '${v.name} (Default)'
                                        : v.name,
                                    overflow: TextOverflow.ellipsis,
                                    maxLines: 1,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (value) =>
                              setState(() => _vehicleId = value),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _odometer,
                              decoration: const InputDecoration(
                                labelText: 'Km saat ini',
                                suffixText: 'km',
                              ),
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              validator: _validateOptionalInt,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextFormField(
                              controller: _nextKm,
                              decoration: const InputDecoration(
                                labelText: 'Servis berikutnya',
                                suffixText: 'km',
                              ),
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              validator: _validateOptionalInt,
                            ),
                          ),
                        ],
                      ),
                      if (widget.existing != null &&
                          (_dueDate != null || _nextKm.text.isNotEmpty)) ...[
                        const SizedBox(height: 8),
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          value: _isDone,
                          title: const Text('Jadwal perawatan sudah selesai'),
                          onChanged: (v) =>
                              setState(() => _isDone = v ?? false),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: () => _save(vehicles, selectedVehicleId),
                child: Text(
                  widget.existing == null
                      ? 'Simpan catatan'
                      : 'Simpan perubahan',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTypeSelector(CeilaColors colors) {
    final locked = widget.existing != null;
    final options = [
      (EntryKind.task, 'Tugas', Icons.check_circle_outline, colors.task),
      (
        EntryKind.expense,
        'Keluar',
        Icons.arrow_upward_rounded,
        colors.expense,
      ),
      (
        EntryKind.income,
        'Masuk',
        Icons.arrow_downward_rounded,
        colors.income,
      ),
      (
        EntryKind.maintenance,
        'Servis',
        Icons.build_outlined,
        colors.maintenance,
      ),
    ];

    return Row(
      children: [
        for (var i = 0; i < options.length; i++) ...[
          Expanded(
            child: _TypeOptionButton(
              label: options[i].$2,
              icon: options[i].$3,
              tone: options[i].$4,
              selected: _type == options[i].$1,
              enabled: !locked,
              onTap: () => setState(() {
                _type = options[i].$1;
                _dueDateError = null;
              }),
            ),
          ),
          if (i != options.length - 1) const SizedBox(width: 8),
        ],
      ],
    );
  }

  List<String> get _categoryPresets => _type == EntryKind.income
      ? incomeCategoryPresets
      : expenseCategoryPresets;

  int? _resolveVehicleId(List<VehicleEntity> vehicles) {
    if (vehicles.isEmpty) return _vehicleId;
    if (_vehicleId != null && vehicles.any((v) => v.id == _vehicleId)) {
      return _vehicleId;
    }
    for (final v in vehicles) {
      if (v.isDefault) return v.id;
    }
    return vehicles.first.id;
  }

  Widget _dateField(BuildContext context, CeilaColors colors) {
    final label = _type == EntryKind.maintenance
        ? 'Jadwal servis berikutnya'
        : 'Tenggat';
    final text = _dueDate == null
        ? 'Pilih tanggal & waktu'
        : formatDateTime(_dueDate!);

    return Material(
      color: colors.surfaceSubtle,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _pickDateTime(context),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: _dueDateError != null ? colors.expense.fg : colors.border,
            ),
          ),
          child: Row(
            children: [
              Icon(
                Icons.calendar_today_outlined,
                size: 20,
                color: _dueDate != null ? colors.task.fg : colors.textSecondary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      text,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: _dueDate != null
                            ? FontWeight.w600
                            : FontWeight.w400,
                        color: _dueDate != null
                            ? colors.textPrimary
                            : colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (_dueDate != null)
                IconButton(
                  tooltip: 'Hapus tanggal',
                  icon: const Icon(Icons.clear, size: 20),
                  onPressed: () => setState(() => _dueDate = null),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickDateTime(BuildContext context) async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _dueDate ?? now,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (date == null || !context.mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_dueDate ?? now),
    );
    if (time == null || !mounted) return;
    setState(() {
      _dueDate = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      );
      _dueDateError = null;
    });
  }

  String? _validateRequiredInt(String? value) {
    if (value == null || value.isEmpty) return 'Nominal wajib diisi';
    if (int.tryParse(value) == null) return 'Nominal terlalu besar';
    return null;
  }

  String? _validateOptionalInt(String? value) {
    if (value == null || value.isEmpty) return null;
    if (int.tryParse(value) == null) return 'Angka terlalu besar';
    return null;
  }

  void _save(List<VehicleEntity> vehicles, int? selectedVehicleId) {
    if (!_form.currentState!.validate()) return;
    if (_type == EntryKind.task &&
        _reminderMode == TaskReminderMode.recurringTask &&
        _dueDate == null) {
      setState(() => _dueDateError = 'Pilih tenggat untuk tugas rutin');
      return;
    }

    final odometerKm =
        _type == EntryKind.maintenance && _odometer.text.isNotEmpty
        ? int.tryParse(_odometer.text)
        : null;
    final nextKm = _type == EntryKind.maintenance && _nextKm.text.isNotEmpty
        ? int.tryParse(_nextKm.text)
        : null;

    final e = EntryEntity(
      id: widget.existing?.id,
      type: _type,
      title: _title.text.trim(),
      note: _note.text.trim().isEmpty ? null : _note.text.trim(),
      createdAt: widget.existing?.createdAt ?? DateTime.now(),
      dueDate: _type == EntryKind.task || _type == EntryKind.maintenance
          ? _dueDate
          : null,
      isDone: _isDone,
      reminderMode: _type == EntryKind.task ? _reminderMode : null,
      recurrenceRule:
          _type == EntryKind.task &&
              _reminderMode == TaskReminderMode.recurringTask
          ? _recurrenceRule
          : null,
      amount: _type == EntryKind.income || _type == EntryKind.expense
          ? int.tryParse(_amount.text)
          : null,
      category: _type == EntryKind.income || _type == EntryKind.expense
          ? (_category.text.trim().isEmpty ? null : _category.text.trim())
          : null,
      odometerKm: odometerKm,
      nextKm: nextKm,
      vehicleId: _type == EntryKind.maintenance ? selectedVehicleId : null,
    );

    final entriesBloc = context.read<EntriesBloc>();
    if (widget.existing == null) {
      entriesBloc.add(EntryAdded(e));
    } else {
      entriesBloc.add(EntryUpdated(e));
    }

    if (_type == EntryKind.maintenance &&
        selectedVehicleId != null &&
        odometerKm != null) {
      VehicleEntity? vehicle;
      for (final v in vehicles) {
        if (v.id == selectedVehicleId) {
          vehicle = v;
          break;
        }
      }
      if (vehicle != null && odometerKm > vehicle.currentKm) {
        context.read<VehicleBloc>().add(
          VehicleUpdateKmRequested(selectedVehicleId, odometerKm),
        );
      }
    }

    Navigator.pop(context);
  }
}

class _TypeOptionButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final CeilaTone tone;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  const _TypeOptionButton({
    required this.label,
    required this.icon,
    required this.tone,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CeilaColors.of(context);
    final bg = selected ? tone.bg : colors.surfaceSubtle;
    final fg = selected ? tone.fg : colors.textSecondary;

    return Opacity(
      opacity: enabled || selected ? 1.0 : 0.45,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: selected ? tone.fg : colors.border,
                width: selected ? 1.5 : 1,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 19, color: fg),
                const SizedBox(height: 4),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: fg,
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
