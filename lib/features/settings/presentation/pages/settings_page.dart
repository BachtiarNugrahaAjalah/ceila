import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/di/injection.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/theme_controller.dart';
import '../../../app_lock/presentation/app_lock_controller.dart';
import '../../../assistant/presentation/pages/assistant_settings_page.dart';
import '../../../backup/data/backup_service.dart';
import '../../../finance/presentation/pages/finance_page.dart';
import '../../../notification_capture/data/transaction_capture_service.dart';
import '../../../overlay/data/overlay_service.dart';
import '../../../reminders/data/reminder_service.dart';
import '../../../vehicles/presentation/pages/vehicles_page.dart';
import '../../data/settings_repository.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage>
    with WidgetsBindingObserver {
  final _settings = sl<SettingsRepository>();
  final _theme = sl<ThemeController>();
  final _appLock = sl<AppLockController>();
  final _overlayService = sl<OverlayService>();
  final _txCapture = sl<TransactionCaptureService>();
  bool _reminders = true;
  bool _txCaptureEnabled = false;
  bool _paymentReminder = false;
  bool _awaitingNotifAccess = false;
  bool _awaitingUsageAccess = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _awaitingNotifAccess) {
      _awaitingNotifAccess = false;
      _completeTxCaptureEnable();
    }
    if (state == AppLifecycleState.resumed && _awaitingUsageAccess) {
      _awaitingUsageAccess = false;
      _completePaymentReminderEnable();
    }
  }

  Future<void> _load() async {
    final storedOverlay = await _settings.getOverlayEnabled();
    final activeOverlay = OverlayService.isPlatformSupported
        ? await _overlayService.isActive()
        : storedOverlay;
    if (OverlayService.isPlatformSupported && storedOverlay != activeOverlay) {
      await _settings.setOverlayEnabled(activeOverlay);
    }
    _overlayService.isEnabled.value = activeOverlay;
    final r = await _settings.getRemindersEnabled();
    final storedTx = await _settings.getTransactionCaptureEnabled();
    final grantedTx = TransactionCaptureService.isPlatformSupported
        ? await _txCapture.isNotificationAccessGranted()
        : false;
    final effectiveTx = storedTx && grantedTx;
    if (storedTx && !grantedTx) {
      await _settings.setTransactionCaptureEnabled(false);
    }
    final paymentReminder =
        await _settings.getPaymentReminderEnabled() &&
        await _txCapture.hasUsageAccess();
    if (mounted) {
      setState(() {
        _paymentReminder = paymentReminder;
        _reminders = r;
        _txCaptureEnabled = effectiveTx;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = CeilaColors.of(context);

    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: const Text('Pengaturan')),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 12),
              Text(
                'Memuat pengaturan...',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Pengaturan')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          const _SettingsSectionLabel('Tampilan'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Tema aplikasi',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 10),
                  ValueListenableBuilder<ThemeMode>(
                    valueListenable: _theme,
                    builder: (context, mode, _) => SegmentedButton<ThemeMode>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: ThemeMode.system,
                          label: Text('Sistem'),
                        ),
                        ButtonSegment(
                          value: ThemeMode.light,
                          label: Text('Terang'),
                        ),
                        ButtonSegment(
                          value: ThemeMode.dark,
                          label: Text('Gelap'),
                        ),
                      ],
                      selected: {mode},
                      onSelectionChanged: (selection) =>
                          _theme.setThemeMode(selection.first),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          const _SettingsSectionLabel('Asisten pribadi'),
          Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              leading: CeilaIconBadge(
                icon: Icons.chat_bubble_outline_rounded,
                tone: colors.task,
                size: 38,
                iconSize: 19,
              ),
              title: const Text('Asisten AI (BYOK)'),
              subtitle: const Text(
                'Atur mode offline, Gemini gratis, atau API OpenAI-compatible.',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const AssistantSettingsPage(),
                ),
              ),
            ),
          ),
          if (!kIsWeb) ...[
            const SizedBox(height: 18),
            const _SettingsSectionLabel('Pengingat & akses cepat'),
            Card(
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  SwitchListTile(
                    secondary: CeilaIconBadge(
                      icon: Icons.notifications_outlined,
                      tone: colors.task,
                      size: 38,
                      iconSize: 19,
                    ),
                    title: const Text('Pengingat aktif'),
                    subtitle: const Text(
                      'Notifikasi tenggat dan tugas terlambat tiap jam.',
                    ),
                    value: _reminders,
                    onChanged: (v) async {
                      await _settings.setRemindersEnabled(v);
                      setState(() => _reminders = v);
                      final reminders = sl<ReminderService>();
                      await (v ? reminders.start() : reminders.stop());
                    },
                  ),
                  if (OverlayService.isPlatformSupported) ...[
                    const Divider(),
                    ListenableBuilder(
                      listenable: Listenable.merge([
                        _overlayService.isEnabled,
                        _overlayService.isBusy,
                      ]),
                      builder: (context, _) => SwitchListTile(
                        secondary: CeilaIconBadge(
                          icon: Icons.apps_rounded,
                          tone: colors.maintenance,
                          size: 38,
                          iconSize: 19,
                        ),
                        title: const Text('Floating icon'),
                        subtitle: const Text(
                          'Menu catat cepat dan pintasan aplikasi di atas aplikasi lain (butuh izin overlay).',
                        ),
                        value: _overlayService.isEnabled.value,
                        onChanged: _overlayService.isBusy.value
                            ? null
                            : _setOverlayEnabled,
                      ),
                    ),
                  ],
                  if (TransactionCaptureService.isPlatformSupported) ...[
                    const Divider(),
                    SwitchListTile(
                      secondary: CeilaIconBadge(
                        icon: Icons.receipt_long_outlined,
                        tone: colors.income,
                        size: 38,
                        iconSize: 19,
                      ),
                      title: const Text('Deteksi notifikasi transaksi'),
                      subtitle: const Text(
                        'Baca notif bank/e-wallet lalu tampilkan konfirmasi sebelum disimpan.',
                      ),
                      value: _txCaptureEnabled,
                      onChanged: _setTxCaptureEnabled,
                    ),
                    if (_txCaptureEnabled) ...[
                      const Divider(),
                      ListTile(
                        leading: CeilaIconBadge(
                          icon: Icons.mark_chat_unread_outlined,
                          tone: colors.task,
                          size: 38,
                          iconSize: 19,
                        ),
                        title: const Text('Kirim notif konfirmasi uji coba'),
                        subtitle: const Text(
                          'Lihat contoh ringkasan transaksi dan tombol Simpan/Abaikan.',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: _sendTestTxNotification,
                      ),
                      const Divider(),
                      SwitchListTile(
                        secondary: CeilaIconBadge(
                          icon: Icons.touch_app_outlined,
                          tone: colors.expense,
                          size: 38,
                          iconSize: 19,
                        ),
                        title: const Text('Ingatkan setelah bayar'),
                        subtitle: const Text(
                          'Tanya setelah aplikasi bank/e-wallet ditutup tanpa '
                          'notif transaksi. Muncul di floating icon, atau '
                          'lewat notifikasi jika ikon mati.',
                        ),
                        value: _paymentReminder,
                        onChanged: _setPaymentReminderEnabled,
                      ),
                    ],
                  ],
                ],
              ),
            ),
            const SizedBox(height: 18),
            const _SettingsSectionLabel('Privasi & data'),
            Card(
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  ListenableBuilder(
                    listenable: _appLock,
                    builder: (context, _) => SwitchListTile(
                      secondary: CeilaIconBadge(
                        icon: Icons.lock_outline,
                        tone: colors.task,
                        size: 38,
                        iconSize: 19,
                      ),
                      title: const Text('Kunci aplikasi'),
                      subtitle: const Text(
                        'Minta biometrik atau PIN perangkat saat Ceila dibuka. '
                        'Tangkapan layar juga diblokir.',
                      ),
                      value: _appLock.isEnabled,
                      onChanged: _appLock.isAuthenticating
                          ? null
                          : _setLockEnabled,
                    ),
                  ),
                  const Divider(),
                  ListTile(
                    leading: CeilaIconBadge(
                      icon: Icons.backup_outlined,
                      tone: colors.income,
                      size: 38,
                      iconSize: 19,
                    ),
                    title: const Text('Ekspor cadangan (JSON)'),
                    subtitle: const Text('Simpan salinan semua catatan dan kendaraan.'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _exportBackup,
                  ),
                  const Divider(),
                  ListTile(
                    leading: CeilaIconBadge(
                      icon: Icons.restore_outlined,
                      tone: colors.maintenance,
                      size: 38,
                      iconSize: 19,
                    ),
                    title: const Text('Pulihkan dari cadangan'),
                    subtitle: const Text('Ganti data lokal dari file JSON cadangan.'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _restoreBackup,
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 18),
          const _SettingsSectionLabel('Pintasan'),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                ListTile(
                  leading: CeilaIconBadge(
                    icon: Icons.account_balance_wallet_outlined,
                    tone: colors.income,
                    size: 38,
                    iconSize: 19,
                  ),
                  title: const Text('Ringkasan keuangan'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const FinanceSummaryPage(),
                    ),
                  ),
                ),
                const Divider(),
                ListTile(
                  leading: CeilaIconBadge(
                    icon: Icons.two_wheeler,
                    tone: colors.maintenance,
                    size: 38,
                    iconSize: 19,
                  ),
                  title: const Text('Kendaraan'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const VehiclesPage()),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _exportBackup() async {
    String message;
    try {
      await _appLock.runWithoutLocking(() => sl<BackupService>().exportJson());
      message = 'Cadangan siap dibagikan.';
    } on Exception catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stackTrace),
      );
      message = 'Ekspor cadangan gagal.';
    }
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _restoreBackup() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Pulihkan dari cadangan?'),
        content: const Text(
          'Semua catatan dan kendaraan saat ini akan diganti dengan isi file '
          'cadangan. Tindakan ini tidak bisa dibatalkan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Pulihkan'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    String message;
    try {
      final result = await _appLock.runWithoutLocking(
        () => sl<BackupService>().restoreJson(),
      );
      if (result == null) return;
      message =
          'Dipulihkan: ${result.entries} catatan'
          '${result.vehicles > 0 ? ', ${result.vehicles} kendaraan' : ''}.';
      try {
        await sl<ReminderService>().resync();
      } on Exception catch (error, stackTrace) {
        FlutterError.reportError(
          FlutterErrorDetails(exception: error, stack: stackTrace),
        );
      }
    } on BackupFormatException catch (error) {
      message = error.message;
    } on Exception catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stackTrace),
      );
      message = 'Pemulihan gagal. Data tidak diubah.';
    }
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _setLockEnabled(bool enabled) async {
    final error = await _appLock.setEnabled(enabled);
    if (error != null && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error)));
    }
  }

  Future<void> _setOverlayEnabled(bool enabled) async {
    try {
      if (enabled) {
        var permissionGranted = await _overlayService.hasPermission();
        if (!permissionGranted) {
          await _appLock.runWithoutLocking(_overlayService.requestPermission);
          permissionGranted = await _overlayService.hasPermission();
        }
        if (!permissionGranted) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Izin tampil di atas aplikasi belum diberikan.'),
              ),
            );
          }
          return;
        }
        await _overlayService.show();
      } else {
        await _overlayService.stop();
      }

      await _settings.setOverlayEnabled(enabled);
    } on PlatformException catch (error) {
      debugPrint('Overlay action failed: $error');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Floating icon gagal dimulai. Periksa izin overlay dan aktivitas latar belakang Ceila.',
            ),
          ),
        );
      }
    }
  }

  Future<void> _setTxCaptureEnabled(bool enabled) async {
    if (!enabled) {
      await _settings.setTransactionCaptureEnabled(false);
      await _txCapture.refreshPaymentReminder();
      if (mounted) setState(() => _txCaptureEnabled = false);
      return;
    }

    final granted = await _txCapture.isNotificationAccessGranted();
    if (granted) {
      await _settings.setTransactionCaptureEnabled(true);
      await _txCapture.refreshPaymentReminder();
      if (mounted) setState(() => _txCaptureEnabled = true);
      return;
    }

    if (!mounted) return;
    final openSettings = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Izinkan akses notifikasi'),
        content: const Text(
          'Aktifkan "Ceila Deteksi Transaksi" di pengaturan Akses Notifikasi HP '
          'agar Ceila bisa membaca notif transaksi bank dan e-wallet secara lokal. '
          'Semua data tetap tersimpan di perangkat Anda.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Buka pengaturan'),
          ),
        ],
      ),
    );
    if (openSettings != true) return;
    _awaitingNotifAccess = true;
    await _appLock.runWithoutLocking(
      () => _txCapture.openNotificationAccessSettings(),
    );
  }

  Future<void> _completeTxCaptureEnable() async {
    final granted = await _txCapture.isNotificationAccessGranted();
    if (granted) {
      await _settings.setTransactionCaptureEnabled(true);
      await _txCapture.refreshPaymentReminder();
      if (mounted) {
        setState(() => _txCaptureEnabled = true);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Deteksi notifikasi transaksi aktif.'),
          ),
        );
      }
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Izin akses notifikasi belum diaktifkan.'),
        ),
      );
    }
  }

  Future<void> _setPaymentReminderEnabled(bool enabled) async {
    if (!enabled || await _txCapture.hasUsageAccess()) {
      await _savePaymentReminder(enabled);
      return;
    }

    if (!mounted) return;
    final openSettings = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Izinkan akses penggunaan'),
        content: const Text(
          'Aktifkan Ceila di pengaturan Akses Penggunaan HP agar Ceila tahu '
          'kapan aplikasi bank atau e-wallet ditutup. Ceila hanya melihat '
          'aplikasi mana yang sedang dibuka, bukan isi layarnya.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Buka pengaturan'),
          ),
        ],
      ),
    );
    if (openSettings != true) return;
    _awaitingUsageAccess = true;
    await _appLock.runWithoutLocking(
      () => _txCapture.openUsageAccessSettings(),
    );
  }

  Future<void> _completePaymentReminderEnable() async {
    final granted = await _txCapture.hasUsageAccess();
    if (granted) await _savePaymentReminder(true);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          granted
              ? 'Pengingat setelah bayar aktif.'
              : 'Izin akses penggunaan belum diaktifkan.',
        ),
      ),
    );
  }

  Future<void> _savePaymentReminder(bool enabled) async {
    await _settings.setPaymentReminderEnabled(enabled);
    await _txCapture.refreshPaymentReminder();
    if (mounted) setState(() => _paymentReminder = enabled);
  }

  Future<void> _sendTestTxNotification() async {
    try {
      await _txCapture.sendTestConfirmation();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Notifikasi uji coba dikirim. Tarik panel notifikasi HP untuk mencoba.',
            ),
          ),
        );
      }
    } on PlatformException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Gagal mengirim notifikasi uji coba.'),
          ),
        );
      }
    }
  }
}

class _SettingsSectionLabel extends StatelessWidget {
  final String label;
  const _SettingsSectionLabel(this.label);

  @override
  Widget build(BuildContext context) {
    final colors = CeilaColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
      child: Text(
        label,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
          color: colors.textSecondary,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
