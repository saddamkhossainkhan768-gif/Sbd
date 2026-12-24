import 'language_service.dart';

/// সংখ্যা বর্তমান ভাষার অঙ্কে: বাংলায় ১২৩, English/আরবিতে 123।
String bengaliDigits(String input) => L.digits(input);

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
  if (day == today.subtract(const Duration(days: 1))) return L.s('গতকাল');
  return bengaliDigits('${time.day}/${time.month}/${time.year}');
}

/// ভয়েস মেসেজ/কলের দৈর্ঘ্য: ০:০৫, ২:৩৫, ঘণ্টা পেরোলে ১:০২:০৩
/// (বাংলা অঙ্কে)।
String formatDurationBengali(Duration duration) {
  final totalSeconds = duration.inSeconds < 0 ? 0 : duration.inSeconds;
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  if (hours > 0) {
    return '${bengaliDigits('$hours')}:${_twoDigits(minutes)}:'
        '${_twoDigits(seconds)}';
  }
  return '${bengaliDigits('$minutes')}:${_twoDigits(seconds)}';
}

/// কল হিস্টোরির সময় (Messenger/imo ধাঁচে ১২ ঘণ্টা): আজ হলে
/// "আজ ৭:৩৩ PM", গতকাল হলে "গতকাল ৯:০৫ AM", নইলে তারিখসহ।
String formatCallHistoryTime(DateTime time, {DateTime? now}) {
  final reference = now ?? DateTime.now();
  final today = DateTime(reference.year, reference.month, reference.day);
  final day = DateTime(time.year, time.month, time.day);
  final hour12 = time.hour % 12 == 0 ? 12 : time.hour % 12;
  final clock =
      '${bengaliDigits('$hour12')}:${_twoDigits(time.minute)} '
      '${time.hour < 12 ? 'AM' : 'PM'}';
  if (day == today) return L.f('আজ {0}', [clock]);
  if (day == today.subtract(const Duration(days: 1))) {
    return L.f('গতকাল {0}', [clock]);
  }
  return '${bengaliDigits('${time.day}/${time.month}/${time.year}')} $clock';
}
