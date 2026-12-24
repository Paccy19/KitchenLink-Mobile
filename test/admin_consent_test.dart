import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:kitchenlink_mobile/api/api_client.dart';
import 'package:kitchenlink_mobile/demo/demo_server.dart';
import 'package:kitchenlink_mobile/screens/admin_app.dart';

/// Vendors → kitchen detail: type proposals and nationwide invitations need the
/// kitchen's consent (the website's VendorConsentAdmin), on the demo server.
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
  testWidgets('vendor consent: review list, propose a type, invite, withdraw, no direct switch', (tester) async {
    tester.view.physicalSize = const Size(420, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    FlutterSecureStorage.setMockInitialValues({'ofk_admin_token': 'demo-token-admin'});
    // The kitchen location map caches tiles in the phone's cache folder.
    final dir = Directory.systemTemp.createTempSync('kl_consent_').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => dir);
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

    // The server refuses the old direct switch.
    final refused = await tester.runAsync(() async {
      try {
        await demo.handle('PATCH', '/admin/vendors/v1/nationwide', {'enabled': true}, 'demo-token-admin');
        return null;
      } on ApiException catch (e) {
        return e.code;
      }
    });
    expect(refused, 'CONSENT_REQUIRED');

    await http.runWithClient(() async {
      await tester.pumpWidget(buildAdminApp());
      await settle(tester, 20);
      await tester.tap(find.text('More').last);
      await settle(tester, 10);
      if (find.text('Vendors').hitTestable().evaluate().isEmpty) await tapText(tester, 'Operations');
      await tapText(tester, 'Vendors');

      // The caterer was on before consent was asked: it needs review.
      expect(find.textContaining('nationwide orders without having agreed'), findsOneWidget);
      expect(find.text('Consent to review'), findsWidgets);
      await tester.tap(find.widgetWithText(ActionChip, 'Umuganura Caterers'));
      await settle(tester, 15);
      expect(find.textContaining('needs review'), findsOneWidget);
      await tapText(tester, 'Ask the kitchen to confirm');
      expect(find.text('Invitation sent. Nothing changes unless the kitchen accepts.'), findsOneWidget);
      var consent = await read('/admin/vendors/v5/consent-requests');
      expect(((consent['requests'] as List).first as Map)['kind'], 'nationwide');
      expect(find.text('Consent requests'), findsOneWidget);

      // Withdraw it: nothing changed.
      await tapText(tester, 'Withdraw request');
      consent = await read('/admin/vendors/v5/consent-requests');
      expect(((consent['requests'] as List).first as Map)['status'], 'withdrawn');
      expect(find.text('Withdrawn'), findsOneWidget);

      // Propose a type: the kitchen keeps its type until it accepts.
      await tapText(tester, 'Propose type…');
      await tapText(tester, 'Restaurant');
      await tester.enterText(find.widgetWithText(TextField, 'Why? (shown to the kitchen)').first, 'You serve full meals now');
      await tapText(tester, 'Send proposal');
      await settle(tester, 10);
      expect(find.text('Proposal sent. The type changes only if the kitchen accepts.'), findsOneWidget);
      final vendor = await read('/admin/vendors/v5');
      expect((vendor['vendor'] as Map)['vendor_type'], 'caterer');
      consent = await read('/admin/vendors/v5/consent-requests');
      final latest = (consent['requests'] as List).first as Map;
      expect(latest['kind'], 'vendor_type');
      expect(latest['proposed_value'], 'restaurant');
      expect(latest['reason'], 'You serve full meals now');
      expect(find.textContaining('Proposed (not active)'), findsOneWidget);
      // Let the toast and the map's timers finish.
      await settle(tester, 60);
      await tester.pumpWidget(const SizedBox());
      await settle(tester, 10);
    }, () => client);
  });
}
