import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:sbd/screens/chat_screen.dart';
import 'package:sbd/screens/login_screen.dart';
import 'package:sbd/time_format.dart';

void main() {
  testWidgets('Login screen shows Bengali login form', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: LoginScreen()));

    expect(find.text('SBD'), findsOneWidget);
    expect(find.text('লগইন করুন'), findsOneWidget);
    expect(find.text('ইমেইল'), findsOneWidget);
    expect(find.text('পাসওয়ার্ড'), findsOneWidget);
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
}
