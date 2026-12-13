import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../entries/domain/entities/entry_entity.dart';
import '../../entries/presentation/widgets/entry_form_sheet.dart'
    show expenseCategoryPresets, incomeCategoryPresets;

class QuickAddOverlay extends StatefulWidget {
  const QuickAddOverlay({super.key});

  @override
  State<QuickAddOverlay> createState() => _QuickAddOverlayState();
}

class _QuickAddOverlayState extends State<QuickAddOverlay> {
  static const _bubbleSize = 80;
  static const _bubbleDiameter = 52.0;
  static const _overlayChannel = MethodChannel('x-slayer/overlay');
  static const _controlChannel = MethodChannel('ceila/overlay_control');

  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _amount = TextEditingController();
  final _category = TextEditingController();
  final _note = TextEditingController();
  final _odometer = TextEditingController();
  final _nextKm = TextEditingController();
  EntryKind _type = EntryKind.task;
  DateTime? _dueDate;
  _OverlayPage _page = _OverlayPage.bubble;
  bool _sending = false;
  bool _loadingTasks = false;
  bool _transitioning = false;
  bool _tucked = false;
  bool _inDismissZone = false;
  String? _status;
  Timer? _responseTimeout;
  List<_OverlayTask> _tasks = const [];
  double? _screenWidth;
  double? _screenHeight;
  OverlayPosition? _bubblePosition;
  StreamSubscription<dynamic>? _messages;

  @override
  void initState() {
    super.initState();
    _messages = FlutterOverlayWindow.overlayListener.listen(_handleMessage);
    _controlChannel.setMethodCallHandler(_handleControlCall);
    unawaited(_requestScreenSize());
  }

  Future<void> _handleControlCall(MethodCall call) async {
    if (!mounted) return;
    switch (call.method) {
      case 'tuck_changed':
        final args = call.arguments;
        final tucked = args is Map && args['tucked'] == true;
        if (_tucked != tucked) {
          setState(() => _tucked = tucked);
        }
        return;
      case 'dismiss_zone':
        final args = call.arguments;
        final inZone = args is Map && args['inZone'] == true;
        if (_inDismissZone != inZone) {
          setState(() => _inDismissZone = inZone);
        }
        return;
    }
  }

  Future<void> _requestScreenSize() async {
    try {
      await FlutterOverlayWindow.shareData({'action': 'request_screen_size'});
    } on PlatformException {
      // Fallback display metrics are read directly in _openMenu if needed.
    }
  }

  @override
  void dispose() {
    _controlChannel.setMethodCallHandler(null);
    _messages?.cancel();
    _responseTimeout?.cancel();
    _title.dispose();
    _amount.dispose();
    _category.dispose();
    _note.dispose();
    _odometer.dispose();
    _nextKm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_transitioning) return const SizedBox.expand();

    if (_page == _OverlayPage.bubble) {
      return Material(
        color: Colors.transparent,
        child: Center(child: _buildBubble()),
      );
    }

    return Material(
      color: Colors.transparent,
      child: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _closeToBubble,
            child: const ColoredBox(color: Color(0x33000000)),
          ),
          Center(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {},
                child: _buildCurrentPanel(context),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBubble() {
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final animDuration = reducedMotion
        ? Duration.zero
        : const Duration(milliseconds: 200);
    final bgColor = _inDismissZone
        ? CeilaColors.light.expense.fg
        : CeilaTheme.brandPrimaryLight;

    // Centered inside the 80x80dp overlay window, leaving 14dp transparent
    // padding on every side so the drop shadow never clips at window bounds.
    return AnimatedOpacity(
      opacity: _inDismissZone ? 1.0 : (_tucked ? 0.55 : 1.0),
      duration: animDuration,
      child: AnimatedScale(
        scale: _inDismissZone ? 1.08 : 1.0,
        duration: animDuration,
        child: AnimatedContainer(
          duration: animDuration,
          width: _bubbleDiameter,
          height: _bubbleDiameter,
          decoration: BoxDecoration(
            color: bgColor,
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0x38FFFFFF), width: 1.2),
            boxShadow: const [
              BoxShadow(
                color: Color(0x45000000),
                blurRadius: 8,
                offset: Offset(0, 3),
              ),
            ],
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: _onBubbleTapped,
              child: Tooltip(
                message: _inDismissZone
                    ? 'Lepas untuk menutup bubble'
                    : (_tucked ? 'Tampilkan Ceila' : 'Buka menu Ceila'),
                child: Center(
                  child: Icon(
                    _inDismissZone ? Icons.close_rounded : Icons.apps_rounded,
                    color: Colors.white,
                    size: 26,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _onBubbleTapped() async {
    if (_tucked) {
      await _wakeBubble();
      return;
    }
    await _openMenu();
  }

  Future<void> _wakeBubble() async {
    try {
      await _controlChannel.invokeMethod<bool>('wakeBubble');
      if (mounted) setState(() => _tucked = false);
    } on PlatformException {
      if (mounted) setState(() => _tucked = false);
    } on MissingPluginException {
      if (mounted) setState(() => _tucked = false);
    }
  }

  Widget _buildCurrentPanel(BuildContext context) => switch (_page) {
    _OverlayPage.menu => _buildMenu(context),
    _OverlayPage.quickAdd => _buildQuickAdd(context),
    _OverlayPage.tasks => _buildTasks(context),
    _OverlayPage.bubble => const SizedBox.shrink(),
  };

  Widget _buildPanel(BuildContext context, Widget child) {
    final screenWidth = _screenWidth ?? 360;
    final screenHeight = _screenHeight ?? 800;
    final colors = CeilaColors.of(context);
    return Container(
      width: math.min(332, screenWidth - 28),
      constraints: BoxConstraints(maxHeight: screenHeight - 40),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.border),
        boxShadow: const [
          BoxShadow(
            blurRadius: 20,
            offset: Offset(0, 6),
            color: Color(0x33000000),
          ),
        ],
      ),
      child: child,
    );
  }

  Widget _buildMenu(BuildContext context) {
    final colors = CeilaColors.of(context);
    return _buildPanel(
      context,
      SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                CeilaIconBadge(
                  icon: Icons.apps_rounded,
                  tone: colors.task,
                  size: 38,
                  iconSize: 20,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Ceila',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  tooltip: 'Tutup',
                  onPressed: _closeToBubble,
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Divider(),
            const SizedBox(height: 4),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              leading: CeilaIconBadge(
                icon: Icons.add_rounded,
                tone: colors.task,
                size: 36,
                iconSize: 20,
              ),
              title: const Text('Catat cepat'),
              subtitle: const Text('Tugas, keuangan, atau servis'),
              onTap: _openQuickAdd,
            ),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              leading: CeilaIconBadge(
                icon: Icons.checklist_rounded,
                tone: colors.income,
                size: 36,
                iconSize: 19,
              ),
              title: const Text('Daftar tugas'),
              subtitle: const Text('Tandai tugas yang sudah selesai'),
              onTap: _openTasks,
            ),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              leading: CeilaIconBadge(
                icon: Icons.power_settings_new_rounded,
                tone: colors.expense,
                size: 36,
                iconSize: 19,
              ),
              title: const Text('Matikan bubble'),
              onTap: _stopBubble,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickAdd(BuildContext context) {
    return _buildPanel(
      context,
      SingleChildScrollView(
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Quick-add',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Kembali ke menu',
                    onPressed: _backToMenu,
                    icon: const Icon(Icons.arrow_back),
                  ),
                ],
              ),
              DropdownButtonFormField<EntryKind>(
                initialValue: _type,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Tipe'),
                items: EntryKind.values
                    .map(
                      (type) => DropdownMenuItem(
                        value: type,
                        child: Text(_label(type)),
                      ),
                    )
                    .toList(),
                onChanged: (value) {
                  if (value != null) setState(() => _type = value);
                },
              ),
              TextFormField(
                controller: _title,
                maxLength: 120,
                decoration: const InputDecoration(labelText: 'Judul'),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Judul wajib diisi'
                    : null,
              ),
              if (_type == EntryKind.income || _type == EntryKind.expense) ...[
                TextFormField(
                  controller: _amount,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(labelText: 'Nominal (Rp)'),
                  validator: _validateRequiredInt,
                ),
                TextFormField(
                  controller: _category,
                  decoration: const InputDecoration(labelText: 'Kategori'),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final preset
                        in _type == EntryKind.income
                            ? incomeCategoryPresets
                            : expenseCategoryPresets)
                      ChoiceChip(
                        label: Text(preset),
                        visualDensity: VisualDensity.compact,
                        selected: _category.text.trim() == preset,
                        onSelected: (_) => setState(() {
                          _category.text = preset;
                        }),
                      ),
                  ],
                ),
              ],
              if (_type == EntryKind.task || _type == EntryKind.maintenance)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    _dueDate == null
                        ? 'Tambah tenggat (opsional)'
                        : formatDateTime(_dueDate!, includeYear: false),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_dueDate != null)
                        IconButton(
                          tooltip: 'Hapus tanggal',
                          icon: const Icon(Icons.clear),
                          onPressed: () => setState(() => _dueDate = null),
                        ),
                      const Icon(Icons.calendar_today),
                    ],
                  ),
                  onTap: () => _pickDueDate(context),
                ),
              if (_type == EntryKind.maintenance) ...[
                TextFormField(
                  controller: _odometer,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Kilometer saat ini',
                  ),
                  validator: _validateOptionalInt,
                ),
                TextFormField(
                  controller: _nextKm,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Servis berikutnya (km)',
                  ),
                  validator: _validateOptionalInt,
                ),
              ],
              TextFormField(
                controller: _note,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Catatan (opsional)',
                ),
              ),
              if (_status != null) ...[
                const SizedBox(height: 8),
                Text(_status!),
              ],
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: _sending ? null : _submit,
                icon: const Icon(Icons.save_outlined),
                label: Text(_sending ? 'Menyimpan...' : 'Simpan'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTasks(BuildContext context) {
    final colors = CeilaColors.of(context);
    return _buildPanel(
      context,
      SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Daftar tugas',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: 'Kembali ke menu',
                  onPressed: _backToMenu,
                  icon: const Icon(Icons.arrow_back),
                ),
              ],
            ),
            const Divider(),
            if (_loadingTasks)
              Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    const CircularProgressIndicator(),
                    const SizedBox(height: 10),
                    Text(
                      'Memuat tugas...',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              )
            else if (_status != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(_status!),
              )
            else if (_tasks.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  'Tidak ada tugas yang belum selesai.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              )
            else
              ..._tasks.map((task) {
                final isOverdue =
                    task.dueDate != null &&
                    task.dueDate!.isBefore(DateTime.now());
                return ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    task.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: isOverdue ? colors.expense.fg : colors.textPrimary,
                    ),
                  ),
                  subtitle: task.dueDate == null
                      ? null
                      : Text(
                          '${isOverdue ? 'Terlambat • ' : ''}${formatDateTime(task.dueDate!, includeYear: false)}',
                          style: TextStyle(
                            color: isOverdue
                                ? colors.expense.fg
                                : colors.textSecondary,
                          ),
                        ),
                  trailing: IconButton(
                    tooltip: 'Tandai selesai',
                    icon: Icon(
                      Icons.check_circle_outline,
                      color: colors.task.fg,
                    ),
                    onPressed: () => _completeTask(task.id),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }

  Future<void> _openMenu() async {
    if (_transitioning) return;
    final size = _resolveScreenSize();
    if (size == null) return;
    final (:width, :height) = size;
    setState(() => _transitioning = true);
    // Commit one clean transparent frame before resizing the Android window so
    // the 80x80 bubble texture never stretches across the full screen.
    await _waitForNextFrame();
    if (!mounted) return;
    try {
      final expanded = await _tryAtomicExpand();
      if (!expanded) {
        _bubblePosition = await FlutterOverlayWindow.getOverlayPosition();
        await _moveOverlay(const OverlayPosition(0, 0));
        await FlutterOverlayWindow.resizeOverlay(
          width.round(),
          height.round(),
          false,
        );
      }
      await FlutterOverlayWindow.updateFlag(OverlayFlag.defaultFlag);
      await _waitForNextFrame();
      if (!mounted) return;
      setState(() {
        _page = _OverlayPage.menu;
        _transitioning = false;
      });
    } on PlatformException {
      if (mounted) setState(() => _transitioning = false);
    } finally {
      if (mounted && _transitioning) {
        setState(() => _transitioning = false);
      }
    }
  }

  Future<bool> _tryAtomicExpand() async {
    try {
      final raw = await _controlChannel.invokeMapMethod<String, dynamic>(
        'expandFullScreen',
      );
      if (raw == null) return false;
      final x = raw['x'];
      final y = raw['y'];
      if (x is num && y is num) {
        _bubblePosition = OverlayPosition(x.toDouble(), y.toDouble());
      }
      return true;
    } on MissingPluginException {
      return false;
    }
  }

  Future<void> _openQuickAdd() async {
    try {
      await FlutterOverlayWindow.updateFlag(OverlayFlag.focusPointer);
    } on PlatformException {
      return;
    }
    if (!mounted) return;
    setState(() {
      _page = _OverlayPage.quickAdd;
      _status = null;
    });
  }

  Future<void> _backToMenu() async {
    FocusManager.instance.primaryFocus?.unfocus();
    try {
      await FlutterOverlayWindow.updateFlag(OverlayFlag.defaultFlag);
    } on PlatformException {
      // Continue returning to menu UI even if flag update fails.
    }
    if (!mounted) return;
    setState(() => _page = _OverlayPage.menu);
  }

  Future<void> _closeToBubble() async {
    if (_transitioning) return;
    setState(() => _transitioning = true);
    FocusManager.instance.primaryFocus?.unfocus();
    await _waitForNextFrame();
    if (!mounted) return;
    try {
      await FlutterOverlayWindow.updateFlag(OverlayFlag.defaultFlag);
      final snapped = _snappedBubblePosition();
      final collapsed = await _tryAtomicCollapse(snapped);
      if (!collapsed) {
        await FlutterOverlayWindow.resizeOverlay(
          _bubbleSize,
          _bubbleSize,
          true,
        );
        if (snapped != null) {
          await _moveOverlay(snapped);
        }
      }
      await _waitForNextFrame();
      if (!mounted) return;
      setState(() {
        _page = _OverlayPage.bubble;
        _transitioning = false;
      });
    } on PlatformException {
      if (mounted) {
        setState(() {
          _page = _OverlayPage.bubble;
          _transitioning = false;
        });
      }
    } finally {
      if (mounted && _transitioning) {
        setState(() => _transitioning = false);
      }
    }
  }

  Future<void> _waitForNextFrame() {
    final completer = Completer<void>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!completer.isCompleted) completer.complete();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
    return completer.future.timeout(
      const Duration(milliseconds: 50),
      onTimeout: () {},
    );
  }

  Future<bool> _tryAtomicCollapse(OverlayPosition? target) async {
    if (target == null) return false;
    try {
      final ok = await _controlChannel.invokeMethod<bool>('collapseToBubble', {
        'sizeDp': _bubbleSize,
        'x': target.x.round(),
        'y': target.y.round(),
      });
      return ok == true;
    } on MissingPluginException {
      return false;
    }
  }

  OverlayPosition? _snappedBubblePosition() {
    final position = _bubblePosition;
    if (position == null) return null;
    final width = _screenWidth;
    final height = _screenHeight;
    if (width == null || height == null) return position;
    final maxX = math.max(0.0, width - _bubbleSize);
    final maxY = math.max(0.0, height - _bubbleSize);
    final snappedX = (position.x + _bubbleSize / 2) <= width / 2 ? 0.0 : maxX;
    final clampedY = position.y.clamp(0.0, maxY).toDouble();
    return OverlayPosition(snappedX, clampedY);
  }

  Future<void> _moveOverlay(OverlayPosition position) async {
    final moved = await _overlayChannel.invokeMethod<bool>(
      'updateOverlayPosition',
      {'x': position.x.toInt(), 'y': position.y.toInt()},
    );
    if (moved != true) {
      throw PlatformException(
        code: 'OVERLAY_MOVE_FAILED',
        message: 'Android could not update the overlay position.',
      );
    }
  }

  Future<void> _openTasks() async {
    _responseTimeout?.cancel();
    setState(() {
      _page = _OverlayPage.tasks;
      _loadingTasks = true;
      _tasks = const [];
      _status = null;
    });
    _responseTimeout = Timer(const Duration(seconds: 10), () {
      if (!mounted || !_loadingTasks) return;
      setState(() {
        _loadingTasks = false;
        _status = 'Daftar tugas tidak dapat dimuat.';
      });
    });
    try {
      await FlutterOverlayWindow.shareData({'action': 'load_open_tasks'});
    } on PlatformException {
      _responseTimeout?.cancel();
      if (!mounted) return;
      setState(() {
        _loadingTasks = false;
        _status = 'Daftar tugas tidak dapat dimuat.';
      });
    }
  }

  Future<void> _completeTask(int id) async {
    _responseTimeout?.cancel();
    _responseTimeout = Timer(const Duration(seconds: 10), () {
      if (!mounted) return;
      setState(() => _status = 'Tugas gagal diperbarui.');
    });
    try {
      await FlutterOverlayWindow.shareData({
        'action': 'complete_task',
        'id': id,
      });
    } on PlatformException {
      _responseTimeout?.cancel();
      if (!mounted) return;
      setState(() => _status = 'Tugas gagal diperbarui.');
    }
  }

  ({double width, double height})? _resolveScreenSize() {
    if (_screenWidth != null && _screenHeight != null) {
      return (width: _screenWidth!, height: _screenHeight!);
    }
    final display = View.of(context).display;
    final pixelRatio = display.devicePixelRatio;
    if (display.size.isEmpty || pixelRatio <= 0) return null;
    final width = display.size.width / pixelRatio;
    final height = display.size.height / pixelRatio;
    _screenWidth = width;
    _screenHeight = height;
    return (width: width, height: height);
  }

  Future<void> _stopBubble() async {
    if (_transitioning) return;
    _responseTimeout?.cancel();
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _transitioning = true;
      _sending = false;
      _loadingTasks = false;
      _status = null;
    });
    try {
      final stopped = await _controlChannel.invokeMethod<bool>('stopSelf');
      if (stopped == true) {
        if (mounted) {
          setState(() {
            _page = _OverlayPage.bubble;
            _transitioning = false;
          });
        }
        return;
      }
    } on PlatformException {
      // Fall through to legacy stop path below.
    } on MissingPluginException {
      // Fall through to legacy stop path below.
    }

    try {
      await FlutterOverlayWindow.shareData({'action': 'stop_overlay'});
    } on PlatformException {
      await FlutterOverlayWindow.closeOverlay();
    }
    if (mounted) {
      setState(() {
        _page = _OverlayPage.bubble;
        _transitioning = false;
      });
    }
  }

  void _resetToBubble({double? width, double? height}) {
    _responseTimeout?.cancel();
    FocusManager.instance.primaryFocus?.unfocus();
    if (!mounted) return;
    setState(() {
      _page = _OverlayPage.bubble;
      _transitioning = false;
      _sending = false;
      _loadingTasks = false;
      _tucked = false;
      _inDismissZone = false;
      _status = null;
      if (width != null && width > 0) _screenWidth = width;
      if (height != null && height > 0) _screenHeight = height;
    });
  }

  Future<void> _pickDueDate(BuildContext context) async {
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

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    _responseTimeout?.cancel();
    setState(() {
      _sending = true;
      _status = null;
    });
    _responseTimeout = Timer(const Duration(seconds: 10), () {
      if (!mounted || !_sending) return;
      setState(() {
        _sending = false;
        _status = 'Catatan tidak dapat disimpan. Coba lagi.';
      });
    });
    try {
      await FlutterOverlayWindow.shareData({
        'action': 'add_entry',
        'type': _type.name,
        'title': _title.text.trim(),
        'amount': _type == EntryKind.income || _type == EntryKind.expense
            ? int.tryParse(_amount.text)
            : null,
        'category': _type == EntryKind.income || _type == EntryKind.expense
            ? _category.text.trim()
            : null,
        'note': _note.text.trim(),
        'dueDate': _type == EntryKind.task || _type == EntryKind.maintenance
            ? _dueDate?.toIso8601String()
            : null,
        'odometerKm': _type == EntryKind.maintenance
            ? int.tryParse(_odometer.text)
            : null,
        'nextKm': _type == EntryKind.maintenance
            ? int.tryParse(_nextKm.text)
            : null,
      });
    } on PlatformException {
      _responseTimeout?.cancel();
      if (!mounted) return;
      setState(() {
        _sending = false;
        _status = 'Catatan tidak dapat disimpan. Coba lagi.';
      });
    }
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

  void _handleMessage(dynamic message) {
    if (message is! Map) return;
    switch (message['action']) {
      case 'reset_bubble':
        final width = message['width'];
        final height = message['height'];
        _resetToBubble(
          width: width is num ? width.toDouble() : null,
          height: height is num ? height.toDouble() : null,
        );
        return;
      case 'screen_size':
        final width = message['width'];
        final height = message['height'];
        if (!mounted || width is! num || height is! num) return;
        if (width <= 0 || height <= 0) return;
        setState(() {
          _screenWidth = width.toDouble();
          _screenHeight = height.toDouble();
        });
        return;
      case 'entry_result':
        _responseTimeout?.cancel();
        final success = message['success'] == true;
        if (!mounted) return;
        setState(() {
          _sending = false;
          _status = success ? 'Catatan tersimpan.' : 'Catatan gagal disimpan.';
        });
        if (success) _clearForm();
        return;
      case 'task_result':
        _responseTimeout?.cancel();
        if (!mounted) return;
        setState(
          () => _status = message['success'] == true
              ? 'Tugas ditandai selesai.'
              : 'Tugas gagal diperbarui.',
        );
        return;
      case 'open_tasks':
        _responseTimeout?.cancel();
        final items = message['items'];
        if (!mounted || items is! List) return;
        setState(() {
          _loadingTasks = false;
          _status = null;
          _tasks = items
              .whereType<Map>()
              .map(
                (item) => _OverlayTask(
                  id: item['id'] is int ? item['id'] as int : -1,
                  title: item['title'] is String ? item['title'] as String : '',
                  dueDate: item['dueDate'] is String
                      ? DateTime.tryParse(item['dueDate'] as String)
                      : null,
                ),
              )
              .where((task) => task.id >= 0 && task.title.isNotEmpty)
              .toList();
        });
        return;
      case 'open_tasks_error':
        _responseTimeout?.cancel();
        if (!mounted) return;
        setState(() {
          _loadingTasks = false;
          _status = 'Daftar tugas tidak dapat dimuat.';
        });
        return;
    }
  }

  void _clearForm() {
    _form.currentState?.reset();
    _title.clear();
    _amount.clear();
    _category.clear();
    _note.clear();
    _odometer.clear();
    _nextKm.clear();
    setState(() => _dueDate = null);
  }

  String _label(EntryKind type) => switch (type) {
    EntryKind.task => 'Tugas',
    EntryKind.income => 'Pemasukan',
    EntryKind.expense => 'Pengeluaran',
    EntryKind.maintenance => 'Perawatan',
  };
}

enum _OverlayPage { bubble, menu, quickAdd, tasks }

class _OverlayTask {
  final int id;
  final String title;
  final DateTime? dueDate;

  const _OverlayTask({
    required this.id,
    required this.title,
    required this.dueDate,
  });
}
