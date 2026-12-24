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

  // ─── The table menu (the website's TableMenuPage, `/menu/:token`) ───

  Map<String, String> _guest(String guestKey) => guestKey.isEmpty ? const {} : {'X-Guest-Key': guestKey};

  /// GET /tables/:token — the kitchen's menu, the table (and seat), ordering rules, departments and promotions.
  Future<Json> tableMenu(String token) => _json('/tables/${_id(token)}');

  /// POST /tables/:token/session — opens (or reopens with the saved key) the guest's seat session.
  Future<Json> openSession(String token, String sessionKey) =>
      _json('/tables/${_id(token)}/session', method: 'POST', body: <String, dynamic>{}, sessionKey: sessionKey);

  /// POST /tables/:token/orders — { guest_name, items: [{ menu_item_id, quantity, option_ids, note }] } → { order, guest_key }.
  Future<Json> placeOrder(String token, Json body, String sessionKey) => _json('/tables/${_id(token)}/orders', method: 'POST', body: body, sessionKey: sessionKey);

  /// GET /tables/:token/orders/:id — the guest's order, followed with its guest key.
  Future<Json> tableOrder(String token, String orderId, String guestKey) => _json('/tables/${_id(token)}/orders/${_id(orderId)}', headers: _guest(guestKey));

  /// POST /tables/:token/orders/:id/issues/:issueId/respond — { choice }.
  Future<Json> respondIssue(String token, String orderId, String issueId, String choice, String guestKey) => _json(
        '/tables/${_id(token)}/orders/${_id(orderId)}/issues/${_id(issueId)}/respond',
        method: 'POST',
        body: {'choice': choice},
        headers: _guest(guestKey),
      );

  /// POST /tables/:token/orders/:id/changes — { item_id, quantity } → { order, change_result }.
  Future<Json> changeItem(String token, String orderId, String itemId, int quantity, String guestKey) => _json(
        '/tables/${_id(token)}/orders/${_id(orderId)}/changes',
        method: 'POST',
        body: {'item_id': itemId, 'quantity': quantity},
        headers: _guest(guestKey),
      );

  /// POST /tables/:token/orders/:id/feedback — { rating, comment, is_public }.
  Future<Json> feedback(String token, String orderId, String guestKey, Json body) =>
      _json('/tables/${_id(token)}/orders/${_id(orderId)}/feedback', method: 'POST', body: body, headers: _guest(guestKey));

  /// GET /tables/:token/requests — the table's open waiter / bill requests.
  Future<Json> tableRequests(String token) => _json('/tables/${_id(token)}/requests');

  /// POST /tables/:token/requests — { kind: call_waiter | request_bill }.
  Future<Json> sendRequest(String token, String kind) => _json('/tables/${_id(token)}/requests', method: 'POST', body: {'kind': kind});
}
