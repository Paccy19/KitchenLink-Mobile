import '../../i18n/language.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../../i18n/kl_text.dart';
import 'package:provider/provider.dart';

import '../../api/api_client.dart';
import '../client_theme.dart';
import '../models.dart';
import '../table_api.dart';
import '../widgets/market_ui.dart';
import 'table_menu_screen.dart';

/// Paying at a restaurant table: the website's DineInEntry (typing the table
/// and seat numbers) and the table menu's "Pay for Others" panel. The guest
/// opens their seat, then pays their own bill or, with a one-time code from
/// another seat, that seat's bill too. The server decides every amount and
/// which seats may be paid.
class TablePayScreen extends StatefulWidget {
  const TablePayScreen({super.key, required this.vendorId, required this.vendorName});
  final String vendorId;
  final String vendorName;

  @override
  State<TablePayScreen> createState() => _TablePayScreenState();
}

/// The seat this phone opened at a kitchen: its token and private key.
class _Seat {
  const _Seat({required this.token, required this.key, required this.table, required this.seat});
  final String token;
  final String key;
  final String table;
  final int seat;

  Map<String, Object> toJson() => {'token': token, 'key': key, 'table': table, 'seat': seat};
  static _Seat? fromJson(Object? raw) {
    if (raw is! Map || raw['token'] is! String || raw['key'] is! String) return null;
    return _Seat(token: raw['token'] as String, key: raw['key'] as String, table: '${raw['table'] ?? ''}', seat: raw['seat'] is int ? raw['seat'] as int : 0);
  }
}

/// Seats opened on this phone, kept so the same guest gets the same seat back.
/// Saved on the phone too; in memory when the phone's storage is unavailable.
class _SeatStore {
  static final Map<String, _Seat> _memory = {};
  static String _name(String vendorId) => 'kl_table_seat_$vendorId';

  static Future<_Seat?> read(String vendorId) async {
    if (_memory.containsKey(vendorId)) return _memory[vendorId];
    try {
      final raw = await const FlutterSecureStorage().read(key: _name(vendorId));
      final seat = raw == null ? null : _Seat.fromJson(jsonDecode(raw));
      if (seat != null) _memory[vendorId] = seat;
      return seat;
    } catch (_) {
      return null;
    }
  }

  static Future<void> write(String vendorId, _Seat? seat) async {
    if (seat == null) {
      _memory.remove(vendorId);
    } else {
      _memory[vendorId] = seat;
    }
    try {
      if (seat == null) {
        await const FlutterSecureStorage().delete(key: _name(vendorId));
      } else {
        await const FlutterSecureStorage().write(key: _name(vendorId), value: jsonEncode(seat.toJson()));
      }
    } catch (_) {}
  }
}

String _s(Object? v, [String fallback = '']) => v == null || '$v'.isEmpty ? fallback : '$v';
int _i(Object? v) => v is num ? v.round() : int.tryParse('$v') ?? 0;
List<Json> _list(Object? v) => v is List ? v.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList() : const [];
String _message(Object e) => e is ApiException ? e.message : '$e';

const _statusText = {
  'unpaid': 'Unpaid',
  'partially_paid': 'Partially paid',
  'payment_pending': 'Payment pending',
  'paid': 'Paid',
  'staff_reconciliation_required': 'Ask the cashier to reconcile this bill',
};

class _TablePayScreenState extends State<TablePayScreen> {
  _Seat? _seat;
  bool _restoring = true;

  @override
  void initState() {
    super.initState();
    _SeatStore.read(widget.vendorId).then((seat) {
      if (!mounted) return;
      setState(() {
        _seat = seat;
        _restoring = false;
      });
    });
  }

  Future<void> _leave() async {
    await _SeatStore.write(widget.vendorId, null);
    if (mounted) setState(() => _seat = null);
  }

  @override
  Widget build(BuildContext context) {
    final seat = _seat;
    return MarketPage(
      title: 'Pay at the table',
      subtitle: widget.vendorName,
      body: _restoring
          ? const Center(child: CircularProgressIndicator())
          : seat == null
              ? _SeatEntry(vendorId: widget.vendorId, onOpened: (s) => setState(() => _seat = s))
              : _SeatPayments(key: ValueKey(seat.token), seat: seat, onLeave: _leave),
    );
  }
}

/// Paying a seat opened elsewhere (the table menu's "Pay for Others").
Future<void> openSeatPayments(BuildContext context, {required String token, required String key, required String table, required int seat}) =>
    Navigator.of(context).push(MaterialPageRoute(
      builder: (c) => MarketPage(
        title: 'Pay at the table',
        body: _SeatPayments(seat: _Seat(token: token, key: key, table: table, seat: seat), onLeave: () => Navigator.of(c).pop()),
      ),
    ));

/// "Which seat are you at?": the numbers on the table's sign or sticker.
class _SeatEntry extends StatefulWidget {
  const _SeatEntry({required this.vendorId, required this.onOpened});
  final String vendorId;
  final ValueChanged<_Seat> onOpened;

  @override
  State<_SeatEntry> createState() => _SeatEntryState();
}

class _SeatEntryState extends State<_SeatEntry> {
  final _table = TextEditingController();
  final _seatNumber = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _table.dispose();
    _seatNumber.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    final table = _table.text.trim();
    final seat = int.tryParse(_seatNumber.text.trim()) ?? 0;
    if (table.isEmpty || seat < 1) {
      setState(() => _error = 'Enter your table and seat numbers.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // The same guest typing the same seat again gets the same session back.
      final api = context.read<TableApi>();
      final saved = await _SeatStore.read(widget.vendorId);
      final sameSeat = saved != null && saved.table.toLowerCase() == table.toLowerCase() && saved.seat == seat;
      final result = await api.claimSeat(widget.vendorId, table: table, seat: seat, sessionKey: sameSeat ? saved.key : '');
      final key = _s(result['session_key'], sameSeat ? saved.key : '');
      final opened = _Seat(token: _s(result['seat_token']), key: key, table: table, seat: seat);
      await _SeatStore.write(widget.vendorId, opened);
      if (mounted) widget.onOpened(opened);
    } catch (e) {
      if (mounted) setState(() => _error = _message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
      Text('Which seat are you at?', style: kText(18, weight: FontWeight.w900)),
      const SizedBox(height: 4),
      Text('Find the numbers on the sign or sticker on your table.', style: kText(13, color: K.stone500)),
      const SizedBox(height: 16),
      Row(children: [
        Expanded(child: TextField(controller: _table, textCapitalization: TextCapitalization.characters, decoration: InputDecoration(labelText: trn('Table number')))),
        const SizedBox(width: 8),
        Expanded(child: TextField(controller: _seatNumber, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: trn('Seat number')))),
      ]),
      if (_error != null) ...[const SizedBox(height: 12), Notice(_error!)],
      const SizedBox(height: 16),
      FilledButton(onPressed: _busy ? null : _open, child: Text(_busy ? 'Opening…' : 'Open my seat')),
      const SizedBox(height: 8),
      OutlinedButton.icon(onPressed: () => scanTableQr(context), icon: const Icon(Icons.qr_code_scanner, size: 18), label: const Text('Scan the table’s QR code')),
      const SizedBox(height: 24),
      _WaiterAssistance(vendorId: widget.vendorId, onOpened: widget.onOpened),
    ]);
  }
}

/// "Ask a waiter" (the website's WaiterAssistance): not sure of the table or
/// seat, the guest calls a waiter, who gives them a seat. The request is
/// followed every 4 s; once a seat is assigned it opens here, with the
/// request's key as the seat's private key (the server binds them).
class _WaiterAssistance extends StatefulWidget {
  const _WaiterAssistance({required this.vendorId, required this.onOpened});
  final String vendorId;
  final ValueChanged<_Seat> onOpened;

  @override
  State<_WaiterAssistance> createState() => _WaiterAssistanceState();
}

class _WaiterAssistanceState extends State<_WaiterAssistance> {
  static const _storage = FlutterSecureStorage();
  String get _storeKey => 'kl_table_assist_${widget.vendorId}';
  ({String id, String key})? _pending;
  Json? _request;
  final _name = TextEditingController();
  final _note = TextEditingController();
  String? _error;
  String? _notice;
  bool _busy = false;
  bool _opened = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    // A guest already waiting for a waiter comes back to that request.
    _storage.read(key: _storeKey).then((raw) {
      final saved = raw == null ? null : jsonDecode(raw);
      if (saved is Map && saved['id'] is String && saved['key'] is String && mounted) {
        setState(() => _pending = (id: saved['id'] as String, key: saved['key'] as String));
        _follow();
      }
    }).catchError((_) {});
  }

  @override
  void dispose() {
    _timer?.cancel();
    _name.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _forget({String? notice}) async {
    _timer?.cancel();
    try {
      await _storage.delete(key: _storeKey);
    } catch (_) {}
    if (mounted) {
      setState(() {
        _pending = null;
        _request = null;
        _notice = notice;
      });
    }
  }

  void _follow() {
    _timer?.cancel();
    _check();
    _timer = Timer.periodic(const Duration(seconds: 4), (_) => _check());
  }

  Future<void> _check() async {
    final pending = _pending;
    if (pending == null) return;
    try {
      final result = await context.read<TableApi>().assistance(pending.id, pending.key);
      final current = result['request'] is Map ? (result['request'] as Map).cast<String, dynamic>() : <String, dynamic>{};
      if (!mounted) return;
      setState(() => _request = current);
      final assignment = current['assignment'] is Map ? (current['assignment'] as Map).cast<String, dynamic>() : null;
      if (current['status'] == 'assigned' && assignment != null && !_opened) {
        _opened = true;
        final seat = _Seat(token: _s(assignment['seat_token']), key: pending.key, table: _s(assignment['table_label']), seat: _i(assignment['seat_number']));
        await _SeatStore.write(widget.vendorId, seat);
        await _forget();
        widget.onOpened(seat);
      } else if (current['status'] == 'closed' || current['status'] == 'cancelled') {
        await _forget(notice: current['status'] == 'closed' ? 'Your request was closed by the staff. Ask again if you still need a seat.' : null);
      }
    } on ApiException catch (e) {
      if (e.status == 404) await _forget(notice: 'We could not find your request. Please ask again.');
    } catch (_) {
      // A network hiccup: try again on the next tick.
    }
  }

  Future<void> _ask() async {
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      final result = await context.read<TableApi>().askWaiter(widget.vendorId, name: _name.text.trim(), note: _note.text.trim());
      final request = result['request'] is Map ? (result['request'] as Map).cast<String, dynamic>() : <String, dynamic>{};
      final saved = (id: _s(request['id']), key: _s(result['assistance_key']));
      try {
        await _storage.write(key: _storeKey, value: jsonEncode({'id': saved.id, 'key': saved.key}));
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _pending = saved;
        _request = request;
      });
      _follow();
    } catch (e) {
      if (mounted) setState(() => _error = _message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancel() async {
    final pending = _pending;
    if (pending == null) return;
    setState(() => _busy = true);
    try {
      await context.read<TableApi>().cancelAssistance(pending.id, pending.key);
    } catch (_) {
      // Already closed: nothing left to cancel.
    }
    await _forget();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    if (_pending != null) {
      final onTheWay = _request?['status'] == 'acknowledged';
      return Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(Icons.notifications_active_outlined, color: K.brown700),
            const SizedBox(width: 10),
            Expanded(child: Text(onTheWay ? 'A waiter is on the way' : 'A waiter has been notified', style: kText(15, weight: FontWeight.w900))),
          ]),
          const SizedBox(height: 6),
          Text('Stay on this screen. When the waiter assigns your table and seat, your seat opens here automatically.', style: kText(12.5, color: K.stone600)),
          const SizedBox(height: 12),
          OutlinedButton.icon(onPressed: _busy ? null : _cancel, icon: const Icon(Icons.close, size: 18), label: const Text('I no longer need help')),
        ]),
      );
    }
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Not sure of your table or seat?', style: kText(15, weight: FontWeight.w900)),
        const SizedBox(height: 4),
        Text('A waiter will come to you and connect this phone to your seat.', style: kText(12.5, color: K.stone600)),
        const SizedBox(height: 12),
        TextField(controller: _name, maxLength: 40, decoration: InputDecoration(labelText: trn('Your name (optional)'), counterText: '')),
        const SizedBox(height: 8),
        TextField(controller: _note, maxLength: 140, decoration: InputDecoration(labelText: trn('Where are you? (optional)'), counterText: '')),
        if (_notice != null) ...[const SizedBox(height: 8), Notice(_notice!, tone: NoticeTone.info)],
        if (_error != null) ...[const SizedBox(height: 8), Notice(_error!)],
        const SizedBox(height: 12),
        FilledButton.icon(onPressed: _busy ? null : _ask, icon: const Icon(Icons.pan_tool_outlined, size: 18), label: Text(_busy ? 'Calling a waiter…' : 'Call a waiter')),
      ]),
    );
  }
}

/// Your seat's bill and "Pay for Others": a one-time code lets someone else
/// pay your seat; a code from another seat lets you pay theirs. Pick the
/// seats (and how much of each), then pay by mobile money.
class _SeatPayments extends StatefulWidget {
  const _SeatPayments({super.key, required this.seat, required this.onLeave});
  final _Seat seat;
  final VoidCallback onLeave;

  @override
  State<_SeatPayments> createState() => _SeatPaymentsState();
}

class _SeatPaymentsState extends State<_SeatPayments> {
  List<Json> _seats = const [];
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String? _info;
  Json? _code; // the one-time code this seat made
  Json? _payment; // the payment in progress
  final Map<String, TextEditingController> _selected = {}; // customer_session_id -> amount
  final _phone = TextEditingController();
  final _joinCode = TextEditingController();
  Timer? _refresh;
  Timer? _poll;
  ({String fingerprint, String key})? _attempt;

  TableApi get _api => context.read<TableApi>();
  String get _token => widget.seat.token;
  String get _key => widget.seat.key;
  bool get _processing => _s(_payment?['status']) == 'processing';

  @override
  void initState() {
    super.initState();
    _load();
    _refresh = Timer.periodic(const Duration(seconds: 10), (_) => _load(quiet: true));
  }

  @override
  void dispose() {
    _refresh?.cancel();
    _poll?.cancel();
    _phone.dispose();
    _joinCode.dispose();
    for (final c in _selected.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    try {
      final result = await _api.paymentSeats(_token, _key);
      if (!mounted) return;
      setState(() {
        _seats = _list(result['seats']);
        _loading = false;
        if (!quiet) _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      // A background refresh keeps what is on screen.
      setState(() {
        _loading = false;
        if (!quiet || _seats.isEmpty) _error = _message(e);
      });
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => _error = _message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _createCode() => _run(() async {
        final result = await _api.authorize(_token, _key);
        if (!mounted) return;
        setState(() {
          _code = result;
          _info = 'Share this one-time code with the person you allow to pay. It expires in 15 minutes.';
        });
      });

  Future<void> _revokeCode() => _run(() async {
        final id = _s(_code?['authorization_id']);
        if (id.isEmpty) return;
        await _api.revoke(_token, _key, id);
        if (!mounted) return;
        setState(() {
          _code = null;
          _info = 'Payment permission taken back.';
        });
        await _load();
      });

  Future<void> _useCode() => _run(() async {
        final code = _joinCode.text.replaceAll(RegExp(r'\s'), '');
        await _api.acceptCode(_token, _key, code);
        _joinCode.clear();
        if (mounted) setState(() => _info = 'Code accepted. That seat is now in your list below.');
        await _load();
      });

  void _toggle(Json seat) {
    final id = _s(seat['customer_session_id']);
    setState(() {
      final c = _selected.remove(id);
      if (c != null) {
        c.dispose();
      } else {
        _selected[id] = TextEditingController(text: '${_i(seat['balance_rwf'])}');
      }
    });
  }

  int get _total => _selected.values.fold(0, (sum, c) => sum + (int.tryParse(c.text.trim()) ?? 0));

  bool get _amountsValid => _seats.every((seat) {
        final c = _selected[_s(seat['customer_session_id'])];
        if (c == null) return true;
        final amount = int.tryParse(c.text.trim()) ?? 0;
        return amount >= 1 && amount <= _i(seat['balance_rwf']);
      });

  Future<void> _pay() => _run(() async {
        final seats = [
          for (final seat in _seats)
            if (_selected.containsKey(_s(seat['customer_session_id'])))
              {
                'customer_session_id': _s(seat['customer_session_id']),
                'amount_rwf': int.tryParse(_selected[_s(seat['customer_session_id'])]!.text.trim()) ?? 0,
                'balance_version': _s(seat['balance_version']),
              },
        ];
        // The same attempt sent twice (a retry) keeps its key, so it is never charged twice.
        final fingerprint = jsonEncode({'seats': seats, 'phone': _phone.text.trim()});
        final key = _attempt?.fingerprint == fingerprint ? _attempt!.key : 'seat-${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 31)}';
        _attempt = (fingerprint: fingerprint, key: key);
        final result = await _api.pay(_token, _key, {
          'seats': seats,
          'payment_details': {'phone': _phone.text.trim()},
          'idempotency_key': key,
        });
        if (!mounted) return;
        setState(() => _payment = result);
        _afterPayment(result);
      });

  void _afterPayment(Json result) {
    final status = _s(result['status']);
    if (status == 'processing') {
      setState(() => _info = 'Payment prompt sent. Approve it on your phone. Reference: ${_s(result['reference'])}');
      _poll?.cancel();
      _poll = Timer(const Duration(seconds: 4), _check);
      return;
    }
    _attempt = null;
    setState(() {
      _info = status == 'successful' ? 'Payment confirmed. Reference: ${_s(result['reference'])}' : 'Payment failed. The seat bills are still due.';
      if (status == 'successful') {
        for (final c in _selected.values) {
          c.dispose();
        }
        _selected.clear();
      }
    });
    _load();
  }

  Future<void> _check() async {
    final id = _s(_payment?['id']);
    if (id.isEmpty || !mounted) return;
    try {
      final result = await _api.checkPayment(_token, _key, id);
      if (!mounted) return;
      setState(() => _payment = result);
      _afterPayment(result);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '${_message(e)} The payment is still being checked; do not send it again.');
      _poll = Timer(const Duration(seconds: 5), _check);
    }
  }

  @override
  Widget build(BuildContext context) {
    final code = _s(_code?['code']);
    final canPay = !_busy && !_processing && _total > 0 && _amountsValid && _phone.text.trim().isNotEmpty;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        Row(children: [
          Expanded(child: Text('Table ${widget.seat.table} · Seat ${widget.seat.seat}', style: kText(16, weight: FontWeight.w900))),
          TextButton(onPressed: _busy || _processing ? null : widget.onLeave, child: const Text('Change seat')),
        ]),
        const SizedBox(height: 4),
        FilledButton.icon(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => TableMenuScreen(token: widget.seat.token, sessionKey: widget.seat.key))),
          icon: const Icon(Icons.restaurant_menu, size: 18),
          label: const Text('Order from the menu'),
        ),
        if (_info != null) ...[const SizedBox(height: 8), Notice(_info!, tone: NoticeTone.success)],
        if (_error != null) ...[const SizedBox(height: 8), Notice(_error!)],
        if (_processing) ...[const SizedBox(height: 8), const Notice('Payment pending: approve the prompt on your phone. Do not send another payment.', tone: NoticeTone.warning)],
        const SizedBox(height: 12),
        Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Pay for Others', style: kText(15, weight: FontWeight.w900)),
            const SizedBox(height: 4),
            Text('You see only your seat and the seats that gave you their code.', style: kText(12, color: K.stone500)),
            const SizedBox(height: 12),
            Text('Let someone pay your bill', style: kText(13, weight: FontWeight.w800)),
            const SizedBox(height: 6),
            if (code.isEmpty)
              OutlinedButton(onPressed: _busy ? null : _createCode, child: const Text('Create a code'))
            else ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: const Color(0xFFFFFBEB), borderRadius: BorderRadius.circular(12)),
                child: SelectableText(code, style: kText(15, weight: FontWeight.w800, color: const Color(0xFF78350F))),
              ),
              Wrap(children: [
                TextButton.icon(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: code));
                    if (context.mounted) showMarketSnack(context, 'Code copied. Share it with the person paying.');
                  },
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  label: const Text('Copy code'),
                ),
                TextButton(onPressed: _busy ? null : _revokeCode, child: const Text('Take permission back')),
              ]),
            ],
            const SizedBox(height: 12),
            Text('Pay for someone else', style: kText(13, weight: FontWeight.w800)),
            const SizedBox(height: 6),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _joinCode,
                  maxLength: 80,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(labelText: trn('Code from their seat'), counterText: ''),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(onPressed: _busy || _joinCode.text.replaceAll(RegExp(r'\s'), '').length < 24 ? null : _useCode, child: const Text('Use code')),
            ]),
          ]),
        ),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(child: Text('Choose who you pay for', style: kText(15, weight: FontWeight.w900))),
          IconButton(tooltip: trn('Refresh'), onPressed: _load, icon: const Icon(Icons.refresh_rounded)),
        ]),
        if (_loading)
          const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
        else if (_seats.isEmpty)
          Text('No seat has a bill to pay yet.', style: kText(13, color: K.stone500))
        else
          for (final seat in _seats) _seatRow(seat),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(child: Text('Total', style: kText(15, weight: FontWeight.w900))),
          Text(formatRwf(_total), style: kText(15, weight: FontWeight.w900)),
        ]),
        const SizedBox(height: 12),
        TextField(
          controller: _phone,
          keyboardType: TextInputType.phone,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: trn('Mobile money number'), hintText: '078 123 4567'),
        ),
        const SizedBox(height: 6),
        Text('You get a payment prompt on this number. The seats are paid once the payment is confirmed.', style: kText(11, color: K.stone500)),
        const SizedBox(height: 12),
        FilledButton(onPressed: canPay ? _pay : null, child: Text(_busy ? 'Sending…' : 'Pay ${formatRwf(_total)}')),
      ]),
    );
  }

  Widget _seatRow(Json seat) {
    final id = _s(seat['customer_session_id']);
    final amount = _selected[id];
    final payable = seat['payable'] == true;
    final you = seat['is_you'] == true;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Panel(
        padding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: amount != null,
            onChanged: !payable || _busy || _processing ? null : (_) => _toggle(seat),
            title: Text('Seat ${_i(seat['seat_number'])}${you ? ' · You' : ''}', style: kText(14, weight: FontWeight.w800)),
            subtitle: Text(_statusText[_s(seat['payment_status'])] ?? _s(seat['payment_status']), style: kText(12, color: K.stone500)),
            secondary: Text(formatRwf(_i(seat['balance_rwf'])), style: kText(14, weight: FontWeight.w900)),
          ),
          if (amount != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(48, 0, 0, 8),
              child: TextField(
                controller: amount,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(labelText: trn('Amount to pay (RWF)'), isDense: true),
              ),
            ),
        ]),
      ),
    );
  }
}
