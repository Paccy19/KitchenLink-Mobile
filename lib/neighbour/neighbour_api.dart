import 'dart:typed_data';

import '../api/api_client.dart';
import '../core/config/app_config.dart';

/// My Neighbour: people-to-people messages, one for one with the website's
/// `src/api/neighbourApi.js`. Any signed-in role's token works (customer,
/// kitchen or delivery worker); the server resolves it to the person's
/// one-number identity. Polled, no sockets.
///
/// A plain class (no Provider, no Riverpod), so every role can open the
/// same screens with its own token.
class NeighbourApi {
  NeighbourApi(this.client);

  /// A client of its own for [token], on the app's current server.
  factory NeighbourApi.forToken(String token, {String? baseUrl}) =>
      NeighbourApi(ApiClient(baseUrl: baseUrl ?? AppConfig.current.apiBaseUrl)..token = token);

  final ApiClient client;

  static String _id(String value) => ApiClient.id(value);

  Future<Json> _get(String path, [Map<String, Object?>? params]) async => _map(await client.request('$path${ApiClient.qs(params)}'));
  Future<Json> _send(String method, String path, [Object? body]) async => _map(await client.request(path, method: method, body: body ?? const <String, dynamic>{}));
  static Json _map(dynamic data) => data is Map ? data.cast<String, dynamic>() : <String, dynamic>{};

  Future<Json> me() => _get('/neighbour/me');
  Future<Json> updateMe(Json body) => _send('PUT', '/neighbour/me', body);
  Future<Json> searchPeople({String? q, int page = 1, bool providers = false}) =>
      _get('/neighbour/people', {'q': q, 'page': page, 'provides': providers ? 1 : null});
  Future<Json> unreadCount() => _get('/neighbour/unread-count');
  Future<Json> inbox({String? filter, String? category, String? q}) =>
      _get('/neighbour/conversations', {'filter': filter, 'category': category, 'q': q});
  Future<Json> open(String handle) => _send('POST', '/neighbour/conversations', {'handle': handle});
  Future<Json> conversation(String id, {int? limit, String? before}) =>
      _get('/neighbour/conversations/${_id(id)}', {'limit': limit, 'before': before});
  Future<Json> sendText(String id, String body) => _send('POST', '/neighbour/conversations/${_id(id)}/messages', {'body': body});

  /// A photo, video or PDF, with an optional caption.
  Future<Json> sendFile(String id, String name, Uint8List bytes, {String body = ''}) async => _map(await client.multipart(
        '/neighbour/conversations/${_id(id)}/messages',
        fields: {if (body.isNotEmpty) 'body': body},
        files: {'file': (name, bytes)},
      ));
  Future<Json> markRead(String id) => _send('POST', '/neighbour/conversations/${_id(id)}/read');
  Future<Json> typing(String id) => _send('POST', '/neighbour/conversations/${_id(id)}/typing');
  Future<Json> archive(String id, bool archived) => _send('PUT', '/neighbour/conversations/${_id(id)}/archive', {'archived': archived});
  Future<Json> blocked() => _get('/neighbour/blocks');
  Future<Json> block(String handle) => _send('POST', '/neighbour/blocks', {'handle': handle});
  Future<Json> unblock(String handle) => _send('DELETE', '/neighbour/blocks/${_id(handle)}');
  Future<Json> report(Json body) => _send('POST', '/neighbour/reports', body);

  // Groups (their chat uses the conversation calls above).
  Future<Json> createGroup(String name, List<String> handles) => _send('POST', '/neighbour/groups', {'name': name, 'handles': handles});
  Future<Json> updateGroup(String id, Json body) => _send('PUT', '/neighbour/groups/${_id(id)}', body);
  Future<Json> addGroupMembers(String id, List<String> handles) => _send('POST', '/neighbour/groups/${_id(id)}/members', {'handles': handles});
  Future<Json> removeGroupMember(String id, String handle) => _send('DELETE', '/neighbour/groups/${_id(id)}/members/${_id(handle)}');
  Future<Json> setGroupAdmin(String id, String handle, bool admin) =>
      _send('PUT', '/neighbour/groups/${_id(id)}/admins/${_id(handle)}', {'admin': admin});
  Future<Json> leaveGroup(String id) => _send('POST', '/neighbour/groups/${_id(id)}/leave');

  // Posts: "I need ..." with an optional photo or short video (`media`).
  Future<Json> posts({String? q, bool mine = false, int page = 1}) => _get('/neighbour/posts', {'q': q, 'mine': mine ? 1 : null, 'page': page});
  Future<Json> createPost(String body, {String service = '', String? mediaName, Uint8List? media}) async => _map(await client.multipart(
        '/neighbour/posts',
        fields: {'body': body, if (service.isNotEmpty) 'service': service},
        files: {if (media != null && mediaName != null) 'media': (mediaName, media)},
      ));
  Future<Json> deletePost(String id) => _send('DELETE', '/neighbour/posts/${_id(id)}');

  // Nearby services: providers list services; customers book a free slot and
  // pay by mobile money. The server decides prices, slots, fees and refunds.
  Future<Json> serviceCategories() => _get('/neighbour/services/categories');
  Future<Json> services({String? category, String? categoryName, String? q, double? lat, double? lng, int page = 1}) =>
      _get('/neighbour/services', {'category': category, 'category_name': categoryName, 'q': q, 'lat': lat, 'lng': lng, 'page': page});
  Future<Json> service(String id) => _get('/neighbour/services/${_id(id)}');
  Future<Json> myServices() => _get('/neighbour/services/mine');
  Future<Json> createService(Json body) => _send('POST', '/neighbour/services', body);
  Future<Json> updateService(String id, Json body) => _send('PUT', '/neighbour/services/${_id(id)}', body);
  Future<Json> deleteService(String id) => _send('DELETE', '/neighbour/services/${_id(id)}');
  Future<Json> serviceSlots(String id, String date) => _get('/neighbour/services/${_id(id)}/slots', {'date': date});
  Future<Json> bookService(String id, Json body) => _send('POST', '/neighbour/services/${_id(id)}/bookings', body);
  Future<Json> bookings({String? as, String? when, int page = 1}) => _get('/neighbour/bookings', {'as': as, 'when': when, 'page': page});
  Future<Json> booking(String id) => _get('/neighbour/bookings/${_id(id)}');
  Future<Json> payBooking(String id, String? phone) => _send('POST', '/neighbour/bookings/${_id(id)}/pay', {if (phone != null && phone.isNotEmpty) 'phone': phone});
  Future<Json> checkBookingPayment(String id) => _send('POST', '/neighbour/bookings/${_id(id)}/payment/check');
  Future<Json> cancelBooking(String id, String? reason) => _send('POST', '/neighbour/bookings/${_id(id)}/cancel', {if (reason != null && reason.isNotEmpty) 'reason': reason});
  Future<Json> completeBooking(String id, String? code) => _send('POST', '/neighbour/bookings/${_id(id)}/complete', {if (code != null && code.isNotEmpty) 'code': code});
  Future<Json> serviceEarnings() => _get('/neighbour/services/earnings');
  Future<Json> requestServicePayout(int amount, String phone) => _send('POST', '/neighbour/services/payouts', {'amount_rwf': amount, 'phone': phone});

  /// A photo, video or PDF of a message or post (it needs the sign-in token).
  Future<(Uint8List, String)> attachment(String path) => client.file(path);
}
