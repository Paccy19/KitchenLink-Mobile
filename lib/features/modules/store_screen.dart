import '../../i18n/language.dart';
import 'package:flutter/material.dart' hide Text;
import '../../i18n/kl_text.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/json.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/uploads.dart';
import '../../core/widgets/components.dart';
import '../../core/widgets/feedback.dart';
import '../../core/widgets/pickers.dart';
import '../../ui/vendor_types.dart' show serviceOfType;
import '../auth/application/session.dart';
import '../workspace/workspace.dart';
import 'market_fields.dart';
import 'module_common.dart';
import 'shop_counts_returns.dart';
import 'shop_till.dart';

// GROCERIES: products are sold in steps (one quantity = unit_amount unit).
const _units = ['piece', 'kg', 'g', 'litre', 'ml', 'pack', 'tray', 'bunch', 'dozen'];
const _measures = ['kg', 'g', 'litre', 'ml'];
num _num(Object? v, [num fallback = 0]) => v is num ? v : num.tryParse('$v') ?? fallback;
/// "0.5 kg" (wording only; prices come from the server).
String _stepText(String unit, num amount) => '${amount == amount.roundToDouble() ? amount.toInt() : amount} $unit';
/// The stock or quantity in words: the server's label for anything not sold by the piece.
String _amount(Json j, String labelKey, Object? count) => str(j['unit'], 'piece') != 'piece' && str(j[labelKey]).isNotEmpty ? str(j[labelKey]) : '${intOf(count)}';

/// Product store (module): the kitchen's products, their stock, and the store
/// part of orders (confirm, pack, ready). Customers buy them in the same cart
/// and checkout as the menu. The website's VendorStorePage.
class StoreScreen extends ConsumerStatefulWidget {
  const StoreScreen({super.key, this.initialTab});
  final String? initialTab;

  @override
  ConsumerState<StoreScreen> createState() => _StoreScreenState();
}

class _StoreScreenState extends ConsumerState<StoreScreen> {
  String? _tab;

  @override
  Widget build(BuildContext context) {
    final ws = ref.watch(workspaceProvider).value;
    final tab = _tab ?? widget.initialTab ?? ((ws?.can('products.view') ?? true) ? 'products' : 'orders');
    final grocery = serviceOfType(ref.watch(vendorProvider).vendorType) == 'grocery';
    return Scaffold(
      appBar: AppBar(title: Text(grocery ? 'Shop' : 'Store')),
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
          child: Text(
            grocery ? 'Your products, their stock and your orders. Sell by the piece, the kg or the litre.' : 'Things you sell next to your food. Customers buy them with the food, on one bill.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        PillTabs(
          tabs: [
            ('products', 'Products'),
            ('categories', 'Categories'),
            ('orders', 'Orders'),
            if (['invoices.process_payment', 'invoices.cash', 'invoices.digital'].any((p) => ws?.can(p) ?? false)) ('till', 'Till'),
            if ((ws?.can('stock.count') ?? false) || (ws?.can('stock.approve_counts') ?? false)) ('stocktakes', 'Stocktakes'),
            if (ws?.can('returns.view') ?? false) ('returns', 'Returns'),
          ],
          selected: tab,
          onSelect: (t) => setState(() => _tab = t),
        ),
        Expanded(
          child: switch (tab) {
            'orders' => const _OrdersTab(),
            'categories' => const _CategoriesTab(),
            'till' => const TillTab(),
            'stocktakes' => const StocktakesTab(),
            'returns' => const ReturnsTab(),
            _ => const _ProductsTab(),
          },
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------- orders

const _stepTone = {'pending': Tone.warning, 'accepted': Tone.info, 'preparing': Tone.info, 'ready': Tone.success, 'cancelled': Tone.danger};

class _OrdersTab extends ConsumerStatefulWidget {
  const _OrdersTab();
  @override
  ConsumerState<_OrdersTab> createState() => _OrdersTabState();
}

class _OrdersTabState extends ConsumerState<_OrdersTab> {
  String _status = 'open';
  String _search = '';
  String? _busy;

  String get _key => withQuery('/vendor/store/orders', {'status': _status, 'search': _search, 'limit': 100});

  Future<void> _advance(Json order, String next) async {
    setState(() => _busy = '${order['id']}:$next');
    await runAction(context, () => ref.read(apiClientProvider).patch('/vendor/store/orders/${order['id']}/status', data: {'status': next}));
    if (!mounted) return;
    setState(() => _busy = null);
    ref.invalidate(moduleGetProvider(_key));
    ref.read(workspaceProvider.notifier).reload();
  }

  /// An item ran out: replace it (if the customer allowed it) or take it off.
  /// Sold by weight or volume: what the scale shows. The customer pays for that, never more.
  Future<void> _weigh(Json order, Json line) async {
    final text = await askText(
      context,
      title: 'Weigh ${str(line['name'])}',
      hint: 'Ordered ${str(line['quantity_label'])}: what the scale shows, in ${str(line['unit'])}',
      okLabel: 'Confirm weight',
    );
    final amount = num.tryParse((text ?? '').replaceAll(',', '.'));
    if (amount == null || amount <= 0 || !mounted) return;
    final res = await runAction(context, () async => asJson(await ref.read(apiClientProvider).post('/vendor/store/orders/${order['id']}/items/${line['id']}/weight', data: {'actual_amount': amount})));
    if (res == null || !mounted) return;
    final refund = intOf(res['refund_rwf']);
    showSuccess(context, refund > 0 ? 'Weighed ${str(res['actual_label'])}: ${formatRwf(refund)} goes back to the customer.' : 'Weighed ${str(res['actual_label'])}. The price stays what the customer agreed to.');
    ref.invalidate(moduleGetProvider(_key));
  }

  Future<void> _unavailable(Json order, Json line) async {
    final result = await Navigator.of(context).push<Json>(MaterialPageRoute(builder: (_) => _UnavailableScreen(order: order, line: line)));
    if (result == null || !mounted) return;
    final refund = intOf(result['refund_rwf']);
    showSuccess(
      context,
      boolOf(result['cancelled'])
          ? 'Nothing was left in the order, so it was cancelled.'
          : boolOf(result['proposed'])
          ? 'Offered to the customer. Mark the order ready once they answer; if they don’t, take the item off.'
          : '${refund > 0 ? '${formatRwf(refund)} goes back to the customer. ' : ''}The customer has been told.',
    );
    ref.invalidate(moduleGetProvider(_key));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final data = ref.watch(moduleGetProvider(_key));
    return RefreshIndicator(
      onRefresh: () async => ref.invalidate(moduleGetProvider(_key)),
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
        Row(children: [
          Expanded(
            child: DropdownButtonFormField<String>(
              initialValue: _status,
              items: const [
                DropdownMenuItem(value: 'open', child: Text('To confirm or pack')),
                DropdownMenuItem(value: 'ready', child: Text('Ready')),
                DropdownMenuItem(value: '', child: Text('All')),
                DropdownMenuItem(value: 'cancelled', child: Text('Cancelled')),
              ],
              onChanged: (v) => setState(() => _status = v ?? 'open'),
            ),
          ),
        ]),
        const SizedBox(height: 8),
        TextField(
          decoration:  InputDecoration(prefixIcon: Icon(Icons.search), hintText: trn('Order number or product')),
          onSubmitted: (v) => setState(() => _search = v.trim()),
        ),
        const SizedBox(height: 12),
        ...data.when(
          loading: () => [const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))],
          error: (e, _) => [ErrorState(error: e, onRetry: () => ref.invalidate(moduleGetProvider(_key)))],
          data: (json) {
            final counts = asJson(json['counts']);
            final orders = asJsonList(json['orders']);
            return [
              Wrap(spacing: 6, runSpacing: 6, children: [
                StatusChip(label: 'New ${intOf(counts['pending'])}', tone: intOf(counts['pending']) > 0 ? Tone.warning : Tone.neutral, dense: true),
                StatusChip(label: 'Confirmed / packing ${intOf(counts['accepted']) + intOf(counts['preparing'])}', dense: true),
                StatusChip(label: 'Ready ${intOf(counts['ready'])}', dense: true),
                StatusChip(label: 'Cancelled ${intOf(counts['cancelled'])}', dense: true),
              ]),
              const SizedBox(height: 12),
              if (orders.isEmpty)
                const SizedBox(height: 260, child: EmptyState(icon: Icons.shopping_bag_outlined, title: 'No orders with products here', message: 'Products are ordered with the menu, in the same cart and checkout.'))
              else
                for (final o in orders) ...[_order(theme, o), const SizedBox(height: 10)],
            ];
          },
        ),
      ]),
    );
  }

  Widget _order(ThemeData theme, Json o) {
    final t = asJson(o['store_ticket']);
    final status = str(t['status']);
    final others = asJsonList(o['other_items']);
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${str(o['order_number'])} · ${str(t['code'])}', style: theme.textTheme.titleMedium),
              Text(
                '${formatDateTime(dateOrNull(o['created_at']))} · ${str(o['fulfillment_label'])}${str(o['customer_name']).isNotEmpty ? ' · ${str(o['customer_name'])}' : ''}',
                style: theme.textTheme.bodySmall,
              ),
            ]),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            StatusChip(label: str(t['status_label'], status), tone: _stepTone[status] ?? Tone.neutral, dense: true),
            const SizedBox(height: 4),
            StatusChip(label: o['payment_status'] == 'paid' ? 'Paid' : 'Not paid yet', tone: o['payment_status'] == 'paid' ? Tone.success : Tone.warning, dense: true),
          ]),
        ]),
        const SizedBox(height: 10),
        for (final l in asJsonList(o['lines']))
          Opacity(
            opacity: boolOf(l['cancelled']) ? 0.5 : 1,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                AppImage(url: str(l['image_url']), width: 36, height: 36, radius: 8),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(
                      '${str(l['unit'], 'piece') != 'piece' && str(l['quantity_label']).isNotEmpty ? str(l['quantity_label']) : '${intOf(l['quantity'])}×'} ${str(l['name'])}${str(l['sku']).isNotEmpty ? ' · ${str(l['sku'])}' : ''}',
                      style: boolOf(l['cancelled']) ? const TextStyle(decoration: TextDecoration.lineThrough) : null,
                    ),
                    if (str(l['substituted_for']).isNotEmpty)
                      Text('Replaces ${str(l['substituted_for'])}', style: theme.textTheme.bodySmall?.copyWith(color: Colors.blue.shade700))
                    else if (boolOf(l['cancelled']))
                      Text('Not available: taken off the order', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error))
                    else if (l['proposed_substitute'] is Map)
                      Text('Offered ${str((l['proposed_substitute'] as Map)['name'])}: waiting for the customer’s answer', style: theme.textTheme.bodySmall?.copyWith(color: Colors.amber.shade800, fontWeight: FontWeight.w700))
                    else if (str(l['substitution']).isNotEmpty)
                      Text(_substitutionText[str(l['substitution'])] ?? '', style: theme.textTheme.bodySmall),
                    if (boolOf(l['weighed']) && !boolOf(l['cancelled']))
                      Text('Weighed: ${str(l['actual_label'])}', style: theme.textTheme.bodySmall?.copyWith(color: Colors.green.shade700)),
                  ]),
                ),
                Text(formatRwf(intOf(l['subtotal_rwf'])), style: const TextStyle(fontWeight: FontWeight.w700)),
                if (!boolOf(l['cancelled']) && _weighedUnits.contains(str(l['unit'])) && !boolOf(l['weighed']) && l['proposed_substitute'] == null && ['pending', 'accepted', 'preparing'].contains(status) && (ref.watch(workspaceProvider).value?.can('picking.confirm_items') ?? true))
                  IconButton(
                    tooltip: trn('Weigh ${str(l['name'])}'),
                    icon: const Icon(Icons.scale_outlined, size: 20),
                    onPressed: () => _weigh(o, l),
                  ),
                if (!boolOf(l['cancelled']) && str(l['substituted_for']).isEmpty && ['pending', 'accepted', 'preparing'].contains(status) && (ref.watch(workspaceProvider).value?.can('picking.report_unavailable') ?? true))
                  IconButton(
                    tooltip: trn('${str(l['name'])} is not available'),
                    icon: const Icon(Icons.remove_shopping_cart_outlined, size: 20),
                    onPressed: () => _unavailable(o, l),
                  ),
              ]),
            ),
          ),
        if (others.isNotEmpty)
          Text('Same order, from the kitchen: ${others.map((i) => '${intOf(i['quantity'])}× ${str(i['name'])}').join(', ')}', style: theme.textTheme.bodySmall),
        if (boolOf(o['payment_hold'])) Text('Waiting for payment before packing (your payment rule).', style: theme.textTheme.bodySmall?.copyWith(color: Colors.amber.shade800)),
        if (asJsonList(t['allowed_next_statuses']).isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final n in asJsonList(t['allowed_next_statuses']))
              n['id'] == 'ready'
                  ? FilledButton(onPressed: _busy != null ? null : () => _advance(o, str(n['id'])), child: Text(str(n['label'])))
                  : OutlinedButton(onPressed: _busy != null ? null : () => _advance(o, str(n['id'])), child: Text(str(n['label']))),
          ]),
        ],
        if (o['status'] == 'delivered' && (ref.watch(workspaceProvider).value?.can('returns.create') ?? false))
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: OutlinedButton.icon(
              onPressed: () async {
                final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => ReturnScreen(order: o)));
                if (saved == true) ref.invalidate(moduleGetProvider(_key));
              },
              icon: const Icon(Icons.undo_rounded, size: 18),
              label: const Text('Record a return'),
            ),
          ),
        if (status == 'ready')
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              "Handed over with the rest of the order: ${o['fulfillment'] == 'pickup' ? "the customer's pickup code at the counter" : 'by delivery'}.",
              style: theme.textTheme.bodySmall,
            ),
          ),
      ]),
    );
  }
}

// ---------------------------------------------------------------- products

class _ProductsTab extends ConsumerStatefulWidget {
  const _ProductsTab();
  @override
  ConsumerState<_ProductsTab> createState() => _ProductsTabState();
}

class _ProductsTabState extends ConsumerState<_ProductsTab> {
  String _search = '';
  String _stock = '';

  String get _key => withQuery('/vendor/store/products', {'search': _search, 'stock': _stock, 'limit': 200});
  void _reload() => ref.invalidate(moduleGetProvider(_key));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ws = ref.watch(workspaceProvider).value;
    final canEdit = ws?.can('products.create') ?? false;
    _perms = ws;
    final data = ref.watch(moduleGetProvider(_key));
    return Scaffold(
      floatingActionButton: canEdit
          ? FloatingActionButton.extended(
              onPressed: () => _edit(const {}),
              icon: const Icon(Icons.add),
              label: const Text('New product'),
            )
          : null,
      body: RefreshIndicator(
        onRefresh: () async => _reload(),
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 96), children: [
          TextField(
            decoration:  InputDecoration(prefixIcon: Icon(Icons.search), hintText: trn('Name, SKU or brand')),
            onSubmitted: (v) => setState(() => _search = v.trim()),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: _stock,
            items: const [
              DropdownMenuItem(value: '', child: Text('All stock')),
              DropdownMenuItem(value: 'low', child: Text('Low stock')),
              DropdownMenuItem(value: 'out', child: Text('Out of stock')),
            ],
            onChanged: (v) => setState(() => _stock = v ?? ''),
          ),
          const SizedBox(height: 12),
          ...data.when(
            loading: () => [const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))],
            error: (e, _) => [ErrorState(error: e, onRetry: _reload)],
            data: (json) {
              final products = asJsonList(json['products']);
              if (products.isEmpty) {
                return [const SizedBox(height: 260, child: EmptyState(icon: Icons.inventory_2_outlined, title: 'No products yet', message: 'Add the first product your store sells.'))];
              }
              return [for (final p in products) ...[_product(theme, p, canEdit), const SizedBox(height: 10)]];
            },
          ),
        ]),
      ),
    );
  }

  // Who may do what on a product card (the server checks each change again).
  KitchenWorkspace? _perms;
  bool _can(String permission) => _perms?.can(permission) ?? false;
  static const _editPermissions = [
    'products.update', 'products.publish', 'products.manage_selling_price', 'products.manage_availability', 'products.manage_variants', 'stock.thresholds',
    'products.manage_cost_price', 'products.manage_barcodes', 'products.manage_tax', 'products.manage_promotions',
  ];
  static const _stockPermissions = ['stock.add', 'stock.remove', 'stock.adjust', 'stock.write_off'];

  Widget _product(ThemeData theme, Json p, bool canCreate) {
    final canEdit = _editPermissions.any(_can);
    final canStock = _stockPermissions.any(_can);
    final range = asJson(p['price_range']);
    final from = intOf(range['from']);
    final to = intOf(range['to']);
    final status = str(p['status']);
    final meta = [str(p['category_name']), str(p['brand']), str(p['sku'])].where((s) => s.isNotEmpty).join(' · ');
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          AppImage(url: str(p['image_url']), width: 60, height: 60, radius: 14),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(str(p['name']), style: theme.textTheme.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
              Text(meta.isEmpty ? 'Uncategorised' : meta, style: theme.textTheme.bodySmall),
              Text(
                '${from == to ? formatRwf(from) : '${formatRwf(from)} – ${formatRwf(to)}'}${str(p['unit'], 'piece') != 'piece' ? ' / ${str(p['step_label'])}' : ''}',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              if (boolOf(p['sold_by_measure']) && _num(p['unit_amount'], 1) != 1)
                Text('${formatRwf(intOf(p['unit_price_rwf']))} per ${str(p['unit'])}', style: theme.textTheme.bodySmall),
              if (boolOf(p['on_promotion']) && !boolOf(p['has_variants']))
                Text(formatRwf(intOf(p['regular_price_rwf'])), style: theme.textTheme.bodySmall?.copyWith(decoration: TextDecoration.lineThrough)),
              if (p['cost_price_rwf'] != null) Text(_costLine(p), style: theme.textTheme.bodySmall),
            ]),
          ),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          StatusChip(
            label: status == 'published' ? 'In the store' : status == 'archived' ? 'Archived' : 'Draft',
            tone: status == 'published' ? Tone.success : status == 'archived' ? Tone.neutral : Tone.warning,
            dense: true,
          ),
          boolOf(p['track_stock'])
              ? StatusChip(label: '${_amount(p, 'stock_label', p['stock'])} in stock', tone: !boolOf(p['in_stock'], true) ? Tone.danger : boolOf(p['low_stock']) ? Tone.warning : Tone.neutral, dense: true)
              : const StatusChip(label: 'Stock not counted', dense: true),
          if (boolOf(p['track_stock']) && intOf(p['reserved']) > 0) StatusChip(label: '${intOf(p['reserved'])} in open orders', tone: Tone.info, dense: true),
          if (boolOf(p['on_promotion'])) StatusChip(label: str(p['promo_ends_at']).isEmpty ? 'On promotion' : 'On promotion until ${_date(p['promo_ends_at'])}', tone: Tone.danger, dense: true),
          if (str(p['next_expiry']).isNotEmpty)
            StatusChip(
              label: 'Expires ${_date(p['next_expiry'])}',
              tone: (DateTime.tryParse(str(p['next_expiry']))?.difference(DateTime.now()).inDays ?? 99) < 7 ? Tone.danger : Tone.neutral,
              dense: true,
            ),
          if (boolOf(p['has_variants'])) StatusChip(label: '${asJsonList(p['variants']).length} options', tone: Tone.info, dense: true),
          if (boolOf(p['is_featured'])) const StatusChip(label: 'Featured', dense: true),
          StatusChip(label: '${intOf(p['sold_count'])} sold', dense: true),
        ]),
        if (canEdit || canStock || _can('stock.movements') || _can('products.delete')) ...[
          const SizedBox(height: 10),
          Row(children: [
            if (canEdit) Expanded(child: OutlinedButton.icon(onPressed: () => _edit(p), icon: const Icon(Icons.edit_outlined, size: 18), label: const Text('Edit'))) else const Spacer(),
            if (boolOf(p['track_stock'])) ...[
              const SizedBox(width: 8),
              if (canStock) OutlinedButton.icon(onPressed: () => _adjust(p), icon: const Icon(Icons.inventory_outlined, size: 18), label: const Text('Stock')),
              if (_can('stock.movements')) IconButton(
                tooltip: trn('Stock history of ${str(p['name'])}'),
                icon: const Icon(Icons.history_rounded),
                onPressed: () {
                  ref.invalidate(moduleGetProvider('/vendor/store/products/${p['id']}/stock-history'));
                  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _StockHistoryScreen(product: p)));
                },
              ),
            ],
            if (_can('products.delete')) IconButton(
              tooltip: trn('Remove ${str(p['name'])}'),
              icon: Icon(Icons.delete_outline, color: theme.colorScheme.error),
              onPressed: () async {
                final yes = await confirm(context, title: 'Remove ${str(p['name'])}?', message: 'If it was ever ordered it is archived (its orders keep it).', confirmLabel: 'Remove', destructive: true);
                if (!yes || !mounted) return;
                await runAction(context, () => ref.read(apiClientProvider).delete('/vendor/store/products/${p['id']}'));
                _reload();
              },
            ),
          ]),
        ],
      ]),
    );
  }

  Future<void> _edit(Json product) async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => ProductFormScreen(product: product)));
    if (saved == true) _reload();
  }

  Future<void> _adjust(Json product) async {
    final saved = await showDialog<bool>(context: context, builder: (_) => _StockDialog(product: product));
    if (saved == true) _reload();
  }
}

/// New or edit product. Only the name is required.
class ProductFormScreen extends ConsumerStatefulWidget {
  const ProductFormScreen({super.key, required this.product});
  final Json product;

  @override
  ConsumerState<ProductFormScreen> createState() => _ProductFormScreenState();
}

class _ProductFormScreenState extends ConsumerState<ProductFormScreen> {
  late final Json p = widget.product;
  late final bool isNew = str(p['id']).isEmpty;
  late final _name = TextEditingController(text: str(p['name']));
  late final _description = TextEditingController(text: str(p['description']));
  late final _brand = TextEditingController(text: str(p['brand']));
  late final _sku = TextEditingController(text: str(p['sku']));
  // price_rwf is what it sells for now (the promotional price during a promotion): the form edits the regular price.
  late final num? _regular = (p['regular_price_rwf'] ?? p['price_rwf']) as num?;
  late final _price = TextEditingController(text: _regular == null ? '' : '$_regular');
  late final _barcode = TextEditingController(text: str(p['barcode']));
  late final _cost = TextEditingController(text: p['cost_price_rwf'] == null ? '' : '${p['cost_price_rwf']}');
  late final _promo = TextEditingController(text: p['promo_price_rwf'] == null ? '' : '${p['promo_price_rwf']}');
  late num _tax = (p['tax_rate_percent'] as num?) ?? 0;
  late DateTime? _promoFrom = DateTime.tryParse(str(p['promo_starts_at']))?.toLocal();
  late DateTime? _promoUntil = DateTime.tryParse(str(p['promo_ends_at']))?.toLocal();
  // Fields only some people may change (the server checks each again).
  bool _may(String permission) => ref.read(workspaceProvider).value?.can(permission) ?? false;
  late String _unit = str(p['unit'], 'piece');
  late final _step = TextEditingController(text: _stepText('', _num(p['unit_amount'], 1)).trim());
  late final _unitPrice = TextEditingController(text: _regular == null ? '' : '${(_regular / _num(p['unit_amount'], 1)).round()}');
  bool get _byMeasure => _measures.contains(_unit) && _variants.isEmpty;
  final _stock = TextEditingController(text: '0');
  late final _low = TextEditingController(text: '${intOf(p['low_stock_threshold'])}');
  late String _category = str(p['category_id']);
  // A new product goes straight into the store; Draft and Archived are under More details.
  late String _status = str(p['status'], 'published');
  late bool _track = boolOf(p['track_stock'], true);
  late bool _featured = boolOf(p['is_featured']);
  late final List<Map<String, TextEditingController>> _variants = [
    for (final v in asJsonList(p['variants']))
      {
        'id': TextEditingController(text: str(v['id'])),
        'name': TextEditingController(text: str(v['name'])),
        'sku': TextEditingController(text: str(v['sku'])),
        'price_rwf': TextEditingController(text: '${intOf(v['regular_price_rwf'] ?? v['price_rwf'])}'),
        'stock': TextEditingController(text: '${intOf(v['stock'])}'),
        'barcode': TextEditingController(text: str(v['barcode'])),
        'cost_price_rwf': TextEditingController(text: v['cost_price_rwf'] == null ? '' : '${v['cost_price_rwf']}'),
        'promo_price_rwf': TextEditingController(text: v['promo_price_rwf'] == null ? '' : '${v['promo_price_rwf']}'),
      },
  ];
  // Marketplace catalogue: per option, its choices ({ storage: 128GB, colour: Blue }) and its own picture.
  late final Map<Map<String, TextEditingController>, Json> _optionAttrs = Map.identity()
    ..addAll({for (final (i, v) in asJsonList(p['variants']).indexed) if (asJson(v['attributes']).isNotEmpty) _variants[i]: asJson(v['attributes'])});
  late final Map<Map<String, TextEditingController>, String> _optionImage = Map.identity()
    ..addAll({for (final (i, v) in asJsonList(p['variants']).indexed) if (v.containsKey('image_url')) _variants[i]: str(v['image_url'])});
  // Its global category, specifications and what customers type in.
  late final MarketValue _market = MarketValue(
    categoryId: str(p['market_category_id']),
    specs: {...asJson(p['specs'])},
    customizations: [...stringList(p['customizations'])],
  );
  late List<String> _images = stringList(p['images']);
  List<Json> _categories = [];
  PickedUpload? _photo;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // Read the saved options' choices and pictures now, before any option is added or removed.
    _optionAttrs.length;
    _optionImage.length;
    _loadCategories();
  }

  Future<void> _loadCategories() async {
    try {
      final json = asJson(await ref.read(apiClientProvider).get('/vendor/store/categories'));
      if (mounted) setState(() => _categories = asJsonList(json['categories']));
    } catch (_) {}
  }

  Future<void> _newCategory() async {
    final name = await askText(context, title: 'New category', hint: 'e.g. Coffee beans', okLabel: 'Add');
    if (name == null || name.isEmpty || !mounted) return;
    final created = await runAction(context, () async => asJson(await ref.read(apiClientProvider).post('/vendor/store/categories', data: {'name': name})));
    if (created == null || !mounted) return;
    setState(() {
      _categories = [..._categories, created];
      _category = str(created['id']);
    });
  }

  Map<String, TextEditingController> _blankOption() => {
        for (final k in ['id', 'name', 'sku', 'price_rwf', 'stock', 'barcode', 'cost_price_rwf', 'promo_price_rwf']) k: TextEditingController(text: k == 'stock' ? '0' : ''),
      };

  /// "Make the options": every new combination becomes an option (existing ones are kept).
  void _makeOptions(List<Map<String, String>> combos) {
    if (combos.isEmpty) return;
    final slugs = combos.first.keys.toList();
    String key(Map attrs) => slugs.map((s) => '$s=${'${attrs[s] ?? ''}'.toLowerCase()}').join('|');
    final have = {for (final v in _variants) key(_optionAttrs[v] ?? const {})};
    setState(() {
      for (final c in combos) {
        if (have.contains(key(c))) continue;
        final option = _blankOption();
        option['name']!.text = c.values.join(' / ');
        _variants.add(option);
        _optionAttrs[option] = {...c};
      }
    });
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      showError(context, 'Give the product a name.');
      return;
    }
    final priced = _variants.isNotEmpty || (numOrNull(_byMeasure ? _unitPrice.text : _price.text) ?? 0) > 0;
    if (_status == 'published' && !priced) {
      showError(context, 'Add a price, or choose Draft under More details.');
      return;
    }
    setState(() => _busy = true);
    final barcodes = _may('products.manage_barcodes');
    final costs = _may('products.manage_cost_price');
    final promos = _may('products.manage_promotions');
    final body = <String, dynamic>{
      if (barcodes) 'barcode': _barcode.text.trim(),
      if (costs) 'cost_price_rwf': numOrNull(_cost.text),
      if (_may('products.manage_tax')) 'tax_rate_percent': _tax,
      if (promos) ...{
        'promo_price_rwf': numOrNull(_promo.text),
        'promo_starts_at': _promoFrom?.toUtc().toIso8601String(),
        'promo_ends_at': _promoUntil?.toUtc().toIso8601String(),
      },
      'name': _name.text.trim(),
      'description': _description.text.trim(),
      'category_id': _category.isEmpty ? null : _category,
      'brand': _brand.text.trim(),
      'sku': _sku.text.trim(),
      'price_rwf': numOrNull(_price.text) ?? 0,
      'unit': _unit,
      'unit_amount': numOrNull(_step.text) ?? 1,
      // By kg / litre the shop gives the price per unit; the server works out the step's price.
      if (_byMeasure) 'unit_price_rwf': numOrNull(_unitPrice.text) ?? 0,
      'track_stock': _track,
      'low_stock_threshold': numOrNull(_low.text) ?? 0,
      'is_featured': _featured,
      'status': _status,
      // Only products that use (or used) a marketplace category send these.
      if (_market.categoryId.isNotEmpty || str(p['market_category_id']).isNotEmpty) ...{
        'market_category_id': _market.categoryId.isEmpty ? null : _market.categoryId,
        if (_market.categoryId.isNotEmpty) ...{'specs': _market.specs, 'customizations': _market.customizations},
      },
      'variants': [
        for (final v in _variants)
          if (v['name']!.text.trim().isNotEmpty)
            {
              if (v['id']!.text.isNotEmpty) 'id': v['id']!.text,
              if ((_optionAttrs[v] ?? const {}).isNotEmpty) 'attributes': _optionAttrs[v],
              if (_optionImage.containsKey(v)) 'image_url': _optionImage[v],
              'name': v['name']!.text.trim(),
              'sku': v['sku']!.text.trim(),
              'price_rwf': numOrNull(v['price_rwf']!.text) ?? 0,
              'stock': numOrNull(v['stock']!.text) ?? 0,
              'is_active': true,
              // Left out when this person may not change them: the server keeps them.
              if (barcodes) 'barcode': v['barcode']!.text.trim(),
              if (costs) 'cost_price_rwf': numOrNull(v['cost_price_rwf']!.text),
              if (promos) 'promo_price_rwf': numOrNull(v['promo_price_rwf']!.text),
            },
      ],
      if (isNew) 'stock': numOrNull(_stock.text) ?? 0,
    };
    if (body['category_id'] == null) body.remove('category_id');
    final api = ref.read(apiClientProvider);
    final ok = await runAction(
      context,
      () => sendWithImage(api, isNew ? 'POST' : 'PATCH', isNew ? '/vendor/store/products' : '/vendor/store/products/${p['id']}', body, _photo),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok != null) Navigator.pop(context, true);
  }

  Widget _datePick(String label, DateTime? value, ValueChanged<DateTime?> onPicked) => OutlinedButton(
        onPressed: () async {
          final picked = await showDatePicker(context: context, initialDate: value ?? DateTime.now(), firstDate: DateTime(2024), lastDate: DateTime(2100));
          if (picked == null) return;
          // From the start of the first day; until the end of the last one.
          onPicked(label == 'Until' ? DateTime(picked.year, picked.month, picked.day, 23, 59) : DateTime(picked.year, picked.month, picked.day));
        },
        onLongPress: () => onPicked(null),
        child: Text(value == null ? '$label: any' : '$label: ${_date(value.toIso8601String())}'),
      );

  Future<void> _addImage() async {
    final file = await chooseImage(context, ref.read(mediaPickerProvider));
    if (file == null || !mounted) return;
    final res = await runAction(context, () async {
      final form = await sendWithImage(ref.read(apiClientProvider), 'POST', '/vendor/store/products/${p['id']}/images', {}, file);
      return asJson(form);
    });
    if (res != null && mounted) setState(() => _images = stringList(res['images']));
  }

  Future<void> _removeImage(String url) async {
    final res = await runAction(context, () async => asJson(await ref.read(apiClientProvider).delete('/vendor/store/products/${p['id']}/images', data: {'image_url': url})));
    if (res != null && mounted) setState(() => _images = stringList(res['images']));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    InputDecoration label(String text, [String? hint]) => InputDecoration(labelText: trn(text), helperText: trn(hint));
    return Scaffold(
      appBar: AppBar(title: Text(isNew ? 'New product' : 'Edit ${str(p['name'])}')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        TextField(controller: _name, decoration: label('Name')),
        const SizedBox(height: 12),
        // How it is sold: a step (0.5) of a unit (kg); stock and quantities count steps.
        Row(children: [
          SizedBox(
            width: 96,
            child: TextField(
              controller: _step,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: label('Step'),
              onChanged: (_) => setState(() {}),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: DropdownButtonFormField<String>(
              initialValue: _units.contains(_unit) ? _unit : 'piece',
              decoration: label('Sold by'),
              items: [for (final u in _units) DropdownMenuItem(value: u, child: Text(u))],
              onChanged: (v) => setState(() => _unit = v ?? 'piece'),
            ),
          ),
        ]),
        Padding(
          padding: const EdgeInsets.only(top: 4, left: 4),
          child: Text('Customers buy it in steps of ${_stepText(_unit, numOrNull(_step.text) ?? 1)}.', style: theme.textTheme.bodySmall),
        ),
        const SizedBox(height: 12),
        if (_byMeasure)
          TextField(
            controller: _unitPrice,
            keyboardType: TextInputType.number,
            decoration: label('Price per $_unit (RWF)', 'The price of each step is worked out from this.'),
          )
        else
          TextField(
            controller: _price,
            keyboardType: TextInputType.number,
            decoration: label(
              _unit == 'piece' && (numOrNull(_step.text) ?? 1) == 1 ? 'Price (RWF)' : 'Price per ${_stepText(_unit, numOrNull(_step.text) ?? 1)} (RWF)',
              _variants.isNotEmpty ? 'Each option below has its own price.' : 'What customers pay.',
            ),
          ),
        const SizedBox(height: 12),
        if (_track && isNew && _variants.isEmpty) ...[
          TextField(controller: _stock, keyboardType: TextInputType.number, decoration: label('How many you have now (optional)')),
          const SizedBox(height: 12),
        ],
        ImagePickerBox(
          picked: _photo,
          existingWidget: str(p['image_url']).isEmpty ? null : AppImage(url: str(p['image_url']), width: double.infinity, height: 160),
          label: str(p['image_url']).isEmpty ? 'Main photo (optional)' : 'Replace the main photo',
          onTap: () async {
            final file = await chooseImage(context, ref.read(mediaPickerProvider));
            if (file != null) setState(() => _photo = file);
          },
        ),
        const SizedBox(height: 8),
        // Everything else is optional: kept here so shops that use barcodes, VAT, promotions or options still can.
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 8),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          title: Text('More details (optional)', style: theme.textTheme.titleSmall),
          initiallyExpanded: str(p['market_category_id']).isNotEmpty,
          subtitle: Text('Category, description, barcode, cost price, VAT, promotion, options and more.', style: theme.textTheme.bodySmall),
          children: [
            // MARKETPLACE: the global category, its specifications, options made from its choices.
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 12),
              expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
              initiallyExpanded: str(p['market_category_id']).isNotEmpty,
              title: Text('Marketplace category and specifications (optional)', style: theme.textTheme.titleSmall),
              children: [
                MarketFields(
                  value: _market,
                  onChanged: () => setState(() {}),
                  onMakeOptions: _makeOptions,
                  optionsMade: _variants.where((v) => (_optionAttrs[v] ?? const {}).isNotEmpty).length,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _categories.any((c) => str(c['id']) == _category) ? _category : '',
                  decoration: label('Category (optional)'),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('No category')),
                    for (final c in _categories) DropdownMenuItem(value: str(c['id']), child: Text(str(c['name']))),
                  ],
                  onChanged: (v) => setState(() => _category = v ?? ''),
                ),
              ),
              TextButton.icon(onPressed: _newCategory, icon: const Icon(Icons.add), label: const Text('New')),
            ]),
            const SizedBox(height: 12),
            TextField(controller: _brand, decoration: label('Brand (optional)')),
            const SizedBox(height: 12),
            TextField(controller: _sku, enabled: isNew || _may('products.manage_barcodes'), decoration: label('SKU (optional)')),
            const SizedBox(height: 12),
            if (_may('products.manage_barcodes') || _barcode.text.isNotEmpty) ...[
              TextField(controller: _barcode, enabled: _may('products.manage_barcodes'), keyboardType: TextInputType.number, decoration: label('Barcode (optional)', 'Scan or type the number on the pack.')),
              const SizedBox(height: 12),
            ],
            if (_may('products.view_cost_price') && _variants.isEmpty) ...[
              TextField(controller: _cost, enabled: _may('products.manage_cost_price'), keyboardType: TextInputType.number, decoration: label('Cost price (RWF, optional)', 'What it costs you. Customers never see it.')),
              const SizedBox(height: 12),
            ],
            if (_may('products.manage_tax')) ...[
              DropdownButtonFormField<num>(
                initialValue: _tax,
                decoration: label('VAT included in the price'),
                items: [
                  const DropdownMenuItem(value: 0, child: Text('None (exempt)')),
                  const DropdownMenuItem(value: 18, child: Text('18% VAT')),
                  if (_tax != 0 && _tax != 18) DropdownMenuItem(value: _tax, child: Text('$_tax%')),
                ],
                onChanged: (v) => setState(() => _tax = v ?? 0),
              ),
              const SizedBox(height: 12),
            ],
            if (_may('products.manage_promotions')) ...[
              Text('Promotion (optional)', style: theme.textTheme.titleSmall),
              Text('A lower price between two dates. Customers see the regular price crossed out. Leave a date empty to start now or never end.', style: theme.textTheme.bodySmall),
              const SizedBox(height: 8),
              if (_variants.isEmpty) ...[
                TextField(controller: _promo, keyboardType: TextInputType.number, decoration: label('Promotional price (RWF)')),
                const SizedBox(height: 8),
              ],
              Row(children: [
                Expanded(child: _datePick('From', _promoFrom, (d) => setState(() => _promoFrom = d))),
                const SizedBox(width: 8),
                Expanded(child: _datePick('Until', _promoUntil, (d) => setState(() => _promoUntil = d))),
              ]),
              const SizedBox(height: 12),
            ],
            DropdownButtonFormField<String>(
              initialValue: _status,
              decoration: label('Shown in the store'),
              items: const [
                DropdownMenuItem(value: 'draft', child: Text('Draft (hidden)')),
                DropdownMenuItem(value: 'published', child: Text('In the store')),
                DropdownMenuItem(value: 'archived', child: Text('Archived')),
              ],
              onChanged: (v) => setState(() => _status = v ?? 'draft'),
            ),
            const SizedBox(height: 12),
            TextField(controller: _description, maxLines: 3, decoration: label('Description (optional)')),
            const SizedBox(height: 12),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Count stock'), value: _track, onChanged: (v) => setState(() => _track = v)),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Featured'), value: _featured, onChanged: (v) => setState(() => _featured = v)),
            if (_track) ...[
              TextField(controller: _low, keyboardType: TextInputType.number, decoration: label('Warn me at (low stock, optional)')),
              const SizedBox(height: 12),
            ],
            const SizedBox(height: 16),
            Row(children: [
              Expanded(child: Text('Options (optional: size, colour, model…)', style: theme.textTheme.titleSmall)),
              TextButton.icon(
                onPressed: () => setState(() => _variants.add(_blankOption())),
                icon: const Icon(Icons.add),
                label: const Text('Add option'),
              ),
            ]),
            if (_variants.isEmpty) Text('None: the product has one price and one stock count.', style: theme.textTheme.bodySmall),
            for (final v in _variants)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(children: [
                  Expanded(flex: 3, child: TextField(controller: v['name'], decoration:  InputDecoration(labelText: trn('Option'), hintText: trn('Large / Black')))),
                  const SizedBox(width: 6),
                  Expanded(flex: 2, child: TextField(controller: v['price_rwf'], keyboardType: TextInputType.number, decoration:  InputDecoration(labelText: trn('Price')))),
                  const SizedBox(width: 6),
                  Expanded(
                    flex: 2,
                    child: TextField(controller: v['stock'], enabled: v['id']!.text.isEmpty, keyboardType: TextInputType.number, decoration:  InputDecoration(labelText: trn('Stock'))),
                  ),
                  IconButton(
                    tooltip: trn('Remove option'),
                    onPressed: () => setState(() {
                      _variants.remove(v);
                      _optionAttrs.remove(v);
                      _optionImage.remove(v);
                    }),
                    icon: const Icon(Icons.remove_circle_outline),
                  ),
                ]),
              ),
            // Per option: its own picture (one of the product's photos), once the product has photos.
            if (!isNew && _images.isNotEmpty)
              for (final v in _variants)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: _images.contains(_optionImage[v]) ? _optionImage[v] : '',
                    decoration: InputDecoration(labelText: trn('Picture for this option (optional)'), helperText: v['name']!.text),
                    items: [
                      const DropdownMenuItem(value: '', child: Text("The product's main photo")),
                      for (final (n, url) in _images.indexed) DropdownMenuItem(value: url, child: Text('Photo ${n + 1}')),
                    ],
                    onChanged: (url) => setState(() => _optionImage[v] = url ?? ''),
                  ),
                ),
            // Per option: barcode, cost and promotional price, for those who may change them.
            for (final v in _variants)
              if (_may('products.manage_barcodes') || _may('products.view_cost_price') || _may('products.manage_promotions'))
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(children: [
                    if (_may('products.manage_barcodes')) Expanded(child: TextField(controller: v['barcode'], keyboardType: TextInputType.number, decoration: InputDecoration(labelText: trn('Barcode'), helperText: v['name']!.text))),
                    if (_may('products.view_cost_price')) ...[const SizedBox(width: 6), Expanded(child: TextField(controller: v['cost_price_rwf'], enabled: _may('products.manage_cost_price'), keyboardType: TextInputType.number, decoration: InputDecoration(labelText: trn('Cost price'))))],
                    if (_may('products.manage_promotions')) ...[const SizedBox(width: 6), Expanded(child: TextField(controller: v['promo_price_rwf'], keyboardType: TextInputType.number, decoration: InputDecoration(labelText: trn('Promo price'))))],
                  ]),
                ),
            if (!isNew) ...[
              const SizedBox(height: 16),
              Text('Photos', style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final url in _images)
                  Stack(clipBehavior: Clip.none, children: [
                    AppImage(url: url, width: 64, height: 64, radius: 12),
                    Positioned(
                      right: -8,
                      top: -8,
                      child: IconButton.filledTonal(
                        tooltip: trn('Remove photo'),
                        iconSize: 14,
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _removeImage(url),
                        icon: const Icon(Icons.close),
                      ),
                    ),
                  ]),
                InkWell(
                  onTap: _addImage,
                  child: Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(border: Border.all(color: theme.colorScheme.outline), borderRadius: BorderRadius.circular(12)),
                    child: const Icon(Icons.add_photo_alternate_outlined),
                  ),
                ),
              ]),
            ],
          ],
        ),
        const SizedBox(height: 20),
        FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Saving…' : 'Save')),
      ]),
    );
  }
}

class _StockDialog extends ConsumerStatefulWidget {
  const _StockDialog({required this.product});
  final Json product;
  @override
  ConsumerState<_StockDialog> createState() => _StockDialogState();
}

class _StockDialogState extends ConsumerState<_StockDialog> {
  late final variants = asJsonList(widget.product['variants']);
  late String _variant = variants.isEmpty ? '' : str(variants.first['id']);
  final _delta = TextEditingController();
  final _note = TextEditingController();
  final _batchNumber = TextEditingController();
  DateTime? _expiry;
  String _batch = '';
  String _reason = 'received';

  /// Batches of this product (or the chosen option) not all thrown away yet.
  List<Json> get _batches => [
        for (final b in asJsonList(widget.product['batches']))
          if (intOf(b['quantity']) > intOf(b['written_off']) && (variants.isEmpty || str(b['variant_id']) == _variant)) b,
      ];

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    final hasVariants = boolOf(p['has_variants']);
    return AlertDialog(
      title: Text('Stock: ${str(p['name'])}'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (hasVariants)
            DropdownButtonFormField<String>(
              initialValue: _variant,
              decoration:  InputDecoration(labelText: trn('Option')),
              items: [for (final v in variants) DropdownMenuItem(value: str(v['id']), child: Text('${str(v['name'])} (${intOf(v['stock'])} in stock)'))],
              onChanged: (v) => setState(() => _variant = v ?? ''),
            )
          else
            Align(alignment: Alignment.centerLeft, child: Text('${_amount(p, 'stock_label', p['stock'])} in stock now.')),
          const SizedBox(height: 10),
          TextField(
            controller: _delta,
            keyboardType: const TextInputType.numberWithOptions(signed: true),
            decoration: InputDecoration(
              labelText: trn('Change'),
              helperMaxLines: 3,
              helperText: trn(str(p['unit'], 'piece') != 'piece'
                  ? 'Counted in steps of ${str(p['step_label'])}: 4 adds ${_stepText(str(p['unit']), 4 * _num(p['unit_amount'], 1))}, -2 removes two steps.'
                  : 'Positive adds stock (e.g. 5), negative removes it (e.g. -2).'),
            ),
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            initialValue: _reason,
            decoration:  InputDecoration(labelText: trn('Why')),
            items: const [
              DropdownMenuItem(value: 'received', child: Text('Received a delivery')),
              DropdownMenuItem(value: 'count', child: Text('Stock count correction')),
              DropdownMenuItem(value: 'damaged', child: Text('Damaged or expired')),
              DropdownMenuItem(value: 'returned', child: Text('Returned by a customer')),
              DropdownMenuItem(value: 'other', child: Text('Other')),
            ],
            onChanged: (v) => setState(() => _reason = v ?? 'received'),
          ),
          if (_reason == 'received') ...[
            const SizedBox(height: 10),
            TextField(controller: _batchNumber, decoration: InputDecoration(labelText: trn('Batch number (optional)'))),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                icon: const Icon(Icons.event_outlined),
                label: Text(_expiry == null ? 'Expiry date (optional)' : 'Expires ${_date(_expiry!.toIso8601String())}'),
                onPressed: () async {
                  final picked = await showDatePicker(context: context, initialDate: DateTime.now().add(const Duration(days: 30)), firstDate: DateTime.now().subtract(const Duration(days: 30)), lastDate: DateTime(2100));
                  if (picked != null) setState(() => _expiry = DateTime(picked.year, picked.month, picked.day, 23, 59));
                },
              ),
            ),
          ],
          if (_reason == 'damaged' && _batches.isNotEmpty) ...[
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              initialValue: _batch,
              decoration: InputDecoration(labelText: trn('From which batch (optional)')),
              items: [
                const DropdownMenuItem(value: '', child: Text('Not a particular batch')),
                for (final b in _batches)
                  DropdownMenuItem(
                    value: str(b['id']),
                    child: Text('${str(b['batch_number'], 'No number')}${str(b['expiry_date']).isEmpty ? '' : ' · ${_date(b['expiry_date'])}'} · ${intOf(b['quantity']) - intOf(b['written_off'])} left'),
                  ),
              ],
              onChanged: (v) => setState(() => _batch = v ?? ''),
            ),
          ],
          const SizedBox(height: 10),
          TextField(controller: _note, decoration:  InputDecoration(labelText: trn('Note (optional)'))),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(
          onPressed: () async {
            final ok = await runAction(
              context,
              () => ref.read(apiClientProvider).post('/vendor/store/products/${p['id']}/stock', data: {
                'delta': numOrNull(_delta.text) ?? 0,
                'reason': _reason,
                'note': _note.text.trim(),
                if (hasVariants) 'variant_id': _variant,
                if (_reason == 'received' && _batchNumber.text.trim().isNotEmpty) 'batch_number': _batchNumber.text.trim(),
                if (_reason == 'received' && _expiry != null) 'expiry_date': _expiry!.toUtc().toIso8601String(),
                if (_reason == 'damaged' && _batch.isNotEmpty) 'batch_id': _batch,
              }),
            );
            if (ok != null && context.mounted) Navigator.pop(context, true);
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- groceries

/// Every stock change of a product: sales, deliveries, corrections, substitutions.
class _StockHistoryScreen extends ConsumerWidget {
  const _StockHistoryScreen({required this.product});
  final Json product;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final key = '/vendor/store/products/${product['id']}/stock-history';
    final data = ref.watch(moduleGetProvider(key));
    return Scaffold(
      appBar: AppBar(title: Text('Stock history: ${str(product['name'])}')),
      body: data.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('$e'))),
        data: (json) {
          final rows = asJsonList(json['movements']);
          if (rows.isEmpty) return const Center(child: Text('No stock changes yet'));
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(moduleGetProvider(key)),
            child: ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: rows.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (_, i) {
                final m = rows[i];
                final up = _num(m['delta']) > 0;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SizedBox(
                      width: 84,
                      child: Text(str(m['delta_label']), style: TextStyle(fontWeight: FontWeight.w900, color: up ? Colors.green.shade700 : theme.colorScheme.error)),
                    ),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(
                          [str(m['reason_label']), str(m['variant_name']), str(m['order_number'])].where((x) => x.isNotEmpty).join(' · '),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        if (str(m['note']).isNotEmpty) Text(str(m['note']), style: theme.textTheme.bodySmall),
                        Text(
                          '${formatDateTime(dateOrNull(m['at']))}${str(m['by']).isNotEmpty ? ' · ${str(m['by'])}' : ''}',
                          style: theme.textTheme.bodySmall,
                        ),
                      ]),
                    ),
                  ]),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

/// An item ran out: replace it with a similar product (only when the customer
/// allowed it; the server never charges more) or take it off (refunded if paid).
/// Pops with the server's answer.
class _UnavailableScreen extends ConsumerStatefulWidget {
  const _UnavailableScreen({required this.order, required this.line});
  final Json order;
  final Json line;

  @override
  ConsumerState<_UnavailableScreen> createState() => _UnavailableScreenState();
}

class _UnavailableScreenState extends ConsumerState<_UnavailableScreen> {
  String _search = '';
  String? _product;
  String? _variant;
  bool _busy = false;

  // 'similar': replace now; 'ask': offer it and the customer decides.
  bool get _allowed => const ['similar', 'ask'].contains(widget.line['substitution']);
  bool get _ask => widget.line['substitution'] == 'ask';

  Future<void> _send(Map<String, dynamic> body) async {
    setState(() => _busy = true);
    final res = await runAction(
      context,
      () async => asJson(await ref.read(apiClientProvider).post('/vendor/store/orders/${widget.order['id']}/items/${widget.line['id']}/unavailable', data: body)),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (res != null) Navigator.pop(context, res);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = widget.line;
    final key = withQuery('/vendor/store/products', {'search': _search, 'limit': 30});
    final products = _allowed ? ref.watch(moduleGetProvider(key)) : null;
    final choices = asJsonList(products?.value?['products'])
        .where((p) => str(p['id']) != str(l['product_id']) && str(p['status']) == 'published' && boolOf(p['in_stock'], true))
        .toList();
    return Scaffold(
      appBar: AppBar(title: Text('${str(l['name'])} is not available')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        Text(
          '${str(widget.order['order_number'])} · ${str(l['quantity_label'], '${intOf(l['quantity'])}×')} · ${formatRwf(intOf(l['subtotal_rwf']))}',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 10),
        if (_allowed) ...[
          Text(_ask
              ? 'The customer said: ask me first. Pick a replacement to offer them, or take it off. They answer yes or no; they never pay more than they ordered.'
              : 'The customer said: replace it with something similar. Pick a replacement, or take it off. They never pay more than they ordered: a cheaper one refunds the difference.'),
          const SizedBox(height: 10),
          TextField(
            decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: trn('Find a similar product')),
            onSubmitted: (v) => setState(() => _search = v.trim()),
          ),
          const SizedBox(height: 8),
          if (products == null || products.isLoading && !products.hasValue)
            const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
          else if (choices.isEmpty)
            Padding(padding: const EdgeInsets.all(12), child: Text('No other products in stock${_search.isNotEmpty ? ' for this search' : ''}.'))
          else
            for (final p in choices)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(str(p['name']), style: const TextStyle(fontWeight: FontWeight.w800)),
                    Text('${formatRwf(intOf(p['price_rwf']))} / ${str(p['step_label'], '1 piece')}', style: theme.textTheme.bodySmall),
                    const SizedBox(height: 6),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      if (asJsonList(p['variants']).isEmpty)
                        ChoiceChip(
                          label: Text(_product == str(p['id']) ? 'Picked' : 'Pick'),
                          selected: _product == str(p['id']),
                          onSelected: (_) => setState(() {
                            _product = str(p['id']);
                            _variant = null;
                          }),
                        )
                      else
                        for (final v in asJsonList(p['variants']).where((v) => boolOf(v['in_stock'], true)))
                          ChoiceChip(
                            label: Text(str(v['name'])),
                            selected: _variant == str(v['id']),
                            onSelected: (_) => setState(() {
                              _product = str(p['id']);
                              _variant = str(v['id']);
                            }),
                          ),
                    ]),
                  ]),
                ),
              ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _product == null || _busy ? null : () => _send({'substitute_product_id': _product, 'substitute_variant_id': ?_variant}),
            icon: const Icon(Icons.swap_horiz_rounded),
            label: Text(_ask ? 'Offer to the customer' : 'Replace'),
          ),
        ] else
          Text("The customer said: do not replace it. It will be taken off the order${widget.order['payment_status'] == 'paid' ? ' and refunded' : ''}."),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(foregroundColor: theme.colorScheme.error),
          onPressed: _busy ? null : () => _send({}),
          icon: const Icon(Icons.remove_shopping_cart_outlined),
          label: const Text('Take it off the order'),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------- categories

class _CategoriesTab extends ConsumerWidget {
  const _CategoriesTab();

  static const _key = '/vendor/store/categories';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ws = ref.watch(workspaceProvider).value;
    final canAdd = ws?.can('categories.create') ?? false;
    final canEdit = (ws?.can('categories.update') ?? false) || (ws?.can('categories.delete') ?? false);
    final data = ref.watch(moduleGetProvider(_key));
    final api = ref.read(apiClientProvider);
    void reload() => ref.invalidate(moduleGetProvider(_key));
    return RefreshIndicator(
      onRefresh: () async => reload(),
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
        if (canAdd)
          FilledButton.icon(
            onPressed: () async {
              final name = await askText(context, title: 'New category', hint: 'e.g. Coffee beans', okLabel: 'Add');
              if (name == null || name.isEmpty || !context.mounted) return;
              await runAction(context, () => api.post(_key, data: {'name': name}));
              reload();
            },
            icon: const Icon(Icons.add),
            label: const Text('Add a category'),
          ),
        const SizedBox(height: 12),
        ...data.when(
          loading: () => [const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))],
          error: (e, _) => [ErrorState(error: e, onRetry: reload)],
          data: (json) {
            final list = asJsonList(json['categories']);
            if (list.isEmpty) return [const SizedBox(height: 240, child: EmptyState(icon: Icons.sell_outlined, title: 'No categories yet'))];
            return [
              AppCard(
                padding: EdgeInsets.zero,
                child: Column(children: [
                  for (final c in list)
                    ListTile(
                      title: Text(str(c['name']), style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text('${intOf(c['product_count'])} product${intOf(c['product_count']) == 1 ? '' : 's'}'),
                      trailing: canEdit
                          ? Row(mainAxisSize: MainAxisSize.min, children: [
                              IconButton(
                                tooltip: trn('Rename'),
                                icon: const Icon(Icons.edit_outlined),
                                onPressed: () async {
                                  final name = await askText(context, title: 'New name', initial: str(c['name']));
                                  if (name == null || name.isEmpty || !context.mounted) return;
                                  await runAction(context, () => api.patch('$_key/${c['id']}', data: {'name': name}));
                                  reload();
                                },
                              ),
                              IconButton(
                                tooltip: trn('Remove'),
                                icon: Icon(Icons.delete_outline, color: Theme.of(context).colorScheme.error),
                                onPressed: () async {
                                  final yes = await confirm(context, title: 'Remove ${str(c['name'])}?', message: 'Its products stay, without a category.', confirmLabel: 'Remove', destructive: true);
                                  if (!yes || !context.mounted) return;
                                  await runAction(context, () => api.delete('$_key/${c['id']}'));
                                  reload();
                                },
                              ),
                            ])
                          : null,
                    ),
                ]),
              ),
            ];
          },
        ),
      ]),
    );
  }
}

/// What the customer chose if an item runs out.
const _substitutionText = {
  'similar': 'If out: replace with something similar',
  'ask': 'If out: ask the customer first',
  'none': 'If out: do not replace',
};

/// Sold by weight or volume: weighed while picking.
const _weighedUnits = ['kg', 'g', 'litre', 'ml'];

/// "12 Dec 2026" from an ISO date (the phone's local day).
String _date(Object? iso) {
  final d = DateTime.tryParse('${iso ?? ''}')?.toLocal();
  if (d == null) return '';
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${d.day} ${months[d.month - 1]} ${d.year}';
}

/// "Costs you 600 RWF · margin 25%" (staff who may see costs).
String _costLine(Json p) {
  final cost = intOf(p['cost_price_rwf']);
  final price = intOf(p['price_rwf']);
  return 'Costs you ${formatRwf(cost)}${price > 0 ? ' · margin ${((price - cost) / price * 100).round()}%' : ''}';
}
