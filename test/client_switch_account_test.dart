// "Switch account" is easy to find: first in the account menu, at the top of
// the profile, and on every tab of My Neighbour (for a customer). Each opens
// the same chooser as My accounts, from GET /identity/workspaces.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'package:kitchenlink_mobile/api/api_client.dart';
import 'package:kitchenlink_mobile/client/market_app.dart';
import 'package:kitchenlink_mobile/client/customer_session.dart';
import 'package:kitchenlink_mobile/client/screens/account_screens.dart';
import 'package:kitchenlink_mobile/neighbour/neighbour_api.dart';
import 'package:kitchenlink_mobile/neighbour/neighbour_screen.dart';

Future<void> settle(WidgetTester tester, [int frames = 20]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

const _signedIn = {
  'ofk_access_token': 'customer-token',
  'ofk_customer_name': 'Aline Uwase',
  'ofk_customer_phone': '+250788123456',
  'ofk_location_primer_v1': 'seen',
};

http.Response _json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

MockClient _backend(List<String> calls) => MockClient((request) async {
      final path = request.url.path.replaceFirst('/api/v1', '');
      calls.add('${request.method} $path');
      return _json(switch (path) {
        '/auth/me' => {
            'customer': {'id': 'c1', 'name': 'Aline Uwase', 'phone_number': '+250788123456'},
          },
        '/identity/workspaces' => {
            'workspaces': [
              {'id': 'w1', 'type': 'customer', 'name': 'Aline Uwase', 'current': true},
              {'id': 'w2', 'type': 'vendor', 'name': 'Aline Kitchen', 'label': 'Kitchen'},
            ],
          },
        '/notifications' => {'notifications': [], 'unread_count': 0},
        '/orders' => {'orders': []},
        '/cart' => {'items': []},
        '/wishlist' => {'items': []},
        '/neighbour/conversations' => {'conversations': []},
        '/neighbour/people' => {'people': [], 'meta': {'has_more': false}},
        _ => <String, dynamic>{},
      });
    });

void expectChooser() {
  expect(find.text("Choose an account. One you have opens; one you don't have lets you sign up with your number."), findsOneWidget);
  final sheet = find.byType(BottomSheet);
  expect(find.descendant(of: sheet, matching: find.text('Aline Kitchen')), findsOneWidget);
  expect(find.descendant(of: sheet, matching: find.text('In use now')), findsOneWidget);
}

void main() {
  testWidgets('the account menu shows Switch account first and it opens the chooser', (tester) async {
    FlutterSecureStorage.setMockInitialValues(Map.of(_signedIn));
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final calls = <String>[];
    await http.runWithClient(() async {
      await tester.pumpWidget(MultiProvider(
        providers: marketProviders(ApiClient(baseUrl: 'http://localhost:4000/api/v1')),
        child: const KitchenLinkMarketApp(),
      ));
      await settle(tester);
      await tester.tap(find.text('Aline').last);
      await settle(tester);
      final button = find.byKey(const ValueKey('account-menu-switch'));
      expect(button, findsOneWidget);
      // Above the menu's first entry, so it is seen without scrolling.
      expect(tester.getTopLeft(button).dy, lessThan(tester.getTopLeft(find.text('My profile')).dy));
      expect(find.text('My accounts'), findsOneWidget, reason: 'the old entry stays');
      await tester.tap(button);
      await settle(tester);
      expect(calls, contains('GET /identity/workspaces'));
      expectChooser();
      await tester.pumpWidget(const SizedBox());
    }, () => _backend(calls));
  });

  testWidgets('the profile shows Switch account at the top', (tester) async {
    FlutterSecureStorage.setMockInitialValues(Map.of(_signedIn));
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final calls = <String>[];
    await http.runWithClient(() async {
      await tester.pumpWidget(MultiProvider(
        providers: marketProviders(ApiClient(baseUrl: 'http://localhost:4000/api/v1')),
        child: const MaterialApp(home: ProfileScreen()),
      ));
      await settle(tester);
      await tester.element(find.byType(ProfileScreen)).read<CustomerSession>().restore();
      await settle(tester);
      final button = find.byKey(const ValueKey('profile-switch-account'));
      expect(button.hitTestable(), findsOneWidget, reason: 'on screen without scrolling');
      await tester.tap(button);
      await settle(tester);
      expectChooser();
      await tester.pumpWidget(const SizedBox());
    }, () => _backend(calls));
  });

  testWidgets('My Neighbour keeps Switch account in sight on every tab', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final calls = <String>[];
    var opened = 0;
    await http.runWithClient(() async {
      final api = NeighbourApi.forToken('t', baseUrl: 'http://api.test/api/v1');
      await tester.pumpWidget(MaterialApp(
        home: NeighbourScreen(api: api, onSwitchAccount: (_) async => opened++),
      ));
      await settle(tester);
      final row = find.byKey(const ValueKey('neighbour-switch-account'));
      for (final tab in ['Chats', 'Everyone', 'Groups', 'Posts']) {
        await tester.tap(find.text(tab).first);
        await settle(tester, 5);
        expect(row.hitTestable(), findsOneWidget, reason: tab);
      }
      await tester.tap(row);
      await settle(tester, 3);
      expect(opened, 1);

      // Kitchens and delivery workers open My Neighbour without it.
      await tester.pumpWidget(MaterialApp(home: NeighbourScreen(api: api)));
      await settle(tester, 5);
      expect(row, findsNothing);
      await tester.pumpWidget(const SizedBox());
    }, () => _backend(calls));
  });
}
