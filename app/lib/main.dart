import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_lock.dart';
import 'calls/call_service.dart';
import 'config.dart';
import 'id_link.dart';
import 'language_service.dart';
import 'notifications.dart';
import 'presence.dart';
import 'screens/call_screen.dart';
import 'screens/home_screen.dart';
import 'screens/lock_screen.dart';
import 'screens/login_screen.dart';
import 'screens/two_factor_screen.dart';
import 'theme_service.dart';

/// কলের পর্দা যেকোনো জায়গা থেকে খুলতে/বন্ধ করতে।
final navigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(
    url: AppConfig.supabaseUrl,
    publishableKey: AppConfig.supabasePublishableKey,
  );
  // অ্যাপ লক চালু থাকলে শুরুতেই লক পর্দা।
  await AppLockService.instance.init();
  // সংরক্ষিত থিম (হালকা/গাঢ়/সিস্টেম)।
  await ThemeService.instance.init();
  // সংরক্ষিত ভাষা (বাংলা/English/العربية)।
  await LanguageService.instance.init();
  // নোটিফিকেশন চালু করা; ব্যর্থ হলেও অ্যাপ খুলবে।
  await NotificationService.initialize();
  runApp(const SbdApp());
}

class SbdApp extends StatefulWidget {
  const SbdApp({super.key});

  @override
  State<SbdApp> createState() => _SbdAppState();
}

class _SbdAppState extends State<SbdApp> with WidgetsBindingObserver {
  bool _callScreenOpen = false;
  bool _wasBackgrounded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    CallService.instance.activeCall.addListener(_onActiveCallChanged);
    _initIdLinks();
  }

  /// আইডি লিংক (sbd://user/...) থেকে এলে সেই ব্যবহারকারীর কার্ড।
  Future<void> _initIdLinks() async {
    const channel = MethodChannel('sbd/share');
    channel.setMethodCallHandler((call) async {
      if (call.method == 'onLink') _handleIdLink(call.arguments as String?);
    });
    try {
      final link = await channel.invokeMethod<String>('getPendingLink');
      _handleIdLink(link);
    } catch (_) {}
  }

  void _handleIdLink(String? link) {
    if (link == null) return;
    final username = parseIdLink(link);
    if (username == null) return;
    if (Supabase.instance.client.auth.currentSession != null) {
      final context = navigatorKey.currentContext;
      if (context != null) showUserCard(context, username);
    } else {
      pendingIdUsername.value = username;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    CallService.instance.activeCall.removeListener(_onActiveCallChanged);
    super.dispose();
  }

  /// অ্যাপ পেছনে গিয়ে ফিরলেই আবার লক (অ্যাপ লক চালু থাকলে)।
  /// কল চললে লক হয় না, কল শেষ হলে লক পর্দা ফিরে আসে।
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _wasBackgrounded = true;
    } else if (state == AppLifecycleState.resumed && _wasBackgrounded) {
      _wasBackgrounded = false;
      AppLockService.instance.lockNow();
      PresenceService.instance.touch();
    }
  }

  /// কল শুরু হলে কলের পর্দা খোলে, শেষ হলে বন্ধ হয়।
  void _onActiveCallChanged() {
    final session = CallService.instance.activeCall.value;
    final navigator = navigatorKey.currentState;
    if (navigator == null) return;
    if (session != null && !_callScreenOpen) {
      _callScreenOpen = true;
      navigator
          .push(
            MaterialPageRoute(
              builder: (_) => CallScreen(session: session),
              fullscreenDialog: true,
            ),
          )
          .whenComplete(() => _callScreenOpen = false);
    } else if (session == null && _callScreenOpen) {
      _callScreenOpen = false;
      navigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AppLang>(
      valueListenable: LanguageService.instance.lang,
      builder: (context, lang, _) => ValueListenableBuilder<ThemeMode>(
        valueListenable: ThemeService.instance.mode,
        builder: (context, themeMode, _) => MaterialApp(
          locale: LanguageService.instance.locale,
          supportedLocales: const [Locale('bn'), Locale('en'), Locale('ar')],
          // delegate ছাড়া bn/ar locale-এ showDialog ব্যর্থ হতো
          // (ভাষা/থিম পিকার খুলত না) — v1.16.2-এ ঠিক।
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          title: 'SBD',
          debugShowCheckedModeBanner: false,
          navigatorKey: navigatorKey,
          themeMode: themeMode,
          theme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(seedColor: Colors.green),
          ),
          darkTheme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(
              seedColor: Colors.green,
              brightness: Brightness.dark,
            ),
          ),
          // লক পর্দা সবকিছুর ওপরে থাকে; তবে কল এলে কলের পর্দা
          // লক না খুলেই দেখা/ধরা যায়, কল শেষে লক ফিরে আসে।
          builder: (context, child) {
            return Directionality(
              textDirection: LanguageService.instance.isRtl
                  ? TextDirection.rtl
                  : TextDirection.ltr,
              child: ValueListenableBuilder<bool>(
                valueListenable: AppLockService.instance.locked,
                builder: (context, locked, _) {
                  return ValueListenableBuilder(
                    valueListenable: CallService.instance.activeCall,
                    builder: (context, activeCall, _) {
                      final showLock =
                          locked &&
                          activeCall == null &&
                          Supabase.instance.client.auth.currentSession != null;
                      return Stack(
                        children: [
                          ?child,
                          if (showLock)
                            const Positioned.fill(child: LockScreen()),
                        ],
                      );
                    },
                  );
                },
              ),
            );
          },
          home: const AuthGate(),
        ),
      ),
    );
  }
}

/// লগইন থাকলে হোম পর্দা, না থাকলে লগইন পর্দা দেখায়।
/// দুই ধাপ যাচাই চালু থাকলে কোড না দেওয়া পর্যন্ত হোম খোলে না।
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  String? _registeredUserId;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AuthState>(
      stream: Supabase.instance.client.auth.onAuthStateChange,
      builder: (context, snapshot) {
        final session =
            snapshot.data?.session ??
            Supabase.instance.client.auth.currentSession;
        if (session != null) {
          // দুই ধাপ যাচাই বাকি থাকলে আগে কোডের পর্দা।
          final aal = Supabase.instance.client.auth.mfa
              .getAuthenticatorAssuranceLevel();
          if (aal.nextLevel == AuthenticatorAssuranceLevels.aal2 &&
              aal.currentLevel != AuthenticatorAssuranceLevels.aal2) {
            return const MfaVerifyScreen();
          }
          // লগইন হলেই নোটিফিকেশনের অনুমতি ও টোকেন সেট করা হয়,
          // আর ইনকামিং কলের জন্য কান পাতা হয়।
          final pending = pendingIdUsername.value;
          if (pending != null) {
            pendingIdUsername.value = null;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) showUserCard(context, pending);
            });
          }
          if (_registeredUserId != session.user.id) {
            _registeredUserId = session.user.id;
            NotificationService.registerForCurrentUser();
            LanguageService.instance.syncToServer();
            PresenceService.instance.start(session.user.id);
            CallService.instance.initForCurrentUser();
          }
          return HomeScreen();
        }
        if (_registeredUserId != null) {
          _registeredUserId = null;
          CallService.instance.disposeForLogout();
          PresenceService.instance.stop();
        }
        return const LoginScreen();
      },
    );
  }
}
