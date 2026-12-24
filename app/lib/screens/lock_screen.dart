import 'package:material_ui/material_ui.dart';

import '../language_service.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../app_lock.dart';
import '../notifications.dart';
import '../time_format.dart';

/// অ্যাপ লক পর্দা (v1.14.0): ফিঙ্গারপ্রিন্ট/ফেস নিজে নিজে চায়,
/// না হলে ৪ সংখ্যার PIN প্যাড।
class LockScreen extends StatefulWidget {
  const LockScreen({super.key});

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  String _pin = '';
  String? _error;
  bool _checking = false;
  int _wrongCount = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _tryDeviceAuth());
  }

  Future<void> _tryDeviceAuth() async {
    final service = AppLockService.instance;
    if (!await service.deviceAuthAvailable()) return;
    final ok = await service.authenticateDevice(L.s('SBD খুলতে যাচাই করুন'));
    if (ok && mounted) service.unlock();
  }

  Future<void> _onDigit(String digit) async {
    if (_checking || _pin.length >= 4) return;
    setState(() {
      _pin += digit;
      _error = null;
    });
    if (_pin.length < 4) return;
    setState(() => _checking = true);
    final ok = await AppLockService.instance.verifyPin(_pin);
    if (!mounted) return;
    if (ok) {
      AppLockService.instance.unlock();
      return;
    }
    _wrongCount++;
    setState(() {
      _pin = '';
      _checking = false;
      _error = _wrongCount >= 5
          ? L.s(
              'অনেকবার ভুল PIN দেওয়া হয়েছে। ফিঙ্গারপ্রিন্ট দিয়ে খুলুন, নাহলে নিচ থেকে লগআউট করে আবার লগইন করুন।',
            )
          : L.s('ভুল PIN। আবার চেষ্টা করুন।');
    });
  }

  void _onBackspace() {
    if (_pin.isEmpty) return;
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  /// PIN ভুলে গেলে: লগআউট করে অ্যাপ লক বন্ধ হয়,
  /// আবার ঢুকতে অ্যাকাউন্টের পাসওয়ার্ড লাগবে।
  Future<void> _logoutEscape() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(L.s('লগআউট করবেন?')),
        content: Text(
          L.s(
            'লগআউট করলে অ্যাপ লক বন্ধ হয়ে যাবে। আবার ঢুকতে আপনার অ্যাকাউন্টের পাসওয়ার্ড লাগবে।',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(L.s('বাতিল')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(L.s('লগআউট')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await NotificationService.clearForCurrentUser();
    await AppLockService.instance.disable();
    await Supabase.instance.client.auth.signOut();
  }

  Widget _pinButton(String label, VoidCallback? onTap) {
    return SizedBox(
      width: 72,
      height: 72,
      child: OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          shape: const CircleBorder(),
          padding: EdgeInsets.zero,
        ),
        child: Text(label, style: const TextStyle(fontSize: 24)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface,
      child: SafeArea(
        child: Column(
          children: [
            const Spacer(),
            Icon(
              Icons.lock_outline,
              size: 56,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(L.s('SBD লক করা আছে'), style: theme.textTheme.headlineSmall),
            const SizedBox(height: 8),
            Text(L.s('ফিঙ্গারপ্রিন্ট দিন অথবা ৪ সংখ্যার PIN লিখুন')),
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < 4; i++)
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 8),
                    width: 16,
                    height: 16,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i < _pin.length
                          ? theme.colorScheme.primary
                          : theme.colorScheme.surfaceContainerHighest,
                      border: Border.all(
                        color: theme.colorScheme.outlineVariant,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 48,
              child: _error == null
                  ? null
                  : Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 32),
                      child: Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                    ),
            ),
            for (final row in const [
              ['1', '2', '3'],
              ['4', '5', '6'],
              ['7', '8', '9'],
            ])
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (final digit in row)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: _pinButton(
                          bengaliDigits(digit),
                          _checking ? null : () => _onDigit(digit),
                        ),
                      ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: SizedBox(
                      width: 72,
                      height: 72,
                      child: IconButton(
                        onPressed: _tryDeviceAuth,
                        icon: const Icon(Icons.fingerprint, size: 36),
                        tooltip: L.s('ফিঙ্গারপ্রিন্ট'),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: _pinButton(
                      bengaliDigits('0'),
                      _checking ? null : () => _onDigit('0'),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: SizedBox(
                      width: 72,
                      height: 72,
                      child: IconButton(
                        onPressed: _onBackspace,
                        icon: const Icon(Icons.backspace_outlined, size: 28),
                        tooltip: L.s('মুছুন'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const Spacer(),
            TextButton(
              onPressed: _logoutEscape,
              child: Text(L.s('PIN ভুলে গেছেন? লগআউট করুন')),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}
