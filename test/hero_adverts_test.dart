import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'package:kitchenlink_mobile/api/api_client.dart';
import 'package:kitchenlink_mobile/client/customer_session.dart';
import 'package:kitchenlink_mobile/client/market_app.dart';
import 'package:kitchenlink_mobile/client/screens/advertise_screen.dart';
import 'package:kitchenlink_mobile/client/widgets/hero_adverts.dart';
import 'package:kitchenlink_mobile/demo/demo_server.dart';
import 'package:kitchenlink_mobile/screens/admin_app.dart';

Future<void> step(WidgetTester tester, Duration total) async {
  final frames = total.inMilliseconds ~/ 100;
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

const _adverts = {
  'service': 'grocery',
  'interval_seconds': 5,
  'is_default': false,
  'adverts': [
    {'id': 'a1', 'service': 'grocery', 'title': 'Avocados this week', 'text': 'Fresh from Musanze.', 'image_url': '/uploads/a.png', 'link': '/groceries'},
    {'id': 'a2', 'service': 'grocery', 'title': 'Milk delivered', 'text': 'Every morning.', 'image_url': '/uploads/b.png', 'link': ''},
  ],
  'advertise': {'price_per_week_rwf': 3000, 'max_weeks': 12, 'interval_seconds': 5},
};

const _terms = {'price_per_week_rwf': 3000, 'max_weeks': 12, 'interval_seconds': 5, 'services': ['food', 'grocery', 'taxi', 'marketplace']};

http.Response _json(Object body, [int status = 200]) => http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

void main() {
  testWidgets("a service's adverts: picture, title and description, the next one after 5 seconds", (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final asked = <Uri>[];
    final mock = MockClient((request) async {
      final path = request.url.path.replaceFirst('/api/v1', '');
      if (path == '/home/hero-adverts') {
        asked.add(request.url);
        return http.Response(jsonEncode(_adverts), 200, headers: {'content-type': 'application/json'});
      }
      return http.Response('not found', 404);
    });
    await http.runWithClient(() async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MultiProvider(
        providers: marketProviders(ApiClient(baseUrl: 'http://localhost:4000/api/v1')),
        child: const MaterialApp(home: Scaffold(body: Padding(padding: EdgeInsets.all(16), child: HeroAdverts(service: 'grocery')))),
      ));
      await step(tester, const Duration(milliseconds: 300));
      expect(asked.single.queryParameters['service'], 'grocery');
      expect(find.byKey(const Key('hero-adverts-grocery')), findsOneWidget);
      expect(find.text('Avocados this week'), findsOneWidget);
      expect(find.text('Fresh from Musanze.'), findsOneWidget);
      expect(find.bySemanticsLabel('Advert 1 of 2'), findsOneWidget);

      // After 5 seconds the second one is showing.
      await step(tester, const Duration(milliseconds: 5800));
      expect(find.bySemanticsLabel('Advert 2 of 2'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }, () => mock);
  });

  testWidgets('no adverts or a failed load: nothing is shown and the page still works', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final mock = MockClient((request) async => http.Response(jsonEncode({'error': {'message': 'Down'}}), 500, headers: {'content-type': 'application/json'}));
    await http.runWithClient(() async {
      await tester.pumpWidget(MultiProvider(
        providers: marketProviders(ApiClient(baseUrl: 'http://localhost:4000/api/v1')),
        child: const MaterialApp(home: Scaffold(body: Column(children: [HeroAdverts(service: 'food'), Text('Below')]))),
      ));
      await step(tester, const Duration(milliseconds: 500));
      expect(find.byKey(const Key('hero-adverts-food')), findsNothing);
      expect(find.text('Below'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }, () => mock);
  });

  testWidgets('"Advertise here" under the adverts shows the weekly price and opens the Advertise page (sign in first)', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final mock = MockClient((request) async {
      final path = request.url.path.replaceFirst('/api/v1', '');
      if (path == '/home/hero-adverts') return _json(_adverts);
      if (path == '/hero-adverts/terms') return _json(_terms);
      return http.Response('not found', 404);
    });
    await http.runWithClient(() async {
      await tester.binding.setSurfaceSize(const Size(390, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MultiProvider(
        providers: marketProviders(ApiClient(baseUrl: 'http://localhost:4000/api/v1')),
        child: const MaterialApp(home: Scaffold(body: Padding(padding: EdgeInsets.all(16), child: HeroAdverts(service: 'grocery')))),
      ));
      await step(tester, const Duration(milliseconds: 300));
      expect(find.text('Advertise here · RWF 3,000 a week'), findsOneWidget);
      await tester.tap(find.byKey(const Key('advertise-link-grocery')));
      await step(tester, const Duration(milliseconds: 800));
      expect(find.byType(AdvertiseScreen), findsOneWidget);
      expect(find.text('RWF 3,000 a week'), findsOneWidget);
      expect(find.text('Sign in to advertise'), findsOneWidget);
      expect(find.byKey(const Key('advert-form')), findsNothing);
      expect(tester.takeException(), isNull);
    }, () => mock);
  });

  testWidgets('my adverts: the server decides the buttons; paying an approved one starts it, a waiting one can be cancelled', (tester) async {
    FlutterSecureStorage.setMockInitialValues({'ofk_access_token': 'customer-token', 'ofk_customer_name': 'Aline Uwase', 'ofk_customer_phone': '+250788123456', 'ofk_location_primer_v1': 'seen'});
    final calls = <String>[];
    var paid = false;
    var cancelled = false;
    Map<String, dynamic> approved() => {
          'id': 'ad1', 'service': 'grocery', 'title': 'Fresh bread', 'image_url': '/uploads/b.png', 'weeks': 2, 'price_rwf': 6000,
          'status': paid ? 'running' : 'awaiting_payment', 'can_pay': !paid, 'can_withdraw': !paid,
          if (paid) 'ends_at': '2027-01-15T10:00:00.000Z',
        };
    final waiting = {'id': 'ad2', 'service': 'marketplace', 'title': 'Honey', 'image_url': '/uploads/h.png', 'weeks': 1, 'price_rwf': 3000, 'status': 'pending_review', 'can_pay': false, 'can_withdraw': true};
    final mock = MockClient((request) async {
      final path = request.url.path.replaceFirst('/api/v1', '');
      calls.add('${request.method} $path${request.body.isEmpty ? '' : ' ${request.body}'}');
      return switch (path) {
        '/auth/me' => _json({'customer': {'id': 'c1', 'name': 'Aline Uwase', 'phone_number': '+250788123456'}}),
        '/hero-adverts/terms' => _json(_terms),
        '/hero-adverts/mine' => _json({..._terms, 'adverts': [approved(), if (!cancelled) waiting]}),
        '/hero-adverts/ad1/pay' => () {
            paid = true;
            return _json({'payment_status': 'paid', 'advert': approved()});
          }(),
        '/hero-adverts/ad2' => () {
            cancelled = true;
            return _json({'ok': true});
          }(),
        _ => _json(<String, dynamic>{}),
      };
    });
    await http.runWithClient(() async {
      await tester.binding.setSurfaceSize(const Size(390, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MultiProvider(
        providers: marketProviders(ApiClient(baseUrl: 'http://localhost:4000/api/v1')),
        child: const MaterialApp(home: AdvertiseScreen(service: 'grocery')),
      ));
      await step(tester, const Duration(milliseconds: 300));
      await tester.element(find.byType(AdvertiseScreen)).read<CustomerSession>().restore();
      await step(tester, const Duration(milliseconds: 300));
      // Signed in after the screen opened: my adverts load by themselves.
      await step(tester, const Duration(milliseconds: 800));

      expect(find.byKey(const Key('advert-form')), findsOneWidget);
      // No picture yet: nothing to send.
      expect(tester.widget<FilledButton>(find.byKey(const Key('advert-send'))).onPressed, isNull);
      expect(find.text('Approved: pay to start'), findsOneWidget);
      expect(find.text('Waiting for approval'), findsOneWidget);
      expect(find.byKey(const Key('advert-pay-ad2')), findsNothing, reason: 'not approved yet');

      await tester.tap(find.byKey(const Key('advert-pay-ad1')));
      await step(tester, const Duration(milliseconds: 600));
      expect(find.text('You pay RWF 6,000 by Mobile Money for 2 weeks. It starts as soon as the payment arrives.'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Pay').last);
      await step(tester, const Duration(milliseconds: 800));
      expect(calls.where((c) => c.startsWith('POST /hero-adverts/ad1/pay')).single, contains('"phone":"+250788123456"'));
      expect(find.text('Showing now'), findsOneWidget);
      expect(find.text('Until 15/1/2027'), findsOneWidget);

      await tester.tap(find.byKey(const Key('advert-cancel-ad2')));
      await step(tester, const Duration(milliseconds: 500));
      await tester.tap(find.widgetWithText(FilledButton, 'Cancel this advert'));
      await step(tester, const Duration(milliseconds: 800));
      expect(calls, contains('DELETE /hero-adverts/ad2'));
      expect(find.text('Honey'), findsNothing);
      expect(tester.takeException(), isNull);
    }, () => mock);
  });

  testWidgets('admin: a customer\'s advert waits under "Adverts people asked for"; approving it lets them pay', (tester) async {
    tester.view.physicalSize = const Size(420, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    FlutterSecureStorage.setMockInitialValues({'ofk_admin_token': 'demo-token-admin'});
    final demo = DemoServer();
    final client = MockClient((request) async {
      final path = request.url.path.replaceFirst('/api/v1', '') + (request.url.hasQuery ? '?${request.url.query}' : '');
      try {
        final data = await demo.handle(request.method, path, request.body.isEmpty ? null : jsonDecode(request.body), request.headers['Authorization']?.replaceFirst('Bearer ', ''));
        return _json(data as Object);
      } on ApiException catch (e) {
        return _json({'error': {'message': e.message, 'code': e.code}}, e.status);
      }
    });
    await http.runWithClient(() async {
      await tester.pumpWidget(buildAdminApp());
      await step(tester, const Duration(seconds: 2));
      await tester.tap(find.text('More').last);
      await step(tester, const Duration(seconds: 1));
      // The menu's Owner section (the last "Owner" is the signed-in admin's role).
      final owner = find.text('Owner').first;
      await tester.ensureVisible(owner);
      await step(tester, const Duration(milliseconds: 300));
      await tester.tap(owner);
      await step(tester, const Duration(milliseconds: 600));
      final item = find.text('Hero adverts').last;
      await tester.ensureVisible(item);
      await step(tester, const Duration(milliseconds: 300));
      await tester.tap(item);
      await step(tester, const Duration(seconds: 2));

      expect(find.byKey(const Key('advert-requests')), findsOneWidget);
      expect(find.text('Handmade baskets'), findsOneWidget);
      expect(find.text('To review'), findsOneWidget);
      expect(find.text('Marketplace · 2 weeks · RWF 6,000'), findsOneWidget);
      expect(find.text('Sent by Aline Uwase · 0788123456'), findsOneWidget);
      await tester.tap(find.text('Approve'));
      await step(tester, const Duration(seconds: 1));
      expect(find.text('Approved, not paid yet'), findsOneWidget);
      expect(find.text('Approve'), findsNothing);
      expect(tester.takeException(), isNull);
    }, () => client);
  });
}
