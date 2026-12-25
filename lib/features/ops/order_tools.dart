import 'package:flutter/material.dart' hide Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/formatters.dart';
import '../../i18n/kl_text.dart';
import '../../i18n/language.dart';
import 'ops_kit.dart';

/// "Kitchen tools" on one order (the website's OrderTools): priority, who
/// looks after it, its table, the kitchen's courier, editing items (bills
/// paid in person, before payment), moving items between departments,
/// reopening, and the full history. Each control shows only with its
/// permission; the server checks again. [onChanged] refreshes the order screen.
class OrderTools extends ConsumerStatefulWidget {
  const OrderTools({super.key, required this.orderId, this.onChanged});
  final String orderId;
  final Future<void> Function()? onChanged;

  @override
  ConsumerState<OrderTools> createState() => _OrderToolsState();
}

class _OrderToolsState extends ConsumerState<OrderTools> with OpsPage {
  List<Json> _staff = [];
  List<Json> _tables = [];
  List<Json> _menu = [];
  List<Json>? _history;

  String get _id => Uri.encodeComponent(widget.orderId);
  bool _can(String p) => ws.canIn(p);

  @override
  Duration? get every => const Duration(seconds: 15);

  @override
  Future<Object?> fetch() async {
    final result = asJson(await api.get('/vendor/orders/$_id'));
    return asJson(result['order']).isNotEmpty ? asJson(result['order']) : result;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadLists());
  }

  Future<void> _loadLists() async {
    final needStaff = _can('staff.view') &&
        (_can('orders.assign_employees') || _can('service.assign_servers') || _can('delivery.assign_workers') || _can('delivery.create_assignments'));
    final needTables = _can('tables.view') && (_can('tables.assign_orders') || _can('tables.transfer_orders'));
    final needMenu = _can('orders.add_items') || _can('orders.edit');
    try {
      if (needStaff) _staff = asJsonList(asJson(await api.get('/vendor/staff', query: {'status': 'active'}))['staff']);
    } catch (_) {}
    try {
      if (needTables) _tables = asJsonList(asJson(await api.get('/vendor/tables'))['tables']);
    } catch (_) {}
    try {
      if (needMenu) {
        final menu = asJson(await api.get('/vendor/menu', query: {'page': 1, 'limit': 200}));
        _menu = asJsonList(menu['items'] ?? menu['menu']);
      }
    } catch (_) {}
    if (mounted) setState(() {});
  }

  Future<void> _write(String key, Future<Object?> Function() action) async {
    await run(key, action);
    await widget.onChanged?.call();
  }

  Widget _field(String label, String value, VoidCallback? onTap) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(label),
          subtitle: Text(value),
          trailing: const Icon(Icons.expand_more_rounded),
          onTap: busy.isNotEmpty ? null : onTap,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final order = data;
    if (order == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final status = str(order['status']);
    final open = !const ['completed', 'cancelled', 'delivered'].contains(status);
    final editable = open && order['payment_method'] == 'in_person' && order['payment_status'] != 'paid';
    final live = asJsonList(order['items']).where((i) => i['service_status'] != 'cancelled').toList();
    final departments = ws.departments.where((d) => d['is_active'] != false).toList();
    final table = order['table'] == null ? null : asJson(order['table']);
    final assigned = asJson(order['assigned_staff']);
    final canAdd = editable && (_can('orders.add_items') || _can('orders.edit'));

    final children = <Widget>[
      if (open && _can('orders.priorities'))
        _field('Priority', const {'normal': 'Normal', 'high': 'High', 'urgent': 'Urgent'}[str(order['priority'], 'normal')] ?? 'Normal', () async {
          final picked = await pickOne<String>(context, 'Priority', const {'normal': 'Normal', 'high': 'High', 'urgent': 'Urgent'});
          if (picked != null) await _write('p', () => api.patch('/vendor/orders/$_id/priority', data: {'priority': picked}));
        }),
      if (open && _staff.isNotEmpty && (_can('orders.assign_employees') || _can('service.assign_servers')))
        _field('Looked after by', str(assigned['name'], 'Nobody'), () async {
          final picked = await pickOne<String>(context, 'Looked after by', {'': 'Nobody', for (final s in _staff) str(s['id']): str(s['name'])});
          if (picked != null) await _write('a', () => api.patch('/vendor/orders/$_id/assign', data: {'staff_id': picked.isEmpty ? null : picked}));
        }),
      if (open && _tables.isNotEmpty && (table != null ? _can('tables.transfer_orders') : _can('tables.assign_orders')))
        _field(table != null ? 'Move to table' : 'Serve at table', table != null ? str(table['label']) : 'Choose…', () async {
          final picked = await pickOne<String>(context, table != null ? 'Move to table' : 'Serve at table', {
            for (final t in _tables)
              if (t['is_active'] != false && str(t['id']) != str(table?['id'])) str(t['id']): str(t['label']),
          });
          if (picked != null) await _write('t', () => api.put('/vendor/orders/$_id/table', data: {'table_id': picked}));
        }),
      if (open &&
          order['fulfillment'] == 'vendor_delivery' &&
          _staff.isNotEmpty &&
          (_can('delivery.assign_workers') || _can('delivery.create_assignments') || _can('delivery.change_assignments')))
        _field('Courier', 'Choose…', () async {
          final picked = await pickOne<String>(context, 'Courier', {
            if (_can('delivery.cancel_assignments')) '__none': 'No courier',
            for (final s in _staff) str(s['id']): str(s['name']),
          });
          if (picked == null) return;
          await _write('c', () => picked == '__none' ? api.delete('/vendor/orders/$_id/courier') : api.put('/vendor/orders/$_id/courier', data: {'staff_id': picked}));
        }),
      if (open && (editable || _can('orders.assign_departments')))
        for (final item in live) _itemRow(theme, item, editable, live.length, departments),
      if (canAdd)
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(onPressed: busy.isNotEmpty || _menu.isEmpty ? null : _addDish, icon: const Icon(Icons.add, size: 18), label: const Text('Add a dish')),
        ),
      if (!editable && open && order['payment_method'] != 'in_person' && (_can('orders.add_items') || _can('orders.edit')))
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text("Paid in the app: items can't change (cancel the order to refund it).", style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ),
      Wrap(spacing: 8, children: [
        if ((_can('orders.reopen') || _can('kitchen.completed')) && !open)
          TextButton.icon(
            onPressed: busy.isNotEmpty
                ? null
                : () async {
                    final reason = await askText(context, title: 'Why reopen it?', confirmLabel: 'Reopen');
                    if (reason != null) await _write('re', () => api.post('/vendor/orders/$_id/reopen', data: {'reason': reason.isEmpty ? 'Reopened' : reason}));
                  },
            icon: const Icon(Icons.replay_rounded, size: 18),
            label: const Text('Reopen'),
          ),
        if (_can('audit.order_history') || _can('orders.details') || _can('orders.view'))
          TextButton.icon(
            onPressed: busy.isNotEmpty
                ? null
                : () async {
                    if (_history != null) return setState(() => _history = null);
                    final result = await run('h', () => api.get('/vendor/orders/$_id/history'), reload: false);
                    if (result != null && mounted) setState(() => _history = asJsonList(asJson(result)['timeline']));
                  },
            icon: const Icon(Icons.history_rounded, size: 18),
            label: Text(_history != null ? 'Hide history' : 'Full history'),
          ),
      ]),
      if (_history != null)
        for (final e in _history!)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              '${formatDateTime(dateOrNull(e['at']))}  ${str(e['text'])}${str(e['by']).isNotEmpty ? ' · ${str(e['by'])}' : ''}',
              style: theme.textTheme.bodySmall,
            ),
          ),
    ];

    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('KITCHEN TOOLS', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, fontWeight: FontWeight.w900)),
        const SizedBox(height: 6),
        ...children,
      ]),
    );
  }

  Widget _itemRow(ThemeData theme, Json item, bool editable, int liveCount, List<Json> departments) {
    final id = Uri.encodeComponent(str(item['id']));
    final qty = intOf(item['quantity'], 1);
    final pending = item['service_status'] == 'pending';
    final name = str(item['name']);
    final dept = departments.where((d) => str(d['id']) == str(item['department_id'])).firstOrNull;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('$qty× $name', style: theme.textTheme.bodyMedium),
            if (str(item['department_name']).isNotEmpty) Text(str(item['department_name']), style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ]),
        ),
        if (editable && (_can('orders.quantities') || _can('orders.edit')) && pending) ...[
          IconButton(
            tooltip: '${trn('One less')} $name',
            onPressed: busy.isNotEmpty || qty <= 1 ? null : () => _write('q${item['id']}', () => api.patch('/vendor/orders/$_id/items/$id', data: {'quantity': qty - 1})),
            icon: const Icon(Icons.remove_circle_outline),
          ),
          IconButton(
            tooltip: '${trn('One more')} $name',
            onPressed: busy.isNotEmpty ? null : () => _write('q${item['id']}', () => api.patch('/vendor/orders/$_id/items/$id', data: {'quantity': qty + 1})),
            icon: const Icon(Icons.add_circle_outline),
          ),
        ],
        if (_can('orders.assign_departments') && departments.isNotEmpty && pending)
          TextButton(
            onPressed: busy.isNotEmpty
                ? null
                : () async {
                    final picked = await pickOne<String>(context, '${trn('Who makes')} $name?', {'': 'Kitchen', for (final d in departments) str(d['id']): str(d['name'])});
                    if (picked != null) await _write('d${item['id']}', () => api.patch('/vendor/orders/$_id/items/$id/department', data: {'department_id': picked.isEmpty ? null : picked}));
                  },
            child: Text(dept == null ? 'Kitchen' : str(dept['name'])),
          ),
        if (editable && (_can('orders.remove_items') || _can('orders.edit')) && liveCount > 1)
          IconButton(
            tooltip: '${trn('Remove')} $name',
            color: Theme.of(context).colorScheme.error,
            onPressed: busy.isNotEmpty
                ? null
                : () async {
                    final sure = await showDialog<bool>(
                      context: context,
                      builder: (d) => AlertDialog(
                        title: Text('${tr('Remove')} $name?'),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Keep it')),
                          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Remove')),
                        ],
                      ),
                    );
                    if (sure == true) await _write('r${item['id']}', () => api.delete('/vendor/orders/$_id/items/$id'));
                  },
            icon: const Icon(Icons.delete_outline),
          ),
      ]),
    );
  }

  Future<void> _addDish() async {
    final available = _menu.where((m) => m['is_available'] != false).toList();
    final picked = await pickOne<String>(context, 'Add a dish', {for (final m in available) str(m['id']): '${str(m['name'])} · ${formatRwf(intOf(m['price_rwf']))}'});
    if (picked == null || !mounted) return;
    final qty = await askText(context, title: 'How many?', initial: '1', keyboard: TextInputType.number, required: true, confirmLabel: 'Add', maxLength: 2);
    final quantity = int.tryParse(qty ?? '');
    if (quantity == null || quantity < 1 || quantity > 50) return;
    await _write('add', () => api.post('/vendor/orders/$_id/items', data: {'menu_item_id': picked, 'quantity': quantity}));
  }
}
