import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth_errors.dart';
import '../time_format.dart';
import '../widgets/user_avatar.dart';
import 'chat_screen.dart';

class _ChatEntry {
  _ChatEntry({
    required this.conversationId,
    required this.displayName,
    required this.username,
    required this.sortTime,
    this.avatarUrl,
    this.lastMessage,
    this.lastMessageMine = false,
  });

  final String conversationId;
  final String displayName;
  final String username;
  final DateTime sortTime;
  final String? avatarUrl;
  final String? lastMessage;
  final bool lastMessageMine;
}

/// চ্যাটের তালিকা: কার কার সঙ্গে কথা হয়েছে, শেষ মেসেজসহ।
class ChatListScreen extends StatefulWidget {
  const ChatListScreen({super.key});

  @override
  State<ChatListScreen> createState() => ChatListScreenState();
}

class ChatListScreenState extends State<ChatListScreen> {
  List<_ChatEntry> _chats = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    refresh();
  }

  Future<void> refresh() async {
    final client = Supabase.instance.client;
    final me = client.auth.currentUser;
    if (me == null) return;
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final conversations = await client
          .from('conversations')
          .select('id, user_one, user_two, created_at')
          .or('user_one.eq.${me.id},user_two.eq.${me.id}')
          .order('created_at', ascending: false);

      final otherIds = <String>{
        for (final row in conversations)
          (row['user_one'] == me.id ? row['user_two'] : row['user_one'])
              as String,
      }.toList();

      final profilesById = <String, Map<String, dynamic>>{};
      if (otherIds.isNotEmpty) {
        final profiles = await client
            .from('profiles')
            .select('id, display_name, username, avatar_url')
            .inFilter('id', otherIds);
        for (final profile in profiles) {
          profilesById[profile['id'] as String] = profile;
        }
      }

      // সব কথোপকথনের মেসেজ একবারে এনে প্রতি কথোপকথনের শেষটা রাখা হয়।
      final lastByConversation = <String, Map<String, dynamic>>{};
      final conversationIds = [
        for (final row in conversations) row['id'] as String,
      ];
      if (conversationIds.isNotEmpty) {
        final messages = await client
            .from('messages')
            .select('conversation_id, sender_id, body, created_at')
            .inFilter('conversation_id', conversationIds)
            .order('created_at', ascending: false)
            .limit(500);
        for (final message in messages) {
          lastByConversation.putIfAbsent(
            message['conversation_id'] as String,
            () => message,
          );
        }
      }

      final entries = <_ChatEntry>[];
      for (final row in conversations) {
        final otherId =
            (row['user_one'] == me.id ? row['user_two'] : row['user_one'])
                as String;
        final profile = profilesById[otherId];
        final last = lastByConversation[row['id']];
        final lastTime = last == null
            ? null
            : DateTime.tryParse(last['created_at'] as String? ?? '');
        entries.add(
          _ChatEntry(
            conversationId: row['id'] as String,
            displayName: profile?['display_name'] as String? ?? 'অজানা',
            username: profile?['username'] as String? ?? '',
            avatarUrl: profile?['avatar_url'] as String?,
            sortTime:
                lastTime ??
                DateTime.tryParse(row['created_at'] as String? ?? '') ??
                DateTime.fromMillisecondsSinceEpoch(0),
            lastMessage: last?['body'] as String?,
            lastMessageMine: last?['sender_id'] == me.id,
          ),
        );
      }
      entries.sort((a, b) => b.sortTime.compareTo(a.sortTime));

      if (mounted) {
        setState(() {
          _chats = entries;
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

  Future<void> _openChat(_ChatEntry entry) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ChatScreen(
          conversationId: entry.conversationId,
          otherDisplayName: entry.displayName,
          otherUsername: entry.username,
          otherAvatarUrl: entry.avatarUrl,
        ),
      ),
    );
    // চ্যাট থেকে ফিরলে শেষ মেসেজ হালনাগাদ দেখাতে আবার আনা হয়।
    await refresh();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return _messageWithRetry(_error!);
    if (_chats.isEmpty) {
      return _messageWithRetry(
        'এখনো কোনো চ্যাট শুরু হয়নি।\nনিচের "পরিচিত" ট্যাব থেকে কাউকে বেছে মেসেজ পাঠান।',
      );
    }
    return RefreshIndicator(
      onRefresh: refresh,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: _chats.length,
        itemBuilder: (context, index) {
          final entry = _chats[index];
          final preview = entry.lastMessage == null
              ? 'মেসেজ পাঠিয়ে কথা শুরু করুন'
              : entry.lastMessageMine
              ? 'আপনি: ${entry.lastMessage}'
              : entry.lastMessage!;
          return ListTile(
            leading: UserAvatar(
              displayName: entry.displayName,
              avatarUrl: entry.avatarUrl,
            ),
            title: Text(entry.displayName),
            subtitle: Text(
              preview,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: Text(
              formatChatListTime(entry.sortTime.toLocal()),
              style: theme.textTheme.bodySmall,
            ),
            onTap: () => _openChat(entry),
          );
        },
      ),
    );
  }

  Widget _messageWithRetry(String message) {
    return RefreshIndicator(
      onRefresh: refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          const SizedBox(height: 120),
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(message, textAlign: TextAlign.center),
          ),
          Center(
            child: OutlinedButton.icon(
              onPressed: refresh,
              icon: const Icon(Icons.refresh),
              label: const Text('আবার চেষ্টা করুন'),
            ),
          ),
        ],
      ),
    );
  }
}
