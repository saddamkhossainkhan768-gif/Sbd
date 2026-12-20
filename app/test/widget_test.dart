import 'package:flutter_test/flutter_test.dart';

import 'package:sbd/main.dart';

void main() {
  testWidgets('Home screen shows SBD placeholder', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const SbdApp());

    expect(find.text('SBD'), findsOneWidget);
    expect(find.text('SBD তৈরি হচ্ছে'), findsOneWidget);
  });
}
