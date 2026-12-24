import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sbd/language_service.dart';

void main() {
  testWidgets('ভাষা সারিতে ট্যাপ -> পিকার খোলে, English বাছলে বদলায়', (
    tester,
  ) async {
    LanguageService.instance.lang.value = AppLang.bn;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('bn'),
        supportedLocales: const [Locale('bn'), Locale('en'), Locale('ar')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Builder(
          builder: (context) => Scaffold(
            body: ValueListenableBuilder<AppLang>(
              valueListenable: LanguageService.instance.lang,
              builder: (context, lang, _) => ListTile(
                leading: const Icon(Icons.language_outlined),
                title: Text(L.s('ভাষা')),
                subtitle: Text(LanguageService.instance.label),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => showLanguagePicker(context),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('ভাষা'));
    await tester.pumpAndSettle();
    expect(find.text('English'), findsOneWidget);
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(LanguageService.instance.lang.value, AppLang.en);
    expect(find.text('Language'), findsOneWidget);
    LanguageService.instance.lang.value = AppLang.bn;
  });

  testWidgets('থিম সারিতে ট্যাপ -> ডায়ালগ খোলে (bn locale)', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('bn'),
        supportedLocales: const [Locale('bn'), Locale('en'), Locale('ar')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Builder(
          builder: (context) => Scaffold(
            body: ListTile(
              title: Text(L.s('থিম')),
              onTap: () => showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                  title: Text(L.s('থিম')),
                  content: Text(L.s('গাঢ়')),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('থিম'));
    await tester.pumpAndSettle();
    expect(find.text('গাঢ়'), findsOneWidget);
  });
}
// থিম-ধাঁচের ডায়ালগ সারিও bn locale-এ খুলতে হবে (একই মূল কারণ)।
