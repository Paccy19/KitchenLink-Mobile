import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'package:kitchenlink_mobile/api/api_client.dart';
import 'package:kitchenlink_mobile/client/location.dart';
import 'package:kitchenlink_mobile/client/market_app.dart';
import 'package:kitchenlink_mobile/client/screens/search_screen.dart';
import 'package:kitchenlink_mobile/client/screens/service_screens.dart';
import 'package:kitchenlink_mobile/client/widgets/home_style.dart';

// The tiles' drawn scenes and the search's debounce: time is stepped, not settled.
Future<void> settle(WidgetTester tester, [int frames = 10]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

const _found = {
  'query': 'mango',
  'service': 'all',
  'groups': [
    {
      'key': 'food',
      'label': 'Food',
      'total': 7,
      'items': [
        {'kind': 'dish', 'id': 'd1', 'title': 'Mango salad', 'subtitle': 'Mango Tree Kitchen', 'image_url': null, 'price_rwf': 3000, 'price_label': null, 'link': '/vendor/v1?dish=d1'},
        {'kind': 'kitchen', 'id': 'v1', 'title': 'Mango Tree Kitchen', 'subtitle': 'Restaurant · Kimihurura', 'image_url': null, 'price_rwf': null, 'price_label': null, 'link': '/vendor/v1'},
      ],
    },
    {
      'key': 'grocery',
      'label': 'Groceries',
      'total': 1,
      'items': [
        {'kind': 'product', 'id': 'p1', 'title': 'Mango juice 1 l', 'subtitle': 'Kacyiru Grocer', 'image_url': null, 'price_rwf': 1200, 'price_label': null, 'link': '/vendor/g1/store'},
      ],
    },
  ],
};

void main() {
  test('the pages match every word typed, and a service only sees its own', () {
    expect(matchSearchPages('my orders', 'all').map((p) => p.link), ['/orders']);
    expect(matchSearchPages('car', 'all').map((p) => p.title), containsAll(['Rent a car', 'List a car', 'Get a taxi']));
    expect(matchSearchPages('car', 'taxi').map((p) => p.title), isNot(contains('Rent a car')));
    expect(matchSearchPages('m', 'all'), isEmpty, reason: 'at least 2 letters');
  });

  testWidgets('the search asks GET /search and shows each service, then the pages', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final asked = <Uri>[];
    final mock = MockClient((request) async {
      final path = request.url.path.replaceFirst('/api/v1', '');
      if (path == '/search') asked.add(request.url);
      final body = path == '/search' ? _found : <String, dynamic>{};
      return http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});
    });
    await http.runWithClient(() async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MultiProvider(
        providers: marketProviders(ApiClient(baseUrl: 'http://localhost:4000/api/v1')),
        child: const MaterialApp(home: SiteSearchScreen()),
      ));
      await settle(tester, 3);
      await tester.enterText(find.byKey(const Key('site-search-field')), 'mango');
      await settle(tester, 6);
      expect(asked.single.queryParameters['q'], 'mango');
      expect(asked.single.queryParameters.containsKey('service'), isFalse, reason: 'the whole site');
      expect(find.text('FOOD'), findsOneWidget);
      expect(find.text('GROCERIES'), findsOneWidget);
      expect(find.text('Mango salad'), findsOneWidget);
      expect(find.text('Mango juice 1 l'), findsOneWidget);
      expect(find.text('1,200 RWF'), findsOneWidget, reason: "the app's own price format");
      // Food has more than it shows: "See all in Food" searches Food only.
      expect(find.text('See all in Food'), findsOneWidget);
      expect(find.text('See all in Groceries'), findsNothing);
      expect(find.text('Sign in to search Nearby services and cars for rent too.'), findsOneWidget);
      await tester.tap(find.text('See all in Food'));
      await settle(tester, 8);
      expect(asked.last.queryParameters['service'], 'food');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }, () => mock);
  });

  testWidgets('"Search in Taxi" asks for Taxi only', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final asked = <Uri>[];
    final mock = MockClient((request) async {
      final path = request.url.path.replaceFirst('/api/v1', '');
      if (path == '/search') asked.add(request.url);
      return http.Response(jsonEncode(path == '/search' ? {'query': 'kimi', 'service': 'taxi', 'groups': []} : <String, dynamic>{}), 200, headers: {'content-type': 'application/json'});
    });
    await http.runWithClient(() async {
      await tester.pumpWidget(MultiProvider(
        providers: marketProviders(ApiClient(baseUrl: 'http://localhost:4000/api/v1')),
        child: const MaterialApp(home: Scaffold(body: Padding(padding: EdgeInsets.all(16), child: ServiceSearchField(service: 'taxi', label: 'Search in Taxi')))),
      ));
      await settle(tester, 3);
      await tester.tap(find.byKey(const Key('service-search-taxi')));
      await settle(tester, 5);
      await tester.enterText(find.byKey(const Key('site-search-field')), 'kimi');
      await settle(tester, 6);
      expect(asked.single.queryParameters['service'], 'taxi');
      expect(find.text('Nothing found for “kimi”.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }, () => mock);
  });

  testWidgets('the home top bar has a search button', (tester) async {
    var opened = 0;
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: HomeTopBar(location: ClientLocation(), onLocation: () {}, onTheme: () {}, onNeighbour: () {}, onSearch: () => opened++)),
    ));
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const ValueKey('header-search')));
    expect(opened, 1);
  });

  testWidgets('tapping a tile on the home screen fades the other tiles away first', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    addTearDown(() => ServiceSwitcher.picking.value = null);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Padding(padding: EdgeInsets.all(16), child: ServiceSwitcher(active: 'food')))));
    ServiceSwitcher.picking.value = 'grocery';
    await settle(tester, 4);
    double opacityOf(String label) => tester.widget<AnimatedOpacity>(find.ancestor(of: find.text(label), matching: find.byType(AnimatedOpacity)).first).opacity;
    expect(opacityOf('Groceries'), 1);
    expect(opacityOf('Food'), 0);
    expect(opacityOf('Taxi'), 0);
    expect(opacityOf('Marketplace'), 0);
    ServiceSwitcher.picking.value = null;
    await settle(tester, 4);
    expect(opacityOf('Taxi'), 1, reason: 'back on the home screen every tile shows again');
  });
}
