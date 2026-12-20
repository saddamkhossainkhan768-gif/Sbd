/// Supabase সংযোগের তথ্য।
/// anon key হলো পাবলিক ক্লায়েন্ট key, ডাটাবেসের নিরাপত্তা নিয়ম (RLS)
/// দিয়ে সুরক্ষিত। --dart-define দিয়ে বদলানো যাবে।
class AppConfig {
  static const supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://boqtdvxjuxpwyrdajvvo.supabase.co',
  );
  static const supabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImJvcXRkdnhqdXhwd3lyZGFqdnZvIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTc3Njk1MjMsImV4cCI6MjExMzM0NTUyM30.D6wt9SNDz84UPBYXjWFNCAwLWquA-CzhY0h1qJlwcVE',
  );

  static bool get hasSupabaseConfig =>
      supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
}
