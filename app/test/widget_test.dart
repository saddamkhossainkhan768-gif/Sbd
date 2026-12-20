import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:sbd/screens/login_screen.dart';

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
}
