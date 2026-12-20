/// ইংরেজি অঙ্ক বাংলায় বদলে দেয়: 123 -> ১২৩
String bengaliDigits(String input) {
  const digits = ['০', '১', '২', '৩', '৪', '৫', '৬', '৭', '৮', '৯'];
  return input.replaceAllMapped(
    RegExp(r'[0-9]'),
    (match) => digits[int.parse(match.group(0)!)],
  );
}

String _twoDigits(int value) => bengaliDigits(value.toString().padLeft(2, '0'));

/// মেসেজের সময়: ৪:০৫ PM-এর বদলে ১৬:০৫ (২৪ ঘণ্টা)।
String formatMessageTime(DateTime time) {
  return '${_twoDigits(time.hour)}:${_twoDigits(time.minute)}';
}

/// চ্যাট তালিকার সময়: আজ হলে ঘণ্টা:মিনিট, গতকাল হলে "গতকাল", নইলে তারিখ।
String formatChatListTime(DateTime time, {DateTime? now}) {
  final reference = now ?? DateTime.now();
  final today = DateTime(reference.year, reference.month, reference.day);
  final day = DateTime(time.year, time.month, time.day);
  if (day == today) return formatMessageTime(time);
  if (day == today.subtract(const Duration(days: 1))) return 'গতকাল';
  return bengaliDigits('${time.day}/${time.month}/${time.year}');
}
