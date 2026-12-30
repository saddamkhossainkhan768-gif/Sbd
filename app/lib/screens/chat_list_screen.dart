import 'package:material_ui/material_ui.dart';

import '../language_service.dart';

import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth_errors.dart';
import '../profiles.dart';
import '../time_format.dart';
import '../widgets/user_avatar.dart';
import 'chat_screen.dart';
import 'create_group_screen.dart';
import 'ebook_screen.dart';

class _ChatEntry {
  _ChatEntry({
    required this.conversationId,
    required this.displayName,
    required this.username,
    required this.sortTime,
    this.avatarUrl,
    this.lastMessage,
    this.lastMessageMine = false,
    this.lastMessageIsImage = false,
    this.lastMessageIsAudio = false,
    this.lastMessageIsEncrypted = false,
    this.isGroup = false,
    this.lastSenderName,
    this.unreadCount = 0,
    this.otherUserId,
  });

  final String conversationId;

  /// ১:১ চ্যাটে অন্য জনের নাম, গ্রুপে গ্রুপের নাম।
  final String displayName;
  final String username;
  final DateTime sortTime;
  final String? avatarUrl;
  final String? lastMessage;
  final bool lastMessageMine;
  final bool lastMessageIsImage;
  final bool lastMessageIsAudio;
  final bool lastMessageIsEncrypted;
  final bool isGroup;

  /// গ্রুপে শেষ মেসেজের প্রেরকের নাম।
  final String? lastSenderName;
  final int unreadCount;

  /// ১:১ চ্যাটে অন্য জনের user id (ভয়েস কলের জন্য)।
  final String? otherUserId;
}

/// চ্যাটের তালিকা: ১:১ ও গ্রুপ চ্যাট, শেষ মেসেজ ও না-পড়া সংখ্যাসহ।
class ChatListScreen extends StatefulWidget {
  const ChatListScreen({super.key});

  @override
  State<ChatListScreen> createState() => ChatListScreenState();
}

class ChatListScreenState extends State<ChatListScreen> {
  final _lekhaPoraKey = GlobalKey<LekhaPoraHomeSectionState>();
  List<_ChatEntry> _chats = [];
  String _search = '';
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    refresh();
  }

  Future<void> refresh() async {
    _lekhaPoraKey.currentState?.refresh();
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
      // আমি যেসব কথোপকথনের সদস্য (গ্রুপসহ), নিজের last_read_at সহ।
      final memberships = await client
          .from('conversation_participants')
          .select('conversation_id, last_read_at')
          .eq('user_id', me.id);
      final lastReadByConversation = <String, DateTime?>{
        for (final row in memberships)
          row['conversation_id'] as String: DateTime.tryParse(
            row['last_read_at'] as String? ?? '',
          ),
      };

      // পুরোনো ১:১ কথোপকথনও ধরা হয়, participants না থাকলেও।
      final legacy = await client
          .from('conversations')
          .select('id')
          .or('user_one.eq.${me.id},user_two.eq.${me.id}');
      final conversationIds = <String>{
        ...lastReadByConversation.keys,
        for (final row in legacy) row['id'] as String,
      }.toList();

      final conversations = conversationIds.isEmpty
          ? <Map<String, dynamic>>[]
          : await client
                .from('conversations')
                .select('id, user_one, user_two, is_group, title, created_at')
                .inFilter('id', conversationIds);

      // সব কথোপকথনের মেসেজ একবারে এনে শেষটা ও না-পড়া সংখ্যা রাখা হয়।
      final lastByConversation = <String, Map<String, dynamic>>{};
      final unreadByConversation = <String, int>{};
      if (conversationIds.isNotEmpty) {
        final messages = await client
            .from('messages')
            .select(
              'conversation_id, sender_id, body, image_path, audio_path, is_encrypted, created_at',
            )
            .inFilter('conversation_id', conversationIds)
            .order('created_at', ascending: false)
            .limit(500);
        for (final message in messages) {
          final conversationId = message['conversation_id'] as String;
          lastByConversation.putIfAbsent(conversationId, () => message);
          final lastRead = lastReadByConversation[conversationId];
          final createdAt = DateTime.tryParse(
            message['created_at'] as String? ?? '',
          );
          if (message['sender_id'] != me.id &&
              lastRead != null &&
              createdAt != null &&
              createdAt.isAfter(lastRead)) {
            unreadByConversation[conversationId] =
                (unreadByConversation[conversationId] ?? 0) + 1;
          }
        }
      }

      // দরকারি প্রোফাইল: ১:১-এর অন্য জন + গ্রুপের শেষ প্রেরক।
      final profileIds = <String>{};
      for (final row in conversations) {
        if (row['is_group'] != true) {
          final otherId = row['user_one'] == me.id
              ? row['user_two']
              : row['user_one'];
          if (otherId is String) profileIds.add(otherId);
        }
        final senderId = lastByConversation[row['id']]?['sender_id'];
        if (senderId is String && senderId != me.id) {
          profileIds.add(senderId);
        }
      }
      final profilesById = await fetchProfilesMap(profileIds);

      final entries = <_ChatEntry>[];
      for (final row in conversations) {
        final isGroup = row['is_group'] == true;
        final otherId = row['user_one'] == me.id
            ? row['user_two']
            : row['user_one'];
        final profile = otherId is String ? profilesById[otherId] : null;
        final last = lastByConversation[row['id']];
        final lastTime = last == null
            ? null
            : DateTime.tryParse(last['created_at'] as String? ?? '');
        final senderId = last?['sender_id'] as String?;
        entries.add(
          _ChatEntry(
            conversationId: row['id'] as String,
            displayName: isGroup
                ? (row['title'] as String? ?? L.s('গ্রুপ'))
                : (profile?['display_name'] as String? ?? L.s('অজানা')),
            username: isGroup ? '' : (profile?['username'] as String? ?? ''),
            avatarUrl: isGroup ? null : profile?['avatar_url'] as String?,
            sortTime:
                lastTime ??
                DateTime.tryParse(row['created_at'] as String? ?? '') ??
                DateTime.fromMillisecondsSinceEpoch(0),
            lastMessage: last?['body'] as String?,
            lastMessageMine: senderId == me.id,
            lastMessageIsImage: last?['image_path'] != null,
            lastMessageIsAudio: last?['audio_path'] != null,
            lastMessageIsEncrypted: last?['is_encrypted'] == true,
            isGroup: isGroup,
            lastSenderName: senderId == null || senderId == me.id
                ? null
                : profilesById[senderId]?['display_name'] as String?,
            unreadCount: unreadByConversation[row['id']] ?? 0,
            otherUserId: isGroup ? null : otherId as String?,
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
          isGroup: entry.isGroup,
          otherUserId: entry.otherUserId,
        ),
      ),
    );
    // চ্যাট থেকে ফিরলে শেষ মেসেজ হালনাগাদ দেখাতে আবার আনা হয়।
    await refresh();
  }

  List<_ChatEntry> get _filteredChats {
    final q = _search.trim().toLowerCase();
    if (q.isEmpty) return _chats;
    return _chats
        .where(
          (e) =>
              e.displayName.toLowerCase().contains(q) ||
              e.username.toLowerCase().contains(q),
        )
        .toList();
  }

  /// হোম হেডারের মেনু থেকে ডাকা হয়।
  Future<void> createGroup() => _createGroup();

  /// ক্যামেরায় ছবি তুলে চ্যাট বেছে পাঠানো (v1.17.0, WhatsApp ধাঁচে)।
  /// ক্যামেরা না থাকলে/ব্যর্থ হলে গ্যালারি খোলে।
  Future<void> openCamera() async {
    final me = Supabase.instance.client.auth.currentUser;
    if (me == null) return;
    XFile? picked;
    try {
      picked = await ImagePicker().pickImage(
        source: ImageSource.camera,
        maxWidth: 1600,
        imageQuality: 80,
      );
    } catch (_) {
      picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        imageQuality: 80,
      );
    }
    if (picked == null || !mounted) return;
    if (_chats.isEmpty) await refresh();
    if (!mounted) return;
    final entry = await showDialog<_ChatEntry>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(L.s('কাকে পাঠাবেন?')),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: _filteredChats.length,
            itemBuilder: (_, i) => ListTile(
              leading: _chats[i].isGroup
                  ? const CircleAvatar(child: Icon(Icons.groups_outlined))
                  : UserAvatar(
                      displayName: _chats[i].displayName,
                      avatarUrl: _chats[i].avatarUrl,
                    ),
              title: Text(_chats[i].displayName),
              onTap: () => Navigator.of(dialogContext).pop(_chats[i]),
            ),
          ),
        ),
      ),
    );
    if (entry == null) return;
    final storage = Supabase.instance.client.storage.from('chat-images');
    final path = '${me.id}/${DateTime.now().millisecondsSinceEpoch}.jpg';
    try {
      await storage.uploadBinary(
        path,
        await picked.readAsBytes(),
        fileOptions: const FileOptions(contentType: 'image/jpeg'),
      );
      await Supabase.instance.client.from('messages').insert({
        'conversation_id': entry.conversationId,
        'sender_id': me.id,
        'body': '',
        'image_path': path,
      });
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(L.s('ছবি পাঠানো হয়েছে'))));
      }
      await refresh();
    } catch (_) {
      try {
        await storage.remove([path]);
      } catch (_) {}
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(L.s('ছবি পাঠানো যায়নি। আবার চেষ্টা করুন।'))),
        );
      }
    }
  }

  Future<void> _createGroup() async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const CreateGroupScreen()));
    await refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _createGroup,
        icon: const Icon(Icons.group_add_outlined),
        label: Text(L.s('নতুন গ্রুপ')),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: SearchBar(
              hintText: L.s('খুঁজুন'),
              leading: const Icon(Icons.search),
              onChanged: (value) => setState(() => _search = value),
            ),
          ),
          LekhaPoraHomeSection(key: _lekhaPoraKey),
          Expanded(child: _buildBody(context)),
        ],
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    final theme = Theme.of(context);
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return _messageWithRetry(_error!);
    if (_filteredChats.isEmpty && _search.trim().isNotEmpty) {
      return Center(child: Text(L.s('কোনো চ্যাট পাওয়া যায়নি')));
    }
    if (_chats.isEmpty) {
      return _messageWithRetry(
        L.s(
          'এখনো কোনো চ্যাট শুরু হয়নি।\nনিচের "পরিচিত" ট্যাব থেকে কাউকে বেছে মেসেজ পাঠান,\nঅথবা "নতুন গ্রুপ" বাটনে গ্রুপ বানান।',
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: refresh,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 88),
        itemCount: _filteredChats.length,
        itemBuilder: (context, index) {
          final entry = _filteredChats[index];
          final lastText =
              entry.lastMessageIsEncrypted &&
                  !entry.lastMessageIsImage &&
                  !entry.lastMessageIsAudio
              ? L.s('🔒 এনক্রিপ্টেড মেসেজ')
              : entry.lastMessageIsAudio
              ? L.s('🎤 ভয়েস মেসেজ')
              : entry.lastMessageIsImage
              ? (entry.lastMessage == null || entry.lastMessage!.isEmpty
                    ? L.s('📷 ছবি')
                    : '📷 ${entry.lastMessage}')
              : entry.lastMessage;
          final preview = lastText == null
              ? L.s('মেসেজ পাঠিয়ে কথা শুরু করুন')
              : entry.lastMessageMine
              ? L.f('আপনি: {0}', [lastText])
              : entry.isGroup && entry.lastSenderName != null
              ? '${entry.lastSenderName}: $lastText'
              : lastText;
          final unread = entry.unreadCount > 0;
          return ListTile(
            leading: entry.isGroup
                ? CircleAvatar(
                    backgroundColor: theme.colorScheme.primaryContainer,
                    child: const Icon(Icons.groups_outlined),
                  )
                : UserAvatar(
                    displayName: entry.displayName,
                    avatarUrl: entry.avatarUrl,
                  ),
            title: Text(
              entry.displayName,
              style: unread
                  ? const TextStyle(fontWeight: FontWeight.bold)
                  : null,
            ),
            subtitle: Text(
              preview,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: unread
                  ? const TextStyle(fontWeight: FontWeight.bold)
                  : null,
            ),
            trailing: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  formatChatListTime(entry.sortTime.toLocal()),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: unread ? theme.colorScheme.primary : null,
                    fontWeight: unread ? FontWeight.bold : null,
                  ),
                ),
                if (unread) ...[
                  const SizedBox(height: 4),
                  Badge(
                    label: Text(
                      entry.unreadCount > 99
                          ? L.s('৯৯+')
                          : '${entry.unreadCount}',
                    ),
                  ),
                ],
              ],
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
              label: Text(L.s('আবার চেষ্টা করুন')),
            ),
          ),
        ],
      ),
    );
  }
}
