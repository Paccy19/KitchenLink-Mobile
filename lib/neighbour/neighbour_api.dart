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
  Future<Json> updatePost(String id, {required String body, required String service}) => _send('PUT', '/neighbour/posts/${_id(id)}', {'body': body, 'service': service});
  Future<Json> deletePost(String id) => _send('DELETE', '/neighbour/posts/${_id(id)}');
  // Comments on a post: anyone comments; `parentId` replies to a comment (one level).
  Future<Json> postComments(String id, {int page = 1}) => _get('/neighbour/posts/${_id(id)}/comments', {'page': page});
  Future<Json> addPostComment(String id, String body, {String? parentId}) =>
      _send('POST', '/neighbour/posts/${_id(id)}/comments', {'body': body, if ((parentId ?? '').isNotEmpty) 'parent_id': parentId});
  Future<Json> deletePostComment(String id, String commentId) => _send('DELETE', '/neighbour/posts/${_id(id)}/comments/${_id(commentId)}');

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
  /// Free times for [date]; [minutes] is the whole booking's length (from the price preview), [member] one team member.
  Future<Json> serviceSlots(String id, String date, {int? minutes, String? member}) =>
      _get('/neighbour/services/${_id(id)}/slots', {'date': date, 'duration_minutes': minutes, 'team_member_id': (member ?? '').isEmpty ? null : member});

  // Service menus (backend NEARBY_SERVICES_MENU.md): default services to start
  // from, the provider's menu (on/off, break, team), a photo, and the live price.
  Future<Json> serviceTemplates({String? category}) => _get('/neighbour/services/templates', {'category': category});
  Future<Json> addServiceTemplate(Json body) => _send('POST', '/neighbour/services/from-template', body);
  Future<Json> myServiceMenu() => _get('/neighbour/services/menu');
  Future<Json> updateServiceMenu(Json body) => _send('PUT', '/neighbour/services/menu', body);
  Future<Json> providerServiceMenu(String handle) => _get('/neighbour/services/providers/${_id(handle)}');
  Future<Json> setServiceImage(String id, String name, Uint8List bytes) async =>
      _map(await client.multipart('/neighbour/services/${_id(id)}/image', method: 'PUT', files: {'image': (name, bytes)}));
  Future<Json> removeServiceImage(String id) => _send('PUT', '/neighbour/services/${_id(id)}/image', {'image_url': ''});
  Future<Json> priceService(String id, Json body) => _send('POST', '/neighbour/services/${_id(id)}/price', body);

  // QUOTATION services: ask for a price (answers + preferred time), the provider answers, the customer accepts and pays.
  Future<Json> requestQuote(String id, Json body) => _send('POST', '/neighbour/services/${_id(id)}/quote-requests', body);
  Future<Json> sendQuote(String id, Json body) => _send('POST', '/neighbour/bookings/${_id(id)}/quote', body);
  Future<Json> acceptQuote(String id, Json body) => _send('POST', '/neighbour/bookings/${_id(id)}/accept-quote', body);
  // A different total after booking: the provider proposes, the customer answers (accept pays more or refunds less).
  Future<Json> proposeAdjustment(String id, Json body) => _send('POST', '/neighbour/bookings/${_id(id)}/adjustments', body);
  Future<Json> answerAdjustment(String id, String adjustmentId, Json body) =>
      _send('POST', '/neighbour/bookings/${_id(id)}/adjustments/${_id(adjustmentId)}/answer', body);

  // Car rental (backend CAR_RENTAL.md): cars to rent, the owner's fleet and
  // agreement, and the rental steps. The server prices every rental.
  Future<Json> rentalVehicles(Map<String, Object?> params) => _get('/neighbour/rentals/vehicles', params);
  Future<Json> rentalVehicle(String id) => _get('/neighbour/rentals/vehicles/${_id(id)}');
  Future<Json> priceRental(String id, Json body) => _send('POST', '/neighbour/rentals/vehicles/${_id(id)}/price', body);
  Future<Json> bookRental(String id, Json body) => _send('POST', '/neighbour/rentals/vehicles/${_id(id)}/bookings', body);
  Future<Json> myFleet() => _get('/neighbour/rentals/mine');
  Future<Json> createVehicle(Json body) => _send('POST', '/neighbour/rentals/vehicles', body);
  Future<Json> updateVehicle(String id, Json body) => _send('PUT', '/neighbour/rentals/vehicles/${_id(id)}', body);
  Future<Json> deleteVehicle(String id) => _send('DELETE', '/neighbour/rentals/vehicles/${_id(id)}');
  Future<Json> addVehicleImage(String id, String name, Uint8List bytes) async =>
      _map(await client.multipart('/neighbour/rentals/vehicles/${_id(id)}/images', files: {'image': (name, bytes)}));
  Future<Json> deleteVehicleImage(String id, String imageId) => _send('DELETE', '/neighbour/rentals/vehicles/${_id(id)}/images/${_id(imageId)}');
  Future<Json> addVehicleBlock(String id, Json body) => _send('POST', '/neighbour/rentals/vehicles/${_id(id)}/blocks', body);
  Future<Json> deleteVehicleBlock(String id, String blockId) => _send('DELETE', '/neighbour/rentals/vehicles/${_id(id)}/blocks/${_id(blockId)}');
  Future<Json> updateRentalAgreement(Json body) => _send('PUT', '/neighbour/rentals/agreement', body);
  Future<Json> acceptRental(String id) => _send('POST', '/neighbour/rentals/bookings/${_id(id)}/accept');
  Future<Json> addRentalPhoto(String id, String stage, String name, Uint8List bytes) async =>
      _map(await client.multipart('/neighbour/rentals/bookings/${_id(id)}/photos?stage=${Uri.encodeQueryComponent(stage)}', files: {'image': (name, bytes)}));
  Future<Json> handoverRental(String id, Json body) => _send('POST', '/neighbour/rentals/bookings/${_id(id)}/handover', body);
  Future<Json> returnRental(String id, Json body) => _send('POST', '/neighbour/rentals/bookings/${_id(id)}/return', body);
  Future<Json> answerRentalCharges(String id, Json body) => _send('POST', '/neighbour/rentals/bookings/${_id(id)}/charges', body);

  /// An image URL as this device can load it (relative upload paths against the API server; localhost pointed at the API's host).
  String? media(String url) {
    final raw = url.trim();
    if (raw.isEmpty || raw.startsWith('data:')) return null;
    final api = Uri.tryParse(client.baseUrl);
    final parsed = Uri.tryParse(raw);
    if (api == null || parsed == null) return null;
    final origin = api.replace(path: '', query: null, fragment: null);
    if (!parsed.hasScheme) {
      if (raw.startsWith('//')) return '${api.scheme}:$raw';
      return origin.resolve(raw.startsWith('/') ? raw : '/$raw').toString();
    }
    const loopback = {'localhost', '127.0.0.1', '0.0.0.0', '::1'};
    if (loopback.contains(parsed.host) && !loopback.contains(api.host)) {
      return parsed.replace(host: api.host, port: api.hasPort ? api.port : null).toString();
    }
    return raw;
  }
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
