import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'strings_data.dart';

/// অ্যাপের ভাষা (v1.16.0): বাংলা (ডিফল্ট), English, العربية।
/// পছন্দ ফোনেই সংরক্ষিত থাকে; বদলালে সঙ্গে সঙ্গে পুরো অ্যাপে
/// কার্যকর হয়, আরবিতে ডান-থেকে-বাঁ (RTL) লেআউট আসে।
enum AppLang { bn, en, ar }

class LanguageService {
  LanguageService._();
  static final LanguageService instance = LanguageService._();

  static const _key = 'app_language';
  final _storage = const FlutterSecureStorage();
  final ValueNotifier<AppLang> lang = ValueNotifier(AppLang.bn);

  Future<void> init() async {
    try {
      final saved = await _storage.read(key: _key);
      lang.value = switch (saved) {
        'en' => AppLang.en,
        'ar' => AppLang.ar,
        _ => AppLang.bn,
      };
    } catch (_) {
      lang.value = AppLang.bn;
    }
  }

  Future<void> setLang(AppLang newLang) async {
    lang.value = newLang;
    try {
      await _storage.write(key: _key, value: newLang.name);
    } catch (_) {
      // সংরক্ষণ না হলেও এই বার ভাষা বদলাবে।
    }
    // push নোটিফিকেশনের ভাষার জন্য সার্ভারেও রাখা হয় (v1.20.0)।
    await syncToServer();
  }

  /// লগইন থাকলে বর্তমান ভাষা user_settings-এ সেভ করা হয়,
  /// যাতে send-push/send-call-push সেই ভাষায় পাঠাতে পারে।
  Future<void> syncToServer() async {
    try {
      final me = Supabase.instance.client.auth.currentUser;
      if (me == null) return;
      await Supabase.instance.client.from('user_settings').upsert({
        'user_id': me.id,
        'language': lang.value.name,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      });
    } catch (_) {
      // ব্যর্থ হলে push আগের ভাষাতেই যাবে; পরের লগইনে আবার চেষ্টা।
    }
  }

  Locale get locale => switch (lang.value) {
    AppLang.en => const Locale('en'),
    AppLang.ar => const Locale('ar'),
    AppLang.bn => const Locale('bn'),
  };

  bool get isRtl => lang.value == AppLang.ar;

  /// বর্তমান ভাষায় ভাষার নিজের নাম (সেটিংস/লগইন পর্দায়)।
  String get label => switch (lang.value) {
    AppLang.en => 'English',
    AppLang.ar => 'العربية',
    AppLang.bn => 'বাংলা',
  };
}

/// অনুবাদ: বাংলা লেখাটাই চাবি (key)। অভিধানে না থাকলে বাংলাই ফেরত
/// যায়, তাই কোনো লেখা হারায় না।
class L {
  L._();

  static String s(String bn) {
    final lang = LanguageService.instance.lang.value;
    if (lang == AppLang.bn) return bn;
    final entry = sbdStrings[bn];
    if (entry == null) return bn;
    return lang == AppLang.en ? entry.$1 : entry.$2;
  }

  /// {0}, {1}... জায়গায় মান বসায় (আগের $interpolation-এর বদলে)।
  static String f(String bn, List<Object?> args) {
    var result = s(bn);
    for (var i = 0; i < args.length; i++) {
      result = result.replaceAll('{$i}', '${args[i]}');
    }
    return result;
  }

  /// সংখ্যা: বাংলায় বাংলা অঙ্ক, English/আরবিতে লাতিন অঙ্ক।
  static String digits(String input) {
    const bnDigits = ['০', '১', '২', '৩', '৪', '৫', '৬', '৭', '৮', '৯'];
    if (LanguageService.instance.lang.value == AppLang.bn) {
      return input.replaceAllMapped(
        RegExp(r'[0-9]'),
        (m) => bnDigits[int.parse(m.group(0)!)],
      );
    }
    var result = input;
    for (var i = 0; i < 10; i++) {
      result = result.replaceAll(bnDigits[i], '$i');
    }
    return result;
  }
}

/// ভাষা বেছে নেওয়ার ডায়ালগ: প্রতিটি ভাষা নিজের নামে দেখায়।
Future<void> showLanguagePicker(BuildContext context) async {
  final current = LanguageService.instance.lang.value;
  final chosen = await showDialog<AppLang>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(L.s('ভাষা')),
      contentPadding: const EdgeInsets.symmetric(vertical: 8),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (lang, name) in const [
            (AppLang.bn, 'বাংলা'),
            (AppLang.en, 'English'),
            (AppLang.ar, 'العربية'),
          ])
            ListTile(
              leading: Icon(
                lang == current
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
              ),
              title: Text(name, style: const TextStyle(fontSize: 17)),
              onTap: () => Navigator.of(context).pop(lang),
            ),
        ],
      ),
    ),
  );
  if (chosen != null) await LanguageService.instance.setLang(chosen);
}
