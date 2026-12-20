import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth_errors.dart';
import '../widgets/user_avatar.dart';

/// নিজের প্রোফাইল: নাম, username, ইমেইল আর ছবি বদলানো।
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  Map<String, dynamic>? _profile;
  bool _loading = true;
  bool _uploading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final me = Supabase.instance.client.auth.currentUser;
    if (me == null) return;
    try {
      final row = await Supabase.instance.client
          .from('profiles')
          .select('display_name, username, avatar_url')
          .eq('id', me.id)
          .maybeSingle();
      if (mounted) {
        setState(() {
          _profile = row;
          _loading = false;
          _error = null;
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

  Future<void> _pickAndUpload() async {
    final me = Supabase.instance.client.auth.currentUser;
    if (me == null || _uploading) return;
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 512,
      maxHeight: 512,
      imageQuality: 80,
    );
    if (picked == null) return;
    setState(() => _uploading = true);
    try {
      final bytes = await picked.readAsBytes();
      final storage = Supabase.instance.client.storage.from('avatars');
      final path = '${me.id}/avatar.jpg';
      await storage.uploadBinary(
        path,
        bytes,
        fileOptions: const FileOptions(contentType: 'image/jpeg', upsert: true),
      );
      // ক্যাশে পুরোনো ছবি আটকে না থাকতে ঠিকানার শেষে সময় যোগ করা হয়।
      final url =
          '${storage.getPublicUrl(path)}?v=${DateTime.now().millisecondsSinceEpoch}';
      await Supabase.instance.client
          .from('profiles')
          .update({'avatar_url': url})
          .eq('id', me.id);
      if (mounted) {
        setState(() {
          _profile = {...?_profile, 'avatar_url': url};
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('প্রোফাইলের ছবি বদলানো হয়েছে।')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(bengaliAuthError(e))));
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final me = Supabase.instance.client.auth.currentUser;
    final displayName = _profile?['display_name'] as String? ?? '';
    final username = _profile?['username'] as String? ?? '';
    return Scaffold(
      appBar: AppBar(title: const Text('আমার প্রোফাইল')),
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
                      onPressed: () {
                        setState(() => _loading = true);
                        _load();
                      },
                      icon: const Icon(Icons.refresh),
                      label: const Text('আবার চেষ্টা করুন'),
                    ),
                  ],
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Center(
                  child: UserAvatar(
                    displayName: displayName,
                    avatarUrl: _profile?['avatar_url'] as String?,
                    radius: 56,
                  ),
                ),
                const SizedBox(height: 16),
                Center(
                  child: FilledButton.icon(
                    onPressed: _uploading ? null : _pickAndUpload,
                    icon: _uploading
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.photo_camera_outlined),
                    label: Text(_uploading ? 'ছবি উঠছে...' : 'ছবি বদলান'),
                  ),
                ),
                const SizedBox(height: 32),
                ListTile(
                  leading: const Icon(Icons.person_outline),
                  title: const Text('নাম'),
                  subtitle: Text(displayName),
                ),
                ListTile(
                  leading: const Icon(Icons.alternate_email),
                  title: const Text('ব্যবহারকারীর নাম'),
                  subtitle: Text('@$username'),
                ),
                ListTile(
                  leading: const Icon(Icons.mail_outline),
                  title: const Text('ইমেইল'),
                  subtitle: Text(me?.email ?? ''),
                ),
                const SizedBox(height: 16),
                Text(
                  'ছবিটা পরিচিত আর চ্যাটের তালিকায় সবাই দেখতে পাবে।',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
    );
  }
}
