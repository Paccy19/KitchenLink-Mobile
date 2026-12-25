// End-to-end: a GROCERY SHOP on the phone. A real supermarket is registered and
// approved, sells tomatoes by the half kilo, and a real customer orders 1.5 kg
// ("replace with something similar" allowed). In the app's real Shop screen the
// tomatoes have run out: the shop replaces them with plum tomatoes (never for
// more), and the stock history shows it. See e2e_support.dart to run.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenlink_mobile/app/app.dart';

import 'e2e_support.dart';

String _uniquePhone([int offset = 0]) => '078${((DateTime.now().millisecondsSinceEpoch + offset) % 10000000).toString().padLeft(7, '0')}';

void main() {
  if (!e2eEnabled) {
    test('grocery shop tests need a backend (see test/e2e/e2e_support.dart)', () {}, skip: 'no E2E backend configured');
    return;
  }

  final backend = Backend(kE2eApi);
  late E2eFiles files;
  late String shopToken, customerToken, orderId, plumId;

  setUpAll(() async {
    HttpOverrides.global = null;
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadAppFonts();
    fakeAppDirectories();
    files = E2eFiles.create();

    final phone = _uniquePhone();
    final registered = await registerVendorFixture(backend, files, phone, name: 'Phone Fresh Market', vendorType: 'supermarket');
    final shopId = (registered['vendor'] as Map)['id'] as String;
    await backend.approveVendor(shopId);
    shopToken = await backend.vendorToken(phone);
    await backend.ok('PATCH', '/vendor/availability', body: {'is_open': true}, token: shopToken);
    await backend.ok('PUT', '/vendor/modules/store', body: {'enabled': true}, token: shopToken);
    final tomatoes = await backend.ok('POST', '/vendor/store/products',
        body: {'name': 'Tomatoes', 'unit': 'kg', 'unit_amount': 0.5, 'unit_price_rwf': 1200, 'stock': 40, 'status': 'published'}, token: shopToken);
    final plum = await backend.ok('POST', '/vendor/store/products',
        body: {'name': 'Plum tomatoes', 'unit': 'kg', 'unit_amount': 0.5, 'unit_price_rwf': 1400, 'stock': 20, 'status': 'published'}, token: shopToken);
    plumId = plum['id'] as String;
    expect(tomatoes['price_rwf'], 600, reason: 'the server works out the half kilo');

    final customerPhone = _uniquePhone(11);
    customerToken = await backend.customerToken(customerPhone, 'Grocery Customer');
    await backend.ok('POST', '/cart', body: {'product_id': tomatoes['id'], 'quantity': 3, 'substitution': 'similar'}, token: customerToken);
    final order = await backend.ok('POST', '/orders/checkout',
        body: {'service': 'grocery', 'fulfillment': 'pickup', 'payment_method': 'mobile_money', 'payment_details': {'phone': customerPhone}},
        token: customerToken);
    orderId = order['id'] as String;
    expect(order['service'], 'grocery');
  });

  testWidgets('SHOP (UI): the order shows 1.5 kg and the choice; the shop replaces the tomatoes; the stock history logs it', (tester) async {
    freshKeystore({'ofk_vendor_token': shopToken});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(ProviderScope(retry: (_, _) => null, child: const KitchenLinkApp()));
    expect(await tester.until(find.text('Phone Fresh Market'), seconds: 30), isTrue, reason: 'dashboard of THIS shop');
    await tester.tap(find.text('More').last);
    expect(await tester.until(find.text('Shop')), isTrue, reason: 'a grocery shop sees "Shop", not "Store"');
    // More is a long list: bring the Shop entry on screen before tapping it.
    await tester.ensureVisible(find.text('Shop'));
    await tester.settle(rounds: 2);
    await tester.tap(find.text('Shop'));
    expect(await tester.until(find.text('Your products, their stock and your orders. Sell by the piece, the kg or the litre.')), isTrue, reason: 'the Shop screen opened');
    await tester.settle(rounds: 4);
    await tester.tap(find.text('Orders').last);
    expect(await tester.until(find.textContaining('1.5 kg Tomatoes')), isTrue, reason: 'the line is in kilos');
    expect(find.text('If out: replace with something similar'), findsOneWidget);

    await tester.tap(find.byTooltip('Tomatoes is not available'));
    expect(await tester.until(find.text('Plum tomatoes')), isTrue, reason: 'the shop picks a similar product');
    await tester.settle(rounds: 3);
    await tester.tap(find.text('Pick').first);
    await tester.settle(rounds: 2);
    await tester.tap(find.text('Replace'));
    expect(await tester.until(find.text('The customer has been told.')), isTrue);
    expect(await tester.until(find.text('Replaces Tomatoes')), isTrue, reason: 'the order now shows the replacement');

    // The backend holds it: same quantity, never more money.
    final (_, after) = (await tester.runAsync(() => backend.call('GET', '/orders/$orderId', token: customerToken)))!;
    final line = ((after as Map)['items'] as List).cast<Map>().firstWhere((i) => i['substituted_for'] == 'Tomatoes');
    expect(line['name'], 'Plum tomatoes');
    expect(line['subtotal_rwf'], 1800, reason: '1.5 kg of plum tomatoes would be 2,100: the customer still pays 1,800');

    // Products: the plum tomatoes' stock history shows the substitution.
    await tester.tap(find.text('Products').last);
    expect(await tester.until(find.byTooltip('Stock history of Plum tomatoes')), isTrue);
    expect(find.textContaining('per kg'), findsWidgets);
    await tester.tap(find.byTooltip('Stock history of Plum tomatoes'));
    expect(await tester.until(find.textContaining('Substitution')), isTrue);
    expect(find.text('-1.5 kg'), findsOneWidget);
    expect(find.textContaining('Opening stock'), findsOneWidget);
    final (_, history) = (await tester.runAsync(() => backend.call('GET', '/vendor/store/products/$plumId/stock-history', token: shopToken)))!;
    expect(((history as Map)['movements'] as List).first['reason'], 'substitution');
    await tester.finish();
  }, timeout: const Timeout(Duration(minutes: 3)));
}
