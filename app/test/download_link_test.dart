import 'package:flutter_test/flutter_test.dart';
import 'package:sbd/id_link.dart';

void main() {
  test('স্থায়ী ডাউনলোড লিংক GitHub Release-এর', () {
    expect(sbdDownloadUrl, startsWith('https://github.com/'));
    expect(sbdDownloadUrl, contains('/releases/download/'));
    expect(sbdDownloadUrl, endsWith('.apk'));
  });
}
