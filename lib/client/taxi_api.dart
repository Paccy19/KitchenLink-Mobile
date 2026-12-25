import 'dart:typed_data';

import '../api/api_client.dart';

/// TAXI: the website's `src/api/taxiApi.js` (`taxiApi`), one for one: the
/// same paths, bodies and query parameters, with the customer's sign-in.
/// A driver is a customer account that applied and was approved.
class TaxiApi {
  TaxiApi(this.client);
  final ApiClient client;

  static String _id(String value) => ApiClient.id(value);
  static String _qs(Map<String, Object?> params) => ApiClient.qs(params);

  Future<Json> _json(String path, {String method = 'GET', Object? body}) async {
    final data = await client.request(path, method: method, body: body);
    return data is Map ? data.cast<String, dynamic>() : <String, dynamic>{};
  }

  /// `{ latitude, longitude, address }` for the API, from a picked place.
  static Json place(TaxiPlace p) => {'latitude': p.lat, 'longitude': p.lng, 'address': p.address};

  /// A pickup or drop-off point, or null (the ride's own start or end).
  static Json? point(TaxiPlace? p) => p == null ? null : {'latitude': p.lat, 'longitude': p.lng, 'label': p.address};

  Future<Json> status() => _json('/taxi/status');
  Future<Json> driver() => _json('/taxi/driver');
  Future<Json> applyDriver(Map<String, String> fields, Map<String, (String, Uint8List)> files) async {
    final data = await client.multipart('/taxi/driver', fields: fields, files: files);
    return data is Map ? data.cast<String, dynamic>() : <String, dynamic>{};
  }

  Future<Json> myJourneys([String scope = 'upcoming']) => _json('/taxi/driver/journeys${_qs({'scope': scope})}');
  Future<Json> previewRoute(TaxiPlace origin, TaxiPlace destination) =>
      _json('/taxi/routes/preview', method: 'POST', body: {'origin': place(origin), 'destination': place(destination)});
  Future<Json> createJourney(Json body) => _json('/taxi/journeys', method: 'POST', body: body);
  Future<Json> journey(String id) => _json('/taxi/journeys/${_id(id)}');
  Future<Json> publishJourney(String id) => _json('/taxi/journeys/${_id(id)}/publish', method: 'POST', body: <String, dynamic>{});
  Future<Json> cancelJourney(String id, String reason) => _json('/taxi/journeys/${_id(id)}/cancel', method: 'POST', body: {'reason': reason});
  Future<Json> startJourney(String id) => _json('/taxi/journeys/${_id(id)}/start', method: 'POST', body: <String, dynamic>{});
  Future<Json> completeJourney(String id) => _json('/taxi/journeys/${_id(id)}/complete', method: 'POST', body: <String, dynamic>{});
  Future<Json> sendLocation(String id, double lat, double lng) =>
      _json('/taxi/journeys/${_id(id)}/location', method: 'POST', body: {'latitude': lat, 'longitude': lng});

  // Passengers.
  /// Every upcoming ride with a free seat; `q` filters by where it goes.
  Future<Json> rides([String q = '']) => _json('/taxi/rides${_qs({'q': q})}');
  /// The price for `seats` on this ride, by distance (null points: the ride's own start or end).
  Future<Json> quote(String journeyId, {required int seats, TaxiPlace? pickup, TaxiPlace? dropoff}) =>
      _json('/taxi/journeys/${_id(journeyId)}/quote', method: 'POST', body: {'seats': seats, 'pickup': ?point(pickup), 'dropoff': ?point(dropoff)});
  /// Instant booking: holds the seats and asks the phone for the mobile money payment.
  Future<Json> book(String journeyId, {required int seats, TaxiPlace? pickup, TaxiPlace? dropoff, required String phone}) => _json(
        '/taxi/journeys/${_id(journeyId)}/bookings',
        method: 'POST',
        body: {'seats': seats, 'pickup': ?point(pickup), 'dropoff': ?point(dropoff), 'phone': phone},
      );
  /// My rides: `scope` active | past | all; `service` ride | taxi | move narrows it.
  Future<Json> bookings([String scope = 'active', String service = '']) => _json('/taxi/bookings${_qs({'scope': scope, 'service': service})}');

  // TAXI and MOVE IN/OUT hires.
  /// The trip's price (road km x the vehicle's price per km, plus loaders for a move)
  /// and the vehicles of that type near the pickup.
  Future<Json> hireVehicles({required String service, required String kind, required TaxiPlace pickup, required TaxiPlace dropoff, String? when, int? loaders, String? items}) => _json(
        '/taxi/hire/vehicles',
        method: 'POST',
        body: {'service': service, 'kind': kind, 'pickup': place(pickup), 'dropoff': place(dropoff), 'when': ?when, 'loaders': ?loaders, 'items': ?items},
      );
  /// Hire one of them: paid in the app like a seat (mobile money prompt to `phone`).
  Future<Json> hire({
    required String service,
    required String kind,
    required String driverId,
    required TaxiPlace pickup,
    required TaxiPlace dropoff,
    required String phone,
    String? when,
    int? loaders,
    String? items,
  }) =>
      _json('/taxi/hire', method: 'POST', body: {
        'service': service,
        'kind': kind,
        'driver_id': driverId,
        'pickup': place(pickup),
        'dropoff': place(dropoff),
        'phone': phone,
        'when': ?when,
        'loaders': ?loaders,
        'items': ?items,
      });
  /// TAXI: every taxi near a point, always listed (available, in use, off duty).
  Future<Json> taxis([({double lat, double lng})? near]) =>
      _json('/taxi/taxis${_qs(near == null ? const {} : {'latitude': near.lat, 'longitude': near.lng})}');
  /// MOVE IN/OUT: the three vehicles with what each fits and costs, and the loader price.
  Future<Json> moveOptions() => _json('/taxi/move/vehicles');
  /// A move's customer adds a photo of what is moved.
  Future<Json> itemsPhoto(String bookingId, String name, Uint8List bytes) async {
    final data = await client.multipart('/taxi/bookings/${_id(bookingId)}/items-photo', fields: const {}, files: {'photo': (name, bytes)});
    return data is Map ? data.cast<String, dynamic>() : <String, dynamic>{};
  }
  /// Driver: switch Ride / Taxi (cars), set the taxi's stage.
  Future<Json> updateDriver({String? service, TaxiPlace? stage}) =>
      _json('/taxi/driver', method: 'PATCH', body: {'service': ?service, if (stage != null) 'stage': place(stage)});
  /// Driver: accept a move.
  Future<Json> acceptJourney(String id) => _json('/taxi/journeys/${_id(id)}/accept', method: 'POST', body: <String, dynamic>{});
  /// Driver: on duty (with the current position) or off duty.
  Future<Json> setAvailability(bool available, [({double lat, double lng})? position]) => _json(
        '/taxi/driver/availability',
        method: 'PUT',
        body: {'available': available, if (position != null) 'latitude': position.lat, if (position != null) 'longitude': position.lng},
      );
  Future<Json> booking(String id) => _json('/taxi/bookings/${_id(id)}');
  Future<Json> bookingAction(String id, String action, [Json body = const {}]) => _json('/taxi/bookings/${_id(id)}/$action', method: 'POST', body: body);
  Future<Json> pay(String id, String phone) => _json('/taxi/bookings/${_id(id)}/pay', method: 'POST', body: {'phone': phone});
  Future<Json> checkPayment(String id) => _json('/taxi/bookings/${_id(id)}/payment/check', method: 'POST', body: <String, dynamic>{});
  Future<Json> pickUp(String id, String code) => _json('/taxi/bookings/${_id(id)}/pick-up', method: 'POST', body: {'code': code});
  Future<Json> rate(String id, int stars, String comment) => _json('/taxi/bookings/${_id(id)}/rate', method: 'POST', body: {'stars': stars, 'comment': comment});
  Future<Json> dispute(String id, String reason) => _json('/taxi/bookings/${_id(id)}/dispute', method: 'POST', body: {'reason': reason});
  Future<Json> messages(String id) => _json('/taxi/bookings/${_id(id)}/messages');
  Future<Json> sendMessage(String id, String body) => _json('/taxi/bookings/${_id(id)}/messages', method: 'POST', body: {'body': body});
  Future<Json> share(String id) => _json('/taxi/bookings/${_id(id)}/share', method: 'POST', body: <String, dynamic>{});

  /// GET /taxi/shared/:token — a ride someone shared (public): driver, car, where it is now.
  Future<Json> shared(String token) => _json('/taxi/shared/${_id(token)}');
  Future<Json> sos(String id, String details) => _json('/taxi/bookings/${_id(id)}/sos', method: 'POST', body: {'details': details});
  Future<Json> report(String bookingId, String category, String details) =>
      _json('/taxi/reports', method: 'POST', body: {'booking_id': bookingId, 'category': category, 'details': details});
  Future<Json> safety() => _json('/taxi/safety');
  Future<Json> updateSafety(String name, String phone) => _json('/taxi/safety', method: 'PUT', body: {'emergency_contact': {'name': name, 'phone': phone}});
  Future<Json> earnings() => _json('/taxi/driver/earnings');
  Future<Json> requestPayout(int amount, String phone) =>
      _json('/taxi/driver/payouts', method: 'POST', body: {'amount_rwf': amount, if (phone.trim().isNotEmpty) 'phone': phone.trim()});
}

/// A place picked from the suggestions (or "my location").
class TaxiPlace {
  const TaxiPlace({required this.lat, required this.lng, required this.address});
  final double lat;
  final double lng;
  final String address;
}
