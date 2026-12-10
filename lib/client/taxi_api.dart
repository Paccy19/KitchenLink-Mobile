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
  Future<Json> journeyRideRequests(String id) => _json('/taxi/journeys/${_id(id)}/ride-requests');
  Future<Json> offerSeats(String journeyId, String rideRequestId) =>
      _json('/taxi/journeys/${_id(journeyId)}/offers', method: 'POST', body: {'ride_request_id': rideRequestId});
  Future<Json> startJourney(String id) => _json('/taxi/journeys/${_id(id)}/start', method: 'POST', body: <String, dynamic>{});
  Future<Json> completeJourney(String id) => _json('/taxi/journeys/${_id(id)}/complete', method: 'POST', body: <String, dynamic>{});
  Future<Json> sendLocation(String id, double lat, double lng) =>
      _json('/taxi/journeys/${_id(id)}/location', method: 'POST', body: {'latitude': lat, 'longitude': lng});

  // Passengers.
  Future<Json> search({required TaxiPlace from, required TaxiPlace to, required DateTime at, int seats = 1, int timeFlexMinutes = 60}) => _json(
        '/taxi/search${_qs({
          'from_lat': from.lat,
          'from_lng': from.lng,
          'from_label': from.address,
          'to_lat': to.lat,
          'to_lng': to.lng,
          'to_label': to.address,
          'at': at.toUtc().toIso8601String(),
          'seats': seats,
          'time_flex_minutes': timeFlexMinutes,
        })}',
      );
  Future<Json> requestSeats(String journeyId, {required int seats, required Json pickup, required Json dropoff, String message = ''}) => _json(
        '/taxi/journeys/${_id(journeyId)}/bookings',
        method: 'POST',
        body: {'seats': seats, 'pickup': pickup, 'dropoff': dropoff, 'message': message},
      );
  Future<Json> bookings([String scope = 'active']) => _json('/taxi/bookings${_qs({'scope': scope})}');
  Future<Json> booking(String id) => _json('/taxi/bookings/${_id(id)}');
  Future<Json> bookingAction(String id, String action, [Json body = const {}]) => _json('/taxi/bookings/${_id(id)}/$action', method: 'POST', body: body);
  Future<Json> confirm(String id, String paymentMethod, String phone) =>
      _json('/taxi/bookings/${_id(id)}/confirm', method: 'POST', body: {'payment_method': paymentMethod, 'phone': phone});
  Future<Json> pay(String id, String paymentMethod, String phone) =>
      _json('/taxi/bookings/${_id(id)}/pay', method: 'POST', body: {'payment_method': paymentMethod, 'phone': phone});
  Future<Json> checkPayment(String id) => _json('/taxi/bookings/${_id(id)}/payment/check', method: 'POST', body: <String, dynamic>{});
  Future<Json> pickUp(String id, String code) => _json('/taxi/bookings/${_id(id)}/pick-up', method: 'POST', body: {'code': code});
  Future<Json> rate(String id, int stars, String comment) => _json('/taxi/bookings/${_id(id)}/rate', method: 'POST', body: {'stars': stars, 'comment': comment});
  Future<Json> dispute(String id, String reason) => _json('/taxi/bookings/${_id(id)}/dispute', method: 'POST', body: {'reason': reason});
  Future<Json> messages(String id) => _json('/taxi/bookings/${_id(id)}/messages');
  Future<Json> sendMessage(String id, String body) => _json('/taxi/bookings/${_id(id)}/messages', method: 'POST', body: {'body': body});
  Future<Json> share(String id) => _json('/taxi/bookings/${_id(id)}/share', method: 'POST', body: <String, dynamic>{});
  Future<Json> sos(String id, String details) => _json('/taxi/bookings/${_id(id)}/sos', method: 'POST', body: {'details': details});
  Future<Json> report(String bookingId, String category, String details) =>
      _json('/taxi/reports', method: 'POST', body: {'booking_id': bookingId, 'category': category, 'details': details});
  Future<Json> safety() => _json('/taxi/safety');
  Future<Json> updateSafety(String name, String phone) => _json('/taxi/safety', method: 'PUT', body: {'emergency_contact': {'name': name, 'phone': phone}});
  Future<Json> earnings() => _json('/taxi/driver/earnings');
  Future<Json> requestPayout(int amount, String phone) =>
      _json('/taxi/driver/payouts', method: 'POST', body: {'amount_rwf': amount, if (phone.trim().isNotEmpty) 'phone': phone.trim()});
  Future<Json> createRideRequest(Json body) => _json('/taxi/ride-requests', method: 'POST', body: body);
  Future<Json> rideRequests() => _json('/taxi/ride-requests');
  Future<Json> cancelRideRequest(String id) => _json('/taxi/ride-requests/${_id(id)}/cancel', method: 'POST', body: <String, dynamic>{});
}

/// A place picked from the suggestions (or "my location").
class TaxiPlace {
  const TaxiPlace({required this.lat, required this.lng, required this.address});
  final double lat;
  final double lng;
  final String address;
}
