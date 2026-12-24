import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'e2ee.dart';
import 'language_service.dart';
import 'time_format.dart';

/// অনলাইন অবস্থা ও ডিভাইস তালিকা (v1.16.0):
/// লগইন থাকলে প্রতি মিনিটে profiles.last_seen_at হালনাগাদ হয়
/// (২ মিনিটের মধ্যে হলে "অনলাইন"), আর এই ডিভাইসটি
/// user_devices-এ নথিভুক্ত থাকে।
class PresenceService {
  PresenceService._();
  static final PresenceService instance = PresenceService._();

  static const _deviceKeyStorageKey = 'device_key';
  final _storage = const FlutterSecureStorage();
  Timer? _timer;
  String? _userId;
  String? deviceKey;

  Future<void> start(String userId) async {
    if (_userId == userId && _timer != null) return;
    _userId = userId;
    // এনক্রিপশনের চাবি তৈরি/তোলা (v1.18.0); ব্যর্থ হলেও অ্যাপ চলবে।
    unawaited(E2eeService.instance.ensureKeyPair(userId));
    await _registerDevice(userId);
    await _heartbeat(userId);
    _timer?.cancel();
    _timer = Timer.periodic(
      const Duration(seconds: 60),
      (_) => _heartbeat(userId),
    );
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _userId = null;
  }

  /// অ্যাপে ফিরলেই সঙ্গে সঙ্গে হালনাগাদ।
  void touch() {
    final userId = _userId;
    if (userId != null) _heartbeat(userId);
  }

  Future<void> _heartbeat(String userId) async {
    try {
      await Supabase.instance.client
          .from('profiles')
          .update({'last_seen_at': DateTime.now().toUtc().toIso8601String()})
          .eq('id', userId);
      final key = deviceKey;
      if (key != null) {
        await Supabase.instance.client
            .from('user_devices')
            .update({
              'last_active_at': DateTime.now().toUtc().toIso8601String(),
            })
            .eq('user_id', userId)
            .eq('device_key', key);
      }
    } catch (_) {
      // নেটওয়ার্ক না থাকলে পরের মিনিটে আবার চেষ্টা হবে।
    }
  }

  Future<void> _registerDevice(String userId) async {
    try {
      var key = await _storage.read(key: _deviceKeyStorageKey);
      if (key == null || key.isEmpty) {
        final random = Random.secure();
        key =
            '${DateTime.now().millisecondsSinceEpoch}-'
            '${random.nextInt(1 << 32)}-${random.nextInt(1 << 32)}';
        await _storage.write(key: _deviceKeyStorageKey, value: key);
      }
      deviceKey = key;
      var deviceName = 'Android';
      try {
        final name = await const MethodChannel('sbd/share')
            .invokeMethod<String>('getDeviceName');
        if (name != null && name.trim().isNotEmpty) deviceName = name.trim();
      } catch (_) {}
      // লগইন সতর্কবার্তা (v1.17.0): ডিভাইস নথিভুক্ত করার আগেই
      // সার্ভার যাচাই করে নতুন ডিভাইস কিনা; নতুন হলে সার্ভারই
      // নথিভুক্ত করে ও ইমেইল সতর্কবার্তা পাঠায়/সারিতে রাখে।
      try {
        await Supabase.instance.client.functions.invoke(
          'login-alert',
          body: {
            'device_key': key,
            'device_name': deviceName,
            'platform': 'android',
          },
        );
      } catch (_) {
        // ফাংশন ব্যর্থ হলেও নিচের নথি চলবে, অ্যাপ আটকাবে না।
      }
      await Supabase.instance.client.from('user_devices').upsert({
        'user_id': userId,
        'device_key': key,
        'device_name': deviceName,
        'platform': 'android',
        'last_active_at': DateTime.now().toUtc().toIso8601String(),
      }, onConflict: 'user_id,device_key');
    } catch (_) {
      // ডিভাইস নথি ব্যর্থ হলেও অ্যাপ চলবে।
    }
  }
}

/// "অনলাইন" / "শেষ দেখা ..." লেখা; গোপনীয়তায় লুকানো হলে null।
String? presenceLabel(Object? lastSeenRaw) {
  if (lastSeenRaw == null) return null;
  final lastSeen = DateTime.tryParse(lastSeenRaw.toString())?.toLocal();
  if (lastSeen == null) return null;
  final diff = DateTime.now().difference(lastSeen);
  if (diff.inMinutes < 2) return L.s('অনলাইন');
  final String ago;
  if (diff.inMinutes < 60) {
    ago = L.f('{0} মিনিট আগে', [bengaliDigits('${diff.inMinutes}')]);
  } else if (diff.inHours < 24) {
    ago = L.f('{0} ঘণ্টা আগে', [bengaliDigits('${diff.inHours}')]);
  } else {
    ago = formatChatListTime(lastSeen);
  }
  return L.f('শেষ দেখা {0}', [ago]);
}
