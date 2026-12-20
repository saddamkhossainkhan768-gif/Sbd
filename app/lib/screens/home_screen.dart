import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'chat_list_screen.dart';
import 'contacts_screen.dart';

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
