import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../widgets/user_avatar.dart';
import 'chat_list_screen.dart';
import 'contacts_screen.dart';
import 'profile_screen.dart';

/// হোম পর্দা: নিচে দুটি ট্যাব — চ্যাট ও পরিচিত।
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tabIndex = 0;
  final _chatListKey = GlobalKey<ChatListScreenState>();
  final _contactsKey = GlobalKey<ContactsScreenState>();
  String _myName = '';
  String? _myAvatarUrl;

  @override
  void initState() {
    super.initState();
    _loadMyProfile();
  }

  Future<void> _loadMyProfile() async {
    final me = Supabase.instance.client.auth.currentUser;
    if (me == null) return;
    try {
      final row = await Supabase.instance.client
          .from('profiles')
          .select('display_name, avatar_url')
          .eq('id', me.id)
          .maybeSingle();
      if (mounted && row != null) {
        setState(() {
          _myName = row['display_name'] as String? ?? '';
          _myAvatarUrl = row['avatar_url'] as String?;
        });
      }
    } catch (_) {
      // ছবি না এলেও অ্যাপ চলবে, প্রথম অক্ষর দেখাবে।
    }
  }

  Future<void> _openProfile() async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const ProfileScreen()));
    await _loadMyProfile();
    _chatListKey.currentState?.refresh();
    _contactsKey.currentState?.refresh();
  }

  Future<void> _logout() async {
    await Supabase.instance.client.auth.signOut();
    // AuthGate নিজে নিজে লগইন পর্দায় ফিরিয়ে নেবে।
  }

  void _selectTab(int index) {
    setState(() => _tabIndex = index);
    // ট্যাবে ফিরলেই তালিকা হালনাগাদ করা হয়।
    if (index == 0) {
      _chatListKey.currentState?.refresh();
    } else {
      _contactsKey.currentState?.refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('SBD'),
        actions: [
          IconButton(
            tooltip: 'আমার প্রোফাইল',
            onPressed: _openProfile,
            icon: UserAvatar(
              displayName: _myName,
              avatarUrl: _myAvatarUrl,
              radius: 16,
            ),
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'লগআউট',
            onPressed: _logout,
          ),
        ],
      ),
      body: IndexedStack(
        index: _tabIndex,
        children: [
          ChatListScreen(key: _chatListKey),
          ContactsScreen(key: _contactsKey),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: _selectTab,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.chat_bubble_outline),
            selectedIcon: Icon(Icons.chat_bubble),
            label: 'চ্যাট',
          ),
          NavigationDestination(
            icon: Icon(Icons.people_outline),
            selectedIcon: Icon(Icons.people),
            label: 'পরিচিত',
          ),
        ],
      ),
    );
  }
}
