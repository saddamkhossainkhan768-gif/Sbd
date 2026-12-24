import 'package:image_picker/image_picker.dart';

import '../language_service.dart';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth_errors.dart';
import '../phone.dart';
import '../profiles.dart';
import '../widgets/user_avatar.dart';
import 'blocked_list_screen.dart';
import 'settings_screen.dart';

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
          .select('display_name, username, privacy_photo')
          .eq('id', me.id)
          .maybeSingle();
      final avatarRows = await fetchProfilesByIds([me.id]);
      final phoneRow = await Supabase.instance.client
          .from('user_phones')
          .select('phone')
          .eq('user_id', me.id)
          .maybeSingle();
      if (row != null) {
        row['avatar_url'] = avatarRows.isEmpty
            ? null
            : avatarRows.first['avatar_url'];
        row['phone'] = phoneRow?['phone'];
      }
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
      final path =
          '${me.id}/avatar_${DateTime.now().millisecondsSinceEpoch}.jpg';
      await storage.uploadBinary(
        path,
        bytes,
        fileOptions: FileOptions(contentType: 'image/jpeg', upsert: true),
      );
      // private বাকেট: শুধু পথ সংরক্ষণ, ছবি signed URL-এ আসে।
      final url = path;
      await Supabase.instance.client
          .from('profiles')
          .update({'avatar_url': url})
          .eq('id', me.id);
      if (mounted) {
        setState(() {
          _profile = {...?_profile, 'avatar_url': url};
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(L.s('প্রোফাইলের ছবি বদলানো হয়েছে।'))),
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

  Future<void> _editPhone() async {
    final me = Supabase.instance.client.auth.currentUser;
    if (me == null) return;
    final controller = TextEditingController(
      text: _profile?['phone'] as String? ?? '',
    );
    final formKey = GlobalKey<FormState>();
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(L.s('মোবাইল নাম্বার')),
        content: Form(
          key: formKey,
          child: TextFormField(
            controller: controller,
            keyboardType: TextInputType.phone,
            autofillHints: [AutofillHints.telephoneNumber],
            decoration: InputDecoration(
              labelText: L.s('মোবাইল নাম্বার'),
              hintText: L.s('যেমন: 01712345678'),
              helperText: L.s('খালি রাখলে নাম্বার মুছে যাবে'),
            ),
            validator: validateOptionalPhone,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(L.s('বাতিল')),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.of(dialogContext).pop(true);
              }
            },
            child: Text(L.s('সংরক্ষণ করুন')),
          ),
        ],
      ),
    );
    if (saved != true || !mounted) return;
    final text = controller.text.trim();
    final phone = text.isEmpty ? null : normalizePhone(text);
    try {
      if (phone == null) {
        await Supabase.instance.client
            .from('user_phones')
            .delete()
            .eq('user_id', me.id);
      } else {
        await Supabase.instance.client.from('user_phones').upsert({
          'user_id': me.id,
          'phone': phone,
        });
      }
      if (mounted) {
        setState(() => _profile = {...?_profile, 'phone': phone});
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(L.s('মোবাইল নাম্বার সংরক্ষণ করা হয়েছে।'))),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(bengaliAuthError(e))));
      }
    }
  }

  /// ছবি কে দেখতে পারবে: সবাই / পরিচিত / কেউ না।
  Future<void> _editPrivacy() async {
    final me = Supabase.instance.client.auth.currentUser;
    if (me == null) return;
    final options = {
      'everyone': L.s('সবাই'),
      'contacts': L.s('শুধু পরিচিতরা (যাদের সঙ্গে চ্যাট আছে)'),
      'nobody': L.s('কেউ না'),
    };
    var selected = _profile?['privacy_photo'] as String? ?? 'everyone';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(L.s('ছবি কে দেখতে পারবে')),
          content: RadioGroup<String>(
            groupValue: selected,
            onChanged: (value) =>
                setDialogState(() => selected = value ?? selected),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final entry in options.entries)
                  RadioListTile<String>(
                    value: entry.key,
                    title: Text(entry.value),
                    contentPadding: EdgeInsets.zero,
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
              child: Text(L.s('সংরক্ষণ করুন')),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await Supabase.instance.client
          .from('profiles')
          .update({'privacy_photo': selected})
          .eq('id', me.id);
      if (mounted) {
        setState(() => _profile = {...?_profile, 'privacy_photo': selected});
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(L.s('গোপনীয়তা সেটিং সংরক্ষণ করা হয়েছে।'))),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(bengaliAuthError(e))));
      }
    }
  }

  String get _privacyLabel {
    switch (_profile?['privacy_photo'] as String?) {
      case 'contacts':
        return L.s('শুধু পরিচিতরা');
      case 'nobody':
        return L.s('কেউ না');
      default:
        return L.s('সবাই');
    }
  }

  Future<void> _editUsername() async {
    final me = Supabase.instance.client.auth.currentUser;
    if (me == null) return;
    final controller = TextEditingController(
      text: _profile?['username'] as String? ?? '',
    );
    final formKey = GlobalKey<FormState>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(L.s('ব্যবহারকারীর নাম বদলান')),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: controller,
                decoration: InputDecoration(
                  labelText: L.s('ব্যবহারকারীর নাম (ইংরেজিতে)'),
                  helperText: L.s('শুধু ইংরেজি অক্ষর, সংখ্যা ও _ (৩-৩০ অক্ষর)'),
                  border: const OutlineInputBorder(),
                ),
                validator: (value) {
                  final text = value?.trim() ?? '';
                  if (!RegExp(r'^[A-Za-z0-9_]{3,30}$').hasMatch(text)) {
                    return L.s('শুধু ইংরেজি অক্ষর, সংখ্যা ও _ ব্যবহার করুন');
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              Text(
                L.s(
                  'নাম বদলালে আপনার আইডি লিংকও বদলে যাবে; পুরোনো লিংক আর কাজ করবে না।',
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
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.pop(context, true);
              }
            },
            child: Text(L.s('সংরক্ষণ করুন')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final newUsername = controller.text.trim();
    try {
      await Supabase.instance.client
          .from('profiles')
          .update({'username': newUsername})
          .eq('id', me.id);
      if (mounted) {
        setState(() => _profile = {...?_profile, 'username': newUsername});
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(L.s('ব্যবহারকারীর নাম সংরক্ষণ করা হয়েছে।'))),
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
    final theme = Theme.of(context);
    final me = Supabase.instance.client.auth.currentUser;
    final displayName = _profile?['display_name'] as String? ?? '';
    final username = _profile?['username'] as String? ?? '';
    return Scaffold(
      appBar: AppBar(
        title: Text(L.s('আমার প্রোফাইল')),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: L.s('সেটিংস'),
            onPressed: () async {
              await Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const SettingsScreen()));
              await _load();
            },
          ),
        ],
      ),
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
                      label: Text(L.s('আবার চেষ্টা করুন')),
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
                    label: Text(
                      _uploading ? L.s('ছবি উঠছে...') : L.s('ছবি বদলান'),
                    ),
                  ),
                ),
                const SizedBox(height: 32),
                ListTile(
                  leading: const Icon(Icons.person_outline),
                  title: Text(L.s('নাম')),
                  subtitle: Text(displayName),
                ),
                ListTile(
                  leading: const Icon(Icons.alternate_email),
                  title: Text(L.s('ব্যবহারকারীর নাম')),
                  subtitle: Text('@$username'),
                  trailing: const Icon(Icons.edit_outlined),
                  onTap: _editUsername,
                ),
                ListTile(
                  leading: const Icon(Icons.mail_outline),
                  title: Text(L.s('ইমেইল')),
                  subtitle: Text(me?.email ?? ''),
                ),
                ListTile(
                  leading: const Icon(Icons.phone_outlined),
                  title: Text(L.s('মোবাইল নাম্বার')),
                  subtitle: Text(
                    (_profile?['phone'] as String?)?.isNotEmpty == true
                        ? _profile!['phone'] as String
                        : L.s(
                            'দেওয়া হয়নি — দিলে নাম্বার দিয়েও লগইন করা যাবে',
                          ),
                  ),
                  trailing: const Icon(Icons.edit_outlined),
                  onTap: _editPhone,
                ),
                ListTile(
                  leading: const Icon(Icons.lock_outline),
                  title: Text(L.s('ছবি কে দেখতে পারবে')),
                  subtitle: Text(_privacyLabel),
                  trailing: const Icon(Icons.edit_outlined),
                  onTap: _editPrivacy,
                ),
                ListTile(
                  leading: const Icon(Icons.block_outlined),
                  title: Text(L.s('ব্লক করা তালিকা')),
                  subtitle: Text(
                    L.s('ব্লক করা ব্যবহারকারীদের দেখুন ও ব্লক তুলুন'),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const BlockedListScreen(),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  L.s(
                    'মোবাইল নাম্বার অন্য কেউ দেখতে পায় না, শুধু লগইনের কাজে লাগে।',
                  ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                Text(
                  L.s('SBD ভার্সন ১.২১.০'),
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
