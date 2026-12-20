import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth_errors.dart';
import '../time_format.dart';
import '../widgets/user_avatar.dart';

/// একজনের সঙ্গে চ্যাটের পর্দা। মেসেজ Realtime-এ সঙ্গে সঙ্গে আসে।
class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.conversationId,
    required this.otherDisplayName,
    required this.otherUsername,
    this.otherAvatarUrl,
  });

  final String conversationId;
  final String otherDisplayName;
  final String otherUsername;
  final String? otherAvatarUrl;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _inputController = TextEditingController();
  final _scrollController = ScrollController();
  late final Stream<List<Map<String, dynamic>>> _messagesStream;
  bool _sending = false;
  int _lastMessageCount = -1;
  bool _markingRead = false;

  @override
  void initState() {
    super.initState();
    _messagesStream = Supabase.instance.client
        .from('messages')
        .stream(primaryKey: ['id'])
        .eq('conversation_id', widget.conversationId)
        .order('created_at', ascending: true);
    _markRead();
  }

  /// অন্যের পাঠানো না-পড়া মেসেজগুলো পড়া হয়েছে বলে চিহ্নিত করা হয়।
  Future<void> _markRead() async {
    final me = Supabase.instance.client.auth.currentUser;
    if (me == null || _markingRead) return;
    _markingRead = true;
    try {
      await Supabase.instance.client
          .from('messages')
          .update({'read_at': DateTime.now().toUtc().toIso8601String()})
          .eq('conversation_id', widget.conversationId)
          .neq('sender_id', me.id)
          .isFilter('read_at', null);
    } catch (_) {
      // চিহ্ন না বসলেও চ্যাট চলবে।
    } finally {
      _markingRead = false;
    }
  }

  @override
  void dispose() {
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _send() async {
    final text = _inputController.text.trim();
    if (text.isEmpty || _sending) return;
    final me = Supabase.instance.client.auth.currentUser;
    if (me == null) return;
    setState(() => _sending = true);
    _inputController.clear();
    try {
      await Supabase.instance.client.from('messages').insert({
        'conversation_id': widget.conversationId,
        'sender_id': me.id,
        'body': text,
      });
      // মেসেজটি Realtime stream দিয়ে নিজে নিজে তালিকায় আসবে।
    } catch (e) {
      if (mounted) {
        _inputController.text = text;
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(bengaliAuthError(e))));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = Supabase.instance.client.auth.currentUser;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(
          children: [
            UserAvatar(
              displayName: widget.otherDisplayName,
              avatarUrl: widget.otherAvatarUrl,
              radius: 18,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(widget.otherDisplayName),
                  Text(
                    '@${widget.otherUsername}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: StreamBuilder<List<Map<String, dynamic>>>(
              stream: _messagesStream,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting &&
                    !snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'মেসেজ আনতে সমস্যা হয়েছে। ইন্টারনেট সংযোগ দেখে আবার চেষ্টা করুন।',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  );
                }
                final messages = snapshot.data ?? [];
                final hasUnread = messages.any(
                  (m) => m['sender_id'] != me?.id && m['read_at'] == null,
                );
                if (hasUnread) {
                  WidgetsBinding.instance.addPostFrameCallback(
                    (_) => _markRead(),
                  );
                }
                if (messages.length != _lastMessageCount) {
                  _lastMessageCount = messages.length;
                  _scrollToBottom();
                }
                if (messages.isEmpty) {
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'এখনো কোনো মেসেজ নেই।\nপ্রথম মেসেজটি পাঠান।',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  );
                }
                return ListView.builder(
                  controller: _scrollController,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 16,
                  ),
                  itemCount: messages.length,
                  itemBuilder: (context, index) {
                    final message = messages[index];
                    final createdAt = DateTime.tryParse(
                      message['created_at'] as String? ?? '',
                    )?.toLocal();
                    return MessageBubble(
                      text: message['body'] as String? ?? '',
                      isMine: message['sender_id'] == me?.id,
                      timeLabel: createdAt == null
                          ? ''
                          : formatMessageTime(createdAt),
                      isRead: message['read_at'] != null,
                    );
                  },
                );
              },
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _inputController,
                      minLines: 1,
                      maxLines: 4,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: const InputDecoration(
                        hintText: 'মেসেজ লিখুন...',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.all(Radius.circular(24)),
                        ),
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: _sending ? null : _send,
                    icon: const Icon(Icons.send),
                    tooltip: 'পাঠান',
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// একটি মেসেজের বুদবুদ। নিজের মেসেজ ডানে, অন্যেরটা বাঁয়ে।
class MessageBubble extends StatelessWidget {
  const MessageBubble({
    super.key,
    required this.text,
    required this.isMine,
    required this.timeLabel,
    this.isRead = false,
  });

  final String text;
  final bool isMine;
  final String timeLabel;

  /// নিজের মেসেজ অন্য জন পড়েছে কিনা।
  final bool isRead;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Align(
      alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.75,
        ),
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: isMine
              ? colors.primaryContainer
              : colors.surfaceContainerHighest,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(16),
            topRight: const Radius.circular(16),
            bottomLeft: Radius.circular(isMine ? 16 : 4),
            bottomRight: Radius.circular(isMine ? 4 : 16),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(text, style: theme.textTheme.bodyLarge),
            if (timeLabel.isNotEmpty || isMine) ...[
              const SizedBox(height: 4),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (timeLabel.isNotEmpty)
                    Text(
                      timeLabel,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  if (isMine) ...[
                    const SizedBox(width: 4),
                    Text(
                      isRead ? '✓✓' : '✓',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: isRead
                            ? colors.primary
                            : colors.onSurfaceVariant,
                        fontWeight: isRead ? FontWeight.bold : null,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
