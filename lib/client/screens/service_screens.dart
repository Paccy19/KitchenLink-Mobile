import '../../i18n/language.dart';
import 'package:flutter/material.dart' hide Text;
import '../../i18n/kl_text.dart';
import 'dart:async';

import 'package:provider/provider.dart';

import '../../api/api_client.dart' show Json;
import '../../ui/vendor_types.dart';

import '../client_theme.dart';
import '../customer_api.dart';
import '../location.dart';
import '../market_models.dart' show rwf;
import '../market_nav.dart';
import '../widgets/cards.dart';
import '../widgets/hero_adverts.dart';
import '../widgets/service_scene.dart';
import '../../root/role_switcher.dart' show AppRole, JoinIntent, RoleSwitcher;

/// KitchenLink's three services (the website's ServiceSwitcher, GroceriesPage
/// and TaxiPage): Food is the home screen, Groceries lists the grocery shops
/// (each opens on its store, into the grocery basket), Taxi says plainly that
/// it is not open yet.

String _s(Object? v, [String fallback = '']) => v == null || '$v'.isEmpty ? fallback : '$v';
num _n(Object? v) => v is num ? v : num.tryParse('$v') ?? 0;

const _services = [
  (code: 'food', label: 'Food', icon: Icons.restaurant_rounded),
  (code: 'grocery', label: 'Groceries', icon: Icons.shopping_basket_outlined),
  (code: 'taxi', label: 'Taxi', icon: Icons.local_taxi_outlined),
  (code: 'marketplace', label: 'Marketplace', icon: Icons.storefront_outlined),
];

/// Food, Groceries, Taxi, Marketplace (two by two on a phone, one row on a
/// wide screen, like the website), each with a small drawn scene of what it does
/// ([ServiceScene], the website's ServiceScene). [active] is the service on screen.
///
/// Once a service is chosen (its own screen, or Food tapped on the home
/// screen) only its tile stays, beside "All services", which goes back to the
/// home screen with every service (so does the back button there).
// What each service offers, shown in its tile once it is chosen (the tile is then wide), like the website.
const _highlights = {
  'food': [(Icons.restaurant_menu_rounded, 'Cooked to order'), (Icons.delivery_dining_rounded, 'Delivery or pickup'), (Icons.celebration_outlined, 'Big events too'), (Icons.credit_card_rounded, 'Pay in the app')],
  'grocery': [(Icons.eco_outlined, 'Fresh every day'), (Icons.scale_outlined, 'By kg, litre or piece'), (Icons.local_shipping_outlined, 'Delivered or picked up'), (Icons.credit_card_rounded, 'Pay in the app')],
  'taxi': [(Icons.local_taxi_outlined, 'Taxi'), (Icons.route_outlined, 'Shared rides'), (Icons.local_shipping_outlined, 'Move in/out'), (Icons.key_outlined, 'Rent a car')],
  'marketplace': [(Icons.storefront_outlined, 'Shops and kitchen stores'), (Icons.inventory_2_outlined, 'Clothes, phones, home'), (Icons.shopping_cart_outlined, 'One cart'), (Icons.auto_awesome_outlined, 'New every week')],
};

class ServiceSwitcher extends StatelessWidget {
  const ServiceSwitcher({super.key, this.active = 'food', this.soon = false});
  final String active;

  /// The chosen service is not open yet (Taxi): its tile says "Coming soon".
  final bool soon;

  /// Food was tapped on the home screen (Food is the home screen itself).
  static final foodChosen = ValueNotifier<bool>(false);

  /// The tile just tapped on the home screen: the others fade away, then its screen opens.
  static final picking = ValueNotifier<String?>(null);

  Future<void> _open(BuildContext context, String code) async {
    if (code == active) {
      if (code == 'food') foodChosen.value = true;
      return;
    }
    if (code == 'food') {
      // Food is the home screen: go back to it.
      Navigator.of(context).popUntil((route) => route.isFirst);
    } else if (active == 'food') {
      if (picking.value != null) return;
      picking.value = code;
      if (!MediaQuery.of(context).disableAnimations) await Future<void>.delayed(const Duration(milliseconds: 280));
      if (!context.mounted) {
        picking.value = null;
        return;
      }
      final opened = MarketNav.service(context, code);
      // The new screen covers the row now; back on the home screen every tile shows again.
      await Future<void>.delayed(const Duration(milliseconds: 400));
      picking.value = null;
      await opened;
    } else {
      MarketNav.service(context, code, replace: true);
    }
  }

  void _all(BuildContext context) {
    foodChosen.value = false;
    if (active != 'food') Navigator.of(context).popUntil((route) => route.isFirst);
  }

  Widget _allButton(BuildContext context) => Semantics(
        button: true,
        label: tr('All services'),
        excludeSemantics: true,
        child: Material(
          key: const Key('all-services'),
          color: K.surface,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: K.brown200)),
          child: InkWell(
            onTap: () => _all(context),
            child: SizedBox(
              width: 92,
              height: 84,
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.arrow_back_rounded, size: 16, color: K.brown600),
                  Icon(Icons.grid_view_rounded, size: 20, color: K.brown600),
                ]),
                const SizedBox(height: 4),
                Text('All services', textAlign: TextAlign.center, style: kText(12, weight: FontWeight.w900, color: K.gray900)),
              ]),
            ),
          ),
        ),
      );

  Widget _row(BuildContext context, List<({String code, IconData icon, String label})> services) => Row(
        children: [
          for (final (i, s) in services.indexed) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: _leaving(
                s.code,
                Semantics(
                button: true,
                selected: s.code == active,
                label: tr(s.label),
                excludeSemantics: true,
                child: Material(
                  color: s.code == active ? K.strong : ServiceScene.tint(s.code, Theme.of(context).brightness),
                  borderRadius: BorderRadius.circular(18),
                  clipBehavior: Clip.antiAlias,
                  elevation: s.code == active ? 3 : 0,
                  shadowColor: K.strong.withValues(alpha: 0.4),
                  child: InkWell(
                    onTap: () => _open(context, s.code),
                    child: SizedBox(
                      height: services.length == _services.length ? 96 : 84,
                      child: Stack(children: [
                        Positioned.fill(child: ServiceScene(code: s.code, selected: s.code == active)),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 10, 8, 0),
                          child: Text(
                            s.label,
                            style: kText(14, weight: FontWeight.w900, color: s.code == active ? K.onStrong : K.gray900),
                          ),
                        ),
                        // Chosen (the tile alone and wide): what the service offers.
                        if (services.length == 1)
                          Positioned(
                            key: const Key('service-highlights'),
                            left: 12,
                            right: 86,
                            bottom: 12,
                            child: ClipRect(
                              child: SizedBox(
                                height: 24,
                                child: Wrap(spacing: 6, runSpacing: 6, children: [
                                  for (final (icon, text) in _highlights[s.code] ?? const <(IconData, String)>[])
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: K.onStrong.withValues(alpha: 0.12),
                                        border: Border.all(color: K.onStrong.withValues(alpha: 0.18)),
                                        borderRadius: BorderRadius.circular(99),
                                      ),
                                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                                        Icon(icon, size: 12, color: const Color(0xFFF7A23B)),
                                        const SizedBox(width: 4),
                                        Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: kText(10.5, weight: FontWeight.w800, color: K.onStrong))),
                                      ]),
                                    ),
                                ]),
                              ),
                            ),
                          ),
                        if (soon && s.code == active)
                          Positioned(
                            top: 8,
                            right: 8,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(color: const Color(0xFFF28C18), borderRadius: BorderRadius.circular(99)),
                              child: Text('Coming soon', style: kText(10, weight: FontWeight.w900, color: Colors.white)),
                            ),
                          ),
                      ]),
                    ),
                  ),
                ),
              ),
              ),
            ),
          ],
        ],
      );

  // On the home screen, the tiles not tapped fade and shrink away ([picking]).
  Widget _leaving(String code, Widget tile) => ValueListenableBuilder<String?>(
        valueListenable: picking,
        builder: (context, picked, child) {
          final gone = active == 'food' && picked != null && picked != code;
          return AnimatedOpacity(
            opacity: gone ? 0 : 1,
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOut,
            child: AnimatedScale(scale: gone ? 0.9 : 1, duration: const Duration(milliseconds: 240), curve: Curves.easeOut, child: child),
          );
        },
        child: tile,
      );

  Widget _chosen(BuildContext context) => Row(children: [
        _allButton(context),
        const SizedBox(width: 8),
        Expanded(child: _row(context, _services.where((s) => s.code == active).toList())),
      ]);

  Widget _every(BuildContext context) => LayoutBuilder(
        builder: (context, box) => box.maxWidth >= 640
            ? _row(context, _services)
            : Column(children: [
                _row(context, _services.sublist(0, 2)),
                const SizedBox(height: 8),
                _row(context, _services.sublist(2)),
              ]),
      );

  @override
  Widget build(BuildContext context) {
    if (active != 'food') return _chosen(context);
    return ValueListenableBuilder<bool>(
      valueListenable: foodChosen,
      builder: (context, chosen, _) => PopScope(
        // Back on the home screen first shows every service again.
        canPop: !chosen,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) foodChosen.value = false;
        },
        child: AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: chosen ? _chosen(context) : _every(context),
        ),
      ),
    );
  }
}

/// GROCERIES: the grocery shops, nearest first when the location is known.
class GroceriesScreen extends StatefulWidget {
  const GroceriesScreen({super.key});

  @override
  State<GroceriesScreen> createState() => _GroceriesScreenState();
}

class _GroceriesScreenState extends State<GroceriesScreen> {
  List<Json>? _shops;
  Object? _error;
  String _search = '';
  // Products of every shop matching the search (GET /grocery/products), once typing pauses.
  List<Json> _products = const [];
  Timer? _debounce;
  final _shopsKey = GlobalKey();

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _searchChanged(String value) {
    setState(() => _search = value);
    _debounce?.cancel();
    final q = value.trim();
    if (q.length < 2) {
      setState(() => _products = const []);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      try {
        final found = await context.read<CustomerApi>().groceryProducts(q, limit: 12);
        if (mounted && _search.trim() == q) setState(() => _products = found);
      } catch (_) {
        // The shop list below still works.
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final page = await context.read<CustomerApi>().vendorsPage(context.read<ClientLocation>(), service: 'grocery', limit: 50);
      final list = page['vendors'];
      if (!mounted) return;
      setState(() => _shops = list is List ? list.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList() : []);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _search.trim().toLowerCase();
    final shown = (_shops ?? const <Json>[])
        .where((s) => q.isEmpty || [s['name'], s['neighborhood'], s['vendor_type_label']].any((v) => _s(v).toLowerCase().contains(q)))
        .toList();
    return Scaffold(
      backgroundColor: K.page,
      appBar: AppBar(title: const Text('Groceries')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
          const ServiceSwitcher(active: 'grocery'),
          const SizedBox(height: 14),
          TextField(
            decoration: InputDecoration(hintText: trn('Search products or shops: rice, milk, tomatoes…'), prefixIcon: const Icon(Icons.search_rounded)),
            onChanged: _searchChanged,
          ),
          const SizedBox(height: 10),
          HeroActions(actions: [
            (icon: Icons.place_outlined, label: 'Shops near you', main: true, onTap: () {
              final shops = _shopsKey.currentContext;
              if (shops != null) Scrollable.ensureVisible(shops, duration: const Duration(milliseconds: 400), curve: Curves.easeOutCubic);
            }),
            (icon: Icons.shopping_basket_outlined, label: 'My grocery basket', main: false, onTap: () => MarketNav.cart(context)),
            (icon: Icons.storefront_outlined, label: 'Sell your groceries', main: false, onTap: () {
              JoinIntent.signUp(AppRole.vendor);
              RoleSwitcher.maybeOf(context)?.open(AppRole.vendor);
            }),
          ]),
          const SizedBox(height: 14),
          // The service's adverts, under its search (the website's hero).
          if (_search.trim().isEmpty) ...[
            const HeroAdverts(service: 'grocery'),
            const SizedBox(height: 16),
          ],
          if (_products.isNotEmpty) ...[
            Text('Products · cheapest per kg, litre or piece first', style: kText(13, weight: FontWeight.w800, color: K.stone500)),
            const SizedBox(height: 8),
            for (final p in _products) _ProductTile(product: p),
            const SizedBox(height: 12),
            Text('Shops', style: kText(13, weight: FontWeight.w800, color: K.stone500)),
            const SizedBox(height: 8),
          ],
          SizedBox(key: _shopsKey, height: 0),
          if (_error != null && _shops == null)
            EmptyCard(icon: Icons.wifi_off_rounded, title: 'Grocery shops could not load', message: '$_error', actionLabel: 'Try again', onAction: _load)
          else if (_shops == null)
            const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
          else if (shown.isEmpty && _products.isNotEmpty)
            const SizedBox.shrink()
          else if (shown.isEmpty)
            EmptyCard(
              icon: Icons.shopping_basket_outlined,
              title: q.isEmpty ? 'No grocery shops yet' : 'No shop matches your search',
              message: q.isEmpty ? 'Grocery shops are joining KitchenLink. Check back soon, or order food in the meantime.' : 'Try another name or area.',
            )
          else
            for (final shop in shown) _ShopTile(shop: shop),
        ]),
      ),
    );
  }
}

/// One product found across shops: price per step, its shop; opens the shop at it.
class _ProductTile extends StatelessWidget {
  const _ProductTile({required this.product});
  final Json product;

  @override
  Widget build(BuildContext context) {
    final p = product;
    final shop = p['shop'] is Map ? (p['shop'] as Map).cast<String, dynamic>() : const <String, dynamic>{};
    final perStep = _s(p['unit'], 'piece') != 'piece' || _n(p['unit_amount']) != 1 ? ' / ${_s(p['step_label'])}' : '';
    final inStock = p['in_stock'] != false;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: K.surface,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => MarketNav.store(context, _s(shop['id']), vendorName: _s(shop['name']), search: _s(p['name'])),
          child: Opacity(
            opacity: inStock ? 1 : 0.55,
            child: Row(children: [
              SizedBox(width: 64, height: 64, child: NetImage(url: context.read<CustomerApi>().media(_s(p['image_url'])), aspect: 1, fallback: Icon(Icons.inventory_2_outlined, color: K.stone300))),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_s(p['name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: kText(14, weight: FontWeight.w800, color: K.gray900)),
                  Text('${_s(shop['name'])}${shop['is_open'] == false ? ' · closed' : ''}${inStock ? '' : ' · sold out'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: kText(11, color: K.stone500)),
                  Text('${rwf(_n(p['price_rwf']))}$perStep', style: kText(13, weight: FontWeight.w900, color: K.brown700)),
                ]),
              ),
              Icon(Icons.chevron_right_rounded, color: K.stone400),
              const SizedBox(width: 8),
            ]),
          ),
        ),
      ),
    );
  }
}

class _ShopTile extends StatelessWidget {
  const _ShopTile({required this.shop});
  final Json shop;

  @override
  Widget build(BuildContext context) {
    final media = context.read<CustomerApi>().media;
    final open = shop['is_open'] != false;
    final km = _n(shop['distance_km']);
    final banner = media(_s(shop['banner_image_url'], _s(shop['avatar_url'])));
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: K.surface,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => MarketNav.store(context, _s(shop['id']), vendorName: _s(shop['name'])),
          child: Row(children: [
            SizedBox(
              width: 96,
              height: 96,
              child: NetImage(url: banner, aspect: 1, fallback: Icon(Icons.shopping_basket_outlined, size: 30, color: K.stone300)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_s(shop['name'], 'Grocery shop'), style: kText(15, weight: FontWeight.w800, color: K.gray900), maxLines: 1, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 2),
                  Text(vendorTypeOf(shop['vendor_type']).label, style: kText(12, color: K.stone500)),
                  const SizedBox(height: 6),
                  Text(
                    [open ? 'Open' : 'Closed', if (_s(shop['neighborhood']).isNotEmpty) _s(shop['neighborhood']), if (km > 0) '${km.toStringAsFixed(1)} km'].join(' · '),
                    style: kText(12, weight: FontWeight.w600, color: open ? K.brown700 : K.stone500),
                  ),
                ]),
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: K.stone400),
            const SizedBox(width: 8),
          ]),
        ),
      ),
    );
  }
}
