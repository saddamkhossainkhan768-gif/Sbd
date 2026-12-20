import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth_errors.dart';
import '../widgets/user_avatar.dart';
import 'chat_screen.dart';

/// পরিচিতদের তালিকা: সব ব্যবহারকারী, নাম বা username দিয়ে খোঁজা যায়।
/// কারো ওপর চাপ দিলে তার সঙ্গে চ্যাট খোলে।
class ContactsScreen extends StatefulWidget {
  const ContactsScreen({super.key});

  @override
  State<ContactsScreen> createState() => ContactsScreenState();
}

class ContactsScreenState extends State<ContactsScreen> {
  final _searchController = TextEditingController();
  Timer? _debounce;
  List<Map<String, dynamic>> _people = [];
  bool _loading = true;
  String? _error;
  String? _openingId;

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
      var query = Supabase.instance.client
          .from('profiles')
          .select('id, display_name, username, avatar_url')
          .neq('id', me.id);
      final search = _searchController.text.trim().replaceAll(
        RegExp(r'[%(),\\]'),
        '',
      );
      if (search.isNotEmpty) {
        query = query.or(
          'display_name.ilike.%$search%,username.ilike.%$search%',
        );
      }
      final rows = await query.order('display_name');
      if (mounted) {
        setState(() {
          _people = List<Map<String, dynamic>>.from(rows);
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

  void _onSearchChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), refresh);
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
            otherDisplayName: person['display_name'] as String? ?? '',
            otherUsername: person['username'] as String? ?? '',
            otherAvatarUrl: person['avatar_url'] as String?,
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(bengaliAuthError(e))));
      }
    } finally {
      if (mounted) setState(() => _openingId = null);
    }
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
            hintText: 'নাম বা username দিয়ে খুঁজুন',
            leading: const Icon(Icons.search),
            onChanged: _onSearchChanged,
          ),
        ),
        Expanded(child: _buildBody(theme)),
      ],
    );
  }

  Widget _buildBody(ThemeData theme) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return _messageWithRetry(_error!);
    }
    if (_people.isEmpty) {
      return _messageWithRetry(
        _searchController.text.trim().isEmpty
            ? 'এখনো অন্য কোনো ব্যবহারকারী নেই।\nবন্ধুদের SBD-তে অ্যাকাউন্ট খুলতে বলুন।'
            : 'এই নামে কাউকে পাওয়া যায়নি।',
      );
    }
    return RefreshIndicator(
      onRefresh: refresh,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: _people.length,
        itemBuilder: (context, index) {
          final person = _people[index];
          final name = person['display_name'] as String? ?? '';
          final username = person['username'] as String? ?? '';
          return ListTile(
            leading: UserAvatar(
              displayName: name,
              avatarUrl: person['avatar_url'] as String?,
            ),
            title: Text(name),
            subtitle: Text('@$username'),
            trailing: _openingId == person['id']
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.chat_bubble_outline),
            onTap: () => _openChat(person),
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
