import 'dart:async';
import 'dart:convert';

import '../language_service.dart';
import '../presence.dart';
import '../profiles.dart';

import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth_errors.dart';
import '../e2ee.dart';
import '../media_cache.dart';
import '../calls/call_service.dart';
import '../time_format.dart';
import '../widgets/chat_call_entry.dart';
import '../widgets/user_avatar.dart';
import '../widgets/voice_message.dart';

/// চ্যাটের পর্দা: একজনের সঙ্গে অথবা গ্রুপে। মেসেজ Realtime-এ আসে।
class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.conversationId,
    required this.otherDisplayName,
    required this.otherUsername,
    this.otherAvatarUrl,
    this.isGroup = false,
    this.otherUserId,
  });

  final String conversationId;

  /// ১:১ চ্যাটে অন্য জনের নাম, গ্রুপে গ্রুপের নাম।
  final String otherDisplayName;
  final String otherUsername;
  final String? otherAvatarUrl;
  final bool isGroup;

  /// ১:১ চ্যাটে অন্য জনের user id (ভয়েস কলের জন্য)।
  final String? otherUserId;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _inputController = TextEditingController();
  final _scrollController = ScrollController();
  late final Stream<List<Map<String, dynamic>>> _messagesStream;
  bool _sending = false;
  bool _sendingImage = false;

  /// ভয়েস মেসেজ রেকর্ডিংয়ের অবস্থা।
  final _recorder = AudioRecorder();
  bool _recording = false;
  bool _sendingVoice = false;
  int _recordSeconds = 0;
  DateTime? _recordStartedAt;
  Timer? _recordTimer;
  String? _recordFilePath;

  /// রেকর্ডের সময়ের amplitude নমুনা (ঢেউ বারের জন্য, v1.20.0)।
  StreamSubscription<Amplitude>? _amplitudeSub;
  final List<double> _amplitudes = [];
  int _lastMessageCount = -1;
  bool _markingRead = false;

  /// গ্রুপের সদস্যদের নাম (user_id -> display_name)।
  Map<String, String> _memberNames = {};

  /// আমি অন্য জনকে ব্লক করেছি কিনা (শুধু ১:১ চ্যাটে)।
  bool _blockedByMe = false;

  /// অন্য জন আমার সংরক্ষিত কন্টাকে আছে কিনা (শুধু ১:১ চ্যাটে)।
  bool _inContacts = false;

  /// অন্য জনের অনলাইন/শেষ দেখা (গোপনীয়তায় লুকানো হলে null)।
  String? _presence;

  /// এনক্রিপশন (v1.18.0): অন্য জনের public key আছে কিনা,
  /// চাবি বদলেছে কিনা, আর খোলা মেসেজের ক্যাশ।
  bool _e2eeLoaded = false;

  /// v1.21.0: সব অংশগ্রহণকারীর id ও সবার চাবি আছে কিনা।
  List<String> _participantIds = [];
  bool _allHaveKeys = false;
  final _decryptAttempts = <String, int>{};
  bool _peerKeyChanged = false;
  String? _peerKey;
  final _decryptedCache = <String, String>{};
  final _decrypting = <String>{};

  /// ১:১ চ্যাটে দুজনের মধ্যের কলগুলো, মেসেজের সঙ্গে মিশিয়ে দেখানো হয়।
  List<ChatCallEntry> _callEntries = [];
  RealtimeChannel? _callsChannel;

  @override
  void initState() {
    super.initState();
    _messagesStream = Supabase.instance.client
        .from('messages')
        .stream(primaryKey: ['id'])
        .eq('conversation_id', widget.conversationId)
        .order('created_at', ascending: true);
    _loadMembers();
    if (!widget.isGroup && widget.otherUserId != null) {
      _loadBlockState();
      _loadContactState();
      _loadCallEntries();
      _loadPresence();
      // কল শেষ হলেই এন্ট্রিটা টাইমলাইনে আসে।
      CallService.instance.activeCall.addListener(_onCallChanged);
      // অন্য ফোনের কল/অবস্থা বদল Realtime-এ ধরা হয় (RLS-এ শুধু
      // নিজের কলই আসে)।
      _callsChannel = Supabase.instance.client
          .channel('chat-calls-${widget.conversationId}')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'calls',
            callback: (_) => _loadCallEntries(),
          )
          .subscribe();
    }
    _markRead();
  }

  void _onCallChanged() {
    if (CallService.instance.activeCall.value == null) _loadCallEntries();
  }

  /// দুজনের মধ্যের সব কল আনা হয় (conversation_id থাকুক বা না থাকুক)।
  Future<void> _loadCallEntries() async {
    final client = Supabase.instance.client;
    final me = client.auth.currentUser;
    final otherId = widget.otherUserId;
    if (me == null || otherId == null) return;
    try {
      final rows = await client
          .from('calls')
          .select(
            'id, caller_id, status, is_video, created_at, '
            'answered_at, ended_at',
          )
          .or(
            'and(caller_id.eq.${me.id},callee_id.eq.$otherId),'
            'and(caller_id.eq.$otherId,callee_id.eq.${me.id})',
          )
          .order('created_at', ascending: true)
          .limit(200);
      if (!mounted) return;
      setState(() {
        _callEntries = [
          for (final row in rows)
            ChatCallEntry(
              id: row['id'] as String,
              isOutgoing: row['caller_id'] == me.id,
              isVideo: row['is_video'] == true,
              status: row['status'] as String? ?? 'ended',
              createdAt:
                  DateTime.tryParse(row['created_at'] as String? ?? '') ??
                  DateTime.fromMillisecondsSinceEpoch(0),
              answeredAt: DateTime.tryParse(
                row['answered_at'] as String? ?? '',
              ),
              endedAt: DateTime.tryParse(row['ended_at'] as String? ?? ''),
            ),
        ];
      });
    } catch (_) {
      // কল এন্ট্রি না এলেও চ্যাট চলবে।
    }
  }

  /// অংশগ্রহণকারীদের আনা হয়: গ্রুপে নাম, আর সবার এনক্রিপশন
  /// চাবি আছে কিনা (v1.21.0)। ১:১-তে চাবি বদলের সতর্কবার্তাও।
  Future<void> _loadMembers() async {
    try {
      final client = Supabase.instance.client;
      final me = client.auth.currentUser;
      final participants = await client
          .from('conversation_participants')
          .select('user_id')
          .eq('conversation_id', widget.conversationId);
      var ids = [for (final row in participants) row['user_id'] as String];
      if (ids.isEmpty && me != null) {
        ids = [me.id, if (widget.otherUserId != null) widget.otherUserId!];
      }
      _participantIds = ids;
      if (widget.isGroup && ids.isNotEmpty) {
        final profiles = await client
            .from('profiles')
            .select('id, display_name')
            .inFilter('id', ids);
        if (mounted) {
          setState(() {
            _memberNames = {
              for (final profile in profiles)
                profile['id'] as String:
                    profile['display_name'] as String? ?? L.s('অজানা'),
            };
          });
        }
      }
      final allKeys = await E2eeService.instance.allHaveKeys(ids);
      var peerChanged = false;
      String? peerKey;
      if (!widget.isGroup && widget.otherUserId != null) {
        peerKey = await E2eeService.instance.peerPublicKey(
          widget.otherUserId!,
        );
        peerChanged =
            await E2eeService.instance.checkPeerKey(
              widget.otherUserId!,
              peerKey,
            ) ==
            'changed';
      }
      if (!mounted) return;
      setState(() {
        _e2eeLoaded = true;
        _allHaveKeys = allKeys;
        _peerKey = peerKey;
        _peerKeyChanged = peerChanged;
      });
    } catch (_) {
      // তথ্য না এলেও চ্যাট চলবে; পাঠানোর সময় আবার যাচাই হয়।
    }
  }

  Future<void> _loadPresence() async {
    try {
      final rows = await fetchProfilesByIds([widget.otherUserId!]);
      if (mounted && rows.isNotEmpty) {
        setState(() => _presence = presenceLabel(rows.first['last_seen_at']));
      }
    } catch (_) {}
  }

  /// এনক্রিপ্টেড মেসেজের লেখা খোলা; ক্যাশে না থাকলে পেছনে খুলে
  /// পর্দা হালনাগাদ করা হয়, ততক্ষণ তালা চিহ্ন দেখায়। v2-তে
  /// message_keys সারি আসতে দেরি হতে পারে, তাই কয়েকবার
  /// আবার চেষ্টা হয়; পুরনো v1 ও plaintext আগের মতোই।
  String _messageText(Map<String, dynamic> message) {
    if (message['is_encrypted'] != true) {
      return message['body'] as String? ?? '';
    }
    final id = message['id'] as String? ?? '';
    final cached = _decryptedCache[id];
    if (cached != null) return cached;
    final encryptedBody = message['encrypted_body'] as String?;
    final nonce = message['nonce'] as String?;
    final senderId = message['sender_id'] as String?;
    if (encryptedBody == null || nonce == null || senderId == null) {
      return L.s('🔒 এই মেসেজ পড়া যায়নি');
    }
    if (!_decrypting.contains(id)) {
      _decrypting.add(id);
      () async {
        String? clear;
        if ((message['encryption_version'] as int? ?? 1) >= 2) {
          final contentKey = await E2eeService.instance.contentKeyFor(
            id,
            senderId,
          );
          if (contentKey != null) {
            clear = await E2eeService.decryptText(
              contentKey,
              encryptedBody,
              nonce,
            );
          }
        } else if (widget.otherUserId != null) {
          clear = await E2eeService.instance.decryptFrom(
            widget.otherUserId!,
            encryptedBody,
            nonce,
          );
        }
        _decrypting.remove(id);
        if (!mounted) return;
        if (clear != null) {
          setState(() => _decryptedCache[id] = clear!);
        } else {
          final attempts = (_decryptAttempts[id] ?? 0) + 1;
          _decryptAttempts[id] = attempts;
          if (attempts < 6) {
            Timer(const Duration(seconds: 2), () {
              if (mounted) setState(() {});
            });
          } else {
            setState(
              () => _decryptedCache[id] = L.s('🔒 এই মেসেজ পড়া যায়নি'),
            );
          }
        }
      }();
    }
    return '🔒';
  }

  /// পাঠানোর আগে প্রাপকদের তালিকা ও এনক্রিপশন প্রস্তুতি।
  /// কারো চাবি না থাকলে null — মেসেজ plaintext যাবে।
  Future<PreparedEncryption?> _prepareEncryption() async {
    var ids = _participantIds;
    if (ids.isEmpty) {
      await _loadMembers();
      ids = _participantIds;
    }
    if (ids.isEmpty) return null;
    return E2eeService.instance.prepareForRecipients(ids);
  }

  /// মেসেজ বসানো ও (এনক্রিপ্টেড হলে) message_keys সারি বসানো।
  Future<void> _insertMessage(
    Map<String, dynamic> fields,
    PreparedEncryption? prepared,
  ) async {
    final row = await Supabase.instance.client
        .from('messages')
        .insert(fields)
        .select('id')
        .single();
    if (prepared != null) {
      final messageId = row['id'] as String;
      E2eeService.instance.cacheContentKey(messageId, prepared.contentKey);
      await Supabase.instance.client.from('message_keys').insert([
        for (final wrapped in prepared.wrappedRows)
          {'message_id': messageId, ...wrapped},
      ]);
    }
  }

  /// এনক্রিপ্টেড media খোলার কাজ (ছবি/ভয়েস বুদবুদের জন্য)।
  Future<List<int>?> Function(List<int>)? _mediaDecryptor(
    Map<String, dynamic> message,
  ) {
    if ((message['encryption_version'] as int? ?? 0) < 2) return null;
    final mediaNonce = message['media_nonce'] as String?;
    final id = message['id'] as String?;
    final senderId = message['sender_id'] as String?;
    if (mediaNonce == null || id == null || senderId == null) return null;
    return (bytes) async {
      final contentKey = await E2eeService.instance.contentKeyFor(
        id,
        senderId,
      );
      if (contentKey == null) return null;
      return E2eeService.decryptRawBytes(contentKey, bytes, mediaNonce);
    };
  }

  Future<void> _loadBlockState() async {
    final me = Supabase.instance.client.auth.currentUser;
    final otherId = widget.otherUserId;
    if (me == null || otherId == null) return;
    try {
      final row = await Supabase.instance.client
          .from('blocks')
          .select('blocked_id')
          .eq('blocker_id', me.id)
          .eq('blocked_id', otherId)
          .maybeSingle();
      if (mounted) setState(() => _blockedByMe = row != null);
    } catch (_) {
      // অবস্থা না এলেও চ্যাট চলবে; সার্ভারেই ব্লক কার্যকর হয়।
    }
  }

  Future<void> _loadContactState() async {
    final me = Supabase.instance.client.auth.currentUser;
    final otherId = widget.otherUserId;
    if (me == null || otherId == null) return;
    try {
      final row = await Supabase.instance.client
          .from('contacts')
          .select('contact_id')
          .eq('owner_id', me.id)
          .eq('contact_id', otherId)
          .maybeSingle();
      if (mounted) setState(() => _inContacts = row != null);
    } catch (_) {
      // অবস্থা না এলেও চ্যাট চলবে।
    }
  }

  /// কন্টাকে যোগ করা বা কন্টাক থেকে সরানো।
  Future<void> _toggleContact() async {
    final me = Supabase.instance.client.auth.currentUser;
    final otherId = widget.otherUserId;
    if (me == null || otherId == null) return;
    try {
      if (_inContacts) {
        await Supabase.instance.client
            .from('contacts')
            .delete()
            .eq('owner_id', me.id)
            .eq('contact_id', otherId);
      } else {
        await Supabase.instance.client.from('contacts').upsert({
          'owner_id': me.id,
          'contact_id': otherId,
        });
      }
      if (mounted) setState(() => _inContacts = !_inContacts);
      _showSnack(
        _inContacts
            ? L.f('{0} কন্টাকে যোগ করা হয়েছে।', [widget.otherDisplayName])
            : L.f('{0} কন্টাক থেকে সরানো হয়েছে।', [widget.otherDisplayName]),
      );
    } catch (e) {
      _showSnack(bengaliAuthError(e));
    }
  }

  /// ব্লক করা বা ব্লক তোলা, নিশ্চিতকরণসহ।
  Future<void> _toggleBlock() async {
    final me = Supabase.instance.client.auth.currentUser;
    final otherId = widget.otherUserId;
    if (me == null || otherId == null) return;
    final blocking = !_blockedByMe;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          blocking
              ? L.f('{0}-কে ব্লক করবেন?', [widget.otherDisplayName])
              : L.f('{0}-এর ব্লক তুলবেন?', [widget.otherDisplayName]),
        ),
        content: Text(
          blocking
              ? L.s(
                  'ব্লক করলে তিনি আপনাকে ১:১ মেসেজ বা কল করতে পারবেন না, আপনিও তাকে মেসেজ বা কল করতে পারবেন না। একই গ্রুপে থাকলে গ্রুপের মেসেজ দেখা যাবে। পরে যেকোনো সময় ব্লক তোলা যাবে।',
                )
              : L.s('ব্লক তুললে আবার মেসেজ ও কল করা যাবে।'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(L.s('বাতিল')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(blocking ? L.s('ব্লক করুন') : L.s('ব্লক তুলুন')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final blocks = Supabase.instance.client.from('blocks');
      if (blocking) {
        await blocks.insert({'blocker_id': me.id, 'blocked_id': otherId});
      } else {
        await blocks.delete().eq('blocker_id', me.id).eq('blocked_id', otherId);
      }
      if (mounted) {
        setState(() => _blockedByMe = blocking);
        _showSnack(
          blocking
              ? L.f('{0}-কে ব্লক করা হয়েছে।', [widget.otherDisplayName])
              : L.f('{0}-এর ব্লক তোলা হয়েছে।', [widget.otherDisplayName]),
        );
      }
    } catch (e) {
      _showSnack(bengaliAuthError(e));
    }
  }

  /// রিপোর্ট: কারণ বেছে নেওয়া, চাইলে বিস্তারিত লেখা।
  Future<void> _report() async {
    final me = Supabase.instance.client.auth.currentUser;
    final otherId = widget.otherUserId;
    if (me == null || otherId == null) return;
    final reasons = [
      L.s('স্প্যাম'),
      L.s('হয়রানি'),
      L.s('ভুয়া অ্যাকাউন্ট'),
      L.s('অন্যান্য'),
    ];
    var reason = reasons.first;
    final detailsController = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(L.f('{0}-কে রিপোর্ট করুন', [widget.otherDisplayName])),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(L.s('কারণ বেছে নিন:')),
                RadioGroup<String>(
                  groupValue: reason,
                  onChanged: (value) =>
                      setDialogState(() => reason = value ?? reason),
                  child: Column(
                    children: [
                      for (final option in reasons)
                        RadioListTile<String>(
                          value: option,
                          title: Text(option),
                          contentPadding: EdgeInsets.zero,
                        ),
                    ],
                  ),
                ),
                TextField(
                  controller: detailsController,
                  maxLines: 3,
                  decoration: InputDecoration(
                    labelText: L.s('বিস্তারিত (ঐচ্ছিক)'),
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(L.s('বাতিল')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(L.s('রিপোর্ট পাঠান')),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await Supabase.instance.client.from('reports').insert({
        'reporter_id': me.id,
        'reported_id': otherId,
        'reason': reason,
        if (detailsController.text.trim().isNotEmpty)
          'details': detailsController.text.trim(),
      });
      _showSnack(L.s('রিপোর্ট পাঠানো হয়েছে। ধন্যবাদ।'));
    } catch (e) {
      _showSnack(bengaliAuthError(e));
    }
  }

  void _showMembers() {
    final me = Supabase.instance.client.auth.currentUser;
    final names = _memberNames.entries.toList()
      ..sort((a, b) => a.value.compareTo(b.value));
    showModalBottomSheet<void>(
      context: context,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text(
                  L.f('সদস্য ({0} জন)', [names.length]),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final entry in names)
                      ListTile(
                        leading: UserAvatar(displayName: entry.value),
                        title: Text(
                          entry.key == me?.id
                              ? L.f('{0} (আপনি)', [entry.value])
                              : entry.value,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// অন্যের পাঠানো না-পড়া মেসেজগুলো পড়া হয়েছে বলে চিহ্নিত করা হয়।
  Future<void> _markRead() async {
    final me = Supabase.instance.client.auth.currentUser;
    if (me == null || _markingRead) return;
    _markingRead = true;
    try {
      final now = DateTime.now().toUtc().toIso8601String();
      // নিজের last_read_at হালনাগাদ: না-পড়া ব্যাজের জন্য (গ্রুপেও)।
      await Supabase.instance.client
          .from('conversation_participants')
          .update({'last_read_at': now})
          .eq('conversation_id', widget.conversationId)
          .eq('user_id', me.id);
      if (!widget.isGroup) {
        await Supabase.instance.client
            .from('messages')
            .update({'read_at': now})
            .eq('conversation_id', widget.conversationId)
            .neq('sender_id', me.id)
            .isFilter('read_at', null);
      }
    } catch (_) {
      // চিহ্ন না বসলেও চ্যাট চলবে।
    } finally {
      _markingRead = false;
    }
  }

  @override
  void dispose() {
    CallService.instance.activeCall.removeListener(_onCallChanged);
    final channel = _callsChannel;
    if (channel != null) {
      Supabase.instance.client.removeChannel(channel);
    }
    _recordTimer?.cancel();
    _amplitudeSub?.cancel();
    if (_recording) {
      _recorder.cancel();
    }
    _recorder.dispose();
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
      // v1.21.0: সবার চাবি থাকলে content-key দিয়ে এনক্রিপ্ট
      // (গ্রুপেও); কারো চাবি না থাকলে সাধারণ লেখা যায়।
      final prepared = await _prepareEncryption();
      (String, String)? encrypted;
      if (prepared != null) {
        encrypted = await E2eeService.encryptText(
          prepared.contentKey,
          text,
        );
      }
      await _insertMessage({
        'conversation_id': widget.conversationId,
        'sender_id': me.id,
        'body': encrypted == null ? text : '',
        if (encrypted != null) ...{
          'encrypted_body': encrypted.$1,
          'nonce': encrypted.$2,
          'is_encrypted': true,
          'encryption_version': 2,
        },
      }, prepared);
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

  /// গ্যালারি থেকে ছবি বেছে chat-images বাকেটে তুলে মেসেজ হিসেবে পাঠানো হয়।
  /// লেখার ঘরে কিছু লেখা থাকলে সেটা ছবির সঙ্গে caption হিসেবে যায়।
  Future<void> _pickAndSendImage() async {
    final me = Supabase.instance.client.auth.currentUser;
    if (me == null || _sendingImage) return;
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
      imageQuality: 80,
    );
    if (picked == null) return;
    final caption = _inputController.text.trim();
    setState(() => _sendingImage = true);
    final storage = Supabase.instance.client.storage.from('chat-images');
    final path = '${me.id}/${DateTime.now().millisecondsSinceEpoch}.jpg';
    try {
      final bytes = await picked.readAsBytes();
      // v1.21.0: সবার চাবি থাকলে ছবি ও caption দুটোই এনক্রিপ্ট
      // হয়ে ওঠে; না থাকলে আগের মতো সাধারণভাবে যায়।
      final prepared = await _prepareEncryption();
      var uploadBytes = bytes;
      (String, String)? encryptedCaption;
      String? mediaNonce;
      if (prepared != null) {
        final (cipher, nonce) = await E2eeService.encryptBytes(
          prepared.contentKey,
          bytes,
        );
        uploadBytes = base64Decode(cipher);
        mediaNonce = nonce;
        encryptedCaption = await E2eeService.encryptText(
          prepared.contentKey,
          caption,
        );
      }
      await storage.uploadBinary(
        path,
        uploadBytes,
        fileOptions: const FileOptions(contentType: 'image/jpeg'),
      );
      await MediaCache.store('chat-images', path, bytes);
      await _insertMessage({
        'conversation_id': widget.conversationId,
        'sender_id': me.id,
        'body': encryptedCaption == null ? caption : '',
        'image_path': path,
        if (encryptedCaption != null) ...{
          'encrypted_body': encryptedCaption.$1,
          'nonce': encryptedCaption.$2,
          'media_nonce': mediaNonce,
          'is_encrypted': true,
          'encryption_version': 2,
        },
      }, prepared);
      if (caption.isNotEmpty) _inputController.clear();
      // মেসেজটি Realtime stream দিয়ে নিজে নিজে তালিকায় আসবে।
    } catch (e) {
      // মেসেজ বসাতে ব্যর্থ হলে তোলা ছবিটা মুছে ফেলার চেষ্টা করা হয়।
      try {
        await storage.remove([path]);
      } catch (_) {}
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(L.s('ছবি পাঠানো যায়নি। আবার চেষ্টা করুন।'))),
        );
      }
    } finally {
      if (mounted) setState(() => _sendingImage = false);
    }
  }

  void _showSnack(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  /// ভয়েস মেসেজ রেকর্ড শুরু: মাইক বাটনে চাপ দিলে। সর্বোচ্চ ২ মিনিট,
  /// সময় শেষ হলে নিজে নিজে পাঠিয়ে দেয়।
  Future<void> _startRecording() async {
    if (_recording || _sendingVoice) return;
    // কল চলাকালে মাইক কলের দখলে থাকে, তাই রেকর্ড করা যাবে না।
    if (CallService.instance.activeCall.value != null) {
      _showSnack(L.s('কল চলাকালে ভয়েস মেসেজ রেকর্ড করা যাবে না।'));
      return;
    }
    final status = await Permission.microphone.request();
    if (!status.isGranted) {
      _showSnack(
        status.isPermanentlyDenied
            ? L.s(
                'মাইকের অনুমতি বন্ধ আছে। ফোনের Settings থেকে SBD অ্যাপে মাইকের অনুমতি চালু করুন।',
              )
            : L.s(
                'ভয়েস মেসেজের জন্য মাইকের অনুমতি দরকার। অনুমতি দিয়ে আবার চেষ্টা করুন।',
              ),
      );
      return;
    }
    try {
      final dir = await getTemporaryDirectory();
      final path =
          '${dir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          // v1.20.0: 32kbps mono — কথা পরিষ্কার থাকে, ফাইল অর্ধেক।
          bitRate: 32000,
          sampleRate: 24000,
          numChannels: 1,
          echoCancel: true,
          noiseSuppress: true,
          autoGain: true,
          // কলের অডিও সেশনের সঙ্গে যাতে সংঘর্ষ না হয়।
          androidConfig: AndroidRecordConfig(manageBluetooth: false),
        ),
        path: path,
      );
      _recordFilePath = path;
      _recordStartedAt = DateTime.now();
      if (!mounted) return;
      _amplitudes.clear();
      _amplitudeSub?.cancel();
      _amplitudeSub = _recorder
          .onAmplitudeChanged(const Duration(milliseconds: 100))
          .listen((amp) {
            _amplitudes.add(amp.current);
            if (mounted && _recording) setState(() {});
          });
      setState(() {
        _recording = true;
        _recordSeconds = 0;
      });
      _recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => _recordSeconds++);
        if (_recordSeconds >= 120) {
          _stopAndSendVoice();
        }
      });
    } catch (_) {
      _showSnack(L.s('রেকর্ড শুরু করা যায়নি। আবার চেষ্টা করুন।'));
    }
  }

  /// রেকর্ডিং বাতিল: ফাইল মুছে ফেলা হয়, কিছু পাঠানো হয় না।
  Future<void> _cancelRecording() async {
    _recordTimer?.cancel();
    _recordTimer = null;
    _amplitudeSub?.cancel();
    _amplitudeSub = null;
    try {
      await _recorder.cancel();
    } catch (_) {}
    await _deleteRecordFile();
    if (mounted) {
      setState(() {
        _recording = false;
        _recordSeconds = 0;
      });
    }
  }

  Future<void> _deleteRecordFile() async {
    final path = _recordFilePath;
    _recordFilePath = null;
    if (path == null) return;
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  /// রেকর্ড থামিয়ে voice-messages বাকেটে তুলে মেসেজ হিসেবে পাঠানো হয়।
  Future<void> _stopAndSendVoice() async {
    if (!_recording || _sendingVoice) return;
    _recordTimer?.cancel();
    _recordTimer = null;
    _amplitudeSub?.cancel();
    _amplitudeSub = null;
    final waveform = encodeWaveform(
      waveformBarsFromAmplitudes(_amplitudes),
    );
    final startedAt = _recordStartedAt;
    final durationMs = startedAt == null
        ? _recordSeconds * 1000
        : DateTime.now().difference(startedAt).inMilliseconds;
    setState(() {
      _recording = false;
      _sendingVoice = true;
    });
    String? recordedPath;
    try {
      recordedPath = await _recorder.stop();
    } catch (_) {}
    final me = Supabase.instance.client.auth.currentUser;
    if (recordedPath == null || me == null) {
      await _deleteRecordFile();
      if (mounted) setState(() => _sendingVoice = false);
      _showSnack(L.s('ভয়েস মেসেজ পাঠানো যায়নি। আবার চেষ্টা করুন।'));
      return;
    }
    if (durationMs < 800) {
      await _deleteRecordFile();
      if (mounted) setState(() => _sendingVoice = false);
      _showSnack(
        L.s('রেকর্ডিং খুব ছোট। মাইকে চাপ দিয়ে একটু বেশি সময় কথা বলুন।'),
      );
      return;
    }
    final storage = Supabase.instance.client.storage.from('voice-messages');
    final path = '${me.id}/${DateTime.now().millisecondsSinceEpoch}.m4a';
    try {
      final bytes = await File(recordedPath).readAsBytes();
      // v1.21.0: সবার চাবি থাকলে ভয়েস ফাইল এনক্রিপ্ট হয়ে ওঠে।
      final prepared = await _prepareEncryption();
      var uploadBytes = bytes;
      (String, String)? encryptedBody;
      String? mediaNonce;
      if (prepared != null) {
        final (cipher, nonce) = await E2eeService.encryptBytes(
          prepared.contentKey,
          bytes,
        );
        uploadBytes = base64Decode(cipher);
        mediaNonce = nonce;
        encryptedBody = await E2eeService.encryptText(
          prepared.contentKey,
          '',
        );
      }
      await storage.uploadBinary(
        path,
        uploadBytes,
        fileOptions: const FileOptions(contentType: 'audio/mp4'),
      );
      await MediaCache.store('voice-messages', path, bytes);
      await _insertMessage({
        'conversation_id': widget.conversationId,
        'sender_id': me.id,
        'body': '',
        'audio_path': path,
        'audio_duration_ms': durationMs,
        'audio_waveform': waveform,
        if (encryptedBody != null) ...{
          'encrypted_body': encryptedBody.$1,
          'nonce': encryptedBody.$2,
          'media_nonce': mediaNonce,
          'is_encrypted': true,
          'encryption_version': 2,
        },
      }, prepared);
      // মেসেজটি Realtime stream দিয়ে নিজে নিজে তালিকায় আসবে।
    } catch (_) {
      try {
        await storage.remove([path]);
      } catch (_) {}
      _showSnack(L.s('ভয়েস মেসেজ পাঠানো যায়নি। আবার চেষ্টা করুন।'));
    } finally {
      await _deleteRecordFile();
      if (mounted) {
        setState(() {
          _sendingVoice = false;
          _recordSeconds = 0;
        });
      }
    }
  }

  /// অন্য জনকে ভয়েস/ভিডিও কল করা হয়; কলের পর্দা main.dart খুলে দেয়।
  Future<void> _startCall({bool video = false}) async {
    try {
      await CallService.instance.startOutgoingCall(
        otherUserId: widget.otherUserId!,
        otherName: widget.otherDisplayName,
        otherAvatarUrl: widget.otherAvatarUrl,
        conversationId: widget.conversationId,
        isVideo: video,
      );
    } on CallException catch (e) {
      if (!mounted) return;
      if (e.cameraDenied) {
        // ক্যামেরা অনুমতি নেই — শুধু শব্দে কল করার প্রস্তাব।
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
        if (voiceOnly == true) await _startCall();
      } else {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = Supabase.instance.client.auth.currentUser;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        actions: [
          if (!widget.isGroup && widget.otherUserId != null) ...[
            IconButton(
              icon: const Icon(Icons.videocam_outlined),
              tooltip: L.s('ভিডিও কল'),
              onPressed: _blockedByMe ? null : () => _startCall(video: true),
            ),
            IconButton(
              icon: const Icon(Icons.call_outlined),
              tooltip: L.s('ভয়েস কল'),
              onPressed: _blockedByMe ? null : () => _startCall(),
            ),
            PopupMenuButton<String>(
              tooltip: L.s('আরও'),
              onSelected: (value) {
                if (value == 'contact') _toggleContact();
                if (value == 'block') _toggleBlock();
                if (value == 'report') _report();
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: 'contact',
                  child: Text(
                    _inContacts
                        ? L.s('কন্টাক থেকে সরান')
                        : L.s('কন্টাকে যোগ করুন'),
                  ),
                ),
                PopupMenuItem(
                  value: 'block',
                  child: Text(
                    _blockedByMe ? L.s('ব্লক তুলুন') : L.s('ব্লক করুন'),
                  ),
                ),
                PopupMenuItem(
                  value: 'report',
                  child: Text(L.s('রিপোর্ট করুন')),
                ),
              ],
            ),
          ],
        ],
        title: InkWell(
          onTap: widget.isGroup ? _showMembers : null,
          child: Row(
            children: [
              if (widget.isGroup)
                CircleAvatar(
                  radius: 18,
                  backgroundColor: Theme.of(context)
                      .colorScheme
                      .primaryContainer,
                  child: const Icon(Icons.groups_outlined, size: 20),
                )
              else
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
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            widget.otherDisplayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (_e2eeLoaded && _allHaveKeys) ...[
                          const SizedBox(width: 4),
                          Icon(
                            Icons.lock_outline,
                            size: 14,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ],
                      ],
                    ),
                    Text(
                      widget.isGroup
                          ? _memberNames.isEmpty
                                ? L.s('গ্রুপ')
                                : L.f('{0} জন সদস্য', [_memberNames.length])
                          : _presence ?? '@${widget.otherUsername}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      body: Column(
        children: [
          if (!widget.isGroup && _e2eeLoaded && _peerKeyChanged)
            MaterialBanner(
              leading: const Icon(Icons.warning_amber_outlined),
              content: Text(
                L.s(
                  'এই ব্যবহারকারীর এনক্রিপশন চাবি বদলেছে। তিনি নতুন ফোনে লগইন করে থাকতে পারেন। নিশ্চিত না হলে সাবধানে মেসেজ পাঠান।',
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () async {
                    final otherId = widget.otherUserId;
                    final key = _peerKey;
                    if (otherId != null && key != null) {
                      await E2eeService.instance.acceptPeerKey(otherId, key);
                    }
                    if (mounted) setState(() => _peerKeyChanged = false);
                  },
                  child: Text(L.s('বুঝেছি')),
                ),
              ],
            )
          else if (_e2eeLoaded && !_allHaveKeys)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(
                children: [
                  Icon(
                    Icons.lock_open_outlined,
                    size: 14,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      L.s(
                        widget.isGroup
                            ? 'এই গ্রুপ এখনো এনক্রিপ্টেড নয় — সব সদস্য নতুন সংস্করণে আপডেট করলে চালু হবে।'
                            : 'এই চ্যাট এখনো এনক্রিপ্টেড নয় — অন্য জন নতুন সংস্করণে আপডেট করলে চালু হবে।',
                      ),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: StreamBuilder<List<Map<String, dynamic>>>(
              stream: _messagesStream,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting &&
                    !snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        L.s(
                          'মেসেজ আনতে সমস্যা হয়েছে। ইন্টারনেট সংযোগ দেখে আবার চেষ্টা করুন।',
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  );
                }
                final messages = snapshot.data ?? [];
                final hasUnread = widget.isGroup
                    ? messages.length > _lastMessageCount &&
                          _lastMessageCount >= 0
                    : messages.any(
                        (m) => m['sender_id'] != me?.id && m['read_at'] == null,
                      );
                if (hasUnread) {
                  WidgetsBinding.instance.addPostFrameCallback(
                    (_) => _markRead(),
                  );
                }
                // মেসেজ আর কল এন্ট্রি সময় অনুযায়ী এক টাইমলাইনে।
                final timeline = <({DateTime at, Object item})>[
                  for (final message in messages)
                    (
                      at:
                          DateTime.tryParse(
                            message['created_at'] as String? ?? '',
                          ) ??
                          DateTime.fromMillisecondsSinceEpoch(0),
                      item: message,
                    ),
                  for (final call in _callEntries)
                    (at: call.createdAt, item: call),
                ]..sort((a, b) => a.at.compareTo(b.at));
                if (timeline.length != _lastMessageCount) {
                  _lastMessageCount = timeline.length;
                  _scrollToBottom();
                }
                if (timeline.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        L.s('এখনো কোনো মেসেজ নেই।\nপ্রথম মেসেজটি পাঠান।'),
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
                  itemCount: timeline.length,
                  itemBuilder: (context, index) {
                    final item = timeline[index].item;
                    if (item is ChatCallEntry) {
                      return ChatCallEntryTile(
                        entry: item,
                        onTap: _blockedByMe
                            ? null
                            : () => _startCall(video: item.isVideo),
                      );
                    }
                    final message = item as Map<String, dynamic>;
                    final createdAt = DateTime.tryParse(
                      message['created_at'] as String? ?? '',
                    )?.toLocal();
                    return MessageBubble(
                      text: _messageText(message),
                      isEncrypted: message['is_encrypted'] == true,
                      imagePath: message['image_path'] as String?,
                      audioPath: message['audio_path'] as String?,
                      audioDurationMs: message['audio_duration_ms'] as int?,
                      audioWaveform: message['audio_waveform'] as String?,
                      mediaDecrypt: _mediaDecryptor(message),
                      senderName:
                          widget.isGroup && message['sender_id'] != me?.id
                          ? _memberNames[message['sender_id'] as String?]
                          : null,
                      showTicks: !widget.isGroup,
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
              child: _blockedByMe
                  ? Row(
                      children: [
                        const Icon(Icons.block_outlined),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            L.s('আপনি এই ব্যবহারকারীকে ব্লক করেছেন।'),
                          ),
                        ),
                        OutlinedButton(
                          onPressed: _toggleBlock,
                          child: Text(L.s('ব্লক তুলুন')),
                        ),
                      ],
                    )
                  : _recording || _sendingVoice
                  ? Row(
                      children: [
                        const Icon(
                          Icons.fiber_manual_record,
                          color: Colors.red,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _sendingVoice
                              ? Text(
                                  L.s('ভয়েস মেসেজ পাঠানো হচ্ছে...'),
                                  style:
                                      Theme.of(context).textTheme.bodyLarge,
                                )
                              : Row(
                                  children: [
                                    Text(
                                      formatDurationBengali(
                                        Duration(seconds: _recordSeconds),
                                      ),
                                      style: Theme.of(
                                        context,
                                      ).textTheme.bodyLarge,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: WaveformBars(
                                        bars: waveformBarsFromAmplitudes(
                                          _amplitudes,
                                        ),
                                        progress: 1,
                                        height: 36,
                                      ),
                                    ),
                                  ],
                                ),
                        ),
                        TextButton(
                          onPressed: _sendingVoice ? null : _cancelRecording,
                          child: Text(L.s('বাতিল')),
                        ),
                        const SizedBox(width: 8),
                        IconButton.filled(
                          onPressed: _sendingVoice ? null : _stopAndSendVoice,
                          icon: _sendingVoice
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.send),
                          tooltip: L.s('ভয়েস মেসেজ পাঠান'),
                        ),
                      ],
                    )
                  : Row(
                      children: [
                        IconButton(
                          onPressed: _sendingImage ? null : _pickAndSendImage,
                          icon: _sendingImage
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.photo_outlined),
                          tooltip: L.s('ছবি পাঠান'),
                        ),
                        Expanded(
                          child: TextField(
                            controller: _inputController,
                            minLines: 1,
                            maxLines: 4,
                            textInputAction: TextInputAction.send,
                            onSubmitted: (_) => _send(),
                            decoration: InputDecoration(
                              hintText: L.s('মেসেজ লিখুন...'),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.all(
                                  Radius.circular(24),
                                ),
                              ),
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 10,
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: _startRecording,
                          icon: const Icon(Icons.mic_outlined),
                          tooltip: L.s('ভয়েস মেসেজ'),
                        ),
                        IconButton.filled(
                          onPressed: _sending ? null : _send,
                          icon: const Icon(Icons.send),
                          tooltip: L.s('পাঠান'),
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
    this.imagePath,
    this.audioPath,
    this.audioDurationMs,
    this.audioWaveform,
    this.isRead = false,
    this.senderName,
    this.showTicks = true,
    this.isEncrypted = false,
    this.mediaDecrypt,
  });

  /// এনক্রিপ্টেড ছবি/ভয়েস খোলার কাজ (v1.21.0)।
  final Future<List<int>?> Function(List<int> bytes)? mediaDecrypt;

  final String text;
  final bool isMine;
  final String timeLabel;

  /// chat-images বাকেটে ছবির পথ, ছবির মেসেজ হলে।
  final String? imagePath;

  /// voice-messages বাকেটে অডিওর পথ, ভয়েস মেসেজ হলে।
  final String? audioPath;

  /// ভয়েস মেসেজের দৈর্ঘ্য (মিলিসেকেন্ড)।
  final int? audioDurationMs;

  /// ভয়েসের ঢেউ বার (encodeWaveform রূপে), থাকলে।
  final String? audioWaveform;

  /// নিজের মেসেজ অন্য জন পড়েছে কিনা।
  final bool isRead;

  /// গ্রুপে অন্যের মেসেজের ওপরে প্রেরকের নাম।
  final String? senderName;

  /// ✓/✓✓ দেখানো হবে কিনা (গ্রুপে নয়)।
  final bool showTicks;

  /// এন্ড-টু-এন্ড এনক্রিপ্টেড মেসেজ কিনা (তালা চিহ্ন দেখায়)।
  final bool isEncrypted;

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
            if (senderName != null && senderName!.isNotEmpty) ...[
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  senderName!,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.primary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(height: 4),
            ],
            if (imagePath != null) ...[
              ChatImage(imagePath: imagePath!, decrypt: mediaDecrypt),
              if (text.isNotEmpty) const SizedBox(height: 8),
            ],
            if (audioPath != null) ...[
              VoiceMessageBubble(
                audioPath: audioPath!,
                durationMs: audioDurationMs,
                waveform: audioWaveform,
                decrypt: mediaDecrypt,
              ),
              if (text.isNotEmpty) const SizedBox(height: 8),
            ],
            if (text.isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: Text(text, style: theme.textTheme.bodyLarge),
              ),
            if (timeLabel.isNotEmpty || (isMine && showTicks)) ...[
              const SizedBox(height: 4),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isEncrypted) ...[
                    Icon(
                      Icons.lock_outline,
                      size: 12,
                      color: colors.onSurfaceVariant,
                    ),
                    const SizedBox(width: 4),
                  ],
                  if (timeLabel.isNotEmpty)
                    Text(
                      timeLabel,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  if (isMine && showTicks) ...[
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

/// মেসেজের ছবি: একবার ডাউনলোড হলে ক্যাশ থেকে দেখায় (v1.20.0),
/// চাপ দিলে বড় করে খোলে।
class ChatImage extends StatefulWidget {
  const ChatImage({super.key, required this.imagePath, this.decrypt});

  final String imagePath;
  final Future<List<int>?> Function(List<int> bytes)? decrypt;

  @override
  State<ChatImage> createState() => _ChatImageState();
}

class _ChatImageState extends State<ChatImage> {
  late Future<File> _fileFuture;

  @override
  void initState() {
    super.initState();
    _fileFuture = MediaCache.fileFor(
      'chat-images',
      widget.imagePath,
      decrypt: widget.decrypt,
    );
  }

  void _retry() {
    setState(
      () => _fileFuture = MediaCache.fileFor(
        'chat-images',
        widget.imagePath,
        decrypt: widget.decrypt,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<File>(
      future: _fileFuture,
      builder: (context, snapshot) {
        if (snapshot.hasError) return _placeholder(error: true);
        if (!snapshot.hasData) return _placeholder();
        final file = snapshot.data!;
        return GestureDetector(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => ImageViewerPage(imageFile: file)),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.file(
              file,
              width: 220,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stack) =>
                  _placeholder(error: true),
            ),
          ),
        );
      },
    );
  }

  Widget _placeholder({bool error = false}) {
    final colors = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: error ? _retry : null,
      child: Container(
        width: 220,
        height: 180,
        decoration: BoxDecoration(
          color: colors.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Center(
          child: error
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.broken_image_outlined,
                      color: colors.onSurfaceVariant,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      L.s('ছবি আনা যায়নি\nআবার চেষ্টা করতে চাপ দিন'),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: colors.onSurfaceVariant),
                    ),
                  ],
                )
              : const CircularProgressIndicator(),
        ),
      ),
    );
  }
}

/// ছবি বড় করে দেখার পর্দা, আঙুল দিয়ে বড়-ছোট করা যায়।
class ImageViewerPage extends StatelessWidget {
  const ImageViewerPage({super.key, required this.imageFile});

  final File imageFile;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(L.s('ছবি')),
      ),
      body: Center(
        child: InteractiveViewer(
          minScale: 0.5,
          maxScale: 4,
          child: Image.file(
            imageFile,
            fit: BoxFit.contain,
            errorBuilder: (context, error, stack) => Text(
              L.s('ছবি আনা যায়নি।'),
              style: const TextStyle(color: Colors.white),
            ),
          ),
        ),
      ),
    );
  }
}
