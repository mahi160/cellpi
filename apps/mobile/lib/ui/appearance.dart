import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Appearance extends ValueNotifier<ThemeMode> {
  Appearance() : super(ThemeMode.system);

  static const _key = 'cellpi.appearance';
  final _prefs = SharedPreferencesAsync();
  bool _disposed = false;

  Future<void> load() async {
    try {
      final saved = await _prefs.getString(_key);
      if (_disposed) return;
      value = ThemeMode.values.where((mode) => mode.name == saved).firstOrNull ??
          ThemeMode.system;
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
  }

  Future<void> select(ThemeMode mode) async {
    if (mode == value) return;
    await _prefs.setString(_key, mode.name);
    if (!_disposed) value = mode;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

String appearanceLabel(ThemeMode mode) => switch (mode) {
  ThemeMode.system => 'System',
  ThemeMode.light => 'Light',
  ThemeMode.dark => 'Dark',
};
