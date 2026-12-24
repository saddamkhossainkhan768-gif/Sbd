import 'package:material_ui/material_ui.dart';

import '../language_service.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth_errors.dart';
import '../profiles.dart';
import '../widgets/user_avatar.dart';

/// ব্লক করা তালিকা: কাদের ব্লক করেছেন, এখান থেকে ব্লক তোলা যায়।
class BlockedListScreen extends StatefulWidget {
  const BlockedListScreen({super.key});

  @override
  State<BlockedListScreen> createState() => _BlockedListScreenState();
}

class _BlockedListScreenState extends State<BlockedListScreen> {
  List<Map<String, dynamic>> _people = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final me = Supabase.instance.client.auth.currentUser;
    if (me == null) return;
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final rows = await Supabase.instance.client
          .from('blocks')
          .select('blocked_id, created_at')
          .eq('blocker_id', me.id)
          .order('created_at', ascending: false);
      final profiles = await fetchProfilesMap([
        for (final row in rows) row['blocked_id'] as String,
      ]);
      if (mounted) {
        setState(() {
          _people = [
            for (final row in rows)
              if (profiles[row['blocked_id']] != null)
                profiles[row['blocked_id']]!,
          ];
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

  Future<void> _unblock(Map<String, dynamic> person) async {
    final me = Supabase.instance.client.auth.currentUser;
    if (me == null) return;
    try {
      await Supabase.instance.client
          .from('blocks')
          .delete()
          .eq('blocker_id', me.id)
          .eq('blocked_id', person['id'] as String);
      if (mounted) {
        setState(() => _people.removeWhere((p) => p['id'] == person['id']));
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              L.f('{0}-এর ব্লক তোলা হয়েছে।', [person['display_name']]),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(bengaliAuthError(e))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(L.s('ব্লক করা তালিকা'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      onPressed: _load,
                      icon: const Icon(Icons.refresh),
                      label: Text(L.s('আবার চেষ্টা করুন')),
                    ),
                  ],
                ),
              ),
            )
          : _people.isEmpty
          ? Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  L.s('কাউকে ব্লক করা হয়নি।'),
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView.builder(
              itemCount: _people.length,
              itemBuilder: (context, index) {
                final person = _people[index];
                return ListTile(
                  leading: UserAvatar(
                    displayName: person['display_name'] as String? ?? '',
                    avatarUrl: person['avatar_url'] as String?,
                  ),
                  title: Text(
                    person['display_name'] as String? ?? L.s('অজানা'),
                  ),
                  subtitle: Text('@${person['username'] ?? ''}'),
                  trailing: OutlinedButton(
                    onPressed: () => _unblock(person),
                    child: Text(L.s('ব্লক তুলুন')),
                  ),
                );
              },
            ),
    );
  }
}
