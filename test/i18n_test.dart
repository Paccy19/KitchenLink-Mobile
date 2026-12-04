import 'package:flutter/material.dart' hide Text;
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenlink_mobile/i18n/kl_text.dart';
import 'package:kitchenlink_mobile/i18n/language.dart';

void main() {
  tearDown(() => AppLanguage.instance.value = 'en');

  test('English stays as written; Kinyarwanda comes from the dictionary', () {
    AppLanguage.instance.value = 'en';
    expect(tr('My money'), 'My money');
    AppLanguage.instance.value = 'rw';
    expect(tr('My money'), 'Amafaranga yanjye');
    expect(tr('  Sign out  '), '  Sohoka  ');
    // Names and anything unknown stay as they are.
    expect(tr('Chez Lando'), 'Chez Lando');
  });

  test('sentences with a value inside use the patterns', () {
    AppLanguage.instance.value = 'rw';
    expect(tr('Only 3 left'), 'Hasigaye 3 gusa');
    expect(tr('Page 2 of 5'), 'Urupapuro 2 kuri 5');
    expect(tr('Delivery confirmed. Enjoy your meal!'), startsWith('Byemejwe ko yagezeho.'));
    // A dish called "Ready Mix" is a name, not a time.
    expect(tr('Ready Mix'), 'Ready Mix');
  });

  testWidgets('switching the language redraws the screen in place', (tester) async {
    AppLanguage.instance.value = 'en';
    var built = 0;
    await tester.pumpWidget(LanguageScope(
      child: MaterialApp(
        home: StatefulBuilder(builder: (context, _) {
          built++;
          return const Scaffold(body: Text('My money'));
        }),
      ),
    ));
    expect(find.text('My money'), findsOneWidget);
    AppLanguage.instance.value = 'rw';
    await tester.pump();
    expect(find.text('Amafaranga yanjye'), findsOneWidget);
    expect(built, greaterThan(1));
  });
}
