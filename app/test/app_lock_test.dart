import 'package:flutter_test/flutter_test.dart';
import 'package:sbd/app_lock.dart';

void main() {
  group('অ্যাপ লক PIN', () {
    test('ঠিক PIN-এ একই হ্যাশ, ভুল PIN-এ আলাদা', () {
      final salt = AppLockService.newSalt();
      final hash = AppLockService.hashPin('1234', salt);
      expect(AppLockService.hashPin('1234', salt), hash);
      expect(AppLockService.hashPin('9999', salt), isNot(hash));
    });

    test('আলাদা salt-এ হ্যাশ আলাদা হয়', () {
      final a = AppLockService.hashPin('1234', AppLockService.newSalt());
      final b = AppLockService.hashPin('1234', AppLockService.newSalt());
      expect(a, isNot(b));
    });

    test('PIN ঠিক ৪টি সংখ্যা হতে হবে', () {
      expect(AppLockService.isValidPin('1234'), isTrue);
      expect(AppLockService.isValidPin('0000'), isTrue);
      expect(AppLockService.isValidPin('123'), isFalse);
      expect(AppLockService.isValidPin('12345'), isFalse);
      expect(AppLockService.isValidPin('abcd'), isFalse);
      expect(AppLockService.isValidPin(''), isFalse);
    });
  });
}
