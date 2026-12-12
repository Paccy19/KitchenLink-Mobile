import '../../i18n/language.dart';
import 'package:flutter/material.dart' hide Text;
import '../../i18n/kl_text.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/json.dart';
import '../../core/providers.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/components.dart';
import '../../core/widgets/feedback.dart';
import '../workspace/workspace.dart';
import 'module_common.dart';

/// Selling at the till on the phone (the website's TillTab): type or scan a
/// barcode (a Bluetooth scanner types like a keyboard) or search, adjust
/// quantities, take the payment and give change. The server prices the sale,
/// takes the stock and records the payment in the cashier's open till.
class TillTab extends ConsumerStatefulWidget {
  const TillTab({super.key});
  @override
  ConsumerState<TillTab> createState() => _TillTabState();
}

class _Line {
  _Line({required this.productId, required this.variantId, required this.name, required this.price});
  final String productId;
  final String? variantId;
  final String name;
  final int price;
  int quantity = 1;
  String get key => '$productId:${variantId ?? ''}';
}

const _methods = [('cash', 'Cash', 'invoices.cash'), ('mobile_money', 'Mobile Money', 'invoices.digital'), ('card', 'Card', 'invoices.digital'), ('other', 'Other', 'invoices.digital')];

class _TillTabState extends ConsumerState<TillTab> {
  final _code = TextEditingController();
  final _tendered = TextEditingController();
  final List<_Line> _cart = [];
  String _search = '';
  String _method = 'cash';
  String _key = _newKey();
  bool _busy = false;
  Json? _done;

  static String _newKey() => 'till-${DateTime.now().microsecondsSinceEpoch}';
  int get _total => _cart.fold(0, (s, l) => s + l.price * l.quantity);

  @override
  void dispose() {
    _code.dispose();
    _tendered.dispose();
    super.dispose();
  }

  void _add(String productId, String? variantId, String name, int price) => setState(() {
        final existing = _cart.where((l) => l.key == '$productId:${variantId ?? ''}').firstOrNull;
        if (existing != null) {
          existing.quantity += 1;
        } else {
          _cart.add(_Line(productId: productId, variantId: variantId, name: name, price: price));
        }
      });

  Future<void> _scan() async {
    final code = _code.text.trim();
    if (code.isEmpty) return;
    final hit = await runAction(context, () async => asJson(await ref.read(apiClientProvider).get(withQuery('/vendor/store/till/lookup', {'code': code}))));
    if (hit == null || !mounted) return;
    _code.clear();
    if (boolOf(hit['needs_variant'])) {
      setState(() => _search = str(hit['name']));
      return;
    }
    _add(str(hit['product_id']), hit['variant_id'] == null ? null : str(hit['variant_id']), str(hit['name']), intOf(hit['price_rwf']));
  }

  Future<void> _sell() async {
    final tendered = int.tryParse(_tendered.text.trim());
    setState(() => _busy = true);
    final result = await runAction(
      context,
      () async => asJson(await ref.read(apiClientProvider).post('/vendor/store/till/sales', data: {
        'idempotency_key': _key,
        'lines': [for (final l in _cart) {'product_id': l.productId, if (l.variantId != null) 'variant_id': l.variantId, 'quantity': l.quantity}],
        'payments': [{'method': _method, 'amount_rwf': _total}],
        if (_method == 'cash' && tendered != null) 'cash_tendered_rwf': tendered,
      })),
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (result != null) _done = result;
    });
  }

  void _next() => setState(() {
        _done = null;
        _cart.clear();
        _tendered.clear();
        _key = _newKey();
      });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ws = ref.watch(workspaceProvider).value;
    final methods = _methods.where((m) => (ws?.can('invoices.process_payment') ?? false) || (ws?.can(m.$3) ?? false)).toList();
    if (methods.isNotEmpty && !methods.any((m) => m.$1 == _method)) _method = methods.first.$1;
    if (_done != null) {
      final d = _done!;
      return ListView(padding: const EdgeInsets.all(16), children: [
        Text('Sold · ${formatRwf(intOf(d['total_rwf']))}', style: theme.textTheme.headlineSmall),
        const SizedBox(height: 8),
        for (final l in asJsonList(d['lines'])) Text('${str(l['quantity_label'])} ${str(l['name'])} · ${formatRwf(intOf(l['subtotal_rwf']))}'),
        if (intOf(d['change_rwf']) > 0)
          Padding(padding: const EdgeInsets.only(top: 12), child: Text('Change: ${formatRwf(intOf(d['change_rwf']))}', style: theme.textTheme.headlineSmall?.copyWith(color: Colors.green.shade700))),
        if (str(d['invoice_number']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Receipt ${str(d['invoice_number'])} is in Bills & till.', style: theme.textTheme.bodySmall)),
        const SizedBox(height: 16),
        FilledButton(onPressed: _next, child: const Text('Next customer')),
      ]);
    }
    final searchKey = withQuery('/vendor/store/products', {'search': _search, 'status': 'published', 'limit': 12});
    final found = _search.trim().length >= 2 ? ref.watch(moduleGetProvider(searchKey)) : null;
    final tendered = int.tryParse(_tendered.text.trim());
    final change = tendered == null ? null : tendered - _total;
    return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
      TextField(
        controller: _code,
        decoration: InputDecoration(prefixIcon: const Icon(Icons.qr_code_scanner_rounded), hintText: trn('Scan a barcode (or type it) and press Enter')),
        textInputAction: TextInputAction.search,
        onSubmitted: (_) => _scan(),
      ),
      const SizedBox(height: 8),
      TextField(decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: trn('Or search by name')), onChanged: (v) => setState(() => _search = v)),
      if (found != null)
        ...found.when(
          loading: () => [const Padding(padding: EdgeInsets.all(12), child: LinearProgressIndicator())],
          error: (e, _) => [ErrorState(error: e)],
          data: (json) => [
            for (final p in asJsonList(json['products']))
              if (boolOf(p['has_variants']))
                for (final v in asJsonList(p['variants']).where((v) => v['is_active'] != false))
                  ListTile(dense: true, title: Text('${str(p['name'])} (${str(v['name'])})'), subtitle: Text(formatRwf(intOf(v['price_rwf']))), trailing: const Icon(Icons.add_circle_outline), onTap: () => _add(str(p['id']), str(v['id']), '${str(p['name'])} (${str(v['name'])})', intOf(v['price_rwf'])))
              else
                ListTile(dense: true, enabled: boolOf(p['in_stock'], true), title: Text(str(p['name'])), subtitle: Text('${formatRwf(intOf(p['price_rwf']))} / ${str(p['step_label'])}'), trailing: const Icon(Icons.add_circle_outline), onTap: () => _add(str(p['id']), null, str(p['name']), intOf(p['price_rwf']))),
          ],
        ),
      const SizedBox(height: 12),
      AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Sale', style: theme.textTheme.titleMedium),
          if (_cart.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text('Scan or add products.', style: theme.textTheme.bodySmall)),
          for (final l in _cart)
            Row(children: [
              Expanded(child: Text(l.name, maxLines: 2, overflow: TextOverflow.ellipsis)),
              IconButton(tooltip: trn('One less ${l.name}'), onPressed: () => setState(() => l.quantity > 1 ? l.quantity -= 1 : _cart.remove(l)), icon: const Icon(Icons.remove_circle_outline)),
              Text('${l.quantity}', style: const TextStyle(fontWeight: FontWeight.w800)),
              IconButton(tooltip: trn('One more ${l.name}'), onPressed: () => setState(() => l.quantity += 1), icon: const Icon(Icons.add_circle_outline)),
              SizedBox(width: 84, child: Text(formatRwf(l.price * l.quantity), textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w700))),
            ]),
          const Divider(),
          Row(children: [Expanded(child: Text('Total', style: theme.textTheme.titleMedium)), Text(formatRwf(_total), style: theme.textTheme.titleMedium)]),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: _method,
            decoration: InputDecoration(labelText: trn('Paid with')),
            items: [for (final m in methods) DropdownMenuItem(value: m.$1, child: Text(m.$2))],
            onChanged: (v) => setState(() => _method = v ?? 'cash'),
          ),
          if (_method == 'cash') ...[
            const SizedBox(height: 8),
            TextField(
              controller: _tendered,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: trn('Cash handed over (optional)'), helperText: change != null && change >= 0 ? 'Change: ${formatRwf(change)}' : trn('To work out the change.')),
              onChanged: (_) => setState(() {}),
            ),
          ],
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _busy || _cart.isEmpty || methods.isEmpty || (change != null && change < 0) ? null : _sell,
            child: Text(_busy ? 'Selling…' : 'Complete sale · ${formatRwf(_total)}'),
          ),
          const SizedBox(height: 6),
          Text('Your till must be open (Bills & till → Cashier till). Every payment is counted when you close it.', style: theme.textTheme.bodySmall),
        ]),
      ),
    ]);
  }
}
