import '../api/api_client.dart';
import 'location.dart';
import 'market_models.dart';
import 'models.dart';

/// The public marketplace endpoints the home page reads (no sign-in needed),
/// as the website's api/endpoints.js.
class CustomerApi {
  CustomerApi(this.client);

  final ApiClient client;

  /// The image URL as this device can load it: relative upload paths are
  /// resolved against the API server, and a `localhost` URL is pointed at the
  /// API's host (a phone can't reach the development computer as localhost).
  String? media(String url) {
    final raw = url.trim();
    if (raw.isEmpty) return null;
    if (raw.startsWith('data:')) return null;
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

  Map<String, Object?> _where(ClientLocation location, {bool withLabel = false}) =>
      location.isLocated ? {'lat': location.lat, 'lng': location.lng, if (withLabel) 'label': location.label} : {};

  String? _types(List<String> types) => types.isEmpty ? null : types.join(',');

  /// PUT /auth/me/location — the signed-in customer's measured position.
  Future<void> reportLocation(double lat, double lng, int? accuracyM) async {
    await client.request('/auth/me/location', method: 'PUT', body: {'latitude': lat, 'longitude': lng, 'accuracy_m': ?accuracyM});
  }

  /// GET /home/dishes — every dish from every kitchen, one page at a time
  /// (`category`, `sort`: recommended | price_asc | price_desc | rating | delivery_time).
  Future<({List<Dish> dishes, int total, bool hasMore})> dishes({int page = 1, int limit = 8, String? categoryId, String sort = 'recommended'}) async {
    final data = await client.request('/home/dishes${ApiClient.qs({'page': page, 'limit': limit, 'category': categoryId, 'sort': sort})}');
    final meta = data is Map && data['meta'] is Map ? (data['meta'] as Map) : const {};
    return (
      dishes: pickList(data, ['dishes']).map(Dish.fromJson).toList(),
      total: meta['total'] is num ? (meta['total'] as num).round() : 0,
      hasMore: meta['has_more'] == true,
    );
  }

  /// GET /home/feed — categories, featured kitchens and popular dishes.
  Future<HomeFeed> feed(ClientLocation location, List<String> vendorTypes) async {
    final data = await client.request('/home/feed${ApiClient.qs({..._where(location, withLabel: true), 'vendor_type': _types(vendorTypes)})}');
    return HomeFeed.fromJson(data);
  }

  /// GET /home/categories.
  Future<List<Category>> categories() async {
    final data = await client.request('/home/categories');
    return pickList(data, ['categories']).map(Category.fromJson).toList();
  }

  /// GET /home/vendors — every kitchen, nearest first when the location is known.
  Future<VendorPage> allVendors(ClientLocation location, List<String> vendorTypes, {int limit = 6}) async {
    final data = await client.request(
      '/home/vendors${ApiClient.qs({..._where(location), 'vendor_type': _types(vendorTypes), 'sort': 'distance', 'page': 1, 'limit': limit})}',
    );
    return VendorPage.fromJson(data);
  }

  /// GET /vendors/specials — "Tomorrow's Special" announcements.
  Future<List<SpecialEntry>> specials(ClientLocation location) async {
    final data = await client.request('/vendors/specials${ApiClient.qs(_where(location))}');
    final entries = <SpecialEntry>[];
    for (final raw in pickList(data, ['specials'])) {
      final special = Special.fromJson(raw['special']);
      if (special != null) entries.add(SpecialEntry(Vendor.fromJson(raw), special));
    }
    return entries;
  }

  /// GET /vendors/offers — upcoming Offer Days.
  Future<List<OfferDay>> offers(ClientLocation location) async {
    final data = await client.request('/vendors/offers${ApiClient.qs(_where(location))}');
    return pickList(data, ['offers']).map(OfferDay.fromJson).where((o) => o.vendor.id.isNotEmpty).toList();
  }

  /// GET /home/search — dishes and kitchens matching the query.
  Future<SearchResult> search(String query, ClientLocation location, List<String> vendorTypes) async {
    final data = await client.request(
      '/home/search${ApiClient.qs({'q': query, 'lat': location.lat, 'lng': location.lng, 'vendor_type': _types(vendorTypes)})}',
    );
    return SearchResult.fromJson(data);
  }

  // ---- Everything past the homepage (the website's api/endpoints.js). These
  // share the session's ApiClient, so its sign-in token goes with them. ----

  Future<Json> _json(String path, {String method = 'GET', Object? body}) async {
    final data = await client.request(path, method: method, body: body);
    return data is Map ? data.cast<String, dynamic>() : <String, dynamic>{};
  }

  static String _id(String value) => ApiClient.id(value);

  // Optional kitchen modules (the website's customerModulesApi).
  Future<Json> kitchenModules(String vendorId) => _json('/vendors/${_id(vendorId)}/modules');
  Future<Json> storeProducts(String vendorId, {String? search, String? categoryId}) =>
      _json('/vendors/${_id(vendorId)}/store${ApiClient.qs({'search': search, 'category_id': categoryId})}');
  Future<Json> storeProduct(String vendorId, String productId) => _json('/vendors/${_id(vendorId)}/store/products/${_id(productId)}');
  Future<Json> programmes(String vendorId) => _json('/vendors/${_id(vendorId)}/programmes');
  Future<Json> applyToProgramme(String vendorId, Json body) => _json('/vendors/${_id(vendorId)}/programme-applications', method: 'POST', body: body);
  Future<Json> myApplications() => _json('/programme-applications');
  Future<Json> withdrawApplication(String id) => _json('/programme-applications/${_id(id)}/withdraw', method: 'POST', body: <String, dynamic>{});

  // Unified identity and workspace APIs. Switching is backend-authorized;
  // role credentials remain on their existing separate sign-in flows.
  /// "Delete my account" (POST /auth/me/delete, confirm: "DELETE"): erases the signed-in customer.
  Future<Json> deleteMyAccount() => _json('/auth/me/delete', method: 'POST', body: <String, dynamic>{'confirm': 'DELETE'});
  Future<Json> identity() => _json('/identity/me');
  Future<Json> workspaces() => _json('/identity/workspaces');
  Future<Json> switchWorkspace(String membershipId) =>
      _json('/identity/workspaces/${_id(membershipId)}/switch', method: 'POST', body: <String, dynamic>{});

  Future<Json> hostMe() => _json('/host/me');
  Future<Json> applyHost(Json body) => _json('/host/apply', method: 'POST', body: body);
  Future<Json> hostPartners() => _json('/host/partners');
  Future<Json> requestHostPartner(String vendorId, Json body) =>
      _json('/host/partners/${_id(vendorId)}/request', method: 'POST', body: body);
  Future<Json> acceptHostPartner(String partnershipId) =>
      _json('/host/partners/${_id(partnershipId)}/accept', method: 'POST', body: <String, dynamic>{});
  Future<Json> declineHostPartner(String partnershipId) =>
      _json('/host/partners/${_id(partnershipId)}/decline', method: 'POST', body: <String, dynamic>{});
  Future<Json> hostEvents() => _json('/host/events');
  Future<Json> proposeHostEvent(Json body) => _json('/host/events', method: 'POST', body: body);
  /// GET /host/businesses?q= — kitchens, grocery shops and Marketplace shops to partner with.
  Future<Json> searchHostBusinesses(String query) => _json('/host/businesses${ApiClient.qs({'q': query})}');
  Future<Json> hostEarnings() => _json('/host/earnings');
  Future<Json> hostReferrals() => _json('/host/referrals');
  Future<Json> generateHostReferral(Json body) =>
      _json('/host/referrals/generate', method: 'POST', body: body);
  Future<Json> hostWithdrawals() => _json('/host/withdrawals');
  Future<Json> requestHostWithdrawal(Json body) =>
      _json('/host/withdrawals', method: 'POST', body: body);

  // Kitchens.
  Future<Storefront> storefront(String vendorId, ClientLocation location) async =>
      Storefront.fromJson(await client.request('/vendors/${_id(vendorId)}${ApiClient.qs(_where(location))}'));

  Future<DeliveryQuote> deliveryQuote(String vendorId, double lat, double lng) async =>
      DeliveryQuote.fromJson(await client.request('/vendors/${_id(vendorId)}/delivery-quote${ApiClient.qs({'lat': lat, 'lng': lng})}'));

  /// GET /vendors/categories — what customers browse kitchens by, with counts.
  Future<List<Json>> browseCategories() async => pickList(await client.request('/vendors/categories'), ['categories']);

  /// GET /home/services — Food, Groceries and Taxi, with whether each is open.
  Future<List<Json>> services() async => pickList(await client.request('/home/services'), ['services']);

  /// GET /home/vendors — one page of every kitchen (or of the Big Event ones).
  Future<Json> vendorsPage(
    ClientLocation location, {
    List<String> vendorTypes = const [],
    String? categoryId,
    // A browse category code ('bakery'…): main type OR an active department.
    String? browseCategory,
    String sort = 'distance',
    int page = 1,
    int limit = 9,
    bool events = false,
    int? guests,
    // 'food' kitchens (the default) or 'grocery' shops.
    String service = 'food',
  }) =>
      _json('/home/vendors${ApiClient.qs({
        ..._where(location),
        'service': service == 'food' ? null : service,
        'category_id': categoryId,
        'category': browseCategory,
        'vendor_type': _types(vendorTypes),
        'events': events ? 1 : null,
        'guests': events ? guests : null,
        'sort': sort,
        'page': page,
        'limit': limit,
      })}');

  /// GET /home/vendors/map — every open kitchen, for the map.
  Future<List<Json>> mapVendors(ClientLocation location, {String? categoryId, List<String> vendorTypes = const []}) async => pickList(
        await client.request('/home/vendors/map${ApiClient.qs({..._where(location), 'category_id': categoryId, 'vendor_type': _types(vendorTypes)})}'),
        ['vendors'],
      );

  /// Places while typing an area or street (`GET /geo/places/autocomplete`).
  Future<List<Json>> placeSuggestions(String q, {double? lat, double? lng}) async {
    final json = await _json('/geo/places/autocomplete${ApiClient.qs({'q': q, 'lat': lat, 'lng': lng})}');
    return (json['suggestions'] is List ? json['suggestions'] as List : const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
  }

  /// A picked place with its position (`GET /geo/places/details`).
  Future<Json> placeDetails(String id) async {
    final json = await _json('/geo/places/details${ApiClient.qs({'id': id})}');
    return json['place'] is Map ? (json['place'] as Map).cast<String, dynamic>() : <String, dynamic>{};
  }

  /// GET /geo/route — the road route between two points.
  Future<Json> route(double fromLat, double fromLng, double toLat, double toLng) =>
      _json('/geo/route${ApiClient.qs({'from_lat': fromLat, 'from_lng': fromLng, 'to_lat': toLat, 'to_lng': toLng})}');

  // Basket.
  /// One basket: 'food' (the default) or 'grocery'; `services` in the reply counts both.
  Future<Json> cart({String service = 'food'}) => _json('/cart${ApiClient.qs({'service': service})}');
  Future<Json> addToCart(String dishId, int quantity) => _json('/cart', method: 'POST', body: {'menu_item_id': dishId, 'quantity': quantity});
  /// A product from a kitchen's store, into the same cart as its dishes.
  /// `substitution` (groceries): 'similar' lets the shop replace it if it runs out, 'ask' asks first, 'none' takes it off.
  /// [customization]: what the customer typed in (engraving …), for Marketplace products that ask for it.
  Future<Json> addProductToCart(String productId, String? variantId, int quantity, {String? substitution, Map<String, String>? customization}) => _json('/cart', method: 'POST', body: {
        'product_id': productId,
        'variant_id': ?variantId,
        'quantity': quantity,
        'substitution': ?substitution,
        if (customization != null && customization.isNotEmpty) 'customization': customization,
      });
  Future<Json> setCartQuantity(String dishId, int quantity, {String? substitution}) =>
      _json('/cart/${_id(dishId)}', method: 'PATCH', body: {'quantity': quantity, 'substitution': ?substitution});
  /// MARKETPLACE: the products of every Marketplace shop and kitchen store.
  /// [params]: q, page, limit, market_category, sort and the filter_ fields (a slug, or a slug with _min / _max).
  Future<Json> marketplaceProducts(Map<String, Object?> params) => _json('/marketplace/products${ApiClient.qs(params)}');
  /// The global Marketplace category tree.
  Future<List<Json>> marketCategories() async => pickList(await client.request('/marketplace/categories'), ['categories']);
  /// GROCERIES: products of every grocery shop matching a search, cheapest per unit first.
  /// The whole site's search (the header) or one service's (`service`: food, grocery,
  /// marketplace, taxi, services): `{ query, service, groups: [{ key, label, items }] }`,
  /// each item with the website `link` that opens it ([MarketNav.openLink]).
  /// GET /home/hero-adverts?service= — the pictures turning in a service's hero:
  /// `{ service, interval_seconds, is_default, adverts: [{ id, title, text, image_url, link }] }`.
  Future<Json> heroAdverts(String service) async {
    final data = await client.request('/home/hero-adverts${ApiClient.qs({'service': service})}');
    return data is Map ? data.cast<String, dynamic>() : <String, dynamic>{};
  }

  /// Adverts anyone with an account pays for (the website's advertsApi): the
  /// server's price, my adverts, ask (a super admin approves), withdraw, pay.
  Future<Json> advertTerms() async => _map(await client.request('/hero-adverts/terms'));
  Future<Json> myAdverts() async => _map(await client.request('/hero-adverts/mine'));
  Future<Json> submitAdvert(Json body) async => _map(await client.request('/hero-adverts', method: 'POST', body: body));
  Future<Json> withdrawAdvert(String id) async => _map(await client.request('/hero-adverts/${Uri.encodeComponent(id)}', method: 'DELETE'));
  Future<Json> payAdvert(String id, String phone) async =>
      _map(await client.request('/hero-adverts/${Uri.encodeComponent(id)}/pay', method: 'POST', body: {'phone': phone}));
  Future<Json> checkAdvertPayment(String id) async =>
      _map(await client.request('/hero-adverts/${Uri.encodeComponent(id)}/payment/check', method: 'POST', body: const <String, dynamic>{}));
  Json _map(Object? data) => data is Map ? data.cast<String, dynamic>() : <String, dynamic>{};

  Future<Json> searchSite(String q, {String service = 'all', double? lat, double? lng}) async {
    final data = await client.request('/search${ApiClient.qs({'q': q, if (service != 'all') 'service': service, 'lat': lat, 'lng': lng})}');
    return data is Map ? data.cast<String, dynamic>() : <String, dynamic>{};
  }
  Future<List<Json>> groceryProducts(String q, {int limit = 20}) async =>
      pickList(await client.request('/grocery/products${ApiClient.qs({'q': q, 'limit': limit})}'), ['products']);
  /// A star rating (1–5) and comment for a delivered order (rates the kitchen or shop).
  Future<Json> reviewOrder(String id, int rating, String comment) =>
      _json('/orders/${_id(id)}/review', method: 'POST', body: {'rating': rating, if (comment.trim().isNotEmpty) 'comment': comment.trim()});
  /// GROCERIES ("ask me first"): yes or no to the replacement the shop offered.
  Future<Json> answerSubstitution(String orderId, String itemId, bool accept) =>
      _json('/orders/${_id(orderId)}/items/${_id(itemId)}/substitution', method: 'POST', body: {'accept': accept});
  /// The kitchen can't make a dish: the customer's choice (`remove`, `swap`, `cancel`: what the issue offers). Returns the order.
  Future<Json> respondToIssue(String orderId, String issueId, String choice) =>
      _json('/orders/${_id(orderId)}/issues/${_id(issueId)}/respond', method: 'POST', body: {'choice': choice});
  /// Fewer of a dish, or take it off (0): now, or the kitchen answers if it's being made. Returns the order with `change_result`.
  Future<Json> changeOrderItem(String orderId, String lineId, int quantity) =>
      _json('/orders/${_id(orderId)}/changes', method: 'POST', body: {'item_id': lineId, 'quantity': quantity});
  Future<Json> removeFromCart(String dishId) => _json('/cart/${_id(dishId)}', method: 'DELETE');
  Future<Json> clearCart({String service = 'food'}) => _json('/cart${ApiClient.qs({'service': service})}', method: 'DELETE');
  Future<Json> replaceCart(List<Json> items) => _json('/cart', method: 'PUT', body: {'items': items});

  // Wishlist.
  Future<Json> wishlist() => _json('/wishlist');
  Future<Json> addToWishlist(String dishId) => _json('/wishlist', method: 'POST', body: {'menu_item_id': dishId});
  Future<Json> removeFromWishlist(String dishId) => _json('/wishlist/${_id(dishId)}', method: 'DELETE');

  // Orders.
  Future<List<CustomerOrder>> orders() async =>
      pickList(await client.request('/orders${ApiClient.qs({'limit': 50})}'), ['orders']).map(CustomerOrder.new).toList();
  Future<CustomerOrder> order(String id) async => CustomerOrder(await _json('/orders/${_id(id)}'));
  Future<CustomerOrder> checkout(Json payload) async => CustomerOrder(await _json('/orders/checkout', method: 'POST', body: payload));
  Future<CustomerOrder> cancelOrder(String id, String reason) async =>
      CustomerOrder(await _json('/orders/${_id(id)}/cancel', method: 'POST', body: {'reason': reason}));
  Future<Json> live(String id) => _json('/orders/${_id(id)}/live');
  /// Sends the mobile money prompt again for an unpaid order.
  Future<Json> pay(String id) => _json('/orders/${_id(id)}/pay', method: 'POST', body: <String, dynamic>{});
  /// How the mobile money prompt is going (asks Paypack when its webhook is late).
  Future<Json> checkPayment(String id) => _json('/orders/${_id(id)}/payment/check', method: 'POST', body: <String, dynamic>{});

  /// The delivery code again, to the customer's verified email (never returned here).
  Future<Json> resendDeliveryCode(String id) => _json('/orders/${_id(id)}/delivery-code/resend', method: 'POST', body: <String, dynamic>{});
  Future<Json> payBalance(String id) => _json('/orders/${_id(id)}/pay-balance', method: 'POST', body: <String, dynamic>{});
  Future<Json> quoteSwitchToDelivery(String id, Json location) =>
      _json('/orders/${_id(id)}/switch-to-delivery/quote', method: 'POST', body: {'delivery_location': location});
  Future<Json> switchToDelivery(String id, Json payload) => _json('/orders/${_id(id)}/switch-to-delivery', method: 'POST', body: payload);
  Future<Json> changeRefundDestination(String id, String phone) =>
      _json('/orders/${_id(id)}/refund-destination', method: 'PUT', body: {'phone': phone});
  Future<Json> eventQuote(Json payload) => _json('/orders/event-quote', method: 'POST', body: payload);
  Future<CustomerOrder> eventCheckout(Json payload) async => CustomerOrder(await _json('/orders/event-checkout', method: 'POST', body: payload));

  // Special deliveries (big events outside the automatic delivery pricing):
  // the website's specialDeliveryApi. The server decides every step
  // (`allowed_actions`) and every price; the app only shows and asks.
  static String _sd(String id, [String rest = '']) => '/special-deliveries/${_id(id)}$rest';
  Future<List<Json>> specialDeliveries() async => pickList(await client.request('/special-deliveries${ApiClient.qs({'limit': 50})}'), ['items']);
  Future<Json> specialDelivery(String id) => _json(_sd(id));
  Future<Json> createSpecialDelivery(Json payload) => _json('/special-deliveries', method: 'POST', body: payload);
  Future<Json> cancelSpecialDelivery(String id, String reason) => _json(_sd(id, '/cancel'), method: 'POST', body: {'reason': reason});
  Future<Json> provideSpecialDeliveryInformation(String id, String message) =>
      _json(_sd(id, '/information'), method: 'POST', body: {'message': message});
  Future<Json> acceptQuotation(String id, String quotationId) =>
      _json(_sd(id, '/quotations/${_id(quotationId)}/accept'), method: 'POST', body: <String, dynamic>{});
  Future<Json> requestQuotationRevision(String id, String quotationId, String note) =>
      _json(_sd(id, '/quotations/${_id(quotationId)}/request-revision'), method: 'POST', body: {'note': note});
  Future<Json> rejectQuotation(String id, String quotationId, String note) =>
      _json(_sd(id, '/quotations/${_id(quotationId)}/reject'), method: 'POST', body: {'note': note});
  Future<Json> disputeSpecialDelivery(String id, String reason) => _json(_sd(id, '/dispute'), method: 'POST', body: {'reason': reason});
  Future<Json> specialDeliveryMessages(String id, {String? after}) => _json(_sd(id, '/messages${ApiClient.qs({'after': after})}'));
  Future<Json> sendSpecialDeliveryMessage(String id, String body) => _json(_sd(id, '/messages'), method: 'POST', body: {'body': body});
  Future<void> markSpecialDeliveryRead(String id) => client.request(_sd(id, '/read'), method: 'POST', body: <String, dynamic>{});

  // Chats with kitchens.
  Future<List<Json>> chats() async => pickList(await client.request('/chats'), ['conversations']);
  Future<String> openChatWith(String vendorId) async {
    final data = await _json('/chats/with/${_id(vendorId)}', method: 'POST');
    final conversation = data['conversation'];
    return conversation is Map ? '${conversation['id'] ?? ''}' : '';
  }

  Future<Json> chat(String id, {String? after, String? before}) => _json('/chats/${_id(id)}${ApiClient.qs({'after': after, 'before': before})}');
  Future<Json> sendChat(String id, String body) => _json('/chats/${_id(id)}/messages', method: 'POST', body: {'body': body});
  Future<void> markChatRead(String id) => client.request('/chats/${_id(id)}/read', method: 'POST');

  // Help & Support.
  Future<List<Json>> tickets() async => pickList(await client.request('/support'), ['tickets']);
  Future<Json> ticket(String id) async => _ticket(await _json('/support/${_id(id)}'));
  Future<Json> createTicket(Json payload) async => _ticket(await _json('/support', method: 'POST', body: payload));
  Future<Json> replyTicket(String id, String message) async =>
      _ticket(await _json('/support/${_id(id)}/messages', method: 'POST', body: {'message': message}));
  static Json _ticket(Json data) => data['ticket'] is Map ? (data['ticket'] as Map).cast<String, dynamic>() : <String, dynamic>{};

  // Notifications.
  Future<Json> notifications() => _json('/notifications${ApiClient.qs({'limit': 30})}');
  Future<void> markNotificationRead(String id) => client.request('/notifications/${_id(id)}/read', method: 'POST');
  Future<void> markAllNotificationsRead() => client.request('/notifications/read-all', method: 'POST');
}
