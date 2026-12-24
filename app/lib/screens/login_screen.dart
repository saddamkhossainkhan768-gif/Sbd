import 'package:material_ui/material_ui.dart';

import '../language_service.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth_errors.dart';
import 'forgot_password_screen.dart';
import 'otp_screen.dart';
import 'signup_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _identifierController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _loading = false;
  String? _error;
  // ইমেইল যাচাই বাকি থাকলে নতুন কোড পাঠানোর বাটন দেখাই।
  String? _unconfirmedEmail;

  @override
  void dispose() {
    _identifierController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (!_formKey.currentState!.validate()) return;
    final identifier = _identifierController.text.trim();
    setState(() {
      _loading = true;
      _error = null;
      _unconfirmedEmail = null;
    });
    final client = Supabase.instance.client;
    try {
      // @ থাকলে ইমেইল; না হলে ইউজারনেম/নাম্বার থেকে ইমেইল বের করি।
      var email = identifier;
      if (!identifier.contains('@')) {
        final resolved = await client.rpc(
          'resolve_login_email',
          params: {'identifier': identifier},
        );
        if (resolved is! String || resolved.isEmpty) {
          if (mounted) {
            setState(
              () => _error = L.s(
                'এই ইউজারনেম বা নাম্বারে কোনো অ্যাকাউন্ট পাওয়া যায়নি।',
              ),
            );
          }
          return;
        }
        email = resolved;
      }
      await client.auth.signInWithPassword(
        email: email,
        password: _passwordController.text,
      );
      // সফল হলে AuthGate নিজে নিজে হোম পর্দায় নিয়ে যাবে।
    } catch (e) {
      if (mounted) {
        setState(() => _error = bengaliAuthError(e));
        if (e is AuthException &&
            e.message.toLowerCase().contains('email not confirmed') &&
            identifier.contains('@')) {
          setState(() => _unconfirmedEmail = identifier);
        }
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _resendConfirmation() async {
    final email = _unconfirmedEmail;
    if (email == null) return;
    setState(() => _loading = true);
    try {
      await Supabase.instance.client.auth.resend(
        type: OtpType.signup,
        email: email,
      );
      if (!mounted) return;
      await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => OtpScreen(email: email, type: OtpType.signup),
        ),
      );
    } catch (e) {
      if (mounted) setState(() => _error = bengaliAuthError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('SBD'),
        actions: [
          IconButton(
            icon: const Icon(Icons.language_outlined),
            tooltip: L.s('ভাষা'),
            onPressed: () => showLanguagePicker(context),
          ),
        ],
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(
                  Icons.chat_bubble_outline,
                  size: 64,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(height: 16),
                Text(
                  L.s('লগইন করুন'),
                  style: theme.textTheme.headlineMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                TextFormField(
                  controller: _identifierController,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.username],
                  decoration: InputDecoration(
                    labelText: L.s('ইমেইল, ইউজারনেম বা মোবাইল নাম্বার'),
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) {
                    final text = value?.trim() ?? '';
                    if (text.isEmpty) {
                      return L.s('ইমেইল, ইউজারনেম বা মোবাইল নাম্বার লিখুন');
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _passwordController,
                  obscureText: true,
                  autofillHints: const [AutofillHints.password],
                  decoration: InputDecoration(
                    labelText: L.s('পাসওয়ার্ড'),
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) {
                    if (value == null || value.isEmpty) {
                      return L.s('পাসওয়ার্ড লিখুন');
                    }
                    return null;
                  },
                ),
                if (_error != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    _error!,
                    style: TextStyle(color: theme.colorScheme.error),
                    textAlign: TextAlign.center,
                  ),
                ],
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: _loading ? null : _login,
                  child: _loading
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(L.s('লগইন')),
                ),
                if (_unconfirmedEmail != null) ...[
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: _loading ? null : _resendConfirmation,
                    child: Text(L.s('নতুন যাচাই কোড পাঠান')),
                  ),
                ],
                const SizedBox(height: 12),
                TextButton(
                  onPressed: _loading
                      ? null
                      : () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const ForgotPasswordScreen(),
                          ),
                        ),
                  child: Text(L.s('পাসওয়ার্ড ভুলে গেছেন?')),
                ),
                TextButton(
                  onPressed: _loading
                      ? null
                      : () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const SignupScreen(),
                          ),
                        ),
                  child: Text(L.s('অ্যাকাউন্ট নেই? নতুন অ্যাকাউন্ট খুলুন')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
