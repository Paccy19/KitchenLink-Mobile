import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:kitchenlink_mobile/api/api_client.dart';
import 'package:kitchenlink_mobile/demo/demo_server.dart';
import 'package:kitchenlink_mobile/screens/admin_app.dart';

/// An order's own commission (the website's CommissionSection on an order),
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
  testWidgets('order commission: set 12% for one order with a reason', (tester) async {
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
      await tapText(tester, 'Orders');
      await settle(tester, 10);
      final details = find.text('Details');
      await tester.ensureVisible(details.first);
      await tester.tap(details.first);
      await settle(tester, 15);
      expect(find.text('Commission rules'), findsOneWidget);

      await tapText(tester, 'Set commission for this order');
      final percent = find.byType(TextField).at(find.byType(TextField).evaluate().length - 2);
      await tester.enterText(percent, '12');
      await tester.enterText(find.widgetWithText(TextField, 'e.g. Launch promotion'), 'Launch promotion');
      await settle(tester, 3);
      expect(find.textContaining('Platform keeps'), findsWidgets);
      await tapText(tester, 'Save');
      await settle(tester, 10);

      final list = await read('/admin/orders?limit=50');
      final changed = (list['items'] as List).cast<Map>().where((o) => o['commission_override'] != null).toList();
      expect(changed.length, 1);
      expect((changed.first['commission_override'] as Map)['percent'], 12);
      expect(find.text('Set for this order'), findsOneWidget);
      expect(find.text('Reason: Launch promotion'), findsOneWidget);
    }, () => client);
  });
}
