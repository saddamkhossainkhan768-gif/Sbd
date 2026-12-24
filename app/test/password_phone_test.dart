import 'package:flutter_test/flutter_test.dart';
import 'package:sbd/password_rules.dart';
import 'package:sbd/phone.dart';

void main() {
  group('validatePassword', () {
    test('খালি/ছোট/সংখ্যাহীন/অক্ষরহীন বাতিল', () {
      expect(validatePassword(''), isNotNull);
      expect(validatePassword('abc123'), isNotNull);
      expect(validatePassword('abcdefgh'), isNotNull);
      expect(validatePassword('12345678'), isNotNull);
    });
    test('৮ অক্ষর + অক্ষর + সংখ্যা চলবে', () {
      expect(validatePassword('abcd1234'), isNull);
    });
  });

  group('normalizePhone', () {
    test('বাংলাদেশি আকার', () {
      expect(normalizePhone('01712-345678'), '+8801712345678');
      expect(normalizePhone('8801712345678'), '+8801712345678');
      expect(normalizePhone('+880 1712 345678'), '+8801712345678');
    });
    test('সৌদি আকার', () {
      expect(normalizePhone('0571 028 384'), '+966571028384');
      expect(normalizePhone('00966571028384'), '+966571028384');
    });
    test('ঐচ্ছিক যাচাই', () {
      expect(validateOptionalPhone(''), isNull);
      expect(validateOptionalPhone('01712345678'), isNull);
      expect(validateOptionalPhone('123'), isNotNull);
    });
  });
  group('looksLikePhoneNumber', () {
    test('নাম্বারের আকার চেনে', () {
      expect(looksLikePhoneNumber('01712345678'), isTrue);
      expect(looksLikePhoneNumber('+966 57 102 8384'), isTrue);
      expect(looksLikePhoneNumber('0571-028384'), isTrue);
    });
    test('নাম/username নাম্বার নয়', () {
      expect(looksLikePhoneNumber('saddam'), isFalse);
      expect(looksLikePhoneNumber('আবির'), isFalse);
      expect(looksLikePhoneNumber('123'), isFalse);
    });
  });
}
