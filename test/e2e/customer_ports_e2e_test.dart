// End-to-end: the customer pieces ported from the website (Change my order,
// the kitchen's "can't make a dish" choices, Book a table, Ask a waiter) on
// the REAL marketplace screens against a REAL scratch backend. See e2e_support.dart.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenlink_mobile/api/api_client.dart';
import 'package:kitchenlink_mobile/client/client_theme.dart';
import 'package:kitchenlink_mobile/client/customer_session.dart';
import 'package:kitchenlink_mobile/client/market_app.dart';
import 'package:kitchenlink_mobile/client/screens/order_screen.dart';
import 'package:kitchenlink_mobile/client/screens/kitchen_screen.dart';
import 'package:kitchenlink_mobile/client/screens/table_booking_screens.dart';
import 'package:kitchenlink_mobile/client/screens/table_pay_screen.dart';
import 'package:provider/provider.dart';

import 'e2e_support.dart';

String _uniquePhone([int offset = 0]) => '078${((DateTime.now().millisecondsSinceEpoch + offset) % 10000000).toString().padLeft(7, '0')}';

/// Every map inside [v] (lists and maps, any depth).
Iterable<Map> _maps(Object? v) sync* {
  if (v is Map) {
    yield v;
    for (final x in v.values) {
      yield* _maps(x);
    }
  } else if (v is List) {
    for (final x in v) {
      yield* _maps(x);
    }
  }
}

void main() {
  if (!e2eEnabled) {
    test('customer tests need a backend (see test/e2e/e2e_support.dart)', () {}, skip: 'no E2E backend configured');
    return;
  }
  final backend = Backend(kE2eApi);
  late String vendorToken, customerToken, customerPhone, vendorId, orderId, tableId;

  setUpAll(() async {
    HttpOverrides.global = null;
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadAppFonts();
    fakeAppDirectories();
    final files = E2eFiles.create();
    final phone = _uniquePhone(61);
    final registered = await registerVendorFixture(backend, files, phone, name: 'Guest Kitchen');
    vendorId = (registered['vendor'] as Map)['id'] as String;
    await backend.approveVendor(vendorId);
    vendorToken = await backend.vendorToken(phone);
    await backend.ok('PATCH', '/vendor/availability', body: {'is_open': true}, token: vendorToken);
    Future<String> dish(String name, int price) async {
      final d = await backend.ok('POST', '/vendor/menu', body: {'name': name, 'price_rwf': price, 'description': 'A fixture dish.', 'preparation_time_minutes': 10}, token: vendorToken);
      return ((d['item'] ?? d['menu_item'] ?? d) as Map)['id'] as String;
    }

    final brochette = await dish('Goat brochette', 3000);
    final juice = await dish('Passion juice', 1500);
    await backend.ok('POST', '/vendor/tables', body: {'label': 'T7', 'capacity': 4}, token: vendorToken);
    final tables = await backend.ok('GET', '/vendor/tables', token: vendorToken);
    tableId = ((tables['tables'] as List).first as Map)['id'] as String;

    customerPhone = _uniquePhone(67);
    customerToken = await backend.customerToken(customerPhone, 'Guest Customer');
    await backend.ok('POST', '/cart', body: {'menu_item_id': brochette, 'quantity': 2}, token: customerToken);
    await backend.ok('POST', '/cart', body: {'menu_item_id': juice, 'quantity': 1}, token: customerToken);
    final order = await backend.ok('POST', '/orders/checkout', body: {'fulfillment': 'pickup', 'payment_method': 'mobile_money', 'payment_details': {'phone': customerPhone}}, token: customerToken);
    orderId = order['id'] as String;
  });

  Widget app(Widget home) => MultiProvider(
        providers: marketProviders(ApiClient(baseUrl: kE2eApi)),
        // Like the real app: screens open once the saved sign-in is restored.
        child: MaterialApp(
          theme: buildClientTheme(dark: false),
          home: Builder(builder: (c) => c.watch<CustomerSession>().isSignedIn ? home : const SizedBox()),
        ),
      );

  Future<void> start(WidgetTester tester, Widget home, {bool freshPhone = true}) async {
    if (freshPhone) freshKeystore({'ofk_access_token': customerToken, 'ofk_customer_name': 'Guest Customer'});
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(home));
    await tester.settle();
  }

  /// Waits for [text] on a long lazy page, scrolling down to it.
  Future<bool> seek(WidgetTester tester, String text, {int seconds = 20}) async {
    final end = DateTime.now().add(Duration(seconds: seconds));
    final down = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down);
    while (DateTime.now().isBefore(end)) {
      if (find.text(text).evaluate().isNotEmpty) return true;
      if (down.evaluate().isNotEmpty) {
        try {
          await tester.scrollUntilVisible(find.text(text), 300, scrollable: down.first, maxScrolls: 15);
          return true;
        } on StateError {
          // Not built yet, or below what scrolled: wait for the next refresh.
        }
      }
      await tester.settle(rounds: 2);
    }
    return find.text(text).evaluate().isNotEmpty;
  }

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

  testWidgets('order: one less of a dish (Change my order), then the kitchen cannot make one and the customer chooses', (tester) async {
    final overflows = collectOverflows();
    await start(tester, OrderScreen(orderId: orderId));
    expect(await seek(tester, 'Change my order'), isTrue, reason: 'the server offers changes before the kitchen starts');
    await tapText(tester, 'Change my order');
    final less = find.byTooltip('One less Goat brochette');
    expect(less, findsOneWidget);
    await tester.ensureVisible(less);
    await tester.tap(less);
    await tester.settle(rounds: 8);
    expect(await tester.until(find.textContaining('Done'), seconds: 15), isTrue, reason: 'the change is confirmed');
    final after = await tester.runAsync(() => backend.ok('GET', '/orders/$orderId', token: customerToken));
    final line = (after!['items'] as List).cast<Map>().firstWhere((i) => i['name'] == 'Goat brochette');
    expect(line['quantity'], 1, reason: 'one brochette less on the server');

    // The kitchen accepts, then says it can't make the juice.
    await tester.runAsync(() async {
      await backend.ok('PATCH', '/vendor/orders/$orderId/status', body: {'status': 'accepted'}, token: vendorToken);
      final queue = await backend.ok('GET', '/vendor/kitchen/queue', token: vendorToken);
      final ticket = (queue['tickets'] as List).cast<Map>().firstWhere((t) => (t['order'] as Map)['id'] == orderId);
      final juiceLine = (ticket['items'] as List).cast<Map>().firstWhere((i) => i['name'] == 'Passion juice');
      await backend.ok('POST', '/vendor/kitchen/orders/$orderId/tickets/${ticket['id']}/flags',
          body: {'kind': 'unavailable', 'item_ids': [juiceLine['id']], 'note': 'No passion fruit today.'}, token: vendorToken);
    });
    final orderJson = await tester.runAsync(() => backend.ok('GET', '/orders/$orderId', token: customerToken));
    final issue = (orderJson!['issues'] as List).cast<Map>().firstWhere((i) => i['status'] == 'open');
    final choice = (issue['choices'] as List).cast<Map>().firstWhere((c) => c['id'] != 'cancel');

    // Back on the order: the issue shows with the server's choices.
    await tester.pumpWidget(const SizedBox());
    await start(tester, OrderScreen(orderId: orderId));
    expect(await seek(tester, '${issue['message']}'), isTrue, reason: 'the kitchen\'s message shows');
    await tapText(tester, '${choice['label']}');
    final answered = await tester.runAsync(() => backend.ok('GET', '/orders/$orderId', token: customerToken));
    expect((answered!['issues'] as List).cast<Map>().firstWhere((i) => i['id'] == issue['id'])['status'], 'answered', reason: 'the choice reached the server');
    expect(await tester.until(find.textContaining('You chose')), isTrue);
    expect(overflows, isEmpty);
    await tester.finish();
  });

  // Booking and cancelling share the server's per-network limit (5 in 10 minutes,
  // BOOKING_RATE_LIMITED: "Too many bookings from this network"), so this test can run
  // about twice in 10 minutes against one server. Restart the scratch server to reset it.
  testWidgets('kitchen page: book a table for tomorrow, see it, cancel it, and find it in My table bookings', (tester) async {
    final overflows = collectOverflows();
    await start(tester, KitchenScreen(vendorId: vendorId));
    expect(await seek(tester, 'Book a table'), isTrue, reason: 'the kitchen takes bookings online');
    await tapText(tester, 'Book a table');
    await tapText(tester, 'Tomorrow');
    final time = find.descendant(of: find.byWidgetPredicate((w) => w is ChoiceChip && w.onSelected != null), matching: find.textContaining(RegExp(r'^\d\d:\d\d$')));
    expect(await tester.until(time, seconds: 15), isTrue, reason: 'free times for tomorrow');
    await tester.ensureVisible(time.first);
    await tester.tap(time.first);
    await tester.settle();
    await tester.enterText(find.widgetWithText(TextField, 'Your name'), 'Guest Customer');
    await tester.enterText(find.widgetWithText(TextField, 'Phone number'), customerPhone);
    await tester.pump();
    await tapText(tester, 'Book the table');
    expect(await tester.until(find.text('Waiting for the kitchen to confirm'), seconds: 20), isTrue, reason: 'the booking page opens');
    final mine = await tester.runAsync(() => backend.ok('GET', '/bookings/mine', token: customerToken));
    expect((mine!['reservations'] as List), isNotEmpty, reason: 'booked on the server (signed in)');

    await tapText(tester, 'Cancel booking');
    await tapText(tester, 'Cancel booking'); // the confirm dialog
    expect(await tester.until(find.text('Cancelled'), seconds: 15), isTrue);

    await tester.pumpWidget(const SizedBox());
    await start(tester, const MyTableBookingsScreen(), freshPhone: false); // the same phone
    expect(await tester.until(find.text('Guest Kitchen'), seconds: 15), isTrue, reason: 'kept on this phone');
    expect(overflows, isEmpty);
    await tester.finish();
  });

  testWidgets('at a table: ask a waiter; the waiter gives a seat; the seat opens on the phone', (tester) async {
    final overflows = collectOverflows();
    await start(tester, TablePayScreen(vendorId: vendorId, vendorName: 'Guest Kitchen'));
    expect(await tester.until(find.text('Call a waiter'), seconds: 15), isTrue);
    await tester.enterText(find.widgetWithText(TextField, 'Your name (optional)'), 'Aline');
    await tapText(tester, 'Call a waiter');
    expect(await tester.until(find.text('A waiter has been notified'), seconds: 15), isTrue);

    await tester.runAsync(() async {
      final requests = await backend.ok('GET', '/vendor/service/requests', token: vendorToken);
      final request = _maps(requests).firstWhere((m) => m['kind'] == 'seat_assistance' && m['id'] != null);
      await backend.ok('POST', '/vendor/service/requests/${request['id']}/assign-seat', body: {'table_id': tableId, 'seat_number': 2}, token: vendorToken);
    });
    expect(await tester.until(find.textContaining('T7'), seconds: 20), isTrue, reason: 'the assigned seat opens by itself');
    expect(overflows, isEmpty);
    await tester.finish();
    await tester.pump(const Duration(seconds: 10)); // the seat's last request times out after 8 s

  });
}
