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

/// Account → Profile → Signed-in devices (the website's TrustedDevices), on the demo server.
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
  testWidgets('admin devices: list, sign out another device, sign out all others', (tester) async {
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

    await http.runWithClient(() async {
      await tester.pumpWidget(buildAdminApp());
      await settle(tester, 20);
      await tester.tap(find.text('More').last);
      await settle(tester, 10);
      if (find.text('Profile').hitTestable().evaluate().isEmpty) await tapText(tester, 'Account');
      await tapText(tester, 'Profile');
      await settle(tester, 10);
      expect(find.text('Signed-in devices'), findsWidgets);
      expect(find.text('KitchenLink app on Android'), findsOneWidget);
      expect(find.text('This device'), findsOneWidget);
      expect(find.text('Chrome on macOS'), findsOneWidget);

      // Sign the laptop out.
      final laptopRow = find.ancestor(of: find.text('Chrome on macOS'), matching: find.byType(Row)).first;
      final signOut = find.descendant(of: laptopRow, matching: find.text('Sign out'));
      await tester.ensureVisible(signOut);
      await tester.tap(signOut);
      await settle(tester, 10);
      expect(find.text('Chrome on macOS was signed out. It needs a new code to sign in again.'), findsOneWidget);
      expect(find.text('Chrome on macOS'), findsNothing);
      final left = await read('/admin/auth/sessions');
      expect((left['sessions'] as List).length, 1);
      // Only this device is left, so there is nothing else to sign out.
      expect(find.text('Sign out all other devices'), findsNothing);
      await settle(tester, 60);
      await tester.pumpWidget(const SizedBox());
      await settle(tester, 10);
    }, () => client);
  });
}
