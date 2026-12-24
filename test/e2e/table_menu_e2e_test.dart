// End-to-end: ordering from a restaurant table's QR code (the website's
// TableMenuPage) on the REAL marketplace screen against a REAL scratch
// backend. See e2e_support.dart.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenlink_mobile/api/api_client.dart';
import 'package:kitchenlink_mobile/client/client_theme.dart';
import 'package:kitchenlink_mobile/client/customer_session.dart';
import 'package:kitchenlink_mobile/client/market_app.dart';
import 'package:kitchenlink_mobile/client/screens/table_menu_screen.dart';
import 'package:provider/provider.dart';

import 'e2e_support.dart';

String _uniquePhone([int offset = 0]) => '078${((DateTime.now().millisecondsSinceEpoch + offset) % 10000000).toString().padLeft(7, '0')}';

void main() {
  test('a table QR code gives its token', () {
    expect(tableTokenFromQr('https://igikoni.online/menu/abc123'), 'abc123');
    expect(tableTokenFromQr('http://localhost:3000/menu/x-y_z#keep=e30'), 'x-y_z');
    expect(tableTokenFromQr('https://example.com/kitchens/1'), isNull);
    expect(tableTokenFromQr('hello'), isNull);
  });

  if (!e2eEnabled) {
    test('table menu tests need a backend (see test/e2e/e2e_support.dart)', () {}, skip: 'no E2E backend configured');
    return;
  }
  final backend = Backend(kE2eApi);
  late String vendorToken, customerToken, seatToken;

  setUpAll(() async {
    HttpOverrides.global = null;
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadAppFonts();
    fakeAppDirectories();
    final files = E2eFiles.create();
    final phone = _uniquePhone(81);
    final registered = await registerVendorFixture(backend, files, phone, name: 'QR Kitchen');
    final vendorId = (registered['vendor'] as Map)['id'] as String;
    await backend.approveVendor(vendorId);
    vendorToken = await backend.vendorToken(phone);
    await backend.ok('PATCH', '/vendor/availability', body: {'is_open': true}, token: vendorToken);
    await backend.ok('POST', '/vendor/menu', body: {'name': 'Isombe bowl', 'price_rwf': 2500, 'description': 'A fixture dish.', 'preparation_time_minutes': 10}, token: vendorToken);
    await backend.ok('POST', '/vendor/tables', body: {'label': 'Q9', 'capacity': 4}, token: vendorToken);
    final tables = await backend.ok('GET', '/vendor/tables', token: vendorToken);
    final table = (tables['tables'] as List).first as Map;
    seatToken = ((table['seats'] as List).first as Map)['token'] as String;
    customerToken = await backend.customerToken(_uniquePhone(87), 'Table Guest');
  });

  Widget app(Widget home) => MultiProvider(
        providers: marketProviders(ApiClient(baseUrl: kE2eApi)),
        child: MaterialApp(
          theme: buildClientTheme(dark: false),
          home: Builder(builder: (c) => c.watch<CustomerSession>().isSignedIn ? home : const SizedBox()),
        ),
      );

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.pump();
    final down = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down);
    if (find.text(text).hitTestable().evaluate().isEmpty && down.evaluate().isNotEmpty) {
      await tester.scrollUntilVisible(find.text(text), 250, scrollable: down.last, maxScrolls: 40);
    }
    await tester.ensureVisible(find.text(text).last);
    await tester.pump();
    await tester.tap(find.text(text).hitTestable().last);
    await tester.settle(rounds: 6);
  }

  testWidgets('seat QR: add a dish, send the order, follow it in My orders, call the waiter', (tester) async {
    final overflows = collectOverflows();
    freshKeystore({'ofk_access_token': customerToken, 'ofk_customer_name': 'Table Guest'});
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(TableMenuScreen(token: seatToken)));
    await tester.settle();

    expect(await tester.until(find.text('Isombe bowl'), seconds: 20), isTrue, reason: 'the menu loads');
    expect(await tester.until(find.textContaining('Seat 1'), seconds: 10), isTrue, reason: 'the seat session opens');
    expect(await tester.until(find.text('Add'), seconds: 15), isTrue, reason: 'ordering opens once the seat session is ready');
    await tapText(tester, 'Add');
    expect(await tester.until(find.textContaining('View order'), seconds: 5), isTrue, reason: 'the cart bar shows');
    await tester.tap(find.textContaining('View order'));
    await tester.settle(rounds: 6);
    expect(await tester.until(find.text('Send order to the kitchen'), seconds: 5), isTrue);
    await tester.enterText(find.widgetWithText(TextField, 'Your name (optional)'), 'Aline');
    await tapText(tester, 'Send order to the kitchen');
    expect(await tester.until(find.text('Order sent to the kitchen.'), seconds: 15), isTrue);
    expect(await tester.until(find.text('Keep this link'), seconds: 20), isTrue, reason: 'My orders follows the order');

    final placed = await tester.runAsync(() => backend.ok('GET', '/vendor/orders', token: vendorToken));
    expect('$placed', contains('Isombe bowl'), reason: 'the kitchen got the table order');

    await tapText(tester, 'Call the waiter');
    expect(await tester.until(find.text('Asked'), seconds: 15), isTrue, reason: 'the waiter request is open');
    expect(overflows, isEmpty);
    await tester.finish();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });
}
