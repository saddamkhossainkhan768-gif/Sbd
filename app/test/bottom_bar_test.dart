import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sbd/language_service.dart';
import 'package:sbd/screens/home_screen.dart';

void main() {
  testWidgets('ট্যাব বার: ৩ ভাষা × হালকা/গাঢ় — আইকন ও লেখা দৃশ্যমান', (
    tester,
  ) async {
    addTearDown(() => LanguageService.instance.lang.value = AppLang.bn);
    for (final lang in AppLang.values) {
      LanguageService.instance.lang.value = lang;
      for (final brightness in Brightness.values) {
        var tapped = -1;
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              useMaterial3: true,
              colorScheme: ColorScheme.fromSeed(
                seedColor: Colors.green,
                brightness: brightness,
              ),
            ),
            home: Directionality(
              textDirection: lang == AppLang.ar
                  ? TextDirection.rtl
                  : TextDirection.ltr,
              child: Scaffold(
                bottomNavigationBar: SbdBottomBar(
                  selectedIndex: 0,
                  onDestinationSelected: (i) => tapped = i,
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        // চারটি আইকন ও চারটি লেবেলই আছে ও পর্দার ভিতরে।
        expect(find.byType(Icon), findsNWidgets(4));
        expect(find.byType(Text), findsNWidgets(4));
        for (final element in find.byType(Icon).evaluate()) {
          final rect = tester.getRect(find.byWidget(element.widget));
          expect(rect.height, greaterThan(0));
          expect(rect.bottom, lessThanOrEqualTo(600));
        }
        await tester.tap(find.byIcon(Icons.person_outline));
        expect(tapped, 3);
      }
    }
  });
}
