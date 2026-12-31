import 'package:flutter/material.dart' show ThemeMode;
import 'package:shared_preferences/shared_preferences.dart';

class SettingsRepository {
  static const _overlayEnabled = 'overlay_enabled';
  static const _appLockEnabled = 'app_lock_enabled';
  static const _remindersEnabled = 'reminders_enabled';
  static const _lastKmUpdatedAt = 'last_km_updated_at';
  static const _themeMode = 'theme_mode';
  static const _txCaptureEnabled = 'tx_capture_enabled';
  static const _paymentReminderEnabled = 'payment_reminder_enabled';

  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  Future<bool> getOverlayEnabled() async =>
      (await _prefs).getBool(_overlayEnabled) ?? false;
  Future<void> setOverlayEnabled(bool v) async =>
      (await _prefs).setBool(_overlayEnabled, v);

  Future<bool> getAppLockEnabled() async =>
      (await _prefs).getBool(_appLockEnabled) ?? false;
  Future<void> setAppLockEnabled(bool v) async =>
      (await _prefs).setBool(_appLockEnabled, v);

  Future<bool> getRemindersEnabled() async =>
      (await _prefs).getBool(_remindersEnabled) ?? true;
  Future<void> setRemindersEnabled(bool v) async =>
      (await _prefs).setBool(_remindersEnabled, v);

  Future<DateTime?> getLastKmUpdatedAt() async {
    final raw = (await _prefs).getString(_lastKmUpdatedAt);
    return raw == null ? null : DateTime.tryParse(raw);
  }

  Future<void> setLastKmUpdatedAt(DateTime time) async =>
      (await _prefs).setString(_lastKmUpdatedAt, time.toIso8601String());

  Future<ThemeMode> getThemeMode() async {
    final raw = (await _prefs).getString(_themeMode);
    return switch (raw) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  }

  Future<void> setThemeMode(ThemeMode mode) async =>
      (await _prefs).setString(_themeMode, mode.name);

  Future<bool> getTransactionCaptureEnabled() async =>
      (await _prefs).getBool(_txCaptureEnabled) ?? false;
  Future<void> setTransactionCaptureEnabled(bool v) async =>
      (await _prefs).setBool(_txCaptureEnabled, v);

  Future<bool> getPaymentReminderEnabled() async =>
      (await _prefs).getBool(_paymentReminderEnabled) ?? false;
  Future<void> setPaymentReminderEnabled(bool v) async =>
      (await _prefs).setBool(_paymentReminderEnabled, v);
}
