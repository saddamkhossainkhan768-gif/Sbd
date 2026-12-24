import 'package:material_ui/material_ui.dart';

import '../language_service.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth_errors.dart';
import 'chat_screen.dart';
import 'create_group_screen.dart';

/// গ্রুপসমূহ (imo ধাঁচে, v1.15.0): আমি যেসব গ্রুপে আছি তার তালিকা।
class GroupsScreen extends StatefulWidget {
  const GroupsScreen({super.key});

  @override
  State<GroupsScreen> createState() => _GroupsScreenState();
}

class _GroupsScreenState extends State<GroupsScreen> {
  List<Map<String, dynamic>> _groups = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final client = Supabase.instance.client;
    final me = client.auth.currentUser;
    if (me == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final memberships = await client
          .from('conversation_participants')
          .select('conversation_id')
          .eq('user_id', me.id);
      final ids = [
        for (final row in memberships) row['conversation_id'] as String,
      ];
      final conversations = ids.isEmpty
          ? <Map<String, dynamic>>[]
          : await client
                .from('conversations')
                .select('id, title, created_at')
                .eq('is_group', true)
                .inFilter('id', ids)
                .order('created_at', ascending: false);
      final groups = <Map<String, dynamic>>[];
      for (final group in conversations) {
        final members = await client
            .from('conversation_participants')
            .select('user_id')
            .eq('conversation_id', group['id']);
        groups.add({...group, 'member_count': members.length});
      }
      if (mounted) {
        setState(() {
          _groups = groups;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = bengaliAuthError(e);
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(L.s('গ্রুপসমূহ'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          await Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (_) => const CreateGroupScreen()));
          await _load();
        },
        icon: const Icon(Icons.group_add_outlined),
        label: Text(L.s('নতুন গ্রুপ')),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(_error!, textAlign: TextAlign.center),
              ),
            )
          : _groups.isEmpty
          ? Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  L.s(
                    'এখনো কোনো গ্রুপে যোগ দেওয়া হয়নি।\nনিচের "নতুন গ্রুপ" বাটনে গ্রুপ বানান।',
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                itemCount: _groups.length,
                itemBuilder: (context, index) {
                  final group = _groups[index];
                  final title = group['title'] as String? ?? L.s('গ্রুপ');
                  return ListTile(
                    leading: CircleAvatar(
                      backgroundColor: theme.colorScheme.primaryContainer,
                      child: Icon(
                        Icons.groups_outlined,
                        color: theme.colorScheme.onPrimaryContainer,
                      ),
                    ),
                    title: Text(title),
                    subtitle: Text(
                      L.f('{0} জন সদস্য', [group['member_count']]),
                    ),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => ChatScreen(
                          conversationId: group['id'] as String,
                          otherDisplayName: title,
                          otherUsername: '',
                          isGroup: true,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
    );
  }
}
