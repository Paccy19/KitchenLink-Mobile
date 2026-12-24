import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:kitchenlink_mobile/api/api_client.dart';
import 'package:kitchenlink_mobile/demo/demo_server.dart';
import 'package:kitchenlink_mobile/screens/admin_app.dart';

/// Operations → Big events (the website's AdminDeliveryManagementPage),
/// answered by the demo server the way the admin app runs by default.
Future<void> settle(WidgetTester tester, [int frames = 15]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> tapText(WidgetTester tester, String text) async {
  final item = find.text(text).last;
  await tester.ensureVisible(item);
  await settle(tester, 3);
  await tester.tap(item);
  await settle(tester, 8);
}

void main() {
  testWidgets('big events: save pricing, open a disputed request and resolve it', (tester) async {
    tester.view.physicalSize = const Size(420, 2400);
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
    Future<Map> read(String path) async => (await tester.runAsync(() => demo.handle('GET', path, null, 'demo-token-admin'))) as Map;

    await http.runWithClient(() async {
      await tester.pumpWidget(buildAdminApp());
      await settle(tester, 20);

      await tester.tap(find.text('More').last);
      await settle(tester, 10);
      await tapText(tester, 'Operations');
      await tapText(tester, 'Big events');
      expect(find.text('Big-event delivery pricing'), findsOneWidget);
      expect(find.text('Using the starting values (not saved yet).'), findsOneWidget);

      // Change the starting fee and save.
      final starting = find.descendant(of: find.ancestor(of: find.text('Starting fee (RWF)'), matching: find.byType(Column)).first, matching: find.byType(TextField));
      await tester.enterText(starting, '6000');
      await settle(tester, 3);
      await tapText(tester, 'Save pricing');
      final pricing = await read('/admin/settings/big-event-delivery');
      expect(pricing['starting_fee_rwf'], 6000);
      expect(pricing['saved'], true);
      expect(find.text('Big-event delivery pricing saved. It applies to new quotes and orders.'), findsOneWidget);

      // The disputed request: resolve it with a fee reduction.
      await tapText(tester, 'SD-000124');
      await settle(tester, 10);
      expect(find.text('The food arrived two hours late.'), findsWidgets);
      expect(find.text('Resolve the dispute'.toUpperCase()), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, '0'), '10000');
      await tester.enterText(find.widgetWithText(TextField, 'What was decided (both sides see this)'), 'Late delivery: 10,000 off');
      await settle(tester, 3);
      await tapText(tester, 'Resolve');
      await settle(tester, 10);
      final resolved = await read('/admin/special-deliveries/sd1');
      expect(resolved['status'], 'completed');
      expect((resolved['dispute'] as Map)['fee_reduced_by_rwf'], 10000);
      expect(find.text('Dispute resolved.'), findsOneWidget);
    }, () => client);
  });
}
