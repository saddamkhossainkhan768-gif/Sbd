import 'package:image_picker/image_picker.dart';

import '../language_service.dart';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app_lock.dart';
import '../auth_errors.dart';
import '../notifications.dart';
import '../presence.dart';
import '../password_rules.dart';
import '../phone.dart';
import '../profiles.dart';
import '../theme_service.dart';
import '../widgets/user_avatar.dart';
import 'blocked_list_screen.dart';
import 'reports_admin_screen.dart';
import 'two_factor_screen.dart';

/// সেটিংস (v1.14.0): অ্যাকাউন্ট, নিরাপত্তা (অ্যাপ লক, দুই ধাপ
/// যাচাই), গোপনীয়তা, নোটিফিকেশন, অ্যাপ সম্পর্কে আর বিপদ এলাকা।
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  Map<String, dynamic>? _profile;
  bool _loading = true;
  bool _uploading = false;
  bool _busy = false;
  String? _error;
  bool _notifyMessages = true;
  bool _notifyCalls = true;
  bool _notifySound = true;
  bool _notifyVibration = true;
  bool _loginAlerts = true;
  bool _appLockEnabled = false;
  bool _twoFactorEnabled = false;
  List<Map<String, dynamic>> _devices = [];

  SupabaseClient get _client => Supabase.instance.client;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final me = _client.auth.currentUser;
    if (me == null) return;
    try {
      final row = await _client
          .from('profiles')
          .select('display_name, username, privacy_photo, privacy_presence')
          .eq('id', me.id)
          .maybeSingle();
      final avatarRows = await fetchProfilesByIds([me.id]);
      final phoneRow = await _client
          .from('user_phones')
          .select('phone')
          .eq('user_id', me.id)
          .maybeSingle();
      final settings = await _client
          .from('user_settings')
          .select(
            'notify_messages, notify_calls, notify_sound, '
            'notify_vibration, login_alerts',
          )
          .eq('user_id', me.id)
          .maybeSingle();
      if (row != null) {
        row['avatar_url'] = avatarRows.isEmpty
            ? null
            : avatarRows.first['avatar_url'];
        row['phone'] = phoneRow?['phone'];
      }
      final deviceRows = await _client
          .from('user_devices')
          .select('device_key, device_name, platform, last_active_at')
          .eq('user_id', me.id)
          .order('last_active_at', ascending: false);
      var twoFactor = false;
      try {
        final factors = await _client.auth.mfa.listFactors();
        twoFactor = factors.totp.isNotEmpty;
      } catch (_) {
        twoFactor = false;
      }
      if (mounted) {
        setState(() {
          _appLockEnabled = AppLockService.instance.enabled.value;
          _twoFactorEnabled = twoFactor;
          _profile = row;
          _devices = [
            for (final d in deviceRows) Map<String, dynamic>.from(d as Map),
          ];
          _notifyMessages = settings?['notify_messages'] as bool? ?? true;
          _notifyCalls = settings?['notify_calls'] as bool? ?? true;
          _notifySound = settings?['notify_sound'] as bool? ?? true;
          _notifyVibration = settings?['notify_vibration'] as bool? ?? true;
          _loginAlerts = settings?['login_alerts'] as bool? ?? true;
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

  Future<void> _saveSetting(String column, bool value) async {
    final me = _client.auth.currentUser;
    if (me == null) return;
    try {
      await _client.from('user_settings').upsert({
        'user_id': me.id,
        column: value,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      });
      await NotificationService.refreshSettings();
    } catch (e) {
      _snack(bengaliAuthError(e));
      await _load();
    }
  }

  Future<void> _editName() async {
    final me = _client.auth.currentUser;
    if (me == null) return;
    final controller = TextEditingController(
      text: _profile?['display_name'] as String? ?? '',
    );
    final formKey = GlobalKey<FormState>();
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(L.s('নাম বদলান')),
        content: Form(
          key: formKey,
          child: TextFormField(
            controller: controller,
            decoration: InputDecoration(labelText: L.s('আপনার নাম')),
            validator: (value) => (value == null || value.trim().isEmpty)
                ? L.s('নাম লিখুন')
                : null,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(L.s('বাতিল')),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.of(dialogContext).pop(true);
              }
            },
            child: Text(L.s('সংরক্ষণ করুন')),
          ),
        ],
      ),
    );
    if (saved != true || !mounted) return;
    try {
      final name = controller.text.trim();
      await _client
          .from('profiles')
          .update({'display_name': name})
          .eq('id', me.id);
      if (mounted) {
        setState(() => _profile = {...?_profile, 'display_name': name});
      }
      _snack(L.s('নাম সংরক্ষণ করা হয়েছে।'));
    } catch (e) {
      _snack(bengaliAuthError(e));
    }
  }

  Future<void> _pickAndUpload() async {
    final me = _client.auth.currentUser;
    if (me == null || _uploading) return;
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 512,
      maxHeight: 512,
      imageQuality: 80,
    );
    if (picked == null) return;
    setState(() => _uploading = true);
    try {
      final bytes = await picked.readAsBytes();
      final storage = _client.storage.from('avatars');
      final path =
          '${me.id}/avatar_${DateTime.now().millisecondsSinceEpoch}.jpg';
      await storage.uploadBinary(
        path,
        bytes,
        fileOptions: FileOptions(contentType: 'image/jpeg', upsert: true),
      );
      final url = path;
      await _client
          .from('profiles')
          .update({'avatar_url': url})
          .eq('id', me.id);
      if (mounted) {
        setState(() => _profile = {...?_profile, 'avatar_url': url});
      }
      _snack(L.s('প্রোফাইলের ছবি বদলানো হয়েছে।'));
    } catch (e) {
      _snack(bengaliAuthError(e));
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _editPhone() async {
    final me = _client.auth.currentUser;
    if (me == null) return;
    final controller = TextEditingController(
      text: _profile?['phone'] as String? ?? '',
    );
    final formKey = GlobalKey<FormState>();
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(L.s('মোবাইল নাম্বার')),
        content: Form(
          key: formKey,
          child: TextFormField(
            controller: controller,
            keyboardType: TextInputType.phone,
            autofillHints: [AutofillHints.telephoneNumber],
            decoration: InputDecoration(
              labelText: L.s('মোবাইল নাম্বার'),
              hintText: L.s('যেমন: 01712345678'),
              helperText: L.s('খালি রাখলে নাম্বার মুছে যাবে'),
            ),
            validator: validateOptionalPhone,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(L.s('বাতিল')),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.of(dialogContext).pop(true);
              }
            },
            child: Text(L.s('সংরক্ষণ করুন')),
          ),
        ],
      ),
    );
    if (saved != true || !mounted) return;
    final text = controller.text.trim();
    final phone = text.isEmpty ? null : normalizePhone(text);
    try {
      if (phone == null) {
        await _client.from('user_phones').delete().eq('user_id', me.id);
      } else {
        await _client.from('user_phones').upsert({
          'user_id': me.id,
          'phone': phone,
        });
      }
      if (mounted) {
        setState(() => _profile = {...?_profile, 'phone': phone});
      }
      _snack(L.s('মোবাইল নাম্বার সংরক্ষণ করা হয়েছে।'));
    } catch (e) {
      _snack(bengaliAuthError(e));
    }
  }

  Future<void> _editPrivacy() async {
    final me = _client.auth.currentUser;
    if (me == null) return;
    final options = {
      'everyone': L.s('সবাই'),
      'contacts': L.s('শুধু পরিচিতরা (যাদের সঙ্গে চ্যাট আছে)'),
      'nobody': L.s('কেউ না'),
    };
    var selected = _profile?['privacy_photo'] as String? ?? 'everyone';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(L.s('ছবি কে দেখতে পারবে')),
          content: RadioGroup<String>(
            groupValue: selected,
            onChanged: (value) =>
                setDialogState(() => selected = value ?? selected),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final entry in options.entries)
                  RadioListTile<String>(
                    value: entry.key,
                    title: Text(entry.value),
                    contentPadding: EdgeInsets.zero,
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(L.s('বাতিল')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(L.s('সংরক্ষণ করুন')),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await _client
          .from('profiles')
          .update({'privacy_photo': selected})
          .eq('id', me.id);
      if (mounted) {
        setState(() => _profile = {...?_profile, 'privacy_photo': selected});
      }
      _snack(L.s('গোপনীয়তা সেটিং সংরক্ষণ করা হয়েছে।'));
    } catch (e) {
      _snack(bengaliAuthError(e));
    }
  }

  Future<void> _editPresencePrivacy() async {
    final me = _client.auth.currentUser;
    if (me == null) return;
    final options = {
      'everyone': L.s('সবাই'),
      'contacts': L.s('শুধু পরিচিতরা (যাদের সঙ্গে চ্যাট আছে)'),
      'nobody': L.s('কেউ না'),
    };
    var selected = _profile?['privacy_presence'] as String? ?? 'everyone';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(L.s('অনলাইন অবস্থা কে দেখতে পারবে')),
          content: RadioGroup<String>(
            groupValue: selected,
            onChanged: (value) =>
                setDialogState(() => selected = value ?? selected),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final entry in options.entries)
                  RadioListTile<String>(
                    value: entry.key,
                    title: Text(entry.value),
                    contentPadding: EdgeInsets.zero,
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(L.s('বাতিল')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(L.s('সংরক্ষণ করুন')),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await _client
          .from('profiles')
          .update({'privacy_presence': selected})
          .eq('id', me.id);
      if (mounted) {
        setState(() => _profile = {...?_profile, 'privacy_presence': selected});
      }
      _snack(L.s('গোপনীয়তা সেটিং সংরক্ষণ করা হয়েছে।'));
    } catch (e) {
      _snack(bengaliAuthError(e));
    }
  }

  String get _presenceLabel {
    switch (_profile?['privacy_presence'] as String?) {
      case 'contacts':
        return L.s('শুধু পরিচিতরা');
      case 'nobody':
        return L.s('কেউ না');
      default:
        return L.s('সবাই');
    }
  }

  Future<void> _logoutEverywhere() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(L.s('সব জায়গা থেকে লগআউট')),
        content: Text(
          L.s(
            'সব ফোন ও ডিভাইস থেকে লগআউট হয়ে যাবে, এই ফোন থেকেও। আবার ঢুকতে পাসওয়ার্ড লাগবে।',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(L.s('বাতিল')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(L.s('লগআউট করুন')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _client.auth.signOut(scope: SignOutScope.global);
    } catch (e) {
      _snack(bengaliAuthError(e));
    }
  }

  String get _privacyLabel {
    switch (_profile?['privacy_photo'] as String?) {
      case 'contacts':
        return L.s('শুধু পরিচিতরা');
      case 'nobody':
        return L.s('কেউ না');
      default:
        return L.s('সবাই');
    }
  }

  /// বর্তমান পাসওয়ার্ড আবার যাচাই করে নতুন পাসওয়ার্ড বসায়।
  Future<void> _changePassword() async {
    final me = _client.auth.currentUser;
    final email = me?.email;
    if (me == null || email == null) return;
    final currentController = TextEditingController();
    final newController = TextEditingController();
    final confirmController = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(L.s('পাসওয়ার্ড বদলান')),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: currentController,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: L.s('বর্তমান পাসওয়ার্ড'),
                ),
                validator: (value) => (value == null || value.isEmpty)
                    ? L.s('বর্তমান পাসওয়ার্ড লিখুন')
                    : null,
              ),
              TextFormField(
                controller: newController,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: L.s('নতুন পাসওয়ার্ড'),
                  helperText: L.s('কমপক্ষে ৮ অক্ষর, একটি অক্ষর ও একটি সংখ্যা'),
                ),
                validator: validatePassword,
              ),
              TextFormField(
                controller: confirmController,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: L.s('নতুন পাসওয়ার্ড আবার লিখুন'),
                ),
                validator: (value) => value != newController.text
                    ? L.s('দুটি পাসওয়ার্ড মিলছে না')
                    : null,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(L.s('বাতিল')),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.of(dialogContext).pop(true);
              }
            },
            child: Text(L.s('বদলান')),
          ),
        ],
      ),
    );
    if (saved != true || !mounted || _busy) return;
    setState(() => _busy = true);
    try {
      await _client.auth.signInWithPassword(
        email: email,
        password: currentController.text,
      );
      await _client.auth.updateUser(
        UserAttributes(password: newController.text),
      );
      _snack(L.s('পাসওয়ার্ড বদলানো হয়েছে।'));
    } catch (e) {
      _snack(bengaliAuthError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// ৪ সংখ্যার PIN নেওয়ার ডায়ালগ (দুবার লিখে নিশ্চিত)।
  Future<String?> _askNewPin(String title) async {
    final pinController = TextEditingController();
    final confirmController = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: pinController,
                keyboardType: TextInputType.number,
                obscureText: true,
                maxLength: 4,
                decoration: InputDecoration(
                  labelText: L.s('৪ সংখ্যার PIN'),
                  counterText: '',
                ),
                validator: (value) => AppLockService.isValidPin(value ?? '')
                    ? null
                    : L.s('ঠিক ৪টি সংখ্যা লিখুন'),
              ),
              TextFormField(
                controller: confirmController,
                keyboardType: TextInputType.number,
                obscureText: true,
                maxLength: 4,
                decoration: InputDecoration(
                  labelText: L.s('PIN আবার লিখুন'),
                  counterText: '',
                ),
                validator: (value) => value != pinController.text
                    ? L.s('দুটি PIN মিলছে না')
                    : null,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(L.s('বাতিল')),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.of(dialogContext).pop(true);
              }
            },
            child: Text(L.s('সংরক্ষণ করুন')),
          ),
        ],
      ),
    );
    return saved == true ? pinController.text : null;
  }

  /// বর্তমান PIN বা ফিঙ্গারপ্রিন্ট দিয়ে যাচাই (লক বন্ধ/PIN বদলাতে)।
  Future<bool> _verifyAppLock() async {
    final service = AppLockService.instance;
    if (await service.deviceAuthAvailable()) {
      if (await service.authenticateDevice(L.s('যাচাই করুন'))) return true;
    }
    if (!mounted) return false;
    final controller = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(L.s('বর্তমান PIN লিখুন')),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          obscureText: true,
          maxLength: 4,
          decoration: InputDecoration(
            labelText: L.s('৪ সংখ্যার PIN'),
            counterText: '',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(L.s('বাতিল')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(L.s('যাচাই করুন')),
          ),
        ],
      ),
    );
    if (saved != true) return false;
    final ok = await service.verifyPin(controller.text);
    if (!ok) _snack(L.s('ভুল PIN।'));
    return ok;
  }

  Future<void> _toggleAppLock(bool value) async {
    if (_busy) return;
    if (value) {
      final pin = await _askNewPin(L.s('অ্যাপ লকের PIN বসান'));
      if (pin == null || !mounted) return;
      await AppLockService.instance.enable(pin);
      if (mounted) setState(() => _appLockEnabled = true);
      _snack(L.s('অ্যাপ লক চালু হয়েছে।'));
    } else {
      if (!await _verifyAppLock() || !mounted) return;
      await AppLockService.instance.disable();
      if (mounted) setState(() => _appLockEnabled = false);
      _snack(L.s('অ্যাপ লক বন্ধ করা হয়েছে।'));
    }
  }

  Future<void> _changeAppLockPin() async {
    if (_busy) return;
    if (!await _verifyAppLock() || !mounted) return;
    final pin = await _askNewPin(L.s('নতুন PIN বসান'));
    if (pin == null || !mounted) return;
    await AppLockService.instance.changePin(pin);
    _snack(L.s('PIN বদলানো হয়েছে।'));
  }

  Future<void> _logout() async {
    await NotificationService.clearForCurrentUser();
    await _client.auth.signOut();
    if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
  }

  /// বিপদ এলাকা: পাসওয়ার্ড + "মুছুন" লিখে নিশ্চিত করলে
  /// delete-account ফাংশন নিজের অ্যাকাউন্টই মুছে দেয়।
  Future<void> _deleteAccount() async {
    final me = _client.auth.currentUser;
    final email = me?.email;
    if (me == null || email == null) return;
    final passwordController = TextEditingController();
    final confirmController = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(L.s('অ্যাকাউন্ট মুছুন')),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                L.s(
                  'অ্যাকাউন্ট মুছলে আপনার প্রোফাইল, মেসেজ, ছবি, ভয়েস মেসেজ ও কল হিস্ট্রি স্থায়ীভাবে মুছে যাবে। এটা ফেরত আনা যাবে না।',
                ),
              ),
              SizedBox(height: 16),
              TextFormField(
                controller: passwordController,
                obscureText: true,
                decoration: InputDecoration(labelText: L.s('আপনার পাসওয়ার্ড')),
                validator: (value) => (value == null || value.isEmpty)
                    ? L.s('পাসওয়ার্ড লিখুন')
                    : null,
              ),
              TextFormField(
                controller: confirmController,
                decoration: InputDecoration(
                  labelText: L.s('নিশ্চিত করতে "মুছুন" লিখুন'),
                ),
                validator: (value) => value?.trim() != L.s('মুছুন')
                    ? L.s('ঠিকমতো "মুছুন" লিখুন')
                    : null,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(L.s('বাতিল')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.of(dialogContext).pop(true);
              }
            },
            child: Text(L.s('স্থায়ীভাবে মুছুন')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _busy) return;
    setState(() => _busy = true);
    try {
      await _client.auth.signInWithPassword(
        email: email,
        password: passwordController.text,
      );
      final response = await _client.functions.invoke('delete-account');
      if (response.status != 200) {
        throw Exception('delete failed: ${response.status}');
      }
      await _client.auth.signOut();
      if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
    } catch (e) {
      _snack(bengaliAuthError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _chooseTheme() async {
    final options = {
      ThemeMode.light: L.s('হালকা'),
      ThemeMode.dark: L.s('গাঢ়'),
      ThemeMode.system: L.s('সিস্টেম'),
    };
    var selected = ThemeService.instance.mode.value;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(L.s('থিম')),
          content: RadioGroup<ThemeMode>(
            groupValue: selected,
            onChanged: (value) =>
                setDialogState(() => selected = value ?? selected),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final entry in options.entries)
                  RadioListTile<ThemeMode>(
                    value: entry.key,
                    title: Text(entry.value),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(L.s('বাতিল')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(L.s('ঠিক আছে')),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true) {
      await ThemeService.instance.setMode(selected);
    }
  }

  Widget _sectionTitle(String title) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
      child: Text(
        title,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.primary,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final me = _client.auth.currentUser;
    final displayName = _profile?['display_name'] as String? ?? '';
    final username = _profile?['username'] as String? ?? '';
    return Scaffold(
      appBar: AppBar(title: Text(L.s('সেটিংস'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      onPressed: () {
                        setState(() => _loading = true);
                        _load();
                      },
                      icon: const Icon(Icons.refresh),
                      label: Text(L.s('আবার চেষ্টা করুন')),
                    ),
                  ],
                ),
              ),
            )
          : ListView(
              children: [
                const SizedBox(height: 16),
                Center(
                  child: UserAvatar(
                    displayName: displayName,
                    avatarUrl: _profile?['avatar_url'] as String?,
                    radius: 48,
                  ),
                ),
                const SizedBox(height: 8),
                Center(
                  child: Text(displayName, style: theme.textTheme.titleMedium),
                ),
                Center(
                  child: Text(
                    '@$username',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                _sectionTitle(L.s('অ্যাকাউন্ট')),
                ListTile(
                  leading: const Icon(Icons.person_outline),
                  title: Text(L.s('নাম বদলান')),
                  subtitle: Text(displayName),
                  trailing: const Icon(Icons.edit_outlined),
                  onTap: _editName,
                ),
                ListTile(
                  leading: const Icon(Icons.photo_camera_outlined),
                  title: Text(L.s('ছবি বদলান')),
                  subtitle: Text(
                    _uploading ? L.s('ছবি উঠছে...') : L.s('প্রোফাইলের ছবি'),
                  ),
                  trailing: _uploading
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.edit_outlined),
                  onTap: _uploading ? null : _pickAndUpload,
                ),
                ListTile(
                  leading: const Icon(Icons.mail_outline),
                  title: Text(L.s('ইমেইল')),
                  subtitle: Text(me?.email ?? ''),
                ),
                ListTile(
                  leading: const Icon(Icons.phone_outlined),
                  title: Text(L.s('মোবাইল নাম্বার')),
                  subtitle: Text(
                    (_profile?['phone'] as String?)?.isNotEmpty == true
                        ? _profile!['phone'] as String
                        : L.s(
                            'দেওয়া হয়নি — দিলে নাম্বার দিয়েও লগইন করা যাবে',
                          ),
                  ),
                  trailing: const Icon(Icons.edit_outlined),
                  onTap: _editPhone,
                ),
                ListTile(
                  leading: const Icon(Icons.key_outlined),
                  title: Text(L.s('পাসওয়ার্ড বদলান')),
                  subtitle: Text(L.s('বর্তমান পাসওয়ার্ড দিয়ে যাচাই করে')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _busy ? null : _changePassword,
                ),
                ListTile(
                  leading: const Icon(Icons.logout),
                  title: Text(L.s('লগআউট')),
                  onTap: _logout,
                ),
                _sectionTitle(L.s('নিরাপত্তা')),
                SwitchListTile(
                  secondary: const Icon(Icons.lock_outline),
                  title: Text(L.s('অ্যাপ লক')),
                  subtitle: Text(
                    L.s('ফিঙ্গারপ্রিন্ট বা ৪ সংখ্যার PIN ছাড়া অ্যাপ খুলবে না'),
                  ),
                  value: _appLockEnabled,
                  onChanged: _busy ? null : _toggleAppLock,
                ),
                if (_appLockEnabled)
                  ListTile(
                    leading: const Icon(Icons.pin_outlined),
                    title: Text(L.s('অ্যাপ লকের PIN বদলান')),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _busy ? null : _changeAppLockPin,
                  ),
                ListTile(
                  leading: const Icon(Icons.verified_user_outlined),
                  title: Text(L.s('দুই ধাপ যাচাই')),
                  subtitle: Text(
                    _twoFactorEnabled
                        ? L.s('চালু আছে — লগইনে Authenticator কোড লাগে')
                        : L.s('বন্ধ আছে — পাসওয়ার্ডের পর কোডও লাগবে'),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const TwoFactorScreen(),
                      ),
                    );
                    await _load();
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.lock_outlined),
                  title: Text(L.s('এন্ড-টু-এন্ড এনক্রিপশন')),
                  subtitle: Text(
                    L.s('লেখা, ছবি ও ভয়েস শুধু প্রাপকের ফোনেই পড়া যায়'),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => showDialog<void>(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: Text(L.s('এন্ড-টু-এন্ড এনক্রিপশন')),
                      content: SingleChildScrollView(
                        child: Text(
                          L.s(
                            'লেখা মেসেজ, ছবি ও ভয়েস মেসেজ আপনার ফোনেই এনক্রিপ্ট হয়ে যায় এবং শুধু প্রাপকদের ফোনেই খোলে — গ্রুপ চ্যাটেও। সার্ভার মেসেজ পড়তে পারে না, শুধু এনক্রিপ্ট করা রূপটা দেখে।\n\nচ্যাটের ওপরে তালা চিহ্ন থাকলে এনক্রিপশন চালু। কেউ পুরোনো সংস্করণে থাকলে মেসেজ সাধারণভাবে যাবে এবং চ্যাটে তা জানানো হবে।\n\nফোন বদলালে বা অ্যাপ মুছে আবার বসালে পুরোনো এনক্রিপ্টেড মেসেজ, ছবি ও ভয়েস আর পড়া যাবে না, কারণ চাবি শুধু এই ফোনেই থাকে।',
                          ),
                        ),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: Text(L.s('বুঝেছি')),
                        ),
                      ],
                    ),
                  ),
                ),
                _sectionTitle(L.s('গোপনীয়তা')),
                ListTile(
                  leading: const Icon(Icons.lock_outline),
                  title: Text(L.s('ছবি কে দেখতে পারবে')),
                  subtitle: Text(_privacyLabel),
                  trailing: const Icon(Icons.edit_outlined),
                  onTap: _editPrivacy,
                ),
                ListTile(
                  leading: const Icon(Icons.circle_outlined),
                  title: Text(L.s('অনলাইন অবস্থা কে দেখতে পারবে')),
                  subtitle: Text(_presenceLabel),
                  trailing: const Icon(Icons.edit_outlined),
                  onTap: _editPresencePrivacy,
                ),
                ListTile(
                  leading: const Icon(Icons.block_outlined),
                  title: Text(L.s('ব্লক করা তালিকা')),
                  subtitle: Text(
                    L.s('ব্লক করা ব্যবহারকারীদের দেখুন ও ব্লক তুলুন'),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const BlockedListScreen(),
                    ),
                  ),
                ),
                _sectionTitle(L.s('ডিভাইসসমূহ')),
                for (final device in _devices)
                  ListTile(
                    leading: const Icon(Icons.phone_android_outlined),
                    title: Text(
                      (device['device_name'] as String?)?.trim().isNotEmpty ==
                              true
                          ? device['device_name'] as String
                          : L.s('অজানা ডিভাইস'),
                    ),
                    subtitle: Text(
                      [
                        if (device['device_key'] ==
                            PresenceService.instance.deviceKey)
                          L.s('এই ডিভাইস'),
                        if (presenceLabel(device['last_active_at']) != null)
                          L.f('শেষ সক্রিয় {0}', [
                            presenceLabel(device['last_active_at']),
                          ]),
                      ].join(' • '),
                    ),
                  ),
                ListTile(
                  leading: const Icon(Icons.logout_outlined),
                  title: Text(L.s('সব জায়গা থেকে লগআউট')),
                  subtitle: Text(
                    L.s(
                      'সব ফোন ও ডিভাইস থেকে লগআউট হয়ে যাবে, এই ফোন থেকেও। আবার ঢুকতে পাসওয়ার্ড লাগবে।',
                    ),
                  ),
                  onTap: _logoutEverywhere,
                ),
                _sectionTitle(L.s('নোটিফিকেশন')),
                SwitchListTile(
                  secondary: const Icon(Icons.chat_bubble_outline),
                  title: Text(L.s('মেসেজ নোটিফিকেশন')),
                  subtitle: Text(
                    L.s('বন্ধ থাকলে নতুন মেসেজের নোটিফিকেশন আসবে না'),
                  ),
                  value: _notifyMessages,
                  onChanged: (value) {
                    setState(() => _notifyMessages = value);
                    _saveSetting('notify_messages', value);
                  },
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.call_outlined),
                  title: Text(L.s('কল নোটিফিকেশন')),
                  subtitle: Text(
                    L.s(
                      'বন্ধ থাকলে অ্যাপ বন্ধ অবস্থায় কলের নোটিফিকেশন আসবে না',
                    ),
                  ),
                  value: _notifyCalls,
                  onChanged: (value) {
                    setState(() => _notifyCalls = value);
                    _saveSetting('notify_calls', value);
                  },
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.volume_up_outlined),
                  title: Text(L.s('শব্দ')),
                  subtitle: Text(L.s('অ্যাপ খোলা থাকলে নোটিফিকেশনের শব্দ')),
                  value: _notifySound,
                  onChanged: (value) {
                    setState(() => _notifySound = value);
                    _saveSetting('notify_sound', value);
                  },
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.vibration),
                  title: Text(L.s('ভাইব্রেশন')),
                  subtitle: Text(L.s('অ্যাপ খোলা থাকলে নোটিফিকেশনে কাঁপুনি')),
                  value: _notifyVibration,
                  onChanged: (value) {
                    setState(() => _notifyVibration = value);
                    _saveSetting('notify_vibration', value);
                  },
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.mark_email_unread_outlined),
                  title: Text(L.s('লগইন সতর্কবার্তা')),
                  subtitle: Text(
                    L.s('নতুন ফোন বা ডিভাইসে লগইন হলে ইমেইলে জানানো হবে'),
                  ),
                  value: _loginAlerts,
                  onChanged: (value) {
                    setState(() => _loginAlerts = value);
                    _saveSetting('login_alerts', value);
                  },
                ),
                _sectionTitle(L.s('থিম')),
                ValueListenableBuilder<ThemeMode>(
                  valueListenable: ThemeService.instance.mode,
                  builder: (context, mode, _) => ListTile(
                    leading: const Icon(Icons.brightness_6_outlined),
                    title: Text(L.s('থিম')),
                    subtitle: Text(ThemeService.instance.label),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _chooseTheme,
                  ),
                ),
                ValueListenableBuilder<AppLang>(
                  valueListenable: LanguageService.instance.lang,
                  builder: (context, lang, _) => ListTile(
                    leading: const Icon(Icons.language_outlined),
                    title: Text(L.s('ভাষা')),
                    subtitle: Text(LanguageService.instance.label),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => showLanguagePicker(context),
                  ),
                ),
                _sectionTitle(L.s('অ্যাপ সম্পর্কে')),
                ListTile(
                  leading: Icon(Icons.info_outline),
                  title: Text(L.s('SBD সম্পর্কে')),
                  subtitle: Text(
                    L.s(
                      'SBD একটি যোগাযোগ অ্যাপ — চ্যাট, গ্রুপ, ছবি, ভয়েস মেসেজ, ভয়েস ও ভিডিও কল।',
                    ),
                  ),
                ),
                ListTile(
                  leading: Icon(Icons.apps_outlined),
                  title: Text(L.s('ভার্সন')),
                  subtitle: Text(L.s('SBD ভার্সন ১.২১.০')),
                ),
                // রিপোর্ট অ্যাডমিন: শুধু অ্যাডমিন অ্যাকাউন্টে দেখায়;
                // সার্ভারেও RLS দিয়ে শুধু ওই অ্যাকাউন্টের অধিকার।
                if (_profile?['username'] == 'saddam') ...[
                  _sectionTitle(L.s('অ্যাডমিন')),
                  ListTile(
                    leading: const Icon(Icons.flag_outlined),
                    title: Text(L.s('রিপোর্টসমূহ')),
                    subtitle: Text(
                      L.s('ব্যবহারকারীদের রিপোর্ট দেখুন ও সমাধান করুন'),
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const ReportsAdminScreen(),
                      ),
                    ),
                  ),
                ],
                _sectionTitle(L.s('বিপদ এলাকা')),
                ListTile(
                  leading: Icon(
                    Icons.delete_forever_outlined,
                    color: theme.colorScheme.error,
                  ),
                  title: Text(
                    L.s('অ্যাকাউন্ট মুছুন'),
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                  subtitle: Text(
                    L.s('প্রোফাইল, মেসেজ ও সব তথ্য স্থায়ীভাবে মুছে যাবে'),
                  ),
                  onTap: _busy ? null : _deleteAccount,
                ),
                const SizedBox(height: 32),
              ],
            ),
    );
  }
}
