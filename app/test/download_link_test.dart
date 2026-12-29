import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sbd/id_link.dart';

void main() {
  test('ফলব্যাক লিংক সবসময় সর্বশেষ Release-এর', () {
    expect(
      sbdDownloadUrl,
      'https://github.com/saddamkhossainkhan768-gif/Sbd/releases/latest',
    );
  });

  test('Release JSON থেকে সর্বশেষ APK লিংক আসে', () {
    final body = jsonEncode({
      'tag_name': 'v9.9.9',
      'assets': [
        {
          'name': 'SBD-v9.9.9.apk',
          'browser_download_url': 'https://github.com/saddamkhossainkhan768-gif/Sbd/releases/download/v9.9.9/SBD-v9.9.9.apk',
        },
      ],
    });
    expect(downloadUrlFromReleaseJson(body), endsWith('SBD-v9.9.9.apk'));
  });

  test('APK না থাকলে/ভুল JSON হলে ফলব্যাক', () {
    expect(downloadUrlFromReleaseJson('{"assets":[]}'), sbdDownloadUrl);
    expect(downloadUrlFromReleaseJson('not json'), sbdDownloadUrl);
  });

  test('API ব্যর্থ হলে ফলব্যাক, সফল হলে সরাসরি লিংক', () async {
    expect(
      await latestSbdDownloadUrl(fetchBody: () async => null),
      sbdDownloadUrl,
    );
    expect(
      await latestSbdDownloadUrl(
        fetchBody: () async => throw Exception('offline'),
      ),
      sbdDownloadUrl,
    );
    final url = await latestSbdDownloadUrl(
      fetchBody: () async => jsonEncode({
        'assets': [
          {
            'name': 'SBD-v1.25.0.apk',
            'browser_download_url': 'https://example.com/SBD-v1.25.0.apk',
          },
        ],
      }),
    );
    expect(url, 'https://example.com/SBD-v1.25.0.apk');
  });
}
