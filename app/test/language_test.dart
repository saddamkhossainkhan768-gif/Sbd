import 'package:flutter_test/flutter_test.dart';
import 'package:sbd/language_service.dart';
import 'package:sbd/id_link.dart';
import 'package:sbd/presence.dart';

void main() {
  test('ভাষা অনুযায়ী অনুবাদ ও সংখ্যা', () {
    final service = LanguageService.instance;
    service.lang.value = AppLang.bn;
    expect(L.s('চ্যাট'), 'চ্যাট');
    expect(L.digits('123'), '১২৩');
    service.lang.value = AppLang.en;
    expect(L.s('চ্যাট'), 'Chats');
    expect(L.digits('১২৩'), '123');
    expect(L.f('{0} জন সদস্য', [3]), '3 members');
    service.lang.value = AppLang.ar;
    expect(L.s('চ্যাট'), 'المحادثات');
    expect(L.s('অনলাইন'), 'متصل الآن');
    expect(service.isRtl, isTrue);
    service.lang.value = AppLang.bn;
  });

  test('presenceLabel: অনলাইন ও লুকানো', () {
    LanguageService.instance.lang.value = AppLang.bn;
    expect(presenceLabel(DateTime.now().toUtc().toIso8601String()), 'অনলাইন');
    expect(presenceLabel(null), isNull);
  });
  test('লগইন সতর্কবার্তা ৩ ভাষায়', () {
    final service = LanguageService.instance;
    service.lang.value = AppLang.bn;
    expect(L.s('লগইন সতর্কবার্তা'), 'লগইন সতর্কবার্তা');
    service.lang.value = AppLang.en;
    expect(L.s('লগইন সতর্কবার্তা'), 'Login alerts');
    service.lang.value = AppLang.ar;
    expect(L.s('লগইন সতর্কবার্তা'), 'تنبيهات تسجيل الدخول');
    service.lang.value = AppLang.bn;
  });
  test('আইডি লিংক parse', () {
    expect(parseIdLink('sbd://user/saddam'), 'saddam');
    expect(parseIdLink('@saddam'), 'saddam');
    expect(parseIdLink('saddam'), isNull);
    expect(idLinkFor('saddam'), 'sbd://user/saddam');
  });
}
