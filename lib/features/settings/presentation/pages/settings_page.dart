import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';

import '../../../../core/di/injection.dart';
import '../../../app_lock/presentation/app_lock_controller.dart';
import '../../../backup/data/backup_service.dart';
import '../../../finance/presentation/pages/finance_page.dart';
import '../../../overlay/data/overlay_service.dart';
import '../../../reminders/data/reminder_service.dart';
import '../../../vehicles/presentation/pages/vehicles_page.dart';
import '../../data/settings_repository.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _settings = sl<SettingsRepository>();
  final _appLock = sl<AppLockController>();
  bool _overlay = false;
  bool _reminders = true;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final o = await _settings.getOverlayEnabled();
    final r = await _settings.getRemindersEnabled();
    if (mounted) {
      setState(() {
        _overlay = o;
        _reminders = r;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Pengaturan')),
      body: ListView(
        children: [
          if (!kIsWeb) ...[
            SwitchListTile(
              title: const Text('Pengingat aktif'),
              subtitle: const Text(
                'Notifikasi tenggat/tugas terlambat (perangkat perlu izin notifikasi/alarm).',
              ),
              value: _reminders,
              onChanged: (v) async {
                await _settings.setRemindersEnabled(v);
                setState(() => _reminders = v);
                final reminders = sl<ReminderService>();
                await (v ? reminders.start() : reminders.stop());
              },
            ),
            if (OverlayService.isPlatformSupported)
              SwitchListTile(
                title: const Text('Floating icon (overlay)'),
                subtitle: const Text(
                  'Izin “Tampilkan di atas aplikasi lain” diperlukan.',
                ),
                value: _overlay,
                onChanged: _setOverlayEnabled,
              ),
            ListenableBuilder(
              listenable: _appLock,
              builder: (context, _) => SwitchListTile(
                title: const Text('Kunci aplikasi'),
                subtitle: const Text(
                  'Minta biometrik/PIN perangkat setiap membuka Ceila.',
                ),
                value: _appLock.isEnabled,
                onChanged: _appLock.isAuthenticating ? null : _setLockEnabled,
              ),
            ),
          ],
          const Divider(),
          ListTile(
            leading: const Icon(Icons.account_balance_wallet_outlined),
            title: const Text('Ringkasan keuangan'),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const FinanceSummaryPage()),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.directions_car_outlined),
            title: const Text('Kendaraan'),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const VehiclesPage()),
            ),
          ),
          if (!kIsWeb) ...[
            const Divider(),
            ListTile(
              leading: const Icon(Icons.backup_outlined),
              title: const Text('Ekspor cadangan (JSON)'),
              onTap: () async {
                final path = await BackupService(sl()).exportJson();
                if (context.mounted) {
                  ScaffoldMessenger.of(context)
                      .showSnackBar(SnackBar(content: Text('Cadangan: $path')));
                }
              },
            ),
            ListTile(
              leading: const Icon(Icons.restore_outlined),
              title: const Text('Pulihkan dari cadangan'),
              onTap: _restoreBackup,
            ),
          ],
        ],
      ),
    );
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
      final result = await BackupService(sl()).restoreJson();
      if (result == null) return;
      message =
          'Dipulihkan: ${result.entries} catatan'
          '${result.vehicles > 0 ? ', ${result.vehicles} kendaraan' : ''}.';
      // Reminders are keyed by entry id; rebuild them from the restored data.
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
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _setLockEnabled(bool enabled) async {
    final error = await _appLock.setEnabled(enabled);
    if (error != null && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error)));
    }
  }

  Future<void> _setOverlayEnabled(bool enabled) async {
    try {
      if (enabled) {
        var permissionGranted =
            await FlutterOverlayWindow.isPermissionGranted();
        if (!permissionGranted) {
          await FlutterOverlayWindow.requestPermission();
          permissionGranted = await FlutterOverlayWindow.isPermissionGranted();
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
        await sl<OverlayService>().show();
      } else {
        await sl<OverlayService>().stop();
      }

      await _settings.setOverlayEnabled(enabled);
      if (mounted) setState(() => _overlay = enabled);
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
}
