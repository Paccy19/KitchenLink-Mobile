import '../api/api_client.dart';

/// Paying at a restaurant table: the website's `src/api/tableApi.js`
/// (`claimSeatManually`, `fetchTablePaymentSeats`, the payment-authorization
/// calls, `startTablePayment`, `checkTablePayment`), one for one. Every call
/// carries the seat's private session key (`X-Dining-Session-Key`), and a
/// signed-in customer's token too.
class TableApi {
  TableApi(this.client);
  final ApiClient client;

  static String _id(String value) => ApiClient.id(value);

  Future<Json> _json(String path, {String method = 'GET', Object? body, String sessionKey = '', Map<String, String>? headers}) async {
    final data = await client.request(path, method: method, body: body, headers: headers ?? (sessionKey.isEmpty ? const {} : {'X-Dining-Session-Key': sessionKey}));
    return data is Map ? data.cast<String, dynamic>() : <String, dynamic>{};
  }

  /// POST /dine-in/kitchens/:vendorId/seat-sessions — the guest types the table
  /// and seat numbers. Returns the seat session (`session_key`), `seat_token` and `table`.
  Future<Json> claimSeat(String vendorId, {required String table, required int seat, String sessionKey = ''}) =>
      _json('/dine-in/kitchens/${_id(vendorId)}/seat-sessions', method: 'POST', body: {'table_number': table, 'seat_number': seat}, sessionKey: sessionKey);

  /// POST /dine-in/kitchens/:vendorId/assistance — { guest_name, note }: a waiter comes and gives a seat.
  /// Returns { request, assistance_key }; the key becomes the seat's session key once a seat is assigned.
  Future<Json> askWaiter(String vendorId, {String name = '', String note = '', String assistanceKey = ''}) => _json(
        '/dine-in/kitchens/${_id(vendorId)}/assistance',
        method: 'POST',
        body: {'guest_name': name, 'note': note},
        headers: assistanceKey.isEmpty ? const {} : {'X-Assistance-Key': assistanceKey},
      );

  /// GET /dine-in/assistance/:id — the guest's own request; `assignment` once a waiter gives a seat.
  Future<Json> assistance(String requestId, String assistanceKey) => _json('/dine-in/assistance/${_id(requestId)}', headers: {'X-Assistance-Key': assistanceKey});

  /// DELETE /dine-in/assistance/:id — the guest no longer needs help.
  Future<Json> cancelAssistance(String requestId, String assistanceKey) =>
      _json('/dine-in/assistance/${_id(requestId)}', method: 'DELETE', body: <String, dynamic>{}, headers: {'X-Assistance-Key': assistanceKey});

  /// GET /tables/:token/payment-seats — the guest's own seat and the seats that authorized them.
  Future<Json> paymentSeats(String token, String sessionKey) => _json('/tables/${_id(token)}/payment-seats', sessionKey: sessionKey);

  /// POST /tables/:token/payment-authorizations — a one-time code letting someone else pay this seat.
  Future<Json> authorize(String token, String sessionKey) =>
      _json('/tables/${_id(token)}/payment-authorizations', method: 'POST', body: <String, dynamic>{}, sessionKey: sessionKey);

  /// POST /tables/:token/payment-authorizations/join — use another seat's code.
  Future<Json> acceptCode(String token, String sessionKey, String code) =>
      _json('/tables/${_id(token)}/payment-authorizations/join', method: 'POST', body: {'code': code}, sessionKey: sessionKey);

  /// DELETE /tables/:token/payment-authorizations/:id — take the permission back.
  Future<Json> revoke(String token, String sessionKey, String authorizationId) =>
      _json('/tables/${_id(token)}/payment-authorizations/${_id(authorizationId)}', method: 'DELETE', body: <String, dynamic>{}, sessionKey: sessionKey);

  /// POST /tables/:token/payments — { seats: [{ customer_session_id, amount_rwf, balance_version }], payment_details: { phone }, idempotency_key }.
  Future<Json> pay(String token, String sessionKey, Json body) => _json('/tables/${_id(token)}/payments', method: 'POST', body: body, sessionKey: sessionKey);

  /// POST /tables/:token/payments/:id/check — the mobile money result.
  Future<Json> checkPayment(String token, String sessionKey, String paymentId) =>
      _json('/tables/${_id(token)}/payments/${_id(paymentId)}/check', method: 'POST', body: <String, dynamic>{}, sessionKey: sessionKey);
}
