import 'package:material_ui/material_ui.dart';

// পরের ধাপে লগইন চালু হলে এখানে Supabase.initialize বসবে,
// URL ও key আসবে config.dart থেকে (--dart-define দিয়ে)।

void main() {
  runApp(const SbdApp());
}

class SbdApp extends StatelessWidget {
  const SbdApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SBD',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.green),
      ),
      home: const HomeScreen(),
    );
  }
}

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('SBD')),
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
                'SBD তৈরি হচ্ছে',
                style: theme.textTheme.headlineMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              Text(
                'প্রথম সংস্করণে থাকছে অ্যাকাউন্ট, পরিচিতদের তালিকা '
                'আর লেখা চ্যাট।\nলগইন ও চ্যাটের পর্দা পরের ধাপে আসছে।',
                style: theme.textTheme.bodyLarge,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
