import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'language_service.dart';

/// বর্তমান সংস্করণ — pubspec.yaml-এর version-এর সঙ্গে মিলিয়ে রাখতে হবে।
const sbdCurrentVersion = '1.24.0';

const _latestReleaseUrl =
    'https://api.github.com/repos/saddamkhossainkhan768-gif/Sbd/releases/latest';

bool _checkedThisSession = false;

/// "v1.24.0" / "1.24" -> [1,24,0]; ভুল হলে null।
List<int>? parseVersion(String text) {
  final cleaned = text.trim().replaceFirst(RegExp(r'^[vV]'), '');
  final parts = cleaned.split('+').first.split('-').first.split('.');
  if (parts.isEmpty || parts.length > 3) return null;
  final nums = <int>[];
  for (final p in parts) {
    final n = int.tryParse(p);
    if (n == null) return null;
    nums.add(n);
  }
  while (nums.length < 3) {
    nums.add(0);
  }
  return nums;
}

/// latest, current-এর চেয়ে নতুন কিনা।
bool isNewerVersion(String latest, String current) {
  final a = parseVersion(latest);
  final b = parseVersion(current);
  if (a == null || b == null) return false;
  for (var i = 0; i < 3; i++) {
    if (a[i] != b[i]) return a[i] > b[i];
  }
  return false;
}

/// Release JSON থেকে APK asset-এর ডাউনলোড লিংক; না থাকলে null।
String? apkUrlFromRelease(Map<String, dynamic> release) {
  final assets = release['assets'];
  if (assets is List) {
    for (final asset in assets) {
      if (asset is Map &&
          (asset['name'] as String? ?? '').toLowerCase().endsWith('.apk')) {
        final url = asset['browser_download_url'] as String?;
        if (url != null && url.isNotEmpty) return url;
      }
    }
  }
  return null;
}

/// হোম খুললে একবার GitHub-এ নতুন সংস্করণ আছে কিনা দেখে;
/// থাকলে ডায়ালগ দেখায়। নেট না থাকলে/ভুল হলে চুপচাপ বাদ।
Future<void> checkForUpdate(BuildContext context) async {
  if (_checkedThisSession) return;
  _checkedThisSession = true;
  try {
    final response = await http
        .get(
          Uri.parse(_latestReleaseUrl),
          headers: {'Accept': 'application/vnd.github+json'},
        )
        .timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) return;
    final release = jsonDecode(response.body) as Map<String, dynamic>;
    final tag = release['tag_name'] as String? ?? '';
    if (!isNewerVersion(tag, sbdCurrentVersion)) return;
    final apkUrl = apkUrlFromRelease(release) ??
        (release['html_url'] as String? ?? '');
    if (apkUrl.isEmpty || !context.mounted) return;
    final version = tag.replaceFirst(RegExp(r'^[vV]'), '');
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(L.s('নতুন সংস্করণ এসেছে')),
        content: Text(
          L.f(
            'SBD-র নতুন সংস্করণ {0} এসেছে। ডাউনলোড করে আপডেট করুন।',
            [version],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(L.s('পরে')),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.download_outlined),
            label: Text(L.s('ডাউনলোড করুন')),
            onPressed: () async {
              Navigator.pop(context);
              await launchUrl(
                Uri.parse(apkUrl),
                mode: LaunchMode.externalApplication,
              );
            },
          ),
        ],
      ),
    );
  } catch (_) {
    // আপডেট যাচাই ব্যর্থ হলে অ্যাপের কাজে বাধা নয়।
  }
}
