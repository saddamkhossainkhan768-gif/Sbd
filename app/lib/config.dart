/// Supabase সংযোগের তথ্য।
/// publishable key হলো পাবলিক ক্লায়েন্ট key, ডাটাবেসের নিরাপত্তা নিয়ম (RLS)
/// দিয়ে সুরক্ষিত। --dart-define দিয়ে বদলানো যাবে।
class AppConfig {
  static const supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://boqtdvxjuxpwyrdajvvo.supabase.co',
  );
  static const supabasePublishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
    defaultValue: 'sb_publishable_aamsJtcYE2G0X5HFnYKSIA_Tz0EAeL4',
  );

  static bool get hasSupabaseConfig =>
      supabaseUrl.isNotEmpty && supabasePublishableKey.isNotEmpty;
}
