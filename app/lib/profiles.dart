import 'package:supabase_flutter/supabase_flutter.dart';

/// প্রোফাইল আনা হয় get_profiles() RPC দিয়ে, যাতে ছবির গোপনীয়তা
/// সেটিং (সবাই/পরিচিত/কেউ না) সার্ভারেই মানা হয়। লুকানো ছবির
/// জায়গায় avatar_url null আসে, তখন নামের প্রথম অক্ষর দেখায়।
Future<List<Map<String, dynamic>>> fetchProfilesByIds(List<String> ids) async {
  if (ids.isEmpty) return [];
  final rows = await Supabase.instance.client.rpc(
    'get_profiles',
    params: {'ids': ids},
  );
  return [
    for (final row in rows as List) Map<String, dynamic>.from(row as Map),
  ];
}

/// id -> প্রোফাইল ম্যাপ আকারে।
Future<Map<String, Map<String, dynamic>>> fetchProfilesMap(
  Iterable<String> ids,
) async {
  final profiles = await fetchProfilesByIds(ids.toSet().toList());
  return {for (final profile in profiles) profile['id'] as String: profile};
}
