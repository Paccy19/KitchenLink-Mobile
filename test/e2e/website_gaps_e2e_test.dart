// End-to-end: the website features added to the app on 2026-12-25 (the
// kitchen's order tools, attendance Register and Regular hours, the home's
// All dishes, the kitchens list's browse categories) on the REAL screens
// against a REAL scratch backend. See e2e_support.dart.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenlink_mobile/api/api_client.dart';
import 'package:kitchenlink_mobile/app/app.dart';
import 'package:kitchenlink_mobile/client/client_theme.dart';
import 'package:kitchenlink_mobile/client/customer_session.dart';
import 'package:kitchenlink_mobile/client/market_app.dart';
import 'package:kitchenlink_mobile/client/screens/home_screen.dart';
import 'package:kitchenlink_mobile/client/screens/kitchens_screen.dart';
import 'package:provider/provider.dart';

import 'e2e_support.dart';

String _uniquePhone([int offset = 0]) => '078${((DateTime.now().millisecondsSinceEpoch + offset) % 10000000).toString().padLeft(7, '0')}';

void main() {
  if (!e2eEnabled) {
    test('website gap tests need a backend (see test/e2e/e2e_support.dart)', () {}, skip: 'no E2E backend configured');
    return;
  }
  final backend = Backend(kE2eApi);
  late String token, customerToken, orderId, orderNumber, staffName, staffId;

  setUpAll(() async {
    HttpOverrides.global = null;
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadAppFonts();
    fakeAppDirectories();
    final files = E2eFiles.create();
    final phone = _uniquePhone(91);
    final registered = await registerVendorFixture(backend, files, phone, name: 'Gaps Kitchen');
    final vendorId = (registered['vendor'] as Map)['id'] as String;
    await backend.approveVendor(vendorId);
    token = await backend.vendorToken(phone);
    await backend.ok('PATCH', '/vendor/availability', body: {'is_open': true}, token: token);
    Future<String> dish(String name, int price) async {
      final d = await backend.ok('POST', '/vendor/menu', body: {'name': name, 'price_rwf': price, 'description': 'A fixture dish.', 'preparation_time_minutes': 10}, token: token);
      return ((d['item'] ?? d['menu_item'] ?? d) as Map)['id'] as String;
    }

    final soup = await dish('Gaps soup', 2000);
    await dish('Gaps salad', 1500);
    await backend.ok('POST', '/vendor/tables', body: {'label': 'G1', 'capacity': 2}, token: token);
    final tables = await backend.ok('GET', '/vendor/tables', token: token);
    final tableToken = ((tables['tables'] as List).first as Map)['token'] as String;
    // A guest orders from the table's QR code: paid in person, so the kitchen may edit it.
    final placed = await backend.ok('POST', '/tables/$tableToken/orders', body: {
      'guest_name': 'Guest',
      'items': [
        {'menu_item_id': soup, 'quantity': 1, 'option_ids': <String>[]},
      ],
    });
    final order = placed['order'] as Map;
    orderId = order['id'] as String;
    orderNumber = '${order['order_number']}';

    final tag = (DateTime.now().millisecondsSinceEpoch % 100000).toString();
    staffName = 'Hours Person $tag';
    final staff = await backend.ok('POST', '/vendor/staff', body: {'name': staffName, 'username': 'hours.$tag', 'generate_password': true}, token: token);
    staffId = ((staff['staff'] ?? staff['employee'] ?? staff) as Map)['id'] as String;
    await backend.ok('POST', '/vendor/attendance/staff/$staffId/clock-in', body: <String, dynamic>{}, token: token);

    customerToken = await backend.customerToken(_uniquePhone(97), 'Gaps Customer');
  });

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

  Future<void> tab(WidgetTester tester, String label) async {
    await tester.tap(find.descendant(of: find.byType(SegmentedButton<String>), matching: find.text(label)));
    await tester.settle(rounds: 6);
  }

  void phoneSize(WidgetTester tester) {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('kitchen: order tools (priority, add a dish, one more, history) and attendance (register, regular hours)', (tester) async {
    freshKeystore({'ofk_vendor_token': token});
    phoneSize(tester);
    final overflows = collectOverflows();
    await tester.pumpWidget(ProviderScope(retry: (_, _) => null, child: const KitchenLinkApp()));
    expect(await tester.until(find.text('Gaps Kitchen'), seconds: 30), isTrue);

    // ---- Orders → the table order → Kitchen tools ----
    await tester.tap(find.text('Orders').last);
    await tester.settle(rounds: 6);
    expect(await tester.until(find.textContaining(orderNumber), seconds: 20), isTrue, reason: 'the table order is listed');
    await tester.tap(find.textContaining(orderNumber).first);
    await tester.settle(rounds: 6);
    expect(await tester.until(find.text('KITCHEN TOOLS'), seconds: 20), isTrue, reason: 'the tools show on the order');

    await tapText(tester, 'Priority');
    await tapText(tester, 'High');
    var server = await tester.runAsync(() => backend.ok('GET', '/vendor/orders/$orderId', token: token));
    Map o() => (server!['order'] ?? server) as Map;
    expect(o()['priority'], 'high', reason: 'priority saved');

    await tapText(tester, 'Add a dish');
    await tapText(tester, 'Gaps salad · RWF 1,500');
    await tester.enterText(find.byType(TextField).last, '2');
    await tapText(tester, 'Add');
    server = await tester.runAsync(() => backend.ok('GET', '/vendor/orders/$orderId', token: token));
    expect((o()['items'] as List).cast<Map>().any((i) => i['name'] == 'Gaps salad' && i['quantity'] == 2), isTrue, reason: 'the dish was added');

    final more = find.byTooltip('One more Gaps soup');
    await tester.ensureVisible(more);
    await tester.tap(more);
    await tester.settle(rounds: 6);
    server = await tester.runAsync(() => backend.ok('GET', '/vendor/orders/$orderId', token: token));
    expect((o()['items'] as List).cast<Map>().firstWhere((i) => i['name'] == 'Gaps soup')['quantity'], 2, reason: 'one more soup');

    await tapText(tester, 'Full history');
    expect(await tester.until(find.text('Hide history'), seconds: 10), isTrue, reason: 'the history opens');
    await tester.pageBack();
    await tester.settle(rounds: 6);

    // ---- Attendance: Register lists the clocking; Regular hours saves Monday ----
    await tester.tap(find.text('More').last);
    await tester.settle(rounds: 4);
    await tapText(tester, 'Attendance');
    expect(await tester.until(find.text('Register'), seconds: 15), isTrue);
    await tab(tester, 'Register');
    expect(await tester.until(find.text(staffName), seconds: 15), isTrue, reason: 'the clocking is in the register');
    await tab(tester, 'Regular hours');
    expect(await tester.until(find.byTooltip('Edit $staffName'), seconds: 15), isTrue);
    await tester.tap(find.byTooltip('Edit $staffName'));
    await tester.settle(rounds: 6);
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Monday'));
    await tester.pump();
    await tapText(tester, 'Save hours');
    final hours = await tester.runAsync(() => backend.ok('GET', '/vendor/work-hours', token: token));
    final person = (hours!['staff'] as List).cast<Map>().firstWhere((m) => m['staff_id'] == staffId);
    expect((person['work_hours'] as List).cast<Map>().any((h) => h['day'] == 1 && h['start'] == '07:00' && h['end'] == '15:00'), isTrue, reason: 'Monday 07:00–15:00 saved');
    expect(await tester.until(find.textContaining('07:00–15:00'), seconds: 10), isTrue, reason: 'shown in the list');

    expect(overflows, isEmpty);
    await tester.finish();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  Widget market(Widget home) => MultiProvider(
        providers: marketProviders(ApiClient(baseUrl: kE2eApi)),
        child: MaterialApp(
          theme: buildClientTheme(dark: false),
          home: Builder(builder: (c) => c.watch<CustomerSession>().isSignedIn ? home : const SizedBox()),
        ),
      );

  testWidgets('customer: All dishes on the home (sort) and the kitchens list browse categories', (tester) async {
    // The location primer was answered before, so it doesn't cover the home.
    freshKeystore({'ofk_access_token': customerToken, 'ofk_customer_name': 'Gaps Customer', 'ofk_location_primer_v1': '1'});
    phoneSize(tester);
    final overflows = collectOverflows();
    await tester.pumpWidget(market(const HomeScreen()));
    await tester.settle();
    final down = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down);
    expect(await tester.until(find.text('All kitchens'), seconds: 20), isTrue);
    await tester.scrollUntilVisible(find.text('All dishes'), 400, scrollable: down.first, maxScrolls: 60);
    final cheapest = await tester.runAsync(() => backend.ok('GET', '/home/dishes?page=1&limit=8&sort=price_asc'));
    final firstName = ((cheapest!['dishes'] as List).first as Map)['name'] as String;
    await tester.ensureVisible(find.text('Recommended'));
    await tester.settle(rounds: 4);
    await tester.tap(find.text('Recommended').hitTestable());
    await tester.settle(rounds: 4);
    await tester.tap(find.text('Price: low to high').last);
    await tester.settle(rounds: 8);
    expect(await tester.until(find.text(firstName), seconds: 15), isTrue, reason: 'the cheapest dish shows after sorting');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));

    // ---- Kitchens: browse category chips from /vendors/categories ----
    final categories = await tester.runAsync(() => backend.ok('GET', '/vendors/categories'));
    final first = ((categories!['categories'] as List).first as Map);
    await tester.pumpWidget(market(const KitchensScreen()));
    await tester.settle();
    expect(await tester.until(find.text('All kitchens'), seconds: 20), isTrue, reason: 'the browse chips show');
    final chip = find.descendant(of: find.byType(ChoiceChip), matching: find.textContaining('${first['vendor_count']}'));
    expect(await tester.until(chip, seconds: 10), isTrue, reason: 'a category with its count');
    await tester.tap(chip.first);
    await tester.settle(rounds: 8);
    expect(tester.widget<ChoiceChip>(find.ancestor(of: chip.first, matching: find.byType(ChoiceChip))).selected, isTrue, reason: 'the category is picked');

    expect(overflows, isEmpty);
    await tester.finish();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });
}
