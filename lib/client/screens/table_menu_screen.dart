import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';

import '../../api/api_client.dart';
import '../../config.dart';
import '../../i18n/kl_text.dart';
import '../../i18n/language.dart';
import '../client_theme.dart';
import '../customer_api.dart';
import '../market_state.dart';
import '../models.dart' show formatRwf;
import '../table_api.dart';
import '../widgets/market_ui.dart';
import 'table_pay_screen.dart' show openSeatPayments;

/// Ordering at a table: the website's TableMenuPage (`/menu/:token`, what a
/// table's QR code opens). The kitchen's whole menu by service, "Call the
/// waiter" / "Bring the bill", the guest's orders with each department's
/// progress, the kitchen's news and choices, fewer of a dish, a rating once
/// served, the bill, and paying the seat. A seat QR code also opens the
/// guest's own private seat session (`X-Dining-Session-Key`); each order's
/// guest key (`X-Guest-Key`) lets this phone follow it. Both are kept on the phone.
class TableMenuScreen extends StatefulWidget {
  const TableMenuScreen({super.key, required this.token, this.sessionKey = ''});

  /// The table's (or seat's) QR token.
  final String token;

  /// A seat session already opened (typed seat numbers or a waiter's seat).
  final String sessionKey;

  @override
  State<TableMenuScreen> createState() => _TableMenuScreenState();
}

const _storage = FlutterSecureStorage();
String _sessionName(String token) => 'ofk_table_session_$token';
String _ordersName(String token) => 'ofk_table_orders_$token';
String _cartName(String token) => 'ofk_table_cart_$token';

Map<String, dynamic> _map(Object? v) => v is Map ? v.cast<String, dynamic>() : <String, dynamic>{};
List<Map<String, dynamic>> _list(Object? v) => v is List ? v.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList() : const [];
String _s(Object? v) => v == null ? '' : '$v';
int _i(Object? v) => v is num ? v.round() : int.tryParse('$v') ?? 0;
String _message(Object e) => e is ApiException ? e.message : 'That did not work. Try again.';

/// The table token in what a table's QR code holds (`https://…/menu/<token>`).
String? tableTokenFromQr(String raw) {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null) return null;
  final parts = uri.pathSegments;
  final at = parts.indexOf('menu');
  if (at < 0 || at + 1 >= parts.length || parts[at + 1].isEmpty) return null;
  return parts[at + 1];
}

/// Scan a table's QR code, then open its menu.
Future<void> scanTableQr(BuildContext context) async {
  final token = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const _QrScanPage()));
  if (token != null && context.mounted) {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => TableMenuScreen(token: token)));
  }
}

class _QrScanPage extends StatefulWidget {
  const _QrScanPage();

  @override
  State<_QrScanPage> createState() => _QrScanPageState();
}

class _QrScanPageState extends State<_QrScanPage> {
  bool _done = false;
  String? _wrong;

  @override
  Widget build(BuildContext context) => MarketPage(
        title: 'Scan the table’s QR code',
        body: Stack(children: [
          MobileScanner(
            onDetect: (capture) {
              if (_done) return;
              for (final code in capture.barcodes) {
                final token = tableTokenFromQr(code.rawValue ?? '');
                if (token != null) {
                  _done = true;
                  Navigator.pop(context, token);
                  return;
                }
              }
              setState(() => _wrong = 'That is not a KitchenLink table code. Point the camera at the QR code on your table.');
            },
            errorBuilder: (context, error) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text('The camera is not available. Allow KitchenLink to use the camera, or type your table and seat numbers instead.', textAlign: TextAlign.center, style: kText(14, color: Colors.white)),
              ),
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 24,
            child: Notice(_wrong ?? 'Point the camera at the QR code on your table.', tone: _wrong == null ? NoticeTone.info : NoticeTone.warning),
          ),
        ]),
      );
}

class _Line {
  _Line({required this.key, required this.itemId, required this.name, required this.unit, required this.quantity, this.optionIds = const [], this.options = const [], this.note = '', this.department = ''});
  final String key;
  final String itemId;
  final String name;
  final int unit;
  int quantity;
  final List<String> optionIds;
  final List<String> options;
  final String note;
  final String department;

  Map<String, dynamic> toJson() => {'key': key, 'menu_item_id': itemId, 'name': name, 'unit': unit, 'quantity': quantity, 'option_ids': optionIds, 'options': options, 'note': note, 'department': department};
  static _Line? fromJson(Map<String, dynamic> j) => _s(j['menu_item_id']).isEmpty
      ? null
      : _Line(
          key: _s(j['key']),
          itemId: _s(j['menu_item_id']),
          name: _s(j['name']),
          unit: _i(j['unit']),
          quantity: _i(j['quantity']).clamp(1, 50),
          optionIds: (j['option_ids'] as List? ?? const []).map((e) => '$e').toList(),
          options: (j['options'] as List? ?? const []).map((e) => '$e').toList(),
          note: _s(j['note']),
          department: _s(j['department']),
        );
}

class _TableMenuScreenState extends State<TableMenuScreen> {
  Map<String, dynamic>? _menu;
  String? _error;
  Map<String, dynamic>? _seatSession;
  String? _seatError;
  String _department = '';
  List<_Line> _cart = [];
  List<Map<String, dynamic>> _myOrders = []; // {id, key, number}
  final _menuKey = GlobalKey();

  TableApi get _api => context.read<TableApi>();
  String get _token => widget.token;
  String get _seatKey => _s(_seatSession?['session_key']);

  @override
  void initState() {
    super.initState();
    _restore();
    _load();
  }

  Future<void> _restore() async {
    try {
      final cart = await _storage.read(key: _cartName(_token));
      final orders = await _storage.read(key: _ordersName(_token));
      if (!mounted) return;
      setState(() {
        if (cart != null) _cart = _list(jsonDecode(cart)).map(_Line.fromJson).whereType<_Line>().toList();
        if (orders != null) _myOrders = _list(jsonDecode(orders));
      });
    } catch (_) {}
  }

  void _saveCart() => _storage.write(key: _cartName(_token), value: jsonEncode(_cart.map((l) => l.toJson()).toList())).catchError((_) {});
  void _saveOrders() => _storage.write(key: _ordersName(_token), value: jsonEncode(_myOrders.length > 10 ? _myOrders.sublist(_myOrders.length - 10) : _myOrders)).catchError((_) {});

  Future<void> _load() async {
    try {
      final menu = await _api.tableMenu(_token);
      if (!mounted) return;
      setState(() {
        _menu = menu;
        _error = null;
      });
      if (_map(menu['table'])['seat'] == null) return;
      try {
        var saved = widget.sessionKey;
        if (saved.isEmpty) saved = await _storage.read(key: _sessionName(_token)) ?? '';
        final session = await _api.openSession(_token, saved);
        final key = _s(session['session_key']).isNotEmpty ? _s(session['session_key']) : saved;
        if (key.isNotEmpty) await _storage.write(key: _sessionName(_token), value: key);
        if (mounted) setState(() => _seatSession = {...session, 'session_key': key});
      } catch (e) {
        if (mounted) setState(() => _seatError = _message(e));
      }
    } catch (e) {
      if (mounted) setState(() => _error = _message(e));
    }
  }

  void _add(Map<String, dynamic> item, [List<String> optionIds = const [], String note = '']) {
    final options = _list(item['options']).where((o) => optionIds.contains(_s(o['id']))).toList();
    final unit = _i(item['price_rwf']) + options.fold<int>(0, (s, o) => s + _i(o['additional_price_rwf']));
    final key = '${item['id']}|${([...optionIds]..sort()).join(',')}|$note';
    final departments = {for (final d in _list(_menu?['departments'])) _s(d['id']): _s(d['name'])};
    setState(() {
      final found = _cart.where((l) => l.key == key).firstOrNull;
      if (found != null) {
        found.quantity = (found.quantity + 1).clamp(1, 50);
      } else {
        _cart.add(_Line(
          key: key,
          itemId: _s(item['id']),
          name: _s(item['name']),
          unit: unit,
          quantity: 1,
          optionIds: optionIds,
          options: options.map((o) => _s(o['name'])).toList(),
          note: note,
          department: departments[_s(item['department_id'])] ?? '',
        ));
      }
    });
    _saveCart();
  }

  void _change(String key, int delta) {
    setState(() {
      for (final l in _cart) {
        if (l.key == key) l.quantity += delta;
      }
      _cart.removeWhere((l) => l.quantity <= 0);
    });
    _saveCart();
  }

  void _toMenu() {
    final c = _menuKey.currentContext;
    if (c != null) Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 350));
  }

  Future<void> _chooseOptions(Map<String, dynamic> item) async {
    final picked = await showModalBottomSheet<(List<String>, String)>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: K.surface,
      builder: (_) => _OptionsSheet(item: item),
    );
    if (picked != null) _add(item, picked.$1, picked.$2);
  }

  Future<void> _openCart() async {
    final placed = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: K.surface,
      builder: (_) => StatefulBuilder(
        builder: (c, set) => _CartSheet(
          token: _token,
          tableLabel: _s(_map(_menu?['table'])['label']),
          lines: _cart,
          sessionKey: _seatKey,
          onChange: (key, delta) {
            _change(key, delta);
            set(() {});
          },
        ),
      ),
    );
    if (placed == null || !mounted) return;
    final order = _map(placed['order']);
    setState(() {
      _myOrders = [..._myOrders, {'id': _s(order['id']), 'key': _s(placed['guest_key']), 'number': _s(order['order_number'])}];
      _cart = [];
    });
    _saveOrders();
    _saveCart();
    showMarketSnack(context, 'Order sent to the kitchen.');
  }

  /// A basket started on the marketplace for this kitchen comes to the table.
  void _bringBasket(Cart cart, Map<String, dynamic> kitchen) {
    final items = {for (final g in _list(kitchen['menu'])) for (final i in _list(g['items'])) _s(i['id']): i};
    for (final line in cart.lines.toList()) {
      final item = items[line.dishId];
      if (item == null) continue;
      for (var n = 0; n < line.quantity; n++) {
        _add(item);
      }
    }
    cart.clear();
    _openCart();
  }

  @override
  Widget build(BuildContext context) {
    final menu = _menu;
    if (menu == null) {
      return MarketPage(
        title: 'Table menu',
        body: _error != null
            ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center, style: kText(16, weight: FontWeight.w900))))
            : const Center(child: CircularProgressIndicator()),
      );
    }
    final kitchen = _map(menu['kitchen']);
    final table = _map(menu['table']);
    final seat = table['seat'] == null ? null : _map(table['seat']);
    final ordering = _map(menu['ordering']);
    final canOrder = ordering['can_order'] == true && (seat == null || _seatSession != null);
    final departments = _list(menu['departments']);
    final deptName = {for (final d in departments) _s(d['id']): _s(d['name'])};
    final groups = [
      for (final g in _list(kitchen['menu']))
        (category: _s(g['category']), items: _list(g['items']).where((i) => _department.isEmpty || _s(i['department_id']) == _department).toList()),
    ].where((g) => g.items.isNotEmpty).toList();
    final count = _cart.fold<int>(0, (s, l) => s + l.quantity);
    final estimate = _cart.fold<int>(0, (s, l) => s + l.unit * l.quantity);
    final cart = context.watch<Cart>();
    final basket = cart.service == 'food' && cart.vendor?.id == _s(kitchen['id']) ? cart.lines : const [];
    final promotions = _list(menu['promotions']);

    return MarketPage(
      title: _s(kitchen['name']),
      subtitle: [_s(table['label']), _s(table['area'])].where((s) => s.isNotEmpty).join(' · '),
      bottom: count > 0
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                child: FilledButton(
                  onPressed: _openCart,
                  style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
                  child: Row(children: [
                    const Icon(Icons.shopping_bag_outlined),
                    const SizedBox(width: 8),
                    Text('$count ${count == 1 ? tr('item') : tr('items')}'),
                    const Spacer(),
                    Text('${tr('View order')} · ${formatRwf(estimate)}'),
                  ]),
                ),
              ),
            )
          : null,
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
          if (seat != null) Notice('${tr('Seat')} ${seat['number']} · ${tr('Your orders are kept separate from other guests at this table.')}', tone: NoticeTone.success),
          if (_seatError != null) ...[const SizedBox(height: 8), Notice(_seatError!, tone: NoticeTone.warning)],
          const SizedBox(height: 8),
          if (ordering['can_order'] != true)
            Notice(_s(ordering['reason']), tone: NoticeTone.warning)
          else
            Text(
              '${tr('Order from any of our services — everything comes to your table.')} ${ordering['pay_before_preparation'] == true ? tr('Please pay at the counter before we start preparing.') : '${tr('You pay')} ${_s(ordering['payment_timing_label']).toLowerCase()}.'}',
              style: kText(12.5, color: K.stone600),
            ),
          const SizedBox(height: 12),
          if (ordering['can_order'] == true && basket.isNotEmpty) ...[
            FilledButton.icon(
              onPressed: () => _bringBasket(cart, kitchen),
              icon: const Icon(Icons.shopping_bag_outlined, size: 18),
              label: Text('${tr('Add your basket to this table')} (${basket.fold<num>(0, (n, l) => n + l.quantity).round()} ${tr('items')})'),
            ),
            const SizedBox(height: 12),
          ],
          if (ordering['can_order'] == true) ...[_TableRequests(token: _token), const SizedBox(height: 12)],
          if (promotions.isNotEmpty) ...[
            Notice(
              [
                for (final p in promotions)
                  '${p['name']}: ${p['label']}${p['applies_to'] == 'departments' ? ' ${tr('on')} ${(p['department_ids'] as List? ?? const []).map((id) => deptName['$id']).whereType<String>().join(', ')}' : p['applies_to'] == 'products' ? ' ${tr('on selected dishes')}' : ''}${_i(p['min_order_rwf']) > 0 ? ' (${tr('bills from')} ${formatRwf(_i(p['min_order_rwf']))})' : ''}',
                tr('Taken off your bill automatically.'),
              ].join('\n'),
              tone: NoticeTone.brand,
            ),
            const SizedBox(height: 12),
          ],
          if (_myOrders.isNotEmpty) _MyOrders(token: _token, orders: _myOrders, seatKey: _seatKey, onAddMore: _toMenu),
          if (seat != null && _seatSession != null) ...[
            OutlinedButton.icon(
              onPressed: () => openSeatPayments(context, token: _token, key: _seatKey, table: _s(table['label']), seat: _i(_seatSession!['seat_number'] ?? seat['number'])),
              icon: const Icon(Icons.payments_outlined, size: 18),
              label: const Text('Pay my bill or pay for others'),
            ),
            const SizedBox(height: 12),
          ],
          SizedBox(key: _menuKey, height: 0),
          if (departments.length > 1)
            SizedBox(
              height: 42,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                for (final d in [<String, dynamic>{'id': '', 'name': tr('Everything')}, ...departments])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(label: Text(_s(d['name'])), selected: _department == _s(d['id']), onSelected: (_) => setState(() => _department = _s(d['id']))),
                  ),
              ]),
            ),
          for (final g in groups) ...[
            const SizedBox(height: 16),
            Text(g.category, style: kText(16, weight: FontWeight.w900)),
            const SizedBox(height: 8),
            for (final item in g.items)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Panel(
                  padding: const EdgeInsets.all(12),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (_s(item['image_url']).isNotEmpty) ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.network(context.read<CustomerApi>().media(_s(item['image_url'])) ?? '', width: 72, height: 72, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox(width: 72, height: 72)),
                      ),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(_s(item['name']), style: kText(14.5, weight: FontWeight.w800)),
                        if (_s(item['description']).isNotEmpty) Text(_s(item['description']), maxLines: 2, overflow: TextOverflow.ellipsis, style: kText(12, color: K.stone500)),
                        const SizedBox(height: 6),
                        Row(children: [
                          Expanded(child: Text(formatRwf(_i(item['price_rwf'])), style: kText(14, weight: FontWeight.w900))),
                          if (canOrder)
                            FilledButton.icon(
                              style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
                              onPressed: () => _list(item['options']).isNotEmpty ? _chooseOptions(item) : _add(item),
                              icon: const Icon(Icons.add, size: 16),
                              label: const Text('Add'),
                            ),
                        ]),
                        if (departments.length > 1 && deptName[_s(item['department_id'])] != null) Text(deptName[_s(item['department_id'])]!, style: kText(10.5, color: K.stone500)),
                      ]),
                    ),
                  ]),
                ),
              ),
          ],
        ]),
      ),
    );
  }
}

class _OptionsSheet extends StatefulWidget {
  const _OptionsSheet({required this.item});
  final Map<String, dynamic> item;

  @override
  State<_OptionsSheet> createState() => _OptionsSheetState();
}

class _OptionsSheetState extends State<_OptionsSheet> {
  final _ids = <String>{};
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final o in _list(widget.item['options'])) {
      groups.putIfAbsent(_s(o['group_name']), () => []).add(o);
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(context).bottom + 20),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text(_s(widget.item['name']), style: kText(18, weight: FontWeight.w900)),
          for (final g in groups.entries) ...[
            const SizedBox(height: 10),
            Text(g.key.toUpperCase(), style: kText(11, weight: FontWeight.w900, color: K.stone500)),
            for (final o in g.value)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _ids.contains(_s(o['id'])),
                onChanged: (_) => setState(() => _ids.contains(_s(o['id'])) ? _ids.remove(_s(o['id'])) : _ids.add(_s(o['id']))),
                title: Text(_s(o['name']), style: kText(14)),
                secondary: _i(o['additional_price_rwf']) > 0 ? Text('+${formatRwf(_i(o['additional_price_rwf']))}', style: kText(12, color: K.stone500)) : null,
              ),
          ],
          const SizedBox(height: 8),
          TextField(controller: _note, maxLength: 140, decoration: InputDecoration(labelText: trn('Anything to tell the kitchen?'), counterText: '')),
          const SizedBox(height: 14),
          FilledButton(onPressed: () => Navigator.pop(context, (_ids.toList(), _note.text.trim())), child: const Text('Add to order')),
        ]),
      ),
    );
  }
}

class _CartSheet extends StatefulWidget {
  const _CartSheet({required this.token, required this.tableLabel, required this.lines, required this.sessionKey, required this.onChange});
  final String token;
  final String tableLabel;
  final List<_Line> lines;
  final String sessionKey;
  final void Function(String key, int delta) onChange;

  @override
  State<_CartSheet> createState() => _CartSheetState();
}

class _CartSheetState extends State<_CartSheet> {
  final _name = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final placed = await context.read<TableApi>().placeOrder(
        widget.token,
        {
          if (_name.text.trim().isNotEmpty) 'guest_name': _name.text.trim(),
          'items': [
            for (final l in widget.lines) {'menu_item_id': l.itemId, 'quantity': l.quantity, 'option_ids': l.optionIds, if (l.note.isNotEmpty) 'note': l.note},
          ],
        },
        widget.sessionKey,
      );
      if (mounted) Navigator.pop(context, placed);
    } catch (e) {
      if (mounted) setState(() => _error = _message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final estimate = widget.lines.fold<int>(0, (s, l) => s + l.unit * l.quantity);
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(context).bottom + 20),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text('${tr('Your order')} · ${widget.tableLabel}', style: kText(18, weight: FontWeight.w900)),
          const SizedBox(height: 8),
          for (final l in widget.lines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(l.name, style: kText(14, weight: FontWeight.w800)),
                    if ([l.department, ...l.options, l.note].any((s) => s.isNotEmpty))
                      Text([l.department, ...l.options, l.note].where((s) => s.isNotEmpty).join(' · '), style: kText(11.5, color: K.stone500)),
                  ]),
                ),
                QuantityStepper(value: l.quantity, onChanged: (v) => widget.onChange(l.key, v - l.quantity), label: l.name),
              ]),
            ),
          const SizedBox(height: 8),
          Row(children: [Expanded(child: Text('Estimated total', style: kText(15, weight: FontWeight.w900))), Text(formatRwf(estimate), style: kText(15, weight: FontWeight.w900))]),
          Text('The kitchen confirms the final price on your bill.', style: kText(11.5, color: K.stone500)),
          const SizedBox(height: 12),
          TextField(controller: _name, maxLength: 40, decoration: InputDecoration(labelText: trn('Your name (optional)'), counterText: '')),
          if (_error != null) ...[const SizedBox(height: 8), Notice(_error!)],
          const SizedBox(height: 12),
          FilledButton(onPressed: _busy || widget.lines.isEmpty ? null : _send, child: Text(_busy ? 'Sending…' : 'Send order to the kitchen')),
        ]),
      ),
    );
  }
}

/// "Call the waiter" / "Bring the bill" from the table.
class _TableRequests extends StatefulWidget {
  const _TableRequests({required this.token});
  final String token;

  @override
  State<_TableRequests> createState() => _TableRequestsState();
}

class _TableRequestsState extends State<_TableRequests> {
  List<Map<String, dynamic>> _open = const [];
  String _busy = '';
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await context.read<TableApi>().tableRequests(widget.token);
      if (mounted) setState(() => _open = _list(r['requests']));
    } catch (_) {}
  }

  Future<void> _ask(String kind) async {
    setState(() => _busy = kind);
    try {
      await context.read<TableApi>().sendRequest(widget.token, kind);
      await _load();
    } catch (_) {
      // The button simply stays available.
    } finally {
      if (mounted) setState(() => _busy = '');
    }
  }

  @override
  Widget build(BuildContext context) => Row(children: [
        for (final (kind, label) in const [('call_waiter', 'Call the waiter'), ('request_bill', 'Bring the bill')]) ...[
          if (kind == 'request_bill') const SizedBox(width: 8),
          Expanded(
            child: () {
              final req = _open.where((r) => r['kind'] == kind).firstOrNull;
              return OutlinedButton.icon(
                style: req != null ? OutlinedButton.styleFrom(foregroundColor: Colors.green.shade800, backgroundColor: Colors.green.shade50) : null,
                onPressed: req != null || _busy == kind ? null : () => _ask(kind),
                icon: const Icon(Icons.notifications_active_outlined, size: 18),
                label: Text(req != null ? (req['status'] == 'acknowledged' ? 'On the way' : 'Asked') : label),
              );
            }(),
          ),
        ],
      ]);
}

/// The guest's orders at this table: each department's progress, the
/// kitchen's news, fewer of a dish, a rating once served, and the bill.
class _MyOrders extends StatefulWidget {
  const _MyOrders({required this.token, required this.orders, required this.seatKey, required this.onAddMore});
  final String token;
  final List<Map<String, dynamic>> orders;
  final String seatKey;
  final VoidCallback onAddMore;

  @override
  State<_MyOrders> createState() => _MyOrdersState();
}

class _MyOrdersState extends State<_MyOrders> {
  Map<String, Map<String, dynamic>> _views = {};
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 8), (_) => _load());
  }

  @override
  void didUpdateWidget(covariant _MyOrders old) {
    super.didUpdateWidget(old);
    if (old.orders.length != widget.orders.length) _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _keyOf(String orderId) => _s(widget.orders.where((o) => o['id'] == orderId).firstOrNull?['key']);

  Future<void> _load() async {
    final api = context.read<TableApi>();
    final next = <String, Map<String, dynamic>>{..._views};
    for (final o in widget.orders) {
      try {
        final r = await api.tableOrder(widget.token, _s(o['id']), _s(o['key']));
        next[_s(o['id'])] = _map(r['order']);
      } catch (_) {}
    }
    if (mounted) setState(() => _views = next);
  }

  Future<void> _copyLink() async {
    final data = {
      'o': [for (final o in widget.orders) [o['id'], o['key'], o['number']]],
      if (widget.seatKey.isNotEmpty) 's': widget.seatKey,
    };
    final packed = base64Url.encode(utf8.encode(jsonEncode(data))).replaceAll('=', '');
    final base = kMarketplaceUrl.endsWith('/') ? kMarketplaceUrl : '$kMarketplaceUrl/';
    await Clipboard.setData(ClipboardData(text: '${base}menu/${widget.token}#keep=$packed'));
    if (mounted) showMarketSnack(context, 'Link copied. Open it on any phone to follow your order.');
  }

  @override
  Widget build(BuildContext context) {
    final live = [for (final o in widget.orders) _views[_s(o['id'])]].whereType<Map<String, dynamic>>().toList();
    if (live.isEmpty) return const SizedBox.shrink();
    final bill = live.last['bill'] == null ? null : _map(live.last['bill']);
    final api = context.read<TableApi>();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final order in live.reversed)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: Text(_s(order['order_number']), style: kText(14, weight: FontWeight.w900))),
                StatusPill(_s(order['status_label']), background: order['status'] == 'delivered' ? Colors.green.shade50 : Colors.amber.shade50, foreground: order['status'] == 'delivered' ? Colors.green.shade800 : Colors.amber.shade900),
              ]),
              const SizedBox(height: 8),
              for (final d in _list(order['departments']))
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(_s(d['department_name']), style: kText(12.5, weight: FontWeight.w900)),
                        Text(_list(d['items']).map((i) => '${i['quantity']}× ${i['name']}${i['service_status'] == 'served' ? ' ✓' : ''}').join(', '), style: kText(11.5, color: K.stone500)),
                      ]),
                    ),
                    Text(_s(d['status_label']), style: kText(11, weight: FontWeight.w800, color: K.brown700)),
                  ]),
                ),
              if (_list(order['issues']).isNotEmpty)
                TableOrderIssues(
                  issues: _list(order['issues']),
                  onRespond: (issueId, choice) async {
                    final r = await api.respondIssue(widget.token, _s(order['id']), issueId, choice, _keyOf(_s(order['id'])));
                    if (mounted) setState(() => _views[_s(order['id'])] = _map(r['order']));
                    if (choice == 'swap') widget.onAddMore();
                  },
                ),
              if (!const ['delivered', 'cancelled'].contains(order['status']))
                TableOrderChanges(
                  items: _list(order['items']).where((i) => i['service_status'] != 'cancelled').toList(),
                  changes: _list(order['changes']),
                  onAddMore: widget.onAddMore,
                  onChange: (itemId, quantity) async {
                    final r = await api.changeItem(widget.token, _s(order['id']), itemId, quantity, _keyOf(_s(order['id'])));
                    if (mounted) setState(() => _views[_s(order['id'])] = _map(r['order']));
                    return r;
                  },
                ),
              if (order['status'] == 'delivered') _RateOrder(token: widget.token, orderId: _s(order['id']), guestKey: _keyOf(_s(order['id']))),
            ]),
          ),
        ),
      OutlinedButton.icon(onPressed: _copyLink, icon: const Icon(Icons.link, size: 18), label: const Text('Keep this link')),
      Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 10),
        child: Text('Your orders are kept on this phone. The link follows them on any phone, no account needed. Keep it private.', textAlign: TextAlign.center, style: kText(11.5, color: K.stone500)),
      ),
      if (bill != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Notice(
            '${tr('Your bill')} ${_s(bill['invoice_number'])}: ${_i(bill['balance_due_rwf']) > 0 ? '${formatRwf(_i(bill['balance_due_rwf']))} ${tr('to pay')}' : tr('Paid — thank you')}',
            tone: _i(bill['balance_due_rwf']) > 0 ? NoticeTone.brand : NoticeTone.success,
          ),
        ),
    ]);
  }
}

/// Rating a served order (once).
class _RateOrder extends StatefulWidget {
  const _RateOrder({required this.token, required this.orderId, required this.guestKey});
  final String token;
  final String orderId;
  final String guestKey;

  @override
  State<_RateOrder> createState() => _RateOrderState();
}

class _RateOrderState extends State<_RateOrder> {
  int _rating = 0;
  final _comment = TextEditingController();
  bool _public = true;
  bool _busy = false;
  bool _done = false;
  String? _error;

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _busy = true);
    try {
      await context.read<TableApi>().feedback(widget.token, widget.orderId, widget.guestKey, {'rating': _rating, 'comment': _comment.text.trim(), 'is_public': _public});
      if (mounted) setState(() => _done = true);
    } on ApiException catch (e) {
      if (mounted) setState(() => e.code == 'FEEDBACK_EXISTS' ? _done = true : _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = _message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_done) return Padding(padding: const EdgeInsets.only(top: 8), child: Text('Thank you for your rating!', style: kText(12.5, weight: FontWeight.w800, color: Colors.green.shade800)));
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('How was it?', style: kText(13, weight: FontWeight.w900)),
        Row(children: [
          for (var n = 1; n <= 5; n++)
            IconButton(
              tooltip: '$n ${trn('stars')}',
              onPressed: () => setState(() => _rating = n),
              icon: Icon(n <= _rating ? Icons.star_rounded : Icons.star_border_rounded, color: n <= _rating ? Colors.amber.shade600 : K.stone400),
            ),
        ]),
        if (_rating > 0) ...[
          TextField(controller: _comment, maxLength: 500, decoration: InputDecoration(labelText: trn('Anything to tell us? (optional)'), counterText: '')),
          CheckboxListTile(contentPadding: EdgeInsets.zero, value: _public, onChanged: (v) => setState(() => _public = v ?? true), title: Text("Show it on the kitchen's page", style: kText(13))),
          if (_error != null) Notice(_error!),
          FilledButton(onPressed: _busy ? null : _send, child: const Text('Send')),
        ],
      ]),
    );
  }
}

/// The kitchen's news on a table order (the website's OrderIssues): a dish
/// running late, or one it can't make, with the server's choices.
class TableOrderIssues extends StatefulWidget {
  const TableOrderIssues({super.key, required this.issues, required this.onRespond});
  final List<Map<String, dynamic>> issues;
  final Future<void> Function(String issueId, String choice) onRespond;

  @override
  State<TableOrderIssues> createState() => _TableOrderIssuesState();
}

class _TableOrderIssuesState extends State<TableOrderIssues> {
  String _busy = '';
  String? _error;

  Future<void> _answer(Map<String, dynamic> issue, String choice) async {
    if (choice == 'cancel') {
      final sure = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          title: const Text('Cancel this order?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Keep order')),
            FilledButton(style: FilledButton.styleFrom(backgroundColor: K.red500), onPressed: () => Navigator.pop(d, true), child: const Text('Cancel order')),
          ],
        ),
      );
      if (sure != true || !mounted) return;
    }
    setState(() {
      _busy = '${issue['id']}:$choice';
      _error = null;
    });
    try {
      await widget.onRespond(_s(issue['id']), choice);
    } catch (e) {
      if (mounted) setState(() => _error = _message(e));
    } finally {
      if (mounted) setState(() => _busy = '');
    }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final issue in widget.issues)
          () {
            final choices = _list(issue['choices']);
            final waiting = issue['status'] == 'open' && choices.isNotEmpty;
            final delayed = issue['kind'] == 'delayed';
            return Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: delayed ? Colors.amber.shade50 : waiting ? Colors.red.shade50 : K.stone100,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: delayed ? Colors.amber.shade300 : waiting ? Colors.red.shade200 : K.stone200),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(_s(issue['message']), style: kText(13, weight: FontWeight.w900)),
                if (_s(issue['note']).isNotEmpty) Text(_s(issue['note']), style: kText(12, color: K.stone600)),
                if (issue['status'] == 'answered')
                  Text('${tr('You chose')}: ${_s(issue['choice_label'])}${_i(issue['refund_rwf']) > 0 ? ' · ${formatRwf(_i(issue['refund_rwf']))} ${tr('goes back to you')}' : ''}', style: kText(12, weight: FontWeight.w700)),
                if (waiting)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final c in choices)
                        c['id'] == 'cancel'
                            ? OutlinedButton(
                                onPressed: _busy.isNotEmpty ? null : () => _answer(issue, _s(c['id'])),
                                child: Text(_busy == '${issue['id']}:${c['id']}' ? 'Sending…' : _s(c['label'])),
                              )
                            : FilledButton(
                                onPressed: _busy.isNotEmpty ? null : () => _answer(issue, _s(c['id'])),
                                child: Text(_busy == '${issue['id']}:${c['id']}' ? 'Sending…' : _s(c['label'])),
                              ),
                    ]),
                  ),
              ]),
            );
          }(),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_error!, style: kText(12, weight: FontWeight.w700, color: K.red500))),
      ]);
}

/// "Change my order" on a table order (the website's OrderChanges): fewer of
/// a dish or take it off, as the server allows per dish; more is a new order
/// on the same bill.
class TableOrderChanges extends StatefulWidget {
  const TableOrderChanges({super.key, required this.items, required this.changes, required this.onChange, required this.onAddMore});
  final List<Map<String, dynamic>> items;
  final List<Map<String, dynamic>> changes;
  final Future<Map<String, dynamic>> Function(String itemId, int quantity) onChange;
  final VoidCallback onAddMore;

  @override
  State<TableOrderChanges> createState() => _TableOrderChangesState();
}

class _TableOrderChangesState extends State<TableOrderChanges> {
  bool _open = false;
  String _busy = '';
  String? _done;
  String? _error;

  Future<void> _send(Map<String, dynamic> item, int quantity) async {
    final name = _s(item['name']);
    if (quantity == 0) {
      final sure = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          title: Text('${tr('Take')} $name ${tr('off your order?')}'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Keep it')),
            FilledButton(style: FilledButton.styleFrom(backgroundColor: K.red500), onPressed: () => Navigator.pop(d, true), child: const Text('Take it off')),
          ],
        ),
      );
      if (sure != true || !mounted) return;
    }
    setState(() {
      _busy = '${item['id']}:$quantity';
      _error = null;
      _done = null;
    });
    try {
      final result = await widget.onChange(_s(item['id']), quantity);
      final outcome = _map(result['change_result']);
      if (mounted) {
        setState(() => _done = outcome['result'] == 'asked'
            ? '$name ${tr("is already being made. We asked the kitchen; you'll see its answer here.")}'
            : outcome['result'] == 'cancelled'
                ? tr('That was the only dish, so the order is cancelled.')
                : _i(outcome['refund_rwf']) > 0
                    ? '${tr('Done.')} ${formatRwf(_i(outcome['refund_rwf']))} ${tr('goes back to you')}.'
                    : tr('Done. Your bill was updated.'));
      }
    } catch (e) {
      if (mounted) setState(() => _error = _message(e));
    } finally {
      if (mounted) setState(() => _busy = '');
    }
  }

  @override
  Widget build(BuildContext context) {
    final changeable = widget.items.where((i) => i['change'] is Map).toList();
    final anyChange = changeable.any((i) => _map(i['change'])['mode'] != null);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final c in widget.changes.reversed)
          Text('${_s(c['summary'])} · ${_s(c['status_label'])}${_i(c['refund_rwf']) > 0 ? ' · ${formatRwf(_i(c['refund_rwf']))} ${tr('back to you')}' : ''}${_s(c['answer_note']).isNotEmpty ? ' (${c['answer_note']})' : ''}', style: kText(12)),
        if (!_open)
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (anyChange) OutlinedButton.icon(onPressed: () => setState(() => _open = true), icon: const Icon(Icons.edit_outlined, size: 16), label: const Text('Change my order')),
            OutlinedButton.icon(onPressed: widget.onAddMore, icon: const Icon(Icons.add, size: 16), label: const Text('Add something (same bill)')),
          ])
        else ...[
          for (final item in changeable)
            () {
              final change = _map(item['change']);
              final mode = change['mode'];
              final qty = _i(item['quantity']);
              final name = _s(item['name']);
              return Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('$qty× $name', style: kText(13.5, weight: FontWeight.w800)),
                    if (mode == 'ask') Text('Being made: the kitchen will answer', style: kText(11.5, color: Colors.amber.shade900)),
                    if (mode == null) Text(_s(change['reason']), style: kText(11.5, color: K.stone500)),
                  ]),
                ),
                if (mode != null) ...[
                  if (qty > 1) IconButton(tooltip: '${trn('One less')} $name', onPressed: _busy.isNotEmpty ? null : () => _send(item, qty - 1), icon: const Icon(Icons.remove_circle_outline)),
                  IconButton(tooltip: '${trn('Remove')} $name', color: K.red500, onPressed: _busy.isNotEmpty ? null : () => _send(item, 0), icon: const Icon(Icons.delete_outline)),
                ],
              ]);
            }(),
          Wrap(spacing: 8, children: [
            FilledButton.icon(onPressed: widget.onAddMore, icon: const Icon(Icons.add, size: 16), label: const Text('Add something (same bill)')),
            TextButton(onPressed: () => setState(() => _open = false), child: const Text('Done')),
          ]),
        ],
        if (_done != null) Text(_done!, style: kText(12, weight: FontWeight.w700, color: Colors.green.shade800)),
        if (_error != null) Text(_error!, style: kText(12, weight: FontWeight.w700, color: K.red500)),
      ]),
    );
  }
}
