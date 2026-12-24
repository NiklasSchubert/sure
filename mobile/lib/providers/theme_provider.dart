import 'dart:async';

import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/material.dart';
import '../fork/app_accent.dart';
import '../services/log_service.dart';
import '../services/preferences_service.dart';

class ThemeProvider extends ChangeNotifier with WidgetsBindingObserver {
  static const _accentTone = 40;

  ThemeMode _themeMode = ThemeMode.system;

  ThemeMode get themeMode => _themeMode;

  AppAccent _accent = AppAccent.standard;
  Color? _systemAccent;
  bool _prefersSystemColors = true;
  bool _isDisposed = false;

  /// Completes once the stored choices and the system's colors are known. Never
  /// fails.
  late final Future<void> ready;

  /// The accent the user chose, also while the system's colors are used.
  AppAccent get accent => _accent;

  /// Android has a wallpaper accent since version 12.
  bool get supportsSystemColors => _systemAccent != null;

  bool get usesSystemColors => supportsSystemColors && _prefersSystemColors;

  /// What the theme is built from.
  Color get accentColor {
    final systemAccent = _systemAccent;
    if (systemAccent != null && _prefersSystemColors) return systemAccent;
    return _accent.color;
  }

  ThemeProvider() {
    WidgetsBinding.instance.addObserver(this);
    ready = Future.wait([_loadThemeMode(), _loadAccent(), _loadSystemAccent()]);
  }

  @override
  void dispose() {
    _isDisposed = true;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // The wallpaper can change while the app is in the background
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_loadSystemAccent());
  }

  // The system can answer after the app was closed
  @override
  void notifyListeners() {
    if (!_isDisposed) super.notifyListeners();
  }

  Future<void> _loadAccent() async {
    try {
      final name = await PreferencesService.instance.getAccent();
      final prefersSystemColors = await PreferencesService.instance.getUsesSystemColors();
      _accent = AppAccent.named(name);
      _prefersSystemColors = prefersSystemColors;
      notifyListeners();
    } catch (e) {
      LogService.instance.warning('Theme', 'Failed to read the accent with ${e.runtimeType}');
    }
  }

  Future<void> _loadSystemAccent() async {
    try {
      final corePalette = await DynamicColorPlugin.getCorePalette();
      if (corePalette == null) return;
      final systemAccent = Color(corePalette.primary.get(_accentTone));
      if (systemAccent == _systemAccent) return;
      _systemAccent = systemAccent;
      notifyListeners();
    } catch (e) {
      LogService.instance.warning('Theme', 'Failed to read the system colors with ${e.runtimeType}');
    }
  }

  Future<void> setAccent(AppAccent accent) async {
    _accent = accent;
    notifyListeners();
    await PreferencesService.instance.setAccent(accent.name);
  }

  Future<void> setUsesSystemColors(bool value) async {
    _prefersSystemColors = value;
    notifyListeners();
    await PreferencesService.instance.setUsesSystemColors(value);
  }

  Future<void> _loadThemeMode() async {
    try {
      final mode = await PreferencesService.instance.getThemeMode();
      _themeMode = _fromString(mode);
    } catch (_) {
      _themeMode = ThemeMode.system;
    }
    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    _themeMode = mode;
    notifyListeners();
    await PreferencesService.instance.setThemeMode(_toString(mode));
  }

  static ThemeMode _fromString(String mode) {
    switch (mode) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }

  static String _toString(ThemeMode mode) {
    switch (mode) {
      case ThemeMode.light:
        return 'light';
      case ThemeMode.dark:
        return 'dark';
      case ThemeMode.system:
        return 'system';
    }
  }
}
