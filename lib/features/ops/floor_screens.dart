import 'package:flutter/material.dart' hide Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/utils/formatters.dart';
import '../../i18n/kl_text.dart';
import '../../i18n/language.dart';
import 'ops_kit.dart';

const sessionStatus = {
  'open': ('Seated', Tone.info),
  'active': ('Eating', Tone.warning),
  'awaiting_payment': ('Waiting to pay', Tone.brand),
  'closing': ('Closing', Tone.neutral),
  'closed': ('Closed', Tone.neutral),
};

const _tableState = {
  'available': ('Free', Tone.success),
  'occupied': ('Occupied', Tone.warning),
  'reserved': ('Reserved soon', Tone.info),
  'unavailable': ('Off', Tone.neutral),
};

StatusChip sessionChip(Object? status) {
  final s = sessionStatus[str(status)] ?? (str(status), Tone.neutral);
  return StatusChip(label: s.$1, tone: s.$2, dense: true);
}

/// A dropdown field with a label.
Widget selectField<T>(String label, T? value, Map<T, String> options, ValueChanged<T?> onChanged) => DropdownButtonFormField<T>(
      initialValue: options.containsKey(value) ? value : null,
      isExpanded: true,
      decoration: InputDecoration(labelText: trn(label)),
      items: [for (final e in options.entries) DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis))],
      onChanged: onChanged,
    );

/// Floor (the website's VendorFloorPage): every table and what is happening at
/// it, the waiting list and today's bookings.
class FloorScreen extends ConsumerStatefulWidget {
  const FloorScreen({super.key});

  @override
  ConsumerState<FloorScreen> createState() => _FloorScreenState();
}

class _FloorScreenState extends ConsumerState<FloorScreen> with OpsPage {
  String area = '';

  @override
  Duration? get every => const Duration(seconds: 10);

  @override
  Future<Object?> fetch() => api.get('/vendor/floor');

  List<Json> get _tables => asJsonList(data?['tables']);
  List<Json> get _servers => asJsonList(data?['servers']);

  Future<void> _seat({Json? table, Json? waiting, Json? reservation}) async {
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _SeatSheet(table: table, waiting: waiting, reservation: reservation, tables: _tables, servers: _servers),
    );
    if (ok == true) await load(silent: true);
  }

  Future<void> _openSession(String id) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => SessionScreen(sessionId: id, servers: _servers, tables: _tables)));
    await load(silent: true);
  }

  Future<void> _addWaiting() async {
    final ok = await showModalBottomSheet<bool>(context: context, isScrollControlled: true, showDragHandle: true, builder: (_) => const _WaitingSheet());
    if (ok == true) await load(silent: true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Floor'), actions: [
        if (ws.canIn('tables.waitlist') || ws.canIn('tables.seat')) TextButton.icon(onPressed: _addWaiting, icon: const Icon(Icons.person_add_alt), label: const Text('Waiting list')),
      ]),
      body: body((json) {
        final counts = asJson(json['counts']);
        final tables = _tables;
        final areas = {for (final t in tables) if (str(t['area']).isNotEmpty) str(t['area'])}.toList();
        final shown = tables.where((t) => area.isEmpty || t['area'] == area).toList();
        final waitlist = asJsonList(json['waitlist']);
        final arrivals = asJsonList(json['arrivals']);
        return [
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final e in _tableState.entries) StatusChip(label: '${tr(e.value.$1)}: ${intOf(counts[e.key])}', tone: e.value.$2),
          ]),
          if (areas.length > 1) ...[
            const SizedBox(height: 10),
            Wrap(spacing: 6, children: [
              for (final a in ['', ...areas]) ChoiceChip(label: Text(a.isEmpty ? 'All areas' : a), selected: area == a, onSelected: (_) => setState(() => area = a)),
            ]),
          ],
          const SizedBox(height: 12),
          if (shown.isEmpty)
            const SizedBox(height: 200, child: EmptyState(icon: Icons.grid_view_outlined, title: 'No tables yet', message: 'Add tables in Tables & QR first.'))
          else
            GridView.count(
              crossAxisCount: MediaQuery.sizeOf(context).width > 700 ? 4 : 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 1.05,
              children: [for (final t in shown) _tableTile(t)],
            ),
          if (waitlist.isNotEmpty) ...[
            const SectionHeader('Waiting'),
            for (final w in waitlist)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: AppCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Expanded(child: Text('${str(w['name'])} · ${intOf(w['party_size'])}', style: const TextStyle(fontWeight: FontWeight.w700))),
                      Text('${intOf(w['waiting_minutes'])} min${w['quoted_minutes'] != null ? ' / ${intOf(w['quoted_minutes'])}' : ''}', style: Theme.of(context).textTheme.bodySmall),
                    ]),
                    if (str(w['notes']).isNotEmpty) Text(str(w['notes']), style: Theme.of(context).textTheme.bodySmall),
                    const SizedBox(height: 6),
                    Wrap(spacing: 8, children: [
                      if (ws.canIn('tables.seat')) FilledButton(onPressed: () => _seat(waiting: w), child: const Text('Seat')),
                      OutlinedButton(
                        onPressed: busy.isNotEmpty ? null : () => run('${w['id']}', () => api.patch('/vendor/waitlist/${Uri.encodeComponent(str(w['id']))}', data: {'status': 'left'})),
                        child: const Text('Left'),
                      ),
                    ]),
                  ]),
                ),
              ),
          ],
          if (arrivals.isNotEmpty) ...[
            const SectionHeader('Bookings today'),
            for (final r in arrivals)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: AppCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Expanded(child: Text('${str(r['name'])} · ${intOf(r['party_size'])}', style: const TextStyle(fontWeight: FontWeight.w700))),
                      StatusChip(label: r['status'] == 'arrived' ? 'Here' : str(r['status']), tone: r['status'] == 'arrived' ? Tone.warning : r['status'] == 'pending' ? Tone.neutral : Tone.info, dense: true),
                    ]),
                    Text(
                      [
                        whenLabel(r['starts_at']),
                        if (r['table'] is Map) str(asJson(r['table'])['label']),
                        if (boolOf(r['has_preorder'])) 'pre-order',
                        if (r['deposit_status'] == 'paid') 'deposit paid',
                      ].join(' · '),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    if (str(r['special_requests']).isNotEmpty) Text('“${str(r['special_requests'])}”', style: Theme.of(context).textTheme.bodySmall),
                    const SizedBox(height: 6),
                    Wrap(spacing: 8, children: [
                      if (r['status'] == 'confirmed' && ws.canIn('reservations.check_in'))
                        OutlinedButton(
                          onPressed: busy.isNotEmpty ? null : () => run('a${r['id']}', () => api.post('/vendor/reservations/${Uri.encodeComponent(str(r['id']))}/arrive', data: const <String, dynamic>{})),
                          child: const Text('Arrived'),
                        ),
                      if (const ['confirmed', 'arrived'].contains(r['status']) && (ws.canIn('tables.seat') || ws.canIn('reservations.manage_sessions')))
                        FilledButton(onPressed: () => _seat(reservation: r), child: const Text('Seat')),
                    ]),
                  ]),
                ),
              ),
          ],
        ];
      }),
    );
  }

  Widget _tableTile(Json t) {
    final st = _tableState[str(t['state'])] ?? ('', Tone.neutral);
    final sn = t['session'] is Map ? asJson(t['session']) : null;
    final colors = toneColors(context, st.$2);
    final next = t['next_reservation'] is Map ? asJson(t['next_reservation']) : null;
    final off = t['state'] == 'unavailable';
    return Opacity(
      opacity: off ? 0.6 : 1,
      child: AppCard(
        color: colors.background,
        borderColor: colors.foreground.withValues(alpha: 0.35),
        padding: const EdgeInsets.all(12),
        onTap: off
            ? null
            : () {
                if (sn != null) {
                  _openSession(str(sn['id']));
                } else if (ws.canIn('tables.seat')) {
                  _seat(table: t);
                }
              },
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(str(t['label']), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900))),
            Icon(Icons.circle, size: 10, color: colors.foreground),
          ]),
          Text('${t['capacity'] != null ? '${intOf(t['capacity'])} seats' : 'Any size'}${str(t['area']).isNotEmpty ? ' · ${str(t['area'])}' : ''}', style: Theme.of(context).textTheme.bodySmall),
          const Spacer(),
          if (sn != null) ...[
            Wrap(spacing: 4, runSpacing: 4, children: [
              sessionChip(sn['status']),
              if (intOf(sn['ready_items']) > 0) StatusChip(label: '${intOf(sn['ready_items'])}', icon: Icons.notifications_none, tone: Tone.warning, dense: true),
              if (intOf(sn['open_requests']) > 0) const StatusChip(label: 'Calling', tone: Tone.danger, dense: true),
            ]),
            const SizedBox(height: 4),
            Text('${sn['guest_count'] ?? '?'} · ${str(asJson(sn['server'])['name'], 'no server')} · ${intOf(sn['minutes'])} min', style: Theme.of(context).textTheme.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
            if (intOf(sn['balance_due_rwf']) > 0) Text(formatRwf(intOf(sn['balance_due_rwf'])), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
          ] else if (next != null)
            Text('${str(next['name'])} · ${whenLabel(next['starts_at'])}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: toneColors(context, Tone.info).foreground))
          else if (t['state'] == 'available' && ws.canIn('tables.seat'))
            Text('Tap to seat', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: colors.foreground)),
        ]),
      ),
    );
  }
}

class _SeatSheet extends ConsumerStatefulWidget {
  const _SeatSheet({this.table, this.waiting, this.reservation, required this.tables, required this.servers});
  final Json? table;
  final Json? waiting;
  final Json? reservation;
  final List<Json> tables;
  final List<Json> servers;

  @override
  ConsumerState<_SeatSheet> createState() => _SeatSheetState();
}

class _SeatSheetState extends ConsumerState<_SeatSheet> {
  late String tableId = str(widget.table?['id'], str(asJson(widget.reservation?['table'])['id']));
  late final guests = TextEditingController(text: '${intOf(widget.reservation?['party_size'] ?? widget.waiting?['party_size'], 2)}');
  late final name = TextEditingController(text: str(widget.waiting?['name'], str(widget.reservation?['name'])));
  String serverId = '';
  String? confirmCode;
  bool busy = false;

  @override
  void dispose() {
    guests.dispose();
    name.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => busy = true);
    final api = ref.read(apiClientProvider);
    try {
      final count = int.tryParse(guests.text) ?? 1;
      if (widget.reservation != null) {
        await api.post('/vendor/reservations/${Uri.encodeComponent(str(widget.reservation!['id']))}/seat', data: {
          'table_id': tableId,
          if (serverId.isNotEmpty) 'server_id': serverId,
          'guest_count': count,
          if (confirmCode == 'TABLE_TOO_SMALL') 'allow_over_capacity': true,
        });
      } else {
        await api.post('/vendor/table-sessions', data: {
          'table_id': tableId,
          'guest_count': count,
          'customer_name': name.text.trim(),
          if (serverId.isNotEmpty) 'server_id': serverId,
          if (widget.waiting != null) 'waitlist_id': widget.waiting!['id'],
          if (confirmCode == 'TABLE_TOO_SMALL') 'allow_over_capacity': true,
          if (confirmCode == 'TABLE_RESERVED') 'ignore_reservation': true,
        });
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (e is ApiException && const ['TABLE_TOO_SMALL', 'TABLE_RESERVED'].contains(e.code)) setState(() => confirmCode = e.code);
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ws = ref.watch(workspaceProvider).value ?? const KitchenWorkspace();
    final free = widget.tables.where((t) => t['state'] == 'available' || t['state'] == 'reserved' || str(t['id']) == tableId).toList();
    final title = widget.reservation != null
        ? 'Seat ${str(widget.reservation!['name'])}'
        : widget.waiting != null
            ? 'Seat ${str(widget.waiting!['name'])}'
            : 'Seat guests at ${str(widget.table?['label'])}';
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 12),
        if (widget.table == null) ...[
          selectField<String>('Table', tableId.isEmpty ? null : tableId, {
            for (final t in free) str(t['id']): '${str(t['label'])}${t['capacity'] != null ? ' · ${intOf(t['capacity'])} seats' : ''}${t['state'] == 'reserved' ? ' · reserved soon' : ''}',
          }, (v) => setState(() {
                tableId = v ?? '';
                confirmCode = null;
              })),
          const SizedBox(height: 10),
        ],
        TextField(controller: guests, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: trn('Guests')), onChanged: (_) => setState(() => confirmCode = null)),
        if (widget.reservation == null) ...[
          const SizedBox(height: 10),
          TextField(controller: name, maxLength: 80, decoration: InputDecoration(labelText: trn('Name (optional)'))),
        ],
        if ((ws.canIn('service.assign_servers') || ws.canIn('tables.seat')) && widget.servers.isNotEmpty) ...[
          const SizedBox(height: 10),
          selectField<String>('Server', serverId, {'': "The table's usual server", for (final s in widget.servers) str(s['id']): str(s['name'])}, (v) => setState(() => serverId = v ?? '')),
        ],
        const SizedBox(height: 14),
        FilledButton(onPressed: tableId.isEmpty || busy ? null : _submit, child: Text(confirmCode != null ? 'Seat them anyway' : 'Seat')),
      ]),
    );
  }
}

class _WaitingSheet extends ConsumerStatefulWidget {
  const _WaitingSheet();

  @override
  ConsumerState<_WaitingSheet> createState() => _WaitingSheetState();
}

class _WaitingSheetState extends ConsumerState<_WaitingSheet> {
  final name = TextEditingController();
  final party = TextEditingController(text: '2');
  final phone = TextEditingController();
  final quoted = TextEditingController();
  final notes = TextEditingController();
  bool busy = false;

  @override
  void dispose() {
    for (final c in [name, party, phone, quoted, notes]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Add to the waiting list', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: TextField(controller: name, maxLength: 80, decoration: InputDecoration(labelText: trn('Name')))),
            const SizedBox(width: 10),
            SizedBox(width: 90, child: TextField(controller: party, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: trn('Guests')))),
          ]),
          Row(children: [
            Expanded(child: TextField(controller: phone, maxLength: 20, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: trn('Phone (optional)')))),
            const SizedBox(width: 10),
            SizedBox(width: 140, child: TextField(controller: quoted, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: trn('Quoted wait (min)')))),
          ]),
          TextField(controller: notes, maxLength: 200, decoration: InputDecoration(labelText: trn('Notes'), hintText: trn('High chair, terrace…'))),
          const SizedBox(height: 10),
          FilledButton(
            onPressed: busy
                ? null
                : () async {
                    setState(() => busy = true);
                    final ok = await runAction(context, () => ref.read(apiClientProvider).post('/vendor/waitlist', data: {
                          'name': name.text.trim(),
                          'party_size': int.tryParse(party.text) ?? 1,
                          'phone': phone.text.trim(),
                          'quoted_minutes': quoted.text.trim().isEmpty ? '' : int.tryParse(quoted.text),
                          'notes': notes.text.trim(),
                        }));
                    if (!context.mounted) return;
                    setState(() => busy = false);
                    if (ok != null) Navigator.pop(context, true);
                  },
            child: const Text('Add'),
          ),
        ]),
      );
}

/// One table visit (the website's SessionPanel): guests, server, orders, the
/// bill and what still stops it from closing. Every button is checked again
/// by the server.
class SessionScreen extends ConsumerStatefulWidget {
  const SessionScreen({super.key, required this.sessionId, this.servers = const [], this.tables = const []});
  final String sessionId;
  final List<Json> servers;
  final List<Json> tables;

  @override
  ConsumerState<SessionScreen> createState() => _SessionScreenState();
}

class _SessionScreenState extends ConsumerState<SessionScreen> with OpsPage {
  bool overrideClose = false;
  final reason = TextEditingController();

  @override
  Duration? get every => const Duration(seconds: 8);

  @override
  Future<Object?> fetch() async {
    final result = asJson(await api.get('/vendor/table-sessions/${Uri.encodeComponent(widget.sessionId)}'));
    return result['session'] is Map ? result['session'] : result;
  }

  @override
  void dispose() {
    reason.dispose();
    super.dispose();
  }

  String get _sid => Uri.encodeComponent(widget.sessionId);

  @override
  Widget build(BuildContext context) {
    final s = data;
    final status = sessionStatus[str(s?['status'])];
    return Scaffold(
      appBar: AppBar(title: Text(s == null ? 'Table' : '${str(asJson(s['table'])['label'])} · ${status?.$1 ?? str(s['status'])}')),
      body: body((s) {
        final theme = Theme.of(context);
        final closed = s['status'] == 'closed';
        final free = widget.tables.where((t) => t['state'] == 'available').toList();
        final invoice = s['invoice'] is Map ? asJson(s['invoice']) : null;
        return [
          Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            sessionChip(s['status']),
            if (s['guest_count'] != null) StatusChip(label: '${s['guest_count']}', icon: Icons.people_outline, dense: true),
            if (str(s['customer_name']).isNotEmpty) StatusChip(label: str(s['customer_name']), tone: Tone.brand, dense: true),
            if (s['source'] == 'reservation') const StatusChip(label: 'Booking', tone: Tone.info, dense: true),
            Text('Seated ${minutesAgo(s['started_at'])}', style: theme.textTheme.bodySmall),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: _Mini('Orders', '${intOf(s['orders_count'])}${intOf(s['open_orders']) > 0 ? ' · ${intOf(s['open_orders'])} open' : ''}')),
            const SizedBox(width: 8),
            Expanded(child: _Mini('Ready to serve', '${intOf(s['ready_items'])}', warn: intOf(s['ready_items']) > 0)),
            const SizedBox(width: 8),
            Expanded(child: _Mini('Due', formatRwf(intOf(s['balance_due_rwf'])), warn: intOf(s['balance_due_rwf']) > 0)),
          ]),
          const SizedBox(height: 12),
          for (final o in asJsonList(s['orders']))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AppCard(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(str(o['order_number']), style: const TextStyle(fontWeight: FontWeight.w700)),
                        Text('${minutesAgo(o['created_at'])} · ${formatRwf(intOf(o['total_rwf']))}', style: theme.textTheme.bodySmall),
                      ]),
                    ),
                    StatusChip(
                      label: o['status'] == 'delivered' ? 'Served' : str(o['status']),
                      tone: o['status'] == 'delivered' ? Tone.success : o['status'] == 'cancelled' ? Tone.danger : Tone.warning,
                      dense: true,
                    ),
                  ]),
                  if (o['status'] != 'cancelled')
                    Wrap(spacing: 4, children: [
                      if (allowed('POST /vendor/orders/:order_id/leftovers'))
                        TextButton.icon(
                          onPressed: busy.isNotEmpty ? null : () => run('left-${o['id']}', () => api.post('/vendor/orders/${Uri.encodeComponent(str(o['id']))}/leftovers', data: const <String, dynamic>{}), success: 'Sent to packing.'),
                          icon: const Icon(Icons.inventory_2_outlined, size: 16),
                          label: const Text('Pack leftovers'),
                        ),
                      if (o['status'] != 'delivered' && allowed('POST /vendor/orders/:order_id/takeaway'))
                        TextButton.icon(
                          onPressed: busy.isNotEmpty ? null : () => run('ta-${o['id']}', () => api.post('/vendor/orders/${Uri.encodeComponent(str(o['id']))}/takeaway', data: const <String, dynamic>{}), success: 'Sent to packing.'),
                          icon: const Icon(Icons.shopping_bag_outlined, size: 16),
                          label: const Text('To take away'),
                        ),
                    ]),
                ]),
              ),
            ),
          if (asJsonList(s['blockers']).isNotEmpty)
            Note('Before this table can close: ${asJsonList(s['blockers']).map((b) => str(b['message'])).join(' · ')}', icon: Icons.warning_amber_rounded),
          if (!closed) ...[
            const SizedBox(height: 12),
            if (ws.canIn('service.assign_servers') || ws.canIn('service.transfer_servers') || ws.canIn('tables.seat'))
              selectField<String>('Server', str(asJson(s['server'])['id']), {'': 'No one yet', for (final p in widget.servers) str(p['id']): str(p['name'])},
                  (v) => run('server', () => api.put('/vendor/table-sessions/$_sid/server', data: {'server_id': (v ?? '').isEmpty ? null : v}))),
            if (ws.canIn('tables.transfer_sessions') && free.isNotEmpty) ...[
              const SizedBox(height: 10),
              selectField<String>('Move guests to', null, {for (final t in free) str(t['id']): '${str(t['label'])}${t['capacity'] != null ? ' (${intOf(t['capacity'])})' : ''}'},
                  (v) => v == null ? null : run('move', () => api.post('/vendor/table-sessions/$_sid/transfer', data: {'table_id': v}), success: 'Guests moved.')),
            ],
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (ws.canIn('service.order_for_guests') && str(asJson(s['table'])['id']).isNotEmpty)
                FilledButton.icon(
                  onPressed: () => context.push('/take-order?table=${Uri.encodeComponent(str(asJson(s['table'])['id']))}'),
                  icon: const Icon(Icons.event_seat_outlined, size: 18),
                  label: const Text('Order for a seat'),
                ),
              if (ws.canIn('service.order_for_guests'))
                OutlinedButton.icon(
                  onPressed: () async {
                    final placed = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => _TableOrderScreen(session: s)));
                    if (placed == true) await load(silent: true);
                  },
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Order for the table'),
                ),
              if (ws.canIn('tables.close_sessions') || ws.canIn('reservations.manage_sessions'))
                FilledButton.icon(
                  onPressed: busy.isNotEmpty || (!boolOf(s['can_close']) && !(overrideClose && reason.text.trim().isNotEmpty))
                      ? null
                      : () => run('close', () => api.post('/vendor/table-sessions/$_sid/close', data: overrideClose ? {'override': true, 'reason': reason.text.trim()} : const <String, dynamic>{}), success: 'Table closed.'),
                  icon: const Icon(Icons.lock_outline, size: 18),
                  label: Text(overrideClose ? 'Close anyway' : 'Close table'),
                ),
              if (invoice != null && ws.canIn('invoices.view'))
                OutlinedButton.icon(
                  onPressed: () => context.push('/invoices?invoice=${Uri.encodeComponent(str(invoice['id']))}'),
                  icon: const Icon(Icons.receipt_long_outlined, size: 18),
                  label: Text(str(invoice['invoice_number'])),
                ),
            ]),
            if (!boolOf(s['can_close']) && ws.canIn('tables.session_override')) ...[
              const SizedBox(height: 10),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: overrideClose,
                onChanged: (v) => setState(() => overrideClose = v ?? false),
                title: const Text('Close with things still open (manager)'),
              ),
              if (overrideClose) TextField(controller: reason, maxLength: 200, onChanged: (_) => setState(() {}), decoration: InputDecoration(hintText: trn('Why? (kept on the record)'))),
            ],
          ],
          if (closed && asJsonList(s['close_exceptions']).isNotEmpty)
            Text('Closed by ${str(s['closed_by'])} with: ${stringList(s['close_exceptions']).join(' ')}', style: theme.textTheme.bodySmall),
        ];
      }),
    );
  }
}

class _Mini extends StatelessWidget {
  const _Mini(this.label, this.value, {this.warn = false});
  final String label;
  final String value;
  final bool warn;

  @override
  Widget build(BuildContext context) => AppCard(
        color: warn ? toneColors(context, Tone.warning).background : null,
        padding: const EdgeInsets.all(10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label.toUpperCase(), style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 0.4)),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w900)),
        ]),
      );
}

/// A server takes the table's order. Prices are the menu's; the server works out the bill.
class _TableOrderScreen extends ConsumerStatefulWidget {
  const _TableOrderScreen({required this.session});
  final Json session;

  @override
  ConsumerState<_TableOrderScreen> createState() => _TableOrderScreenState();
}

class _TableOrderScreenState extends ConsumerState<_TableOrderScreen> with OpsPage {
  final lines = <String, int>{}; // 'id|d' or 'id|t' → quantity
  String search = '';

  @override
  Future<Object?> fetch() => api.get('/vendor/table-sessions/${Uri.encodeComponent(str(widget.session['id']))}/menu');

  List<Json> get _items => [
        for (final g in asJsonList(data?['menu']))
          for (final i in asJsonList(g['items'])) i,
      ];

  void _bump(String id, bool away, int delta) => setState(() {
        final key = '$id|${away ? 't' : 'd'}';
        lines[key] = ((lines[key] ?? 0) + delta).clamp(0, 50);
      });

  @override
  Widget build(BuildContext context) {
    final chosen = lines.entries.where((e) => e.value > 0).toList();
    final total = chosen.fold<int>(0, (sum, e) => sum + intOf(_items.where((i) => str(i['id']) == e.key.split('|').first).firstOrNull?['price_rwf']) * e.value);
    return Scaffold(
      appBar: AppBar(title: Text('Order for ${str(asJson(widget.session['table'])['label'])}')),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(children: [
            Expanded(child: Text('About ${formatRwf(total)} (the bill shows the final amount)', style: Theme.of(context).textTheme.bodySmall)),
            FilledButton(
              onPressed: chosen.isEmpty || busy.isNotEmpty
                  ? null
                  : () async {
                      final ok = await run(
                        'place',
                        () => api.post('/vendor/table-sessions/${Uri.encodeComponent(str(widget.session['id']))}/orders', data: {
                          'items': [for (final e in chosen) {'menu_item_id': e.key.split('|').first, 'quantity': e.value, 'takeaway': e.key.endsWith('|t')}],
                        }),
                        success: 'Sent to the kitchen.',
                        reload: false,
                      );
                      if (ok != null && context.mounted) Navigator.pop(context, true);
                    },
              child: const Text('Send to the kitchen'),
            ),
          ]),
        ),
      ),
      body: body((json) {
        final shown = _items.where((i) => search.isEmpty || str(i['name']).toLowerCase().contains(search.toLowerCase())).toList();
        return [
          TextField(decoration: InputDecoration(hintText: trn('Find a dish…'), prefixIcon: const Icon(Icons.search)), onChanged: (v) => setState(() => search = v)),
          const SizedBox(height: 8),
          for (final item in shown)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(str(item['name']), style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text('${formatRwf(intOf(item['price_rwf']))}${item['is_available'] == false ? ' · unavailable' : ''}', style: Theme.of(context).textTheme.bodySmall),
                  ]),
                ),
                Stepper2(label: 'Here', value: lines['${item['id']}|d'] ?? 0, disabled: item['is_available'] == false, onChanged: (d) => _bump(str(item['id']), false, d)),
                const SizedBox(width: 8),
                Stepper2(label: 'Away', value: lines['${item['id']}|t'] ?? 0, disabled: item['is_available'] == false, onChanged: (d) => _bump(str(item['id']), true, d)),
              ]),
            ),
        ];
      }),
    );
  }
}

/// − value + with a small label above.
class Stepper2 extends StatelessWidget {
  const Stepper2({super.key, required this.label, required this.value, required this.onChanged, this.disabled = false});
  final String label;
  final int value;
  final ValueChanged<int> onChanged;
  final bool disabled;

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        Text(label.toUpperCase(), style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w800)),
        Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(visualDensity: VisualDensity.compact, tooltip: trn('Less $label'), onPressed: value == 0 ? null : () => onChanged(-1), icon: const Icon(Icons.remove_circle_outline, size: 22)),
          SizedBox(width: 18, child: Text('$value', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w900))),
          IconButton(visualDensity: VisualDensity.compact, tooltip: trn('More $label'), onPressed: disabled ? null : () => onChanged(1), icon: const Icon(Icons.add_circle, size: 22)),
        ]),
      ]);
}

/// My tables (the website's VendorMyTablesPage): a server's own tables, what
/// is ready, guests calling, what they still owe.
class MyTablesScreen extends ConsumerStatefulWidget {
  const MyTablesScreen({super.key});

  @override
  ConsumerState<MyTablesScreen> createState() => _MyTablesScreenState();
}

class _MyTablesScreenState extends ConsumerState<MyTablesScreen> with OpsPage {
  List<Json> packing = [];

  bool get _staff => asJson(ws.raw['actor'])['type'] == 'staff';

  @override
  Duration? get every => const Duration(seconds: 8);

  @override
  Future<Object?> fetch() async {
    if (ws.canIn('packing.view')) {
      try {
        packing = asJsonList(asJson(await api.get('/vendor/packing'))['tasks']);
      } catch (_) {}
    }
    return api.get('/vendor/table-sessions', query: {if (_staff) 'mine': 'true'});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_staff ? 'My tables' : 'Tables now')),
      floatingActionButton: ws.canIn('service.order_for_guests')
          ? FloatingActionButton.extended(onPressed: () => context.push('/take-order'), icon: const Icon(Icons.edit_note), label: const Text('Take customer order'))
          : null,
      body: body((json) {
        final sessions = asJsonList(json['sessions']);
        final ready = sessions.fold<int>(0, (n, s) => n + intOf(s['ready_items']));
        final ids = {for (final s in sessions) str(s['id'])};
        final packed = packing.where((t) => t['status'] == 'packed' && const ['leftover', 'takeaway'].contains(t['kind']) && ids.contains(str(t['session_id']))).toList();
        return [
          if (ready > 0 && ws.canIn('service.view_ready'))
            AppCard(
              color: Theme.of(context).colorScheme.primary,
              onTap: () => context.push('/service'),
              child: Row(children: [
                Icon(Icons.notifications_active_outlined, color: Theme.of(context).colorScheme.onPrimary),
                const SizedBox(width: 8),
                Expanded(child: Text('$ready item${ready == 1 ? '' : 's'} ready to serve', style: TextStyle(fontWeight: FontWeight.w800, color: Theme.of(context).colorScheme.onPrimary))),
                Icon(Icons.arrow_forward, color: Theme.of(context).colorScheme.onPrimary),
              ]),
            ),
          if (packed.isNotEmpty) ...[
            const SectionHeader('Packed, ready to hand over'),
            for (final t in packed)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${str(t['table_label'])} · ${t['kind'] == 'leftover' ? 'Leftovers' : 'Takeaway'}'),
                subtitle: Text(asJsonList(t['items']).map((i) => '${intOf(i['quantity'])}× ${str(i['name'])}').join(', ')),
                trailing: TextButton(
                  onPressed: busy.isNotEmpty ? null : () => run('h${t['id']}', () => api.post('/vendor/packing/${Uri.encodeComponent(str(t['id']))}/handover')),
                  child: const Text('Handed over'),
                ),
              ),
          ],
          const SizedBox(height: 8),
          if (sessions.isEmpty)
            const SizedBox(height: 240, child: EmptyState(icon: Icons.restaurant_outlined, title: 'No tables right now', message: 'When the host seats guests at your tables, they show here.'))
          else
            for (final s in sessions)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: AppCard(
                  onTap: () async {
                    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => SessionScreen(sessionId: str(s['id']))));
                    await load(silent: true);
                  },
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text(str(asJson(s['table'])['label']), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900))),
                      sessionChip(s['status']),
                    ]),
                    Text('${s['guest_count'] ?? '?'} guests · ${intOf(s['minutes'])} min${str(s['customer_name']).isNotEmpty ? ' · ${str(s['customer_name'])}' : ''}', style: Theme.of(context).textTheme.bodySmall),
                    const SizedBox(height: 8),
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      if (intOf(s['ready_items']) > 0) StatusChip(label: '${intOf(s['ready_items'])} ready', icon: Icons.notifications_none, tone: Tone.warning, dense: true),
                      if (intOf(s['open_requests']) > 0) const StatusChip(label: 'Guests calling', tone: Tone.danger, dense: true),
                      if (intOf(s['open_flags']) > 0) const StatusChip(label: 'Kitchen problem', tone: Tone.danger, dense: true),
                      if (intOf(s['packing_open']) > 0) const StatusChip(label: 'Packing', tone: Tone.info, dense: true),
                      if (intOf(s['balance_due_rwf']) > 0) StatusChip(label: formatRwf(intOf(s['balance_due_rwf'])), tone: Tone.brand, dense: true),
                      if (boolOf(s['can_close'])) const StatusChip(label: 'Ready to close', tone: Tone.success, dense: true),
                    ]),
                  ]),
                ),
              ),
        ];
      }),
    );
  }
}
