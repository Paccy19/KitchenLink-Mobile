import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:kitchenlink_mobile/api/api_client.dart';
import 'package:kitchenlink_mobile/client/market_models.dart' show KitchenRef;
import 'package:kitchenlink_mobile/demo/demo_server.dart';
import 'package:kitchenlink_mobile/nav/admin_nav.dart';
import 'package:kitchenlink_mobile/screens/admin_app.dart';
import 'package:kitchenlink_mobile/ui/vendor_types.dart';

/// The Marketplace catalogue in the app: shop types use the shop basket, the
/// admin's catalogue page answered by the demo server, its notification links.
Future<void> settle(WidgetTester tester, [int frames = 15]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  test('Marketplace shop types go in the shop basket, food kitchens in the food one', () {
    for (final code in ['general_shop', 'electronics', 'fashion', 'beauty', 'home_living', 'other_shop']) {
      expect(serviceOfType(code), 'grocery', reason: code);
      expect(isShopType(code), isTrue, reason: code);
      expect(vendorTypeOf(code).code, code);
    }
    expect(serviceOfType('supermarket'), 'grocery');
    expect(isShopType('supermarket'), isFalse);
    expect(serviceOfType('restaurant'), 'food');
    expect(KitchenRef(id: 'v1', name: 'Shop', typeCode: 'electronics').service, 'grocery');
    expect(vendorTypeOf('fashion').label, 'Clothes & Shoes');
  });

  test('a category request notification opens the catalogue on its tab', () {
    final route = AdminRoute.fromLink('/admin-dashboard/marketplace/requests');
    expect(route.page.id, 'marketplace');
    expect(route.params['tab'], 'requests');
  });

  test('demo server: tree, inherited fields, saving a template, answering a request', () async {
    final demo = DemoServer();
    const t = 'demo-token-admin';
    final tree = (await demo.handle('GET', '/admin/marketplace/categories', null, t)) as Map;
    final roots = tree['categories'] as List;
    expect(roots.map((c) => (c as Map)['name']), contains('Electronics & Technology'));
    // Smartphones inherit Brand (Electronics) and Storage / Colour / Engraving (Phones).
    final template = (await demo.handle('GET', '/admin/marketplace/categories/mc3/template', null, t)) as Map;
    final rows = (template['attributes'] as List).cast<Map>();
    expect(rows.map((r) => (r['attribute'] as Map)['name']), containsAll(['Brand', 'Storage', 'Colour', 'Engraving']));
    expect(rows.every((r) => r['inherited'] == true), isTrue);
    // Switch Engraving off for smartphones only.
    final saved = (await demo.handle('PUT', '/admin/marketplace/categories/mc3/template', {
      'attributes': [
        {'attribute_id': 'ma5', 'role': 'customization', 'required': false, 'disabled': true},
      ],
    }, t)) as Map;
    final engraving = (saved['attributes'] as List).cast<Map>().firstWhere((r) => (r['attribute'] as Map)['id'] == 'ma5');
    expect(engraving['disabled'], isTrue);
    expect(engraving['inherited'], isTrue);
    expect((saved['category'] as Map)['template_version'], 2);
    // Approving a shop's request makes the category; a closed request can't be answered again.
    final answered = (await demo.handle('POST', '/admin/marketplace/category-requests/mr1/review', {'action': 'approve', 'name': 'Drones', 'parent_id': 'mc1', 'note': ''}, t)) as Map;
    expect((answered['request'] as Map)['status'], 'approved');
    expect(() => demo.handle('POST', '/admin/marketplace/category-requests/mr1/review', {'action': 'reject', 'note': 'x'}, t), throwsA(isA<ApiException>()));
    // Declining needs a message to the shop.
    await demo.handle('POST', '/admin/marketplace/attributes', {'name': 'Wattage', 'type': 'measurement', 'units': 'W, kW'}, t);
    final attrs = (await demo.handle('GET', '/admin/marketplace/attributes?q=watt', null, t)) as Map;
    expect(((attrs['attributes'] as List).single as Map)['units'], ['W', 'kW']);
  });

  testWidgets('admin: the catalogue page lists the tree and opens a category\'s fields', (tester) async {
    tester.view.physicalSize = const Size(420, 2000);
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
    await http.runWithClient(() async {
      await tester.pumpWidget(buildAdminApp());
      await settle(tester, 20);
      await tester.tap(find.text('More').last);
      await settle(tester, 10);
      // The menu's sections are dropdowns: open Operations first.
      await tester.tap(find.text('Operations').last);
      await settle(tester, 3);
      final item = find.text('Marketplace catalogue').last;
      await tester.ensureVisible(item);
      await settle(tester, 3);
      await tester.tap(item);
      await settle(tester, 15);

      expect(find.text('Electronics & Technology'), findsOneWidget);
      expect(find.text('Fashion & Apparel'), findsOneWidget);
      // Open the first category's fields: Brand comes from its own template.
      final fields = find.text('Fields').first;
      await tester.ensureVisible(fields);
      await tester.tap(fields);
      await settle(tester, 15);
      expect(find.text('Fields of Electronics & Technology'), findsOneWidget);
      expect(find.text('Brand'), findsWidgets);
      await tester.tap(find.text('Close').last);
      await settle(tester, 10);

      // The requests tab shows the shop's waiting request.
      await tester.tap(find.text('Requests').first);
      await settle(tester, 15);
      expect(find.text('Drones'), findsOneWidget);
      expect(find.text('Add it'), findsOneWidget);
    }, () => client);
  });
}
