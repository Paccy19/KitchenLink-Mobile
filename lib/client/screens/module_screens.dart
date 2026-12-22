import '../../i18n/language.dart';
import 'package:flutter/material.dart' hide Text;
import '../../i18n/kl_text.dart';
import 'package:provider/provider.dart';

import '../../api/api_client.dart' show Json;

import '../client_theme.dart';
import '../customer_api.dart';
import '../customer_session.dart';
import '../market_models.dart';
import '../market_nav.dart';
import '../market_state.dart';
import '../models.dart';
import '../widgets/cards.dart';
import '../widgets/market_ui.dart';

/// A kitchen's optional modules for customers: its product store, its
/// programmes (apply), and the customer's own applications. The website's
/// StorefrontPage, ProgrammesPage and MyProgrammesPage.

Json _map(Object? v) => v is Map ? v.cast<String, dynamic>() : <String, dynamic>{};
List<Json> _list(Object? v) => v is List ? v.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList() : <Json>[];
String _s(Object? v, [String fallback = '']) => v == null || '$v'.isEmpty ? fallback : '$v';
int _i(Object? v) => v is num ? v.round() : int.tryParse('$v') ?? 0;
int? _iOrNull(Object? v) => v == null ? null : (v is num ? v.round() : int.tryParse('$v'));
bool _b(Object? v) => v == true || v == 'true';

String _day(String iso) {
  final d = DateTime.tryParse(iso);
  if (d == null) return iso;
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${d.day} ${m[d.month - 1]} ${d.year}';
}

/// On a kitchen's page: links to its store and its programmes, only when the
/// kitchen has those modules on.
class KitchenModuleLinks extends StatefulWidget {
  const KitchenModuleLinks({super.key, required this.vendorId, required this.vendorName});
  final String vendorId;
  final String vendorName;

  @override
  State<KitchenModuleLinks> createState() => _KitchenModuleLinksState();
}

class _KitchenModuleLinksState extends State<KitchenModuleLinks> {
  Json? _modules;

  @override
  void initState() {
    super.initState();
    context.read<CustomerApi>().kitchenModules(widget.vendorId).then((m) {
      if (mounted) setState(() => _modules = m);
    }).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final m = _modules;
    if (m == null || (!_b(m['store']) && !_b(m['programmes']))) return const SizedBox.shrink();
    Widget link(IconData icon, String title, String text, Widget page) => Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Panel(
            padding: EdgeInsets.zero,
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              leading: CircleAvatar(backgroundColor: K.stone100, child: Icon(icon, color: K.brown700)),
              title: Text(title, style: kText(15, weight: w900)),
              subtitle: Text(text, style: kText(12, color: K.stone500)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => page)),
            ),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_b(m['store']))
        link(Icons.shopping_bag_outlined, 'Shop products', 'Beans, equipment, cakes and more from this kitchen.',
            StorefrontScreen(vendorId: widget.vendorId, vendorName: widget.vendorName)),
      if (_b(m['programmes']))
        link(Icons.school_outlined, 'Programmes & classes', 'Training, classes and workshops you can apply for.', ProgrammesScreen(vendorId: widget.vendorId)),
    ]);
  }
}

/// " / 0.5 kg" after a price, for anything not sold by the single piece.
String _perStep(Json p) {
  final amount = p['unit_amount'] == null ? 1 : _n(p['unit_amount']);
  return _s(p['unit'], 'piece') != 'piece' || amount != 1 ? ' / ${_s(p['step_label'])}' : '';
}
num _n(Object? v) => v is num ? v : num.tryParse('$v') ?? 0;

String _priceText(Json p) {
  final r = _map(p['price_range']);
  final from = _i(r['from']);
  final to = _i(r['to']);
  return from == to ? formatRwf(from) : '${formatRwf(from)} – ${formatRwf(to)}';
}

/// A kitchen's product store: browse, search, pick options, add to the basket.
class StorefrontScreen extends StatefulWidget {
  const StorefrontScreen({super.key, required this.vendorId, this.vendorName = '', this.initialSearch = ''});
  final String vendorId;
  final String vendorName;
  /// From a product search on the Groceries screen.
  final String initialSearch;

  @override
  State<StorefrontScreen> createState() => _StorefrontScreenState();
}

class _StorefrontScreenState extends State<StorefrontScreen> {
  late String _search = widget.initialSearch;
  late final _searchField = TextEditingController(text: widget.initialSearch);
  String _category = '';
  Json? _data;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchField.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final data = await context.read<CustomerApi>().storeProducts(widget.vendorId, search: _search, categoryId: _category);
      if (mounted) {
        setState(() {
          _data = data;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<Cart>();
    final media = context.read<CustomerApi>().media;
    final data = _data;
    final name = _s(_map(data?['vendor'])['name'], widget.vendorName);
    final inCart = cart.vendor?.id == widget.vendorId ? cart.itemCount : 0;
    final products = _list(data?['products']);
    final categories = _list(data?['categories']);
    return MarketPage(
      title: name.isEmpty ? 'Store' : name,
      subtitle: 'Store',
      actions: [
        if (inCart > 0)
          TextButton.icon(onPressed: () => MarketNav.cart(context), icon: const Icon(Icons.shopping_basket_outlined), label: Text('Basket ($inCart)')),
      ],
      body: _error != null && data == null
          ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Notice('$_error', tone: NoticeTone.warning)))
          : data == null
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
                    TextField(
                      controller: _searchField,
                      decoration:  InputDecoration(prefixIcon: Icon(Icons.search), hintText: trn('Search products')),
                      textInputAction: TextInputAction.search,
                      onSubmitted: (v) {
                        _search = v.trim();
                        _load();
                      },
                    ),
                    if (categories.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      SizedBox(
                        height: 40,
                        child: ListView(scrollDirection: Axis.horizontal, children: [
                          for (final c in [<String, dynamic>{'id': '', 'name': 'All'}, ...categories])
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: ChoiceChip(
                                label: Text(_s(c['name'])),
                                selected: _category == _s(c['id']),
                                onSelected: (_) {
                                  _category = _s(c['id']);
                                  _load();
                                },
                              ),
                            ),
                        ]),
                      ),
                    ],
                    const SizedBox(height: 12),
                    if (products.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 60),
                        child: Column(children: [
                          Icon(Icons.inventory_2_outlined, size: 48, color: K.stone400),
                          const SizedBox(height: 10),
                          Text('No products here yet', style: kText(16, weight: w900)),
                          Text(_search.isNotEmpty ? 'Try another search.' : 'This store has nothing for sale right now.', style: kText(13, color: K.stone500)),
                        ]),
                      )
                    else
                      GridView.count(
                        crossAxisCount: 2,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 12,
                        // Taller when a card also shows its price per kg / litre.
                        // Taller cards for each extra line under the price (price per kg, the crossed-out regular price).
                        childAspectRatio: 0.66 -
                            (products.any((p) => p['sold_by_measure'] == true && _n(p['unit_amount']) != 1) ? 0.08 : 0) -
                            (products.any((p) => p['on_promotion'] == true && p['has_variants'] != true) ? 0.06 : 0),
                        children: [
                          for (final p in products)
                            InkWell(
                              borderRadius: BorderRadius.circular(20),
                              onTap: () => showProductSheet(context, vendorId: widget.vendorId, vendorName: name, vendorType: _s(_map(data['vendor'])['vendor_type']), product: p),
                              child: Panel(
                                padding: EdgeInsets.zero,
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Stack(children: [
                                    NetImage(url: media(_s(p['image_url'])), aspect: 1, radius: const BorderRadius.vertical(top: Radius.circular(20))),
                                    if (!_b(p['in_stock'] ?? true))
                                      const Positioned(left: 8, top: 8, child: Pill('Sold out', background: Colors.white, foreground: K.red500)),
                                    if (_b(p['is_featured']))
                                      const Positioned(right: 8, top: 8, child: Pill('Featured', background: K.brown900, foreground: Colors.white)),
                                  ]),
                                  Padding(
                                    padding: const EdgeInsets.all(10),
                                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                      Text(_s(p['name']), maxLines: 2, overflow: TextOverflow.ellipsis, style: kText(13, weight: w900)),
                                      Text([_s(p['brand']), _s(p['category_name'])].where((s) => s.isNotEmpty).join(' · '),
                                          maxLines: 1, overflow: TextOverflow.ellipsis, style: kText(11, color: K.stone500)),
                                      const SizedBox(height: 4),
                                      Text('${_priceText(p)}${_perStep(p)}', style: kText(13, weight: w900, color: K.brown700)),
                                      // On promotion: the regular price crossed out.
                                      if (p['on_promotion'] == true && p['has_variants'] != true)
                                        Text(formatRwf(_i(p['regular_price_rwf'])), style: kText(11, color: K.stone400).copyWith(decoration: TextDecoration.lineThrough)),
                                      if (p['sold_by_measure'] == true && _n(p['unit_amount']) != 1)
                                        Text('${formatRwf(_i(p['unit_price_rwf']))} per ${_s(p['unit'])}', style: kText(11, color: K.stone500)),
                                    ]),
                                  ),
                                ]),
                              ),
                            ),
                        ],
                      ),
                  ]),
                ),
    );
  }
}

/// A store product's sheet: options, quantity, add to the basket. Also opened
/// from the Marketplace.
Future<void> showProductSheet(BuildContext context, {required String vendorId, required String vendorName, String vendorType = '', required Json product}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _ProductSheet(vendorId: vendorId, vendorName: vendorName, vendorType: vendorType, product: product),
    );

class _ProductSheet extends StatefulWidget {
  const _ProductSheet({required this.vendorId, required this.vendorName, this.vendorType = '', required this.product});
  // The seller's type: a grocery shop's products go in the grocery basket.
  final String vendorType;
  final String vendorId;
  final String vendorName;
  final Json product;

  @override
  State<_ProductSheet> createState() => _ProductSheetState();
}

class _ProductSheetState extends State<_ProductSheet> {
  late Json p = widget.product;
  String? _variant;
  int _quantity = 1;
  int _image = 0;
  bool _busy = false;
  // Groceries: what the shop does if it runs out.
  String _substitution = 'similar';
  bool get _grocery => KitchenRef(id: widget.vendorId, name: widget.vendorName, typeCode: widget.vendorType.isEmpty ? 'other' : widget.vendorType).service == 'grocery';
  // Marketplace products: what the customer types in (engraving …), checked again by the server.
  final Map<String, TextEditingController> _typed = {};
  // A photo tapped in the gallery shows instead of the option's own picture until another option is picked.
  bool _photoTapped = false;
  TextEditingController _field(String slug) => _typed.putIfAbsent(slug, () => TextEditingController()..addListener(() => setState(() {})));

  @override
  void dispose() {
    for (final c in _typed.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _pickVariant();
    context.read<CustomerApi>().storeProduct(widget.vendorId, _s(p['id'])).then((full) {
      if (mounted && full.isNotEmpty) {
        setState(() {
          p = full;
          _pickVariant();
        });
      }
    }).catchError((_) {});
  }

  void _pickVariant() {
    final variants = _list(p['variants']);
    if (variants.isEmpty) return;
    _variant = _s((variants.where((v) => _b(v['in_stock'])).firstOrNull ?? variants.first)['id']);
  }

  @override
  Widget build(BuildContext context) {
    final media = context.read<CustomerApi>().media;
    final signedIn = context.watch<CustomerSession>().isSignedIn;
    final variants = _list(p['variants']);
    final variant = variants.where((v) => _s(v['id']) == _variant).firstOrNull;
    final price = _i(variant?['price_rwf'] ?? p['price_rwf']);
    final onPromotion = variant != null ? variant['on_promotion'] == true : p['on_promotion'] == true && p['has_variants'] != true;
    final regular = onPromotion ? _i(variant?['regular_price_rwf'] ?? p['regular_price_rwf']) : null;
    final left = _iOrNull(variant != null ? variant['stock'] : p['stock']);
    final soldOut = variant != null ? !_b(variant['in_stock']) : !_b(p['in_stock'] ?? true);
    final images = [for (final u in (p['images'] is List ? p['images'] as List : const [])) '$u'];
    if (images.isEmpty && _s(p['image_url']).isNotEmpty) images.add(_s(p['image_url']));
    final catalog = _map(p['catalog']);
    final options = _list(catalog['options']);
    final fields = _list(catalog['customizations']);
    final specs = _list(catalog['specifications']);
    final breadcrumb = _list(catalog['breadcrumb']);
    // The option's own picture shows while it is picked.
    final optionImage = _photoTapped ? '' : _s(variant?['image_url']);
    final missing = fields.where((f) => _b(f['required']) && (_typed[_s(f['slug'])]?.text.trim() ?? '').isEmpty).firstOrNull;

    Future<void> add() async {
      if (!signedIn) {
        await MarketNav.requireSignIn(context);
        return;
      }
      setState(() => _busy = true);
      final problem = await context.read<Cart>().addProduct(
            productId: _s(p['id']),
            variantId: _variant,
            quantity: _quantity,
            kitchen: KitchenRef(id: widget.vendorId, name: widget.vendorName, typeCode: widget.vendorType.isEmpty ? 'other' : widget.vendorType),
            substitution: _grocery ? _substitution : null,
            customization: {
              for (final e in _typed.entries)
                if (e.value.text.trim().isNotEmpty) e.key: e.value.text.trim(),
            },
          );
      if (!context.mounted) return;
      setState(() => _busy = false);
      if (problem != null) {
        showMarketSnack(context, problem);
        return;
      }
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      messenger.showSnackBar(SnackBar(content: Text('${_s(p['name'])} added. Tap Basket to pay.')));
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Align(alignment: Alignment.centerRight, child: IconButton(tooltip: trn('Close'), onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close))),
        if (optionImage.isNotEmpty)
          NetImage(url: media(optionImage), aspect: 1.3, radius: BorderRadius.circular(20))
        else if (images.isNotEmpty)
          NetImage(url: media(images[_image.clamp(0, images.length - 1)]), aspect: 1.3, radius: BorderRadius.circular(20)),
        if (images.length > 1)
          SizedBox(
            height: 60,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.only(top: 8), children: [
              for (var i = 0; i < images.length; i++)
                GestureDetector(
                  onTap: () => setState(() {
                    _image = i;
                    _photoTapped = true;
                  }),
                  child: Container(
                    width: 52,
                    margin: const EdgeInsets.only(right: 8),
                    decoration: BoxDecoration(border: Border.all(color: i == _image ? K.brown700 : Colors.transparent, width: 2), borderRadius: BorderRadius.circular(10)),
                    child: NetImage(url: media(images[i]), aspect: 1, radius: BorderRadius.circular(8)),
                  ),
                ),
            ]),
          ),
        const SizedBox(height: 12),
        Text([_s(p['brand']), _s(p['category_name'])].where((s) => s.isNotEmpty).join(' · '), style: kText(11, weight: FontWeight.w700, color: K.stone500)),
        Text(_s(p['name']), style: kText(20, weight: w900)),
        if (breadcrumb.isNotEmpty) Text(breadcrumb.map((b) => _s(b['name'])).join(' › '), style: kText(11, color: K.stone400)),
        const SizedBox(height: 6),
        Text('${formatRwf(price)}${_perStep(p)}', style: kText(22, weight: w900, color: K.brown700)),
        if (regular != null)
          Text(
            '${formatRwf(regular)}${_s(p['promo_ends_at']).isEmpty ? '' : '  ·  promotion until ${_s(p['promo_ends_at']).substring(0, 10)}'}',
            style: kText(13, color: K.stone500).copyWith(decoration: TextDecoration.lineThrough),
          ),
        if (p['sold_by_measure'] == true && _n(p['unit_amount']) != 1)
          Text('${formatRwf(_i(p['unit_price_rwf']))} per ${_s(p['unit'])}', style: kText(12, color: K.stone500)),
        if (_s(p['description']).isNotEmpty) ...[const SizedBox(height: 8), Text(_s(p['description']), style: kText(13, color: K.stone600, height: 1.5))],
        if (variants.isNotEmpty && options.isNotEmpty) ...[
          const SizedBox(height: 12),
          CatalogOptions(options: options, variants: variants, variantId: _variant, onPick: (id) => setState(() {
                _variant = id;
                _quantity = 1;
                _photoTapped = false;
              })),
        ] else if (variants.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('Choose', style: kText(12, weight: FontWeight.w700, color: K.stone500)),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final v in variants)
              ChoiceChip(
                label: Text('${_s(v['name'])}${_b(v['in_stock']) ? '' : ' · sold out'}'),
                selected: _variant == _s(v['id']),
                onSelected: _b(v['in_stock']) ? (_) => setState(() => _variant = _s(v['id'])) : null,
              ),
          ]),
        ],
        if (left != null && !soldOut && left <= 5) ...[
          const SizedBox(height: 8),
          Text('Only ${p['sold_by_measure'] == true ? quantityText(left, _s(p['unit']), _n(p['unit_amount'])) : left} left', style: kText(12, weight: FontWeight.w700, color: Colors.amber.shade800)),
        ],
        for (final f in fields) ...[
          const SizedBox(height: 12),
          _CustomizationField(field: f, controller: _field(_s(f['slug']))),
        ],
        if (specs.isNotEmpty) ...[
          const SizedBox(height: 12),
          Specifications(items: specs),
        ],
        if (_grocery) ...[
          const SizedBox(height: 12),
          Text('If the shop runs out', style: kText(12, weight: FontWeight.w700, color: K.stone500)),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 8, children: [
            ChoiceChip(label: const Text('Replace with something similar'), selected: _substitution == 'similar', onSelected: (_) => setState(() => _substitution = 'similar')),
            ChoiceChip(label: const Text('Ask me first'), selected: _substitution == 'ask', onSelected: (_) => setState(() => _substitution = 'ask')),
            ChoiceChip(label: const Text("Don't replace, refund me"), selected: _substitution == 'none', onSelected: (_) => setState(() => _substitution = 'none')),
          ]),
          if (_substitution == 'similar') Padding(padding: const EdgeInsets.only(top: 4), child: Text('You never pay more than this item.', style: kText(11, color: K.stone400))),
          if (_substitution == 'ask') Padding(padding: const EdgeInsets.only(top: 4), child: Text('The shop tells you what it can give instead and waits for your yes or no. Never more than this item.', style: kText(11, color: K.stone400))),
        ],
        const SizedBox(height: 14),
        Row(children: [
          QuantityStepper(value: _quantity, min: 1, label: 'item', display: p['sold_by_measure'] == true ? quantityText(_quantity, _s(p['unit']), _n(p['unit_amount'])) : null, onChanged: (v) => setState(() => _quantity = left == null ? v : v.clamp(1, left < 1 ? 1 : left))),
          const SizedBox(width: 12),
          Expanded(
            child: FilledButton(
              onPressed: soldOut || _busy || missing != null ? null : add,
              child: Text(soldOut ? 'Sold out' : _busy ? 'Adding…' : 'Add · ${formatRwf(price * _quantity)}'),
            ),
          ),
        ]),
        if (missing != null && !soldOut) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Fill in ${_s(missing['name'])}', style: kText(11, color: K.stone500))),
        if (!signedIn) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Sign in to buy.', style: kText(11, color: K.stone400))),
      ]),
    );
  }
}

/// MARKETPLACE product options, one row per choice (storage, colour …), from
/// the product's real options only (`catalog.options`, built by the server).
/// A value no option has with the other choices is crossed out; a sold-out
/// one is faded. Picking a value moves to the nearest option that has it.
/// The server prices and stocks the option picked; nothing is computed here.
class CatalogOptions extends StatelessWidget {
  const CatalogOptions({super.key, required this.options, required this.variants, required this.variantId, required this.onPick});
  final List<Json> options;
  final List<Json> variants;
  final String? variantId;
  final ValueChanged<String> onPick;

  static Json _attrs(Json v) => _map(v['attributes']);
  static bool _matches(Json v, Map<String, Object?> picked) => picked.entries.every((e) => '${_attrs(v)[e.key]}' == '${e.value}');

  @override
  Widget build(BuildContext context) {
    final active = variants.where((v) => v['is_active'] != false).toList();
    final current = active.where((v) => _s(v['id']) == variantId).firstOrNull;
    final picked = current == null ? <String, dynamic>{} : _attrs(current);
    void choose(String slug, String value) {
      final want = {...picked, slug: value};
      final exact = active.where((v) => _matches(v, want) && _b(v['in_stock'])).firstOrNull ?? active.where((v) => _matches(v, want)).firstOrNull;
      final nearest = exact ??
          active.where((v) => '${_attrs(v)[slug]}' == value && _b(v['in_stock'])).firstOrNull ??
          active.where((v) => '${_attrs(v)[slug]}' == value).firstOrNull;
      if (nearest != null) onPick(_s(nearest['id']));
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final o in options) ...[
        Text.rich(
          TextSpan(children: [
            TextSpan(text: _s(o['name'])),
            if (_s(picked[_s(o['slug'])]).isNotEmpty) TextSpan(text: ': ${_s(picked[_s(o['slug'])])}', style: kText(12, weight: FontWeight.w800, color: K.gray900)),
          ]),
          style: kText(12, weight: FontWeight.w700, color: K.stone500),
        ),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final val in _list(o['values']))
            Builder(builder: (context) {
              final slug = _s(o['slug']);
              final value = _s(val['value']);
              final others = {for (final e in picked.entries) if (e.key != slug) e.key: e.value};
              final withOthers = active.where((v) => '${_attrs(v)[slug]}' == value && _matches(v, others)).toList();
              final exists = withOthers.isNotEmpty;
              final available = withOthers.any((v) => _b(v['in_stock']));
              final selected = '${picked[slug] ?? ''}' == value;
              final state = !exists ? 'not with this choice' : !available ? 'sold out' : '';
              final hex = _hex(_s(val['hex']));
              return Semantics(
                button: true,
                selected: selected,
                label: '${_s(o['name'])} $value${state.isEmpty ? '' : ' ($state)'}',
                excludeSemantics: true,
                child: Opacity(
                  opacity: available ? 1 : 0.4,
                  child: Material(
                    color: selected ? K.strong : K.surface,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: selected ? K.strong : K.stone200)),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => choose(slug, value),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          if (hex != null) ...[
                            Container(width: 16, height: 16, decoration: BoxDecoration(color: hex, shape: BoxShape.circle, border: Border.all(color: K.stone300))),
                            const SizedBox(width: 6),
                          ],
                          Text(
                            value,
                            style: kText(13, weight: FontWeight.w800, color: selected ? K.onStrong : K.gray900).copyWith(decoration: exists ? null : TextDecoration.lineThrough),
                          ),
                        ]),
                      ),
                    ),
                  ),
                ),
              );
            }),
        ]),
        const SizedBox(height: 12),
      ],
    ]);
  }
}

/// '#1F2937' → a colour (null when it is not one).
Color? _hex(String value) {
  final h = value.replaceFirst('#', '');
  if (h.length != 6) return null;
  final n = int.tryParse(h, radix: 16);
  return n == null ? null : Color(0xFF000000 | n);
}

/// The product's specifications, as the server words them ("6.5 inches").
class Specifications extends StatelessWidget {
  const Specifications({super.key, required this.items});
  final List<Json> items;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Specifications', style: kText(12, weight: FontWeight.w700, color: K.stone500)),
        const SizedBox(height: 6),
        DecoratedBox(
          decoration: BoxDecoration(border: Border.all(color: K.stone200), borderRadius: BorderRadius.circular(12)),
          child: Column(children: [
            for (final (i, s) in items.indexed)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(border: i == 0 ? null : Border(top: BorderSide(color: K.stone100))),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(flex: 2, child: Text(_s(s['name']), style: kText(13, color: K.stone500))),
                  const SizedBox(width: 12),
                  Expanded(flex: 3, child: Text(_s(s['display']), style: kText(13, weight: FontWeight.w700, color: K.gray900))),
                ]),
              ),
          ]),
        ),
      ]);
}

/// What the customer may type in (engraving, a gift message), or pick from the shop's list.
class _CustomizationField extends StatelessWidget {
  const _CustomizationField({required this.field, required this.controller});
  final Json field;
  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    final f = field;
    final label = '${_s(f['name'])}${_b(f['required']) ? '' : ' (optional)'}';
    final max = _iOrNull(f['max_length']);
    final choices = [for (final o in (f['options'] is List ? f['options'] as List : const [])) '$o'];
    if (_s(f['type']) == 'select' && choices.isNotEmpty) {
      return DropdownButtonFormField<String>(
        initialValue: choices.contains(controller.text) ? controller.text : null,
        decoration: InputDecoration(labelText: trn(label)),
        items: [for (final c in choices) DropdownMenuItem(value: c, child: Text(c))],
        onChanged: (v) => controller.text = v ?? '',
      );
    }
    return TextField(
      controller: controller,
      maxLength: max != null && max > 0 ? max : null,
      maxLines: _s(f['type']) == 'long_text' ? 2 : 1,
      decoration: InputDecoration(labelText: trn(label)),
    );
  }
}

/// A kitchen's programmes and their intakes; anyone can apply.
class ProgrammesScreen extends StatefulWidget {
  const ProgrammesScreen({super.key, required this.vendorId});
  final String vendorId;

  @override
  State<ProgrammesScreen> createState() => _ProgrammesScreenState();
}

class _ProgrammesScreenState extends State<ProgrammesScreen> {
  Json? _data;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await context.read<CustomerApi>().programmes(widget.vendorId);
      if (mounted) setState(() => _data = d);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _apply(Json programme, Json? cohort) => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => _ApplyScreen(vendorId: widget.vendorId, programme: programme, cohort: cohort)),
      );

  @override
  Widget build(BuildContext context) {
    final media = context.read<CustomerApi>().media;
    final list = _list(_data?['programmes']);
    return MarketPage(
      title: 'Programmes & classes',
      body: _data == null
          ? Center(child: _error != null ? Notice('$_error', tone: NoticeTone.warning) : const CircularProgressIndicator())
          : list.isEmpty
              ? Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.school_outlined, size: 48, color: K.stone400),
                    const SizedBox(height: 10),
                    Text('No programmes open right now', style: kText(16, weight: w900)),
                    Text('Check back soon.', style: kText(13, color: K.stone500)),
                  ]),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
                    for (final p in list) ...[
                      Panel(
                        padding: EdgeInsets.zero,
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          if (_s(p['cover_image_url']).isNotEmpty)
                            NetImage(url: media(_s(p['cover_image_url'])), aspect: 2, radius: const BorderRadius.vertical(top: Radius.circular(20))),
                          Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(_s(p['type'], 'Programme').toUpperCase(), style: kText(11, weight: w900, color: K.brown700)),
                              Text(_s(p['title']), style: kText(19, weight: w900)),
                              Text(
                                [_s(p['duration_text']), if (_s(p['instructor']).isNotEmpty) 'with ${_s(p['instructor'])}', _s(p['location'])].where((s) => s.isNotEmpty).join(' · '),
                                style: kText(12, color: K.stone500),
                              ),
                              if (_s(p['description']).isNotEmpty) ...[const SizedBox(height: 6), Text(_s(p['description']), style: kText(13, color: K.stone600, height: 1.5))],
                              const SizedBox(height: 6),
                              Text(
                                '${p['price_rwf'] != null ? formatRwf(_i(p['price_rwf'])) : 'Free'}${_i(p['application_fee_rwf']) > 0 ? ' · application fee ${formatRwf(_i(p['application_fee_rwf']))}' : ''}',
                                style: kText(14, weight: w900, color: K.brown700),
                              ),
                            ]),
                          ),
                          if (_b(p['open_intake']))
                            _row(
                              '${_list(p['cohorts']).isEmpty ? 'No dates announced yet.' : 'Earlier dates are over.'} Apply now and the kitchen will tell you when the next intake starts.',
                              null,
                              FilledButton(onPressed: () => _apply(p, null), child: const Text('Apply')),
                            ),
                          for (final c in _list(p['cohorts']))
                            _row(
                              [
                                if (_s(c['start_date']).isNotEmpty) '${_day(_s(c['start_date']))}${_s(c['end_date']).isNotEmpty ? ' – ${_day(_s(c['end_date']))}' : ''}',
                                _s(c['location']),
                                c['seats_left'] == null ? 'Places open' : _i(c['seats_left']) > 0 ? '${_i(c['seats_left'])} place${_i(c['seats_left']) == 1 ? '' : 's'} left' : 'Full: waiting list',
                                if (c['fee_rwf'] != null && c['fee_rwf'] != p['price_rwf']) formatRwf(_i(c['fee_rwf'])),
                              ].where((s) => s.isNotEmpty).join(' · '),
                              _s(c['title']),
                              _b(c['accepting_applications'])
                                  ? FilledButton(
                                      onPressed: () => _apply(p, c),
                                      child: Text(c['seats_left'] == null || _i(c['seats_left']) > 0 ? 'Apply' : 'Join the waiting list'),
                                    )
                                  : Text(_s(c['status_label']), style: kText(12, weight: FontWeight.w700, color: K.stone400)),
                            ),
                        ]),
                      ),
                      const SizedBox(height: 14),
                    ],
                  ]),
                ),
    );
  }

  Widget _row(String text, String? title, Widget action) => Container(
        decoration: BoxDecoration(border: Border(top: BorderSide(color: K.stone100))),
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (title != null) Text(title, style: kText(14, weight: w900)),
          Text(text, style: kText(12, color: K.stone600)),
          const SizedBox(height: 8),
          Align(alignment: Alignment.centerRight, child: action),
        ]),
      );
}

class _ApplyScreen extends StatefulWidget {
  const _ApplyScreen({required this.vendorId, required this.programme, this.cohort});
  final String vendorId;
  final Json programme;
  final Json? cohort;

  @override
  State<_ApplyScreen> createState() => _ApplyScreenState();
}

class _ApplyScreenState extends State<_ApplyScreen> {
  late final CustomerSession session = context.read<CustomerSession>();
  late final _name = TextEditingController(text: session.name);
  late final _phone = TextEditingController(text: session.phone);
  late final _email = TextEditingController(text: session.email);
  final _location = TextEditingController();
  final _notes = TextEditingController();
  final Map<String, Object> _answers = {};
  bool _busy = false;
  String? _error;
  Json? _done;

  Future<void> _send() async {
    if (_name.text.trim().isEmpty) {
      setState(() => _error = 'Enter your full name.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final done = await context.read<CustomerApi>().applyToProgramme(widget.vendorId, {
        'full_name': _name.text.trim(),
        'phone': _phone.text.trim(),
        'email': _email.text.trim(),
        'location': _location.text.trim(),
        'notes': _notes.text.trim(),
        if (widget.cohort != null) 'cohort_id': widget.cohort!['id'] else 'programme_id': widget.programme['id'],
        'answers': _answers,
      });
      if (mounted) setState(() => _done = done);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.programme;
    final c = widget.cohort;
    final done = _done;
    if (done != null) {
      return MarketPage(
        title: 'Apply',
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.check_circle, size: 56, color: K.forest600),
              const SizedBox(height: 12),
              Text(done['status'] == 'waitlisted' ? "You're on the waiting list" : 'Application sent', style: kText(20, weight: w900)),
              const SizedBox(height: 6),
              Text(
                'Reference ${_s(done['reference'])}. ${_s(done['phone']).isNotEmpty ? 'You will get an SMS' : 'You will hear back'} once the kitchen reviews it.',
                textAlign: TextAlign.center,
                style: kText(13, color: K.stone600),
              ),
              if (session.isSignedIn)
                TextButton(
                  onPressed: () => Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const MyApplicationsScreen())),
                  child: const Text('See my applications'),
                ),
            ]),
          ),
        ),
      );
    }
    Widget field(TextEditingController c, String label, {String? hint, TextInputType? type, int lines = 1}) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: TextField(controller: c, keyboardType: type, maxLines: lines, decoration: InputDecoration(labelText: trn(label), hintText: trn(hint))),
        );
    return MarketPage(
      title: 'Apply',
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        Text(_s(p['title']), style: kText(18, weight: w900)),
        Text(
          c != null ? '${_s(c['title'])}${_s(c['start_date']).isNotEmpty ? ' · starts ${_day(_s(c['start_date']))}' : ''}' : 'Next intake: dates to be announced',
          style: kText(12, color: K.stone500),
        ),
        const SizedBox(height: 14),
        field(_name, 'Full name'),
        field(_phone, 'Phone', hint: '07XXXXXXXX', type: TextInputType.phone),
        field(_email, 'Email', type: TextInputType.emailAddress),
        field(_location, 'Where you live'),
        for (final q in _list(p['questions']))
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: switch (_s(q['kind'])) {
              'yes_no' || 'choice' => DropdownButtonFormField<String>(
                  initialValue: _answers[_s(q['id'])] as String?,
                  decoration: InputDecoration(labelText: trn('${_s(q['label'])}${_b(q['required']) ? ' *' : ''}')),
                  items: [
                    for (final o in q['kind'] == 'yes_no' ? const ['yes', 'no'] : [for (final o in (q['options'] is List ? q['options'] as List : const [])) '$o'])
                      DropdownMenuItem(value: o, child: Text(o == 'yes' ? 'Yes' : o == 'no' ? 'No' : o)),
                  ],
                  onChanged: (v) => setState(() => _answers[_s(q['id'])] = v ?? ''),
                ),
              _ => TextField(
                  maxLines: q['kind'] == 'long_text' ? 3 : 1,
                  decoration: InputDecoration(labelText: trn('${_s(q['label'])}${_b(q['required']) ? ' *' : ''}')),
                  onChanged: (v) => _answers[_s(q['id'])] = v,
                ),
            },
          ),
        field(_notes, 'Anything else (optional)', lines: 3),
        if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: Notice(_error!, tone: NoticeTone.warning)),
        if (_i(p['application_fee_rwf']) > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text('Application fee ${formatRwf(_i(p['application_fee_rwf']))}, paid to the kitchen.', style: kText(12, color: K.stone500)),
          ),
        FilledButton(onPressed: _busy ? null : _send, child: Text(_busy ? 'Sending…' : 'Send application')),
      ]),
    );
  }
}

/// The signed-in customer's programme applications.
class MyApplicationsScreen extends StatefulWidget {
  const MyApplicationsScreen({super.key});
  @override
  State<MyApplicationsScreen> createState() => _MyApplicationsScreenState();
}

class _MyApplicationsScreenState extends State<MyApplicationsScreen> {
  List<Json>? _rows;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await context.read<CustomerApi>().myApplications();
      if (mounted) setState(() => _rows = _list(d['applications']));
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    return MarketPage(
      title: 'My programme applications',
      body: rows == null
          ? Center(child: _error != null ? Notice('$_error', tone: NoticeTone.warning) : const CircularProgressIndicator())
          : rows.isEmpty
              ? Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.school_outlined, size: 48, color: K.stone400),
                    const SizedBox(height: 10),
                    Text('No applications yet', style: kText(16, weight: w900)),
                    Text("Apply from a kitchen's Programmes page.", style: kText(13, color: K.stone500)),
                  ]),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
                    for (final a in rows) ...[
                      Panel(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Expanded(
                              child: InkWell(
                                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ProgrammesScreen(vendorId: _s(a['vendor_id'])))),
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(_s(a['programme_title']), style: kText(15, weight: w900)),
                                  Text('${_s(a['vendor_name'])} · ${_s(a['cohort_title'])} · ${_s(a['reference'])}', style: kText(12, color: K.stone500)),
                                ]),
                              ),
                            ),
                            StatusPill(_s(a['status_label']), background: K.stone100, foreground: K.brown700),
                          ]),
                          if (_i(a['balance_rwf']) > 0)
                            Padding(padding: const EdgeInsets.only(top: 6), child: Text('Application fee due at the kitchen: ${formatRwf(_i(a['balance_rwf']))}', style: kText(12, color: K.stone500))),
                          if (_b(a['can_withdraw']))
                            TextButton(
                              onPressed: () async {
                                final yes = await showDialog<bool>(
                                  context: context,
                                  builder: (ctx) => AlertDialog(
                                    title: Text('Withdraw your application to ${_s(a['programme_title'])}?'),
                                    actions: [
                                      TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep it')),
                                      FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Withdraw')),
                                    ],
                                  ),
                                );
                                if (yes != true || !context.mounted) return;
                                try {
                                  await context.read<CustomerApi>().withdrawApplication(_s(a['id']));
                                  if (context.mounted) showMarketSnack(context, 'Application withdrawn.');
                                  await _load();
                                } catch (e) {
                                  if (context.mounted) showMarketSnack(context, '$e');
                                }
                              },
                              child: const Text('Withdraw', style: TextStyle(color: K.red500)),
                            ),
                        ]),
                      ),
                      const SizedBox(height: 10),
                    ],
                  ]),
                ),
    );
  }
}
