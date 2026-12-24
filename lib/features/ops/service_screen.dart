import 'package:flutter/material.dart' hide Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/utils/formatters.dart';
import '../../i18n/kl_text.dart';
import 'ops_kit.dart';

const _itemTone = {'pending': 'stone', 'waiting_collection': 'amber', 'collected': 'blue', 'served': 'emerald', 'handed_over': 'emerald', 'cancelled': 'red'};

IconData _kindIcon(String kind) => switch (kind) {
      'takeaway' => Icons.shopping_bag_outlined,
      'delivery' => Icons.delivery_dining_outlined,
      _ => Icons.restaurant_outlined,
    };

/// Service & pickup (the website's VendorServicePage): every order on the
/// floor, what each department finished, where it goes, and collect / serve.
class ServiceScreen extends ConsumerStatefulWidget {
  const ServiceScreen({super.key});

  @override
  ConsumerState<ServiceScreen> createState() => _ServiceScreenState();
}

class _ServiceScreenState extends ConsumerState<ServiceScreen> with OpsPage {
  late String filter = ws.canIn('service.view_ready') ? 'ready' : 'mine';
  List<Json> requests = [];

  @override
  Duration? get every => const Duration(seconds: 8);

  @override
  Future<Object?> fetch() async {
    if (ws.canIn('service.customer_requests')) {
      try {
        requests = asJsonList(asJson(await api.get('/vendor/service/requests'))['requests']);
      } catch (_) {}
    }
    return api.get('/vendor/service/board', query: switch (filter) {
      'ready' => {'only': 'ready'},
      'mine' => {'mine': 'true'},
      '' => <String, dynamic>{},
      _ => {'fulfillment': filter},
    });
  }

  String _o(Json order) => Uri.encodeComponent(str(order['id']));

  Future<void> _setRequest(Json r, String status) => run('${r['id']}', () => api.patch('/vendor/service/requests/${Uri.encodeComponent(str(r['id']))}', data: {'status': status}));

  Future<void> _assignSeat(Json r) async {
    final done = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => _AssignSeatScreen(request: r)));
    if (done == true) await load(silent: true);
  }

  @override
  Widget build(BuildContext context) {
    final actor = asJson(ws.raw['actor']);
    final filters = {
      if (ws.canIn('service.view_assigned') && actor['type'] == 'staff') 'mine': 'My orders',
      '': 'Everything',
      'ready': 'Ready to collect',
      'dine_in': 'Tables',
      'pickup': 'Takeaway',
      if (ws.canIn('delivery.view_orders')) 'delivery': 'Delivery',
    };
    return Scaffold(
      appBar: AppBar(title: const Text('Service & pickup')),
      body: body(
        header: [
          SizedBox(
            height: 40,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final e in filters.entries)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(label: Text(e.value), selected: filter == e.key, onSelected: (_) {
                    setState(() => filter = e.key);
                    load();
                  }),
                ),
            ]),
          ),
          const SizedBox(height: 10),
        ],
        (json) {
          final summary = asJson(json['summary']);
          final orders = asJsonList(json['orders']);
          return [
            Row(children: [
              Expanded(child: _Tile('Items waiting', intOf(summary['waiting_items']), warn: true)),
              const SizedBox(width: 8),
              Expanded(child: _Tile('Collected', intOf(summary['collected_items']))),
              const SizedBox(width: 8),
              Expanded(child: _Tile('Tables served', intOf(summary['tables']))),
            ]),
            const SizedBox(height: 12),
            if (requests.isNotEmpty) ...[_guestRequests(), const SizedBox(height: 12)],
            if (orders.isEmpty)
              const SizedBox(height: 240, child: EmptyState(icon: Icons.room_service_outlined, title: 'Nothing waiting', message: 'Ready items appear here as soon as a department finishes them.'))
            else
              for (final o in orders) _card(o, str(actor['id'])),
          ];
        },
      ),
    );
  }

  Widget _guestRequests() {
    final c = toneColors(context, Tone.warning);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: c.background, borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(Icons.notifications_active_outlined, size: 18, color: c.foreground),
          const SizedBox(width: 6),
          Text('GUESTS ASKING', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12, color: c.foreground)),
        ]),
        for (final r in requests) ...[
          const SizedBox(height: 8),
          AppCard(
            padding: const EdgeInsets.all(10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(
                r['kind'] == 'seat_assistance' ? str(r['guest_name'], 'New guest') : str(asJson(r['table'])['label']),
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
              Text('${str(r['kind_label'])}${str(r['note']).isNotEmpty ? ' · ${str(r['note'])}' : ''} · ${minutesAgo(r['created_at'])}', style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 6),
              Wrap(spacing: 8, runSpacing: 6, children: [
                if (r['status'] == 'open') OutlinedButton(onPressed: busy.isNotEmpty ? null : () => _setRequest(r, 'acknowledged'), child: const Text('On my way')),
                if (r['kind'] == 'seat_assistance') ...[
                  FilledButton(onPressed: () => _assignSeat(r), child: const Text('Assign seat')),
                  OutlinedButton(onPressed: busy.isNotEmpty ? null : () => _setRequest(r, 'done'), child: const Text('Dismiss')),
                ] else
                  FilledButton(onPressed: busy.isNotEmpty ? null : () => _setRequest(r, 'done'), child: const Text('Done')),
              ]),
            ]),
          ),
        ],
      ]),
    );
  }

  Widget _card(Json order, String me) {
    final theme = Theme.of(context);
    final dest = asJson(order['destination']);
    final items = asJsonList(order['items']);
    final waiting = items.where((i) => i['service_status'] == 'waiting_collection').toList();
    final collected = items.where((i) => i['service_status'] == 'collected').toList();
    final dineIn = order['fulfillment'] == 'dine_in';
    final counts = asJson(order['counts']);
    final priority = str(order['priority'], 'normal');
    final courier = order['kitchen_courier'] is Map ? asJson(order['kitchen_courier']) : null;
    final collector = order['collector'] is Map ? asJson(order['collector']) : null;
    final assigned = order['assigned_staff'] is Map ? asJson(order['assigned_staff']) : null;
    final delivery = order['delivery'] is Map ? asJson(order['delivery']) : null;
    final invoice = order['invoice'] is Map ? asJson(order['invoice']) : null;
    final canCollect = allowed('POST /vendor/service/orders/:order_id/collect');
    final canServe = allowed('POST /vendor/service/orders/:order_id/serve');
    void collect() => run('c:${order['id']}', () => api.post('/vendor/service/orders/${_o(order)}/collect', data: const <String, dynamic>{}));
    void serve() => run('s:${order['id']}', () => api.post('/vendor/service/orders/${_o(order)}/serve', data: const <String, dynamic>{}));
    final who = [
      if (assigned != null) 'Looked after by ${str(assigned['name'])}',
      if (collector != null) 'Collecting: ${str(collector['name'])}',
      if (courier != null) 'Courier: ${str(courier['name'])} (${str(courier['status']).replaceAll('_', ' ')})',
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: theme.colorScheme.primary, borderRadius: BorderRadius.circular(12)),
              child: Icon(_kindIcon(str(dest['kind'])), color: theme.colorScheme.onPrimary, size: 20),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${str(dest['label'])}${dest['seat_number'] != null ? ' · Seat ${str(dest['seat_number'])}' : ''}', style: const TextStyle(fontWeight: FontWeight.w900)),
                Text(
                  [str(order['order_number']), minutesAgo(order['placed_at']), str(order['guest_name']), if (str(order['placed_by']).isNotEmpty) 'taken by ${str(order['placed_by'])}']
                      .where((s) => s.isNotEmpty)
                      .join(' · '),
                  style: theme.textTheme.bodySmall,
                ),
              ]),
            ),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              StatusChip(label: intOf(counts['preparing']) > 0 ? '${intOf(counts['preparing'])} preparing' : 'All prepared', tone: intOf(counts['preparing']) > 0 ? Tone.neutral : Tone.success, dense: true),
              if (priority != 'normal') ...[const SizedBox(height: 4), StatusChip(label: priority, tone: priority == 'urgent' ? Tone.danger : Tone.warning, dense: true)],
            ]),
          ]),
          if (who.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(who.join(' · '), style: theme.textTheme.bodySmall)),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final d in asJsonList(order['departments']))
              StatusChip(
                label: '${str(d['department_name'])}: ${str(d['status_label'])}',
                tone: d['status'] == 'ready' ? Tone.success : d['status'] == 'cancelled' ? Tone.danger : Tone.warning,
                dense: true,
              ),
          ]),
          const SizedBox(height: 6),
          for (final item in items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${intOf(item['quantity'])}× ${str(item['name'])}', style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text('${str(item['department_name'])}${str(item['note']).isNotEmpty ? ' · ${str(item['note'])}' : ''}', style: theme.textTheme.bodySmall),
                  ]),
                ),
                StatusChip(label: str(item['service_status_label']), tone: toneOf(_itemTone[str(item['service_status'])] ?? ''), dense: true),
              ]),
            ),
          if (delivery != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Note(
                'Deliver to ${str(delivery['address'])}${str(delivery['neighborhood']).isNotEmpty ? ', ${str(delivery['neighborhood'])}' : ''}. ${boolOf(delivery['driver_assigned']) ? 'A delivery worker is assigned.' : 'Waiting for a delivery worker.'}',
                tone: Tone.neutral,
              ),
            ),
          if (boolOf(order['payment_hold']))
            const Padding(padding: EdgeInsets.only(top: 6), child: Note('The bill must be paid before the food leaves the counter.', icon: Icons.lock_outline)),
          if (invoice != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: AppCard(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                onTap: () => context.push('/invoices?invoice=${Uri.encodeComponent(str(invoice['id']))}'),
                child: Row(children: [
                  const Icon(Icons.receipt_long_outlined, size: 18),
                  const SizedBox(width: 6),
                  Expanded(child: Text(str(invoice['invoice_number']), style: const TextStyle(fontWeight: FontWeight.w700))),
                  Text(intOf(invoice['balance_due_rwf']) > 0 ? '${formatRwf(intOf(invoice['balance_due_rwf']))} due' : 'Paid', style: const TextStyle(fontWeight: FontWeight.w700)),
                ]),
              ),
            ),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (ws.canIn('service.accept_collection') && collector == null && waiting.isNotEmpty)
              OutlinedButton.icon(
                onPressed: busy.isNotEmpty ? null : () => run('cl:${order['id']}', () => api.post('/vendor/orders/${_o(order)}/claim')),
                icon: const Icon(Icons.pan_tool_outlined, size: 16),
                label: const Text("I'll take it"),
              ),
            if (courier != null && str(courier['staff_id']) == me && courier['status'] == 'assigned')
              OutlinedButton.icon(
                onPressed: busy.isNotEmpty ? null : () => run('ow:${order['id']}', () => api.patch('/vendor/orders/${_o(order)}/courier/status', data: {'status': 'in_transit'})),
                icon: const Icon(Icons.delivery_dining_outlined, size: 16),
                label: const Text('On the way'),
              ),
            if (waiting.isNotEmpty && canCollect && !dineIn)
              FilledButton(onPressed: busy.isNotEmpty ? null : collect, child: Text('Collect ${waiting.length} item${waiting.length == 1 ? '' : 's'}')),
            if (dineIn && (waiting.isNotEmpty || collected.isNotEmpty) && canServe) ...[
              if (waiting.isNotEmpty && canCollect) OutlinedButton(onPressed: busy.isNotEmpty ? null : collect, child: const Text('Collect')),
              FilledButton.icon(onPressed: busy.isNotEmpty ? null : serve, icon: const Icon(Icons.check_circle_outline, size: 16), label: const Text('Served at table')),
            ],
          ]),
          if (order['fulfillment'] == 'pickup' && collected.isNotEmpty)
            Padding(padding: const EdgeInsets.only(top: 6), child: Text("Complete it in Orders with the customer's pickup code when they collect.", style: theme.textTheme.bodySmall)),
        ]),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile(this.label, this.value, {this.warn = false});
  final String label;
  final int value;
  final bool warn;

  @override
  Widget build(BuildContext context) => AppCard(
        color: warn && value > 0 ? toneColors(context, Tone.warning).background : null,
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
        child: Column(children: [
          Text('$value', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
          Text(label, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
        ]),
      );
}

/// A waiter gives a guest who asked for help a free seat; taken seats can't be chosen.
class _AssignSeatScreen extends ConsumerStatefulWidget {
  const _AssignSeatScreen({required this.request});
  final Json request;

  @override
  ConsumerState<_AssignSeatScreen> createState() => _AssignSeatScreenState();
}

class _AssignSeatScreenState extends ConsumerState<_AssignSeatScreen> with OpsPage {
  String tableId = '';
  Json? table;
  Object? seat;
  Json? done;

  @override
  Duration? get every => const Duration(seconds: 15);

  @override
  Future<Object?> fetch() async {
    if (tableId.isNotEmpty) {
      try {
        final t = asJson(asJson(await api.get('/vendor/tables/${Uri.encodeComponent(tableId)}'))['table']);
        table = t.isEmpty ? null : t;
      } catch (_) {}
    }
    return api.get('/vendor/tables');
  }

  Future<void> _confirm() async {
    final result = await run('assign', () => api.post('/vendor/service/requests/${Uri.encodeComponent(str(widget.request['id']))}/assign-seat', data: {'table_id': tableId, 'seat_number': seat}), reload: false);
    if (result != null && mounted) setState(() => done = asJson(asJson(result)['assignment']));
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.request;
    return Scaffold(
      appBar: AppBar(title: Text('Seat ${str(r['guest_name'], 'the guest')}')),
      body: done != null
          ? Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Icon(Icons.check_circle, size: 56, color: toneColors(context, Tone.success).foreground),
                const SizedBox(height: 12),
                Text('${str(done!['table_label'])}, seat ${str(done!['seat_number'])}', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
                const SizedBox(height: 6),
                const Text("Assigned. The guest's phone opens the menu for this seat by itself.", textAlign: TextAlign.center),
                const SizedBox(height: 16),
                FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Done')),
              ]),
            )
          : body((json) {
              final tables = asJsonList(json['tables']).where((t) => boolOf(t['is_active'], true) && asJsonList(t['seats']).isNotEmpty).toList();
              final taken = {for (final s in asJsonList(table?['active_customer_sessions'])) '${s['seat_number']}'};
              final seats = table != null && str(table!['id']) == tableId ? asJsonList(table!['seats']) : const <Json>[];
              final chosen = tables.where((t) => str(t['id']) == tableId).map((t) => str(t['label'])).firstOrNull ?? 'table';
              return [
                if (str(r['note']).isNotEmpty) Text('Guest says: ${str(r['note'])}'),
                const SizedBox(height: 10),
                const Text('1. Table', style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                if (tables.isEmpty)
                  const Text('No active tables with seats. Give your tables a number of seats first.')
                else
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final t in tables)
                      ChoiceChip(
                        label: Text('${str(t['label'])} · ${(asJsonList(t['seats']).length - intOf(t['active_customer_sessions'])).clamp(0, 999)}/${asJsonList(t['seats']).length} free'),
                        selected: tableId == str(t['id']),
                        onSelected: (_) {
                          setState(() {
                            tableId = str(t['id']);
                            seat = null;
                            table = null;
                          });
                          load(silent: true);
                        },
                      ),
                  ]),
                if (tableId.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  const Text('2. Free seat', style: TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  if (seats.isEmpty)
                    const Text('Loading seats…')
                  else
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final s in seats)
                        ChoiceChip(
                          label: Text('${s['seat_number']}', style: TextStyle(decoration: taken.contains('${s['seat_number']}') || s['is_active'] == false ? TextDecoration.lineThrough : null)),
                          selected: seat == s['seat_number'],
                          onSelected: taken.contains('${s['seat_number']}') || s['is_active'] == false ? null : (_) => setState(() => seat = s['seat_number']),
                        ),
                    ]),
                  const SizedBox(height: 6),
                  Text("Crossed-out seats already have a guest and can't be given away.", style: Theme.of(context).textTheme.bodySmall),
                ],
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: tableId.isEmpty || seat == null || busy.isNotEmpty ? null : _confirm,
                  child: Text(seat != null ? 'Assign $chosen, seat $seat' : 'Choose a table and a free seat'),
                ),
              ];
            }),
    );
  }
}
