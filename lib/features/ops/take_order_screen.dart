import 'dart:math';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/formatters.dart';
import '../../i18n/kl_text.dart';
import '../../i18n/language.dart';
import 'ops_kit.dart';

const _seatTone = {
  'available': Tone.success,
  'occupied': Tone.info,
  'order_placed': Tone.neutral,
  'preparing': Tone.warning,
  'ready': Tone.danger,
  'served': Tone.brand,
  'payment_pending': Tone.warning,
  'paid': Tone.success,
  'unavailable': Tone.neutral,
};
const _method = {'qr': 'Own phone (QR)', 'manual': 'Own phone (typed seat)', 'waiter': 'Ordered with a server'};
const _itemTone = {'pending': Tone.neutral, 'waiting_collection': Tone.danger, 'collected': Tone.info, 'served': Tone.success, 'handed_over': Tone.success, 'cancelled': Tone.neutral};

/// A one-time submission key: the same order sent twice is created once.
String _newKey() {
  final r = Random.secure();
  return 'w-${DateTime.now().microsecondsSinceEpoch}-${List.generate(16, (_) => r.nextInt(36).toRadixString(36)).join()}';
}

class _Line {
  _Line({required this.key, required this.itemId, required this.name, required this.optionIds, required this.options, required this.note, required this.takeaway, required this.quantity});
  final String key;
  final String itemId;
  final String name;
  final List<String> optionIds;
  final List<String> options;
  final String note;
  final bool takeaway;
  int quantity;
}

/// Take customer order (the website's VendorTakeOrderPage): the server picks
/// the table, the guest's own seat, and enters the order from the menu. It
/// becomes that seat's order and bill, as if the guest had ordered.
class TakeOrderScreen extends ConsumerStatefulWidget {
  const TakeOrderScreen({super.key, this.tableId});
  final String? tableId;

  @override
  ConsumerState<TakeOrderScreen> createState() => _TakeOrderScreenState();
}

class _TakeOrderScreenState extends ConsumerState<TakeOrderScreen> with OpsPage {
  late String tableId = widget.tableId ?? '';
  Object? seatNumber;
  Json? seats;
  Json? menu;
  Json? sent;
  final cart = <_Line>[];
  String search = '';
  String department = '';
  String? submission;
  String orderError = '';
  bool sending = false;

  @override
  Duration? get every => const Duration(seconds: 10);

  @override
  Future<Object?> fetch() async {
    if (tableId.isNotEmpty) {
      try {
        seats = asJson(await api.get('/vendor/waiter/tables/${Uri.encodeComponent(tableId)}/seats'));
      } catch (_) {}
      if (menu == null) {
        try {
          menu = asJson(await api.get('/vendor/waiter/tables/${Uri.encodeComponent(tableId)}/menu'));
        } catch (_) {}
      }
    }
    return api.get('/vendor/waiter/tables');
  }

  Json? get _view => seats != null && str(asJson(seats!['table'])['id']) == tableId ? seats : null;
  Json? get _seat => _view == null ? null : asJsonList(_view!['seats']).where((s) => '${s['seat_number']}' == '$seatNumber').firstOrNull;

  void _chooseTable(String id) {
    setState(() {
      tableId = id;
      seatNumber = null;
      seats = null;
      menu = null;
      sent = null;
      cart.clear();
    });
    load(silent: true);
  }

  void _chooseSeat(Object? n) => setState(() {
        seatNumber = n;
        sent = null;
        cart.clear(); // One guest's items can never go to another guest.
        submission = null;
      });

  List<Json> get _items => [for (final g in asJsonList(menu?['menu'])) ...asJsonList(g['items'])];

  int _unit(_Line l) {
    final item = _items.where((i) => str(i['id']) == l.itemId).firstOrNull;
    if (item == null) return 0;
    return intOf(item['price_rwf']) + asJsonList(item['options']).where((o) => l.optionIds.contains(str(o['id']))).fold<int>(0, (s, o) => s + intOf(o['additional_price_rwf']));
  }

  int get _subtotal => cart.fold(0, (s, l) => s + _unit(l) * l.quantity);
  int get _count => cart.fold(0, (n, l) => n + l.quantity);

  void _add(Json item, List<String> optionIds, String note, int quantity, bool takeaway) {
    final key = '${item['id']}|${([...optionIds]..sort()).join(',')}|$note|${takeaway ? 't' : 'd'}';
    setState(() {
      submission = null;
      final found = cart.where((l) => l.key == key).firstOrNull;
      if (found != null) {
        found.quantity = min(50, found.quantity + quantity);
      } else {
        cart.add(_Line(
          key: key,
          itemId: str(item['id']),
          name: str(item['name']),
          optionIds: optionIds,
          options: [for (final o in asJsonList(item['options'])) if (optionIds.contains(str(o['id']))) str(o['name'])],
          note: note,
          takeaway: takeaway,
          quantity: quantity,
        ));
      }
    });
  }

  Future<void> _send(String guestName, String note) async {
    final seat = _seat;
    if (seat == null || sending) return;
    setState(() {
      sending = true;
      orderError = '';
    });
    submission ??= _newKey();
    try {
      final result = asJson(await api.post('/vendor/waiter/tables/${Uri.encodeComponent(tableId)}/seats/${Uri.encodeComponent('${seat['seat_number']}')}/orders', data: {
        'idempotency_key': submission,
        'customer_session_id': seat['customer_session_id'],
        if (seat['customer_session_id'] == null && guestName.isNotEmpty) 'guest_name': guestName,
        if (note.isNotEmpty) 'note': note,
        'expected_subtotal_rwf': _subtotal,
        'items': [
          for (final l in cart) {'menu_item_id': l.itemId, 'quantity': l.quantity, 'option_ids': l.optionIds, if (l.note.isNotEmpty) 'note': l.note, if (l.takeaway) 'takeaway': true},
        ],
      }));
      submission = null;
      if (!mounted) return;
      setState(() {
        cart.clear();
        sent = result;
      });
      Navigator.of(context).maybePop();
      await load(silent: true);
    } catch (e) {
      if (e is ApiException && e.isNetwork) {
        orderError = 'The connection dropped. Tap "Send to the kitchen" again: it will not be sent twice.';
      } else {
        orderError = errorMessage(e);
        final code = e is ApiException ? e.code : '';
        if (code == 'PRICES_CHANGED') menu = null;
        if (const ['PRICES_CHANGED', 'SEAT_CHANGED', 'CART_ITEM_UNAVAILABLE', 'OPTION_UNAVAILABLE'].contains(code)) submission = null;
        if (code == 'PRICES_CHANGED' || code == 'SEAT_CHANGED') await load(silent: true);
      }
      if (mounted) setState(() {});
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Future<void> _review() async {
    final seat = _seat!;
    final label = str(asJson(_view!['table'])['label']);
    final name = TextEditingController();
    final note = TextEditingController();
    setState(() => orderError = '');
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(builder: (sheetContext, setSheet) {
        return Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(sheetContext).bottom),
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Check with the guest · $label, seat ${seat['seat_number']}', style: Theme.of(sheetContext).textTheme.titleMedium),
              const SizedBox(height: 10),
              if (orderError.isNotEmpty) Note(orderError, tone: Tone.danger),
              for (final l in cart)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${l.quantity}× ${l.name}'),
                  subtitle: l.options.isEmpty && l.note.isEmpty && !l.takeaway ? null : Text([...l.options, if (l.takeaway) 'to take away', if (l.note.isNotEmpty) '“${l.note}”'].join(' · ')),
                  trailing: Text(formatRwf(_unit(l) * l.quantity)),
                ),
              const Divider(),
              Row(children: [const Expanded(child: Text('Subtotal', style: TextStyle(fontWeight: FontWeight.w900))), Text(formatRwf(_subtotal), style: const TextStyle(fontWeight: FontWeight.w900))]),
              const SizedBox(height: 6),
              Text("The kitchen prices the order and adds it to this seat's own bill; discounts apply on the bill.", style: Theme.of(sheetContext).textTheme.bodySmall),
              const SizedBox(height: 10),
              if (seat['customer_session_id'] == null) TextField(controller: name, maxLength: 40, decoration: InputDecoration(hintText: trn("Guest's name (optional)"))),
              TextField(controller: note, maxLength: 300, minLines: 1, maxLines: 3, decoration: InputDecoration(hintText: trn('Note for the whole order (optional)'))),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: OutlinedButton(onPressed: sending ? null : () => Navigator.pop(sheetContext), child: const Text('Change order'))),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    onPressed: sending || cart.isEmpty
                        ? null
                        : () async {
                            await _send(name.text.trim(), note.text.trim());
                            if (sheetContext.mounted) setSheet(() {});
                          },
                    child: Text(sending ? 'Sending…' : 'Send to the kitchen'),
                  ),
                ),
              ]),
            ]),
          ),
        );
      }),
    );
  }

  Future<void> _choose(Json item) async {
    final result = await showModalBottomSheet<(List<String>, String, int, bool)>(context: context, isScrollControlled: true, showDragHandle: true, builder: (_) => _ChooseItem(item: item));
    if (result != null) _add(item, result.$1, result.$2, result.$3, result.$4);
  }

  @override
  Widget build(BuildContext context) {
    final view = _view;
    final seat = _seat;
    final disabled = view == null || !boolOf(view['can_order'], true) || seat == null || seat['is_active'] == false;
    return Scaffold(
      appBar: AppBar(title: const Text('Take customer order')),
      bottomNavigationBar: _count > 0
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton(
                  onPressed: disabled ? null : _review,
                  child: Row(children: [
                    Expanded(child: Text('Review $_count item${_count == 1 ? '' : 's'}')),
                    Text(formatRwf(_subtotal), style: const TextStyle(fontWeight: FontWeight.w900)),
                  ]),
                ),
              ),
            )
          : null,
      body: body((json) {
        final tables = asJsonList(json['tables']);
        final theme = Theme.of(context);
        final out = <Widget>[
          Text('For guests ordering through you: pick their table and seat, then their dishes.', style: theme.textTheme.bodySmall),
          const SizedBox(height: 10),
          if (sent != null) _sentBanner(),
          const SectionHeader('1. Table'),
          if (tables.isEmpty)
            const SizedBox(height: 160, child: EmptyState(icon: Icons.soup_kitchen_outlined, title: 'No tables yet', message: 'Tables with seats appear here once the kitchen adds them.'))
          else
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final t in tables)
                Opacity(
                  opacity: boolOf(t['can_order'], true) ? 1 : 0.6,
                  child: ChoiceChip(
                    selected: tableId == str(t['id']),
                    onSelected: (_) => _chooseTable(str(t['id'])),
                    label: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Text(str(t['label']), style: const TextStyle(fontWeight: FontWeight.w900)),
                      Text(intOf(t['seats']) > 0 ? '${intOf(t['seats_taken'])}/${intOf(t['seats'])} seated' : 'No seats', style: const TextStyle(fontSize: 10)),
                      Text(boolOf(t['mine']) ? 'Your table' : str(asJson(t['server'])['name'], 'No server yet'), style: const TextStyle(fontSize: 10)),
                    ]),
                  ),
                ),
            ]),
        ];
        if (tableId.isNotEmpty) {
          out.add(SectionHeader(view != null ? '2. Seat at ${str(asJson(view['table'])['label'])}' : '2. Seat'));
          if (view == null) {
            out.add(const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator())));
          } else if (asJsonList(view['seats']).isEmpty) {
            out.add(Text('${str(asJson(view['table'])['label'])} has no seats. Set its number of seats on the Tables page first.'));
          } else {
            if (!boolOf(view['can_order'], true)) {
              out.add(Note('${str(asJson(view['table'])['label'])} is looked after by ${str(asJson(view['server'])['name'], 'another server')}. Ask a supervisor to give it to you before ordering here.'));
              out.add(const SizedBox(height: 8));
            }
            out.add(Wrap(spacing: 8, runSpacing: 8, children: [for (final s in asJsonList(view['seats'])) _seatCard(s)]));
            if (seat != null) out.add(_seatDetails(seat, str(asJson(view['table'])['label'])));
          }
        }
        if (seat != null && view != null) out.addAll(_menu(view, seat, disabled));
        return out;
      }),
    );
  }

  Widget _sentBanner() {
    final order = asJson(sent!['order']);
    final items = asJsonList(order['items']).fold<int>(0, (n, i) => n + intOf(i['quantity']));
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Note(
        '${boolOf(sent!['already_submitted']) ? 'Already sent' : 'Sent to the kitchen'} · ${str(order['table_label'])}, seat ${str(order['seat_number'])}. '
        '${str(order['order_number'])} · ${formatRwf(intOf(order['total_rwf']))} · $items items. Each department got its part.',
        tone: Tone.success,
        icon: Icons.check_circle_outline,
        trailing: IconButton(visualDensity: VisualDensity.compact, onPressed: () => setState(() => sent = null), icon: const Icon(Icons.close, size: 18)),
      ),
    );
  }

  Widget _seatCard(Json s) {
    final selected = '${s['seat_number']}' == '$seatNumber';
    final off = s['is_active'] == false;
    return SizedBox(
      width: 160,
      child: Opacity(
        opacity: off ? 0.5 : 1,
        child: AppCard(
          padding: const EdgeInsets.all(10),
          borderColor: selected ? Theme.of(context).colorScheme.primary : null,
          onTap: off ? null : () => _chooseSeat(s['seat_number']),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.event_seat_outlined, size: 16),
              const SizedBox(width: 4),
              Expanded(child: Text('Seat ${s['seat_number']}', style: const TextStyle(fontWeight: FontWeight.w900))),
            ]),
            const SizedBox(height: 4),
            StatusChip(label: str(s['status_label']), tone: _seatTone[str(s['status'])] ?? Tone.neutral, dense: true),
            const SizedBox(height: 4),
            Text(
              '${s['customer_session_id'] != null ? str(s['guest_name'], 'Guest') : 'Nobody yet'}${s['assignment_method'] != null ? ' · ${s['assignment_method'] == 'waiter' ? 'with a server' : 'own phone'}' : ''}',
              style: Theme.of(context).textTheme.bodySmall,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            if (intOf(s['balance_rwf']) > 0) Text('${formatRwf(intOf(s['balance_rwf']))} to pay', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
          ]),
        ),
      ),
    );
  }

  Widget _seatDetails(Json seat, String tableLabel) {
    if (seat['customer_session_id'] == null) {
      return Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Note("Seat ${seat['seat_number']} at $tableLabel is free. Sending an order starts this guest's own seat and bill.", tone: Tone.brand),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${str(seat['guest_name'], 'Guest')} · seat ${seat['seat_number']}', style: const TextStyle(fontWeight: FontWeight.w900)),
          Text('${tr(_method[str(seat['assignment_method'])] ?? '')}${seat['started_at'] != null ? ' · since ${minutesAgo(seat['started_at'])}' : ''}', style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 6),
          Text(
            'New items go on this guest\'s own bill. '
            '${intOf(seat['balance_rwf']) > 0 ? '${formatRwf(intOf(seat['balance_rwf']))} still to pay.' : intOf(seat['paid_rwf']) > 0 ? 'Paid ${formatRwf(intOf(seat['paid_rwf']))}.' : ''}'
            '${seat['payment_status'] == 'staff_reconciliation_required' ? ' The cashier needs to check this bill.' : ''}',
            style: const TextStyle(fontSize: 12.5),
          ),
          for (final o in asJsonList(seat['orders'])) ...[
            const SizedBox(height: 8),
            Text('${str(o['order_number'])} · ${str(o['status_label'])} · ${formatRwf(intOf(o['total_rwf']))}${str(o['placed_by']).isNotEmpty ? ' · by ${str(o['placed_by'])}' : ' · own phone'}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Wrap(spacing: 4, runSpacing: 4, children: [
              for (final item in asJsonList(o['items']))
                StatusChip(label: '${intOf(item['quantity'])}× ${str(item['name'])}: ${str(item['service_status_label'])}', tone: _itemTone[str(item['service_status'])] ?? Tone.neutral, dense: true),
            ]),
          ],
        ]),
      ),
    );
  }

  List<Widget> _menu(Json view, Json seat, bool disabled) {
    final departments = asJsonList(menu?['departments']);
    final groups = asJsonList(menu?['menu']);
    final out = <Widget>[SectionHeader('3. Order for ${str(asJson(view['table'])['label'])}, seat ${seat['seat_number']}')];
    if (menu == null) {
      out.add(const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator())));
      return out;
    }
    if (orderError.isNotEmpty) out.add(Note(orderError, tone: Tone.danger));
    out.add(TextField(decoration: InputDecoration(hintText: trn('Find a dish or drink…'), prefixIcon: const Icon(Icons.search)), onChanged: (v) => setState(() => search = v)));
    if (departments.length > 1) {
      out.add(const SizedBox(height: 8));
      out.add(DepartmentChips(departments: departments, value: department, onChanged: (v) => setState(() => department = v)));
    }
    var any = false;
    for (final g in groups) {
      final items = asJsonList(g['items']).where((i) => (department.isEmpty || str(i['department_id']) == department) && (search.isEmpty || str(i['name']).toLowerCase().contains(search.toLowerCase()))).toList();
      if (items.isEmpty) continue;
      any = true;
      out.add(Padding(padding: const EdgeInsets.fromLTRB(4, 14, 4, 4), child: Text(str(g['category'], str(g['name'])).toUpperCase(), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900))));
      for (final item in items) {
        final off = item['is_available'] == false;
        final inCart = cart.where((l) => l.itemId == str(item['id'])).fold<int>(0, (n, l) => n + l.quantity);
        out.add(ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(str(item['name']), style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text('${formatRwf(intOf(item['price_rwf']))}${asJsonList(item['options']).isNotEmpty ? ' · options' : ''}${off ? ' · unavailable' : ''}'),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            if (inCart > 0) StatusChip(label: '$inCart in order', tone: Tone.brand, dense: true),
            IconButton.filled(tooltip: trn('Add ${str(item['name'])}'), onPressed: off || disabled ? null : () => _choose(item), icon: const Icon(Icons.add)),
          ]),
        ));
      }
    }
    if (!any) out.add(const Padding(padding: EdgeInsets.all(16), child: Text('Nothing matches.')));
    if (cart.isNotEmpty) {
      out.add(const SectionHeader("This guest's order"));
      for (final l in cart) {
        out.add(ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(l.name),
          subtitle: l.options.isEmpty && l.note.isEmpty && !l.takeaway ? null : Text([...l.options, if (l.takeaway) 'to take away', if (l.note.isNotEmpty) '“${l.note}”'].join(' · ')),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(tooltip: trn('Fewer'), onPressed: () => setState(() => l.quantity <= 1 ? cart.remove(l) : l.quantity--), icon: const Icon(Icons.remove_circle_outline)),
            Text('${l.quantity}', style: const TextStyle(fontWeight: FontWeight.w900)),
            IconButton(tooltip: trn('More'), onPressed: l.quantity >= 50 ? null : () => setState(() => l.quantity++), icon: const Icon(Icons.add_circle)),
            SizedBox(width: 80, child: Text(formatRwf(_unit(l) * l.quantity), textAlign: TextAlign.end)),
          ]),
        ));
      }
    } else {
      out.add(const Padding(padding: EdgeInsets.only(top: 10), child: Text('Tap + on a dish to add it.')));
    }
    out.add(const SizedBox(height: 60));
    return out;
  }
}

/// Quantity, options (add-ons, sizes), a note for the kitchen, here or to take away.
class _ChooseItem extends StatefulWidget {
  const _ChooseItem({required this.item});
  final Json item;

  @override
  State<_ChooseItem> createState() => _ChooseItemState();
}

class _ChooseItemState extends State<_ChooseItem> {
  final ids = <String>[];
  final note = TextEditingController();
  int quantity = 1;
  bool takeaway = false;

  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final options = asJsonList(widget.item['options']);
    final groups = <String, List<Json>>{};
    for (final o in options) {
      groups.putIfAbsent(str(o['group_name'], 'Options'), () => []).add(o);
    }
    final unit = intOf(widget.item['price_rwf']) + options.where((o) => ids.contains(str(o['id']))).fold<int>(0, (s, o) => s + intOf(o['additional_price_rwf']));
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(str(widget.item['name']), style: Theme.of(context).textTheme.titleMedium),
          for (final g in groups.entries) ...[
            const SizedBox(height: 10),
            Text(g.key.toUpperCase(), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900)),
            for (final o in g.value)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: ids.contains(str(o['id'])),
                onChanged: (_) => setState(() => ids.contains(str(o['id'])) ? ids.remove(str(o['id'])) : ids.add(str(o['id']))),
                title: Text(str(o['name'])),
                secondary: intOf(o['additional_price_rwf']) > 0 ? Text('+${formatRwf(intOf(o['additional_price_rwf']))}') : null,
              ),
          ],
          const SizedBox(height: 8),
          TextField(controller: note, maxLength: 140, decoration: InputDecoration(hintText: trn('Instructions for the kitchen (e.g. no onions)'))),
          CheckboxListTile(contentPadding: EdgeInsets.zero, value: takeaway, onChanged: (v) => setState(() => takeaway = v ?? false), title: const Text('To take away')),
          Row(children: [
            IconButton(tooltip: trn('Fewer'), onPressed: quantity > 1 ? () => setState(() => quantity--) : null, icon: const Icon(Icons.remove_circle_outline)),
            Text('$quantity', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
            IconButton(tooltip: trn('More'), onPressed: quantity < 50 ? () => setState(() => quantity++) : null, icon: const Icon(Icons.add_circle)),
            const Spacer(),
            FilledButton(onPressed: () => Navigator.pop(context, (List<String>.from(ids), note.text.trim(), quantity, takeaway)), child: Text('Add · ${formatRwf(unit * quantity)}')),
          ]),
        ]),
      ),
    );
  }
}
