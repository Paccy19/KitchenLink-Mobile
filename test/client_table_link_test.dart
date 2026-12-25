import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenlink_mobile/client/location.dart';
import 'package:kitchenlink_mobile/client/screens/table_menu_screen.dart';
import 'package:kitchenlink_mobile/client/screens/taxi_shared_screen.dart';
import 'package:kitchenlink_mobile/client/table_link.dart';
import 'package:kitchenlink_mobile/root/kitchenlink_root.dart';

String _keep(Map<String, Object> data) => base64Url.encode(utf8.encode(jsonEncode(data))).replaceAll('=', '');

void main() {
  test('"Keep this link" adds the orders and the seat to this phone, like the website', () async {
    FlutterSecureStorage.setMockInitialValues({
      'ofk_table_orders_tok': jsonEncode([
        {'id': 'o1', 'key': 'k1', 'number': 'A-1'},
      ]),
    });
    final packed = _keep({
      'o': [
        ['o1', 'k1', 'A-1'],
        ['o2', 'k2', 'A-2'],
      ],
      's': 'seat-key',
    });
    await importKept('tok', 'keep=$packed');
    const storage = FlutterSecureStorage();
    final orders = jsonDecode((await storage.read(key: 'ofk_table_orders_tok'))!) as List;
    expect(orders.map((o) => o['id']), ['o1', 'o2']);
    expect(orders.last['key'], 'k2');
    expect(await storage.read(key: 'ofk_table_session_tok'), 'seat-key');

    // A seat already open on this phone is kept; a damaged link changes nothing.
    await importKept('tok', 'keep=${_keep({'s': 'other'})}');
    expect(await storage.read(key: 'ofk_table_session_tok'), 'seat-key');
    await importKept('tok', 'keep=%%%');
    expect((jsonDecode((await storage.read(key: 'ofk_table_orders_tok'))!) as List).length, 2);
  });

  test('only a table menu link is taken', () async {
    FlutterSecureStorage.setMockInitialValues({});
    expect(await TableLinks.open(Uri.parse('https://igikoni.online/kitchens/1')), isFalse);
    expect(TableLinks.pending.value, isNull);
    expect(await TableLinks.open(Uri.parse('https://igikoni.online/menu/abc')), isTrue);
    expect(TableLinks.pending.value, 'abc');
    TableLinks.pending.value = null;
  });

  test('a shared taxi ride link is taken too', () async {
    expect(sharedRideTokenFromUrl('https://igikoni.online/taxi/shared/abcDEF123_-xyz4567890'), 'abcDEF123_-xyz4567890');
    expect(sharedRideTokenFromUrl('https://igikoni.online/shared/x'), isNull);
    expect(await TableLinks.open(Uri.parse('https://igikoni.online/taxi/shared/tok-1')), isTrue);
    expect(TableLinks.pendingRide.value, 'tok-1');
    expect(TableLinks.pending.value, isNull);
    TableLinks.pendingRide.value = null;
  });

  test('a fresh GPS fix of a signed-in customer is sent once; a chosen place never', () {
    final location = ClientLocation();
    var signedIn = false;
    final sent = <(double, double, int?)>[];
    final reporter = LocationReporter(location, () => signedIn, (lat, lng, acc) async => sent.add((lat, lng, acc)));
    addTearDown(reporter.dispose);

    location.lat = -1.95;
    location.lng = 30.06;
    location.accuracyM = 12;
    location.source = LocationSource.gps;
    location.fixedAt = DateTime.now();
    location.notifyListeners();
    expect(sent, isEmpty, reason: 'not signed in');

    signedIn = true;
    reporter.check();
    expect(sent, [(-1.95, 30.06, 12)], reason: 'sent after signing in');
    location.notifyListeners();
    expect(sent.length, 1, reason: 'the same fix is not sent twice');

    location.source = LocationSource.manual;
    location.fixedAt = DateTime.now().add(const Duration(seconds: 1));
    location.notifyListeners();
    expect(sent.length, 1, reason: 'a picked neighbourhood is not the customer’s position');
  });

  for (final (who, stored) in [
    ('the marketplace', <String, String>{}),
    ('a signed-in kitchen (a visit, its role is kept)', {'ofk_app_role': 'vendor', 'ofk_vendor_token': 't'}),
  ]) {
    testWidgets('a /menu link opened from outside the app opens the table menu, from $who', (tester) async {
      FlutterSecureStorage.setMockInitialValues(stored);
      final links = StreamController<Uri>();
      addTearDown(links.close);
      await tester.pumpWidget(KitchenLinkRoot(links: links.stream));
      await tester.pump(const Duration(milliseconds: 300));
      links.add(Uri.parse('https://igikoni.online/menu/tbl-123'));
      for (var i = 0; i < 20 && find.byType(TableMenuScreen).evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(TableMenuScreen), findsOneWidget);
      expect(tester.widget<TableMenuScreen>(find.byType(TableMenuScreen)).token, 'tbl-123');
      expect(await const FlutterSecureStorage().read(key: 'ofk_app_role'), stored['ofk_app_role']);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
    });
  }
}
