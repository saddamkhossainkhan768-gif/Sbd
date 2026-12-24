import 'package:material_ui/material_ui.dart';

import '../language_service.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth_errors.dart';
import '../password_rules.dart';
import '../phone.dart';
import 'otp_screen.dart';

class SignupScreen extends StatefulWidget {
  const SignupScreen({super.key});

  @override
  State<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends State<SignupScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _usernameController = TextEditingController();
  final _emailController = TextEditingController();
  final _phoneController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _loading = false;
  String? _error;
  String _hint = passwordStrengthHint('');

  @override
  void dispose() {
    _nameController.dispose();
    _usernameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _createProfile(String userId) async {
    final phone = _phoneController.text.trim();
    await Supabase.instance.client.from('profiles').insert({
      'id': userId,
      'display_name': _nameController.text.trim(),
      'username': _usernameController.text.trim().toLowerCase(),
    });
    if (phone.isNotEmpty) {
      // ফোন নাম্বার গোপন টেবিলে থাকে, অন্যরা দেখতে পায় না।
      await Supabase.instance.client.from('user_phones').insert({
        'user_id': userId,
        'phone': normalizePhone(phone),
      });
    }
  }

  Future<void> _signup() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final client = Supabase.instance.client;
    final email = _emailController.text.trim();
    try {
      final response = await client.auth.signUp(
        email: email,
        password: _passwordController.text,
      );
      final user = response.user;
      if (user == null) {
        setState(
          () => _error = L.s('অ্যাকাউন্ট খোলা যায়নি। আবার চেষ্টা করুন।'),
        );
        return;
      }
      if (response.session == null) {
        // ইমেইল যাচাই দরকার: কোড বসানোর পর্দা খুলি।
        if (!mounted) return;
        final verified = await Navigator.of(context).push<bool>(
          MaterialPageRoute(
            builder: (_) => OtpScreen(email: email, type: OtpType.signup),
          ),
        );
        if (verified != true) {
          if (mounted) {
            setState(
              () => _error = L.s(
                'ইমেইল যাচাই শেষ হয়নি। লগইন পর্দা থেকে আবার কোড পাঠাতে পারবেন।',
              ),
            );
          }
          return;
        }
      }
      await _createProfile(user.id);
      // সফল হলে AuthGate হোম পর্দায় নিয়ে যাবে, এই পর্দা বন্ধ করি।
      if (mounted) Navigator.of(context).pop();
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
      appBar: AppBar(title: Text(L.s('নতুন অ্যাকাউন্ট'))),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  L.s('অ্যাকাউন্ট খুলুন'),
                  style: theme.textTheme.headlineMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                TextFormField(
                  controller: _nameController,
                  autofillHints: const [AutofillHints.name],
                  decoration: InputDecoration(
                    labelText: L.s('আপনার নাম'),
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return L.s('নাম লিখুন');
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _usernameController,
                  decoration: InputDecoration(
                    labelText: L.s('ব্যবহারকারীর নাম (ইংরেজিতে)'),
                    hintText: L.s('যেমন: saddam'),
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) {
                    final text = value?.trim() ?? '';
                    if (text.isEmpty) return L.s('ব্যবহারকারীর নাম লিখুন');
                    if (!RegExp(r'^[a-zA-Z0-9_]+$').hasMatch(text)) {
                      return L.s('শুধু ইংরেজি অক্ষর, সংখ্যা ও _ ব্যবহার করুন');
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _emailController,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  decoration: InputDecoration(
                    labelText: L.s('ইমেইল'),
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) {
                    final text = value?.trim() ?? '';
                    if (text.isEmpty) return L.s('ইমেইল লিখুন');
                    if (!text.contains('@')) return L.s('সঠিক ইমেইল লিখুন');
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _phoneController,
                  keyboardType: TextInputType.phone,
                  autofillHints: const [AutofillHints.telephoneNumber],
                  decoration: InputDecoration(
                    labelText: L.s('মোবাইল নাম্বার (ঐচ্ছিক)'),
                    hintText: L.s('যেমন: 01712345678'),
                    helperText: L.s('দিলে নাম্বার দিয়েও লগইন করা যাবে'),
                    border: OutlineInputBorder(),
                  ),
                  validator: validateOptionalPhone,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _passwordController,
                  obscureText: true,
                  autofillHints: const [AutofillHints.newPassword],
                  decoration: InputDecoration(
                    labelText: L.s('পাসওয়ার্ড'),
                    border: const OutlineInputBorder(),
                    helperText: _hint,
                  ),
                  validator: validatePassword,
                  onChanged: (value) =>
                      setState(() => _hint = passwordStrengthHint(value)),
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
                  onPressed: _loading ? null : _signup,
                  child: _loading
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(L.s('অ্যাকাউন্ট খুলুন')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
