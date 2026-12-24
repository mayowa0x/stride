import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class StrideThemeController extends ChangeNotifier {
  StrideThemeController();

  static const preferenceKey = 'stride.theme';
  static const labels = <String>[
    'Stride dark',
    'Midnight',
    'Light',
    'Ocean',
    'Forest',
    'Sunset',
    'System',
  ];

  String _label = 'Stride dark';
  ThemeMode _mode = ThemeMode.dark;

  String get label => _label;
  ThemeMode get mode => _mode;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final savedLabel = prefs.getString(preferenceKey) ?? 'Stride dark';
    applyLabel(savedLabel, notify: true);
  }

  Future<void> setTheme(String label) async {
    applyLabel(label, notify: true);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(preferenceKey, label);
  }

  void applyLabel(String label, {bool notify = false}) {
    final normalized = labels.contains(label) ? label : 'Stride dark';
    _label = normalized;
    _mode = normalized == 'System'
        ? ThemeMode.system
        : normalized == 'Light'
        ? ThemeMode.light
        : ThemeMode.dark;
    if (notify) {
      notifyListeners();
    }
  }
}

final strideThemeController = StrideThemeController();
