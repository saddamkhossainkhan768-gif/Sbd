import 'dart:async';

import 'language_service.dart';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// অ্যাপ বন্ধ/পেছনে থাকা অবস্থায় মেসেজ এলে এই হ্যান্ডলার চলে।
/// নোটিফিকেশন দেখানোর কাজটা Android নিজেই করে (notification payload),
/// তাই এখানে শুধু Firebase চালু করে রাখা হয়।
@pragma('vm:entry-point')
Future<void> firebaseBackgroundHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp();
  } catch (_) {
    // Firebase না চললেও অ্যাপের বাকি কাজ থামবে না।
  }
}

/// পুশ নোটিফিকেশন (রোডম্যাপ ধাপ খ): অনুমতি নেওয়া, FCM টোকেন
/// Supabase-এর ব্যক্তিগত user_tokens টেবিলে রাখা (profiles-এ নয়,
/// যাতে অন্য ব্যবহারকারী টোকেন দেখতে না পারে)। সব ধাপই ব্যর্থ হলে
/// নীরবে এড়িয়ে যায়, যাতে চ্যাট কখনো আটকে না যায়।
class NotificationService {
  NotificationService._();

  static bool _firebaseReady = false;
  static bool _listenersReady = false;

  // v1.13.0 সেটিংস: অ্যাপ খোলা অবস্থার নোটিফিকেশনে শব্দ/ভাইব্রেশন।
  // user_settings থেকে পড়ে ক্যাশে রাখা হয়; সেটিংস বদলালে
  // refreshSettings() ডাকা হয়।
  static bool _sound = true;
  static bool _vibration = true;

  static Future<void> refreshSettings() async {
    final me = Supabase.instance.client.auth.currentUser;
    if (me == null) return;
    try {
      final row = await Supabase.instance.client
          .from('user_settings')
          .select('notify_sound, notify_vibration')
          .eq('user_id', me.id)
          .maybeSingle();
      _sound = row?['notify_sound'] as bool? ?? true;
      _vibration = row?['notify_vibration'] as bool? ?? true;
    } catch (_) {
      // সেটিংস না এলে ডিফল্ট (দুটোই চালু) থাকে।
    }
  }

  static final FlutterLocalNotificationsPlugin _local =
      FlutterLocalNotificationsPlugin();

  /// main() থেকে একবার ডাকা হয়। ব্যর্থ হলে অ্যাপ স্বাভাবিকভাবে খোলে।
  static Future<void> initialize() async {
    try {
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(firebaseBackgroundHandler);
      _firebaseReady = true;
    } catch (_) {
      _firebaseReady = false;
      return;
    }
    try {
      await _local.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        ),
      );
      // কলের নোটিফিকেশন চ্যানেল (send-call-push এটা ব্যবহার করে)।
      // চ্যানেল আগে থেকে না থাকলে Android নোটিফিকেশন দেখায় না।
      await _local
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.createNotificationChannel(
            AndroidNotificationChannel(
              'sbd_calls',
              L.s('কল'),
              description: L.s('ইনকামিং ভয়েস কলের নোটিফিকেশন'),
              importance: Importance.max,
            ),
          );
    } catch (_) {
      // লোকাল নোটিফিকেশন না চললেও পেছনের নোটিফিকেশন আসবে।
    }
    if (!_listenersReady) {
      _listenersReady = true;
      // অ্যাপ খোলা থাকলে আসা মেসেজ লোকাল নোটিফিকেশনে দেখায়।
      FirebaseMessaging.onMessage.listen(_showForeground);
      // ignore: deprecated_member_use — সার্ভার থেকে পাঠানো হবে FCM টোকেনেই
      FirebaseMessaging.instance.onTokenRefresh.listen((token) {
        unawaited(_saveToken(token));
      });
    }
  }

  // অ্যাপ খোলা থাকলে FCM নিজে নোটিফিকেশন দেখায় না, তাই
  // লোকাল নোটিফিকেশন দিয়ে দেখানো হয়।
  static Future<void> _showForeground(RemoteMessage message) async {
    // ইনকামিং কলে CallService সরাসরি কলের পর্দা খোলে,
    // আলাদা নোটিফিকেশন দেখানোর দরকার নেই।
    if (message.data['type'] == 'incoming_call') return;
    final notification = message.notification;
    if (notification == null) return;
    try {
      await _local.show(
        id: message.hashCode,
        title: notification.title ?? 'SBD',
        body: notification.body ?? '',
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            'sbd_messages',
            L.s('মেসেজ'),
            channelDescription: L.s('নতুন মেসেজের নোটিফিকেশন'),
            importance: Importance.high,
            priority: Priority.high,
            playSound: _sound,
            enableVibration: _vibration,
          ),
        ),
      );
    } catch (_) {
      // দেখাতে না পারলেও চ্যাটে মেসেজ থাকবে।
    }
  }

  /// লগআউটের আগে ডাকা হয়: এই ফোনে আর নোটিফিকেশন যাবে না।
  static Future<void> clearForCurrentUser() async {
    final me = Supabase.instance.client.auth.currentUser;
    if (me == null) return;
    try {
      await Supabase.instance.client
          .from('user_tokens')
          .delete()
          .eq('user_id', me.id);
    } catch (_) {
      // ব্যর্থ হলেও লগআউট আটকাবে না।
    }
  }

  /// লগইনের পর ডাকা হয়: অনুমতি চায়, টোকেন নিয়ে user_tokens-এ রাখে।
  /// অনুমতি না দিলে বা টোকেন না এলে চুপচাপ ফিরে যায়।
  static Future<void> registerForCurrentUser() async {
    await refreshSettings();
    if (!_firebaseReady) return;
    try {
      final settings = await FirebaseMessaging.instance.requestPermission();
      if (settings.authorizationStatus == AuthorizationStatus.denied) {
        return;
      }
      // ignore: deprecated_member_use — সার্ভার থেকে পাঠানো হবে FCM টোকেনেই
      final token = await FirebaseMessaging.instance.getToken();
      if (token == null || token.isEmpty) return;
      await _saveToken(token);
    } catch (_) {
      // নোটিফিকেশন সেটআপ ব্যর্থ হলেও অ্যাপ চলবে।
    }
  }

  static Future<void> _saveToken(String token) async {
    final me = Supabase.instance.client.auth.currentUser;
    if (me == null) return;
    try {
      await Supabase.instance.client.from('user_tokens').upsert({
        'user_id': me.id,
        'fcm_token': token,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      });
    } catch (_) {
      // টেবিল/নেটওয়ার্ক সমস্যা হলে পরে আবার চেষ্টা হবে (পরের লগইনে)।
    }
  }
}
