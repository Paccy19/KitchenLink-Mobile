// End-to-end: the kitchen's Reservations, Cashier till and Invoices &
// payments pages ported from the website, on the REAL kitchen screens against
// a REAL scratch backend. See e2e_support.dart.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenlink_mobile/app/app.dart';

import 'e2e_support.dart';

String _uniquePhone([int offset = 0]) => '078${((DateTime.now().millisecondsSinceEpoch + offset) % 10000000).toString().padLeft(7, '0')}';

void main() {
  if (!e2eEnabled) {
    test('kitchen bills tests need a backend (see test/e2e/e2e_support.dart)', () {}, skip: 'no E2E backend configured');
    return;
  }
  final backend = Backend(kE2eApi);
  late String token;

  setUpAll(() async {
    HttpOverrides.global = null;
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadAppFonts();
    fakeAppDirectories();
    final files = E2eFiles.create();
    final phone = _uniquePhone(17);
    final registered = await registerVendorFixture(backend, files, phone, name: 'Bills Kitchen');
    final vendorId = (registered['vendor'] as Map)['id'] as String;
    await backend.approveVendor(vendorId);
    token = await backend.vendorToken(phone);
    await backend.ok('PATCH', '/vendor/availability', body: {'is_open': true}, token: token);
    final dish = await backend.ok('POST', '/vendor/menu', body: {'name': 'Bill Dish', 'price_rwf': 5000, 'description': 'A fixture dish.', 'preparation_time_minutes': 10}, token: token);
    final dishId = ((dish['item'] ?? dish['menu_item'] ?? dish) as Map)['id'] as String;
    // A table with a visit and one order for the whole table: its bill is what Invoices shows.
    await backend.ok('POST', '/vendor/tables', body: {'label': 'B1', 'capacity': 4}, token: token);
    final tables = await backend.ok('GET', '/vendor/tables', token: token);
    final tableId = ((tables['tables'] as List).first as Map)['id'] as String;
    final opened = await backend.ok('POST', '/vendor/table-sessions', body: {'table_id': tableId, 'guest_count': 2}, token: token);
    final session = (opened['session'] ?? opened) as Map;
    await backend.ok('POST', '/vendor/table-sessions/${session['id']}/orders', body: {
      'items': [
        {'menu_item_id': dishId, 'quantity': 1},
      ],
    }, token: token);
  });

  Future<void> openMore(WidgetTester tester, String title) async {
    await tester.tap(find.text('More').last);
    expect(await tester.until(find.text(title)), isTrue, reason: '"$title" is in More');
    final tile = find.text(title).last;
    await tester.ensureVisible(tile);
    await tester.settle(rounds: 2);
    await tester.tap(tile);
    await tester.settle();
  }

  Future<void> back(WidgetTester tester) async {
    await tester.pageBack();
    await tester.settle();
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    final f = find.text(text).hitTestable().first;
    await tester.ensureVisible(f);
    await tester.tap(f);
    await tester.settle(rounds: 6);
  }

  testWidgets('reservations, cashier till and invoices work against the server', (tester) async {
    freshKeystore({'ofk_vendor_token': token});
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final overflows = collectOverflows();

    await tester.pumpWidget(ProviderScope(retry: (_, _) => null, child: const KitchenLinkApp()));
    expect(await tester.until(find.text('Bills Kitchen'), seconds: 30), isTrue);

    // ---- Reservations: a new booking (defaults: in an hour, 2 guests), then confirm it ----
    await openMore(tester, 'Reservations');
    expect(await tester.until(find.text('New booking')), isTrue);
    await tester.tap(find.text('New booking'));
    await tester.settle(rounds: 4);
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Aline Guest');
    await tester.enterText(find.widgetWithText(TextField, 'Phone'), '0781234567');
    await tapText(tester, 'Save booking');
    expect(await tester.until(find.text('Aline Guest'), seconds: 15), isTrue, reason: 'the booking is listed');
    var bookings = await tester.runAsync(() => backend.ok('GET', '/vendor/reservations', token: token));
    final booking = (bookings!['reservations'] as List).cast<Map>().firstWhere((r) => r['name'] == 'Aline Guest');
    if ((booking['allowed_next_statuses'] as List).contains('confirmed')) {
      await tapText(tester, 'Confirm');
      bookings = await tester.runAsync(() => backend.ok('GET', '/vendor/reservations', token: token));
      final after = (bookings!['reservations'] as List).cast<Map>().firstWhere((r) => r['name'] == 'Aline Guest');
      expect(after['status'], 'confirmed', reason: 'confirmed from the app');
    }
    await tapText(tester, 'Free tables');
    expect(await tester.until(find.text('B1')), isTrue, reason: 'free tables load');
    await tapText(tester, 'Dining now');
    expect(await tester.until(find.text('B1')), isTrue, reason: 'the table in use is listed');
    await back(tester);

    // ---- Cashier till: open with a float, close by counting ----
    await openMore(tester, 'Cashier till');
    expect(await tester.until(find.text('Open my till')), isTrue);
    await tester.enterText(find.widgetWithText(TextField, 'Starting cash in the drawer (RWF)'), '10000');
    await tapText(tester, 'Open my till');
    expect(await tester.until(find.textContaining('Your till is open since')), isTrue, reason: 'the till opened');

    // ---- Invoices: the table bill, take the payment in cash (the till is open) ----
    await back(tester);
    await openMore(tester, 'Invoices & payments');
    expect(await tester.until(find.textContaining('B1')), isTrue, reason: 'the table bill is listed');
    await tester.tap(find.textContaining('B1').first);
    await tester.settle(rounds: 6);
    expect(await tester.until(find.textContaining('Take a payment')), isTrue, reason: 'the invoice opens with the payment form');
    expect(find.text('1× Bill Dish'), findsOneWidget);
    final pay = find.textContaining('Record ').hitTestable().first;
    await tester.ensureVisible(pay);
    await tester.tap(pay);
    await tester.settle(rounds: 8);
    final invoices = await tester.runAsync(() => backend.ok('GET', '/vendor/invoices', token: token));
    final bill = (invoices!['invoices'] as List).cast<Map>().first;
    expect(bill['status'], 'paid', reason: 'the payment was recorded on the server');
    await back(tester);
    await back(tester);

    await openMore(tester, 'Cashier till');
    expect(await tester.until(find.text('Close till')), isTrue);
    await tester.enterText(find.widgetWithText(TextField, 'Cash counted in the drawer (RWF)'), '15000');
    await tester.pump();
    await tapText(tester, 'Close till');
    expect(await tester.until(find.text('Balanced')), isTrue, reason: '10 000 float + 5 000 cash = 15 000 counted');
    await back(tester);

    expect(overflows, isEmpty, reason: 'no layout overflow on the new pages');
    await tester.finish();
  }, timeout: const Timeout(Duration(minutes: 6)));
}
