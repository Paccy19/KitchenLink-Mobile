// End-to-end: the kitchen's team pages ported from the website (Team queue,
// Team inbox messages, Staff & roles, Departments, Activity log, Customers)
// on the REAL kitchen screens against a REAL scratch backend. See e2e_support.dart.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenlink_mobile/app/app.dart';

import 'e2e_support.dart';

String _uniquePhone([int offset = 0]) => '078${((DateTime.now().millisecondsSinceEpoch + offset) % 10000000).toString().padLeft(7, '0')}';

void main() {
  if (!e2eEnabled) {
    test('kitchen team tests need a backend (see test/e2e/e2e_support.dart)', () {}, skip: 'no E2E backend configured');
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
    final phone = _uniquePhone(31);
    final registered = await registerVendorFixture(backend, files, phone, name: 'Team Kitchen');
    final vendorId = (registered['vendor'] as Map)['id'] as String;
    await backend.approveVendor(vendorId);
    token = await backend.vendorToken(phone);
    await backend.ok('PATCH', '/vendor/availability', body: {'is_open': true}, token: token);
    final dish = await backend.ok('POST', '/vendor/menu', body: {'name': 'Queue Dish', 'price_rwf': 4000, 'description': 'A fixture dish.', 'preparation_time_minutes': 10}, token: token);
    final dishId = ((dish['item'] ?? dish['menu_item'] ?? dish) as Map)['id'] as String;
    // A table order makes a ticket for the Team queue.
    await backend.ok('POST', '/vendor/tables', body: {'label': 'Q1', 'capacity': 2}, token: token);
    final tables = await backend.ok('GET', '/vendor/tables', token: token);
    final tableId = ((tables['tables'] as List).first as Map)['id'] as String;
    final opened = await backend.ok('POST', '/vendor/table-sessions', body: {'table_id': tableId, 'guest_count': 2}, token: token);
    final session = (opened['session'] ?? opened) as Map;
    await backend.ok('POST', '/vendor/table-sessions/${session['id']}/orders', body: {
      'items': [
        {'menu_item_id': dishId, 'quantity': 2},
      ],
    }, token: token);
  });

  Future<void> openMore(WidgetTester tester, String title) async {
    await tester.tap(find.text('More').last);
    await tester.settle(rounds: 4);
    // More is a long list: look up first (it keeps its place), then down.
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
    if (find.text(text).evaluate().isEmpty) {
      // Below the fold of a long form: scroll the page down to it.
      await tester.scrollUntilVisible(find.text(text), 300, scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).last, maxScrolls: 40);
    }
    await tester.ensureVisible(find.text(text).first);
    await tester.pump();
    await tester.tap(find.text(text).hitTestable().first);
    await tester.settle(rounds: 6);
  }

  Future<void> type(WidgetTester tester, String label, String text) async {
    final f = find.widgetWithText(TextField, label).first;
    await tester.ensureVisible(f);
    await tester.enterText(f, text);
    await tester.pump();
  }

  testWidgets('team pages: queue, messages, staff, roles, departments, activity, customers', (tester) async {
    freshKeystore({'ofk_vendor_token': token});
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final overflows = collectOverflows();

    await tester.pumpWidget(ProviderScope(retry: (_, _) => null, child: const KitchenLinkApp()));
    expect(await tester.until(find.text('Team Kitchen'), seconds: 30), isTrue);

    // ---- Team queue: the table's ticket, accept it ----
    await openMore(tester, 'Team queue');
    expect(await tester.until(find.text('2× Queue Dish')), isTrue, reason: 'the ticket is in the queue');
    final queue = await tester.runAsync(() => backend.ok('GET', '/vendor/team/queue', token: token));
    final ticket = ((queue!['groups'] as Map)['new'] as List).cast<Map>().first;
    if ((ticket['actions'] as List).contains('accept')) {
      await tapText(tester, 'Accept & start');
      final after = await tester.runAsync(() => backend.ok('GET', '/vendor/team/queue', token: token));
      final preparing = ((after!['groups'] as Map)['preparing'] as List).cast<Map>();
      expect(preparing.any((t) => t['id'] == ticket['id']), isTrue, reason: 'accepted from the app');
    }
    await back(tester);

    // ---- Team inbox: send a message to everyone, see it under Messages ----
    await openMore(tester, 'Team inbox');
    expect(await tester.until(find.text('Send a message')), isTrue);
    await tapText(tester, 'Send a message');
    await type(tester, 'Title', 'Staff meeting at 4');
    await type(tester, 'Message', 'Everyone in the back room please.');
    await tapText(tester, 'Send');
    await tapText(tester, 'Messages');
    expect(await tester.until(find.text('Staff meeting at 4'), seconds: 15), isTrue, reason: 'the message is in the inbox');
    await back(tester);

    // ---- Staff & roles: add an employee (password made by the server), then a role ----
    await openMore(tester, 'Staff & roles');
    expect(await tester.until(find.text('Add employee')), isTrue);
    await tapText(tester, 'Add employee');
    // Usernames are unique across kitchens, so each run uses its own name.
    final tag = (DateTime.now().millisecondsSinceEpoch % 100000).toString();
    await type(tester, 'Full name', 'Aline Barista $tag');
    await tapText(tester, 'Suggest');
    await tapText(tester, 'Add employee');
    expect(await tester.until(find.textContaining('Sign-in details for Aline Barista $tag'), seconds: 15), isTrue, reason: 'the new password is shown once');
    expect(find.textContaining('aline.barista.$tag'), findsWidgets);
    await tapText(tester, 'Done');
    final staff = await tester.runAsync(() => backend.ok('GET', '/vendor/staff', token: token));
    expect((staff!['staff'] as List).cast<Map>().any((s) => s['username'] == 'aline.barista.$tag'), isTrue);

    await tapText(tester, 'Roles');
    expect(await tester.until(find.text('Create new role')), isTrue);
    await tapText(tester, 'Create new role');
    await type(tester, 'Role name', 'Pastry chef');
    await tapText(tester, 'Create role');
    final roles = await tester.runAsync(() => backend.ok('GET', '/vendor/roles', token: token));
    expect((roles!['roles'] as List).cast<Map>().any((r) => r['name'] == 'Pastry chef'), isTrue, reason: 'the role was created');
    await tester.scrollUntilVisible(find.text('Pastry chef'), 300, scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).last, maxScrolls: 40);
    expect(find.text('Pastry chef'), findsWidgets, reason: 'the role is listed');
    await tapText(tester, 'Schedules');
    expect(await tester.until(find.text('Add shift')), isTrue, reason: 'schedules load');
    await back(tester);

    // ---- Departments: create one ----
    await openMore(tester, 'Departments');
    expect(await tester.until(find.text('Create department')), isTrue);
    await tapText(tester, 'Create department');
    await type(tester, 'Name', 'Coffee Bar');
    await tapText(tester, 'Create department');
    expect(await tester.until(find.text('Coffee Bar')), isTrue, reason: 'the department is listed');
    final deps = await tester.runAsync(() => backend.ok('GET', '/vendor/departments', token: token));
    expect((deps!['departments'] as List).cast<Map>().any((d) => d['name'] == 'Coffee Bar'), isTrue);
    await back(tester);

    // ---- Activity log: what we just did is recorded ----
    await openMore(tester, 'Activity log');
    expect(await tester.until(find.text('Everything')), isTrue);
    final activity = await tester.runAsync(() => backend.ok('GET', '/vendor/activity?limit=5', token: token));
    final first = (activity!['items'] as List).cast<Map>().first;
    expect(await tester.until(find.text((first['summary'] ?? first['action']) as String).first), isTrue, reason: 'the newest entry is listed');
    await back(tester);

    // ---- Customers: add a regular ----
    // More also has a "Customers" section heading: open the tile by its subtitle.
    await openMore(tester, 'Regulars, loyalty points and feedback');
    expect(await tester.until(find.text('Add customer')), isTrue);
    await tapText(tester, 'Add customer');
    await type(tester, 'Name', 'Regular Jean');
    await tapText(tester, 'Save');
    expect(await tester.until(find.text('Regular Jean'), seconds: 15), isTrue, reason: 'the customer is listed');
    await tapText(tester, 'Regular Jean');
    expect(await tester.until(find.text('Loyalty points')), isTrue, reason: 'the customer opens');
    await back(tester);
    await tapText(tester, 'Feedback');
    expect(await tester.until(find.text('Average rating')), isTrue);
    await back(tester);

    expect(overflows, isEmpty, reason: 'no layout overflow on the new pages');
    await tester.finish();
  }, timeout: const Timeout(Duration(minutes: 6)));
}
