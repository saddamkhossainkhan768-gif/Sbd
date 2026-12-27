import 'package:flutter_test/flutter_test.dart';
import 'package:sbd/update_check.dart';

void main() {
  test('version compare', () {
    expect(isNewerVersion('v1.24.0', '1.23.0'), isTrue);
    expect(isNewerVersion('v1.22.0', '1.24.0'), isFalse);
    expect(isNewerVersion('v1.24.0', '1.24.0'), isFalse);
    expect(isNewerVersion('v2.0', '1.24.0'), isTrue);
    expect(isNewerVersion('bad', '1.24.0'), isFalse);
  });
  test('apk asset pick', () {
    expect(apkUrlFromRelease({'assets':[{'name':'x.zip','browser_download_url':'z'},{'name':'SBD-v1.25.0.apk','browser_download_url':'https://example.com/a.apk'}]}), 'https://example.com/a.apk');
    expect(apkUrlFromRelease({'assets':[]}), isNull);
  });
}
