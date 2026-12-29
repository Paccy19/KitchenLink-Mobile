import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:kitchenlink_mobile/api/api_client.dart';
import 'package:kitchenlink_mobile/demo/demo_server.dart';
import 'package:kitchenlink_mobile/nav/admin_nav.dart';
import 'package:kitchenlink_mobile/neighbour/neighbour_api.dart';
import 'package:kitchenlink_mobile/neighbour/services_screen.dart';

/// Car rental in the app (the backend's CAR_RENTAL.md, the website's
/// CarRental.jsx): Find → Car rental, the car's sheet with the server's price
/// and the agreement, My cars with the short form, the owner's handover, and
/// the admin's demo endpoints.
Future<void> settle(WidgetTester tester, [int frames = 15]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

http.Response _json(Object body, [int status = 200]) => http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

const _vehicle = {
  'id': 'v1',
  'title': 'Toyota RAV4 2021',
  'brand': 'Toyota',
  'model': 'RAV4',
  'category': 'suv',
  'category_label': 'SUV',
  'transmission': 'automatic',
  'fuel': 'petrol',
  'seats': 5,
  'status': 'available',
  'from_label': 'RWF 40,000 / day',
  'deposit_rwf': 100000,
  'instant_booking': false,
  'images': <Object>[],
  'image_url': '',
  'location': {'label': 'Kimihurura'},
  'tariff': {'daily_rwf': 40000, 'min_hours': 1, 'custom': <Object>[], 'discounts': <Object>[]},
  'options': {'self_drive': true, 'chauffeur': false, 'pickup': true, 'delivery': false, 'airport': false, 'insurance': <Object>[], 'extras': <Object>[], 'mileage_km_per_day': 200, 'extra_km_rwf': 200},
  'provider': {'display_name': 'Jean Owner', 'handle': 'jean_o'},
};

const _rentalBooking = {
  'id': 'b1',
  'kind': 'rental',
  'reference': 'SV-1',
  'status': 'requested',
  'role': 'customer',
  'price_rwf': 180000,
  'service': {'name': 'Toyota RAV4 2021', 'location_label': 'Kimihurura'},
  'provider': {'display_name': 'Jean Owner', 'handle': 'jean_o'},
  'customer': {'display_name': 'Claire'},
  'rental': {
    'pickup_at': '2027-01-07T07:00:00.000Z',
    'return_at': '2027-01-09T07:00:00.000Z',
    'driver': 'self',
    'handover': 'pickup',
    'deposit_rwf': 100000,
    'lines': [{'kind': 'rental', 'label': 'Rental: 2 days × RWF 40,000', 'amount_rwf': 80000}],
    'vehicle': {'registration': ''},
  },
};

void main() {
  testWidgets('Find → Car rental: the car, the server\'s price, the agreement, then the request', (tester) async {
    tester.view.physicalSize = const Size(420, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final posted = <String, Map<String, dynamic>>{};
    final client = MockClient((request) async {
      final path = request.url.path.replaceFirst('/api/v1', '');
      if (request.method == 'POST') posted[path] = (jsonDecode(request.body) as Map).cast<String, dynamic>();
      if (path == '/neighbour/services/categories') return _json({'categories': [], 'other_categories': [], 'settings': {}, 'car_rental': {'enabled': true, 'vehicles_count': 1}});
      if (path == '/neighbour/rentals/vehicles') return _json({'vehicles': [_vehicle], 'meta': {'page': 1, 'limit': 20, 'total': 1}});
      if (path == '/neighbour/rentals/vehicles/v1') return _json({'vehicle': _vehicle, 'agreement': {'terms': 'No smoking.', 'requirements': {'licence_required': true}}, 'busy': <Object>[]});
      if (path == '/neighbour/rentals/vehicles/v1/price') {
        return _json({
          'available': true,
          'price': {'lines': [{'kind': 'rental', 'label': 'Rental: 2 days × RWF 40,000', 'amount_rwf': 80000}], 'deposit_rwf': 100000, 'total_rwf': 180000, 'errors': {}},
        });
      }
      if (path == '/neighbour/rentals/vehicles/v1/bookings') return _json({'booking': _rentalBooking}, 201);
      if (path == '/neighbour/bookings/b1') return _json({'booking': _rentalBooking, 'policy': {}});
      if (path == '/neighbour/bookings') return _json({'bookings': [_rentalBooking], 'meta': {'page': 1, 'limit': 20, 'total': 1}});
      return _json({'services': [], 'meta': {'page': 1, 'limit': 20, 'total': 0}});
    });
    await http.runWithClient(() async {
      final api = NeighbourApi(ApiClient(baseUrl: 'http://test/api/v1')..token = 't');
      await tester.pumpWidget(MaterialApp(home: NbServicesScreen(api: api, phone: '0788123456', initialCategory: 'car_rental')));
      await settle(tester, 10);
      expect(find.byKey(const ValueKey('category-car-rental')), findsOneWidget);
      expect(find.byKey(const ValueKey('car-rental-find')), findsOneWidget);
      expect(find.text('Toyota RAV4 2021'), findsOneWidget);
      expect(find.text('RWF 40,000 / day'), findsOneWidget);
      expect(find.byKey(const ValueKey('list-a-car')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('vehicle-v1')));
      await settle(tester, 15);
      expect(find.text('Book this car'), findsOneWidget);
      expect(find.text('Rental: 2 days × RWF 40,000'), findsOneWidget);
      expect(find.text('RWF 180,000'), findsOneWidget);
      expect(find.text('Total (paid once accepted)'), findsOneWidget);
      // Nothing is sent before the agreement is accepted.
      final book = find.byKey(const ValueKey('book-car'));
      await tester.ensureVisible(book);
      expect(tester.widget<FilledButton>(book).onPressed, isNull);

      await tester.enterText(find.widgetWithText(TextField, 'Full name'), 'Claire Renter');
      await tester.enterText(find.widgetWithText(TextField, 'Licence number'), 'RW-1');
      final accept = find.byKey(const ValueKey('accept-agreement'));
      await tester.ensureVisible(accept);
      await tester.tap(accept);
      await settle(tester, 3);
      await tester.ensureVisible(book);
      await tester.tap(book);
      await settle(tester, 15);

      final body = posted['/neighbour/rentals/vehicles/v1/bookings']!;
      expect(body['accept_agreement'], true);
      expect(body['driver'], 'self');
      expect((body['driver_details'] as Map)['name'], 'Claire Renter');
      expect(body['phone'], '0788123456');
      expect(body.containsKey('price_rwf'), isFalse, reason: 'the server prices it');
      // The booking opens: a rental, waiting for the owner.
      expect(find.byKey(const ValueKey('rental-booking')), findsOneWidget);
      expect(find.text('Waiting for the owner'), findsWidgets);
      expect(find.textContaining('Owner:'), findsWidgets);
    }, () => client);
  });

  testWidgets('My cars: the short form adds a car; the server keeps the rest', (tester) async {
    tester.view.physicalSize = const Size(420, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Map<String, dynamic>? created;
    final client = MockClient((request) async {
      final path = request.url.path.replaceFirst('/api/v1', '');
      if (path == '/neighbour/rentals/mine') return _json({'vehicles': <Object>[], 'agreement': {}, 'settings': {'car_rental': true, 'review': false}});
      if (path == '/neighbour/rentals/vehicles' && request.method == 'POST') {
        created = (jsonDecode(request.body) as Map).cast<String, dynamic>();
        return _json({'vehicle': {..._vehicle, 'id': 'v9'}}, 201);
      }
      return _json({'services': [], 'settings': {}, 'templates': [], 'categories': []});
    });
    await http.runWithClient(() async {
      final api = NeighbourApi(ApiClient(baseUrl: 'http://test/api/v1')..token = 't');
      await tester.pumpWidget(MaterialApp(home: NbServicesScreen(api: api, initialTab: 'mine', mineCars: true)));
      await settle(tester, 10);
      expect(find.byKey(const ValueKey('my-fleet')), findsOneWidget);
      expect(find.text('No cars yet. Add your first car to rent it out.'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('add-vehicle')));
      await settle(tester, 10);
      expect(find.byKey(const ValueKey('vehicle-form')), findsOneWidget);
      // Five things in front; the rest under "More details (optional)".
      expect(find.text('Insurance options'), findsNothing);
      await tester.enterText(find.descendant(of: find.byKey(const ValueKey('vehicle-brand')), matching: find.byType(EditableText)), 'Toyota');
      await tester.enterText(find.descendant(of: find.byKey(const ValueKey('vehicle-model')), matching: find.byType(EditableText)), 'RAV4');
      await tester.enterText(find.descendant(of: find.byKey(const ValueKey('vehicle-year')), matching: find.byType(EditableText)), '2021');
      await tester.enterText(find.descendant(of: find.byKey(const ValueKey('vehicle-daily')), matching: find.byType(EditableText)), '40000');
      await tester.enterText(find.descendant(of: find.byKey(const ValueKey('vehicle-plate')), matching: find.byType(EditableText)), 'RAD 777 A');
      await tester.tap(find.byKey(const ValueKey('vehicle-more')));
      await settle(tester, 3);
      expect(find.text('Insurance options'), findsOneWidget);
      final save = find.byKey(const ValueKey('vehicle-save'));
      await tester.ensureVisible(save);
      await tester.tap(save);
      await settle(tester, 10);
      expect(created, isNotNull);
      expect(created!['brand'], 'Toyota');
      expect(created!['year'], 2021);
      expect((created!['tariff'] as Map)['daily_rwf'], 40000);
      expect(created!['registration'], 'RAD 777 A');
      expect(find.byKey(const ValueKey('vehicle-form')), findsNothing);
    }, () => client);
  });

  testWidgets('the owner hands the car over with the customer\'s code', (tester) async {
    tester.view.physicalSize = const Size(420, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Map<String, dynamic>? handed;
    final booking = {
      ..._rentalBooking,
      'status': 'confirmed',
      'role': 'provider',
      'can_handover': true,
      'can_complete': false,
      'rental': {...(_rentalBooking['rental'] as Map), 'vehicle': {'registration': 'RAD 777 A'}},
    };
    final client = MockClient((request) async {
      final path = request.url.path.replaceFirst('/api/v1', '');
      if (path == '/neighbour/bookings/b1') return _json({'booking': booking, 'policy': {}});
      if (path == '/neighbour/rentals/bookings/b1/handover') {
        handed = (jsonDecode(request.body) as Map).cast<String, dynamic>();
        return _json({'booking': {...booking, 'status': 'active', 'can_handover': false}});
      }
      return _json({});
    });
    await http.runWithClient(() async {
      final api = NeighbourApi(ApiClient(baseUrl: 'http://test/api/v1')..token = 't');
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => TextButton(onPressed: () => showNbBooking(context, api: api, id: 'b1'), child: const Text('open'))))));
      await tester.tap(find.text('open'));
      await settle(tester, 10);
      expect(find.byKey(const ValueKey('handover-form')), findsOneWidget);
      // A rental never shows the service's "enter the code when the job is done".
      expect(find.textContaining('When the job is done'), findsNothing);
      expect(find.textContaining('Customer:'), findsWidgets);
      await tester.enterText(find.widgetWithText(TextField, 'Mileage (km)'), '50000');
      await tester.tap(find.text('Fuel level'));
      await settle(tester, 3);
      await tester.tap(find.text('Full').last);
      await settle(tester, 3);
      await tester.enterText(find.widgetWithText(TextField, 'Code'), '1234');
      await settle(tester, 2);
      final submit = find.byKey(const ValueKey('handover-submit'));
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await settle(tester, 6);
      expect(handed, {'code': '1234', 'mileage_km': 50000, 'fuel_level': 'full', 'condition': '', 'damage': ''});
      expect(find.text('Car out'), findsWidgets);
    }, () => client);
  });

  test('admin links: Rental cars and disputed rental charges', () {
    final cars = AdminRoute.fromLink('/admin-dashboard/nearby-services/vehicles');
    expect(cars.page.id, 'nearby-services');
    expect(cars.params['tab'], 'vehicles');
    final disputed = AdminRoute.fromLink('/admin-dashboard/money/service-bookings?kind=disputed');
    expect(disputed.page.id, 'service-bookings');
    expect(disputed.params['kind'], 'disputed');
  });

  test('demo server: rental cars, the kind filter and settling disputed charges', () async {
    final demo = DemoServer();
    const t = 'demo-token-admin';
    final cars = (await demo.handle('GET', '/admin/neighbour/rentals/vehicles?review=pending', null, t)) as Map;
    expect((cars['items'] as List).map((v) => v['id']), ['rv2']);
    expect(() => demo.handle('POST', '/admin/neighbour/rentals/vehicles/rv2/review', {'decision': 'pause', 'note': ''}, t), throwsA(isA<ApiException>()));
    await demo.handle('POST', '/admin/neighbour/rentals/vehicles/rv2/review', {'decision': 'activate'}, t);
    final active = (await demo.handle('GET', '/admin/neighbour/rentals/vehicles?review=active', null, t)) as Map;
    expect((active['items'] as List).length, 2);

    final services = (await demo.handle('GET', '/admin/neighbour/service-bookings?kind=service', null, t)) as Map;
    expect((services['items'] as List).every((b) => b['kind'] != 'rental'), isTrue);
    final disputed = (await demo.handle('GET', '/admin/neighbour/service-bookings?kind=rental&disputed=true', null, t)) as Map;
    expect((disputed['items'] as List).single['id'], 'sb3');
    expect(() => demo.handle('POST', '/admin/neighbour/rentals/bookings/sb3/resolve', {'charges_rwf': 90000, 'note': 'Too much'}, t), throwsA(isA<ApiException>()));
    final done = (await demo.handle('POST', '/admin/neighbour/rentals/bookings/sb3/resolve', {'charges_rwf': 20000, 'note': 'Half: an old crack'}, t)) as Map;
    expect((done['booking'] as Map)['status'], 'completed');
    expect(((done['booking'] as Map)['rental'] as Map)['deposit_refund_rwf'], 80000);

    final settings = (await demo.handle('PUT', '/admin/neighbour/service-settings', {'car_rental': false}, t)) as Map;
    expect((settings['settings'] as Map)['car_rental'], false);
  });
}
