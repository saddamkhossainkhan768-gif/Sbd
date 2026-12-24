import 'package:material_ui/material_ui.dart';

import '../language_service.dart';

import '../time_format.dart';

/// ১:১ চ্যাটের ভেতরে দেখানো একটা কল এন্ট্রি (Messenger/imo ধাঁচে)।
class ChatCallEntry {
  const ChatCallEntry({
    required this.id,
    required this.isOutgoing,
    required this.isVideo,
    required this.status,
    required this.createdAt,
    this.answeredAt,
    this.endedAt,
  });

  final String id;

  /// আমি কল করেছিলাম কিনা (false হলে আসা কল)।
  final bool isOutgoing;
  final bool isVideo;

  /// ringing / accepted / rejected / ended / missed
  final String status;
  final DateTime createdAt;
  final DateTime? answeredAt;
  final DateTime? endedAt;

  /// আসা কল না ধরা হলে মিসকল।
  bool get isMissed => status == 'missed' && !isOutgoing;

  /// কথা বলার দৈর্ঘ্য; পুরোনো কলে answered_at না থাকলে null।
  Duration? get talkDuration {
    final answered = answeredAt;
    final ended = endedAt;
    if (answered == null || ended == null) return null;
    final duration = ended.difference(answered);
    return duration.isNegative ? null : duration;
  }

  /// এন্ট্রির মূল লেখা, যেমন "ভয়েস কল • ২:৩৫" বা "মিসকল"।
  String get label {
    final kind = isVideo ? L.s('ভিডিও কল') : L.s('ভয়েস কল');
    return switch (status) {
      'missed' => isOutgoing ? L.s('কল করেছেন • কেউ ধরেননি') : L.s('মিসকল'),
      'rejected' =>
        isOutgoing ? L.s('কল কেটে দেওয়া হয়েছে') : L.s('আপনি কেটে দিয়েছেন'),
      'ringing' => L.f('{0} বাজছে…', [kind]),
      'accepted' => L.f('{0} • কথা চলছে…', [kind]),
      _ =>
        talkDuration == null
            ? kind
            : '$kind • ${formatDurationBengali(talkDuration!)}',
    };
  }
}

/// চ্যাট টাইমলাইনের মাঝখানে কল এন্ট্রি: গোল আইকনসহ ছোট পিল,
/// নিচে সময়। চাপ দিলে একই ধরনের কল আবার হয়।
class ChatCallEntryTile extends StatelessWidget {
  const ChatCallEntryTile({super.key, required this.entry, this.onTap});

  final ChatCallEntry entry;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final missed = entry.isMissed;
    final accent = missed ? colors.error : colors.primary;
    return Center(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: colors.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(20),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(20),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircleAvatar(
                    radius: 16,
                    backgroundColor: accent.withValues(alpha: 0.15),
                    child: Icon(
                      missed
                          ? Icons.call_missed
                          : entry.isVideo
                          ? Icons.videocam_outlined
                          : Icons.call_outlined,
                      size: 18,
                      color: accent,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        entry.label,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: missed ? colors.error : null,
                        ),
                      ),
                      Text(
                        formatCallHistoryTime(entry.createdAt.toLocal()),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
