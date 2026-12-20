import 'dart:async';
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

/// Supabase-এর ইংরেজি ভুলের বার্তা বাংলায় বদলে দেয়।
/// চেনা ভুলে শুধু বাংলা বার্তা; অচেনা ভুলে বন্ধনীতে আসল
/// বার্তা/কোডও থাকে, যাতে ছবি দেখেই কারণ বোঝা যায়।
String bengaliAuthError(Object error) {
  if (error is SocketException ||
      error is TimeoutException ||
      error is HttpException) {
    return 'ইন্টারনেট সংযোগে সমস্যা। সংযোগ দেখে আবার চেষ্টা করুন।';
  }
  final text = error.toString().toLowerCase();
  if (text.contains('socketexception') ||
      text.contains('failed host lookup') ||
      text.contains('connection refused') ||
      text.contains('connection closed') ||
      text.contains('network is unreachable') ||
      text.contains('clientexception')) {
    return 'ইন্টারনেট সংযোগে সমস্যা। সংযোগ দেখে আবার চেষ্টা করুন।';
  }
  if (error is PostgrestException) {
    if (error.code == '23505') {
      return 'এই ব্যবহারকারীর নামটি ইতিমধ্যে নেওয়া হয়ে গেছে। অন্য নাম দিন।';
    }
    return 'তথ্য সংরক্ষণে সমস্যা হয়েছে। আবার চেষ্টা করুন। '
        '(${error.code ?? ''} ${error.message})';
  }
  if (error is AuthException) {
    final message = error.message.toLowerCase();
    if (message.contains('invalid login credentials')) {
      return 'ইমেইল বা পাসওয়ার্ড ভুল। আবার দেখে চেষ্টা করুন।';
    }
    if (message.contains('email not confirmed')) {
      return 'ইমেইল নিশ্চিত করা হয়নি। আপনার ইমেইলে পাঠানো লিংকে চাপ দিন।';
    }
    if (message.contains('already registered') ||
        message.contains('already exists')) {
      return 'এই ইমেইল দিয়ে আগেই অ্যাকাউন্ট খোলা আছে। লগইন করুন।';
    }
    if (message.contains('password') &&
        (message.contains('at least') || message.contains('weak'))) {
      return 'পাসওয়ার্ড আরও শক্ত করুন। কমপক্ষে ৬ অক্ষরের হতে হবে।';
    }
    if (message.contains('invalid email') ||
        message.contains('unable to validate email')) {
      return 'ইমেইল ঠিকানাটি ঠিক নয়। আবার দেখে লিখুন।';
    }
    if (message.contains('rate limit') || message.contains('too many')) {
      return 'অনেকবার চেষ্টা করা হয়েছে। কিছুক্ষণ পরে আবার চেষ্টা করুন।';
    }
    return 'একটি সমস্যা হয়েছে। আবার চেষ্টা করুন। '
        '(${error.code ?? error.statusCode ?? ''} ${error.message})';
  }
  return 'একটি সমস্যা হয়েছে। আবার চেষ্টা করুন। ($error)';
}
