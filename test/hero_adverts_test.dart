import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'package:kitchenlink_mobile/api/api_client.dart';
import 'package:kitchenlink_mobile/client/market_app.dart';
import 'package:kitchenlink_mobile/client/widgets/hero_adverts.dart';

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
};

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
}
