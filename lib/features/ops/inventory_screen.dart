import 'package:flutter/material.dart' hide Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/formatters.dart';
import '../../i18n/kl_text.dart';
import '../../i18n/language.dart';
import '../../ui/vendor_types.dart' show serviceOfType;
import '../auth/application/session.dart';
import 'floor_screens.dart' show selectField;
import 'ops_kit.dart';

/// Each reason and who may record it (the same rule the server applies): id, label, sign, permissions.
const _reasons = <(String, String, int, List<String>)>[
  ('purchase', 'Bought / received', 1, ['inventory.receive_deliveries', 'inventory.add', 'inventory.adjust']),
  ('return', 'Returned to stock', 1, ['inventory.add', 'inventory.adjust']),
  ('usage', 'Used', -1, ['inventory.remove', 'inventory.adjust']),
  ('waste', 'Wasted / spoiled', -1, ['inventory.waste', 'inventory.remove', 'inventory.adjust']),
  ('adjustment', 'Count correction (+ or −)', 0, ['inventory.adjust', 'inventory.update']),
];
const _kindPermission = {'ingredient': 'inventory.ingredients', 'raw_material': 'inventory.raw_materials'};
const _poTone = {'draft': Tone.neutral, 'sent': Tone.info, 'partially_received': Tone.warning, 'received': Tone.success, 'cancelled': Tone.danger};
const _poLabel = {'draft': 'Draft', 'sent': 'Sent', 'partially_received': 'Part received', 'received': 'Received', 'cancelled': 'Cancelled'};

String _num(Object? v) {
  final d = doubleOrNull(v) ?? 0;
  return d == d.roundToDouble() ? d.toInt().toString() : d.toStringAsFixed(3).replaceFirst(RegExp(r'0+$'), '');
}

/// Inventory (the website's VendorInventoryPage): stock per department, every
/// change recorded, low-stock warnings, purchase orders and suppliers. For a
/// grocery shop it is "Suppliers & purchases" (its stock is its products).
class InventoryScreen extends ConsumerStatefulWidget {
  const InventoryScreen({super.key});

  @override
  ConsumerState<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends ConsumerState<InventoryScreen> {
  String? tab;

  @override
  Widget build(BuildContext context) {
    final ws = ref.watch(workspaceProvider).value ?? const KitchenWorkspace();
    final grocery = serviceOfType(ref.watch(vendorProvider).vendorType) == 'grocery';
    final buying = ws.canIn('inventory.purchase_orders') || ws.canIn('inventory.receive_deliveries');
    final tabs = {if (!grocery) 'stock': 'Stock', if (!grocery) 'movements': 'History', if (buying) 'orders': 'Orders', if (ws.canIn('inventory.suppliers')) 'suppliers': 'Suppliers'};
    final current = tabs.containsKey(tab) ? tab! : (tabs.isEmpty ? 'stock' : tabs.keys.first);
    return Scaffold(
      appBar: AppBar(title: Text(grocery ? 'Suppliers & purchases' : 'Inventory')),
      body: Column(
        children: [
          if (grocery)
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Note('Order from suppliers. Stock goes up only when you receive what arrived.', tone: Tone.info),
            ),
          if (tabs.length > 1)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: SizedBox(
                width: double.infinity,
                child: Segments<String>(value: current, options: tabs, onChanged: (v) => setState(() => tab = v)),
              ),
            ),
          Expanded(
            child: switch (current) {
              'movements' => const _MovementsTab(),
              'orders' => _PurchaseOrdersTab(grocery: grocery),
              'suppliers' => const _SuppliersTab(),
              _ => const _StockTab(),
            },
          ),
        ],
      ),
    );
  }
}

class _StockTab extends ConsumerStatefulWidget {
  const _StockTab();

  @override
  ConsumerState<_StockTab> createState() => _StockTabState();
}

class _StockTabState extends ConsumerState<_StockTab> with OpsPage {
  String department = '';
  bool lowOnly = false;
  String category = '';
  List<Json> suppliers = const [];

  @override
  Future<Object?> fetch() async {
    if (ws.canIn('inventory.suppliers') || ws.canIn('inventory.view')) {
      try {
        suppliers = asJsonList(asJson(await api.get('/vendor/suppliers'))['suppliers']);
      } catch (_) {
        // Only needed in the forms.
      }
    }
    return api.get(
      '/vendor/inventory',
      query: {if (department.isNotEmpty) 'department_id': department == 'none' ? 'none' : department, if (lowOnly) 'low': 'true', if (category.isNotEmpty) 'category': category},
    );
  }

  void _reload() {
    data = null;
    load();
  }

  bool _canIn(String p, Json item) => ws.canIn(p, strOrNull(item['department_id']));

  Future<void> _open(Widget sheet, String success) async {
    final saved = await showModalBottomSheet<bool>(context: context, isScrollControlled: true, showDragHandle: true, builder: (_) => sheet);
    if (saved == true) {
      await load(silent: true);
      if (mounted) showSuccess(context, success);
    }
  }

  @override
  Widget build(BuildContext context) {
    final departments = ws.departments;
    final summary = asJson(data?['summary']);
    final categories = stringList(data?['categories']);
    final canAdd = ws.canIn('inventory.add') || ws.canIn('inventory.ingredients') || ws.canIn('inventory.raw_materials');
    Widget stat(String label, String value, {bool warn = false}) => Expanded(
      child: AppCard(
        color: warn ? toneColors(context, Tone.warning).background : null,
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: Theme.of(context).textTheme.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(
              value,
              style: const TextStyle(fontWeight: FontWeight.w900),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
    return body(
      header: [
        if (canAdd)
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: () => _open(_ItemForm(item: null, categories: categories, departments: departments, suppliers: suppliers), 'Item added.'),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add item'),
            ),
          ),
        const SizedBox(height: 6),
        Row(
          children: [
            stat(tr('Items'), '${intOf(summary['count'])}'),
            const SizedBox(width: 6),
            stat(tr('Running low'), '${intOf(summary['low'])}', warn: intOf(summary['low']) > 0),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            stat(tr('Out of stock'), '${intOf(summary['out'])}', warn: intOf(summary['out']) > 0),
            const SizedBox(width: 6),
            stat(tr('Stock value'), formatRwf(intOf(summary['stock_value_rwf']))),
          ],
        ),
        const SizedBox(height: 8),
        DepartmentChips(
          departments: departments,
          value: department,
          includeNone: true,
          onChanged: (v) => setState(() {
            department = v;
            _reload();
          }),
        ),
        Row(
          children: [
            FilterChip(
              label: const Text('Low only'),
              selected: lowOnly,
              onSelected: (v) => setState(() {
                lowOnly = v;
                _reload();
              }),
            ),
            const Spacer(),
            if (ws.canIn('inventory.categories') && category.isNotEmpty)
              TextButton(
                onPressed: () async {
                  final to = await askText(context, title: 'Rename "$category" to', message: 'Empty removes it.', initial: category, confirmLabel: 'Rename');
                  if (to == null) return;
                  final r = await run('cat', () => api.patch('/vendor/inventory/categories', data: {'from': category, 'to': to}), success: 'Category renamed.', reload: false);
                  if (r != null) {
                    setState(() {
                      category = to;
                      _reload();
                    });
                  }
                },
                child: const Text('Rename'),
              ),
          ],
        ),
        if (categories.isNotEmpty)
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final c in ['', ...categories])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(c.isEmpty ? 'All' : c),
                      selected: category == c,
                      onSelected: (_) => setState(() {
                        category = c;
                        _reload();
                      }),
                    ),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 8),
      ],
      (json) {
        final items = asJsonList(json['items']);
        if (items.isEmpty) return [const EmptyState(icon: Icons.inventory_2_outlined, title: 'No stock items', message: 'Add ingredients and supplies (coffee beans, flour, cups…) to track them.')];
        final small = Theme.of(context).textTheme.bodySmall;
        return [
          for (final item in items)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AppCard(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(str(item['name']), style: const TextStyle(fontWeight: FontWeight.w900)),
                              Text(
                                [
                                  str(item['category']),
                                  item['kind'] == 'raw_material'
                                      ? tr('Raw material')
                                      : item['kind'] == 'supply'
                                      ? tr('Supply')
                                      : tr('Ingredient'),
                                  str(item['supplier_name']),
                                  str(item['department_name']),
                                ].where((s) => s.isNotEmpty).join(' · '),
                                style: small,
                              ),
                            ],
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text('${_num(item['quantity'])} ${str(item['unit'])}', style: const TextStyle(fontWeight: FontWeight.w900)),
                            if (boolOf(item['is_out']))
                              const StatusChip(label: 'Out', tone: Tone.danger, dense: true)
                            else if (boolOf(item['is_low']))
                              const StatusChip(label: 'Low', tone: Tone.warning, dense: true, icon: Icons.warning_amber_rounded),
                            if (doubleOrNull(item['low_stock_threshold']) != null && doubleOrNull(item['low_stock_threshold'])! > 0)
                              Text('${tr('Alert at')} ${_num(item['low_stock_threshold'])}', style: small),
                          ],
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 2,
                      alignment: WrapAlignment.end,
                      children: [
                        if (_reasons.any((r) => r.$4.any((p) => _canIn(p, item))))
                          TextButton.icon(
                            onPressed: () => _open(_AdjustForm(item: item, suppliers: suppliers), 'Stock changed.'),
                            icon: const Icon(Icons.swap_vert, size: 18),
                            label: const Text('Change'),
                          ),
                        if (_canIn('inventory.transfers', item) && departments.isNotEmpty)
                          IconButton(
                            tooltip: trn('Move to another department'),
                            onPressed: () => _open(_TransferForm(item: item, departments: departments), 'Stock moved.'),
                            icon: const Icon(Icons.compare_arrows),
                          ),
                        if (_canIn('inventory.update', item) || (_kindPermission[item['kind']] != null && _canIn(_kindPermission[item['kind']]!, item)) || _canIn('inventory.low_stock_alerts', item))
                          IconButton(
                            tooltip: trn('Edit ${str(item['name'])}'),
                            onPressed: () => _open(_ItemForm(item: item, categories: categories, departments: departments, suppliers: suppliers), 'Saved.'),
                            icon: const Icon(Icons.edit_outlined),
                          ),
                        if (_canIn('inventory.remove', item))
                          IconButton(
                            tooltip: trn('Remove ${str(item['name'])}'),
                            color: toneColors(context, Tone.danger).foreground,
                            onPressed: busy.isNotEmpty
                                ? null
                                : () async {
                                    if (await confirm(context, title: 'Remove ${str(item['name'])}?', message: 'Its history stays in the records.', confirmLabel: 'Remove', destructive: true)) {
                                      await run('del', () => api.delete('/vendor/inventory/${Uri.encodeComponent(str(item['id']))}'), success: 'Removed.');
                                    }
                                  },
                            icon: const Icon(Icons.delete_outline),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ];
      },
    );
  }
}

/// A bottom sheet with a title, fields and one button that posts.
class _Sheet extends StatelessWidget {
  const _Sheet({required this.title, required this.children, required this.button, required this.onSubmit, this.busy = false});
  final String title;
  final List<Widget> children;
  final String button;
  final VoidCallback? onSubmit;
  final bool busy;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(context).bottom + 20),
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          for (final c in children) Padding(padding: const EdgeInsets.only(bottom: 10), child: c),
          FilledButton(onPressed: busy ? null : onSubmit, child: Text(button)),
        ],
      ),
    ),
  );
}

/// Runs [action] from a sheet and closes it with `true`, or shows the server's message.
Future<void> _submit(State state, void Function(bool) setBusy, Future<Object?> Function() action) async {
  setBusy(true);
  try {
    await action();
    if (state.mounted) Navigator.pop(state.context, true);
  } catch (e) {
    if (state.mounted) await reportFailure(state.context, e);
  } finally {
    if (state.mounted) setBusy(false);
  }
}

class _ItemForm extends ConsumerStatefulWidget {
  const _ItemForm({required this.item, required this.categories, required this.departments, required this.suppliers});
  final Json? item;
  final List<String> categories;
  final List<Json> departments;
  final List<Json> suppliers;

  @override
  ConsumerState<_ItemForm> createState() => _ItemFormState();
}

class _ItemFormState extends ConsumerState<_ItemForm> {
  Json get i => widget.item ?? const {};
  late final name = TextEditingController(text: str(i['name']));
  late final unit = TextEditingController(text: strOrNull(i['unit']) ?? 'pcs');
  final quantity = TextEditingController();
  late final threshold = TextEditingController(text: i['low_stock_threshold'] == null ? '' : _num(i['low_stock_threshold']));
  late final cost = TextEditingController(text: i['cost_per_unit_rwf'] == null ? '' : '${intOf(i['cost_per_unit_rwf'])}');
  late final sku = TextEditingController(text: str(i['sku']));
  late final category = TextEditingController(text: str(i['category']));
  late String department = str(i['department_id']);
  late String supplier = str(i['supplier_id']);
  late String kind = strOrNull(i['kind']) ?? 'ingredient';
  bool busy = false;
  bool more = false;

  @override
  void dispose() {
    for (final c in [name, unit, quantity, threshold, cost, sku, category]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ws = ref.watch(workspaceProvider).value ?? const KitchenWorkspace();
    final kinds = {
      for (final k in const {'ingredient': 'Ingredient', 'raw_material': 'Raw material', 'supply': 'Supply (cups, packaging…)'}.entries)
        if (ws.canIn('inventory.add') || ws.canIn('inventory.update') || (_kindPermission[k.key] != null && ws.canIn(_kindPermission[k.key]!)) || k.key == kind) k.key: k.value,
    };
    final api = ref.read(apiClientProvider);
    return _Sheet(
      title: widget.item == null ? 'Add stock item' : 'Edit ${str(i['name'])}',
      button: 'Save',
      busy: busy,
      onSubmit: name.text.trim().isEmpty
          ? null
          : () => _submit(this, (b) => setState(() => busy = b), () {
              final body = <String, dynamic>{
                'name': name.text.trim(),
                'unit': unit.text.trim(),
                'low_stock_threshold': double.tryParse(threshold.text) ?? 0,
                'cost_per_unit_rwf': int.tryParse(cost.text) ?? 0,
                'department_id': department.isEmpty ? null : department,
                'supplier_id': supplier.isEmpty ? null : supplier,
                'sku': sku.text.trim(),
                'category': category.text.trim(),
                'kind': kind,
              };
              return widget.item == null
                  ? api.post('/vendor/inventory', data: {...body, 'quantity': double.tryParse(quantity.text) ?? 0})
                  : api.patch('/vendor/inventory/${Uri.encodeComponent(str(i['id']))}', data: body);
            }),
      children: [
        TextField(
          controller: name,
          autofocus: widget.item == null,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: trn('Name')),
        ),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: unit,
                decoration: InputDecoration(labelText: trn('Unit'), hintText: trn('kg, L, pcs')),
              ),
            ),
            if (widget.item == null) ...[
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: quantity,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: trn('Starting quantity')),
                ),
              ),
            ],
          ],
        ),
        TextField(
          controller: threshold,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: trn('Warn me below')),
        ),
        TextButton(onPressed: () => setState(() => more = !more), child: Text(more ? 'Fewer details' : 'More details (optional)')),
        if (more) ...[
          TextField(
            controller: cost,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: trn('Cost per unit (RWF)')),
          ),
          TextField(
            controller: sku,
            decoration: InputDecoration(labelText: trn('Code / SKU')),
          ),
          Autocomplete<String>(
            initialValue: TextEditingValue(text: category.text),
            optionsBuilder: (v) => widget.categories.where((c) => c.toLowerCase().contains(v.text.toLowerCase())),
            onSelected: (v) => category.text = v,
            fieldViewBuilder: (context, controller, focus, _) => TextField(
              controller: controller,
              focusNode: focus,
              onChanged: (v) => category.text = v,
              decoration: InputDecoration(labelText: trn('Category'), hintText: trn('Dairy, Dry goods…')),
            ),
          ),
          selectField<String>('Type', kind, kinds, (v) => setState(() => kind = v ?? kind)),
          selectField<String>('Department', department, {'': 'Whole kitchen', for (final d in widget.departments) str(d['id']): str(d['name'])}, (v) => setState(() => department = v ?? '')),
          selectField<String>('Supplier', supplier, {'': 'None', for (final s in widget.suppliers) str(s['id']): str(s['name'])}, (v) => setState(() => supplier = v ?? '')),
        ],
      ],
    );
  }
}

class _AdjustForm extends ConsumerStatefulWidget {
  const _AdjustForm({required this.item, required this.suppliers});
  final Json item;
  final List<Json> suppliers;

  @override
  ConsumerState<_AdjustForm> createState() => _AdjustFormState();
}

class _AdjustFormState extends ConsumerState<_AdjustForm> {
  final delta = TextEditingController();
  final note = TextEditingController();
  String? reason;
  String supplier = '';
  bool busy = false;

  @override
  void dispose() {
    delta.dispose();
    note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ws = ref.watch(workspaceProvider).value ?? const KitchenWorkspace();
    final dept = strOrNull(widget.item['department_id']);
    final reasons = _reasons.where((r) => r.$4.any((p) => ws.canIn(p, dept))).toList();
    reason ??= reasons.isEmpty ? 'purchase' : reasons.first.$1;
    final sign = _reasons.firstWhere((r) => r.$1 == reason).$3;
    final value = double.tryParse(delta.text) ?? 0;
    final u = str(widget.item['unit']);
    return _Sheet(
      title: 'Change stock: ${str(widget.item['name'])}',
      button: 'Save change',
      busy: busy,
      onSubmit: value == 0
          ? null
          : () => _submit(
              this,
              (b) => setState(() => busy = b),
              () => ref
                  .read(apiClientProvider)
                  .post(
                    '/vendor/inventory/${Uri.encodeComponent(str(widget.item['id']))}/adjust',
                    data: {'reason': reason, 'delta': value, 'note': note.text.trim(), if (supplier.isNotEmpty) 'supplier_id': supplier},
                  ),
            ),
      children: [
        Text('${tr('Now')}: ${_num(widget.item['quantity'])} $u', style: const TextStyle(fontWeight: FontWeight.w800)),
        selectField<String>('What happened', reason, {for (final r in reasons) r.$1: r.$2}, (v) => setState(() => reason = v)),
        TextField(
          controller: delta,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: '${tr('Quantity')} ($u)',
            helperText: trn(
              sign == 0
                  ? 'Use a minus sign to lower the count.'
                  : sign > 0
                  ? 'Added to stock.'
                  : 'Taken from stock.',
            ),
          ),
        ),
        if (reason == 'purchase' && widget.suppliers.isNotEmpty)
          selectField<String>('From supplier', supplier, {'': '—', for (final s in widget.suppliers) str(s['id']): str(s['name'])}, (v) => setState(() => supplier = v ?? '')),
        TextField(
          controller: note,
          decoration: InputDecoration(labelText: trn('Note (optional)')),
        ),
      ],
    );
  }
}

class _TransferForm extends ConsumerStatefulWidget {
  const _TransferForm({required this.item, required this.departments});
  final Json item;
  final List<Json> departments;

  @override
  ConsumerState<_TransferForm> createState() => _TransferFormState();
}

class _TransferFormState extends ConsumerState<_TransferForm> {
  final quantity = TextEditingController();
  final note = TextEditingController();
  late final targets = {
    for (final d in [
      <String, dynamic>{'id': '', 'name': 'Whole kitchen'},
      ...widget.departments,
    ])
      if ((strOrNull(d['id']) ?? '') != (strOrNull(widget.item['department_id']) ?? '')) str(d['id']): str(d['name']),
  };
  late String to = targets.keys.isEmpty ? '' : targets.keys.first;
  bool busy = false;

  @override
  void dispose() {
    quantity.dispose();
    note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final u = str(widget.item['unit']);
    final q = double.tryParse(quantity.text) ?? 0;
    return _Sheet(
      title: 'Move ${str(widget.item['name'])}',
      button: 'Move stock',
      busy: busy,
      onSubmit: q <= 0
          ? null
          : () => _submit(
              this,
              (b) => setState(() => busy = b),
              () => ref
                  .read(apiClientProvider)
                  .post('/vendor/inventory/${Uri.encodeComponent(str(widget.item['id']))}/transfer', data: {'to_department_id': to.isEmpty ? null : to, 'quantity': q, 'note': note.text.trim()}),
            ),
      children: [
        Text('${tr('In')} ${str(widget.item['department_name'])}: ${_num(widget.item['quantity'])} $u', style: const TextStyle(fontWeight: FontWeight.w800)),
        selectField<String>('To', to, targets, (v) => setState(() => to = v ?? to)),
        TextField(
          controller: quantity,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: '${tr('Quantity')} ($u)'),
        ),
        TextField(
          controller: note,
          decoration: InputDecoration(labelText: trn('Note (optional)')),
        ),
      ],
    );
  }
}

class _MovementsTab extends ConsumerStatefulWidget {
  const _MovementsTab();

  @override
  ConsumerState<_MovementsTab> createState() => _MovementsTabState();
}

class _MovementsTabState extends ConsumerState<_MovementsTab> with OpsPage {
  @override
  Future<Object?> fetch() => api.get('/vendor/inventory/movements', query: {'limit': 100});

  @override
  Widget build(BuildContext context) => body((json) {
    final rows = asJsonList(json['movements']);
    if (rows.isEmpty) return [const EmptyState(icon: Icons.swap_vert, title: 'No stock changes yet')];
    final small = Theme.of(context).textTheme.bodySmall;
    return [
      for (final m in rows)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: AppCard(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                SizedBox(
                  width: 78,
                  child: Text(
                    '${(doubleOrNull(m['delta']) ?? 0) > 0 ? '+' : ''}${_num(m['delta'])} ${str(m['unit'])}',
                    textAlign: TextAlign.right,
                    style: TextStyle(fontWeight: FontWeight.w900, color: toneColors(context, (doubleOrNull(m['delta']) ?? 0) < 0 ? Tone.danger : Tone.success).foreground),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        str(m['item_name']),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text([str(m['reason']), str(m['order_number']), str(m['note']), str(m['by'])].where((s) => s.isNotEmpty).join(' · '), style: small),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(whenLabel(m['at']), style: small),
                    Text('${tr('left')} ${_num(m['quantity_after'])}', style: small),
                  ],
                ),
              ],
            ),
          ),
        ),
    ];
  });
}

/// Orders to suppliers: receiving one adds the stock and records the expense.
class _PurchaseOrdersTab extends ConsumerStatefulWidget {
  const _PurchaseOrdersTab({required this.grocery});
  final bool grocery;

  @override
  ConsumerState<_PurchaseOrdersTab> createState() => _PurchaseOrdersTabState();
}

class _PurchaseOrdersTabState extends ConsumerState<_PurchaseOrdersTab> with OpsPage {
  @override
  Future<Object?> fetch() => api.get('/vendor/purchase-orders');

  String _id(Json po) => Uri.encodeComponent(str(po['id']));

  Future<void> _sheet(Widget sheet, String success) async {
    final saved = await showModalBottomSheet<bool>(context: context, isScrollControlled: true, showDragHandle: true, builder: (_) => sheet);
    if (saved == true) {
      await load(silent: true);
      if (mounted) showSuccess(context, success);
    }
  }

  @override
  Widget build(BuildContext context) {
    return body(
      header: [
        if (ws.canIn('inventory.purchase_orders'))
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: () => _sheet(_PurchaseOrderForm(grocery: widget.grocery), 'Purchase order created.'),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('New purchase order'),
            ),
          ),
        const SizedBox(height: 6),
      ],
      (json) {
        final rows = asJsonList(json['purchase_orders']);
        if (rows.isEmpty) return [const EmptyState(icon: Icons.assignment_outlined, title: 'No purchase orders yet')];
        final small = Theme.of(context).textTheme.bodySmall;
        final mayReceive = ws.canIn('inventory.receive_deliveries') || ws.canIn('inventory.purchase_orders');
        return [
          for (final po in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AppCard(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${str(po['number'])}${strOrNull(po['supplier_name']) != null ? ' · ${po['supplier_name']}' : ''}', style: const TextStyle(fontWeight: FontWeight.w900)),
                              Text('${whenLabel(po['created_at'])}${strOrNull(po['created_by']) != null ? ' · ${po['created_by']}' : ''}', style: small),
                            ],
                          ),
                        ),
                        StatusChip(label: _poLabel[str(po['status'])] ?? str(po['status']), tone: _poTone[str(po['status'])] ?? Tone.neutral, dense: true),
                      ],
                    ),
                    const SizedBox(height: 6),
                    for (final l in asJsonList(po['lines']))
                      Row(
                        children: [
                          Expanded(child: Text('${str(l['name'])}: ${_num(l['received_quantity'])}/${_num(l['quantity'])} ${str(l['unit'])}', style: const TextStyle(fontSize: 13))),
                          Text('${formatRwf(intOf(l['unit_cost_rwf']))}/${str(l['unit'])}', style: small),
                        ],
                      ),
                    const SizedBox(height: 6),
                    Text(formatRwf(intOf(po['total_rwf'])), style: const TextStyle(fontWeight: FontWeight.w900)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        if (po['status'] == 'draft' && ws.canIn('inventory.purchase_orders'))
                          OutlinedButton(
                            onPressed: busy.isNotEmpty ? null : () => run(str(po['id']), () => api.patch('/vendor/purchase-orders/${_id(po)}', data: {'status': 'sent'}), success: 'Marked sent.'),
                            child: const Text('Mark sent'),
                          ),
                        if (const ['draft', 'sent', 'partially_received'].contains(po['status']) && mayReceive) ...[
                          FilledButton.icon(
                            onPressed: busy.isNotEmpty
                                ? null
                                : () async {
                                    if (await confirm(
                                      context,
                                      title: 'Everything still due on ${str(po['number'])} arrived?',
                                      message: 'It goes into stock now.',
                                      confirmLabel: 'Received everything',
                                    )) {
                                      await run(str(po['id']), () => api.post('/vendor/purchase-orders/${_id(po)}/receive', data: const <String, dynamic>{}), success: 'Put into stock.');
                                    }
                                  },
                            icon: const Icon(Icons.inventory_outlined, size: 18),
                            label: const Text('Received everything'),
                          ),
                          OutlinedButton(
                            onPressed: () => _sheet(_ReceiveForm(po: po), 'Put into stock.'),
                            child: const Text('Received part'),
                          ),
                        ],
                        if (const ['draft', 'sent'].contains(po['status']) && ws.canIn('inventory.purchase_orders'))
                          OutlinedButton(
                            style: OutlinedButton.styleFrom(foregroundColor: toneColors(context, Tone.danger).foreground),
                            onPressed: busy.isNotEmpty
                                ? null
                                : () async {
                                    if (await confirm(context, title: 'Cancel ${str(po['number'])}?', message: 'Nothing goes into stock.', confirmLabel: 'Cancel it', destructive: true)) {
                                      await run(str(po['id']), () => api.patch('/vendor/purchase-orders/${_id(po)}', data: {'status': 'cancelled'}), success: 'Cancelled.');
                                    }
                                  },
                            child: const Text('Cancel'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ];
      },
    );
  }
}

/// Part of a delivery arrived: how much of each line (up to what is still due). Only this adds stock.
class _ReceiveForm extends ConsumerStatefulWidget {
  const _ReceiveForm({required this.po});
  final Json po;

  @override
  ConsumerState<_ReceiveForm> createState() => _ReceiveFormState();
}

class _ReceiveFormState extends ConsumerState<_ReceiveForm> {
  final amounts = <String, TextEditingController>{};
  final batches = <String, TextEditingController>{};
  final expiry = <String, DateTime>{};
  bool busy = false;

  double _due(Json l) => ((doubleOrNull(l['quantity']) ?? 0) - (doubleOrNull(l['received_quantity']) ?? 0)).clamp(0, double.infinity);

  @override
  void dispose() {
    for (final c in [...amounts.values, ...batches.values]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lines = asJsonList(widget.po['lines']).where((l) => _due(l) > 0).toList();
    final chosen = [
      for (final l in lines)
        if ((double.tryParse(amounts[str(l['id'])]?.text ?? '') ?? 0) > 0)
          {
            'line_id': l['id'],
            'quantity': double.tryParse(amounts[str(l['id'])]!.text),
            if ((batches[str(l['id'])]?.text ?? '').trim().isNotEmpty) 'batch_number': batches[str(l['id'])]!.text.trim(),
            if (expiry[str(l['id'])] != null) 'expiry_date': DateTime(expiry[str(l['id'])]!.year, expiry[str(l['id'])]!.month, expiry[str(l['id'])]!.day, 23, 59).toUtc().toIso8601String(),
          },
    ];
    return _Sheet(
      title: 'Received part of ${str(widget.po['number'])}',
      button: 'Put into stock',
      busy: busy,
      onSubmit: chosen.isEmpty
          ? null
          : () => _submit(
              this,
              (b) => setState(() => busy = b),
              () => ref.read(apiClientProvider).post('/vendor/purchase-orders/${Uri.encodeComponent(str(widget.po['id']))}/receive', data: {'lines': chosen}),
            ),
      children: [
        const Text('Type what actually arrived. The rest stays due on the order.'),
        for (final l in lines) ...[
          TextField(
            controller: amounts.putIfAbsent(str(l['id']), TextEditingController.new),
            keyboardType: TextInputType.numberWithOptions(decimal: l['kind'] != 'product'),
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: '${str(l['name'])} (${_num(_due(l))} ${str(l['unit'])} ${tr('still due')})'),
          ),
          if (l['kind'] == 'product' && (double.tryParse(amounts[str(l['id'])]?.text ?? '') ?? 0) > 0)
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: batches.putIfAbsent(str(l['id']), TextEditingController.new),
                    decoration: InputDecoration(hintText: trn('Batch number (optional)')),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: () async {
                    final now = DateTime.now();
                    final d = await showDatePicker(context: context, initialDate: expiry[str(l['id'])] ?? now, firstDate: DateTime(now.year - 1), lastDate: DateTime(now.year + 10));
                    if (d != null) setState(() => expiry[str(l['id'])] = d);
                  },
                  child: Text(expiry[str(l['id'])] == null ? tr('Expiry date') : '${expiry[str(l['id'])]!.day}/${expiry[str(l['id'])]!.month}/${expiry[str(l['id'])]!.year}'),
                ),
              ],
            ),
        ],
      ],
    );
  }
}

class _PurchaseOrderForm extends ConsumerStatefulWidget {
  const _PurchaseOrderForm({required this.grocery});
  final bool grocery;

  @override
  ConsumerState<_PurchaseOrderForm> createState() => _PurchaseOrderFormState();
}

class _PurchaseOrderFormState extends ConsumerState<_PurchaseOrderForm> {
  List<(String, String, int)> items = const []; // id, label, cost
  List<Json> suppliers = const [];
  String supplier = '';
  final lines = <(ValueNotifier<String>, TextEditingController, TextEditingController)>[];
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _addLine();
    final api = ref.read(apiClientProvider);
    api
        .get('/vendor/suppliers')
        .then((r) {
          if (mounted) setState(() => suppliers = asJsonList(asJson(r)['suppliers']));
        })
        .catchError((_) {});
    (widget.grocery ? api.get('/vendor/store/products', query: {'limit': 200}) : api.get('/vendor/inventory'))
        .then((r) {
          final json = asJson(r);
          final list = widget.grocery
              ? [
                  for (final p in asJsonList(json['products']))
                    if (p['track_stock'] != false && p['status'] != 'archived')
                      if (boolOf(p['has_variants']))
                        for (final v in asJsonList(p['variants'])) ('${p['id']}:${v['id']}', '${str(p['name'])} (${str(v['name'])})', 0)
                      else
                        (str(p['id']), str(p['name']), 0),
                ]
              : [for (final x in asJsonList(json['items'])) (str(x['id']), '${str(x['name'])} (${str(x['department_name'])})', intOf(x['cost_per_unit_rwf']))];
          if (mounted) setState(() => items = list);
        })
        .catchError((_) {});
  }

  void _addLine() => lines.add((ValueNotifier(''), TextEditingController(), TextEditingController()));

  @override
  void dispose() {
    for (final l in lines) {
      l.$1.dispose();
      l.$2.dispose();
      l.$3.dispose();
    }
    super.dispose();
  }

  Map<String, dynamic> _lineBody(String itemId) {
    if (!widget.grocery) return {'item_id': itemId};
    final parts = itemId.split(':');
    return {'product_id': parts.first, if (parts.length > 1) 'variant_id': parts[1]};
  }

  @override
  Widget build(BuildContext context) {
    final chosen = [
      for (final l in lines)
        if (l.$1.value.isNotEmpty && (double.tryParse(l.$2.text) ?? 0) > 0) {..._lineBody(l.$1.value), 'quantity': double.tryParse(l.$2.text), 'unit_cost_rwf': int.tryParse(l.$3.text) ?? 0},
    ];
    return _Sheet(
      title: 'New purchase order',
      button: 'Create purchase order',
      busy: busy,
      onSubmit: chosen.isEmpty
          ? null
          : () => _submit(
              this,
              (b) => setState(() => busy = b),
              () => ref.read(apiClientProvider).post('/vendor/purchase-orders', data: {if (supplier.isNotEmpty) 'supplier_id': supplier, 'lines': chosen}),
            ),
      children: [
        selectField<String>('Supplier', supplier, {'': 'None', for (final s in suppliers) str(s['id']): str(s['name'])}, (v) => setState(() => supplier = v ?? '')),
        for (final l in lines)
          AppCard(
            padding: const EdgeInsets.all(10),
            child: Column(
              children: [
                selectField<String>(widget.grocery ? 'Product' : 'Item', l.$1.value.isEmpty ? null : l.$1.value, {for (final i in items) i.$1: i.$2}, (v) {
                  setState(() {
                    l.$1.value = v ?? '';
                    final cost = items.where((i) => i.$1 == v).map((i) => i.$3).firstOrNull ?? 0;
                    if (l.$3.text.isEmpty && cost > 0) l.$3.text = '$cost';
                  });
                }),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: l.$2,
                        keyboardType: TextInputType.numberWithOptions(decimal: !widget.grocery),
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(labelText: trn('Quantity')),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: l.$3,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(labelText: trn('Cost per unit (RWF)')),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        OutlinedButton.icon(onPressed: () => setState(_addLine), icon: const Icon(Icons.add), label: const Text('Another item')),
      ],
    );
  }
}

class _SuppliersTab extends ConsumerStatefulWidget {
  const _SuppliersTab();

  @override
  ConsumerState<_SuppliersTab> createState() => _SuppliersTabState();
}

class _SuppliersTabState extends ConsumerState<_SuppliersTab> with OpsPage {
  @override
  Future<Object?> fetch() => api.get('/vendor/suppliers');

  Future<void> _edit(Json supplier) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _SupplierForm(supplier: supplier),
    );
    if (saved == true) {
      await load(silent: true);
      if (mounted) showSuccess(context, 'Supplier saved.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return body(
      header: [
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(onPressed: () => _edit(const {}), icon: const Icon(Icons.add, size: 18), label: const Text('Add supplier')),
        ),
        const SizedBox(height: 6),
      ],
      (json) {
        final rows = asJsonList(json['suppliers']);
        if (rows.isEmpty) return [const EmptyState(icon: Icons.local_shipping_outlined, title: 'No suppliers yet')];
        final small = Theme.of(context).textTheme.bodySmall;
        return [
          for (final s in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AppCard(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(str(s['name']), style: const TextStyle(fontWeight: FontWeight.w900)),
                          Text([str(s['contact_name']), str(s['phone']), str(s['email'])].where((x) => x.isNotEmpty).join(' · '), style: small),
                          if (strOrNull(s['notes']) != null) Text(str(s['notes']), style: small),
                        ],
                      ),
                    ),
                    IconButton(tooltip: trn('Edit'), onPressed: () => _edit(s), icon: const Icon(Icons.edit_outlined)),
                    IconButton(
                      tooltip: trn('Remove ${str(s['name'])}'),
                      color: toneColors(context, Tone.danger).foreground,
                      onPressed: busy.isNotEmpty
                          ? null
                          : () async {
                              if (await confirm(context, title: 'Remove ${str(s['name'])}?', message: 'Past purchase orders keep its name.', confirmLabel: 'Remove', destructive: true)) {
                                await run('d', () => api.delete('/vendor/suppliers/${Uri.encodeComponent(str(s['id']))}'), success: 'Removed.');
                              }
                            },
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ],
                ),
              ),
            ),
        ];
      },
    );
  }
}

class _SupplierForm extends ConsumerStatefulWidget {
  const _SupplierForm({required this.supplier});
  final Json supplier;

  @override
  ConsumerState<_SupplierForm> createState() => _SupplierFormState();
}

class _SupplierFormState extends ConsumerState<_SupplierForm> {
  late final fields = {
    for (final k in const ['name', 'contact_name', 'phone', 'email', 'notes']) k: TextEditingController(text: str(widget.supplier[k])),
  };
  bool busy = false;

  @override
  void dispose() {
    for (final c in fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const labels = {'name': 'Name', 'contact_name': 'Contact person', 'phone': 'Phone', 'email': 'Email', 'notes': 'Notes'};
    final id = strOrNull(widget.supplier['id']);
    final api = ref.read(apiClientProvider);
    return _Sheet(
      title: id != null ? 'Edit ${str(widget.supplier['name'])}' : 'Add supplier',
      button: 'Save',
      busy: busy,
      onSubmit: fields['name']!.text.trim().isEmpty
          ? null
          : () => _submit(this, (b) => setState(() => busy = b), () {
              final body = {for (final e in fields.entries) e.key: e.value.text.trim()};
              return id != null ? api.patch('/vendor/suppliers/${Uri.encodeComponent(id)}', data: body) : api.post('/vendor/suppliers', data: body);
            }),
      children: [
        for (final e in fields.entries)
          TextField(
            controller: e.value,
            autofocus: e.key == 'name' && id == null,
            keyboardType: e.key == 'phone'
                ? TextInputType.phone
                : e.key == 'email'
                ? TextInputType.emailAddress
                : null,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: trn(labels[e.key]!)),
          ),
      ],
    );
  }
}
