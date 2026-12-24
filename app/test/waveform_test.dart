import 'package:flutter_test/flutter_test.dart';
import 'package:sbd/language_service.dart';
import 'package:sbd/widgets/voice_message.dart';

void main() {
  test('waveform: amplitude থেকে বার, encode/decode', () {
    final bars = waveformBarsFromAmplitudes([-50, -30, -10, 0, -20, -45]);
    expect(bars.length, waveformBarCount);
    expect(bars.every((b) => b >= 4 && b <= 100), isTrue);
    // জোরে অংশের বার নীরব অংশের চেয়ে বড়।
    expect(bars.reduce((a, b) => a > b ? a : b), greaterThan(60));
    final encoded = encodeWaveform(bars);
    expect(decodeWaveform(encoded), bars);
    // পুরনো মেসেজ (waveform নেই) সমান বার পায়।
    final fallback = decodeWaveform(null);
    expect(fallback.length, waveformBarCount);
    expect(fallback.toSet().length, 1);
    expect(decodeWaveform('ভুল').length, waveformBarCount);
    expect(
      waveformBarsFromAmplitudes([]).length,
      waveformBarCount,
    );
  });

  test('রিপোর্ট অ্যাডমিন লেখা ৩ ভাষায়', () {
    final service = LanguageService.instance;
    service.lang.value = AppLang.bn;
    expect(L.s('রিপোর্টসমূহ'), 'রিপোর্টসমূহ');
    service.lang.value = AppLang.en;
    expect(L.s('রিপোর্টসমূহ'), 'Reports');
    expect(L.f('{0}-এর বিরুদ্ধে রিপোর্ট', ['Abir']), 'Report against Abir');
    service.lang.value = AppLang.ar;
    expect(L.s('রিপোর্টসমূহ'), 'البلاغات');
    service.lang.value = AppLang.bn;
  });
}
