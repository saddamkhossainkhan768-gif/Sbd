import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// ব্যবহারকারীর ছবি। ছবি না থাকলে নামের প্রথম অক্ষর দেখায়।
/// v1.16.0 থেকে avatars বাকেট private: avatar_url-এ শুধু পথ
/// থাকে, এখানে signed URL বানিয়ে ছবি আনা হয় (১ ঘণ্টা মেয়াদ,
/// ক্যাশে রাখা)। পুরোনো পূর্ণ URL থাকলে সরাসরি ব্যবহার হয়।
class UserAvatar extends StatefulWidget {
  const UserAvatar({
    super.key,
    required this.displayName,
    this.avatarUrl,
    this.radius = 20,
  });

  final String displayName;
  final String? avatarUrl;
  final double radius;

  static final Map<String, (String, DateTime)> _cache = {};

  static Future<String?> _resolve(String value) async {
    if (value.startsWith('http')) return value;
    final cached = _cache[value];
    if (cached != null && DateTime.now().difference(cached.$2).inMinutes < 50) {
      return cached.$1;
    }
    try {
      final url = await Supabase.instance.client.storage
          .from('avatars')
          .createSignedUrl(value, 3600);
      _cache[value] = (url, DateTime.now());
      return url;
    } catch (_) {
      return null;
    }
  }

  @override
  State<UserAvatar> createState() => _UserAvatarState();
}

class _UserAvatarState extends State<UserAvatar> {
  String? _url;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(UserAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.avatarUrl != widget.avatarUrl) _load();
  }

  Future<void> _load() async {
    final value = widget.avatarUrl?.trim() ?? '';
    if (value.isEmpty) {
      if (mounted) setState(() => _url = null);
      return;
    }
    final url = await UserAvatar._resolve(value);
    if (mounted) setState(() => _url = url);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final url = _url ?? '';
    return CircleAvatar(
      radius: widget.radius,
      backgroundColor: theme.colorScheme.primaryContainer,
      foregroundImage: url.isEmpty ? null : NetworkImage(url),
      onForegroundImageError: url.isEmpty ? null : (_, _) {},
      child: Text(
        widget.displayName.isEmpty ? '?' : widget.displayName.characters.first,
        style: TextStyle(fontSize: widget.radius * 0.9),
      ),
    );
  }
}
