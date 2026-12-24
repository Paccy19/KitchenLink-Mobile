import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:kitchenlink_mobile/api/api_client.dart';
import 'package:kitchenlink_mobile/demo/demo_server.dart';
import 'package:kitchenlink_mobile/screens/admin_app.dart';

/// Partnerships → Hosts & events (the website's AdminHostsPage), answered by
/// the demo server the way the admin app runs by default.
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
  testWidgets('partnerships: approve and reject hosts, verify an event, pay a host', (tester) async {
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

      // The menu: Partnerships is its own section.
      await tester.tap(find.text('More').last);
      await settle(tester, 10);
      await tapText(tester, 'Partnerships');
      await tapText(tester, 'Hosts & events');
      expect(find.text('Host applications'), findsOneWidget);
      expect(find.text('Aline Events'), findsOneWidget);
      expect(find.text('Friday dinner club'), findsOneWidget);

      // Reject needs a reason.
      await tapText(tester, 'Reject');
      await tester.tap(find.text('OK'));
      await settle(tester, 5);
      expect(find.text('Write a reason so the applicant knows what to fix.'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, 'Add your ID photo');
      await tester.tap(find.text('OK'));
      await settle(tester, 10);
      var hosts = await read('/admin/hosts');
      expect(((hosts['hosts'] as List).first as Map)['status'], 'rejected');

      // A rejected host can still be approved.
      await tapText(tester, 'Approve');
      hosts = await read('/admin/hosts');
      expect(((hosts['hosts'] as List).first as Map)['status'], 'approved');

      // Verify the event's attendance.
      await tapText(tester, 'Verify completion');
      await tester.enterText(find.byType(TextField).last, '38');
      await tester.tap(find.text('OK'));
      await settle(tester, 10);
      final events = await read('/admin/hosts/events');
      expect(((events['events'] as List).first as Map)['actual_attendance'], 38);
      expect(find.text('Verify completion'), findsNothing);

      // Mark the payout paid with a reference.
      await tapText(tester, 'Mark paid');
      await tester.enterText(find.byType(TextField).last, 'MM-778');
      await tester.tap(find.text('OK'));
      await settle(tester, 10);
      final payouts = await read('/admin/host-withdrawals');
      final payout = (payouts['withdrawals'] as List).first as Map;
      expect(payout['status'], 'completed');
      expect(payout['reference'], 'MM-778');
      expect(find.text('Mark paid'), findsNothing);
    }, () => client);
  });
}
