import 'package:flutter/foundation.dart';

import '../../settings/data/settings_repository.dart';
import '../data/device_authenticator.dart';

/// Holds the app-lock state: whether the lock is turned on, and whether the
/// app is currently locked.
///
/// The app locks on start and whenever it goes to the background. Leaving the
/// app *for* authentication (e.g. the system PIN screen) does not re-lock it.
class AppLockController extends ChangeNotifier {
  final SettingsRepository _settings;
  final Authenticator _authenticator;
  final bool supported;

  /// Hides the app from screenshots and the recent-apps preview.
  final Future<void> Function(bool secure)? _setScreenSecure;

  bool _enabled = false;
  bool _locked = false;
  bool _authenticating = false;
  bool _promptPending = false;
  int _suppressLockDepth = 0;
  String? _message;

  AppLockController(
    this._settings,
    this._authenticator, {
    this.supported = true,
    this._setScreenSecure,
  });

  bool get isEnabled => _enabled;
  bool get isLocked => _locked;
  bool get isAuthenticating => _authenticating;

  /// Why the last unlock attempt failed, if it did.
  String? get message => _message;

  Future<void> init() async {
    _enabled = supported && await _settings.getAppLockEnabled();
    if (_enabled) {
      _lock();
      await _setScreenSecure?.call(true);
    }
    notifyListeners();
  }

  /// Called when the app is hidden or paused.
  void onAppHidden() {
    if (!_enabled || _locked || _authenticating || _suppressLockDepth > 0) {
      return;
    }
    _lock();
    notifyListeners();
  }

  /// Runs an external system flow (file picker, share sheet, permission
  /// screen) without re-locking the app while that system UI is open.
  Future<T> runWithoutLocking<T>(Future<T> Function() action) async {
    _suppressLockDepth++;
    try {
      return await action();
    } finally {
      _suppressLockDepth--;
    }
  }

  /// Shows the system prompt once after the app locks, so a cancelled prompt
  /// is not reopened in a loop. Later attempts go through [unlock].
  Future<void> promptIfNeeded() async {
    if (_promptPending) await unlock();
  }

  Future<void> unlock() async {
    if (!_locked || _authenticating) return;
    final result = await _runAuth('Buka Ceila');
    if (result.success) {
      _locked = false;
      _message = null;
    } else {
      _message = result.message;
    }
    notifyListeners();
  }

  /// Turns the lock on or off after verifying the user.
  /// Returns `null` on success, or a message explaining the failure.
  Future<String?> setEnabled(bool enabled) async {
    if (enabled == _enabled) return null;
    if (_authenticating) return 'Verifikasi sedang berjalan.';
    final result = await _runAuth(
      enabled
          ? 'Konfirmasi untuk mengaktifkan kunci aplikasi'
          : 'Konfirmasi untuk menonaktifkan kunci aplikasi',
    );
    if (!result.success) {
      notifyListeners();
      return result.message;
    }
    await _settings.setAppLockEnabled(enabled);
    _enabled = enabled;
    await _setScreenSecure?.call(enabled);
    notifyListeners();
    return null;
  }

  void _lock() {
    _locked = true;
    _promptPending = true;
    _message = null;
  }

  Future<AuthResult> _runAuth(String reason) async {
    _authenticating = true;
    _promptPending = false;
    notifyListeners();
    try {
      return await _authenticator.authenticate(reason);
    } finally {
      _authenticating = false;
    }
  }
}
