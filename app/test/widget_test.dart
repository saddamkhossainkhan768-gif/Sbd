import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:sbd/calls/call_service.dart';
import 'package:sbd/screens/call_history_screen.dart';
import 'package:sbd/screens/call_screen.dart';
import 'package:sbd/screens/chat_screen.dart';
import 'package:sbd/screens/login_screen.dart';
import 'package:sbd/time_format.dart';
import 'package:sbd/widgets/chat_call_entry.dart';

void main() {
  testWidgets('Login screen shows Bengali login form', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: LoginScreen()));

    expect(find.text('SBD'), findsOneWidget);
    expect(find.text('লগইন করুন'), findsOneWidget);
    expect(find.text('ইমেইল, ইউজারনেম বা মোবাইল নাম্বার'), findsOneWidget);
    expect(find.text('পাসওয়ার্ড'), findsOneWidget);
    expect(find.text('পাসওয়ার্ড ভুলে গেছেন?'), findsOneWidget);
    expect(find.text('অ্যাকাউন্ট নেই? নতুন অ্যাকাউন্ট খুলুন'), findsOneWidget);
  });

  testWidgets('Message bubble shows text and time', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MessageBubble(
            text: 'আসসালামু আলাইকুম',
            isMine: true,
            timeLabel: '১৬:০৫',
          ),
        ),
      ),
    );

    expect(find.text('আসসালামু আলাইকুম'), findsOneWidget);
    expect(find.text('১৬:০৫'), findsOneWidget);
    // না পড়া নিজের মেসেজে এক টিক।
    expect(find.text('✓'), findsOneWidget);
  });

  testWidgets('Read message bubble shows double tick', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MessageBubble(
            text: 'পড়া হয়েছে',
            isMine: true,
            timeLabel: '১৬:০৬',
            isRead: true,
          ),
        ),
      ),
    );

    expect(find.text('✓✓'), findsOneWidget);
  });

  test('Chat list time formatting in Bengali', () {
    final now = DateTime(2026, 12, 20, 17, 0);
    expect(
      formatChatListTime(DateTime(2026, 12, 20, 16, 5), now: now),
      '১৬:০৫',
    );
    expect(
      formatChatListTime(DateTime(2026, 12, 19, 9, 30), now: now),
      'গতকাল',
    );
    expect(
      formatChatListTime(DateTime(2026, 12, 1, 9, 30), now: now),
      '১/১২/২০২৬',
    );
  });

  testWidgets('Incoming call screen shows accept and reject', (
    WidgetTester tester,
  ) async {
    final session = CallSession(
      callId: 'test-call',
      otherUserId: 'other',
      otherName: 'abir hossain',
      isCaller: false,
      phase: CallPhase.incomingRinging,
    );
    await tester.pumpWidget(MaterialApp(home: CallScreen(session: session)));

    expect(find.text('abir hossain'), findsOneWidget);
    expect(find.text('ভয়েস কল আসছে'), findsOneWidget);
    expect(find.text('ধরুন'), findsOneWidget);
    expect(find.text('কেটে দিন'), findsOneWidget);
  });

  testWidgets('Incoming video call screen says video call', (
    WidgetTester tester,
  ) async {
    final session = CallSession(
      callId: 'test-video-call',
      otherUserId: 'other',
      otherName: 'abir hossain',
      isCaller: false,
      isVideo: true,
      phase: CallPhase.incomingRinging,
    );
    await tester.pumpWidget(MaterialApp(home: CallScreen(session: session)));

    expect(find.text('ভিডিও কল আসছে'), findsOneWidget);
    expect(find.text('ধরুন'), findsOneWidget);
    expect(find.text('কেটে দিন'), findsOneWidget);
    // ভিডিও কলে ডিফল্টে লাউডস্পিকার।
    expect(session.speakerOn, isTrue);
  });

  test('Voice message duration formatting in Bengali', () {
    expect(formatDurationBengali(const Duration(seconds: 5)), '০:০৫');
    expect(formatDurationBengali(const Duration(seconds: 83)), '১:২৩');
    expect(formatDurationBengali(const Duration(minutes: 2)), '২:০০');
  });

  testWidgets('Voice message bubble shows play button and duration', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MessageBubble(
            text: '',
            isMine: false,
            timeLabel: '১৬:০৭',
            audioPath: 'user/123.m4a',
            audioDurationMs: 12000,
          ),
        ),
      ),
    );

    expect(find.byIcon(Icons.play_arrow), findsOneWidget);
    expect(find.text('🎤 ০:১২'), findsOneWidget);
  });

  test('Call duration and history time formatting in Bengali', () {
    expect(
      formatDurationBengali(const Duration(minutes: 2, seconds: 35)),
      '২:৩৫',
    );
    expect(
      formatDurationBengali(const Duration(hours: 1, minutes: 2, seconds: 3)),
      '১:০২:০৩',
    );
    final now = DateTime(2026, 12, 22, 20, 0);
    expect(
      formatCallHistoryTime(DateTime(2026, 12, 22, 19, 33), now: now),
      'আজ ৭:৩৩ PM',
    );
    expect(
      formatCallHistoryTime(DateTime(2026, 12, 21, 9, 5), now: now),
      'গতকাল ৯:০৫ AM',
    );
    expect(
      formatCallHistoryTime(DateTime(2026, 12, 1, 9, 5), now: now),
      '১/১২/২০২৬ ৯:০৫ AM',
    );
  });

  testWidgets('Call history tile shows missed call in Bengali', (
    WidgetTester tester,
  ) async {
    final entry = CallHistoryEntry(
      otherUserId: 'other',
      otherName: 'abir hossain',
      isOutgoing: false,
      isVideo: false,
      status: 'missed',
      createdAt: DateTime.now(),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: CallHistoryTile(entry: entry)),
      ),
    );

    expect(find.text('abir hossain'), findsOneWidget);
    expect(find.textContaining('মিসকল'), findsOneWidget);
    expect(find.byIcon(Icons.call), findsOneWidget);
    expect(find.byIcon(Icons.videocam), findsOneWidget);
    expect(find.byIcon(Icons.call_missed), findsOneWidget);
  });

  testWidgets('Call history tile shows talk duration', (
    WidgetTester tester,
  ) async {
    final answered = DateTime(2026, 12, 22, 19, 30);
    final entry = CallHistoryEntry(
      otherUserId: 'other',
      otherName: 'abir hossain',
      isOutgoing: true,
      isVideo: true,
      status: 'ended',
      createdAt: DateTime(2026, 12, 22, 19, 29),
      answeredAt: answered,
      endedAt: answered.add(const Duration(minutes: 2, seconds: 35)),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: CallHistoryTile(entry: entry)),
      ),
    );

    expect(find.textContaining('২:৩৫'), findsOneWidget);
    expect(find.byIcon(Icons.videocam_outlined), findsOneWidget);
  });

  testWidgets('Chat call entry shows duration and time', (
    WidgetTester tester,
  ) async {
    final answered = DateTime(2026, 12, 22, 19, 51);
    final entry = ChatCallEntry(
      id: 'c1',
      isOutgoing: true,
      isVideo: false,
      status: 'ended',
      createdAt: DateTime(2026, 12, 22, 19, 50),
      answeredAt: answered,
      endedAt: answered.add(const Duration(minutes: 2, seconds: 35)),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ChatCallEntryTile(entry: entry)),
      ),
    );

    expect(find.text('ভয়েস কল • ২:৩৫'), findsOneWidget);
    expect(find.byIcon(Icons.call_outlined), findsOneWidget);
  });

  testWidgets('Chat call entry shows missed call in red', (
    WidgetTester tester,
  ) async {
    final entry = ChatCallEntry(
      id: 'c2',
      isOutgoing: false,
      isVideo: true,
      status: 'missed',
      createdAt: DateTime(2026, 12, 22, 19, 51),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ChatCallEntryTile(entry: entry)),
      ),
    );

    expect(find.text('মিসকল'), findsOneWidget);
    expect(find.byIcon(Icons.call_missed), findsOneWidget);
    final label = tester.widget<Text>(find.text('মিসকল'));
    expect(label.style?.color, isNotNull);
  });

  test('Chat call entry labels for unanswered and rejected', () {
    final at = DateTime(2026, 12, 22, 19, 51);
    expect(
      ChatCallEntry(
        id: 'c3',
        isOutgoing: true,
        isVideo: false,
        status: 'missed',
        createdAt: at,
      ).label,
      'কল করেছেন • কেউ ধরেননি',
    );
    expect(
      ChatCallEntry(
        id: 'c4',
        isOutgoing: true,
        isVideo: true,
        status: 'rejected',
        createdAt: at,
      ).label,
      'কল কেটে দেওয়া হয়েছে',
    );
    // পুরোনো কল: answered_at নেই, দৈর্ঘ্য দেখাবে না।
    expect(
      ChatCallEntry(
        id: 'c5',
        isOutgoing: false,
        isVideo: true,
        status: 'ended',
        createdAt: at,
        endedAt: at.add(const Duration(minutes: 3)),
      ).label,
      'ভিডিও কল',
    );
  });
}
