import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:provider/provider.dart';
import 'package:provider/single_child_widget.dart';

import '../api/api_client.dart';
import '../core/config/app_config.dart';
import 'client_theme.dart';
import 'customer_api.dart';
import 'table_api.dart';
import 'table_link.dart';
import 'screens/table_menu_screen.dart';
import 'screens/taxi_shared_screen.dart';
import 'taxi_api.dart';
import 'customer_session.dart';
import 'location.dart';
import 'market_state.dart';
import 'screens/home_screen.dart';
import 'widgets/home_bars.dart';

/// The public marketplace (customers), as one role of the app. Everyone
/// starts here, like on the website.
Widget buildMarketApp() {
  // One connection for the session and every customer request, so the
  // sign-in token goes with the basket, orders, chats… (the address saved on
  // a sign-in screen, else the build default: the same one every role uses).
  return MultiProvider(providers: marketProviders(ApiClient(baseUrl: AppConfig.current.apiBaseUrl)), child: const KitchenLinkMarketApp());
}

/// The customer's state, all on one [ApiClient].
List<SingleChildWidget> marketProviders(ApiClient client) => [
      ChangeNotifierProvider(create: (_) => MarketTheme()..restore((key) => const FlutterSecureStorage().read(key: key))),
      ChangeNotifierProvider(create: (_) => CustomerSession(client)..restore()),
      // Requests always go through the session's own connection, so they
      // carry its sign-in token (checkout, basket, orders, chats…).
      Provider(create: (c) => CustomerApi(c.read<CustomerSession>().client)),
      // TAXI: the same connection and sign-in (a driver is a customer account).
      Provider(create: (c) => TaxiApi(c.read<CustomerSession>().client)),
      // Paying at a restaurant table (your seat, or a friend's with their code).
      Provider(create: (c) => TableApi(c.read<CustomerSession>().client)),
      ChangeNotifierProvider(create: (_) => ClientLocation()..restore()),
      // A signed-in customer's fresh GPS fix goes to the server, like the website.
      Provider<LocationReporter>(
        lazy: false,
        create: (c) {
          final session = c.read<CustomerSession>();
          final reporter = LocationReporter(c.read<ClientLocation>(), () => session.isSignedIn, c.read<CustomerApi>().reportLocation);
          session.addListener(reporter.check);
          return reporter;
        },
        dispose: (c, reporter) => reporter.dispose(),
      ),
      ChangeNotifierProvider(create: (_) => RecentSearches()..restore()),
      ChangeNotifierProvider(create: (c) => Cart(c.read<CustomerApi>(), c.read<CustomerSession>(), c.read<ClientLocation>())..restore()),
      ChangeNotifierProvider(create: (c) => Wishlist(c.read<CustomerApi>(), c.read<CustomerSession>())..restore()),
      ChangeNotifierProvider(create: (c) => Orders(c.read<CustomerApi>(), c.read<CustomerSession>())),
      ChangeNotifierProvider(create: (c) => Notifications(c.read<CustomerApi>(), c.read<CustomerSession>())),
    ];

class KitchenLinkMarketApp extends StatelessWidget {
  const KitchenLinkMarketApp({super.key});

  @override
  Widget build(BuildContext context) {
    final dark = context.watch<MarketTheme>().isDark;
    return _PaletteScope(
      dark: dark,
      child: MaterialApp(
        title: 'KitchenLink',
        debugShowCheckedModeBanner: false,
        navigatorKey: _marketNavigator,
        theme: buildClientTheme(dark: dark),
        home: const _TableLinkOpener(child: HomeScreen()),
      ),
    );
  }
}

final _marketNavigator = GlobalKey<NavigatorState>();

/// Opens a table's menu (`/menu/<token>`) or a shared ride
/// (`/taxi/shared/<token>`) when its link was opened from outside the app
/// ([TableLinks]), now or while the marketplace is showing.
class _TableLinkOpener extends StatefulWidget {
  const _TableLinkOpener({required this.child});
  final Widget child;

  @override
  State<_TableLinkOpener> createState() => _TableLinkOpenerState();
}

class _TableLinkOpenerState extends State<_TableLinkOpener> {
  @override
  void initState() {
    super.initState();
    TableLinks.pending.addListener(_open);
    TableLinks.pendingRide.addListener(_open);
    WidgetsBinding.instance.addPostFrameCallback((_) => _open());
  }

  @override
  void dispose() {
    TableLinks.pending.removeListener(_open);
    TableLinks.pendingRide.removeListener(_open);
    super.dispose();
  }

  void _open() {
    final navigator = _marketNavigator.currentState;
    if (navigator == null || !mounted) return;
    final ride = TableLinks.pendingRide.value;
    if (ride != null) {
      TableLinks.pendingRide.value = null;
      navigator.push(MaterialPageRoute(builder: (_) => TaxiSharedScreen(token: ride)));
    }
    final token = TableLinks.pending.value;
    if (token != null) {
      TableLinks.pending.value = null;
      navigator.push(MaterialPageRoute(builder: (_) => TableMenuScreen(token: token)));
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The palette ([K]) is read while building, and many widgets are `const`,
/// so a theme switch marks every screen (and open sheet) to build again,
/// keeping where the customer is.
class _PaletteScope extends StatefulWidget {
  const _PaletteScope({required this.dark, required this.child});

  final bool dark;
  final Widget child;

  @override
  State<_PaletteScope> createState() => _PaletteScopeState();
}

class _PaletteScopeState extends State<_PaletteScope> {
  @override
  void didUpdateWidget(_PaletteScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.dark == widget.dark) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      void rebuild(Element element) {
        element.markNeedsBuild();
        element.visitChildren(rebuild);
      }

      (context as Element).visitChildren(rebuild);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
