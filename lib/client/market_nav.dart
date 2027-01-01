import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'customer_api.dart';
import 'customer_session.dart';
import 'location.dart';
import '../neighbour/neighbour_api.dart';
import '../neighbour/neighbour_screen.dart';
import '../neighbour/services_screen.dart' show NbServicesScreen;
import 'screens/account_switch.dart' show openSwitchAccount;
import 'screens/account_screens.dart';
import 'screens/cart_sheet.dart';
import 'screens/chat_screens.dart';
import 'screens/checkout_screen.dart';
import 'screens/event_order_screen.dart';
import 'screens/kitchen_screen.dart';
import 'screens/host_screens.dart';
import 'screens/kitchens_map_screen.dart';
import 'screens/kitchens_screen.dart';
import 'screens/advertise_screen.dart';
import 'screens/marketplace_screen.dart';
import 'screens/module_screens.dart';
import 'screens/order_screen.dart';
import 'screens/search_screen.dart';
import 'screens/service_screens.dart';
import 'screens/support_screens.dart';
import 'screens/table_booking_screens.dart';
import 'screens/table_menu_screen.dart';
import 'screens/taxi_screens.dart';
import 'screens/special_delivery_screens.dart';
import 'widgets/customer_auth_sheet.dart';
import 'widgets/market_ui.dart';

/// Every page a customer can open, like the website's routes (`/vendor/:id`,
/// `/checkout`, `/track/:id`, `/orders`, `/wishlist`, `/profile`,
/// `/messages`, `/support`, `/vendors`, `/vendors/map`, `/event-order/:id`).
class MarketNav {
  MarketNav._();

  static Future<T?> _push<T>(BuildContext context, Widget page) =>
      Navigator.of(context).push<T>(MaterialPageRoute(builder: (_) => page));

  /// True when signed in, asking the customer to sign in first otherwise.
  static Future<bool> requireSignIn(BuildContext context) async {
    if (context.read<CustomerSession>().isSignedIn) return true;
    return showCustomerSignIn(context);
  }

  /// Advertise here (the website's /advertise): ask to show an advert in a hero, RWF 3,000 a week.
  static Future<void> advertise(BuildContext context, {String service = ''}) => _push(context, AdvertiseScreen(service: service));

  static Future<void> kitchen(BuildContext context, String vendorId, {String? dishId}) =>
      _push(context, KitchenScreen(vendorId: vendorId, openDishId: dishId));

  static Future<void> cart(BuildContext context) => showCartSheet(context);

  /// A kitchen's product store, its programmes, and my applications.
  static Future<void> store(BuildContext context, String vendorId, {String vendorName = '', String search = ''}) =>
      _push(context, StorefrontScreen(vendorId: vendorId, vendorName: vendorName, initialSearch: search));

  /// Groceries, Taxi or Marketplace (Food is the home screen). [replace]: switching from one to another.
  static Future<void> service(BuildContext context, String code, {bool replace = false}) {
    final Widget page = switch (code) {
      'grocery' => const GroceriesScreen(),
      'marketplace' => const MarketplaceScreen(),
      _ => const TaxiScreen(),
    };
    final route = MaterialPageRoute<void>(builder: (_) => page);
    return replace ? Navigator.of(context).pushReplacement(route) : Navigator.of(context).push(route);
  }
  /// Taxi on its "Drive" tab: a taxi driver's rides, or how to join.
  static Future<void> taxiDrive(BuildContext context) => _push(context, const TaxiScreen(initialTab: 'drive'));
  static Future<void> programmes(BuildContext context, String vendorId) => _push(context, ProgrammesScreen(vendorId: vendorId));
  static Future<void> myApplications(BuildContext context) => _push(context, const MyApplicationsScreen());

  static Future<void> checkout(BuildContext context) => _push(context, const CheckoutScreen());

  /// Replaces the current page (after placing an order, back goes home).
  static Future<void> orderAfterCheckout(BuildContext context, String orderId) =>
      Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => OrderScreen(orderId: orderId)));

  static Future<void> order(BuildContext context, String orderId) => _push(context, OrderScreen(orderId: orderId));

  /// "Track order": the latest order, or the history when there is none.
  static Future<void> track(BuildContext context) => _push(context, const OrderScreen());

  static Future<void> orders(BuildContext context) => _push(context, const OrdersScreen());

  static Future<void> wishlist(BuildContext context) => _push(context, const WishlistScreen());

  /// The table bookings made on this phone.
  static Future<void> tableBookings(BuildContext context) => _push(context, const MyTableBookingsScreen());

  /// Scan a restaurant table's QR code and order from its menu.
  static Future<void> scanTable(BuildContext context) => scanTableQr(context);

  static Future<void> profile(BuildContext context) => _push(context, const ProfileScreen());

  /// The account menu's "My accounts" (the website's `/profile#my-accounts`): Switch account is there.
  static Future<void> myAccounts(BuildContext context) => _push(context, const ProfileScreen(myAccounts: true));
  static Future<void> hostDashboard(BuildContext context, {bool replaceStack = false}) async {
    final route = MaterialPageRoute<void>(builder: (_) => const HostDashboardScreen());
    if (replaceStack) {
      await Navigator.of(context).pushAndRemoveUntil(route, (route) => route.isFirst);
      return;
    }
    await Navigator.of(context).push(route);
  }

  static Future<void> kitchens(BuildContext context, {String? categoryId, String? categoryName, List<String> vendorTypes = const []}) =>
      _push(context, KitchensScreen(categoryId: categoryId, categoryName: categoryName, vendorTypes: vendorTypes));

  static Future<void> specials(BuildContext context) => _push(context, const KitchensScreen(mode: KitchensMode.specials));

  static Future<void> bigEvent(BuildContext context) => _push(context, const KitchensScreen(mode: KitchensMode.events));

  static Future<void> map(BuildContext context) => _push(context, const KitchensMapScreen());

  /// [agreementId]: book with a special delivery fee agreed with the kitchen.
  static Future<void> eventOrder(BuildContext context, {required String vendorId, String? packageId, int? guests, bool pickup = false, String? agreementId}) =>
      _push(context, EventOrderScreen(vendorId: vendorId, packageId: packageId, guests: guests, pickup: pickup, agreementId: agreementId));

  /// Special delivery requests (big events outside the automatic delivery pricing).
  static Future<void> specialDeliveries(BuildContext context) => _push(context, const SpecialDeliveriesScreen());

  static Future<void> specialDelivery(BuildContext context, String requestId) => _push(context, SpecialDeliveryScreen(requestId: requestId));

  static Future<void> messages(BuildContext context) => _push(context, const MessagesScreen());

  static Future<void> chat(BuildContext context, String conversationId) => _push(context, ChatScreen(conversationId: conversationId));

  static Future<void> support(BuildContext context, {String? orderId}) => _push(context, SupportScreen(orderId: orderId));

  /// My Neighbour: messages between people on KitchenLink (the website's /neighbour).
  /// [tab] `posts` with [post] opens that post's comments (a notification about a comment).
  static Future<void> neighbour(BuildContext context, {String? tab, String? post}) async {
    if (!await requireSignIn(context) || !context.mounted) return;
    final session = context.read<CustomerSession>();
    final token = session.token;
    if (token == null || token.isEmpty) return;
    final location = context.read<ClientLocation>();
    await _push(
      context,
      NeighbourScreen(
        api: NeighbourApi.forToken(token, baseUrl: session.client.baseUrl),
        onOpenLink: _neighbourLink,
        phone: session.phone,
        here: location.isLocated ? (lat: location.lat, lng: location.lng) : null,
        onSwitchAccount: openSwitchAccount,
        initialTab: tab,
        focusPost: post ?? '',
      ),
    );
  }

  /// My Neighbour → Nearby services, straight on a tab: the taxi page's "Rent a car"
  /// ([category] `car_rental`) and "List a car" ([tab] `mine`, [mineCars]).
  static Future<void> nearbyServices(BuildContext context, {String? tab, String category = '', bool mineCars = false, String booking = '', String service = '', String vehicle = ''}) async {
    if (!await requireSignIn(context) || !context.mounted) return;
    final session = context.read<CustomerSession>();
    final token = session.token;
    if (token == null || token.isEmpty) return;
    final location = context.read<ClientLocation>();
    await _push(
      context,
      NbServicesScreen(
        api: NeighbourApi.forToken(token, baseUrl: session.client.baseUrl),
        phone: session.phone,
        here: location.isLocated ? (lat: location.lat, lng: location.lng) : null,
        initialTab: tab,
        initialCategory: category,
        mineCars: mineCars,
        initialBooking: booking,
        initialService: service,
        initialVehicle: vehicle,
      ),
    );
  }

  /// The search: the whole site ([service] `all`, the home header) or one service.
  static Future<void> search(BuildContext context, {String service = 'all', String query = ''}) =>
      _push(context, SiteSearchScreen(service: service, initialQuery: query));

  /// Opens a website page in the app (notification and search links): true when it
  /// knows the page, false to let the caller fall back.
  static Future<bool> openLink(BuildContext context, String link) async {
    final uri = Uri.tryParse(link);
    if (uri == null || !link.startsWith('/')) return false;
    final parts = uri.pathSegments;
    final q = uri.queryParameters;
    Future<bool> go(Future<void> open) async {
      await open;
      return true;
    }
    if (parts.isEmpty) {
      // The home page is Food; "?service=food" is Food chosen.
      Navigator.of(context).popUntil((route) => route.isFirst);
      if (q['service'] == 'food') ServiceSwitcher.foodChosen.value = true;
      return true;
    }
    if (parts.length >= 2 && parts.first == 'track') return go(order(context, parts[1]));
    if (parts.first == 'track') return go(track(context));
    if (parts.length >= 3 && parts.first == 'vendor' && parts[2] == 'store') return go(store(context, parts[1]));
    if (parts.length >= 3 && parts.first == 'vendor' && parts[2] == 'programmes') return go(programmes(context, parts[1]));
    if (parts.length >= 2 && parts.first == 'vendor') return go(kitchen(context, parts[1], dishId: q['dish']));
    if (parts.first == 'my-programmes') return go(myApplications(context));
    if (parts.first == 'messages') {
      final chat = q['chat'];
      return go(chat == null ? messages(context) : MarketNav.chat(context, chat));
    }
    if (parts.first == 'special-deliveries') {
      return go(parts.length >= 2 ? specialDelivery(context, parts[1]) : specialDeliveries(context));
    }
    // Nearby services, as the website opens them: a booking, My cars, Car rental, one service or car.
    if (parts.length >= 2 && parts.first == 'neighbour' && parts[1] == 'services') {
      return go(nearbyServices(context, tab: q['tab'], category: q['cat'] ?? '', mineCars: q['mine'] == 'cars', booking: q['booking'] ?? '', service: q['service'] ?? '', vehicle: q['vehicle'] ?? ''));
    }
    if (parts.first == 'neighbour') return go(neighbour(context, tab: q['tab'], post: q['post']));
    if (parts.first == 'support') return go(support(context));
    if (parts.first == 'orders') return go(orders(context));
    if (parts.first == 'wishlist') return go(wishlist(context));
    if (parts.first == 'profile') return go(q['tab'] == 'saved' ? wishlist(context) : profile(context));
    if (parts.first == 'groceries') return go(service(context, 'grocery'));
    if (parts.first == 'marketplace') return go(service(context, 'marketplace'));
    if (parts.first == 'taxi') {
      if (parts.length >= 2 && parts[1] == 'drive') return go(taxiDrive(context));
      if (parts.length >= 2 && parts[1] == 'bookings') return go(_push(context, const TaxiScreen(initialTab: 'rides')));
      return go(_push(context, TaxiScreen(initialService: q['service'] ?? '', initialQuery: q['q'] ?? '')));
    }
    if (parts.first == 'vendors') return go(q['view'] == 'map' ? map(context) : kitchens(context));
    if (parts.first == 'host-dashboard') return go(hostDashboard(context));
    if (parts.first == 'advertise') return go(advertise(context, service: q['service'] ?? ''));
    if (parts.first == 'login') {
      await requireSignIn(context);
      return true;
    }
    return false;
  }

  /// A conversation the inbox lists as a link: a kitchen chat, a big event,
  /// a taxi ride or support. A kitchen's own chats live in the kitchen screens.
  static void _neighbourLink(BuildContext context, Map<String, dynamic> item) {
    final url = Uri.tryParse('${item['open_url'] ?? ''}');
    if (url == null || item['workspace'] == 'vendor') {
      showMarketSnack(context, 'Open this from your kitchen.');
      return;
    }
    final segments = url.pathSegments;
    final chat = url.queryParameters['chat'];
    if (url.path == '/support' && chat != null) {
      MarketNav.chat(context, chat);
    } else if (url.path == '/support') {
      MarketNav.support(context);
    } else if (segments.length == 2 && segments.first == 'special-deliveries') {
      MarketNav.specialDelivery(context, segments[1]);
    } else if (segments.isNotEmpty && segments.first == 'taxi') {
      _push(context, TaxiScreen(initialTab: segments.length > 1 && segments[1] == 'drive' ? 'drive' : 'rides'));
    } else {
      showMarketSnack(context, 'Open this from the website.');
    }
  }

  /// "Message kitchen": opens (or starts) the chat with this kitchen.
  static Future<void> messageKitchen(BuildContext context, String vendorId) async {
    if (!await requireSignIn(context) || !context.mounted) return;
    try {
      final id = await context.read<CustomerApi>().openChatWith(vendorId);
      if (context.mounted && id.isNotEmpty) await chat(context, id);
    } catch (error) {
      if (context.mounted) showMarketSnack(context, error.toString());
    }
  }
}
