import 'dart:async';

import 'language_service.dart';

import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

/// Supabase-এর ইংরেজি ভুলের বার্তা বাংলায় বদলে দেয়।
/// চেনা ভুলে শুধু বাংলা বার্তা; অচেনা ভুলে বন্ধনীতে আসল
/// বার্তা/কোডও থাকে, যাতে ছবি দেখেই কারণ বোঝা যায়।
String bengaliAuthError(Object error) {
  if (error is SocketException ||
      error is TimeoutException ||
      error is HttpException) {
    return L.s('ইন্টারনেট সংযোগে সমস্যা। সংযোগ দেখে আবার চেষ্টা করুন।');
  }
  final text = error.toString().toLowerCase();
  if (text.contains('socketexception') ||
      text.contains('failed host lookup') ||
      text.contains('connection refused') ||
      text.contains('connection closed') ||
      text.contains('network is unreachable') ||
      text.contains('clientexception')) {
    return L.s('ইন্টারনেট সংযোগে সমস্যা। সংযোগ দেখে আবার চেষ্টা করুন।');
  }
  if (error is PostgrestException) {
    final message = error.message.toLowerCase();
    if (message.contains('rate_limit_messages')) {
      return L.s(
        'খুব দ্রুত অনেক মেসেজ পাঠানো হচ্ছে। একটু পরে আবার চেষ্টা করুন।',
      );
    }
    if (message.contains('rate_limit_calls')) {
      return L.s('অনেকবার কল করা হয়েছে। কিছুক্ষণ পরে আবার চেষ্টা করুন।');
    }
    if (message.contains('rate_limit_groups')) {
      return L.s('আজ অনেকগুলো গ্রুপ বানানো হয়েছে। কাল আবার চেষ্টা করুন।');
    }
    if (message.contains('blocked')) {
      return L.s('মেসেজ পাঠানো যাচ্ছে না।');
    }
    if (error.code == '23505') {
      final detail = '${error.message} ${error.details ?? ''}'.toLowerCase();
      if (detail.contains('phone')) {
        return L.s('এই মোবাইল নাম্বারটি অন্য অ্যাকাউন্টে ব্যবহার হচ্ছে।');
      }
      return L.s(
        'এই ব্যবহারকারীর নামটি ইতিমধ্যে নেওয়া হয়ে গেছে। অন্য নাম দিন।',
      );
    }
    return L.f('তথ্য সংরক্ষণে সমস্যা হয়েছে। আবার চেষ্টা করুন। ({0} {1})', [
      error.code ?? '',
      error.message,
    ]);
  }
  if (error is AuthException) {
    final message = error.message.toLowerCase();
    if (message.contains('invalid login credentials')) {
      return L.s('ইমেইল বা পাসওয়ার্ড ভুল। আবার দেখে চেষ্টা করুন।');
    }
    if (message.contains('email not confirmed')) {
      return L.s(
        'ইমেইল যাচাই করা হয়নি। ইমেইলে পাঠানো কোড দিয়ে যাচাই করুন, অথবা নতুন কোড পাঠান।',
      );
    }
    if (message.contains('token has expired') ||
        message.contains('otp expired') ||
        (message.contains('otp') && message.contains('expired'))) {
      return L.s('কোডের মেয়াদ শেষ হয়ে গেছে। নতুন কোড পাঠান।');
    }
    if (message.contains('invalid otp') ||
        message.contains('token is invalid') ||
        message.contains('invalid token')) {
      return L.s('কোডটি ঠিক নয়। ইমেইল দেখে আবার বসান।');
    }
    if (message.contains('already registered') ||
        message.contains('already exists')) {
      return L.s('এই ইমেইল দিয়ে আগেই অ্যাকাউন্ট খোলা আছে। লগইন করুন।');
    }
    if (message.contains('password') &&
        (message.contains('at least') || message.contains('weak'))) {
      return L.s(
        'পাসওয়ার্ড আরও শক্ত করুন। কমপক্ষে ৮ অক্ষর, একটি অক্ষর ও একটি সংখ্যা থাকতে হবে।',
      );
    }
    if (message.contains('invalid email') ||
        message.contains('unable to validate email')) {
      return L.s('ইমেইল ঠিকানাটি ঠিক নয়। আবার দেখে লিখুন।');
    }
    if (message.contains('rate limit') || message.contains('too many')) {
      return L.s('অনেকবার চেষ্টা করা হয়েছে। কিছুক্ষণ পরে আবার চেষ্টা করুন।');
    }
    return L.f('একটি সমস্যা হয়েছে। আবার চেষ্টা করুন। ({0} {1})', [
      error.code ?? error.statusCode ?? '',
      error.message,
    ]);
  }
  return L.f('একটি সমস্যা হয়েছে। আবার চেষ্টা করুন। ({0})', [error]);
}
