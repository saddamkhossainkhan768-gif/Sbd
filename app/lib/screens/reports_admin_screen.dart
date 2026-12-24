import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth_errors.dart';
import '../language_service.dart';
import '../profiles.dart';
import '../time_format.dart';

/// রিপোর্ট অ্যাডমিন পর্দা (v1.20.0): শুধু অ্যাডমিন অ্যাকাউন্ট
/// (username 'saddam') সেটিংসে এই পর্দা দেখে। সার্ভারে RLS-এও
/// শুধু ওই অ্যাকাউন্টের uid সব রিপোর্ট পড়তে/মুছতে পারে
/// (schema_v22), অন্য কেউ এই পর্দায় এলেও কিছু দেখতে পাবে না।
class ReportsAdminScreen extends StatefulWidget {
  const ReportsAdminScreen({super.key});

  @override
  State<ReportsAdminScreen> createState() => _ReportsAdminScreenState();
}

class _ReportsAdminScreenState extends State<ReportsAdminScreen> {
  List<Map<String, dynamic>> _reports = [];
  Map<String, Map<String, dynamic>> _profiles = {};
  bool _loading = true;
  String? _error;

  SupabaseClient get _client => Supabase.instance.client;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await _client
          .from('reports')
          .select('id, reporter_id, reported_id, reason, details, created_at')
          .order('created_at', ascending: false);
      final reports = [
        for (final row in rows) Map<String, dynamic>.from(row as Map),
      ];
      final ids = <String>{
        for (final r in reports) ...[
          r['reporter_id'] as String,
          r['reported_id'] as String,
        ],
      };
      final profiles = await fetchProfilesMap(ids);
      if (mounted) {
        setState(() {
          _reports = reports;
          _profiles = profiles;
          _loading = false;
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

  String _nameOf(String id) {
    final profile = _profiles[id];
    final name = (profile?['display_name'] as String?)?.trim();
    final username = profile?['username'] as String?;
    if (name != null && name.isNotEmpty) {
      return username == null ? name : '$name (@$username)';
    }
    return username == null ? L.s('অজানা ব্যবহারকারী') : '@$username';
  }

  Future<void> _resolve(Map<String, dynamic> report) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(L.s('রিপোর্ট সমাধান হয়েছে?')),
        content: Text(
          L.s('এই রিপোর্টটি মুছে ফেলা হবে। এই কাজ ফেরানো যাবে না।'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(L.s('বাতিল')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(L.s('সমাধান হয়েছে, মুছুন')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await _client.from('reports').delete().eq('id', report['id']);
      if (mounted) {
        setState(() => _reports.removeWhere((r) => r['id'] == report['id']));
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(L.s('রিপোর্ট মুছে ফেলা হয়েছে।'))),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(bengaliAuthError(e))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(L.s('রিপোর্টসমূহ'))),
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
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _load,
                      child: Text(L.s('আবার চেষ্টা করুন')),
                    ),
                  ],
                ),
              ),
            )
          : _reports.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  L.s('কোনো রিপোর্ট নেই।'),
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(vertical: 8),
                itemCount: _reports.length,
                itemBuilder: (context, index) {
                  final report = _reports[index];
                  final createdAt = DateTime.tryParse(
                    report['created_at'] as String? ?? '',
                  )?.toLocal();
                  final details = (report['details'] as String?)?.trim();
                  return Card(
                    margin: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    child: ListTile(
                      leading: const Icon(Icons.flag_outlined),
                      title: Text(
                        L.f('{0}-এর বিরুদ্ধে রিপোর্ট', [
                          _nameOf(report['reported_id'] as String),
                        ]),
                      ),
                      subtitle: Text(
                        [
                          L.f('কারণ: {0}', [report['reason'] ?? '']),
                          L.f('রিপোর্ট করেছেন: {0}', [
                            _nameOf(report['reporter_id'] as String),
                          ]),
                          if (createdAt != null)
                            formatCallHistoryTime(createdAt),
                          if (details != null && details.isNotEmpty) details,
                        ].join('\n'),
                      ),
                      trailing: IconButton(
                        icon: const Icon(Icons.check_circle_outline),
                        tooltip: L.s('সমাধান হয়েছে, মুছুন'),
                        onPressed: () => _resolve(report),
                      ),
                    ),
                  );
                },
              ),
            ),
    );
  }
}
