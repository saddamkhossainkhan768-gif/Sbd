import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../id_link.dart';

import '../language_service.dart';
import '../update_check.dart';

import 'call_history_screen.dart';
import 'chat_list_screen.dart';
import 'contacts_screen.dart';
import 'ebook_screen.dart';
import 'me_screen.dart';
import 'settings_screen.dart';

/// হোম পর্দা (imo ধাঁচে, v1.15.0): নিচে চারটি ট্যাব —
/// চ্যাট, কল, পরিচিত ও আমি।
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tabIndex = 0;
  final _chatListKey = GlobalKey<ChatListScreenState>();
  final _callHistoryKey = GlobalKey<CallHistoryScreenState>();
  final _contactsKey = GlobalKey<ContactsScreenState>();
  final _meKey = GlobalKey<MeScreenState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) checkForUpdate(context);
    });
  }

  static List<String> get _titles => [
    'SBD',
    L.s('কল'),
    L.s('পরিচিত'),
    L.s('আমি'),
  ];

  void _selectTab(int index) {
    setState(() => _tabIndex = index);
    // ট্যাবে ফিরলেই তালিকা হালনাগাদ করা হয়।
    switch (index) {
      case 0:
        _chatListKey.currentState?.refresh();
      case 1:
        _callHistoryKey.currentState?.refresh();
      case 2:
        _contactsKey.currentState?.refresh();
      case 3:
        _meKey.currentState?.refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_titles[_tabIndex]),
        actions: _tabIndex == 0
            ? [
                IconButton(
                  icon: const Icon(Icons.photo_camera_outlined),
                  tooltip: L.s('ক্যামেরা'),
                  onPressed: () =>
                      _chatListKey.currentState?.openCamera(),
                ),
                PopupMenuButton<String>(
                  onSelected: (value) async {
                    switch (value) {
                      case 'new_group':
                        await _chatListKey.currentState?.createGroup();
                      case 'ebook':
                        await Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const EbookScreen(),
                          ),
                        );
                      case 'settings':
                        await Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const SettingsScreen(),
                          ),
                        );
                      case 'id_link':
                        final me =
                            Supabase.instance.client.auth.currentUser;
                        if (me == null || !context.mounted) return;
                        final row = await Supabase.instance.client
                            .from('profiles')
                            .select('username')
                            .eq('id', me.id)
                            .maybeSingle();
                        if (!context.mounted) return;
                        await showMyIdLink(
                          context,
                          row?['username'] as String? ?? '',
                        );
                    }
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'new_group',
                      child: Text(L.s('নতুন গ্রুপ')),
                    ),
                    PopupMenuItem(
                      value: 'ebook',
                      child: Text(L.s('ই-বুক / E-Book')),
                    ),
                    PopupMenuItem(
                      value: 'settings',
                      child: Text(L.s('সেটিংস')),
                    ),
                    PopupMenuItem(
                      value: 'id_link',
                      child: Text(L.s('আমার আইডি লিংক')),
                    ),
                  ],
                ),
              ]
            : null,
      ),
      body: IndexedStack(
        index: _tabIndex,
        children: [
          ChatListScreen(key: _chatListKey),
          CallHistoryScreen(key: _callHistoryKey),
          ContactsScreen(
            key: _contactsKey,
            onOpenCallHistory: () => _selectTab(1),
          ),
          MeScreen(key: _meKey),
        ],
      ),
      bottomNavigationBar: SbdBottomBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: _selectTab,
      ),
    );
  }
}

/// নিচের ট্যাব বার (v1.16.1): Material NavigationBar-এর বদলে নিজে বানানো,
/// যাতে কোনো ফোনে আইকন/লেখা অদৃশ্য না হয় — রঙ ও মাপ এখানে স্পষ্ট করে দেওয়া।
class SbdBottomBar extends StatelessWidget {
  const SbdBottomBar({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tabs = <(IconData, IconData, String)>[
      (Icons.chat_bubble_outline, Icons.chat_bubble, L.s('চ্যাট')),
      (Icons.call_outlined, Icons.call, L.s('কল')),
      (Icons.people_outline, Icons.people, L.s('পরিচিত')),
      (Icons.person_outline, Icons.person, L.s('আমি')),
    ];
    return Material(
      color: scheme.surface,
      elevation: 8,
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 64,
          child: Row(
            children: [
              for (var i = 0; i < tabs.length; i++)
                Expanded(
                  child: InkWell(
                    onTap: () => onDestinationSelected(i),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: i == selectedIndex
                                ? scheme.secondaryContainer
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Icon(
                            i == selectedIndex ? tabs[i].$2 : tabs[i].$1,
                            size: 24,
                            color: i == selectedIndex
                                ? scheme.onSecondaryContainer
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          tabs[i].$3,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: i == selectedIndex
                                ? FontWeight.bold
                                : FontWeight.normal,
                            color: i == selectedIndex
                                ? scheme.onSurface
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
