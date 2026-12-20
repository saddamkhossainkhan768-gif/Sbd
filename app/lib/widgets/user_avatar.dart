import 'package:material_ui/material_ui.dart';

/// ব্যবহারকারীর ছবি। ছবি না থাকলে নামের প্রথম অক্ষর দেখায়।
class UserAvatar extends StatelessWidget {
  const UserAvatar({
    super.key,
    required this.displayName,
    this.avatarUrl,
    this.radius = 20,
  });

  final String displayName;
  final String? avatarUrl;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final url = avatarUrl?.trim() ?? '';
    return CircleAvatar(
      radius: radius,
      backgroundColor: theme.colorScheme.primaryContainer,
      foregroundImage: url.isEmpty ? null : NetworkImage(url),
      onForegroundImageError: url.isEmpty ? null : (_, _) {},
      child: Text(
        displayName.isEmpty ? '?' : displayName.characters.first,
        style: TextStyle(fontSize: radius * 0.9),
      ),
    );
  }
}
