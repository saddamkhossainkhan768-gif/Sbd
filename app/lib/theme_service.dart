import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'language_service.dart';

import 'package:material_ui/material_ui.dart';

/// অ্যাপের থিম (হালকা/গাঢ়/সিস্টেম, v1.15.0): পছন্দ ফোনেই
/// সংরক্ষিত থাকে, সেটিংস থেকে বদলানো যায়। ডিফল্ট হালকা।
class ThemeService {
  ThemeService._();
  static final ThemeService instance = ThemeService._();

  static const _key = 'theme_mode';
  final _storage = const FlutterSecureStorage();
  final ValueNotifier<ThemeMode> mode = ValueNotifier(ThemeMode.light);

  Future<void> init() async {
    try {
      final saved = await _storage.read(key: _key);
      mode.value = switch (saved) {
        'dark' => ThemeMode.dark,
        'system' => ThemeMode.system,
        _ => ThemeMode.light,
      };
    } catch (_) {
      mode.value = ThemeMode.light;
    }
  }

  Future<void> setMode(ThemeMode newMode) async {
    mode.value = newMode;
    try {
      await _storage.write(
        key: _key,
        value: switch (newMode) {
          ThemeMode.dark => 'dark',
          ThemeMode.system => 'system',
          ThemeMode.light => 'light',
        },
      );
    } catch (_) {
      // সংরক্ষণ না হলেও এই বার থিম বদলাবে।
    }
  }

  String get label => switch (mode.value) {
    ThemeMode.dark => L.s('গাঢ়'),
    ThemeMode.system => L.s('সিস্টেম'),
    ThemeMode.light => L.s('হালকা'),
  };
}
