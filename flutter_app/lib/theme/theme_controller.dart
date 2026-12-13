import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Holds the user's theme-mode choice (system / light / dark) and persists it.
class ThemeController extends ChangeNotifier {
  // A new key so every phone moves to the new dark look once; a choice made
  // after that in Settings > Appearance is kept.
  static const _key = 'themeMode.v2';
  // Dark by default; Auto and Light are in Settings > Appearance.
  ThemeMode _mode = ThemeMode.dark;
  ThemeMode get mode => _mode;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final v = prefs.getString(_key);
      _mode = ThemeMode.values.firstWhere(
        (m) => m.name == v,
        orElse: () => ThemeMode.dark,
      );
      notifyListeners();
    } catch (_) {
      // ignore — fall back to system
    }
  }

  Future<void> setMode(ThemeMode mode) async {
    _mode = mode;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, mode.name);
    } catch (_) {}
  }
}
