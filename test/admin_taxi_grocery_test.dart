import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:kitchenlink_mobile/api/api_client.dart';
import 'package:kitchenlink_mobile/demo/demo_server.dart';
import 'package:kitchenlink_mobile/screens/admin_app.dart';

/// The admin's Grocery products and Taxi pages, answered by the demo server
/// (the admin role's default), the way the app runs them.
Future<void> settle(WidgetTester tester, [int frames = 15]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> openPage(WidgetTester tester, String label) async {
  await tester.tap(find.text('More').last);
  await settle(tester, 10);
  // The menu's sections are dropdowns: open Operations unless it is open already.
  if (find.text(label).evaluate().isEmpty) {
    await tester.tap(find.text('Operations').last);
    await settle(tester, 3);
  }
  final item = find.text(label).last;
  await tester.ensureVisible(item);
  await settle(tester, 3);
  await tester.tap(item);
  await settle(tester, 15);
}

void main() {
  testWidgets('grocery products: hide one with a reason, show it again; taxi says it is closed', (tester) async {
    tester.view.physicalSize = const Size(420, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    FlutterSecureStorage.setMockInitialValues({'ofk_admin_token': 'demo-token-admin'});
    final demo = DemoServer();
    final client = MockClient((request) async {
      final path = request.url.path.replaceFirst('/api/v1', '') + (request.url.hasQuery ? '?${request.url.query}' : '');
      try {
        final data = await demo.handle(request.method, path, request.body.isEmpty ? null : jsonDecode(request.body), request.headers['Authorization']?.replaceFirst('Bearer ', ''));
        return http.Response(jsonEncode(data), 200, headers: {'content-type': 'application/json'});
      } on ApiException catch (e) {
        return http.Response(jsonEncode({'error': {'message': e.message, 'code': e.code}}), e.status, headers: {'content-type': 'application/json'});
      }
    });
    await http.runWithClient(() async {
      await tester.pumpWidget(buildAdminApp());
      await settle(tester, 20);

      await openPage(tester, 'Grocery products');
      expect(find.text('Tomatoes'), findsOneWidget);
      expect(find.textContaining('Kigali Fresh Market · 600 RWF / 0.5 kg · stock 20 kg'), findsOneWidget);

      // Hide the eggs: a reason is needed, the shop sees it.
      final eggsHide = find.descendant(of: find.ancestor(of: find.text('Eggs (30)'), matching: find.byType(Column)).first, matching: find.text('Hide'));
      await tester.ensureVisible(eggsHide);
      await tester.tap(eggsHide);
      await settle(tester, 5);
      await tester.enterText(find.byType(TextField).last, 'Wrong price');
      await tester.tap(find.text('Hide it'));
      await settle(tester, 10);
      // The demo server waits on a real timer: read it in real time.
      final hidden = (await tester.runAsync(() => demo.handle('GET', '/admin/grocery/products?search=eggs', null, 'demo-token-admin'))) as Map;
      expect(((hidden['items'] as List).first as Map)['status'], 'archived');
      expect(find.text('Show again'), findsOneWidget);
      await tester.tap(find.text('Show again'));
      await settle(tester, 10);
      final shown = (await tester.runAsync(() => demo.handle('GET', '/admin/grocery/products?search=eggs', null, 'demo-token-admin'))) as Map;
      expect(((shown['items'] as List).first as Map)['status'], 'published');

      await openPage(tester, 'Taxi');
      expect(find.text('Taxi is closed to customers (the server setting TAXI_ENABLED is off).'), findsOneWidget);
      expect(find.text('Platform fees earned'), findsOneWidget);
      final driversTab = find.widgetWithText(ChoiceChip, 'Drivers');
      await tester.ensureVisible(driversTab);
      await settle(tester, 3);
      await tester.tap(driversTab);
      await settle(tester, 10);
      expect(find.text('No drivers here'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 20));
    }, () => client);
  });
}
