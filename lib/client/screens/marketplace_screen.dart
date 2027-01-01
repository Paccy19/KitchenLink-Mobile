import '../../i18n/language.dart';
import 'package:flutter/material.dart' hide Text;
import '../../i18n/kl_text.dart';
import 'dart:async';

import 'package:provider/provider.dart';

import '../../api/api_client.dart' show Json;

import '../client_theme.dart';
import '../customer_api.dart';
import '../market_models.dart';
import '../market_nav.dart';
import '../market_state.dart';
import '../models.dart' show formatRwf;
import '../widgets/cards.dart';
import '../widgets/hero_adverts.dart';
import '../widgets/market_ui.dart';
import 'module_screens.dart' show showProductSheet;
import 'service_screens.dart' show ServiceSwitcher;

/// MARKETPLACE (the website's MarketplacePage): the products of every
/// Marketplace shop and kitchen store in one place (GET /marketplace/products),
/// browsed by the global categories, with the open category's filters and a
/// sort. A product opens its sheet (options, what to type in, specifications);
/// a shop's products go in the shop basket, a kitchen store's in the food one.

Json _map(Object? v) => v is Map ? v.cast<String, dynamic>() : <String, dynamic>{};
List<Json> _list(Object? v) => v is List ? v.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList() : <Json>[];
String _s(Object? v, [String fallback = '']) => v == null || '$v'.isEmpty ? fallback : '$v';
int _i(Object? v) => v is num ? v.round() : int.tryParse('$v') ?? 0;

const _perPage = 24;
const _sorts = [('', 'Featured'), ('popular', 'Most bought'), ('rating', 'Best rated'), ('newest', 'Newest')];

String _priceText(Json p) {
  final r = _map(p['price_range']);
  if (r.isNotEmpty && _i(r['from']) != _i(r['to'])) return '${formatRwf(_i(r['from']))} – ${formatRwf(_i(r['to']))}';
  return formatRwf(_i(p['price_rwf'] ?? r['from']));
}

/// The seller as the basket knows it: a shop's products go in the shop basket.
KitchenRef _seller(Json kitchen) =>
    KitchenRef(id: _s(kitchen['id']), name: _s(kitchen['name']), typeCode: _s(kitchen['service']) == 'grocery' ? 'other_shop' : 'other');

class MarketplaceScreen extends StatefulWidget {
  const MarketplaceScreen({super.key});

  @override
  State<MarketplaceScreen> createState() => _MarketplaceScreenState();
}

class _MarketplaceScreenState extends State<MarketplaceScreen> {
  final _productsKey = GlobalKey();
  List<Json> _roots = const [];
  String _category = '';
  String _sort = '';
  // filter_<slug>, filter_<slug>_min / _max: what the server filters by.
  Map<String, String> _filters = {};
  String _term = '';
  Timer? _debounce;
  final List<Json> _products = [];
  List<Json> _facets = const [];
  int _page = 0;
  int _total = 0;
  bool _loading = false;
  Object? _error;
  // Each reload gets a number; a slower, older answer is ignored.
  int _request = 0;

  @override
  void initState() {
    super.initState();
    context.read<CustomerApi>().marketCategories().then((roots) {
      if (mounted) setState(() => _roots = roots);
    }).catchError((_) {});
    _reload();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _reload() => _fetch(first: true);

  Future<void> _fetch({bool first = false}) async {
    final ticket = ++_request;
    setState(() {
      _loading = true;
      if (first) _error = null;
    });
    final page = first ? 1 : _page + 1;
    try {
      final data = await context.read<CustomerApi>().marketplaceProducts({
        if (_term.length >= 2) 'q': _term,
        'page': page,
        'limit': _perPage,
        if (_category.isNotEmpty) 'market_category': _category,
        if (_sort.isNotEmpty) 'sort': _sort,
        ..._filters,
      });
      if (!mounted || ticket != _request) return;
      final meta = _map(data['meta']);
      setState(() {
        if (first) {
          _products.clear();
          _facets = _list(data['filters']);
        }
        _products.addAll(_list(data['products']));
        _page = _i(meta['page']) == 0 ? page : _i(meta['page']);
        _total = _i(meta['total']);
        _loading = false;
      });
    } catch (e) {
      if (mounted && ticket == _request) {
        setState(() {
          _error = e;
          _loading = false;
        });
      }
    }
  }

  void _searchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      final next = value.trim();
      if (next == _term || (next.length < 2 && _term.length < 2)) return;
      _term = next;
      _reload();
    });
  }

  void _pickCategory(String slug) {
    _category = slug;
    _filters = {};
    _reload();
  }

  /// The path from a top category down to [slug].
  List<Json> _trail(List<Json> nodes, String slug, [List<Json> above = const []]) {
    for (final n in nodes) {
      if (_s(n['slug']) == slug) return [...above, n];
      final found = _trail(_list(n['children']), slug, [...above, n]);
      if (found.isNotEmpty) return found;
    }
    return const [];
  }

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<Cart>();
    final trail = _category.isEmpty ? const <Json>[] : _trail(_roots, _category);
    final current = trail.isEmpty ? null : trail.last;
    final more = _page * _perPage < _total;
    return Scaffold(
      backgroundColor: K.page,
      appBar: AppBar(
        title: const Text('Marketplace'),
        actions: [
          if (cart.itemCount > 0)
            TextButton.icon(onPressed: () => MarketNav.cart(context), icon: const Icon(Icons.shopping_basket_outlined), label: Text('Basket (${cart.itemCount})')),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _reload,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
          const ServiceSwitcher(active: 'marketplace'),
          const SizedBox(height: 14),
          TextField(
            decoration: InputDecoration(hintText: trn('Coffee, honey, a cake…'), prefixIcon: const Icon(Icons.search_rounded)),
            textInputAction: TextInputAction.search,
            onChanged: _searchChanged,
            onSubmitted: (v) {
              _debounce?.cancel();
              _term = v.trim();
              _reload();
            },
          ),
          const SizedBox(height: 10),
          HeroActions(actions: [
            (icon: Icons.storefront_outlined, label: 'See the products', main: true, onTap: () {
              final products = _productsKey.currentContext;
              if (products != null) Scrollable.ensureVisible(products, duration: const Duration(milliseconds: 400), curve: Curves.easeOutCubic);
            }),
            (icon: Icons.shopping_cart_outlined, label: cart.itemCount > 0 ? 'My cart (${cart.itemCount})' : 'My cart', main: false, onTap: () => MarketNav.cart(context)),
          ]),
          const SizedBox(height: 14),
          // The service's adverts, under its search (the website's hero).
          if (_term.isEmpty) ...[
            const HeroAdverts(service: 'marketplace'),
            const SizedBox(height: 14),
          ],
          SizedBox(key: _productsKey, height: 0),
          _CategoryBar(roots: _roots, trail: trail, onPick: _pickCategory),
          Row(children: [
            Expanded(
              child: Text(
                _term.length >= 2 ? 'Products matching "$_term"' : current != null ? _s(current['name']) : 'From shops and kitchen stores',
                style: kText(16, weight: FontWeight.w900, color: K.gray900),
              ),
            ),
            DropdownButton<String>(
              value: _sort,
              underline: const SizedBox.shrink(),
              style: kText(13, weight: FontWeight.w700, color: K.gray900),
              items: [for (final (code, label) in _sorts) DropdownMenuItem(value: code, child: Text(label))],
              onChanged: (v) {
                _sort = v ?? '';
                _reload();
              },
            ),
          ]),
          if (current != null && _facets.isNotEmpty)
            _FilterButton(
              facets: _facets,
              values: _filters,
              onChanged: (next) {
                _filters = next;
                _reload();
              },
            ),
          const SizedBox(height: 8),
          if (_error != null && _products.isEmpty)
            EmptyCard(icon: Icons.wifi_off_rounded, title: 'The marketplace could not load', message: '$_error', actionLabel: 'Try again', onAction: _reload)
          else if (_loading && _products.isEmpty)
            const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
          else if (_products.isEmpty)
            EmptyCard(
              icon: Icons.storefront_outlined,
              title: _term.length >= 2 || _filters.isNotEmpty
                  ? 'Nothing matches your search'
                  : current != null
                      ? 'No products in ${_s(current['name'])} yet'
                      : 'No products yet',
              message: _term.length >= 2 || _filters.isNotEmpty ? 'Try another word or fewer filters.' : 'Shops and kitchens with a store show their products here. Check back soon.',
            )
          else ...[
            LayoutBuilder(
              builder: (context, box) => GridView.count(
                crossAxisCount: box.maxWidth >= 640 ? 4 : 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 0.52,
                children: [for (final p in _products) _ProductCard(product: p)],
              ),
            ),
            if (more)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Center(
                  child: FilledButton(onPressed: _loading ? null : () => _fetch(), child: Text(_loading ? 'Loading…' : 'More products')),
                ),
              ),
          ],
        ]),
      ),
    );
  }
}

/// The global categories: the top level, the open path, then the open category's subcategories.
class _CategoryBar extends StatelessWidget {
  const _CategoryBar({required this.roots, required this.trail, required this.onPick});
  final List<Json> roots;
  final List<Json> trail;
  final ValueChanged<String> onPick;

  Widget _chip(String label, int count, bool active, VoidCallback onTap, {bool small = false}) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          // The count is its own text, so the name is still found in the Kinyarwanda dictionary.
          label: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(label, style: kText(small ? 12 : 13, weight: FontWeight.w700, color: active ? K.onStrong : K.stone600)),
            if (count > 0) Text('  $count', style: kText(small ? 11 : 12, weight: FontWeight.w600, color: (active ? K.onStrong : K.stone600).withValues(alpha: 0.6))),
          ]),
          selected: active,
          showCheckmark: false,
          selectedColor: K.strong,
          onSelected: (_) => onTap(),
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (roots.isEmpty) return const SizedBox.shrink();
    final current = trail.isEmpty ? null : trail.last;
    final children = current != null && _list(current['children']).isNotEmpty
        ? _list(current['children'])
        : trail.length > 1
            ? _list(trail[trail.length - 2]['children'])
            : const <Json>[];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          height: 44,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            _chip('All', 0, current == null, () => onPick('')),
            for (final c in roots) _chip(_s(c['name']), _i(c['product_count']), trail.isNotEmpty && _s(trail.first['id']) == _s(c['id']), () => onPick(_s(c['slug']))),
          ]),
        ),
        if (trail.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
              for (final (i, c) in trail.indexed) ...[
                if (i > 0) Text('  ›  ', style: kText(12, color: K.stone400)),
                InkWell(
                  onTap: () => onPick(_s(c['slug'])),
                  child: Text(
                    _s(c['name']),
                    style: kText(12, weight: FontWeight.w800, color: i == trail.length - 1 ? K.gray900 : K.stone500)
                        .copyWith(decoration: i == trail.length - 1 ? null : TextDecoration.underline),
                  ),
                ),
              ],
            ]),
          ),
        if (children.isNotEmpty)
          SizedBox(
            height: 40,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final c in children) _chip(_s(c['name']), _i(c['product_count']), current != null && _s(current['id']) == _s(c['id']), () => onPick(_s(c['slug'])), small: true),
            ]),
          ),
      ]),
    );
  }
}

/// "Filters (n)": the open category's filters from the server, with how many products have each value.
class _FilterButton extends StatelessWidget {
  const _FilterButton({required this.facets, required this.values, required this.onChanged});
  final List<Json> facets;
  final Map<String, String> values;
  final ValueChanged<Map<String, String>> onChanged;

  static const _listTypes = ['select', 'multi_select', 'color', 'text'];
  static const _rangeTypes = ['number', 'decimal', 'measurement'];

  bool get _any => facets.any((f) =>
      (_listTypes.contains(_s(f['type'])) && _list(f['options']).any((o) => _i(o['count']) > 0)) ||
      _rangeTypes.contains(_s(f['type'])) ||
      _s(f['type']) == 'boolean');

  @override
  Widget build(BuildContext context) {
    if (!_any) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        OutlinedButton.icon(
          onPressed: () async {
            final next = await showModalBottomSheet<Map<String, String>>(
              context: context,
              isScrollControlled: true,
              useSafeArea: true,
              builder: (_) => _FilterSheet(facets: facets, values: values),
            );
            if (next != null) onChanged(next);
          },
          icon: const Icon(Icons.tune_rounded, size: 18),
          label: Text(values.isEmpty ? 'Filters' : 'Filters (${values.length})'),
        ),
        if (values.isNotEmpty) TextButton.icon(onPressed: () => onChanged({}), icon: const Icon(Icons.close, size: 16), label: const Text('Clear filters')),
      ]),
    );
  }
}

class _FilterSheet extends StatefulWidget {
  const _FilterSheet({required this.facets, required this.values});
  final List<Json> facets;
  final Map<String, String> values;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late final Map<String, String> _v = {...widget.values};
  final Map<String, TextEditingController> _ranges = {};

  TextEditingController _range(String key) => _ranges.putIfAbsent(key, () => TextEditingController(text: _v[key] ?? ''));

  @override
  void dispose() {
    for (final c in _ranges.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _toggle(String slug, String value) {
    final key = 'filter_$slug';
    final picked = (_v[key] ?? '').split(',').where((s) => s.isNotEmpty).toList();
    picked.contains(value) ? picked.remove(value) : picked.add(value);
    setState(() => picked.isEmpty ? _v.remove(key) : _v[key] = picked.join(','));
  }

  Map<String, String> _result() {
    final out = {..._v};
    _ranges.forEach((key, c) {
      final text = c.text.trim();
      if (text.isEmpty || num.tryParse(text) == null) {
        out.remove(key);
      } else {
        out[key] = text;
      }
    });
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final lists = widget.facets.where((f) => _FilterButton._listTypes.contains(_s(f['type'])) && _list(f['options']).any((o) => _i(o['count']) > 0));
    final ranges = widget.facets.where((f) => _FilterButton._rangeTypes.contains(_s(f['type'])));
    final yesNo = widget.facets.where((f) => _s(f['type']) == 'boolean');
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text('Filters', style: kText(18, weight: FontWeight.w900))),
            IconButton(tooltip: trn('Close'), onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
          ]),
          for (final f in lists) ...[
            const SizedBox(height: 10),
            Text(_s(f['name']), style: kText(12, weight: FontWeight.w700, color: K.stone500)),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final o in _list(f['options']).where((o) => _i(o['count']) > 0))
                FilterChip(
                  label: Row(mainAxisSize: MainAxisSize.min, children: [Text(_s(o['value'])), Text('  ${_i(o['count'])}', style: kText(12, color: K.stone500))]),
                  selected: (_v['filter_${_s(f['slug'])}'] ?? '').split(',').contains(_s(o['value'])),
                  onSelected: (_) => _toggle(_s(f['slug']), _s(o['value'])),
                ),
            ]),
          ],
          for (final f in ranges) ...[
            const SizedBox(height: 10),
            Text('${_s(f['name'])}${f['units'] is List && (f['units'] as List).isNotEmpty ? ' (${(f['units'] as List).first})' : ''}',
                style: kText(12, weight: FontWeight.w700, color: K.stone500)),
            const SizedBox(height: 6),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _range('filter_${_s(f['slug'])}_min'),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: trn('From')),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _range('filter_${_s(f['slug'])}_max'),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: trn('To')),
                ),
              ),
            ]),
          ],
          for (final f in yesNo)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(_s(f['name'])),
              value: _v['filter_${_s(f['slug'])}'] == 'true',
              onChanged: (on) => setState(() => on == true ? _v['filter_${_s(f['slug'])}'] = 'true' : _v.remove('filter_${_s(f['slug'])}')),
            ),
          const SizedBox(height: 16),
          FilledButton(onPressed: () => Navigator.pop(context, _result()), child: const Text('Show products')),
        ]),
      ),
    );
  }
}

class _ProductCard extends StatefulWidget {
  const _ProductCard({required this.product});
  final Json product;

  @override
  State<_ProductCard> createState() => _ProductCardState();
}

class _ProductCardState extends State<_ProductCard> {
  bool _busy = false;

  Json get p => widget.product;
  Json get _kitchen => _map(p['kitchen']);
  bool get _needsChoice => p['has_variants'] == true || (p['customizations'] is List && (p['customizations'] as List).isNotEmpty);

  void _open() => showProductSheet(
        context,
        vendorId: _s(_kitchen['id']),
        vendorName: _s(_kitchen['name']),
        vendorType: _seller(_kitchen).typeCode,
        product: p,
      );

  /// "Add to cart" right on the card; a product with options or something to type in opens its sheet first.
  Future<void> _add() async {
    if (_needsChoice) return _open();
    if (!await MarketNav.requireSignIn(context) || !mounted) return;
    setState(() => _busy = true);
    final seller = _seller(_kitchen);
    final problem = await context.read<Cart>().addProduct(
          productId: _s(p['id']),
          quantity: 1,
          kitchen: seller,
          substitution: seller.service == 'grocery' ? 'similar' : null,
        );
    if (!mounted) return;
    setState(() => _busy = false);
    if (problem != null) {
      showMarketSnack(context, problem);
    } else {
      MarketNav.cart(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = context.read<CustomerApi>().media;
    final soldOut = p['in_stock'] == false;
    return Opacity(
      opacity: soldOut ? 0.6 : 1,
      child: Material(
        color: K.surface,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _open,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Stack(children: [
              NetImage(url: media(_s(p['image_url'])), aspect: 1, fallback: Icon(Icons.inventory_2_outlined, size: 30, color: K.stone300)),
              if (soldOut) const Positioned(left: 8, top: 8, child: Pill('Sold out', background: Colors.white, foreground: K.red500)),
              if (p['on_promotion'] == true) const Positioned(left: 8, bottom: 8, child: Pill('Promotion', background: K.red500, foreground: Colors.white)),
            ]),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_s(p['name']), maxLines: 2, overflow: TextOverflow.ellipsis, style: kText(13, weight: FontWeight.w800, color: K.gray900)),
                  Text('${_s(_kitchen['name'])}${_kitchen['is_open'] == false ? ' · closed' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: kText(11, color: K.stone500)),
                  const Spacer(),
                  // A range ("RWF 150,000 – RWF 180,000") takes two lines on a phone.
                  Text(_priceText(p), maxLines: 2, overflow: TextOverflow.ellipsis, style: kText(13, weight: FontWeight.w900, color: K.brown700)),
                ]),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 8)),
                onPressed: soldOut || _busy ? null : _add,
                icon: const Icon(Icons.shopping_basket_outlined, size: 16),
                label: Text(soldOut ? 'Sold out' : _busy ? 'Adding…' : _needsChoice ? 'Choose' : 'Add to cart', style: kText(12, weight: FontWeight.w800, color: Colors.white)),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
