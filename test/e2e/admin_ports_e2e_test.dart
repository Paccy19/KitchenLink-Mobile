// End-to-end: the admin pages ported from the website (Partnerships, Big
// events, kitchen consent, signed-in devices) on the REAL admin screens against
// a REAL scratch backend. See e2e_support.dart for how to run it.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kitchenlink_mobile/screens/admin_app.dart';

import 'e2e_support.dart';

Future<void> tapText(WidgetTester tester, String text) async {
  final item = find.text(text).last;
  await tester.ensureVisible(item);
  await tester.settle(rounds: 2);
  await tester.tap(item);
  await tester.settle();
}

Future<void> openMenu(WidgetTester tester, String section, String page) async {
  await tester.tap(find.text('More').last);
  await tester.settle(rounds: 4);
  if (find.text(page).hitTestable().evaluate().isEmpty) await tapText(tester, section);
  await tapText(tester, page);
}

void main() {
  final backend = Backend(kE2eApi);
  setUpAll(() => HttpOverrides.global = null); // allow real network in tests

  testWidgets('admin ports on a real backend: consent, devices, partnerships, big events', (tester) async {
    tester.view.physicalSize = const Size(420, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await loadAppFonts();
    fakeAppDirectories();

    // A caterer kitchen, approved, to propose changes to.
    final files = E2eFiles.create();
    final stamp = DateTime.now().millisecondsSinceEpoch % 1000000;
    final phone = '0788${stamp.toString().padLeft(6, '0')}';
    final name = 'Consent Caterer $stamp';
    final registered = await tester.runAsync(() => registerVendorFixture(backend, files, phone, name: name, vendorType: 'caterer'));
    final vendorId = '${(registered!['vendor'] as Map)['id']}';
    await tester.runAsync(() => backend.approveVendor(vendorId));
    final adminToken = (await tester.runAsync(backend.adminToken))!;

    // The backend refuses the old direct switch.
    final (status, refused) = (await tester.runAsync(() => backend.call('PATCH', '/admin/vendors/$vendorId/nationwide', body: {'enabled': true}, token: adminToken)))!;
    expect(status, 403);
    expect(((refused as Map)['error'] as Map)['code'], 'CONSENT_REQUIRED');

    freshKeystore({'ofk_admin_token': adminToken});
    await tester.pumpWidget(buildAdminApp());
    expect(await tester.until(find.text('More')), isTrue);

    // ---- Vendors → the kitchen: propose a type, invite, withdraw ----
    await openMenu(tester, 'Operations', 'Vendors');
    expect(await tester.until(find.text(name)), isTrue);
    // The row's "View" (the scratch database has this one kitchen first).
    final view = find.text('View').first;
    await tester.ensureVisible(view);
    await tester.tap(view);
    expect(await tester.until(find.text('Nationwide events')), isTrue);

    await tapText(tester, 'Propose type…');
    await tapText(tester, 'Restaurant');
    await tester.enterText(find.widgetWithText(TextField, 'Why? (shown to the kitchen)').first, 'You serve full meals now');
    await tapText(tester, 'Send proposal');
    expect(await tester.until(find.textContaining('Proposed (not active)')), isTrue);
    var vendor = await tester.runAsync(() => backend.ok('GET', '/admin/vendors/$vendorId', token: adminToken));
    expect((vendor!['vendor'] as Map)['vendor_type'], 'caterer', reason: 'the type changes only if the kitchen accepts');
    var consent = await tester.runAsync(() => backend.ok('GET', '/admin/vendors/$vendorId/consent-requests', token: adminToken));
    var latest = (consent!['requests'] as List).first as Map;
    expect(latest['kind'], 'vendor_type');
    expect(latest['proposed_value'], 'restaurant');
    expect(latest['status'], 'pending');

    final inviteLabel = find.text('Invite to nationwide events').evaluate().isNotEmpty ? 'Invite to nationwide events' : 'Ask the kitchen to confirm';
    await tapText(tester, inviteLabel);
    expect(await tester.until(find.text('Consent requests')), isTrue);
    consent = await tester.runAsync(() => backend.ok('GET', '/admin/vendors/$vendorId/consent-requests', token: adminToken));
    final kinds = [for (final r in consent!['requests'] as List) (r as Map)['kind']];
    expect(kinds, containsAll(['vendor_type', 'nationwide']));

    // Withdraw the type proposal.
    await tapText(tester, 'Withdraw request');
    await tester.settle(rounds: 8);
    consent = await tester.runAsync(() => backend.ok('GET', '/admin/vendors/$vendorId/consent-requests', token: adminToken));
    final withdrawn = (consent!['requests'] as List).where((r) => (r as Map)['status'] == 'withdrawn');
    expect(withdrawn, isNotEmpty);
    await tester.pageBack();
    await tester.settle();

    // ---- Account → Profile → Signed-in devices ----
    await openMenu(tester, 'Account', 'Profile');
    expect(await tester.until(find.text('Sign out')), isTrue);
    expect(find.text('Signed-in devices'), findsWidgets);
    expect(find.textContaining('Last used'), findsWidgets);

    // ---- Partnerships → Hosts & events ----
    await openMenu(tester, 'Partnerships', 'Hosts & events');
    expect(await tester.until(find.text('Host applications')), isTrue);

    // ---- Operations → Big events: save the pricing ----
    await openMenu(tester, 'Operations', 'Big events');
    expect(await tester.until(find.text('Save pricing')), isTrue);
    await tapText(tester, 'Save pricing');
    expect(await tester.until(find.textContaining('Last saved')), isTrue);
    final pricing = await tester.runAsync(() => backend.ok('GET', '/admin/settings/big-event-delivery', token: adminToken));
    expect(pricing, isNotNull);

    await tester.finish();
  }, skip: !e2eEnabled, timeout: const Timeout(Duration(minutes: 4)));
}
