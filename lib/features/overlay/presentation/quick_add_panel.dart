import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../entries/domain/entities/entry_entity.dart';
import '../../entries/presentation/widgets/entry_form_sheet.dart'
    show expenseCategoryPresets, incomeCategoryPresets;
import '../../entries/presentation/widgets/entry_type_selector.dart';
import '../data/quick_add_store.dart';

/// Bottom panel with a short entry form and the list of open tasks.
///
/// It stays mounted while hidden ([store] is null), so an unfinished note is
/// still there when the panel is opened again.
class QuickAddPanel extends StatefulWidget {
  final QuickAddStore? store;
  final VoidCallback onClose;

  const QuickAddPanel({super.key, required this.store, required this.onClose});

  @override
  State<QuickAddPanel> createState() => QuickAddPanelState();
}

class QuickAddPanelState extends State<QuickAddPanel> {
  static const _timeout = Duration(seconds: 10);

  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _amount = TextEditingController();
  final _category = TextEditingController();
  final _note = TextEditingController();
  final _odometer = TextEditingController();
  final _nextKm = TextEditingController();
  EntryKind _type = EntryKind.task;
  DateTime? _dueDate;
  bool _showTasks = false;

  /// Title filled in by [startPayment], until it is saved or replaced.
  String? _paymentTitle;
  bool _saving = false;
  bool _saved = false;
  String? _error;

  /// Null until loaded.
  List<EntryEntity>? _tasks;
  String? _tasksError;

  bool get _isFinance =>
      _type == EntryKind.income || _type == EntryKind.expense;

  @override
  void dispose() {
    for (final controller in [
      _title,
      _amount,
      _category,
      _note,
      _odometer,
      _nextKm,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  /// Prepares an expense called [title], or removes an untouched one when the
  /// panel is opened normally. An unfinished note is never replaced.
  void startPayment(String? title) {
    final untouched =
        _amount.text.isEmpty &&
        _note.text.isEmpty &&
        (_title.text.isEmpty || _title.text == _paymentTitle);
    if (!untouched || (title == null && _paymentTitle == null)) return;
    setState(() {
      _title.text = title ?? '';
      _type = title == null ? EntryKind.task : EntryKind.expense;
      _category.clear();
      _paymentTitle = title;
      if (title != null) _showTasks = false;
    });
  }

  /// Loads the tasks; called each time the panel opens.
  Future<void> refresh() async {
    final store = widget.store;
    if (store == null) return;
    setState(() => _tasksError = null);
    try {
      final tasks = await store.openTasks().timeout(_timeout);
      if (mounted) setState(() => _tasks = tasks);
    } on Object catch (error, stackTrace) {
      _report(error, stackTrace);
      if (mounted) {
        setState(() => _tasksError = 'Daftar tugas tidak dapat dimuat.');
      }
    }
  }

  Future<void> _save() async {
    final store = widget.store;
    if (store == null || _saving || !_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final isMaintenance = _type == EntryKind.maintenance;
    try {
      await store
          .add(
            EntryEntity(
              type: _type,
              title: _title.text.trim(),
              note: _textOrNull(_note),
              createdAt: DateTime.now(),
              dueDate: _isFinance ? null : _dueDate,
              amount: _isFinance ? int.parse(_amount.text) : null,
              category: _isFinance ? _textOrNull(_category) : null,
              odometerKm: isMaintenance ? int.tryParse(_odometer.text) : null,
              nextKm: isMaintenance ? int.tryParse(_nextKm.text) : null,
            ),
          )
          .timeout(_timeout);
    } on Object catch (error, stackTrace) {
      _report(error, stackTrace);
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Catatan gagal disimpan. Coba lagi.';
      });
      return;
    }
    if (!mounted) return;
    setState(() {
      _saving = false;
      _saved = true;
    });
    // Long enough to read "Tersimpan".
    await Future<void>.delayed(const Duration(milliseconds: 700));
    if (!mounted) return;
    widget.onClose();
    _clear();
  }

  void _clear() {
    for (final controller in [
      _title,
      _amount,
      _category,
      _note,
      _odometer,
      _nextKm,
    ]) {
      controller.clear();
    }
    setState(() {
      _dueDate = null;
      _saved = false;
      _paymentTitle = null;
    });
  }

  Future<void> _complete(EntryEntity task) async {
    final store = widget.store;
    if (store == null) return;
    setState(() => _tasks = _tasks?.where((t) => t.id != task.id).toList());
    try {
      await store.complete(task.id!).timeout(_timeout);
    } on Object catch (error, stackTrace) {
      _report(error, stackTrace);
    }
    // Shows a repeating task's next date, or the task again if it failed.
    await refresh();
  }

  void _report(Object error, StackTrace stackTrace) => FlutterError.reportError(
    FlutterErrorDetails(exception: error, stack: stackTrace),
  );

  String? _textOrNull(TextEditingController controller) {
    final text = controller.text.trim();
    return text.isEmpty ? null : text;
  }

  @override
  Widget build(BuildContext context) {
    final colors = CeilaColors.of(context);
    final media = MediaQuery.of(context);
    final keyboard = media.viewInsets.bottom;
    final safeBottom = keyboard > 0 ? 0.0 : media.viewPadding.bottom;
    return Padding(
      padding: EdgeInsets.only(
        top: media.viewPadding.top + 12,
        bottom: keyboard,
      ),
      child: Align(
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Material(
            color: colors.canvas,
            clipBehavior: Clip.antiAlias,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildHeader(colors),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                    child: _showTasks
                        ? _buildTasks(context, colors)
                        : _buildForm(context, colors),
                  ),
                ),
                if (_showTasks)
                  SizedBox(height: safeBottom)
                else
                  // Outside the scroll view, so the keyboard never hides it.
                  Padding(
                    padding: EdgeInsets.fromLTRB(16, 0, 16, 12 + safeBottom),
                    child: _buildSaveButton(),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(CeilaColors colors) {
    final count = _tasks?.length ?? 0;
    return ColoredBox(
      color: colors.header,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
        child: Row(
          children: [
            Expanded(
              child: Wrap(
                spacing: 6,
                children: [
                  _HeaderTab(
                    label: 'Catat',
                    selected: !_showTasks,
                    onTap: () => setState(() => _showTasks = false),
                  ),
                  _HeaderTab(
                    label: count == 0 ? 'Daftar tugas' : 'Tugas ($count)',
                    selected: _showTasks,
                    onTap: () {
                      FocusManager.instance.primaryFocus?.unfocus();
                      setState(() => _showTasks = true);
                    },
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Tutup',
              color: CeilaColors.onHeader,
              onPressed: widget.onClose,
              icon: const Icon(Icons.close),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSaveButton() {
    final error = _error;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              error,
              style: TextStyle(color: CeilaColors.of(context).expense.fg),
            ),
          ),
        FilledButton.icon(
          onPressed: _saving || _saved ? null : _save,
          icon: Icon(_saved ? Icons.check_rounded : Icons.add_rounded),
          label: Text(
            _saved
                ? 'Tersimpan'
                : _saving
                ? 'Menyimpan...'
                : 'Simpan',
          ),
        ),
      ],
    );
  }

  Widget _buildForm(BuildContext context, CeilaColors colors) {
    const gap = SizedBox(height: 12);
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          EntryTypeSelector(
            selected: _type,
            onSelected: (type) => setState(() {
              _type = type;
              _category.clear();
            }),
          ),
          gap,
          TextFormField(
            controller: _title,
            textCapitalization: TextCapitalization.sentences,
            inputFormatters: [LengthLimitingTextInputFormatter(120)],
            decoration: const InputDecoration(labelText: 'Judul'),
            validator: (value) => value == null || value.trim().isEmpty
                ? 'Judul wajib diisi'
                : null,
          ),
          if (_isFinance) ...[
            gap,
            _numberField(_amount, 'Nominal (Rp)', required: true),
            const SizedBox(height: 8),
            _buildCategories(),
          ] else ...[
            gap,
            _buildDueDate(context, colors),
          ],
          if (_type == EntryKind.maintenance) ...[
            gap,
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _numberField(_odometer, 'Km sekarang')),
                const SizedBox(width: 12),
                Expanded(child: _numberField(_nextKm, 'Servis di km')),
              ],
            ),
          ],
          gap,
          TextFormField(
            controller: _note,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Catatan (opsional)'),
          ),
        ],
      ),
    );
  }

  Widget _numberField(
    TextEditingController controller,
    String label, {
    bool required = false,
  }) {
    return TextFormField(
      controller: controller,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      decoration: InputDecoration(labelText: label),
      validator: (value) {
        if (value == null || value.isEmpty) {
          return required ? 'Nominal wajib diisi' : null;
        }
        return int.tryParse(value) == null ? 'Angka terlalu besar' : null;
      },
    );
  }

  Widget _buildCategories() {
    final presets = _type == EntryKind.income
        ? incomeCategoryPresets
        : expenseCategoryPresets;
    return Wrap(
      spacing: 6,
      children: [
        for (final preset in presets)
          ChoiceChip(
            label: Text(preset),
            showCheckmark: false,
            selected: _category.text == preset,
            onSelected: (selected) =>
                setState(() => _category.text = selected ? preset : ''),
          ),
      ],
    );
  }

  Widget _buildDueDate(BuildContext context, CeilaColors colors) {
    final dueDate = _dueDate;
    return Material(
      color: colors.surfaceSubtle,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _pickDueDate(context),
        child: Padding(
          padding: const EdgeInsets.only(left: 14),
          child: SizedBox(
            height: 52,
            child: Row(
              children: [
                Icon(
                  Icons.event_outlined,
                  size: 20,
                  color: dueDate == null
                      ? colors.textSecondary
                      : colors.task.fg,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    dueDate == null
                        ? 'Tambah tenggat (opsional)'
                        : formatDateTime(dueDate),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (dueDate != null)
                  IconButton(
                    tooltip: 'Hapus tanggal',
                    icon: const Icon(Icons.clear, size: 20),
                    onPressed: () => setState(() => _dueDate = null),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _pickDueDate(BuildContext context) async {
    FocusManager.instance.primaryFocus?.unfocus();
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
    setState(
      () => _dueDate = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      ),
    );
  }

  Widget _buildTasks(BuildContext context, CeilaColors colors) {
    final tasks = _tasks;
    final error = _tasksError;
    final small = Theme.of(context).textTheme.bodySmall;
    if (error != null) {
      return Column(
        children: [
          Text(error),
          TextButton(onPressed: refresh, child: const Text('Coba lagi')),
        ],
      );
    }
    if (tasks == null) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (tasks.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Text(
          'Semua tugas sudah selesai.',
          textAlign: TextAlign.center,
          style: small,
        ),
      );
    }
    final now = DateTime.now();
    return Column(
      children: [
        for (final task in tasks)
          CheckboxListTile(
            key: ValueKey(task.id),
            value: false,
            onChanged: (_) => unawaited(_complete(task)),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            title: Text(
              task.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            subtitle: switch (task.dueDate) {
              null => null,
              final due when due.isBefore(now) => Text(
                'Terlambat, ${formatDateTime(due, includeYear: false)}',
                style: small?.copyWith(
                  color: colors.expense.fg,
                  fontWeight: FontWeight.w600,
                ),
              ),
              final due => Text(
                formatDateTime(due, includeYear: false),
                style: small,
              ),
            },
          ),
      ],
    );
  }
}

class _HeaderTab extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _HeaderTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? const Color(0x33FFFFFF) : Colors.transparent,
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(22),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Text(
              label,
              style: TextStyle(
                color: selected
                    ? CeilaColors.onHeader
                    : CeilaColors.onHeaderMuted,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
