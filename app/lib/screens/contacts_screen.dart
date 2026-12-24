import 'dart:async';

import '../language_service.dart';
import '../id_link.dart';
import '../presence.dart';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth_errors.dart';
import '../calls/call_service.dart';
import '../phone.dart';
import '../profiles.dart';
import '../widgets/user_avatar.dart';
import 'chat_screen.dart';
import 'create_group_screen.dart';
import 'groups_screen.dart';

/// পরিচিত ট্যাব (v1.15.0): ওপরে সংরক্ষিত কন্টাক্টের তালিকা,
/// তারপর সব ব্যবহারকারী। নাম, username বা মোবাইল নাম্বার দিয়ে
/// খোঁজা যায়; নাম্বার হুবহু মিললেই কেবল প্রোফাইল আসে
/// (find_user_by_phone RPC, নাম্বার কখনো দেখানো হয় না)।
class ContactsScreen extends StatefulWidget {
  const ContactsScreen({super.key, this.onOpenCallHistory});

  /// "কল হিস্ট্রি" সারিতে চাপ দিলে কল ট্যাবে যাওয়া।
  final VoidCallback? onOpenCallHistory;

  @override
  State<ContactsScreen> createState() => ContactsScreenState();
}

class ContactsScreenState extends State<ContactsScreen> {
  final _searchController = TextEditingController();
  Timer? _debounce;
  List<Map<String, dynamic>> _saved = [];
  List<Map<String, dynamic>> _people = [];
  bool _loading = true;
  String? _error;
  String? _openingId;

  Set<String> get _savedIds => {for (final c in _saved) c['id'] as String};

  bool get _searching => _searchController.text.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    refresh();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  /// নাম্বার দিয়ে খোঁজা: হুবহু মিললে প্রোফাইল, না হলে null।
  /// ব্লক থাকলে সার্ভার খালি ফেরত দেয় (সাধারণ "পাওয়া যায়নি")।
  Future<Map<String, dynamic>?> findByPhone(String raw) async {
    final rows = await Supabase.instance.client.rpc(
      'find_user_by_phone',
      params: {'p_phone': normalizePhone(raw)},
    );
    final list = rows as List;
    if (list.isEmpty) return null;
    return Map<String, dynamic>.from(list.first as Map);
  }

  /// নাম/username/নাম্বার — সব মিলিয়ে খোঁজা।
  Future<List<Map<String, dynamic>>> searchPeople(String raw) async {
    final client = Supabase.instance.client;
    final me = client.auth.currentUser!;
    final search = raw.trim().replaceAll(RegExp(r'[%(),\\]'), '');
    final results = <Map<String, dynamic>>[];
    final seen = <String>{};

    // আইডি লিংক (sbd://user/name) বা @username বসালে সরাসরি সেই প্রোফাইল।
    final idUsername = parseIdLink(raw);
    if (idUsername != null) {
      final byId = await findProfileByUsername(idUsername);
      if (byId != null && byId['id'] != me.id) {
        results.add(byId);
        seen.add(byId['id'] as String);
      }
      return results;
    }
    if (looksLikePhoneNumber(raw)) {
      final byPhone = await findByPhone(raw);
      if (byPhone != null && byPhone['id'] != me.id) {
        results.add(byPhone);
        seen.add(byPhone['id'] as String);
      }
    }
    if (search.isNotEmpty) {
      final idRows = await client
          .from('profiles')
          .select('id')
          .neq('id', me.id)
          .or('display_name.ilike.%$search%,username.ilike.%$search%')
          .order('display_name');
      final rows = await fetchProfilesByIds([
        for (final row in idRows) row['id'] as String,
      ]);
      for (final row in rows) {
        if (seen.add(row['id'] as String)) results.add(row);
      }
    }
    return results;
  }

  Future<void> refresh() async {
    final me = Supabase.instance.client.auth.currentUser;
    if (me == null) return;
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      // সংরক্ষিত কন্টাক্ট (ডাকনামসহ)।
      final contactRows = await Supabase.instance.client
          .from('contacts')
          .select('contact_id, nickname')
          .eq('owner_id', me.id)
          .order('created_at');
      final nicknames = <String, String?>{
        for (final row in contactRows)
          row['contact_id'] as String: row['nickname'] as String?,
      };
      final savedProfiles = await fetchProfilesByIds(nicknames.keys.toList());
      final saved = [
        for (final p in savedProfiles) {...p, 'nickname': nicknames[p['id']]},
      ];
      saved.sort((a, b) => _displayOf(a).compareTo(_displayOf(b)));

      final List<Map<String, dynamic>> people;
      if (_searching) {
        people = await searchPeople(_searchController.text);
      } else {
        final idRows = await Supabase.instance.client
            .from('profiles')
            .select('id')
            .neq('id', me.id)
            .order('display_name');
        people = await fetchProfilesByIds([
          for (final row in idRows) row['id'] as String,
        ]);
        people.sort(
          (a, b) => (a['display_name'] as String? ?? '').compareTo(
            b['display_name'] as String? ?? '',
          ),
        );
      }
      if (mounted) {
        setState(() {
          _saved = saved;
          _people = people;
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

  String _displayOf(Map<String, dynamic> person) {
    final nickname = (person['nickname'] as String?)?.trim();
    if (nickname != null && nickname.isNotEmpty) return nickname;
    return person['display_name'] as String? ?? '';
  }

  void _onSearchChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), refresh);
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _addContact(Map<String, dynamic> person) async {
    final me = Supabase.instance.client.auth.currentUser;
    if (me == null) return;
    try {
      await Supabase.instance.client.from('contacts').upsert({
        'owner_id': me.id,
        'contact_id': person['id'],
      });
      _snack(L.f('{0} কন্টাকে যোগ করা হয়েছে।', [_displayOf(person)]));
      await refresh();
    } catch (e) {
      _snack(bengaliAuthError(e));
    }
  }

  Future<void> _removeContact(Map<String, dynamic> person) async {
    final me = Supabase.instance.client.auth.currentUser;
    if (me == null) return;
    try {
      await Supabase.instance.client
          .from('contacts')
          .delete()
          .eq('owner_id', me.id)
          .eq('contact_id', person['id']);
      _snack(L.f('{0} কন্টাক থেকে সরানো হয়েছে।', [_displayOf(person)]));
      await refresh();
    } catch (e) {
      _snack(bengaliAuthError(e));
    }
  }

  Future<void> _renameContact(Map<String, dynamic> person) async {
    final controller = TextEditingController(
      text: person['nickname'] as String? ?? '',
    );
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(L.s('ডাকনাম দিন')),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(
            labelText: L.s('ডাকনাম'),
            hintText: person['display_name'] as String? ?? '',
            helperText: L.s('খালি রাখলে আসল নাম দেখাবে'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(L.s('বাতিল')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(L.s('সংরক্ষণ করুন')),
          ),
        ],
      ),
    );
    if (saved != true || !mounted) return;
    final me = Supabase.instance.client.auth.currentUser;
    if (me == null) return;
    final nickname = controller.text.trim();
    try {
      await Supabase.instance.client
          .from('contacts')
          .update({'nickname': nickname.isEmpty ? null : nickname})
          .eq('owner_id', me.id)
          .eq('contact_id', person['id']);
      _snack(L.s('ডাকনাম সংরক্ষণ করা হয়েছে।'));
      await refresh();
    } catch (e) {
      _snack(bengaliAuthError(e));
    }
  }

  /// দুজনের কথোপকথন থাকলে সেটাই, না থাকলে নতুন তৈরি করে।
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
      // একই সময়ে অন্য দিক থেকে তৈরি হয়ে গেলে সেটাই নেওয়া হয়।
      if (e.code == '23505') {
        final raced = await find();
        if (raced != null) return raced['id'] as String;
      }
      rethrow;
    }
  }

  Future<void> _openChat(Map<String, dynamic> person) async {
    final otherId = person['id'] as String;
    if (_openingId != null) return;
    setState(() => _openingId = otherId);
    try {
      final conversationId = await _findOrCreateConversation(otherId);
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ChatScreen(
            conversationId: conversationId,
            otherDisplayName: _displayOf(person),
            otherUsername: person['username'] as String? ?? '',
            otherAvatarUrl: person['avatar_url'] as String?,
            otherUserId: otherId,
          ),
        ),
      );
      await refresh();
    } catch (e) {
      _snack(bengaliAuthError(e));
    } finally {
      if (mounted) setState(() => _openingId = null);
    }
  }

  Future<void> _voiceCall(Map<String, dynamic> person) async {
    try {
      await CallService.instance.startOutgoingCall(
        otherUserId: person['id'] as String,
        otherName: _displayOf(person),
        otherAvatarUrl: person['avatar_url'] as String?,
      );
    } on CallException catch (e) {
      _snack(e.message);
    } catch (e) {
      _snack(bengaliAuthError(e));
    }
  }

  /// "নতুন কন্টাক যোগ করুন" / "নাম্বার দিয়ে যোগ করুন" ডায়ালগ:
  /// নাম, username বা মোবাইল নাম্বার লিখে খুঁজে যোগ করা যায়।
  Future<void> _showAddContactDialog({required bool byPhone}) async {
    final controller = TextEditingController();
    var searching = false;
    var searched = false;
    List<Map<String, dynamic>> results = [];
    String? dialogError;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          Future<void> runSearch() async {
            final text = controller.text.trim();
            if (text.isEmpty) return;
            setDialogState(() {
              searching = true;
              dialogError = null;
            });
            try {
              final found = byPhone
                  ? await _searchByPhoneOnly(text)
                  : await searchPeople(text);
              setDialogState(() {
                results = found;
                searched = true;
                searching = false;
              });
            } catch (e) {
              setDialogState(() {
                dialogError = bengaliAuthError(e);
                searching = false;
              });
            }
          }

          return AlertDialog(
            title: Text(
              byPhone
                  ? L.s('নাম্বার দিয়ে যোগ করুন')
                  : L.s('নতুন কন্টাক যোগ করুন'),
            ),
            content: SizedBox(
              width: double.maxFinite,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: controller,
                    autofocus: true,
                    keyboardType: byPhone
                        ? TextInputType.phone
                        : TextInputType.text,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => runSearch(),
                    decoration: InputDecoration(
                      labelText: byPhone
                          ? L.s('মোবাইল নাম্বার')
                          : L.s('নাম, username বা মোবাইল নাম্বার'),
                      hintText: byPhone ? L.s('যেমন: 01712345678') : null,
                      prefixIcon: Icon(
                        byPhone ? Icons.phone_outlined : Icons.search,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (searching)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: CircularProgressIndicator(),
                    )
                  else if (dialogError != null)
                    Text(dialogError!, textAlign: TextAlign.center)
                  else if (searched && results.isEmpty)
                    Text(
                      byPhone
                          ? L.s('এই নাম্বারে কোনো অ্যাকাউন্ট পাওয়া যায়নি।')
                          : L.s('কাউকে পাওয়া যায়নি।'),
                      textAlign: TextAlign.center,
                    )
                  else
                    Flexible(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: results.length,
                        itemBuilder: (context, index) {
                          final person = results[index];
                          final name = _displayOf(person);
                          final isSaved = _savedIds.contains(person['id']);
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: UserAvatar(
                              displayName: name,
                              avatarUrl: person['avatar_url'] as String?,
                            ),
                            title: Text(name),
                            subtitle: Text(
                              [
                                '@${person['username'] ?? ''}',
                                ?presenceLabel(person['last_seen_at']),
                              ].join(' • '),
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: isSaved
                                      ? L.s('কন্টাকে আছে')
                                      : L.s('কন্টাকে যোগ করুন'),
                                  icon: Icon(
                                    isSaved
                                        ? Icons.check_circle
                                        : Icons.person_add_outlined,
                                  ),
                                  onPressed: isSaved
                                      ? null
                                      : () async {
                                          await _addContact(person);
                                          setDialogState(() {});
                                        },
                                ),
                                IconButton(
                                  tooltip: L.s('মেসেজ করুন'),
                                  icon: const Icon(Icons.chat_bubble_outline),
                                  onPressed: () {
                                    Navigator.of(dialogContext).pop();
                                    _openChat(person);
                                  },
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(L.s('বন্ধ করুন')),
              ),
              FilledButton.icon(
                onPressed: searching ? null : runSearch,
                icon: const Icon(Icons.search),
                label: Text(L.s('খুঁজুন')),
              ),
            ],
          );
        },
      ),
    );
    await refresh();
  }

  Future<List<Map<String, dynamic>>> _searchByPhoneOnly(String text) async {
    final me = Supabase.instance.client.auth.currentUser!;
    final found = await findByPhone(text);
    if (found == null) return [];
    if (found['id'] == me.id) {
      throw Exception(L.s('এটা আপনার নিজের নাম্বার।'));
    }
    return [found];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: SearchBar(
            controller: _searchController,
            hintText: L.s('নাম, username বা মোবাইল নাম্বার দিয়ে খুঁজুন'),
            leading: const Icon(Icons.search),
            onChanged: _onSearchChanged,
          ),
        ),

        Expanded(child: _buildBody(theme)),
      ],
    );
  }

  Widget _imoRow(IconData icon, String title, VoidCallback onTap) {
    final theme = Theme.of(context);
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: theme.colorScheme.primaryContainer,
        child: Icon(icon, color: theme.colorScheme.onPrimaryContainer),
      ),
      title: Text(title),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }

  Widget _sectionHeader(ThemeData theme, String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(
        text,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.primary,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _personTile(Map<String, dynamic> person, {required bool saved}) {
    final name = _displayOf(person);
    final username = person['username'] as String? ?? '';
    final realName = person['display_name'] as String? ?? '';
    final hasNickname = name != realName;
    return ListTile(
      leading: UserAvatar(
        displayName: realName,
        avatarUrl: person['avatar_url'] as String?,
      ),
      title: Text(name),
      subtitle: Text(
        [
          hasNickname ? '$realName • @$username' : '@$username',
          ?presenceLabel(person['last_seen_at']),
        ].join(' • '),
      ),
      trailing: _openingId == person['id']
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : saved
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: L.s('ভয়েস কল'),
                  icon: Icon(Icons.call_outlined),
                  onPressed: () => _voiceCall(person),
                ),
                PopupMenuButton<String>(
                  tooltip: L.s('আরও'),
                  onSelected: (value) {
                    if (value == 'rename') _renameContact(person);
                    if (value == 'remove') _removeContact(person);
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: 'rename',
                      child: Text(L.s('ডাকনাম বদলান')),
                    ),
                    PopupMenuItem(
                      value: 'remove',
                      child: Text(L.s('কন্টাক থেকে সরান')),
                    ),
                  ],
                ),
              ],
            )
          : IconButton(
              tooltip: L.s('কন্টাকে যোগ করুন'),
              icon: const Icon(Icons.person_add_outlined),
              onPressed: () => _addContact(person),
            ),
      onTap: () => _openChat(person),
      onLongPress: saved ? () => _renameContact(person) : null,
    );
  }

  Widget _buildBody(ThemeData theme) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return _messageWithRetry(_error!);

    if (_searching) {
      if (_people.isEmpty) {
        return _messageWithRetry(
          looksLikePhoneNumber(_searchController.text)
              ? L.s('এই নাম্বারে কোনো অ্যাকাউন্ট পাওয়া যায়নি।')
              : L.s('এই নামে কাউকে পাওয়া যায়নি।'),
        );
      }
      return RefreshIndicator(
        onRefresh: refresh,
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          itemCount: _people.length,
          itemBuilder: (context, index) => _personTile(
            _people[index],
            saved: _savedIds.contains(_people[index]['id']),
          ),
        ),
      );
    }

    final others = [
      for (final p in _people)
        if (!_savedIds.contains(p['id'])) p,
    ];
    return RefreshIndicator(
      onRefresh: refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          _imoRow(
            Icons.person_add_outlined,
            L.s('নতুন কন্টাক্ট'),
            () => _showAddContactDialog(byPhone: false),
          ),
          _imoRow(
            Icons.phone_outlined,
            L.s('নাম্বার দিয়ে যোগ করুন'),
            () => _showAddContactDialog(byPhone: true),
          ),
          _imoRow(Icons.group_add_outlined, L.s('নতুন গ্রুপ'), () async {
            await Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const CreateGroupScreen()),
            );
            await refresh();
          }),
          _imoRow(
            Icons.history_outlined,
            L.s('কল হিস্ট্রি'),
            () => widget.onOpenCallHistory?.call(),
          ),
          _imoRow(Icons.groups_outlined, L.s('গ্রুপসমূহ'), () {
            Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const GroupsScreen()));
          }),
          const Divider(height: 24),
          _sectionHeader(theme, L.s('আমার কন্টাক')),
          if (_saved.isEmpty)
            Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Text(
                L.s(
                  'এখনো কোনো কন্টাক যোগ করা হয়নি।\nওপরে "নতুন কন্টাক্ট"-এ চাপ দিয়ে নাম বা মোবাইল নাম্বার দিয়ে কন্টাক যোগ করুন।',
                ),
              ),
            )
          else
            for (final person in _saved) _personTile(person, saved: true),
          _sectionHeader(theme, L.s('সব ব্যবহারকারী')),
          if (others.isEmpty)
            Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 24),
              child: Text(
                L.s(
                  'আর অন্য কোনো ব্যবহারকারী নেই।\nবন্ধুদের SBD-তে অ্যাকাউন্ট খুলতে বলুন।',
                ),
              ),
            )
          else
            for (final person in others) _personTile(person, saved: false),
          const SizedBox(height: 24),
        ],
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
