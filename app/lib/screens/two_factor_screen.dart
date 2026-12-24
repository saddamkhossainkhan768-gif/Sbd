import 'package:flutter/services.dart';

import '../language_service.dart';

import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth_errors.dart';
import '../notifications.dart';

/// দুই ধাপ যাচাই (2FA/TOTP, v1.14.0): Authenticator অ্যাপের
/// ৬ সংখ্যার কোড ছাড়া লগইন সম্পূর্ণ হয় না।
class TwoFactorScreen extends StatefulWidget {
  const TwoFactorScreen({super.key});

  @override
  State<TwoFactorScreen> createState() => _TwoFactorScreenState();
}

class _TwoFactorScreenState extends State<TwoFactorScreen> {
  bool _loading = true;
  bool _busy = false;
  String? _error;
  Factor? _verifiedFactor;
  AuthMFAEnrollResponse? _enrolling;
  final _codeController = TextEditingController();

  SupabaseClient get _client => Supabase.instance.client;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final factors = await _client.auth.mfa.listFactors();
      if (mounted) {
        setState(() {
          _verifiedFactor = factors.totp.isEmpty ? null : factors.totp.first;
          _loading = false;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = bengaliAuthError(e);
          _loading = false;
        });
      }
    }
  }

  void _snack(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _startEnroll() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // আগের অসমাপ্ত (unverified) factor থাকলে মুছে নতুন করে শুরু।
      final factors = await _client.auth.mfa.listFactors();
      for (final factor in factors.all) {
        if (factor.factorType == FactorType.totp &&
            factor.status != FactorStatus.verified) {
          await _client.auth.mfa.unenroll(factor.id);
        }
      }
      final response = await _client.auth.mfa.enroll(
        factorType: FactorType.totp,
        issuer: 'SBD',
        friendlyName: 'SBD',
      );
      if (mounted) setState(() => _enrolling = response);
    } catch (e) {
      if (mounted) setState(() => _error = bengaliAuthError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmEnroll() async {
    final enrolling = _enrolling;
    final code = _codeController.text.trim();
    if (enrolling == null || _busy) return;
    if (code.length != 6) {
      setState(
        () => _error = L.s('Authenticator অ্যাপের ৬ সংখ্যার কোড লিখুন।'),
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _client.auth.mfa.challengeAndVerify(
        factorId: enrolling.id,
        code: code,
      );
      _codeController.clear();
      if (mounted) setState(() => _enrolling = null);
      _snack(L.s('দুই ধাপ যাচাই চালু হয়েছে।'));
      await _load();
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = L.s(
            'কোড মিলছে না। Authenticator অ্যাপে নতুন কোড দেখে আবার লিখুন।',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancelEnroll() async {
    final enrolling = _enrolling;
    if (enrolling == null) return;
    setState(() => _enrolling = null);
    _codeController.clear();
    try {
      await _client.auth.mfa.unenroll(enrolling.id);
    } catch (_) {
      // অসমাপ্ত factor থেকে গেলেও পরের বার চালুর আগে মুছে ফেলা হয়।
    }
  }

  /// বন্ধ করতে হলে আগে কোড দিয়ে aal2 যাচাই, তারপর unenroll।
  Future<void> _disable() async {
    final factor = _verifiedFactor;
    if (factor == null || _busy) return;
    final controller = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(L.s('দুই ধাপ যাচাই বন্ধ করবেন?')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              L.s(
                'বন্ধ করলে শুধু পাসওয়ার্ড দিয়েই লগইন করা যাবে। নিশ্চিত করতে Authenticator অ্যাপের কোড লিখুন।',
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: controller,
              keyboardType: TextInputType.number,
              maxLength: 6,
              decoration: InputDecoration(
                labelText: L.s('৬ সংখ্যার কোড'),
                border: OutlineInputBorder(),
                counterText: '',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(L.s('বাতিল')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(L.s('বন্ধ করুন')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _client.auth.mfa.challengeAndVerify(
        factorId: factor.id,
        code: controller.text.trim(),
      );
      await _client.auth.mfa.unenroll(factor.id);
      _snack(L.s('দুই ধাপ যাচাই বন্ধ করা হয়েছে।'));
      await _load();
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = L.s(
            'কোড মিলছে না, তাই বন্ধ করা যায়নি। আবার চেষ্টা করুন।',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final enrolling = _enrolling;
    return Scaffold(
      appBar: AppBar(title: Text(L.s('দুই ধাপ যাচাই'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Icon(
                  Icons.verified_user_outlined,
                  size: 56,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(height: 16),
                Text(
                  _verifiedFactor != null
                      ? L.s('দুই ধাপ যাচাই চালু আছে')
                      : L.s('দুই ধাপ যাচাই বন্ধ আছে'),
                  style: theme.textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  L.s(
                    'চালু থাকলে পাসওয়ার্ডের পর Authenticator অ্যাপের ৬ সংখ্যার কোডও লাগবে। পাসওয়ার্ড অন্য কেউ জেনে গেলেও কোড ছাড়া আপনার অ্যাকাউন্টে ঢুকতে পারবে না।',
                  ),
                  textAlign: TextAlign.center,
                ),
                if (_error != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ],
                const SizedBox(height: 24),
                if (enrolling != null) ...[
                  Text(
                    L.s(
                      '১. Google Authenticator বা এমন অ্যাপে এই QR কোড স্ক্যান করুন। স্ক্যান না হলে নিচের গোপন চাবিটা হাতে লিখে যোগ করুন।',
                    ),
                  ),
                  const SizedBox(height: 16),
                  Center(
                    child: Container(
                      color: Colors.white,
                      padding: const EdgeInsets.all(12),
                      child: QrImageView(
                        data: enrolling.totp?.uri ?? '',
                        size: 200,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(L.s('গোপন চাবি (নিরাপদ জায়গায় লিখে রাখুন):')),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: SelectableText(
                          enrolling.totp?.secret ?? '',
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 16,
                            letterSpacing: 1.2,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.copy_outlined),
                        tooltip: L.s('কপি করুন'),
                        onPressed: () async {
                          await Clipboard.setData(
                            ClipboardData(text: enrolling.totp?.secret ?? ''),
                          );
                          _snack(L.s('গোপন চাবি কপি করা হয়েছে।'));
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    L.s(
                      'সাবধান: Authenticator অ্যাপ বা এই চাবি হারালে নিজে লগইন করতে পারবেন না। চাবিটা কাগজে লিখে নিরাপদ জায়গায় রাখুন, কারো সঙ্গে ভাগ করবেন না।',
                    ),
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                  const SizedBox(height: 24),
                  Text(L.s('২. Authenticator অ্যাপে দেখানো কোড লিখুন:')),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _codeController,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 24, letterSpacing: 8),
                    decoration: InputDecoration(
                      labelText: L.s('৬ সংখ্যার কোড'),
                      border: OutlineInputBorder(),
                      counterText: '',
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: _busy ? null : _confirmEnroll,
                    child: Text(
                      _busy
                          ? L.s('যাচাই হচ্ছে...')
                          : L.s('যাচাই করে চালু করুন'),
                    ),
                  ),
                  TextButton(
                    onPressed: _busy ? null : _cancelEnroll,
                    child: Text(L.s('বাতিল')),
                  ),
                ] else if (_verifiedFactor != null) ...[
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _disable,
                    icon: const Icon(Icons.lock_open_outlined),
                    label: Text(L.s('দুই ধাপ যাচাই বন্ধ করুন')),
                  ),
                ] else ...[
                  FilledButton.icon(
                    onPressed: _busy ? null : _startEnroll,
                    icon: const Icon(Icons.verified_user_outlined),
                    label: Text(
                      _busy ? L.s('অপেক্ষা করুন...') : L.s('চালু করুন'),
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}

/// লগইনের পর কোড চাওয়ার পর্দা (aal1 থেকে aal2)।
class MfaVerifyScreen extends StatefulWidget {
  const MfaVerifyScreen({super.key});

  @override
  State<MfaVerifyScreen> createState() => _MfaVerifyScreenState();
}

class _MfaVerifyScreenState extends State<MfaVerifyScreen> {
  final _codeController = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    final code = _codeController.text.trim();
    if (code.length != 6) {
      setState(
        () => _error = L.s('Authenticator অ্যাপের ৬ সংখ্যার কোড লিখুন।'),
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final client = Supabase.instance.client;
      final factors = await client.auth.mfa.listFactors();
      if (factors.totp.isEmpty) {
        // factor নেই অথচ পর্দা এসেছে — সেশন রিফ্রেশ হলেই ঠিক হবে।
        await client.auth.refreshSession();
        return;
      }
      await client.auth.mfa.challengeAndVerify(
        factorId: factors.totp.first.id,
        code: code,
      );
      // সফল হলে AuthGate নিজে নিজে হোম পর্দায় নিয়ে যাবে।
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = L.s(
            'কোড মিলছে না। Authenticator অ্যাপে নতুন কোড দেখে আবার লিখুন।',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _logout() async {
    await NotificationService.clearForCurrentUser();
    await Supabase.instance.client.auth.signOut();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('SBD')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(
                Icons.verified_user_outlined,
                size: 64,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(height: 16),
              Text(
                L.s('দুই ধাপ যাচাই'),
                style: theme.textTheme.headlineMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                L.s('Authenticator অ্যাপে SBD-র ৬ সংখ্যার কোড লিখুন।'),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              TextField(
                controller: _codeController,
                keyboardType: TextInputType.number,
                maxLength: 6,
                textAlign: TextAlign.center,
                autofocus: true,
                style: const TextStyle(fontSize: 24, letterSpacing: 8),
                decoration: InputDecoration(
                  labelText: L.s('৬ সংখ্যার কোড'),
                  border: OutlineInputBorder(),
                  counterText: '',
                ),
                onSubmitted: (_) => _busy ? null : _verify(),
              ),
              if (_error != null) ...[
                const SizedBox(height: 16),
                Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _busy ? null : _verify,
                child: Text(_busy ? L.s('যাচাই হচ্ছে...') : L.s('যাচাই করুন')),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: _busy ? null : _logout,
                child: Text(L.s('লগআউট করুন')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
