import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:kitchenlink_mobile/api/api_client.dart';
import 'package:kitchenlink_mobile/client/customer_session.dart';
import 'package:kitchenlink_mobile/demo/demo_server.dart';
import 'package:kitchenlink_mobile/nav/admin_nav.dart';
import 'package:kitchenlink_mobile/neighbour/neighbour_api.dart';
import 'package:kitchenlink_mobile/neighbour/neighbour_screen.dart';
import 'package:kitchenlink_mobile/neighbour/neighbour_ui.dart';

/// My Neighbour in the app: the shared module every role opens, the
/// password sign-in calls, and the admin pages answered by the demo server.
Future<void> settle(WidgetTester tester, [int frames = 15]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

http.Response _json(Object body, [int status = 200]) => http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

void main() {
  test('uploads go up with their real type (the server checks it)', () {
    expect(ApiClient.mediaTypeOf('photo.JPG')?.mimeType, 'image/jpeg');
    expect(ApiClient.mediaTypeOf('clip.mov')?.mimeType, 'video/quicktime');
    expect(ApiClient.mediaTypeOf('licence.pdf')?.mimeType, 'application/pdf');
    expect(ApiClient.mediaTypeOf('notes.txt'), isNull);
  });

  test('helpers: initials and today\'s time', () {
    expect(nbInitials('Jean Habimana'), 'JH');
    expect(nbInitials(''), '?');
    final now = DateTime.now();
    expect(nbTime(now.toUtc().toIso8601String()), '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}');
  });

  test('admin notification links open the My Neighbour pages', () {
    expect(AdminRoute.fromLink('/admin-dashboard/support/neighbour').page.id, 'neighbour-reports');
    expect(AdminRoute.fromLink('/admin-dashboard/money/service-bookings').page.id, 'service-bookings');
    expect(AdminRoute.fromLink('/admin-dashboard/money/service-payouts').page.id, 'service-payouts');
  });

  test('demo server: handle a report, lift it, mark a payout sent', () async {
    final demo = DemoServer();
    const t = 'demo-token-admin';
    final open = (await demo.handle('GET', '/admin/neighbour/reports?status=open', null, t)) as Map;
    final report = (open['items'] as List).single as Map;
    expect(report['reported_name'], 'Eric N.');
    await demo.handle('POST', '/admin/neighbour/reports/nr1/resolve', {'action': 'restrict', 'days': 3}, t);
    final acted = (await demo.handle('GET', '/admin/neighbour/reports?status=actioned', null, t)) as Map;
    expect(((acted['items'] as List).single as Map)['reported_restricted_until'], isNotNull);
    await demo.handle('POST', '/admin/neighbour/reports/nr1/lift-restriction', {}, t);
    expect(((acted['items'] as List).single as Map)['reported_restricted_until'], isNull);

    final bookings = (await demo.handle('GET', '/admin/neighbour/service-bookings?q=wash', null, t)) as Map;
    expect((bookings['items'] as List).length, 1);
    expect(() => demo.handle('POST', '/admin/neighbour/service-payouts/sp1/complete', {'reference': ''}, t), throwsA(isA<ApiException>()));
    await demo.handle('POST', '/admin/neighbour/service-payouts/sp1/complete', {'reference': 'MOMO-77'}, t);
    final sent = (await demo.handle('GET', '/admin/neighbour/service-payouts?status=completed', null, t)) as Map;
    expect(((sent['items'] as List).single as Map)['reference'], 'MOMO-77');
  });

  test('password sign-in starts the customer session and hands back a new recovery code', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final sent = <String, Object?>{};
    final client = MockClient((request) async {
      sent[request.url.path] = jsonDecode(request.body);
      if (request.url.path.endsWith('/auth/password-login')) {
        return _json({'token': 't-customer', 'customer': {'name': 'Jean', 'username': 'jean_plumber', 'has_password': true}});
      }
      if (request.url.path.endsWith('/auth/recover')) {
        return _json({'token': 't-2', 'customer': {'name': 'Jean'}, 'recovery_code': 'ABCD-EFGH-IJKL-MNOP'});
      }
      return _json({'error': {'message': 'Not here'}}, 404);
    });
    await http.runWithClient(() async {
      final session = CustomerSession(ApiClient(baseUrl: 'http://api.test/api/v1'));
      expect(await session.passwordLogin(' jean_plumber ', 'secret123'), '');
      expect(session.isSignedIn, isTrue);
      expect(session.username, 'jean_plumber');
      expect(session.hasPassword, isTrue);
      expect(sent['/api/v1/auth/password-login'], {'identifier': 'jean_plumber', 'password': 'secret123'});
      expect(await session.recoverAccount('jean_plumber', 'abcd-efgh-ijkl-mnop', 'newpass99'), 'ABCD-EFGH-IJKL-MNOP');
      expect(session.token, 't-2');
    }, () => client);
  });

  testWidgets('My Neighbour: no chats yet shows everyone; Message opens the chat and sends', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final posted = <String>[];
    final client = MockClient((request) async {
      final path = request.url.path.replaceFirst('/api/v1', '');
      if (request.method == 'GET' && path == '/neighbour/conversations') return _json({'conversations': []});
      if (request.method == 'GET' && path == '/neighbour/people') {
        return _json({
          'people': [
            {'handle': 'h1', 'display_name': 'Aline Uwase', 'username': 'aline', 'online': true, 'services': ['Tailoring']},
          ],
          'meta': {'has_more': false},
        });
      }
      if (request.method == 'POST' && path == '/neighbour/conversations') {
        expect(jsonDecode(request.body), {'handle': 'h1'});
        return _json({'conversation': {'id': 'c1'}});
      }
      if (request.method == 'GET' && path == '/neighbour/conversations/c1') {
        return _json({
          'conversation': {'id': 'c1', 'title': 'Aline Uwase', 'category': 'direct', 'can_send': true, 'with': {'handle': 'h1', 'online': true}},
          'messages': [
            {'id': 'm1', 'body': 'Muraho!', 'mine': false, 'created_at': DateTime.now().toUtc().toIso8601String()},
          ],
          'has_more_before': false,
        });
      }
      if (request.method == 'POST' && path == '/neighbour/conversations/c1/messages') {
        posted.add(request.body);
        return _json({'message': {'id': 'm2'}}, 201);
      }
      if (request.method == 'POST' && path.endsWith('/typing')) return _json({'ok': true});
      return _json({'error': {'message': 'Not here'}}, 404);
    });
    await http.runWithClient(() async {
      final api = NeighbourApi.forToken('t-vendor', baseUrl: 'http://api.test/api/v1');
      await tester.pumpWidget(MaterialApp(home: NeighbourScreen(api: api)));
      await settle(tester);
      // The inbox is empty, so the list of everyone shows by itself.
      expect(find.text('Everyone on KitchenLink'), findsOneWidget);
      expect(find.text('Aline Uwase'), findsOneWidget);
      expect(find.text('Tailoring'), findsOneWidget);
      expect(find.text('Nearby services: book and pay'), findsOneWidget);

      await tester.tap(find.text('Message'));
      await settle(tester);
      expect(find.text('Muraho!'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, 'Hello Aline');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await settle(tester, 5);
      expect(posted.map(jsonDecode), [
        {'body': 'Hello Aline'},
      ]);
      // Leave the chat, so its 4-second refresh stops.
      await tester.pageBack();
      await settle(tester, 5);
      await tester.pumpWidget(const SizedBox());
      await settle(tester, 2);
    }, () => client);
  });
}
