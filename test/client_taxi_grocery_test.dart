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
import 'package:kitchenlink_mobile/client/screens/module_screens.dart';
import 'package:kitchenlink_mobile/client/screens/order_screen.dart';
import 'package:kitchenlink_mobile/client/screens/taxi_screens.dart';

/// GROCERIES and TAXI on the phone, against an in-memory backend that answers
/// like the real one (the shapes in API_CONTRACT.md).
class FakeBackend {
  final calls = <String>[];
  final bodies = <String, Map<String, dynamic>>{};
  String bookingStatus = 'pending_payment';
  Map<String, dynamic>? review;
  bool substitutionAnswered = false;

  http.Response _json(Object body, [int status = 200]) => http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

  Map<String, dynamic> get booking => {
        'id': 'b1',
        'reference': 'TB-000001',
        'status': bookingStatus,
        'status_label': bookingStatus == 'pending_payment' ? 'Waiting for your payment' : 'Booked',
        'seats': 1,
        'total_rwf': 1500,
        'distance_m': 9800,
        'pickup': {'latitude': -1.948, 'longitude': 30.017, 'label': 'Nyabugogo'},
        'dropoff': {'latitude': -1.958, 'longitude': 30.119, 'label': 'Remera'},
        'payment_method': 'mobile_money',
        'payment_status': bookingStatus == 'pending_payment' ? 'failed' : 'paid',
        'pickup_code': bookingStatus == 'pending_payment' ? null : '4821',
        'allowed_actions': bookingStatus == 'pending_payment' ? ['pay', 'cancel'] : ['cancel'],
        'can_message': false,
        'history': [
          {'status': 'pending_payment', 'note': 'Booked: waiting for the payment', 'at': '2026-12-10T05:00:00.000Z'},
        ],
        'journey': {
          'id': 'j1',
          'departure_at': '2026-12-10T07:00:00.000Z',
          'route': [
            [30.017, -1.948],
            [30.119, -1.958],
          ],
          'driver': {
            'name': 'Eric',
            'verified': true,
            'vehicle': {'make': 'Toyota', 'model': 'Corolla', 'colour': 'Silver', 'plate_number': 'RAB 123 C'},
          },
        },
      };

  static const ride = {
    'id': 'j1',
    'status': 'published',
    'origin': {'latitude': -1.948, 'longitude': 30.017, 'address': 'Nyabugogo'},
    'destination': {'latitude': -1.958, 'longitude': 30.119, 'address': 'Remera'},
    'departure_at': '2026-12-10T07:00:00.000Z',
    'seats_available': 2,
    'seats_total': 3,
    'route_distance_m': 9800,
    'route_duration_s': 1500,
    'price_per_seat_rwf': 1500,
    'route': [
      [30.017, -1.948],
      [30.119, -1.958],
    ],
    'driver': {'name': 'Eric', 'verified': true, 'vehicle': {'make': 'Toyota', 'model': 'Corolla', 'colour': 'Silver'}},
  };

  static const product = {
    'id': 'p1',
    'name': 'Tomatoes',
    'price_rwf': 600,
    // On promotion: 700 regular, 600 now.
    'regular_price_rwf': 700,
    'on_promotion': true,
    'promo_ends_at': '2026-12-31T21:59:00.000Z',
    'has_variants': false,
    'price_range': {'from': 600, 'to': 600},
    'unit': 'kg',
    'unit_amount': 0.5,
    'step_label': '0.5 kg',
    'unit_price_rwf': 1200,
    'sold_by_measure': true,
    'in_stock': true,
    'stock': 40,
    'variants': [],
    'images': [],
    'image_url': '',
  };

  Future<http.Response> handle(http.Request request) async {
    if (request.url.host != 'localhost') return http.Response('', 404); // map tiles
    final path = request.url.path.replaceFirst('/api/v1', '');
    final method = request.method;
    calls.add('$method $path');
    final body = request.body.isEmpty ? <String, dynamic>{} : jsonDecode(request.body) as Map<String, dynamic>;
    bodies['$method $path'] = body;
    switch ((method, path)) {
      case ('GET', '/auth/me'):
        return _json({
          'customer': {'id': 'c1', 'name': 'Aline Uwase', 'phone_number': '+250788123456', 'email': ''},
        });
      case ('GET', '/home/services'):
        return _json({
          'services': [
            {'code': 'food', 'available': true},
            {'code': 'grocery', 'available': true},
            {'code': 'taxi', 'available': true},
          ],
        });
      case ('GET', '/taxi/bookings/b1'):
        return _json(booking);
      case ('GET', '/taxi/rides'):
        return _json({
          'rides': [ride],
        });
      case ('POST', '/taxi/journeys/j1/quote'):
        return _json({'journey_id': 'j1', 'seats': body['seats'], 'distance_m': 9800, 'price_per_seat_rwf': 1500, 'total_rwf': 1500 * (body['seats'] as int)});
      case ('POST', '/taxi/journeys/j1/bookings'):
        return _json(booking);
      case ('POST', '/taxi/bookings/b1/pay'):
        bookingStatus = 'confirmed';
        return _json(booking);
      case ('GET', '/vendors/g1/store'):
        return _json({
          'vendor': {'id': 'g1', 'name': 'Kigali Fresh Market', 'vendor_type': 'supermarket', 'service': 'grocery'},
          'categories': [],
          'products': [product],
        });
      case ('GET', '/vendors/g1/store/products/p1'):
        return _json(product);
      case ('POST', '/cart'):
        return _json({
          'service': 'grocery',
          'services': [
            {'service': 'food', 'item_count': 0},
            {'service': 'grocery', 'item_count': body['quantity']},
          ],
          'vendor': {'id': 'g1', 'name': 'Kigali Fresh Market', 'vendor_type': 'supermarket', 'service': 'grocery'},
          'items': [
            {
              'id': 'line1',
              'item_type': 'product',
              'product_id': 'p1',
              'name': 'Tomatoes',
              'price_rwf': 600,
              'quantity': body['quantity'],
              'unit': 'kg',
              'unit_amount': 0.5,
              'quantity_label': '${body['quantity'] * 0.5} kg',
              'substitution': body['substitution'] ?? 'similar',
              'vendor_id': 'g1',
              'is_available': true,
            },
          ],
        });
      case ('GET', '/cart'):
        return _json({'service': request.url.queryParameters['service'] ?? 'food', 'services': [], 'vendor': null, 'items': []});
      case ('GET', '/orders/o1'):
        return _json({
          'id': 'o1',
          'order_number': 'KL-2001',
          'status': 'delivered',
          'service': 'grocery',
          'fulfillment': 'pickup',
          'vendor': {'id': 'g1', 'name': 'Kigali Fresh Market', 'vendor_type': 'supermarket'},
          'items': [
            {
              'id': 'i1',
              'name': 'Plum tomatoes',
              'price_rwf': 700,
              'quantity': 3,
              'unit': 'kg',
              'unit_amount': 0.5,
              'quantity_label': '1.5 kg',
              'substituted_for': 'Tomatoes',
              'substitution': 'similar',
            },
            {'id': 'i2', 'name': 'Fresh milk', 'price_rwf': 1000, 'quantity': 1, 'unit': 'litre', 'unit_amount': 1, 'service_status': 'cancelled'},
          ],
          'subtotal_rwf': 1800,
          'delivery_fee_rwf': 0,
          'total_rwf': 1800,
          'payment_status': 'paid',
          'payment': {'method': 'mobile_money', 'status': 'paid'},
          'my_review': review,
          'created_at': '2026-12-10T05:00:00.000Z',
        });
      case ('GET', '/orders/o2'):
        // An open order: beef weighed lighter, and the shop asks about a replacement ("ask me first").
        return _json({
          'id': 'o2',
          'order_number': 'KL-2002',
          'status': 'confirmed',
          'service': 'grocery',
          'fulfillment': 'pickup',
          'vendor': {'id': 'g1', 'name': 'Kigali Fresh Market', 'vendor_type': 'supermarket'},
          'items': [
            {'id': 'i3', 'name': 'Beef', 'price_rwf': 2480, 'subtotal_rwf': 7440, 'quantity': 3, 'unit': 'kg', 'unit_amount': 0.5, 'quantity_label': '1.5 kg', 'weighed': true, 'actual_label': '0.93 kg'},
            if (!substitutionAnswered)
              {
                'id': 'i4',
                'name': 'Strawberry yogurt',
                'price_rwf': 1200,
                'subtotal_rwf': 2400,
                'quantity': 2,
                'unit': 'piece',
                'unit_amount': 1,
                'quantity_label': '2 pieces',
                'substitution': 'ask',
                'proposed_substitute': {'name': 'Vanilla yogurt', 'subtotal_rwf': 2000, 'price_rwf': 1000, 'quantity_label': '2 pieces'},
              }
            else
              {'id': 'i4', 'name': 'Vanilla yogurt', 'price_rwf': 1000, 'subtotal_rwf': 2000, 'quantity': 2, 'unit': 'piece', 'unit_amount': 1, 'quantity_label': '2 pieces', 'substituted_for': 'Strawberry yogurt'},
          ],
          'subtotal_rwf': substitutionAnswered ? 9440 : 9840,
          'delivery_fee_rwf': 0,
          'total_rwf': substitutionAnswered ? 9440 : 9840,
          'payment_status': 'paid',
          'payment': {'method': 'mobile_money', 'status': 'paid'},
          'created_at': '2026-12-10T05:00:00.000Z',
        });
      case ('POST', '/orders/o2/items/i4/substitution'):
        substitutionAnswered = true;
        return _json({'order_id': 'o2', 'cancelled': false, 'refund_rwf': 400, 'total_rwf': 9440});
      case ('POST', '/orders/o1/review'):
        review = {'rating': body['rating'], 'comment': body['comment'] ?? ''};
        return _json({'id': 'f1', ...review!}, 201);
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

Future<void> run(WidgetTester tester, FakeBackend backend, Widget home, Future<void> Function() body) async {
  tester.view.physicalSize = const Size(420, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  FlutterSecureStorage.setMockInitialValues({
    'ofk_access_token': 't0ken',
    'ofk_customer_name': 'Aline Uwase',
    'ofk_customer_phone': '+250788123456',
  });
  await http.runWithClient(() async {
    await tester.pumpWidget(
      MultiProvider(
        providers: marketProviders(ApiClient(baseUrl: 'http://localhost:4000/api/v1')),
        child: MaterialApp(theme: buildClientTheme(), home: home),
      ),
    );
    await settle(tester);
    await body();
    // Closing the screens stops their polling.
    await tester.pumpWidget(const SizedBox());
  }, () => MockClient(backend.handle));
}

void main() {
  testWidgets('the Taxi home lists the rides; a rider books a seat priced by distance and pays in the app', (tester) async {
    final backend = FakeBackend();
    await run(tester, backend, const TaxiScreen(), () async {
      expect(find.text('Nyabugogo → Remera'), findsOneWidget);
      expect(find.text('Eric'), findsOneWidget);
      expect(find.text('RWF 1,500'), findsOneWidget);
      await tapText(tester, 'Book a seat');
      expect(backend.bodies['POST /taxi/journeys/j1/quote'], {'seats': 1});
      expect(find.text('You pay'), findsOneWidget);
      // The account's number is filled in, like food checkout.
      expect(find.widgetWithText(TextField, '+250788123456'), findsOneWidget);
      await tapText(tester, 'Pay RWF 1,500');
      await settle(tester);
      expect(backend.bodies['POST /taxi/journeys/j1/bookings'], {'seats': 1, 'phone': '+250788123456'});
      expect(find.text('Waiting for your payment'), findsOneWidget, reason: 'the booking opens, waiting for the payment');
    });
  });

  testWidgets('an unpaid booking can be paid again; once paid the pickup code shows', (tester) async {
    final backend = FakeBackend();
    await run(tester, backend, const TaxiBookingScreen(bookingId: 'b1'), () async {
      expect(find.text('Waiting for your payment'), findsOneWidget);
      expect(find.text('Pay to keep your seat: unpaid seats are freed after 15 minutes.'), findsOneWidget);
      await tapText(tester, 'Pay RWF 1,500');
      expect(find.widgetWithText(TextField, '+250788123456'), findsOneWidget);
      await tapText(tester, 'Pay RWF 1,500');
      await settle(tester);
      expect(backend.bodies['POST /taxi/bookings/b1/pay'], {'phone': '+250788123456'});
      expect(find.text('4821'), findsOneWidget, reason: 'the pickup code shows once the seat is paid');
      expect(find.text('Your seat is booked.'), findsOneWidget);
    });
  });

  testWidgets('a grocery product is priced per step and added with "don\'t replace"', (tester) async {
    final backend = FakeBackend();
    await run(tester, backend, const StorefrontScreen(vendorId: 'g1', vendorName: 'Kigali Fresh Market'), () async {
      expect(find.text('RWF 600 / 0.5 kg'), findsOneWidget);
      expect(find.text('RWF 1,200 per kg'), findsOneWidget);
      expect(find.text('RWF 700'), findsOneWidget, reason: 'the regular price, crossed out on the card');
      await tester.tap(find.text('Tomatoes').first);
      await settle(tester);
      expect(find.text('RWF 700  ·  promotion until 2026-12-31'), findsOneWidget);
      expect(find.text('If the shop runs out'), findsOneWidget);
      // Two more steps: 1.5 kg.
      await tester.tap(find.byTooltip('One more item'));
      await settle(tester, 3);
      await tester.tap(find.byTooltip('One more item'));
      await settle(tester, 3);
      expect(find.text('1.5 kg'), findsOneWidget);
      await tapText(tester, "Don't replace, refund me");
      await tapText(tester, 'Add · RWF 1,800');
      expect(backend.bodies['POST /cart'], {'product_id': 'p1', 'quantity': 3, 'substitution': 'none'});
    });
  });

  testWidgets('a delivered grocery order shows the replacement and the refund, and takes a review once', (tester) async {
    final backend = FakeBackend();
    await run(tester, backend, const OrderScreen(orderId: 'o1'), () async {
      expect(find.text('1.5 kg Plum tomatoes'), findsOneWidget);
      expect(find.text('Replaces Tomatoes (out of stock)'), findsOneWidget);
      expect(find.text('1 litre Fresh milk (not available, refunded)'), findsOneWidget);
      expect(find.text('How was it? Rate the shop.'), findsOneWidget);
      expect(find.text('Message shop'), findsWidgets);
      expect(find.text('Message kitchen'), findsNothing);
      await tester.ensureVisible(find.byTooltip('4 stars'));
      await tester.tap(find.byTooltip('4 stars'));
      await settle(tester, 3);
      await tester.enterText(find.widgetWithText(TextField, 'A few words (optional)'), 'Fresh, thank you');
      await tapText(tester, 'Send');
      expect(backend.bodies['POST /orders/o1/review'], {'rating': 4, 'comment': 'Fresh, thank you'});
      expect(find.text('You rated this order 4 / 5'), findsOneWidget);
    });
  });

  testWidgets('"ask me first": the customer sees the offer and the weighed beef, and says yes', (tester) async {
    final backend = FakeBackend();
    await run(tester, backend, const OrderScreen(orderId: 'o2'), () async {
      expect(find.text('Can we replace an item?'), findsOneWidget);
      expect(find.text('Weighed: 0.93 kg'), findsOneWidget);
      expect(find.text('7,440 RWF'), findsOneWidget, reason: 'the receipt shows what was weighed');
      expect(find.textContaining('less: we refund you the difference'), findsOneWidget);
      await tapText(tester, 'Yes, replace it');
      expect(backend.bodies['POST /orders/o2/items/i4/substitution'], {'accept': true});
      expect(find.text('Can we replace an item?'), findsNothing);
      expect(find.text('Replaces Strawberry yogurt (out of stock)'), findsOneWidget);
    });
  });
}
