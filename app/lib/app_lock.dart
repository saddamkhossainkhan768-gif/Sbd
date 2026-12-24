import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

/// অ্যাপ লক (v1.14.0): ফিঙ্গারপ্রিন্ট/ফেস/ফোনের PIN (local_auth)
/// অথবা অ্যাপের নিজের ৪ সংখ্যার PIN। PIN হ্যাশ করে
/// flutter_secure_storage-এ থাকে, আসল PIN কোথাও থাকে না।
class AppLockService {
  AppLockService._();
  static final AppLockService instance = AppLockService._();

  static const _enabledKey = 'app_lock_enabled';
  static const _pinKey = 'app_lock_pin_hash';

  final _storage = const FlutterSecureStorage();
  final _localAuth = LocalAuthentication();

  /// অ্যাপ লক চালু আছে কিনা।
  final ValueNotifier<bool> enabled = ValueNotifier(false);

  /// এখন লক পর্দা দেখাতে হবে কিনা।
  final ValueNotifier<bool> locked = ValueNotifier(false);

  /// বায়োমেট্রিক প্রম্পট চলছে কিনা (ফিরে এলে আবার লক ঠেকাতে)।
  bool authenticating = false;

  Future<void> init() async {
    try {
      final value = await _storage.read(key: _enabledKey);
      enabled.value = value == 'true';
    } catch (_) {
      enabled.value = false;
    }
    if (enabled.value) locked.value = true;
  }

  /// PIN-এর হ্যাশ: salt + SHA-256। পরীক্ষার জন্য আলাদা ফাংশন।
  static String hashPin(String pin, String salt) {
    return sha256.convert(utf8.encode('$salt:$pin')).toString();
  }

  static String newSalt() {
    final random = Random.secure();
    return base64UrlEncode(List<int>.generate(16, (_) => random.nextInt(256)));
  }

  static bool isValidPin(String pin) =>
      pin.length == 4 && int.tryParse(pin) != null;

  Future<void> enable(String pin) async {
    final salt = newSalt();
    await _storage.write(key: _pinKey, value: '$salt:${hashPin(pin, salt)}');
    await _storage.write(key: _enabledKey, value: 'true');
    enabled.value = true;
    locked.value = false;
  }

  Future<void> changePin(String pin) async {
    final salt = newSalt();
    await _storage.write(key: _pinKey, value: '$salt:${hashPin(pin, salt)}');
  }

  Future<void> disable() async {
    await _storage.delete(key: _enabledKey);
    await _storage.delete(key: _pinKey);
    enabled.value = false;
    locked.value = false;
  }

  Future<bool> verifyPin(String pin) async {
    try {
      final stored = await _storage.read(key: _pinKey);
      if (stored == null) return false;
      final parts = stored.split(':');
      if (parts.length != 2) return false;
      return hashPin(pin, parts[0]) == parts[1];
    } catch (_) {
      return false;
    }
  }

  /// ফোনে ফিঙ্গারপ্রিন্ট/ফেস বা ফোনের লক আছে কিনা।
  Future<bool> deviceAuthAvailable() async {
    try {
      return await _localAuth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  /// ফিঙ্গারপ্রিন্ট/ফেস, না হলে ফোনের PIN/প্যাটার্ন দিয়ে যাচাই।
  Future<bool> authenticateDevice(String reason) async {
    if (authenticating) return false;
    authenticating = true;
    try {
      return await _localAuth.authenticate(
        localizedReason: reason,
        biometricOnly: false,
        persistAcrossBackgrounding: true,
      );
    } catch (_) {
      return false;
    } finally {
      authenticating = false;
    }
  }

  void lockNow() {
    if (enabled.value && !authenticating) locked.value = true;
  }

  void unlock() => locked.value = false;
}
