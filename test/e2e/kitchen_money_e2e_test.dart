// End-to-end: the kitchen's stock, money and rules pages ported from the
// website (Nationwide consent, Inventory, Finance, Reports, Operations
// settings) on the REAL kitchen screens against a REAL scratch backend.
// See e2e_support.dart.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenlink_mobile/app/app.dart';

import 'e2e_support.dart';

String _uniquePhone([int offset = 0]) => '078${((DateTime.now().millisecondsSinceEpoch + offset) % 10000000).toString().padLeft(7, '0')}';

void main() {
  if (!e2eEnabled) {
    test('kitchen money tests need a backend (see test/e2e/e2e_support.dart)', () {}, skip: 'no E2E backend configured');
    return;
  }
  final backend = Backend(kE2eApi);
  late String token;
  late String vendorId;

  setUpAll(() async {
    HttpOverrides.global = null;
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadAppFonts();
    fakeAppDirectories();
    final files = E2eFiles.create();
    final phone = _uniquePhone(47);
    final registered = await registerVendorFixture(backend, files, phone, name: 'Money Kitchen');
    vendorId = (registered['vendor'] as Map)['id'] as String;
    await backend.approveVendor(vendorId);
    token = await backend.vendorToken(phone);
    // KitchenLink invites the kitchen to nationwide events: only its acceptance turns it on.
    final admin = await backend.adminToken();
    await backend.ok('POST', '/admin/vendors/$vendorId/consent-requests', body: {'kind': 'nationwide', 'proposed_value': true, 'reason': 'Your kitchen is popular nationwide.'}, token: admin);
  });

  Future<void> openMore(WidgetTester tester, String title) async {
    await tester.tap(find.text('More').last);
    await tester.settle(rounds: 4);
    for (final delta in const [-300.0, 300.0]) {
      if (find.text(title).evaluate().isNotEmpty) break;
      try {
        await tester.scrollUntilVisible(find.text(title), delta, scrollable: find.byType(Scrollable).first, maxScrolls: 30);
      } on StateError {
        // Reached that end without finding it.
      }
    }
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
    await tester.pump();
    if (find.text(text).hitTestable().evaluate().isEmpty) {
      await tester.scrollUntilVisible(find.text(text), 300, scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).last, maxScrolls: 40);
    }
    await tester.ensureVisible(find.text(text).last);
    await tester.pump();
    await tester.tap(find.text(text).hitTestable().last);
    await tester.settle(rounds: 6);
  }

  // A tab of the page's segmented control (its label may also be a stat).
  Future<void> tab(WidgetTester tester, String label) async {
    await tester.tap(find.descendant(of: find.byType(SegmentedButton<String>), matching: find.text(label)));
    await tester.settle(rounds: 6);
  }

  Future<void> type(WidgetTester tester, String label, String text) async {
    final f = find.widgetWithText(TextField, label).last;
    await tester.ensureVisible(f);
    await tester.enterText(f, text);
    await tester.pump();
  }

  testWidgets('money pages: consent, inventory, finance, reports, operations', (tester) async {
    freshKeystore({'ofk_vendor_token': token});
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final overflows = collectOverflows();

    await tester.pumpWidget(ProviderScope(retry: (_, _) => null, child: const KitchenLinkApp()));
    expect(await tester.until(find.text('Money Kitchen'), seconds: 30), isTrue);

    // ---- Nationwide events: accept KitchenLink's invitation ----
    await openMore(tester, 'Nationwide events');
    expect(await tester.until(find.textContaining('Your kitchen is popular nationwide.')), isTrue, reason: 'the invitation and its reason show');
    await tapText(tester, 'Accept');
    expect(await tester.until(find.textContaining('Accepted'), seconds: 15), isTrue);
    final consent = await tester.runAsync(() => backend.ok('GET', '/vendor/consent-requests?kind=nationwide', token: token));
    final all = [...(consent!['pending'] as List? ?? const []), ...(consent['history'] as List? ?? const []), ...(consent['requests'] as List? ?? const [])].cast<Map>();
    expect(all.any((r) => r['status'] == 'accepted'), isTrue, reason: 'accepted on the server');
    await back(tester);

    // ---- Inventory: add a supplier, an item, change its stock, receive a purchase order ----
    await openMore(tester, 'Inventory');
    expect(await tester.until(find.text('Add item')), isTrue);
    await tab(tester, 'Suppliers');
    await tapText(tester, 'Add supplier');
    await type(tester, 'Name', 'Kigali Dairy');
    await type(tester, 'Phone', '0788000111');
    await tapText(tester, 'Save');
    expect(await tester.until(find.text('Kigali Dairy'), seconds: 15), isTrue, reason: 'the supplier is listed');

    await tab(tester, 'Stock');
    await tapText(tester, 'Add item');
    await type(tester, 'Name', 'Fresh milk');
    await type(tester, 'Unit', 'L');
    await type(tester, 'Starting quantity', '10');
    await type(tester, 'Warn me below', '4');
    await tapText(tester, 'Save');
    expect(await tester.until(find.text('Fresh milk'), seconds: 15), isTrue, reason: 'the item is listed');
    expect(find.text('10 L'), findsOneWidget);

    await tapText(tester, 'Change');
    await tester.pump();
    // The first reason this role may record is "Bought / received" (+).
    await type(tester, 'Quantity (L)', '5');
    await tapText(tester, 'Save change');
    expect(await tester.until(find.text('15 L'), seconds: 15), isTrue, reason: 'stock went up by 5');

    final inventory = await tester.runAsync(() => backend.ok('GET', '/vendor/inventory', token: token));
    final milk = (inventory!['items'] as List).cast<Map>().firstWhere((i) => i['name'] == 'Fresh milk');
    expect(milk['quantity'], 15);
    final suppliers = await tester.runAsync(() => backend.ok('GET', '/vendor/suppliers', token: token));
    final dairy = (suppliers!['suppliers'] as List).cast<Map>().firstWhere((s) => s['name'] == 'Kigali Dairy');
    await tester.runAsync(() => backend.ok('POST', '/vendor/purchase-orders', body: {
          'supplier_id': dairy['id'],
          'lines': [
            {'item_id': milk['id'], 'quantity': 20, 'unit_cost_rwf': 800},
          ],
        }, token: token));
    await tab(tester, 'Orders');
    expect(await tester.until(find.textContaining('Kigali Dairy'), seconds: 15), isTrue, reason: 'the purchase order is listed');
    await tapText(tester, 'Received everything');
    await tapText(tester, 'Received everything'); // the confirm dialog
    expect(await tester.until(find.text('Received'), seconds: 15), isTrue, reason: 'the order is received');
    final afterPo = await tester.runAsync(() => backend.ok('GET', '/vendor/inventory', token: token));
    expect((afterPo!['items'] as List).cast<Map>().firstWhere((i) => i['name'] == 'Fresh milk')['quantity'], 35, reason: 'receiving put 20 L into stock');
    await tab(tester, 'History');
    expect(await tester.until(find.textContaining('Fresh milk')), isTrue, reason: 'stock changes are in the history');
    await back(tester);

    // ---- Finance: record an expense ----
    await openMore(tester, 'Finance');
    await tab(tester, 'Expenses');
    await tapText(tester, 'Record expense');
    await type(tester, 'Amount (RWF)', '12000');
    await type(tester, 'What for', 'Gas refill');
    await tapText(tester, 'Save');
    expect(await tester.until(find.textContaining('Gas refill'), seconds: 15), isTrue, reason: 'the expense is listed');
    final expenses = await tester.runAsync(() => backend.ok('GET', '/vendor/finance/expenses?limit=100', token: token));
    expect((expenses!['expenses'] as List).cast<Map>().any((e) => e['description'] == 'Gas refill' && e['amount_rwf'] == 12000), isTrue);
    await tab(tester, 'Profit & loss');
    expect(await tester.until(find.text('Profit').last), isTrue);
    await tab(tester, 'Money in & out');
    expect(await tester.until(find.text('In (30 days)')), isTrue);
    await back(tester);

    // ---- Reports: today's live report ----
    await openMore(tester, 'Reports');
    expect(await tester.until(find.text('Sales'), seconds: 15), isTrue, reason: 'the report loads');
    expect(find.textContaining('Live'), findsWidgets);
    await tapText(tester, 'Month');
    expect(await tester.until(find.text('Best sellers')), isTrue);
    await back(tester);

    // ---- Operations settings: turn on loyalty points and save ----
    await openMore(tester, 'Operations settings');
    expect(await tester.until(find.text('When do dine-in guests pay?'), seconds: 15), isTrue);
    await tapText(tester, 'Loyalty points');
    await tester.scrollUntilVisible(find.text('1 point for every (RWF)'), 200, scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).last);
    await tapText(tester, 'Save settings');
    expect(await tester.until(find.text('Saved.'), seconds: 15), isTrue);
    final ops = await tester.runAsync(() => backend.ok('GET', '/vendor/operations', token: token));
    expect((ops!['loyalty'] as Map)['enabled'], isTrue, reason: 'saved on the server');
    await back(tester);

    expect(overflows, isEmpty, reason: 'no layout overflow');
    await tester.finish();
  });
}
