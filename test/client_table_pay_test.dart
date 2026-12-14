import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'package:kitchenlink_mobile/api/api_client.dart';
import 'package:kitchenlink_mobile/client/client_theme.dart';
import 'package:kitchenlink_mobile/client/market_app.dart';
import 'package:kitchenlink_mobile/client/screens/table_pay_screen.dart';

/// Paying at a restaurant table ("Pay for Others"), against an in-memory
/// backend that answers like the real one (`/dine-in/...` and `/tables/...`).
class TableBackend {
  final calls = <String>[];
  final bodies = <String, Map<String, dynamic>>{};
  final keys = <String, String?>{};
  bool friendJoined = false;
  String paymentStatus = 'processing';

  http.Response _json(Object body, [int status = 200]) => http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

  static const code = 'ABCD-EFGH-JKLM-NPQR-STUV-WXYZ';

  Future<http.Response> handle(http.Request req) async {
    final path = req.url.path.replaceFirst('/api/v1', '');
    final key = '${req.method} $path';
    calls.add(key);
    keys[key] = req.headers['X-Dining-Session-Key'] ?? req.headers['x-dining-session-key'];
    final body = req.body.isEmpty ? <String, dynamic>{} : (jsonDecode(req.body) as Map).cast<String, dynamic>();
    if (req.method != 'GET') bodies[key] = body;
    switch ((req.method, path)) {
      case ('POST', '/dine-in/kitchens/v1/seat-sessions'):
        return _json({
          'customer_session_id': 'cs1',
          'seat_number': 2,
          'session_key': 'seat-key-1',
          'seat_token': 'tok-2',
          'table': {'label': 'T4', 'seat_number': 2},
          'kitchen': {'id': 'v1', 'name': 'Inzozi'},
        }, 201);
      case ('GET', '/tables/tok-2/payment-seats'):
        return _json({
          'seats': [
            {'customer_session_id': 'cs1', 'seat_number': 2, 'is_you': true, 'balance_rwf': 6000, 'payment_status': 'unpaid', 'payable': true, 'balance_version': 'v-a'},
            if (friendJoined)
              {'customer_session_id': 'cs3', 'seat_number': 3, 'is_you': false, 'balance_rwf': 4500, 'payment_status': 'unpaid', 'payable': true, 'balance_version': 'v-b'},
          ],
        });
      case ('POST', '/tables/tok-2/payment-authorizations'):
        return _json({'authorization_id': 'auth1', 'code': code, 'seat_number': 2, 'expires_at': '2026-12-14T12:15:00.000Z'}, 201);
      case ('POST', '/tables/tok-2/payment-authorizations/join'):
        friendJoined = true;
        return _json({'status': 'authorized'});
      case ('POST', '/tables/tok-2/payments'):
        return _json({'id': 'pay1', 'reference': 'TP-0001', 'status': 'processing', 'amount_rwf': 10500}, 201);
      case ('POST', '/tables/tok-2/payments/pay1/check'):
        return _json({'id': 'pay1', 'reference': 'TP-0001', 'status': paymentStatus, 'amount_rwf': 10500});
    }
    return _json({'error': {'code': 'NOT_FOUND', 'message': 'Not here.'}}, 404);
  }
}

Future<void> settle(WidgetTester tester, [int frames = 15]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> tapText(WidgetTester tester, String text) async {
  final finder = find.text(text).last;
  await tester.ensureVisible(finder);
  await settle(tester, 3);
  await tester.tap(finder);
  await settle(tester);
}

void main() {
  testWidgets('at a table: open my seat, use a friend\'s code, pay both seats by mobile money', (tester) async {
    tester.view.physicalSize = const Size(420, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    FlutterSecureStorage.setMockInitialValues({});
    final backend = TableBackend();
    await http.runWithClient(() async {
      await tester.pumpWidget(
        MultiProvider(
          providers: marketProviders(ApiClient(baseUrl: 'http://localhost:4000/api/v1')),
          child: MaterialApp(theme: buildClientTheme(), home: const TablePayScreen(vendorId: 'v1', vendorName: 'Inzozi')),
        ),
      );
      await settle(tester);

      // The seat: the numbers on the table's sticker.
      expect(find.text('Which seat are you at?'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Table number'), 'T4');
      await tester.enterText(find.widgetWithText(TextField, 'Seat number'), '2');
      await tapText(tester, 'Open my seat');
      expect(backend.bodies['POST /dine-in/kitchens/v1/seat-sessions'], {'table_number': 'T4', 'seat_number': 2});
      expect(find.text('Table T4 · Seat 2'), findsOneWidget);
      expect(find.text('Seat 2 · You'), findsOneWidget);
      expect(backend.keys['GET /tables/tok-2/payment-seats'], 'seat-key-1', reason: 'every seat call carries the private seat key');

      // Let someone pay my bill: a one-time code to share.
      await tapText(tester, 'Create a code');
      expect(find.text(TableBackend.code), findsOneWidget);

      // Pay for someone else: their code adds their seat to my list.
      await tester.enterText(find.widgetWithText(TextField, 'Code from their seat'), 'WXYZ-1234-5678-9ABC-DEFG-HJKL');
      await settle(tester, 3);
      await tapText(tester, 'Use code');
      expect(backend.bodies['POST /tables/tok-2/payment-authorizations/join'], {'code': 'WXYZ-1234-5678-9ABC-DEFG-HJKL'});
      expect(find.text('Seat 3'), findsOneWidget);

      // Both seats, the whole bill each, one mobile money payment.
      await tester.tap(find.text('Seat 2 · You'));
      await settle(tester, 3);
      await tester.tap(find.text('Seat 3'));
      await settle(tester, 3);
      await tester.enterText(find.widgetWithText(TextField, 'Mobile money number'), '0788123456');
      await settle(tester, 3);
      await tapText(tester, 'Pay RWF 10,500');
      final paid = backend.bodies['POST /tables/tok-2/payments']!;
      expect(paid['seats'], [
        {'customer_session_id': 'cs1', 'amount_rwf': 6000, 'balance_version': 'v-a'},
        {'customer_session_id': 'cs3', 'amount_rwf': 4500, 'balance_version': 'v-b'},
      ]);
      expect(paid['payment_details'], {'phone': '0788123456'});
      expect(paid['idempotency_key'], isA<String>());
      expect(find.textContaining('Payment prompt sent'), findsOneWidget);

      // The phone approves: the app checks and confirms.
      backend.paymentStatus = 'successful';
      await tester.pump(const Duration(seconds: 5));
      await settle(tester);
      expect(backend.calls, contains('POST /tables/tok-2/payments/pay1/check'));
      expect(find.text('Payment confirmed. Reference: TP-0001'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
    }, () => MockClient(backend.handle));
  });
}
