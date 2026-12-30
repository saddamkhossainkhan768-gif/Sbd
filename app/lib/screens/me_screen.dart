import 'package:flutter/services.dart';

import '../language_service.dart';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../id_link.dart';
import '../notifications.dart';
import '../profiles.dart';
import '../widgets/user_avatar.dart';
import 'ebook_screen.dart';
import 'profile_screen.dart';
import 'settings_screen.dart';

/// "আমি" ট্যাব (imo ধাঁচে, v1.15.0): ওপরে প্রোফাইল, নিচে
/// আইকনসহ মেনুর সারি — নিরাপত্তা, সেটিংস, শেয়ার, সাহায্য।
class MeScreen extends StatefulWidget {
  const MeScreen({super.key});

  @override
  State<MeScreen> createState() => MeScreenState();
}

class MeScreenState extends State<MeScreen> {
  String _name = '';
  String _username = '';
  String? _avatarUrl;
  String? _phone;

  @override
  void initState() {
    super.initState();
    refresh();
  }

  Future<void> refresh() async {
    final me = Supabase.instance.client.auth.currentUser;
    if (me == null) return;
    try {
      final rows = await fetchProfilesByIds([me.id]);
      final phoneRow = await Supabase.instance.client
          .from('user_phones')
          .select('phone')
          .eq('user_id', me.id)
          .maybeSingle();
      if (!mounted || rows.isEmpty) return;
      setState(() {
        _name = rows.first['display_name'] as String? ?? '';
        _username = rows.first['username'] as String? ?? '';
        _avatarUrl = rows.first['avatar_url'] as String?;
        _phone = phoneRow?['phone'] as String?;
      });
    } catch (_) {
      // প্রোফাইল না এলেও পর্দা চলবে।
    }
  }

  Future<void> _open(Widget screen) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
    await refresh();
  }

  Future<void> _share() async {
    final downloadUrl = await latestSbdDownloadUrl();
    final text =
        '${L.s('SBD অ্যাপে আসুন — চ্যাট, গ্রুপ, ছবি, ভয়েস মেসেজ আর ভয়েস/ভিডিও কল, সব বাংলায়। অ্যাকাউন্ট খুলে আমাকে নাম বা মোবাইল নাম্বার দিয়ে খুঁজে কন্টাকে যোগ করুন।')}'
        '\n\n${L.f('অ্যাপ ডাউনলোড: {0}', [downloadUrl])}';
    try {
      await const MethodChannel('sbd/share')
          .invokeMethod('shareText', {'text': text});
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(L.s('আমন্ত্রণের লেখা কপি করা হয়েছে।'))),
        );
      }
    }
  }

  Future<void> _logout() async {
    await NotificationService.clearForCurrentUser();
    await Supabase.instance.client.auth.signOut();
  }

  Widget _menuRow({
    required IconData icon,
    required String title,
    String? subtitle,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: theme.colorScheme.primaryContainer,
        child: Icon(icon, color: theme.colorScheme.onPrimaryContainer),
      ),
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      children: [
        const SizedBox(height: 24),
        Center(
          child: Stack(
            children: [
              UserAvatar(displayName: _name, avatarUrl: _avatarUrl, radius: 44),
              Positioned(
                right: 0,
                bottom: 0,
                child: InkWell(
                  onTap: () => _open(const ProfileScreen()),
                  customBorder: const CircleBorder(),
                  child: CircleAvatar(
                    radius: 14,
                    backgroundColor: theme.colorScheme.primary,
                    child: Icon(
                      Icons.camera_alt,
                      size: 15,
                      color: theme.colorScheme.onPrimary,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: 12),
        Text(
          _name,
          textAlign: TextAlign.center,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        SizedBox(height: 4),
        Text(
          'SBD ID: @$_username',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        if (_phone != null && _phone!.isNotEmpty) ...[
          SizedBox(height: 2),
          Text(
            _phone!,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        SizedBox(height: 24),
        _menuRow(
          icon: Icons.person_outline,
          title: L.s('আমার প্রোফাইল'),
          subtitle: L.s('নাম, ছবি ও মোবাইল নাম্বার'),
          onTap: () => _open(ProfileScreen()),
        ),
        _menuRow(
          icon: Icons.link_outlined,
          title: L.s('আমার আইডি লিংক'),
          subtitle: idLinkFor(_username),
          onTap: () => showMyIdLink(context, _username),
        ),
        _menuRow(
          icon: Icons.shield_outlined,
          title: L.s('নিরাপত্তা ও গোপনীয়তা'),
          subtitle: L.s('অ্যাপ লক, দুই ধাপ যাচাই, ব্লক তালিকা, ছবির গোপনীয়তা'),
          onTap: () => _open(SettingsScreen()),
        ),
        _menuRow(
          icon: Icons.settings_outlined,
          title: L.s('সেটিংস'),
          subtitle: L.s('অ্যাকাউন্ট, নোটিফিকেশন, থিম'),
          onTap: () => _open(SettingsScreen()),
        ),
        _menuRow(
          icon: Icons.share_outlined,
          title: L.s('SBD শেয়ার করুন'),
          subtitle: L.s('বন্ধুদের আমন্ত্রণ পাঠান'),
          onTap: _share,
        ),
        _menuRow(
          icon: Icons.menu_book_outlined,
          title: L.s('ই-বুক / E-Book'),
          subtitle: 'ছোট দোকান ও অনলাইন ব্যবসা গাইড',
          onTap: () => _open(EbookScreen()),
        ),
        _menuRow(
          icon: Icons.help_outline,
          title: L.s('সাহায্য ও মতামত'),
          onTap: () => _open(HelpScreen()),
        ),
        Divider(height: 32),
        _menuRow(icon: Icons.logout, title: L.s('লগআউট'), onTap: _logout),
        SizedBox(height: 24),
      ],
    );
  }
}

/// সহজ বাংলায় সাহায্য পর্দা।
class HelpScreen extends StatelessWidget {
  const HelpScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final items = <(String, String)>[
      (
        L.s('কন্টাক যোগ করব কীভাবে?'),
        L.s(
          'নিচের "পরিচিত" ট্যাবে যান। "নতুন কন্টাক যোগ করুন" বাটনে নাম বা username দিয়ে, অথবা "নাম্বার দিয়ে যোগ করুন" বাটনে মোবাইল নাম্বার দিয়ে খুঁজে যোগ করুন। যাকে খুঁজছেন তার অ্যাকাউন্টে নাম্বার বসানো থাকতে হবে।',
        ),
      ),
      (
        L.s('নিজের নাম্বার বসাব কীভাবে?'),
        L.s(
          '"আমি" ট্যাব > আমার প্রোফাইল > মোবাইল নাম্বারের পাশের পেন্সিল আইকনে চাপ দিয়ে নাম্বার বসান। তাহলে অন্যরা নাম্বার দিয়ে আপনাকে খুঁজে পাবে, আর নাম্বার দিয়েও লগইন করা যাবে। নাম্বার অন্য কেউ দেখতে পায় না।',
        ),
      ),
      (
        L.s('কল আসছে না কেন?'),
        L.s(
          'দুই ফোনেই সর্বশেষ সংস্করণ বসানো আছে কিনা দেখুন, নোটিফিকেশনের অনুমতি চালু রাখুন, আর সেটিংসে কল নোটিফিকেশন বন্ধ আছে কিনা দেখুন।',
        ),
      ),
      (
        L.s('পাসওয়ার্ড ভুলে গেছি'),
        L.s(
          'লগইন পর্দায় "পাসওয়ার্ড ভুলে গেছেন?" আছে। ইমেইলে কোড পাঠানোর ব্যবস্থা চালু হলেই সেটা কাজ করবে; ততদিন পাসওয়ার্ড মনে রাখুন।',
        ),
      ),
      (
        L.s('অ্যাপ লক ও দুই ধাপ যাচাই'),
        L.s(
          'সেটিংস > নিরাপত্তা থেকে চালু করা যায়। দুই ধাপ যাচাই চালু করলে গোপন চাবি কাগজে লিখে রাখুন — হারালে লগইন আটকে যাবে।',
        ),
      ),
      (
        L.s('মতামত জানাব কীভাবে?'),
        L.s(
          'SBD এখনো পরীক্ষামূলক। কোনো সমস্যা বা নতুন কিছুর চাহিদা থাকলে যিনি অ্যাপটা দিয়েছেন তাকে জানান।',
        ),
      ),
    ];
    return Scaffold(
      appBar: AppBar(title: Text(L.s('সাহায্য ও মতামত'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          for (final (title, body) in items) ...[
            Text(
              title,
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text(body),
            const SizedBox(height: 20),
          ],
          Center(child: Text(L.s('SBD ভার্সন ১.২৯.০'))),
        ],
      ),
    );
  }
}
