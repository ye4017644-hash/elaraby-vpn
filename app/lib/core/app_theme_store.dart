import 'dart:convert';
import 'dart:typed_data';

import 'package:elaraby_engine/storage/storage.dart';
import 'package:material_ui/material_ui.dart';

/// Persists the user's selected [ThemeMode] (`dark`, `light`, or `system`)
/// using [AtomicFileStore], mirroring `AppLocaleStore`.
class AppThemeStore {
  const AppThemeStore({required AtomicFileStore store}) : _store = store;

  static const String valueSystem = 'system';
  static const String valueLight = 'light';
  static const String valueDark = 'dark';

  final AtomicFileStore _store;

  /// Loads the saved [ThemeMode], defaulting to [ThemeMode.dark] if unset,
  /// unreadable, or unrecognized.
  Future<ThemeMode> loadThemeMode() async {
    final Uint8List? bytes;
    try {
      bytes = await _store.readBytes();
    } catch (_) {
      return ThemeMode.dark;
    }

    if (bytes == null || bytes.isEmpty) {
      return ThemeMode.dark;
    }

    final String raw;
    try {
      raw = utf8.decode(bytes).trim().toLowerCase();
    } catch (_) {
      return ThemeMode.dark;
    }

    return _parseThemeMode(raw);
  }

  /// Atomically persists [mode] (`dark`, `light`, or `system`).
  Future<void> saveThemeMode(ThemeMode mode) async {
    final serialized = _serializeThemeMode(mode);
    final bytes = Uint8List.fromList(utf8.encode(serialized));
    await _store.writeBytes(bytes);
  }

  static ThemeMode _parseThemeMode(String raw) {
    return switch (raw) {
      valueSystem => ThemeMode.system,
      valueLight => ThemeMode.light,
      valueDark => ThemeMode.dark,
      _ => ThemeMode.dark,
    };
  }

  static String _serializeThemeMode(ThemeMode mode) {
    return switch (mode) {
      ThemeMode.light => valueLight,
      ThemeMode.dark => valueDark,
      ThemeMode.system => valueSystem,
    };
  }
}
