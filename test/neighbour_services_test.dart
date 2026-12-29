import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:kitchenlink_mobile/api/api_client.dart';
import 'package:kitchenlink_mobile/demo/demo_server.dart';
import 'package:kitchenlink_mobile/i18n/language.dart';
import 'package:kitchenlink_mobile/nav/admin_nav.dart';
import 'package:kitchenlink_mobile/neighbour/neighbour_api.dart';
import 'package:kitchenlink_mobile/neighbour/service_menu_parts.dart';
import 'package:kitchenlink_mobile/neighbour/services_screen.dart';
import 'package:kitchenlink_mobile/screens/admin_app.dart';

/// Nearby service menus in the app: the pricing helpers, the quotation and
/// price-change calls, the customer's choices and the server's price, and the
/// admin's Nearby services page on the demo server.
Future<void> settle(WidgetTester tester, [int frames = 15]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

List<Json> nbListOf(Object? v) => [for (final x in (v as List? ?? const [])) (x as Map).cast<String, dynamic>()];

http.Response _json(Object body, [int status = 200]) => http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

void main() {
  test('money and lengths read like the website', () {
    expect(smRwf(12500), 'RWF 12,500');
    expect(smRwf(-300), 'RWF -300');
    expect(smDuration(45), '45 min');
    expect(smDuration(90), '1 h 30 min');
    expect(smDuration(120), '2 h');
  });

  test('the editor sends only what was filled in, without its own keys', () {
    final body = smConfigBody({
      'pricing': {'model': 'PACKAGE', 'price_rwf': 15000, 'includes': [' Wash ', '', 'Dry']},
      'duration_minutes': 60,
      'option_groups': [
        {'_k': 'k1', 'name': 'Size', 'kind': 'single', 'options': [{'_k': 'k2', 'name': 'Large', 'price_rwf': 500}, {'name': ' '}]},
        {'name': ''},
      ],
      'add_ons': [{'name': 'Ironing', 'price_rwf': 1000}, {'name': ''}],
      'quantities': <Map<String, dynamic>>[],
      'requirements': [{'label': 'Which floor?', 'kind': 'choice', 'choices': ['1', ' ', '2']}, {'label': ' '}],
    });
    expect(body['pricing'], {'model': 'PACKAGE', 'price_rwf': 15000, 'includes': ['Wash', 'Dry']});
    expect(body['option_groups'], [
      {'name': 'Size', 'kind': 'single', 'options': [{'name': 'Large', 'price_rwf': 500}]},
    ]);
    expect(body['add_ons'], [{'name': 'Ironing', 'price_rwf': 1000}]);
    expect(body['requirements'], [{'label': 'Which floor?', 'kind': 'choice', 'choices': ['1', '2']}]);
    // An old service without a configuration opens as a fixed price.
    expect(smConfigOf({'price_rwf': 3000})['pricing'], {'model': 'FIXED', 'price_rwf': 3000});
    expect(smConfigOf({})['duration_minutes'], 30);
  });

  test('the simple form: what it can show, and turning another pricing into it', () {
    expect(smIsSimpleConfig({'pricing': {'model': 'FIXED', 'price_rwf': 2000}, 'option_groups': <Json>[]}), isTrue);
    final haircut = {
      'pricing': {'model': 'VARIANT', 'price_rwf': 0},
      'duration_minutes': 30,
      'option_groups': [
        {'id': 'og_style', 'name': 'Style', 'kind': 'single', 'required': true, 'options': [{'id': 'op_a', 'name': 'Fade', 'price_rwf': 3000, 'duration_minutes': 10}]},
      ],
    };
    expect(smIsSimpleConfig(haircut), isTrue);
    expect(smIsSimpleConfig({...haircut, 'requirements': [{'label': 'Which floor?'}]}), isFalse);
    expect(smIsSimpleConfig({'pricing': {'model': 'PER_UNIT', 'price_rwf': 800}}), isFalse);
    expect(smIsSimpleConfig({'pricing': {'model': 'FIXED', 'price_rwf': 2000, 'minimum_charge_rwf': 5000}}), isFalse);

    // Priced by length: each length becomes a type with its own time and price.
    final massage = smToSimpleConfig({
      'pricing': {'model': 'DURATION', 'durations': [{'id': 'du_1', 'minutes': 60, 'price_rwf': 20000}, {'id': 'du_2', 'minutes': 90, 'price_rwf': 28000}]},
      'duration_minutes': 60,
      'option_groups': [{'id': 'og_p', 'name': 'Pressure', 'kind': 'single', 'required': true, 'options': [{'id': 'op_l', 'name': 'Light'}]}],
      'requirements': [{'label': 'Anything we should know?'}],
    }, smFormWords({'type_group': 'Massage type'}));
    expect(smIsSimpleConfig(massage), isTrue);
    expect(massage['pricing'], {'model': 'VARIANT', 'price_rwf': 0});
    expect(massage['duration_minutes'], 60);
    final group = nbListOf(massage['option_groups']).single;
    expect(group['name'], 'Massage type');
    expect([for (final o in nbListOf(group['options'])) [o['name'], o['price_rwf'], o['duration_minutes']]], [['1 h', 20000, 0], ['1 h 30 min', 28000, 30]]);
    expect(massage['requirements'], isEmpty);
    // A per-kg price keeps its price as one fixed price.
    final washing = smToSimpleConfig({'pricing': {'model': 'PER_UNIT', 'price_rwf': 800}, 'duration_minutes': 30, 'option_groups': <Json>[]});
    expect(washing['pricing'], {'model': 'FIXED', 'price_rwf': 800});
    // Words: the category's over the plain ones.
    expect(smFormWords({'types': 'vehicle types'})['types'], 'vehicle types');
    expect(smFormWords(null)['type_name'], 'e.g. Small, Large');
  });

  testWidgets('the simple form: the category\'s examples; types each keep their own time and price; extras', (tester) async {
    tester.view.physicalSize = const Size(430, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Json config = {'pricing': {'model': 'FIXED', 'price_rwf': 2500}, 'duration_minutes': 30, 'option_groups': <Json>[], 'add_ons': <Json>[]};
    final words = {'types': 'vehicle types', 'type_group': 'Vehicle type', 'type_name': 'e.g. Saloon car, SUV', 'extra_name': 'e.g. Engine wash, Waxing'};
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => SingleChildScrollView(
            child: SimpleServiceEditor(value: config, words: words, onChanged: (v) => setState(() => config = v)),
          ),
        ),
      ),
    ));
    expect(find.text('Vehicle types'), findsOneWidget);
    expect(find.text('Only if it comes in different vehicle types, each with its own time and price.'), findsOneWidget);
    expect(find.text('Price (RWF)'), findsOneWidget, reason: 'without types: one price and one time');

    await tester.tap(find.text('Add vehicle types'));
    await tester.pump();
    expect(find.text('Vehicle types (1)'), findsOneWidget);
    expect(find.text('e.g. Saloon car, SUV'), findsOneWidget);
    final types = find.descendant(of: find.byKey(const ValueKey('simple-types')), matching: find.byType(TextFormField));
    await tester.enterText(types.at(0), 'Saloon car');
    await tester.pump();
    await tester.enterText(types.at(1), '2000');
    await tester.pump();
    await tester.tap(find.text('Add another'));
    await tester.pump();
    await tester.enterText(types.at(2), 'SUV');
    await tester.pump();
    await tester.enterText(types.at(3), '4500');
    await tester.pump();
    await tester.pump();
    final times = find.descendant(of: find.byKey(const ValueKey('simple-types')), matching: find.byType(DropdownButtonFormField<int>));
    await tester.tap(times.at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1 h').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add an extra'));
    await tester.pump();
    final extras = find.descendant(of: find.byKey(const ValueKey('simple-extras')), matching: find.byType(TextFormField));
    expect(find.text('e.g. Engine wash, Waxing'), findsOneWidget);
    await tester.enterText(extras.at(0), 'Engine wash');
    await tester.pump();
    await tester.enterText(extras.at(1), '1500');
    await tester.pump();
    await tester.pump();

    final body = smConfigBody(config);
    expect(body['pricing'], {'model': 'VARIANT', 'price_rwf': 0});
    expect(body['duration_minutes'], 30, reason: 'the shortest type is the base');
    final group = nbListOf(body['option_groups']).single;
    expect(group['name'], 'Vehicle type');
    expect(group['required'], isTrue);
    expect([for (final o in nbListOf(group['options'])) [o['name'], o['price_rwf'], o['duration_minutes']]], [['Saloon car', 2000, 0], ['SUV', 4500, 30]]);
    expect([for (final a in nbListOf(body['add_ons'])) [a['name'], a['price_rwf']]], [['Engine wash', 1500]]);
    expect(body.toString().contains('_k'), isFalse, reason: 'local keys stay on the phone');

    // Removing every type goes back to one price and one time.
    await tester.tap(find.byTooltip('Remove').first);
    await tester.pump();
    await tester.tap(find.byTooltip('Remove').first);
    await tester.pump();
    expect(config['pricing'], {'model': 'FIXED', 'price_rwf': 4500});
    expect(config['duration_minutes'], 60);
    expect(find.text('Price (RWF)'), findsWidgets);
  });

  test('several services from the list become one: each a type with its own time and lowest price; extras merged', () {
    final combo = smCombineTemplates([
      {'name': 'Basic wash', 'category': 'car_wash', 'duration_minutes': 30, 'from_price_rwf': 1500, 'add_ons': [{'id': 'ad_1', 'name': 'Tyre shine', 'price_rwf': 500}]},
      {'name': 'Premium wash', 'category': 'car_wash', 'duration_minutes': 60, 'from_price_rwf': 2500, 'add_ons': [{'id': 'ad_2', 'name': 'tyre shine', 'price_rwf': 700}, {'name': 'Waxing', 'price_rwf': 3000}]},
    ], 'Car Wash');
    expect(combo['name'], 'Car Wash');
    expect(combo['category'], 'car_wash');
    expect(smIsSimpleConfig(combo), isTrue);
    final body = smConfigBody(combo);
    expect(body['duration_minutes'], 30);
    final group = nbListOf(body['option_groups']).single;
    expect(group['name'], 'Service');
    expect([for (final o in nbListOf(group['options'])) [o['name'], o['price_rwf'], o['duration_minutes']]], [['Basic wash', 1500, 0], ['Premium wash', 2500, 30]]);
    expect([for (final a in nbListOf(body['add_ons'])) [a['name'], a['price_rwf']]], [['Tyre shine', 500], ['Waxing', 3000]]);
    expect(body.toString().contains('ad_1'), isFalse, reason: 'the defaults\' extras are copied, not linked');
  });

  test('the simple form in Kinyarwanda', () {
    addTearDown(() => AppLanguage.instance.value = 'en');
    AppLanguage.instance.value = 'rw';
    expect(tr('Add vehicle types'), "Ongeraho ubwoko bw'imodoka");
    expect(tr('Vehicle types (2)'), "Ubwoko bw'imodoka (2)");
    expect(tr('Only if it comes in different styles, each with its own time and price.'), startsWith('Niba gusa ifite imiterere'));
    expect(tr('e.g. Saloon car, SUV'), 'urugero: Imodoka nto, SUV');
    expect(tr('Price it another way'), 'Gena igiciro mu bundi buryo');
    expect(tr('Add 3 as one service'), 'Ongeraho 3 nka serivisi imwe');
    expect(tr('Services (3)'), 'Serivisi (3)');
  });

  test('quotations and price changes call the website\'s endpoints', () async {
    final calls = <String>[];
    final client = MockClient((request) async {
      calls.add('${request.method} ${request.url.path.replaceFirst('/api/v1', '')} ${request.body}');
      return _json({'booking': {'id': 'b1'}});
    });
    await http.runWithClient(() async {
      final api = NeighbourApi.forToken('t', baseUrl: 'http://api.test/api/v1');
      await api.requestQuote('s1', {'selection': {'answers': {'r1': '40'}}, 'starts_at': '2026-12-30T08:00:00.000Z', 'note': 'Two rooms'});
      await api.sendQuote('b1', {'price_rwf': 25000, 'duration_minutes': 120, 'valid_days': 3});
      await api.acceptQuote('b1', {'phone': '0788000111'});
      await api.proposeAdjustment('b1', {'price_rwf': 30000, 'reason': 'Bigger than described'});
      await api.answerAdjustment('b1', 'a1', {'decision': 'accept', 'phone': '0788000111'});
    }, () => client);
    expect(calls, [
      'POST /neighbour/services/s1/quote-requests {"selection":{"answers":{"r1":"40"}},"starts_at":"2026-12-30T08:00:00.000Z","note":"Two rooms"}',
      'POST /neighbour/bookings/b1/quote {"price_rwf":25000,"duration_minutes":120,"valid_days":3}',
      'POST /neighbour/bookings/b1/accept-quote {"phone":"0788000111"}',
      'POST /neighbour/bookings/b1/adjustments {"price_rwf":30000,"reason":"Bigger than described"}',
      'POST /neighbour/bookings/b1/adjustments/a1/answer {"decision":"accept","phone":"0788000111"}',
    ]);
  });

  testWidgets('choices: picking a style sends it; the summary shows the server\'s lines and total', (tester) async {
    final service = {
      'id': 's1',
      'name': 'Haircut',
      'pricing': {'model': 'VARIANT', 'price_rwf': 0},
      'option_groups': [
        {'id': 'g1', 'name': 'Style', 'kind': 'single', 'required': true, 'options': [{'id': 'o1', 'name': 'Regular cut', 'price_rwf': 2000}, {'id': 'o2', 'name': 'Fade', 'price_rwf': 3000}]},
      ],
      'add_ons': [{'id': 'a1', 'name': 'Beard trim', 'price_rwf': 1000, 'duration_minutes': 10}],
      'quantities': <Map<String, dynamic>>[],
      'requirements': <Map<String, dynamic>>[],
    };
    Map<String, dynamic> value = {};
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => ListView(children: [
            ServiceChoices(service: service, value: value, onChanged: (v) => setState(() => value = v)),
            const PriceSummary(price: {
              'items': [
                {'name': 'Haircut', 'lines': [
                  {'kind': 'option', 'name': 'Fade', 'quantity': 1, 'amount_rwf': 3000},
                  {'kind': 'add_on', 'name': 'Beard trim', 'quantity': 1, 'amount_rwf': 1000},
                ]},
              ],
              'total_rwf': 4000,
              'duration_minutes': 40,
              'price_status': 'fixed',
              'missing': <Map<String, dynamic>>[],
            }),
          ]),
        ),
      ),
    ));
    await tester.pump();
    expect(find.textContaining('Style', findRichText: true), findsWidgets);
    await tester.tap(find.textContaining('Fade').first);
    await tester.pump();
    expect((value['options'] as Map)['g1'], anyOf('o2', ['o2']));
    expect(find.text('RWF 4,000'), findsOneWidget);
    expect(find.text('Beard trim'), findsWidgets);
    expect(find.textContaining('40 min'), findsOneWidget);

    // A quotation has no total yet.
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: PriceSummary(price: {'items': [], 'total_rwf': 0, 'duration_minutes': 60, 'price_status': 'quote'}))));
    expect(find.text('By quotation'), findsOneWidget);
  });

  testWidgets('discounts: the card crosses out the regular price and the summary shows the discount line', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: Column(children: [
          ServicePriceTag(service: {'price_label': 'RWF 6,400', 'regular_price_label': 'RWF 8,000', 'discount_active': true, 'discount_label': 'Holiday price'}),
          PriceSummary(price: {
            'items': [
              {'name': 'Kitchen cleaning', 'lines': [
                {'kind': 'base', 'id': 'base', 'name': 'Kitchen cleaning', 'quantity': 1, 'amount_rwf': 8000},
                {'kind': 'discount', 'id': 'discount', 'name': 'Holiday price', 'quantity': 1, 'amount_rwf': -1600},
              ]},
            ],
            'subtotal_rwf': 8000,
            'discount_rwf': 1600,
            'total_rwf': 6400,
            'duration_minutes': 90,
            'price_status': 'confirmed',
            'missing': <Map<String, dynamic>>[],
          }),
        ]),
      ),
    ));
    await tester.pump();
    final regular = tester.widget<RichText>(find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText() == 'RWF 8,000').first);
    expect(regular.text.style?.decoration, TextDecoration.lineThrough);
    expect(find.text('RWF 6,400'), findsNWidgets(2));
    expect(find.text('Holiday price'), findsNWidgets(2));
    expect(find.text('− RWF 1,600'), findsOneWidget);
    expect(smDiscountAmount(-1600), '− RWF 1,600');

    // No discount running: the price alone, no badge.
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: ServicePriceTag(service: {'price_label': 'RWF 8,000', 'regular_price_label': null, 'discount_active': false, 'discount_label': null}))));
    expect(find.text('RWF 8,000'), findsOneWidget);
    expect(find.text('Holiday price'), findsNothing);
  });

  testWidgets('other currencies: the picker shows the server\'s "≈" text; nothing without a choice', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await ShownCurrency.instance.set('');
    const currencies = [
      {'code': 'USD', 'name': 'US dollar', 'symbol': r'$', 'rwf_per_unit': 1450, 'rate_label': '1 USD ≈ RWF 1,450'},
    ];
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: Column(children: [
          ServiceCurrencyPicker(currencies: currencies),
          ServicePriceTag(service: {'price_label': 'From RWF 5,000', 'price_equivalents': {'USD': r'From ≈ $3.45'}}),
          ServiceEquivalent(equivalents: {'USD': r'≈ $5.00'}),
        ]),
      ),
    ));
    await settle(tester, 3);
    expect(find.text('Also show prices in'), findsOneWidget);
    expect(find.text(r'From ≈ $3.45'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('service-currency')));
    await settle(tester, 5);
    await tester.tap(find.text('USD · US dollar').last);
    await settle(tester, 5);
    expect(ShownCurrency.instance.value, 'USD');
    expect(find.text(r'From ≈ $3.45'), findsOneWidget);
    expect(find.text(r'≈ $5.00'), findsOneWidget);
    expect(find.text('1 USD ≈ RWF 1,450. You always pay in RWF.'), findsOneWidget);
    // A currency KitchenLink turned off: nothing shown, no picker.
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Column(children: [ServiceCurrencyPicker(currencies: []), ServiceEquivalent(equivalents: {'EUR': '≈ €3.10'})]))));
    await settle(tester, 3);
    expect(find.text('Also show prices in'), findsNothing);
    expect(find.text('≈ €3.10'), findsNothing);
    await ShownCurrency.instance.set('');
  });

  testWidgets('Find ends with "Add another service", which opens My services', (tester) async {
    tester.view.physicalSize = const Size(420, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final asked = <String>[];
    final client = MockClient((request) async {
      final path = request.url.path.replaceFirst('/api/v1', '');
      asked.add(path);
      if (path == '/neighbour/services/categories') return _json({'categories': [], 'other_categories': [], 'settings': {}});
      if (path == '/neighbour/services') return _json({'services': [], 'meta': {'page': 1, 'limit': 20, 'total': 0}});
      return _json({'services': [], 'settings': {}, 'templates': [], 'categories': []});
    });
    await http.runWithClient(() async {
      final api = NeighbourApi(ApiClient(baseUrl: 'http://test/api/v1')..token = 't');
      await tester.pumpWidget(MaterialApp(home: NbServicesScreen(api: api)));
      await settle(tester, 10);
      expect(find.text('No services here yet'), findsOneWidget);
      final button = find.byKey(const ValueKey('find-add-service'));
      await tester.ensureVisible(button);
      await tester.tap(button);
      await settle(tester, 10);
      expect(find.byKey(const ValueKey('find-add-service')), findsNothing);
      expect(asked, contains('/neighbour/services/menu'));
      expect(find.text('Add from the list'), findsWidgets);
    }, () => client);
  });

  test('admin links open Nearby services on the right tab', () {
    final route = AdminRoute.fromLink('/admin-dashboard/nearby-services/custom');
    expect(route.page.id, 'nearby-services');
    expect(route.params['tab'], 'custom');
  });

  test('demo server: categories, default services, switches and services to review', () async {
    final demo = DemoServer();
    const t = 'demo-token-admin';
    final catalog = (await demo.handle('GET', '/admin/neighbour/service-catalog', null, t)) as Map;
    expect((catalog['categories'] as List).map((c) => c['key']), contains('barbershop'));
    expect(((catalog['templates'] as List).firstWhere((x) => x['key'] == 'wash_fold') as Map)['price_label'], 'RWF 1,500 per kg');
    expect(() => demo.handle('POST', '/admin/neighbour/service-categories', {'key': 'Bad Key', 'name': 'Tailoring', 'pricing_models': ['FIXED']}, t), throwsA(isA<ApiException>()));
    await demo.handle('POST', '/admin/neighbour/service-categories', {'key': 'tailoring', 'name': 'Tailoring', 'pricing_models': ['FIXED', 'QUOTATION']}, t);
    expect(
      () => demo.handle('POST', '/admin/neighbour/service-templates', {'name': 'Hemming', 'category': 'tailoring', 'pricing': {'model': 'DURATION'}}, t),
      throwsA(isA<ApiException>()),
    );
    final made = (await demo.handle('POST', '/admin/neighbour/service-templates', {'name': 'Hemming', 'category': 'tailoring', 'duration_minutes': 30, 'pricing': {'model': 'FIXED', 'price_rwf': 2500}}, t)) as Map;
    expect((made['template'] as Map)['price_label'], 'RWF 2,500');
    final settings = (await demo.handle('PUT', '/admin/neighbour/service-settings', {'quotations': false}, t)) as Map;
    expect((settings['settings'] as Map)['quotations'], false);
    expect((settings['settings'] as Map)['discounts'], true);
    final off = (await demo.handle('PUT', '/admin/neighbour/service-settings', {'discounts': false}, t)) as Map;
    expect((off['settings'] as Map)['discounts'], false);
    expect(() => demo.handle('PUT', '/admin/neighbour/service-settings', {'currencies': [{'code': 'XYZ', 'rwf_per_unit': 1}]}, t), throwsA(isA<ApiException>()));
    final cur = (await demo.handle('PUT', '/admin/neighbour/service-settings', {'currencies': [{'code': 'usd', 'rwf_per_unit': 1450}]}, t)) as Map;
    expect(((cur['settings'] as Map)['currencies'] as List).single, containsPair('code', 'USD'));
    expect(() => demo.handle('POST', '/admin/neighbour/custom-services/cs1/review', {'decision': 'pause', 'note': ''}, t), throwsA(isA<ApiException>()));
    await demo.handle('POST', '/admin/neighbour/custom-services/cs1/review', {'decision': 'pause', 'note': 'Add a clear price'}, t);
    final paused = (await demo.handle('GET', '/admin/neighbour/custom-services?review=paused', null, t)) as Map;
    expect(((paused['services'] as List).single as Map)['review'], {'status': 'paused', 'note': 'Add a clear price'});
  });

  testWidgets('admin: Operations → Nearby services lists categories, default services and services to review', (tester) async {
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
        return http.Response(jsonEncode({'error': {'message': e.message, 'code': e.code, 'details': e.details}}), e.status, headers: {'content-type': 'application/json'});
      }
    });
    await http.runWithClient(() async {
      await tester.pumpWidget(buildAdminApp());
      await settle(tester, 20);
      await tester.tap(find.text('More').last);
      await settle(tester, 10);
      if (find.text('Nearby services').evaluate().isEmpty) {
        await tester.tap(find.text('Operations').last);
        await settle(tester, 3);
      }
      final item = find.text('Nearby services').last;
      await tester.ensureVisible(item);
      await settle(tester, 3);
      await tester.tap(item);
      await settle(tester, 15);

      expect(find.text('Barbershop'), findsWidgets);
      await tester.tap(find.text('Default services').last);
      await settle(tester, 10);
      expect(find.text('Haircut'), findsOneWidget);
      // One category at a time, like the website: Barbershop first.
      expect(find.text('Full body massage'), findsNothing);
      await tester.tap(find.text('Services to review').last);
      await settle(tester, 10);
      expect(find.text('Shoe repair'), findsOneWidget);

      // Switches → Prices in other currencies: a rate of 0 is refused, 1450 is saved.
      await tester.tap(find.text('Switches').last);
      await settle(tester, 10);
      final add = find.text('Add a currency');
      await tester.tap(add);
      await settle(tester, 3);
      await tester.enterText(find.byKey(const ValueKey('currency-rate-0')), '0');
      await tester.tap(find.text('Save currencies'));
      await settle(tester, 8);
      expect(find.text('Enter how many RWF one unit is worth.'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('currency-rate-0')), '1450');
      await tester.tap(find.text('Save currencies'));
      await settle(tester, 10);
      expect(find.textContaining('Rate set'), findsOneWidget);
      expect(find.text('Save currencies'), findsNothing);
      final saved = (await tester.runAsync(() => demo.handle('GET', '/admin/neighbour/service-catalog', null, 'demo-token-admin')))! as Map;
      expect(((saved['settings'] as Map)['currencies'] as List).single, allOf(containsPair('code', 'USD'), containsPair('rwf_per_unit', 1450), containsPair('active', true)));
    }, () => client);
  });
}
