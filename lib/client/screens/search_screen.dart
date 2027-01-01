import '../../i18n/language.dart';
import 'package:flutter/material.dart' hide Text;
import '../../i18n/kl_text.dart';
import 'dart:async';

import 'package:provider/provider.dart';

import '../../api/api_client.dart' show Json;
import '../client_theme.dart';
import '../customer_api.dart';
import '../customer_session.dart';
import '../location.dart';
import '../market_models.dart' show rwf;
import '../market_nav.dart';
import '../widgets/cards.dart';

/// The search (the website's SiteSearchDialog and ServiceSearch): the whole
/// site from the home screen's header ([service] `all`), or one service only
/// (Taxi's "Search in Taxi"). Results come from `GET /search`, grouped by
/// service, then the app's own pages; each opens with [MarketNav.openLink].
class SiteSearchScreen extends StatefulWidget {
  const SiteSearchScreen({super.key, this.service = 'all', this.initialQuery = ''});
  final String service;
  final String initialQuery;

  @override
  State<SiteSearchScreen> createState() => _SiteSearchScreenState();
}

/// The app's pages, so the search also finds places to go (the website's sitePages.js).
const searchPages = [
  (title: 'Kitchens', subtitle: 'Every kitchen and restaurant', link: '/vendors', service: 'food', words: 'restaurants food eat cafe bakery bar coffee juice'),
  (title: 'Kitchens on the map', subtitle: 'Kitchens near you', link: '/vendors?view=map', service: 'food', words: 'map near nearby'),
  (title: 'Food', subtitle: 'Meals from kitchens, restaurants and home cooks', link: '/?service=food', service: 'food', words: 'meals dishes eat order home cooks'),
  (title: 'Special deliveries', subtitle: 'Big-event delivery you asked for', link: '/special-deliveries', service: 'food', words: 'event catering big events party wedding'),
  (title: 'Groceries', subtitle: 'Grocery shops near you', link: '/groceries', service: 'grocery', words: 'grocery shop supermarket market vegetables fruit milk'),
  (title: 'Marketplace', subtitle: 'Products from shops and kitchen stores', link: '/marketplace', service: 'marketplace', words: 'shop shops products buy electronics clothes phones store'),
  (title: 'Taxi', subtitle: 'A taxi, a shared ride or a vehicle to move your things', link: '/taxi', service: 'taxi', words: 'cab car transport'),
  (title: 'Get a taxi', subtitle: 'A car just for you', link: '/taxi?service=taxi', service: 'taxi', words: 'cab car hire driver'),
  (title: 'Share a ride', subtitle: 'A seat on a ride going your way', link: '/taxi?service=ride', service: 'taxi', words: 'ride seat carpool travel trip'),
  (title: 'Move in or out', subtitle: 'A rifani, pickup or truck for your things', link: '/taxi?service=move', service: 'taxi', words: 'move moving truck pickup rifani furniture house'),
  (title: 'My rides', subtitle: 'Your taxi bookings', link: '/taxi/bookings', service: 'taxi', words: 'bookings trips rides'),
  (title: 'Drive with KitchenLink', subtitle: 'Post rides or drive a taxi', link: '/taxi/drive', service: 'taxi', words: 'driver drive earn work job'),
  (title: 'Rent a car', subtitle: 'Cars for rent near you', link: '/neighbour/services?cat=car_rental', service: 'services', words: 'car rental hire vehicle'),
  (title: 'List a car', subtitle: 'Rent out your car', link: '/neighbour/services?tab=mine&mine=cars', service: 'services', words: 'car rental rent out vehicle owner'),
  (title: 'Nearby services', subtitle: 'Barbers, cleaners, tailors and more', link: '/neighbour/services', service: 'services', words: 'services barber salon hair cleaning tailor repair plumber book'),
  (title: 'My Neighbour', subtitle: 'Chats, posts and people near you', link: '/neighbour', service: 'services', words: 'neighbour neighbor chat messages posts people community'),
  (title: 'My orders', subtitle: 'Your orders and their progress', link: '/orders', service: '', words: 'orders history receipts'),
  (title: 'Track an order', subtitle: 'Where your order is', link: '/track', service: '', words: 'track tracking delivery where'),
  (title: 'My profile', subtitle: 'Your account and settings', link: '/profile', service: '', words: 'account profile settings phone email password'),
  (title: 'Saved', subtitle: 'Kitchens and dishes you saved', link: '/profile?tab=saved', service: '', words: 'saved favourites favorites wishlist hearts'),
  (title: 'Help and support', subtitle: 'Talk to KitchenLink', link: '/support', service: '', words: 'help support contact problem complaint chat'),
  (title: 'My programmes', subtitle: 'Programmes you applied to', link: '/my-programmes', service: '', words: 'programmes programs courses classes training'),
  (title: 'Host dashboard', subtitle: 'Your host codes and earnings', link: '/host-dashboard', service: '', words: 'host partner codes referral earnings'),
];

/// The pages matching every word typed (service `all` or one service).
List<({String title, String subtitle, String link, String service, String words})> matchSearchPages(String q, String service) {
  final words = q.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.join().length < 2) return const [];
  return searchPages
      .where((p) => service == 'all' || p.service == service)
      .where((p) {
        final text = '${p.title} ${p.subtitle} ${p.words}'.toLowerCase();
        return words.every(text.contains);
      })
      .take(6)
      .toList();
}

const _icons = {
  'kitchen': Icons.storefront_outlined,
  'shop': Icons.storefront_outlined,
  'dish': Icons.restaurant_rounded,
  'product': Icons.inventory_2_outlined,
  'ride': Icons.route_outlined,
  'service': Icons.auto_awesome_outlined,
  'car': Icons.directions_car_outlined,
  'page': Icons.explore_outlined,
};

const _serviceLabels = {'food': 'Food', 'grocery': 'Groceries', 'marketplace': 'Marketplace', 'taxi': 'Taxi', 'services': 'Nearby services'};

class _SiteSearchScreenState extends State<SiteSearchScreen> {
  late final _field = TextEditingController(text: widget.initialQuery);
  Timer? _debounce;
  String _term = '';
  Json? _result;
  Object? _error;
  bool _busy = false;
  int _asked = 0;

  @override
  void initState() {
    super.initState();
    if (widget.initialQuery.trim().length >= 2) _search(widget.initialQuery);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _field.dispose();
    super.dispose();
  }

  void _changed(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () => _search(value));
  }

  Future<void> _search(String value) async {
    final q = value.trim();
    setState(() {
      _term = q;
      _error = null;
      if (q.length < 2) _result = null;
    });
    if (q.length < 2) return;
    final ask = ++_asked;
    setState(() => _busy = true);
    try {
      final location = context.read<ClientLocation>();
      final found = await context.read<CustomerApi>().searchSite(
            q,
            service: widget.service,
            lat: location.isLocated ? location.lat : null,
            lng: location.isLocated ? location.lng : null,
          );
      if (mounted && ask == _asked) setState(() => _result = found);
    } catch (e) {
      if (mounted && ask == _asked) setState(() => _error = e);
    } finally {
      if (mounted && ask == _asked) setState(() => _busy = false);
    }
  }

  // The result opens over the search, so back returns to these results.
  Future<void> _open(String link) async {
    FocusScope.of(context).unfocus();
    await MarketNav.openLink(context, link);
  }

  @override
  Widget build(BuildContext context) {
    final one = widget.service != 'all';
    final hint = one ? 'Search in ${_serviceLabels[widget.service] ?? ''}' : 'Search food, groceries, shops, rides, services…';
    return Scaffold(
      backgroundColor: K.page,
      appBar: AppBar(
        titleSpacing: 0,
        title: TextField(
          key: const Key('site-search-field'),
          controller: _field,
          autofocus: true,
          textInputAction: TextInputAction.search,
          onChanged: _changed,
          onSubmitted: _search,
          decoration: InputDecoration(
            hintText: trn(hint),
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            filled: false,
            prefixIcon: Icon(Icons.search_rounded, color: K.brown600),
          ),
        ),
        actions: [
          if (_field.text.isNotEmpty)
            IconButton(
              tooltip: trn('Clear'),
              icon: const Icon(Icons.close_rounded),
              onPressed: () {
                _field.clear();
                _search('');
              },
            ),
        ],
      ),
      body: _body(one),
    );
  }

  Widget _body(bool one) {
    final signedIn = context.watch<CustomerSession>().isSignedIn;
    if (_term.length < 2) {
      return ListView(padding: const EdgeInsets.all(20), children: [
        Text(
          one
              ? 'Type at least 2 letters.'
              : 'Search everything on KitchenLink: dishes, kitchens, groceries, Marketplace products, rides, services and pages.',
          textAlign: TextAlign.center,
          style: kText(14, color: K.stone500),
        ),
      ]);
    }
    final groups = (_result?['groups'] is List ? _result!['groups'] as List : const []).whereType<Map>().toList();
    final pages = matchSearchPages(_term, widget.service);
    final children = <Widget>[
      if (_busy && groups.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
      if (_error != null) Padding(padding: const EdgeInsets.all(16), child: Text('$_error', style: kText(13, color: K.rose600))),
      for (final g in groups) ...[
        _heading(
          '${g['label'] ?? ''}',
          more: !one && (g['total'] is num) && (g['total'] as num) > ((g['items'] as List?)?.length ?? 0)
              ? () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => SiteSearchScreen(service: '${g['key']}', initialQuery: _term)))
              : null,
          label: '${g['label'] ?? ''}',
        ),
        for (final item in (g['items'] as List? ?? const []).whereType<Map>()) _row(item.cast<String, dynamic>()),
      ],
      if (pages.isNotEmpty) ...[
        _heading('Pages'),
        for (final p in pages) _row({'kind': 'page', 'id': p.link, 'title': p.title, 'subtitle': p.subtitle, 'link': p.link}),
      ],
      if (!_busy && _error == null && groups.isEmpty && pages.isEmpty)
        Padding(
          padding: const EdgeInsets.all(24),
          child: Text('Nothing found for “$_term”.', textAlign: TextAlign.center, style: kText(14, color: K.stone500)),
        ),
      if (!signedIn && (widget.service == 'all' || widget.service == 'services'))
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          child: Text('Sign in to search Nearby services and cars for rent too.', textAlign: TextAlign.center, style: kText(12, color: K.stone400)),
        ),
    ];
    return ListView(key: const Key('site-search-results'), padding: const EdgeInsets.fromLTRB(8, 8, 8, 24), children: children);
  }

  Widget _heading(String text, {VoidCallback? more, String label = ''}) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 14, 8, 4),
        child: Row(children: [
          Expanded(child: Text(text.toUpperCase(), style: kText(11, weight: FontWeight.w900, color: K.brown600, spacing: 0.8))),
          if (more != null)
            TextButton(
              onPressed: more,
              child: Text('See all in $label', style: kText(12, weight: FontWeight.w700, color: K.brown750)),
            ),
        ]),
      );

  Widget _row(Json item) {
    final kind = '${item['kind'] ?? 'page'}';
    final image = '${item['image_url'] ?? ''}';
    final label = item['price_label'] != null ? '${item['price_label']}' : (item['price_rwf'] is num ? rwf((item['price_rwf'] as num).round()) : '');
    final icon = Container(
      width: 46,
      height: 46,
      decoration: BoxDecoration(color: K.brown50, borderRadius: BorderRadius.circular(12)),
      child: Icon(_icons[kind] ?? Icons.explore_outlined, color: K.brown600, size: 22),
    );
    return InkWell(
      key: ValueKey('search-result-$kind-${item['id']}'),
      borderRadius: BorderRadius.circular(16),
      onTap: () => _open('${item['link'] ?? ''}'),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(children: [
          image.isEmpty
              ? icon
              : SizedBox(width: 46, height: 46, child: NetImage(url: context.read<CustomerApi>().media(image), aspect: 1, radius: BorderRadius.circular(12), fallback: Icon(_icons[kind], color: K.stone300))),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${item['title'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: kText(14, weight: FontWeight.w700, color: K.gray900)),
              if ('${item['subtitle'] ?? ''}'.isNotEmpty)
                Text('${item['subtitle']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: kText(12, color: K.stone500)),
            ]),
          ),
          if (label.isNotEmpty) Padding(padding: const EdgeInsets.only(left: 8), child: Text(label, style: kText(12, weight: FontWeight.w900, color: K.brown750))),
        ]),
      ),
    );
  }
}

/// A search box that opens [SiteSearchScreen] for one service (Taxi's "Search in Taxi").
class ServiceSearchField extends StatelessWidget {
  const ServiceSearchField({super.key, required this.service, required this.label});
  final String service;
  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: tr(label),
        excludeSemantics: true,
        child: Material(
          key: Key('service-search-$service'),
          color: K.surface,
          shape: StadiumBorder(side: BorderSide(color: K.brown200)),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: () => MarketNav.search(context, service: service),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(children: [
                Icon(Icons.search_rounded, size: 20, color: K.stone400),
                const SizedBox(width: 10),
                Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: kText(14, color: K.stone400))),
              ]),
            ),
          ),
        ),
      );
}
