// End-to-end: the kitchen's floor pages ported from the website (Tables & QR,
// Take order, Cooking, Service & pickup, Floor, My tables, Packing) on the
// REAL kitchen screens against a REAL scratch backend. See e2e_support.dart.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenlink_mobile/app/app.dart';

import 'e2e_support.dart';

String _uniquePhone([int offset = 0]) => '078${((DateTime.now().millisecondsSinceEpoch + offset) % 10000000).toString().padLeft(7, '0')}';

void main() {
  if (!e2eEnabled) {
    test('kitchen floor tests need a backend (see test/e2e/e2e_support.dart)', () {}, skip: 'no E2E backend configured');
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
    final phone = _uniquePhone();
    final registered = await registerVendorFixture(backend, files, phone, name: 'Floor Kitchen');
    final vendorId = (registered['vendor'] as Map)['id'] as String;
    await backend.approveVendor(vendorId);
    token = await backend.vendorToken(phone);
    await backend.ok('PATCH', '/vendor/availability', body: {'is_open': true}, token: token);
    await backend.ok('POST', '/vendor/menu', body: {'name': 'Floor Dish', 'price_rwf': 6000, 'description': 'A fixture dish.', 'preparation_time_minutes': 10}, token: token);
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

  testWidgets('floor pages: add a table, take an order at a seat, cook it, serve it', (tester) async {
    freshKeystore({'ofk_vendor_token': token});
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final overflows = collectOverflows();

    await tester.pumpWidget(ProviderScope(retry: (_, _) => null, child: const KitchenLinkApp()));
    expect(await tester.until(find.text('Floor Kitchen'), seconds: 30), isTrue);

    // ---- Tables & QR: add a table with four seats, see its QR code ----
    await openMore(tester, 'Tables & QR');
    expect(await tester.until(find.text('Add table')), isTrue);
    await tester.tap(find.text('Add table'));
    await tester.settle(rounds: 4);
    await tester.enterText(find.widgetWithText(TextField, 'Table name or number'), 'T1');
    await tester.enterText(find.widgetWithText(TextField, 'Seats (optional)'), '4');
    await tester.tap(find.text('Create (QR code made automatically)'));
    expect(await tester.until(find.text('Free')), isTrue, reason: 'the new table is listed');
    expect(find.text('T1'), findsOneWidget);
    final tables = await tester.runAsync(() => backend.ok('GET', '/vendor/tables', token: token));
    final table = ((tables!['tables'] as List).first as Map).cast<String, dynamic>();
    expect(table['label'], 'T1');
    await tester.tap(find.text('QR code').first);
    expect(await tester.until(find.byType(Image)), isTrue, reason: 'the QR code image loads from the server');
    await back(tester);
    await back(tester);

    // ---- Take order: T1, seat 1, one dish, send ----
    await openMore(tester, 'Take order');
    expect(await tester.until(find.text('T1')), isTrue);
    await tester.tap(find.text('T1').first);
    expect(await tester.until(find.text('Seat 1')), isTrue, reason: 'the table has seats');
    await tester.tap(find.text('Seat 1'));
    expect(await tester.until(find.text('Floor Dish')), isTrue, reason: 'the menu loads');
    final add = find.byTooltip('Add Floor Dish');
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.settle(rounds: 4);
    await tester.tap(find.textContaining('Add ·'));
    await tester.settle(rounds: 4);
    await tester.tap(find.textContaining('Review 1 item'));
    await tester.settle(rounds: 4);
    await tester.tap(find.text('Send to the kitchen'));
    expect(await tester.until(find.textContaining('Sent to the kitchen'), seconds: 20), isTrue, reason: 'the order was accepted');
    final queue = await tester.runAsync(() => backend.ok('GET', '/vendor/kitchen/queue', token: token));
    expect((queue!['tickets'] as List), isNotEmpty, reason: 'the kitchen got a ticket');
    await back(tester);

    // ---- Cooking: move the ticket until it is ready ----
    await openMore(tester, 'Cooking');
    expect(await tester.until(find.text('1× Floor Dish')), isTrue, reason: 'the ticket shows the dish');
    for (var i = 0; i < 4; i++) {
      final open = (await tester.runAsync(() => backend.ok('GET', '/vendor/kitchen/queue', token: token)))!['tickets'] as List;
      final status = (open.first as Map)['status'];
      if (status == 'ready') break;
      final next = ((open.first as Map)['allowed_next_statuses'] as List).first as Map;
      final label = next['id'] == 'ready' ? 'Mark ${(next['label'] as String).toLowerCase()}' : next['label'] as String;
      final button = find.text(label).first;
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.settle(rounds: 8);
    }
    final cooked = (await tester.runAsync(() => backend.ok('GET', '/vendor/kitchen/queue', token: token)))!['tickets'] as List;
    expect((cooked.first as Map)['status'], 'ready', reason: 'the ticket was moved to ready from the app');
    await back(tester);

    // ---- Service & pickup: serve it at the table ----
    await openMore(tester, 'Service & pickup');
    await tester.tap(find.text('Everything'));
    expect(await tester.until(find.text('Served at table')), isTrue, reason: 'the ready dish can be served');
    await tester.tap(find.text('Served at table'));
    await tester.settle(rounds: 8);
    final board = await tester.runAsync(() => backend.ok('GET', '/vendor/service/board', token: token));
    final items = [for (final o in board!['orders'] as List) ...((o as Map)['items'] as List)];
    expect(items.every((i) => (i as Map)['service_status'] == 'served'), isTrue, reason: 'served on the server');
    await back(tester);

    // ---- Floor: T1 is in use; its visit opens ----
    await openMore(tester, 'Floor');
    expect(await tester.until(find.text('T1')), isTrue);
    await tester.tap(find.text('T1').first);
    expect(await tester.until(find.text('Ready to serve'.toUpperCase())), isTrue, reason: 'the table visit opens');
    await back(tester);
    await back(tester);

    // ---- My tables and Packing load ----
    await openMore(tester, 'My tables');
    expect(await tester.until(find.text('T1')), isTrue, reason: 'the table is listed');
    await back(tester);
    await openMore(tester, 'Packing');
    expect(await tester.until(find.text('To pack')), isTrue);
    await back(tester);

    expect(overflows, isEmpty, reason: 'no layout overflow on the new pages');
    await tester.finish();
  }, timeout: const Timeout(Duration(minutes: 6)));
}
