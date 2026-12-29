import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth_errors.dart';
import 'language_service.dart';
import 'presence.dart';
import 'profiles.dart';
import 'update_check.dart';
import 'screens/chat_screen.dart';
import 'widgets/user_avatar.dart';

/// নিজের আইডি লিংক (v1.16.0): sbd://user/username
/// লিংক/QR অন্যকে দিলে তিনি খুঁজে কন্টাকে যোগ করতে পারেন।
String idLinkFor(String username) => 'sbd://user/$username';

/// ফলব্যাক ডাউনলোড লিংক (v1.25.0): সবসময় সর্বশেষ Release-এর পেজ।
/// শেয়ারের সময় GitHub API থেকে সর্বশেষ APK-র সরাসরি লিংক আনা হয়,
/// নেট না থাকলে/ব্যর্থ হলে এই লিংক যায় — পুরোনো ভার্সন আর নয়।
const sbdDownloadUrl =
    'https://github.com/saddamkhossainkhan768-gif/Sbd/releases/latest';

const _latestReleaseApiUrl =
    'https://api.github.com/repos/saddamkhossainkhan768-gif/Sbd/releases/latest';

/// Release JSON থেকে APK লিংক; না পেলে ফলব্যাক।
String downloadUrlFromReleaseJson(String body) {
  try {
    final release = jsonDecode(body);
    if (release is Map<String, dynamic>) {
      return apkUrlFromRelease(release) ?? sbdDownloadUrl;
    }
  } catch (_) {}
  return sbdDownloadUrl;
}

/// শেয়ারের জন্য সর্বশেষ APK-র সরাসরি লিংক; ব্যর্থ হলে ফলব্যাক।
Future<String> latestSbdDownloadUrl({
  Future<String?> Function()? fetchBody,
}) async {
  try {
    final body = fetchBody != null
        ? await fetchBody()
        : await _fetchLatestReleaseBody();
    if (body == null || body.isEmpty) return sbdDownloadUrl;
    return downloadUrlFromReleaseJson(body);
  } catch (_) {
    return sbdDownloadUrl;
  }
}

Future<String?> _fetchLatestReleaseBody() async {
  final response = await http
      .get(
        Uri.parse(_latestReleaseApiUrl),
        headers: {'Accept': 'application/vnd.github+json'},
      )
      .timeout(const Duration(seconds: 5));
  return response.statusCode == 200 ? response.body : null;
}

/// লিংক থেকে আসা username, লগইন না থাকলে লগইনের পর দেখানো হয়।
final pendingIdUsername = ValueNotifier<String?>(null);

/// লেখা থেকে username বের করে: sbd://user/name, @name বা শুধু
/// লিংক আকার হলেই; নইলে null (সাধারণ খোঁজা চলবে)।
String? parseIdLink(String text) {
  final trimmed = text.trim();
  final linkMatch = RegExp(
    r'^sbd://user/([A-Za-z0-9_]{3,30})/?$',
    caseSensitive: false,
  ).firstMatch(trimmed);
  if (linkMatch != null) return linkMatch.group(1);
  final atMatch = RegExp(r'^@([A-Za-z0-9_]{3,30})$').firstMatch(trimmed);
  if (atMatch != null) return atMatch.group(1);
  return null;
}

/// username দিয়ে প্রোফাইল খোঁজে (গোপনীয়তা মেনে), না পেলে null।
Future<Map<String, dynamic>?> findProfileByUsername(String username) async {
  final rows = await Supabase.instance.client
      .from('profiles')
      .select('id')
      .ilike('username', username)
      .limit(1);
  if (rows.isEmpty) return null;
  final profiles = await fetchProfilesByIds([rows.first['id'] as String]);
  return profiles.isEmpty ? null : profiles.first;
}

/// "আমার আইডি লিংক" ডায়ালগ: লিংক, QR, কপি ও শেয়ার বাটন।
Future<void> showMyIdLink(BuildContext context, String username) async {
  final link = idLinkFor(username);
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(L.s('আমার আইডি লিংক')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            color: Colors.white,
            child: QrImageView(data: link, size: 180),
          ),
          const SizedBox(height: 16),
          SelectableText(
            link,
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Text(
            L.s(
              'এই লিংক বা QR কোড অন্যকে দিলে তিনি আপনাকে খুঁজে কন্টাকে যোগ করতে পারবেন।',
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(L.s('বন্ধ করুন')),
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.copy_outlined),
          label: Text(L.s('লিংক কপি করুন')),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: link));
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(L.s('লিংক কপি করা হয়েছে।'))),
              );
            }
          },
        ),
        FilledButton.icon(
          icon: const Icon(Icons.share_outlined),
          label: Text(L.s('SBD শেয়ার করুন')),
          onPressed: () async {
            final downloadUrl = await latestSbdDownloadUrl();
            final text =
                '${L.f('SBD-তে আমার আইডি: {0} — লিংকে চাপ দিলে আমাকে কন্টাকে যোগ করতে পারবেন।', [link])}'
                '\n\n${L.f('অ্যাপ ডাউনলোড: {0}', [downloadUrl])}';
            try {
              await const MethodChannel('sbd/share')
                  .invokeMethod('shareText', {'text': text});
            } catch (_) {
              await Clipboard.setData(ClipboardData(text: text));
            }
          },
        ),
      ],
    ),
  );
}

/// লিংক থেকে আসা ব্যবহারকারীর কার্ড: কন্টাকে যোগ / মেসেজ বাটন।
Future<void> showUserCard(BuildContext context, String username) async {
  Map<String, dynamic>? person;
  try {
    person = await findProfileByUsername(username);
  } catch (_) {}
  if (!context.mounted) return;
  if (person == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(L.s('এই আইডিতে কোনো অ্যাকাউন্ট পাওয়া যায়নি।'))),
    );
    return;
  }
  final profile = person;
  final me = Supabase.instance.client.auth.currentUser;
  final isSelf = me != null && profile['id'] == me.id;
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          UserAvatar(
            displayName: profile['display_name'] as String? ?? '',
            avatarUrl: profile['avatar_url'] as String?,
            radius: 36,
          ),
          const SizedBox(height: 12),
          Text(
            profile['display_name'] as String? ?? '',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          Text('@${profile['username'] ?? ''}'),
          if (presenceLabel(profile['last_seen_at']) != null)
            Text(presenceLabel(profile['last_seen_at'])!),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(L.s('বন্ধ করুন')),
        ),
        if (!isSelf) ...[
          OutlinedButton(
            onPressed: () async {
              try {
                await Supabase.instance.client.from('contacts').upsert({
                  'owner_id': me!.id,
                  'contact_id': profile['id'],
                });
                if (context.mounted) {
                  Navigator.pop(context);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        L.f('{0} কন্টাকে যোগ করা হয়েছে।', [
                          profile['display_name'],
                        ]),
                      ),
                    ),
                  );
                }
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(SnackBar(content: Text(bengaliAuthError(e))));
                }
              }
            },
            child: Text(L.s('কন্টাকে যোগ করুন')),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.pop(context);
              await openChatWith(context, profile);
            },
            child: Text(L.s('মেসেজ করুন')),
          ),
        ],
      ],
    ),
  );
}

/// ১:১ চ্যাট খোলে (থাকলে সেটাই, না থাকলে তৈরি করে)।
Future<void> openChatWith(
  BuildContext context,
  Map<String, dynamic> person,
) async {
  final client = Supabase.instance.client;
  final me = client.auth.currentUser;
  if (me == null) return;
  final otherId = person['id'] as String;
  Future<Map<String, dynamic>?> find() => client
      .from('conversations')
      .select('id')
      .or(
        'and(user_one.eq.${me.id},user_two.eq.$otherId),'
        'and(user_one.eq.$otherId,user_two.eq.${me.id})',
      )
      .maybeSingle();
  try {
    var row = await find();
    if (row == null) {
      try {
        row = await client
            .from('conversations')
            .insert({'user_one': me.id, 'user_two': otherId})
            .select('id')
            .single();
      } on PostgrestException catch (e) {
        if (e.code == '23505') row = await find();
        if (row == null) rethrow;
      }
    }
    if (!context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ChatScreen(
          conversationId: row!['id'] as String,
          otherDisplayName: person['display_name'] as String? ?? '',
          otherUsername: person['username'] as String? ?? '',
          otherAvatarUrl: person['avatar_url'] as String?,
          otherUserId: otherId,
        ),
      ),
    );
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(bengaliAuthError(e))));
    }
  }
}
