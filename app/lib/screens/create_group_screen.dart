import 'dart:async';

import '../language_service.dart';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth_errors.dart';
import '../profiles.dart';
import '../widgets/user_avatar.dart';
import 'chat_screen.dart';

/// নতুন গ্রুপ বানানোর পর্দা: গ্রুপের নাম + সদস্য বাছাই।
class CreateGroupScreen extends StatefulWidget {
  const CreateGroupScreen({super.key});

  @override
  State<CreateGroupScreen> createState() => _CreateGroupScreenState();
}

class _CreateGroupScreenState extends State<CreateGroupScreen> {
  final _nameController = TextEditingController();
  final _searchController = TextEditingController();
  Timer? _debounce;
  List<Map<String, dynamic>> _people = [];
  final Set<String> _selectedIds = {};
  bool _loading = true;
  bool _creating = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadPeople();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _nameController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadPeople() async {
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
          .select('id')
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
      final idRows = await query.order('display_name');
      final rows = await fetchProfilesByIds([
        for (final row in idRows) row['id'] as String,
      ]);
      rows.sort(
        (a, b) => (a['display_name'] as String? ?? '').compareTo(
          b['display_name'] as String? ?? '',
        ),
      );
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
    _debounce = Timer(const Duration(milliseconds: 400), _loadPeople);
  }

  bool get _canCreate =>
      !_creating &&
      _nameController.text.trim().isNotEmpty &&
      _selectedIds.isNotEmpty;

  Future<void> _createGroup() async {
    final client = Supabase.instance.client;
    final me = client.auth.currentUser;
    if (me == null || !_canCreate) return;
    final title = _nameController.text.trim();
    setState(() => _creating = true);
    String? conversationId;
    try {
      final created = await client
          .from('conversations')
          .insert({'is_group': true, 'title': title, 'created_by': me.id})
          .select('id')
          .single();
      conversationId = created['id'] as String;
      await client.from('conversation_participants').insert([
        {'conversation_id': conversationId, 'user_id': me.id},
        for (final userId in _selectedIds)
          {'conversation_id': conversationId, 'user_id': userId},
      ]);
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => ChatScreen(
            conversationId: conversationId!,
            otherDisplayName: title,
            otherUsername: '',
            isGroup: true,
          ),
        ),
      );
    } catch (e) {
      // সদস্য যোগ ব্যর্থ হলে অর্ধেক তৈরি গ্রুপ মুছে ফেলার চেষ্টা করা হয়।
      if (conversationId != null) {
        try {
          await client.from('conversations').delete().eq('id', conversationId);
        } catch (_) {}
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              L.f('গ্রুপ বানানো যায়নি। {0}', [bengaliAuthError(e)]),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(L.s('নতুন গ্রুপ'))),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: TextField(
              controller: _nameController,
              maxLength: 60,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: L.s('গ্রুপের নাম'),
                hintText: L.s('যেমন: পরিবার, বন্ধুরা'),
                border: OutlineInputBorder(),
                counterText: '',
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: SearchBar(
              controller: _searchController,
              hintText: L.s('নাম বা username দিয়ে খুঁজুন'),
              leading: const Icon(Icons.search),
              onChanged: _onSearchChanged,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                _selectedIds.isEmpty
                    ? L.s('সদস্য বেছে নিন')
                    : L.f('{0} জন বেছে নেওয়া হয়েছে', [_selectedIds.length]),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
          Expanded(child: _buildPeople(theme)),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _canCreate ? _createGroup : null,
                  icon: _creating
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.group_add_outlined),
                  label: Text(L.s('গ্রুপ বানান')),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPeople(ThemeData theme) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _loadPeople,
                icon: const Icon(Icons.refresh),
                label: Text(L.s('আবার চেষ্টা করুন')),
              ),
            ],
          ),
        ),
      );
    }
    if (_people.isEmpty) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            L.s('এই নামে কাউকে পাওয়া যায়নি।'),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return ListView.builder(
      itemCount: _people.length,
      itemBuilder: (context, index) {
        final person = _people[index];
        final id = person['id'] as String;
        final name = person['display_name'] as String? ?? '';
        final username = person['username'] as String? ?? '';
        final selected = _selectedIds.contains(id);
        return CheckboxListTile(
          value: selected,
          onChanged: (value) {
            setState(() {
              if (value == true) {
                _selectedIds.add(id);
              } else {
                _selectedIds.remove(id);
              }
            });
          },
          secondary: UserAvatar(
            displayName: name,
            avatarUrl: person['avatar_url'] as String?,
          ),
          title: Text(name),
          subtitle: Text('@$username'),
          controlAffinity: ListTileControlAffinity.trailing,
        );
      },
    );
  }
}
