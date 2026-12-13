import 'package:flutter/material.dart';

import '../../features/settings/data/settings_repository.dart';

class ThemeController extends ValueNotifier<ThemeMode> {
  final SettingsRepository _settings;

  ThemeController(this._settings) : super(ThemeMode.system);

  Future<void> init() async {
    value = await _settings.getThemeMode();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (value == mode) return;
    value = mode;
    await _settings.setThemeMode(mode);
  }
}
