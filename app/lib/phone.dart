import 'language_service.dart';

/// ফোন নাম্বার canonical আকারে আনা (+880.../+966...)।
/// সার্ভারের normalize_phone() ফাংশনের সঙ্গে হুবহু মিলিয়ে রাখা।
String normalizePhone(String raw) {
  var d = raw.replaceAll(RegExp(r'[^0-9+]'), '');
  if (d.startsWith('00')) d = '+${d.substring(2)}';
  if (d.startsWith('+')) {
    return '+${d.substring(1).replaceAll(RegExp(r'[^0-9]'), '')}';
  }
  if (RegExp(r'^01[0-9]{9}$').hasMatch(d)) return '+880${d.substring(1)}';
  if (RegExp(r'^8801[0-9]{9}$').hasMatch(d)) return '+$d';
  if (RegExp(r'^05[0-9]{8}$').hasMatch(d)) return '+966${d.substring(1)}';
  if (RegExp(r'^9665[0-9]{8}$').hasMatch(d)) return '+$d';
  return d;
}

/// ঐচ্ছিক ফোন ক্ষেত্রের যাচাই: খালি হলে চলবে, দিলে ঠিক আকারে হতে হবে।
String? validateOptionalPhone(String? value) {
  final text = value?.trim() ?? '';
  if (text.isEmpty) return null;
  final normalized = normalizePhone(text);
  if (!RegExp(r'^\+[0-9]{10,15}$').hasMatch(normalized)) {
    return L.s('সঠিক মোবাইল নাম্বার লিখুন (যেমন: 01712345678)');
  }
  return null;
}

/// লেখাটা মোবাইল নাম্বারের মতো দেখতে কিনা (কমপক্ষে ৭ সংখ্যা)।
/// কন্টাক্ট খোঁজায় নাম্বার-খোঁজা চালু করতে ব্যবহার হয়।
bool looksLikePhoneNumber(String text) {
  final t = text.trim();
  if (!RegExp(r'^[+0-9][0-9\s-]*$').hasMatch(t)) return false;
  return t.replaceAll(RegExp(r'[^0-9]'), '').length >= 7;
}
