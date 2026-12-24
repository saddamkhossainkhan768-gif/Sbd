import 'language_service.dart';

/// পাসওয়ার্ডের নিয়ম: কমপক্ষে ৮ অক্ষর, অন্তত একটি অক্ষর ও একটি সংখ্যা।
/// সার্ভারেও (Supabase auth config) একই নিয়ম বসানো আছে।
String? validatePassword(String? value) {
  final password = value ?? '';
  if (password.isEmpty) return L.s('পাসওয়ার্ড লিখুন');
  if (password.length < 8) {
    return L.s('পাসওয়ার্ড কমপক্ষে ৮ অক্ষরের হতে হবে');
  }
  if (!RegExp(r'[A-Za-z]').hasMatch(password)) {
    return L.s('পাসওয়ার্ডে অন্তত একটি ইংরেজি অক্ষর থাকতে হবে');
  }
  if (!RegExp(r'[0-9]').hasMatch(password)) {
    return L.s('পাসওয়ার্ডে অন্তত একটি সংখ্যা থাকতে হবে');
  }
  return null;
}

/// পাসওয়ার্ড কতটা শক্ত, বাংলায় ছোট ইঙ্গিত।
String passwordStrengthHint(String password) {
  if (password.isEmpty) {
    return L.s('কমপক্ষে ৮ অক্ষর, একটি অক্ষর ও একটি সংখ্যা দিন');
  }
  if (validatePassword(password) != null) {
    return L.s('পাসওয়ার্ড এখনো দুর্বল');
  }
  var score = 0;
  if (password.length >= 12) score++;
  if (RegExp(r'[a-z]').hasMatch(password) &&
      RegExp(r'[A-Z]').hasMatch(password)) {
    score++;
  }
  if (RegExp(r'[^A-Za-z0-9]').hasMatch(password)) score++;
  if (score >= 2) return L.s('পাসওয়ার্ড শক্তিশালী');
  if (score == 1) return L.s('পাসওয়ার্ড মোটামুটি শক্ত');
  return L.s('পাসওয়ার্ড চলবে, আরও লম্বা করলে ভালো');
}
