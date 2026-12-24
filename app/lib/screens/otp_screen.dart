import 'dart:async';

import '../language_service.dart';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth_errors.dart';
import '../time_format.dart';

/// ইমেইলে পাঠানো ৬ সংখ্যার কোড বসানোর পর্দা।
/// সফল হলে Navigator.pop(true) করে; ব্যর্থ/বাতিলে false/null।
/// type: OtpType.signup (নতুন অ্যাকাউন্ট) বা OtpType.recovery (পাসওয়ার্ড রিসেট)।
class OtpScreen extends StatefulWidget {
  const OtpScreen({super.key, required this.email, required this.type});

  final String email;
  final OtpType type;

  @override
  State<OtpScreen> createState() => _OtpScreenState();
}

class _OtpScreenState extends State<OtpScreen> {
  final _codeController = TextEditingController();
  bool _loading = false;
  String? _error;
  String? _message;
  int _cooldown = 60;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _startCooldown();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _codeController.dispose();
    super.dispose();
  }

  void _startCooldown() {
    _timer?.cancel();
    setState(() => _cooldown = 60);
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() => _cooldown--);
      if (_cooldown <= 0) timer.cancel();
    });
  }

  Future<void> _verify() async {
    final code = _codeController.text.trim();
    if (code.length != 6) {
      setState(() => _error = L.s('ইমেইলে পাঠানো ৬ সংখ্যার কোডটি লিখুন।'));
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _message = null;
    });
    try {
      await Supabase.instance.client.auth.verifyOTP(
        email: widget.email,
        token: code,
        type: widget.type,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = bengaliAuthError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _resend() async {
    if (_cooldown > 0 || _loading) return;
    setState(() {
      _loading = true;
      _error = null;
      _message = null;
    });
    try {
      final auth = Supabase.instance.client.auth;
      if (widget.type == OtpType.recovery) {
        await auth.resetPasswordForEmail(widget.email);
      } else {
        await auth.resend(type: OtpType.signup, email: widget.email);
      }
      if (mounted) {
        setState(() => _message = L.s('নতুন কোড পাঠানো হয়েছে। ইমেইল দেখুন।'));
        _startCooldown();
      }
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
      appBar: AppBar(title: Text(L.s('ইমেইল যাচাই'))),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(
                Icons.mark_email_read_outlined,
                size: 64,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(height: 16),
              Text(
                L.s('কোডটি লিখুন'),
                style: theme.textTheme.headlineMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                L.f(
                  '{0} ঠিকানায় ৬ সংখ্যার কোড পাঠানো হয়েছে। ইমেইল খুলে কোডটি এখানে বসান। কোড না এলে স্প্যাম ফোল্ডার দেখুন।',
                  [widget.email],
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              TextField(
                controller: _codeController,
                keyboardType: TextInputType.number,
                maxLength: 6,
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineMedium,
                autofillHints: const [AutofillHints.oneTimeCode],
                decoration: InputDecoration(
                  labelText: L.s('৬ সংখ্যার কোড'),
                  border: OutlineInputBorder(),
                  counterText: '',
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 16),
                Text(
                  _error!,
                  style: TextStyle(color: theme.colorScheme.error),
                  textAlign: TextAlign.center,
                ),
              ],
              if (_message != null) ...[
                const SizedBox(height: 16),
                Text(
                  _message!,
                  style: TextStyle(color: theme.colorScheme.primary),
                  textAlign: TextAlign.center,
                ),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _loading ? null : _verify,
                child: _loading
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(L.s('যাচাই করুন')),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: (_loading || _cooldown > 0) ? null : _resend,
                child: Text(
                  _cooldown > 0
                      ? L.f('আবার কোড পাঠান ({0} সেকেন্ড পরে)', [
                          bengaliDigits(_cooldown.toString()),
                        ])
                      : L.s('আবার কোড পাঠান'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
