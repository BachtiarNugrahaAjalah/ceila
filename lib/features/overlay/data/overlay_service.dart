import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../settings/data/settings_repository.dart';

/// Turns the floating icon on and off.
///
/// The icon runs in its own Android service (`BubbleService`) and saves
/// entries by itself, so it keeps working after the app is closed.
class OverlayService {
  static const _channel = MethodChannel('ceila/bubble');

  static bool get isPlatformSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  final SettingsRepository _settings;
  final ValueNotifier<bool> isEnabled = ValueNotifier<bool>(false);
  final ValueNotifier<bool> isBusy = ValueNotifier<bool>(false);

  AppLifecycleListener? _lifecycle;

  OverlayService(this._settings);

  /// Called on app start: shows the icon again if it was left on.
  Future<void> start() async {
    if (!isPlatformSupported) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'stopped') {
        isEnabled.value = false;
        await _settings.setOverlayEnabled(false);
      }
    });
    // Android refuses to start it once the app is in the background, which
    // happens when the user leaves while the app is still loading.
    _lifecycle ??= AppLifecycleListener(onResume: _restore);
    await _restore();
  }

  Future<void> _restore() async {
    if (isBusy.value || !await _settings.getOverlayEnabled()) return;
    try {
      if (await isActive()) {
        isEnabled.value = true;
      } else if (await hasPermission()) {
        await show();
      }
    } on PlatformException catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stackTrace),
      );
    }
  }

  Future<bool> hasPermission() async =>
      await _channel.invokeMethod<bool>('hasPermission') ?? false;

  /// Opens the system settings; completes when the user comes back.
  Future<bool> requestPermission() async =>
      await _channel.invokeMethod<bool>('requestPermission') ?? false;

  Future<bool> isActive() async =>
      await _channel.invokeMethod<bool>('isActive') ?? false;

  Future<void> show() => _run('show', enabled: true);

  Future<void> stop() => _run('stop', enabled: false);

  Future<void> _run(String method, {required bool enabled}) async {
    if (!isPlatformSupported) return;
    isBusy.value = true;
    try {
      await _channel.invokeMethod<void>(method);
      isEnabled.value = enabled;
    } finally {
      isBusy.value = false;
    }
  }
}
