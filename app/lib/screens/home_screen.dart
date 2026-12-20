import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String? _displayName;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    final client = Supabase.instance.client;
    final user = client.auth.currentUser;
    if (user == null) return;
    try {
      final row = await client
          .from('profiles')
          .select('display_name')
          .eq('id', user.id)
          .maybeSingle();
      if (mounted && row != null) {
        setState(() => _displayName = row['display_name'] as String?);
      }
    } catch (_) {
      // প্রোফাইল না পেলেও ইমেইল দেখানো হবে।
    }
  }

  Future<void> _logout() async {
    await Supabase.instance.client.auth.signOut();
    // AuthGate নিজে নিজে লগইন পর্দায় ফিরিয়ে নেবে।
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final email = Supabase.instance.client.auth.currentUser?.email ?? '';
    return Scaffold(
      appBar: AppBar(
        title: const Text('SBD'),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'লগআউট',
            onPressed: _logout,
          ),
        ],
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.chat_bubble_outline,
                size: 72,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(height: 24),
              Text(
                _displayName != null
                    ? 'স্বাগতম, $_displayName!'
                    : 'স্বাগতম!',
                style: theme.textTheme.headlineMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(email, style: theme.textTheme.bodyLarge),
              const SizedBox(height: 16),
              Text(
                'পরিচিতদের তালিকা ও চ্যাট পরের ধাপে আসছে।',
                style: theme.textTheme.bodyLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              OutlinedButton.icon(
                onPressed: _logout,
                icon: const Icon(Icons.logout),
                label: const Text('লগআউট'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
