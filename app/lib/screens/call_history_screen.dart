import 'package:material_ui/material_ui.dart';

import '../language_service.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth_errors.dart';
import '../calls/call_service.dart';
import '../profiles.dart';
import '../time_format.dart';
import '../widgets/user_avatar.dart';
import 'chat_screen.dart';

/// কল হিস্টোরির একটা সারি।
class CallHistoryEntry {
  const CallHistoryEntry({
    required this.otherUserId,
    required this.otherName,
    required this.isOutgoing,
    required this.isVideo,
    required this.status,
    required this.createdAt,
    this.otherUsername = '',
    this.otherAvatarUrl,
    this.conversationId,
    this.answeredAt,
    this.endedAt,
  });

  final String otherUserId;
  final String otherName;
  final String otherUsername;
  final String? otherAvatarUrl;
  final String? conversationId;

  /// আমি কল করেছিলাম কিনা (false হলে আসা কল)।
  final bool isOutgoing;
  final bool isVideo;

  /// ringing / accepted / rejected / ended / missed
  final String status;
  final DateTime createdAt;
  final DateTime? answeredAt;
  final DateTime? endedAt;

  /// আসা কল না ধরা হলে মিসকল।
  bool get isMissed => status == 'missed' && !isOutgoing;

  /// কথা বলার দৈর্ঘ্য; ধরা না হলে বা পুরোনো কলে answered_at
  /// না থাকলে null।
  Duration? get talkDuration {
    final answered = answeredAt;
    final ended = endedAt;
    if (answered == null || ended == null) return null;
    final duration = ended.difference(answered);
    return duration.isNegative ? null : duration;
  }

  /// নামের নিচের ছোট লেখার বিবরণ অংশ (সময়ের পাশে দেখায়):
  /// মিসকল/দৈর্ঘ্য/কেটে দেওয়া ইত্যাদি। দিক তীর আইকনে বোঝা যায়।
  String get detail {
    return switch (status) {
      'missed' => isOutgoing ? L.s('কেউ ধরেননি') : L.s('মিসকল'),
      'rejected' =>
        isOutgoing ? L.s('কেটে দেওয়া হয়েছে') : L.s('আপনি কেটে দিয়েছেন'),
      'ended' =>
        talkDuration == null ? '' : formatDurationBengali(talkDuration!),
      'ringing' => L.s('বাজছে…'),
      'accepted' => L.s('কথা চলছে…'),
      _ => status,
    };
  }
}

/// হিস্টোরির একটা সারি, Messenger/imo ধাঁচে: গোল ছবি, নাম
/// (মিসকলে লাল), নামের নিচে তীর আইকন + সময় + দৈর্ঘ্য/বিবরণ,
/// ডান দিকে ভয়েস ও ভিডিও কল বাটন।
class CallHistoryTile extends StatelessWidget {
  const CallHistoryTile({
    super.key,
    required this.entry,
    this.onTap,
    this.onVoiceCall,
    this.onVideoCall,
  });

  final CallHistoryEntry entry;
  final VoidCallback? onTap;
  final VoidCallback? onVoiceCall;
  final VoidCallback? onVideoCall;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final missed = entry.isMissed;
    final directionIcon = missed
        ? Icons.call_missed
        : entry.isOutgoing
        ? Icons.call_made
        : Icons.call_received;
    final grey = theme.colorScheme.onSurfaceVariant;
    final timeText = formatCallHistoryTime(entry.createdAt.toLocal());
    final detail = entry.detail;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      leading: UserAvatar(
        displayName: entry.otherName,
        avatarUrl: entry.otherAvatarUrl,
        radius: 26,
      ),
      title: Text(
        entry.otherName,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w500,
          color: missed ? theme.colorScheme.error : null,
        ),
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Row(
          children: [
            Icon(
              directionIcon,
              size: 15,
              color: missed ? theme.colorScheme.error : grey,
            ),
            const SizedBox(width: 4),
            if (entry.isVideo) ...[
              Icon(Icons.videocam_outlined, size: 15, color: grey),
              const SizedBox(width: 4),
            ],
            Expanded(
              child: Text(
                detail.isEmpty ? timeText : '$timeText • $detail',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  color: missed ? theme.colorScheme.error : grey,
                ),
              ),
            ),
          ],
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: L.s('ভয়েস কল করুন'),
            icon: Icon(Icons.call, color: theme.colorScheme.primary),
            onPressed: onVoiceCall,
          ),
          IconButton(
            tooltip: L.s('ভিডিও কল করুন'),
            icon: Icon(Icons.videocam, color: theme.colorScheme.primary),
            onPressed: onVideoCall,
          ),
        ],
      ),
      onTap: onTap,
    );
  }
}

/// কল হিস্টোরি: আসা/যাওয়া/মিসকল, দৈর্ঘ্যসহ, নতুনটা আগে।
class CallHistoryScreen extends StatefulWidget {
  const CallHistoryScreen({super.key});

  @override
  State<CallHistoryScreen> createState() => CallHistoryScreenState();
}

class CallHistoryScreenState extends State<CallHistoryScreen> {
  List<CallHistoryEntry> _entries = [];
  bool _loading = true;
  String? _error;
  String? _openingId;

  @override
  void initState() {
    super.initState();
    // কল শেষ হলেই তালিকা হালনাগাদ হয়।
    CallService.instance.activeCall.addListener(_onCallChanged);
    refresh();
  }

  @override
  void dispose() {
    CallService.instance.activeCall.removeListener(_onCallChanged);
    super.dispose();
  }

  void _onCallChanged() {
    if (CallService.instance.activeCall.value == null) refresh();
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
      // ৬০ সেকেন্ডের বেশি পুরোনো ringing কল মিসকল ধরা হয়
      // (অ্যাপ বন্ধ থাকলে timeout চলেনি বলে ringing থেকে যেতে পারে)।
      final cutoff = DateTime.now()
          .toUtc()
          .subtract(const Duration(seconds: 60))
          .toIso8601String();
      try {
        await client
            .from('calls')
            .update({
              'status': 'missed',
              'ended_at': DateTime.now().toUtc().toIso8601String(),
            })
            .eq('status', 'ringing')
            .lt('created_at', cutoff)
            .or('caller_id.eq.${me.id},callee_id.eq.${me.id}');
      } catch (_) {
        // না হলেও তালিকা দেখানো যাবে।
      }

      final rows = await client
          .from('calls')
          .select(
            'id, caller_id, callee_id, conversation_id, status, is_video, '
            'created_at, answered_at, ended_at',
          )
          .or('caller_id.eq.${me.id},callee_id.eq.${me.id}')
          .order('created_at', ascending: false)
          .limit(100);

      final otherIds = <String>{
        for (final row in rows)
          (row['caller_id'] == me.id ? row['callee_id'] : row['caller_id'])
              as String,
      };
      final profilesById = await fetchProfilesMap(otherIds);

      final entries = <CallHistoryEntry>[];
      for (final row in rows) {
        final isOutgoing = row['caller_id'] == me.id;
        final otherId =
            (isOutgoing ? row['callee_id'] : row['caller_id']) as String;
        final profile = profilesById[otherId];
        entries.add(
          CallHistoryEntry(
            otherUserId: otherId,
            otherName: profile?['display_name'] as String? ?? L.s('অজানা'),
            otherUsername: profile?['username'] as String? ?? '',
            otherAvatarUrl: profile?['avatar_url'] as String?,
            conversationId: row['conversation_id'] as String?,
            isOutgoing: isOutgoing,
            isVideo: row['is_video'] == true,
            status: row['status'] as String? ?? 'ended',
            createdAt:
                DateTime.tryParse(row['created_at'] as String? ?? '') ??
                DateTime.fromMillisecondsSinceEpoch(0),
            answeredAt: DateTime.tryParse(row['answered_at'] as String? ?? ''),
            endedAt: DateTime.tryParse(row['ended_at'] as String? ?? ''),
          ),
        );
      }

      if (mounted) {
        setState(() {
          _entries = entries;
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

  /// সারিতে চাপ দিলে ওই জনের সঙ্গে ১:১ চ্যাট খোলে।
  Future<void> _openChat(CallHistoryEntry entry) async {
    if (_openingId != null) return;
    setState(() => _openingId = entry.otherUserId);
    try {
      final conversationId =
          entry.conversationId ??
          await _findOrCreateConversation(entry.otherUserId);
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ChatScreen(
            conversationId: conversationId,
            otherDisplayName: entry.otherName,
            otherUsername: entry.otherUsername,
            otherAvatarUrl: entry.otherAvatarUrl,
            otherUserId: entry.otherUserId,
          ),
        ),
      );
      await refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(bengaliAuthError(e))));
      }
    } finally {
      if (mounted) setState(() => _openingId = null);
    }
  }

  Future<String> _findOrCreateConversation(String otherId) async {
    final client = Supabase.instance.client;
    final me = client.auth.currentUser!.id;
    Future<Map<String, dynamic>?> find() => client
        .from('conversations')
        .select('id')
        .or(
          'and(user_one.eq.$me,user_two.eq.$otherId),'
          'and(user_one.eq.$otherId,user_two.eq.$me)',
        )
        .maybeSingle();

    final existing = await find();
    if (existing != null) return existing['id'] as String;
    try {
      final created = await client
          .from('conversations')
          .insert({'user_one': me, 'user_two': otherId})
          .select('id')
          .single();
      return created['id'] as String;
    } on PostgrestException catch (e) {
      if (e.code == '23505') {
        final raced = await find();
        if (raced != null) return raced['id'] as String;
      }
      rethrow;
    }
  }

  /// কল বাটনে চাপ দিলে একই ধরনের (ভয়েস/ভিডিও) কল আবার করা হয়।
  Future<void> _callBack(CallHistoryEntry entry, {bool? video}) async {
    try {
      await CallService.instance.startOutgoingCall(
        otherUserId: entry.otherUserId,
        otherName: entry.otherName,
        otherAvatarUrl: entry.otherAvatarUrl,
        conversationId: entry.conversationId,
        isVideo: video ?? entry.isVideo,
      );
    } on CallException catch (e) {
      if (!mounted) return;
      if (e.cameraDenied) {
        final voiceOnly = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(L.s('ক্যামেরার অনুমতি নেই')),
            content: Text(e.message),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(L.s('বাতিল')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(L.s('শুধু শব্দে কল করুন')),
              ),
            ],
          ),
        );
        if (voiceOnly == true) await _callBack(entry, video: false);
      } else {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return _messageWithRetry(_error!);
    if (_entries.isEmpty) {
      return _messageWithRetry(
        L.s('এখনো কোনো কল হয়নি।\nচ্যাট খুলে ওপরের কল বাটনে কল করুন।'),
      );
    }
    return RefreshIndicator(
      onRefresh: refresh,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: _entries.length,
        itemBuilder: (context, index) {
          final entry = _entries[index];
          return CallHistoryTile(
            entry: entry,
            onTap: () => _openChat(entry),
            onVoiceCall: () => _callBack(entry, video: false),
            onVideoCall: () => _callBack(entry, video: true),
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
