import 'package:flutter/material.dart' hide Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../i18n/kl_text.dart';
import '../../i18n/language.dart';
import 'ops_kit.dart';

const _stageTone = {'pending': 'amber', 'accepted': 'blue', 'preparing': 'brown', 'ready': 'emerald', 'cancelled': 'red'};
const _flagTitles = {'delayed': 'Running late', 'unavailable': "Can't make a dish", 'assistance': 'Need help'};

IconData _fulfilmentIcon(String f) => switch (f) {
      'pickup' => Icons.shopping_bag_outlined,
      'delivery' || 'vendor_delivery' => Icons.delivery_dining_outlined,
      _ => Icons.restaurant_outlined,
    };

/// Cooking (the website's VendorKitchenQueuePage): each department sees only
/// its own tickets (the server filters them) and moves them through its own
/// stages; the order's status follows from all its tickets.
class CookingScreen extends ConsumerStatefulWidget {
  const CookingScreen({super.key});

  @override
  ConsumerState<CookingScreen> createState() => _CookingScreenState();
}

class _CookingScreenState extends ConsumerState<CookingScreen> with OpsPage {
  String department = '';
  String view = 'live';
  List<Json> staff = [];

  @override
  Duration? get every => const Duration(seconds: 8);

  @override
  Future<Object?> fetch() => api.get('/vendor/kitchen/queue', query: {
        if (department.isNotEmpty) 'department_id': department,
        if (view == 'history') 'status': 'history',
      });

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!ws.canIn('kitchen.assign_tasks') || !ws.canIn('staff.view')) return;
      try {
        final result = asJson(await api.get('/vendor/staff', query: {'status': 'active'}));
        if (mounted) setState(() => staff = asJsonList(result['staff']));
      } catch (_) {}
    });
  }

  String _base(Json t) => '/vendor/kitchen/orders/${Uri.encodeComponent(str(asJson(t['order'])['id']))}/tickets/${Uri.encodeComponent(str(t['id']))}';

  void _move(Json t, String status) => run('${t['id']}:$status', () => api.patch(_base(t), data: {'status': status}));

  Future<void> _pause(Json t) async {
    String reason = '';
    if (!boolOf(t['paused'])) {
      final answer = await askText(context, title: 'Why is it paused? (optional)');
      if (answer == null) return;
      reason = answer;
    }
    await run('${t['id']}:pause', () => api.patch('${_base(t)}/pause', data: {'paused': !boolOf(t['paused']), 'reason': reason}));
  }

  Future<void> _cancel(Json t) async {
    final reason = await askText(context,
        title: 'Cancel the ${str(t['department_name'])} part of ${str(asJson(t['order'])['order_number'])}?', message: 'Say why:', required: true, confirmLabel: 'Cancel part');
    if (reason == null || reason.isEmpty) return;
    await run('${t['id']}:cancel', () => api.post('${_base(t)}/cancel', data: {'reason': reason}));
  }

  Future<void> _assign(Json t) async {
    final picked = await pickOne<String>(context, 'Give to…', {'': 'Nobody', for (final m in staff) str(m['id']): str(m['name'])});
    if (picked == null) return;
    await run('${t['id']}:assign', () => api.patch('${_base(t)}/assign', data: {'staff_id': picked.isEmpty ? null : picked}));
  }

  Future<void> _answer(Json t, Json change, bool accept) async {
    var note = '';
    if (!accept) {
      final answer = await askText(context, title: 'Tell the customer why (optional):', initial: 'Already being made');
      if (answer == null) return;
      note = answer;
    }
    await run('${change['id']}:$accept',
        () => api.post('/vendor/orders/${Uri.encodeComponent(str(asJson(t['order'])['id']))}/changes/${Uri.encodeComponent(str(change['id']))}/answer', data: {'accept': accept, 'note': note}));
  }

  Future<void> _flag(Json t, String kind) async {
    final body = await showModalBottomSheet<Json>(context: context, isScrollControlled: true, showDragHandle: true, builder: (_) => _FlagSheet(ticket: t, kind: kind));
    if (body == null) return;
    await run('${t['id']}:flag', () => api.post('${_base(t)}/flags', data: body), success: 'Sent.');
  }

  @override
  Widget build(BuildContext context) {
    final workspace = ref.watch(workspaceProvider).value;
    final departments = workspace?.departmentsFor('kitchen.view_queue') ?? const <Json>[];
    return Scaffold(
      appBar: AppBar(title: const Text('Preparation')),
      body: body(
        header: [
          Segments<String>(value: view, options: const {'live': 'Live queue', 'history': 'History'}, onChanged: (v) {
            setState(() => view = v);
            load();
          }),
          const SizedBox(height: 10),
          DepartmentChips(departments: departments, value: department, includeNone: workspace?.isAdmin ?? false, onChanged: (v) {
            setState(() => department = v);
            load();
          }),
          const SizedBox(height: 10),
        ],
        (json) {
          final tickets = asJsonList(json['tickets']);
          if (tickets.isEmpty) {
            return [
              SizedBox(
                height: 260,
                child: EmptyState(icon: Icons.soup_kitchen_outlined, title: view == 'history' ? 'No finished tickets yet' : 'Nothing to prepare', message: 'New orders appear here on their own.'),
              ),
            ];
          }
          if (view == 'history') return [for (final t in tickets) _TicketCard(ticket: t)];
          final out = <Widget>[];
          for (final stage in const ['pending', 'accepted', 'preparing', 'ready']) {
            final list = tickets.where((t) => t['status'] == stage).toList();
            out.add(Padding(
              padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
              child: Row(children: [
                Expanded(child: Text((stage == 'pending' ? 'New' : stage).toUpperCase(), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, letterSpacing: 0.6))),
                StatusChip(label: '${list.length}', tone: toneOf(_stageTone[stage]!), dense: true),
              ]),
            ));
            for (final t in list) {
              out.add(_TicketCard(
                ticket: t,
                busy: busy,
                onMove: _move,
                tools: _Tools(
                  pause: ws.canIn('kitchen.pause', strOrNull(t['department_id'])) ? () => _pause(t) : null,
                  flag: ws.canIn('kitchen.flag_issues', strOrNull(t['department_id'])) ? (kind) => _flag(t, kind) : null,
                  cancel: ws.canIn('kitchen.cancel_tasks', strOrNull(t['department_id'])) ? () => _cancel(t) : null,
                  assign: ws.canIn('kitchen.assign_tasks', strOrNull(t['department_id'])) && staff.isNotEmpty ? () => _assign(t) : null,
                  resolve: (index) => run('${t['id']}:resolve', () => api.post('${_base(t)}/flags/$index/resolve')),
                  answer: (change, accept) => _answer(t, change, accept),
                ),
              ));
            }
          }
          return out;
        },
      ),
    );
  }
}

class _Tools {
  const _Tools({this.pause, this.flag, this.cancel, this.assign, required this.resolve, required this.answer});
  final VoidCallback? pause;
  final ValueChanged<String>? flag;
  final VoidCallback? cancel;
  final VoidCallback? assign;
  final ValueChanged<Object?> resolve;
  final void Function(Json change, bool accept) answer;
}

class _TicketCard extends StatelessWidget {
  const _TicketCard({required this.ticket, this.busy = '', this.onMove, this.tools});

  final Json ticket;
  final String busy;
  final void Function(Json, String)? onMove;
  final _Tools? tools;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final order = asJson(ticket['order']);
    final items = asJsonList(ticket['items']);
    final where = str(order['table_label']).isNotEmpty
        ? '${str(order['table_label'])}${order['seat_number'] != null ? ' · Seat ${str(order['seat_number'])}' : ''}'
        : str(order['fulfillment_label']);
    final priority = str(order['priority']);
    final next = asJsonList(ticket['allowed_next_statuses']);
    final paused = boolOf(ticket['paused']);
    final hold = boolOf(ticket['payment_hold']);
    final takeaway = items.where((i) => boolOf(i['takeaway'])).map((i) => str(i['name'])).toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(str(ticket['code']), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                Text('${str(ticket['department_name'])} · ${str(order['order_number'])}', style: theme.textTheme.bodySmall, overflow: TextOverflow.ellipsis),
              ]),
            ),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              StatusChip(label: str(ticket['status_label'], str(ticket['status'])), tone: toneOf(_stageTone[str(ticket['status'])] ?? ''), dense: true),
              if (priority.isNotEmpty && priority != 'normal') ...[
                const SizedBox(height: 4),
                StatusChip(label: priority, tone: priority == 'urgent' ? Tone.danger : Tone.warning, dense: true),
              ],
            ]),
          ]),
          for (final f in asJsonList(ticket['flags']).where((f) => f['resolved_at'] == null)) ...[
            const SizedBox(height: 8),
            Note(
              '${const {'delayed': 'Running late', 'unavailable': "Can't make an item", 'assistance': 'Needs help'}[str(f['kind'])] ?? str(f['kind'])}${str(f['note']).isNotEmpty ? ': ${str(f['note'])}' : ''}',
              tone: Tone.danger,
              icon: Icons.warning_amber_rounded,
              trailing: tools == null ? null : IconButton(tooltip: trn('Sorted out'), visualDensity: VisualDensity.compact, icon: const Icon(Icons.check_circle_outline, size: 18), onPressed: () => tools!.resolve(f['index'])),
            ),
          ],
          for (final change in asJsonList(ticket['change_requests'])) ...[
            const SizedBox(height: 8),
            Note('Customer asks: ${str(change['summary'])}', icon: Icons.warning_amber_rounded),
            if (onMove != null && tools != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(children: [
                  Expanded(child: FilledButton(onPressed: busy.isNotEmpty ? null : () => tools!.answer(change, true), child: const Text('Stop it'))),
                  const SizedBox(width: 8),
                  Expanded(child: OutlinedButton(onPressed: busy.isNotEmpty ? null : () => tools!.answer(change, false), child: const Text('Too late'))),
                ]),
              ),
          ],
          if (takeaway.isNotEmpty) ...[const SizedBox(height: 8), Note('To take away: ${takeaway.join(', ')}', tone: Tone.brand, icon: Icons.shopping_bag_outlined)],
          if (paused) ...[
            const SizedBox(height: 8),
            Note('Paused${str(ticket['pause_reason']).isNotEmpty ? ': ${str(ticket['pause_reason'])}' : ''}', tone: Tone.info, icon: Icons.pause_circle_outline),
          ],
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            StatusChip(label: where, icon: _fulfilmentIcon(str(order['fulfillment'])), tone: Tone.brand, dense: true),
            if (str(order['guest_name']).isNotEmpty) Text(str(order['guest_name']), style: theme.textTheme.bodySmall),
            Text(
              str(order['order_type']) != 'immediate' && order['scheduled_for'] != null ? 'for ${whenLabel(order['scheduled_for'])}' : minutesAgo(order['placed_at']),
              style: theme.textTheme.bodySmall,
            ),
          ]),
          const SizedBox(height: 8),
          for (final item in items)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${intOf(item['quantity'])}× ${str(item['name'])}', style: const TextStyle(fontWeight: FontWeight.w700)),
                if (stringList(item['options']).isNotEmpty) Text(stringList(item['options']).join(', '), style: theme.textTheme.bodySmall),
                if (str(item['note']).isNotEmpty) Text('Note: ${str(item['note'])}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: toneColors(context, Tone.warning).foreground)),
              ]),
            ),
          if (hold) ...[const SizedBox(height: 6), const Note('Waiting for payment before preparation', icon: Icons.lock_outline)],
          if (onMove != null && next.isNotEmpty && !hold && !paused) ...[
            const SizedBox(height: 8),
            Row(children: [
              for (var i = 0; i < next.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: i == 0
                      ? FilledButton(
                          onPressed: busy.isNotEmpty ? null : () => onMove!(ticket, str(next[i]['id'])),
                          child: Text(busy == '${ticket['id']}:${next[i]['id']}' ? '…' : next[i]['id'] == 'ready' ? 'Mark ${str(next[i]['label']).toLowerCase()}' : str(next[i]['label'])),
                        )
                      : OutlinedButton(onPressed: busy.isNotEmpty ? null : () => onMove!(ticket, str(next[i]['id'])), child: Text(str(next[i]['label']))),
                ),
              ],
            ]),
          ],
          if (str(ticket['assigned_staff_name']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text('By ${str(ticket['assigned_staff_name'])}', style: theme.textTheme.bodySmall)),
          if (tools != null && ticket['status'] != 'ready' && (tools!.pause != null || tools!.flag != null || tools!.cancel != null || tools!.assign != null)) ...[
            const Divider(height: 18),
            Wrap(spacing: 4, runSpacing: 4, children: [
              if (tools!.pause != null)
                TextButton.icon(onPressed: busy.isNotEmpty ? null : tools!.pause, icon: Icon(paused ? Icons.play_arrow : Icons.pause, size: 16), label: Text(paused ? 'Resume' : 'Pause')),
              if (tools!.flag != null)
                PopupMenuButton<String>(
                  onSelected: tools!.flag,
                  itemBuilder: (_) => [for (final e in const {'delayed': 'Running late', 'unavailable': "Can't make an item", 'assistance': 'Need help'}.entries) PopupMenuItem(value: e.key, child: Text(e.value))],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                    child: Text('Problem…', style: TextStyle(fontWeight: FontWeight.w700, color: toneColors(context, Tone.danger).foreground)),
                  ),
                ),
              if (tools!.cancel != null)
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: toneColors(context, Tone.danger).foreground),
                  onPressed: busy.isNotEmpty ? null : tools!.cancel,
                  icon: const Icon(Icons.cancel_outlined, size: 16),
                  label: const Text('Cancel part'),
                ),
              if (tools!.assign != null) TextButton.icon(onPressed: busy.isNotEmpty ? null : tools!.assign, icon: const Icon(Icons.person_add_alt, size: 16), label: const Text('Give to…')),
            ]),
          ],
        ]),
      ),
    );
  }
}

/// Running late (how long), a dish we can't make (which), or help.
class _FlagSheet extends StatefulWidget {
  const _FlagSheet({required this.ticket, required this.kind});
  final Json ticket;
  final String kind;

  @override
  State<_FlagSheet> createState() => _FlagSheetState();
}

class _FlagSheetState extends State<_FlagSheet> {
  int minutes = 10;
  late final pending = asJsonList(widget.ticket['items']).where((i) => i['service_status'] == 'pending').toList();
  late final items = <String>{if (pending.length == 1) str(pending.first['id'])};
  final note = TextEditingController();

  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final order = asJson(widget.ticket['order']);
    final kind = widget.kind;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('${_flagTitles[kind]}: ${str(order['table_label'], str(order['order_number']))}', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 12),
        if (kind == 'delayed') ...[
          const Text('About how many more minutes?', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final m in const [5, 10, 15, 20, 30, 45]) ChoiceChip(label: Text('$m min'), selected: minutes == m, onSelected: (_) => setState(() => minutes = m)),
          ]),
        ],
        if (kind == 'unavailable') ...[
          const Text("Which dish can't you make?", style: TextStyle(fontWeight: FontWeight.w700)),
          for (final i in pending)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: items.contains(str(i['id'])),
              onChanged: (_) => setState(() => items.contains(str(i['id'])) ? items.remove(str(i['id'])) : items.add(str(i['id']))),
              title: Text('${intOf(i['quantity'])}× ${str(i['name'])}'),
            ),
          if (pending.isEmpty) const Text('Every dish on this ticket is already made.'),
        ],
        const SizedBox(height: 10),
        TextField(
          controller: note,
          maxLength: 200,
          minLines: 2,
          maxLines: 4,
          decoration: InputDecoration(
            hintText: trn(kind == 'assistance' ? 'What do you need?' : 'A word for the customer (optional): "Fresh batch coming", "We have chocolate cake instead"'),
          ),
        ),
        Text(
          kind == 'assistance'
              ? 'The server and the floor are alerted.'
              : kind == 'delayed'
                  ? 'The customer sees how long, and the server is alerted.'
                  : 'The customer chooses: continue without it, choose something else, or cancel. You and the server see the answer.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: kind == 'unavailable' && items.isEmpty
              ? null
              : () => Navigator.pop(context, <String, dynamic>{
                    'kind': kind,
                    'note': note.text.trim(),
                    if (kind == 'delayed') 'minutes': minutes,
                    if (kind == 'unavailable') 'item_ids': items.toList(),
                  }),
          child: const Text('Send'),
        ),
      ]),
    );
  }
}
