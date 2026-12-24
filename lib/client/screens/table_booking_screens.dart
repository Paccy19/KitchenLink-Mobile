import 'dart:convert';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:provider/provider.dart';

import '../../api/api_client.dart';
import '../../i18n/kl_text.dart';
import '../../i18n/language.dart';
import '../client_theme.dart';
import '../customer_session.dart';
import '../market_models.dart' show rwf;
import '../market_nav.dart';
import '../widgets/market_ui.dart';

/// Booking a table from a kitchen's page: the website's `bookingApi.js`,
/// `BookTable.jsx` and `BookingPage.jsx`. Guests need no account. The private
/// booking token (the website's `/booking/:token` link) is kept on the phone,
/// so "My table bookings" can show and cancel each booking later; it travels
/// in the `X-Booking-Token` header, never in the URL.
class BookingApi {
  BookingApi(this.client);
  final ApiClient client;

  Future<Map<String, dynamic>> _json(String path, {String method = 'GET', Object? body, Map<String, String> headers = const {}}) async {
    final data = await client.request(path, method: method, body: body, headers: headers);
    return data is Map ? data.cast<String, dynamic>() : <String, dynamic>{};
  }

  /// GET /bookings/kitchens/:id/slots?date&party_size: free times and the kitchen's rules.
  Future<Map<String, dynamic>> slots(String vendorId, String date, int party) =>
      _json('/bookings/kitchens/${ApiClient.id(vendorId)}/slots${ApiClient.qs({'date': date, 'party_size': party})}');

  /// POST /bookings/kitchens/:id: { name, phone, party_size, starts_at, special_requests }. Returns the booking with its `token`.
  Future<Map<String, dynamic>> create(String vendorId, Map<String, dynamic> body) => _json('/bookings/kitchens/${ApiClient.id(vendorId)}', method: 'POST', body: body);

  /// GET /bookings/manage: the booking behind a private token.
  Future<Map<String, dynamic>> get(String token) => _json('/bookings/manage', headers: {'X-Booking-Token': token});

  /// POST /bookings/manage/cancel: the guest cancels (the kitchen's deposit policy applies).
  Future<Map<String, dynamic>> cancel(String token) => _json('/bookings/manage/cancel', method: 'POST', body: <String, dynamic>{}, headers: {'X-Booking-Token': token});
}

BookingApi _api(BuildContext context) => BookingApi(context.read<CustomerSession>().client);

/// The booking tokens kept on this phone, newest first.
class BookingStore {
  static const _key = 'kl_table_bookings';
  static const _storage = FlutterSecureStorage();

  static Future<List<String>> read() async {
    try {
      final raw = await _storage.read(key: _key);
      final list = raw == null ? null : jsonDecode(raw);
      return list is List ? list.map((e) => '$e').where((e) => e.isNotEmpty).toList() : <String>[];
    } catch (_) {
      return <String>[];
    }
  }

  static Future<void> add(String token) async {
    final list = await read();
    list
      ..remove(token)
      ..insert(0, token);
    await _storage.write(key: _key, value: jsonEncode(list.take(30).toList()));
  }

  static Future<void> remove(String token) async {
    final list = await read()
      ..remove(token);
    await _storage.write(key: _key, value: jsonEncode(list));
  }
}

String _two(int n) => n.toString().padLeft(2, '0');
DateTime _kigali(DateTime at) => at.toUtc().add(const Duration(hours: 2));
String _kigaliDay([int offset = 0]) {
  final d = _kigali(DateTime.now()).add(Duration(days: offset));
  return '${d.year}-${_two(d.month)}-${_two(d.day)}';
}

String _time(Object? iso) {
  final d = DateTime.tryParse('$iso');
  if (d == null) return '';
  final k = _kigali(d);
  return '${_two(k.hour)}:${_two(k.minute)}';
}

const _days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

String _when(Object? iso) {
  final d = DateTime.tryParse('$iso');
  if (d == null) return '';
  final k = _kigali(d);
  return '${tr(_days[k.weekday - 1])} ${k.day} ${tr(_months[k.month - 1])}, ${_two(k.hour)}:${_two(k.minute)}';
}

String _dayLabel(String iso, int i) {
  if (i == 0) return tr('Today');
  if (i == 1) return tr('Tomorrow');
  final d = DateTime.parse('${iso}T12:00:00Z');
  return '${tr(_days[d.weekday - 1]).substring(0, 3)} ${d.day}';
}

/// Does this kitchen take table bookings online? (The website offers "Book a table" only when the slots answer.)
Future<bool> kitchenTakesBookings(BuildContext context, String vendorId) async {
  try {
    await _api(context).slots(vendorId, _kigaliDay(), 2);
    return true;
  } catch (_) {
    return false;
  }
}

/// "Book a table" (the website's BookTable): guests, day, a free time (the
/// kitchen's real free tables), name and phone. Opens the booking when done.
Future<void> showBookTable(BuildContext context, {required String vendorId, required String kitchenName}) async {
  final token = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: K.page,
    builder: (_) => _BookTableSheet(vendorId: vendorId, kitchenName: kitchenName),
  );
  if (token != null && context.mounted) {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => TableBookingScreen(token: token)));
  }
}

class _BookTableSheet extends StatefulWidget {
  const _BookTableSheet({required this.vendorId, required this.kitchenName});
  final String vendorId;
  final String kitchenName;

  @override
  State<_BookTableSheet> createState() => _BookTableSheetState();
}

class _BookTableSheetState extends State<_BookTableSheet> {
  int party = 2;
  String day = _kigaliDay();
  Map<String, dynamic>? slots;
  String slot = '';
  late final name = TextEditingController(text: context.read<CustomerSession>().name);
  late final phone = TextEditingController(text: context.read<CustomerSession>().phone);
  final requests = TextEditingController();
  String? error;
  bool busy = false;
  int _ask = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    name.dispose();
    phone.dispose();
    requests.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final ask = ++_ask;
    setState(() {
      slots = null;
      slot = '';
    });
    try {
      final data = await _api(context).slots(widget.vendorId, day, party);
      if (mounted && ask == _ask) {
        setState(() {
          slots = data;
          error = null;
        });
      }
    } catch (e) {
      if (mounted && ask == _ask) {
        setState(() {
          slots = {'slots': <dynamic>[]};
          error = e is ApiException ? e.message : '$e';
        });
      }
    }
  }

  Future<void> _book() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final booked = await _api(context).create(widget.vendorId, {
        'name': name.text.trim(),
        'phone': phone.text.trim(),
        'special_requests': requests.text.trim(),
        'party_size': party,
        'starts_at': slot,
      });
      final token = '${booked['token'] ?? ''}';
      if (token.isNotEmpty) await BookingStore.add(token);
      if (mounted) Navigator.pop(context, token.isEmpty ? null : token);
    } catch (e) {
      if (mounted) setState(() => error = e is ApiException ? e.message : '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rules = slots?['rules'] is Map ? (slots!['rules'] as Map).cast<String, dynamic>() : const <String, dynamic>{};
    final max = (rules['max_party'] as num?)?.toInt() ?? 12;
    final list = slots?['slots'] is List ? (slots!['slots'] as List).whereType<Map>().toList() : const <Map>[];
    final deposit = (rules['deposit_rwf'] as num?) ?? 0;
    final ready = slot.isNotEmpty && !busy && name.text.trim().length >= 2 && phone.text.trim().length >= 9;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(context).bottom + 20),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text('RESERVE', style: kText(11, weight: FontWeight.w800, color: K.brown500, spacing: 2.5)),
          Text('${tr('A table at')} ${widget.kitchenName}', style: kText(24, weight: w900)),
          const SizedBox(height: 14),
          Panel(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Row(children: [
              Expanded(child: Text('Guests', style: kText(14, weight: FontWeight.w800))),
              IconButton(tooltip: trn('Fewer guests'), onPressed: party <= 1 ? null : () {
                setState(() => party--);
                _load();
              }, icon: const Icon(Icons.remove_circle_outline)),
              SizedBox(width: 28, child: Text('$party', textAlign: TextAlign.center, style: kText(18, weight: w900))),
              IconButton(tooltip: trn('More guests'), onPressed: party >= max ? null : () {
                setState(() => party++);
                _load();
              }, icon: const Icon(Icons.add_circle)),
            ]),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 42,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (var i = 0; i < 7; i++)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(_dayLabel(_kigaliDay(i), i)),
                    selected: day == _kigaliDay(i),
                    onSelected: (_) {
                      setState(() => day = _kigaliDay(i));
                      _load();
                    },
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 12),
          if (slots == null)
            const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()))
          else if (slots!['open'] == false)
            Padding(padding: const EdgeInsets.all(20), child: Text('Closed that day.', textAlign: TextAlign.center, style: kText(13, color: K.stone500)))
          else if (!list.any((s) => s['available'] == true))
            Padding(padding: const EdgeInsets.all(20), child: Text('${tr('No table free for')} $party ${tr('that day. Try another day.')}', textAlign: TextAlign.center, style: kText(13, color: K.stone500)))
          else
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final s in list)
                ChoiceChip(
                  label: Text(_time(s['starts_at']), style: s['available'] == true ? null : const TextStyle(decoration: TextDecoration.lineThrough)),
                  selected: slot == '${s['starts_at']}',
                  onSelected: s['available'] == true ? (_) => setState(() => slot = '${s['starts_at']}') : null,
                ),
            ]),
          if (slot.isNotEmpty) ...[
            const SizedBox(height: 14),
            TextField(controller: name, maxLength: 80, onChanged: (_) => setState(() {}), decoration: InputDecoration(labelText: trn('Your name'), counterText: '')),
            const SizedBox(height: 10),
            TextField(controller: phone, maxLength: 20, keyboardType: TextInputType.phone, onChanged: (_) => setState(() {}), decoration: InputDecoration(labelText: trn('Phone number'), counterText: '')),
            const SizedBox(height: 10),
            TextField(controller: requests, maxLength: 300, decoration: InputDecoration(labelText: trn('Anything we should know? (optional)'), counterText: '')),
            if (deposit > 0) ...[
              const SizedBox(height: 8),
              Text('${tr('A deposit of')} ${rwf(deposit)} ${tr('is asked, taken off your bill. Cancel at least')} ${rules['refund_deposit_hours']} ${tr('hours before to get it back.')}', style: kText(12, color: K.stone600)),
            ],
            if (rules['requires_confirmation'] == true) ...[
              const SizedBox(height: 6),
              Text('The kitchen confirms your booking; you can follow it on the next page.', style: kText(12, color: K.stone500)),
            ],
          ],
          if (error != null) ...[const SizedBox(height: 10), Notice(error!)],
          const SizedBox(height: 16),
          FilledButton(onPressed: ready ? _book : null, child: Text(busy ? 'Booking…' : 'Book the table')),
        ]),
      ),
    );
  }
}

const _status = {
  'pending': ('Waiting for the kitchen to confirm', NoticeTone.warning),
  'confirmed': ('Confirmed', NoticeTone.success),
  'arrived': ('You have arrived', NoticeTone.success),
  'seated': ('Enjoy your meal', NoticeTone.success),
  'completed': ('Thank you for coming', NoticeTone.info),
  'cancelled': ('Cancelled', NoticeTone.error),
  'rejected': ('The kitchen could not take this booking', NoticeTone.error),
  'no_show': ('Missed', NoticeTone.info),
};

/// A guest's own booking (the website's BookingPage): status, time, guests,
/// deposit, "View the menu" and "Cancel booking".
class TableBookingScreen extends StatefulWidget {
  const TableBookingScreen({super.key, required this.token});
  final String token;

  @override
  State<TableBookingScreen> createState() => _TableBookingScreenState();
}

class _TableBookingScreenState extends State<TableBookingScreen> {
  Map<String, dynamic>? booking;
  String? error;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final b = await _api(context).get(widget.token);
      if (mounted) setState(() => booking = b);
    } catch (e) {
      if (mounted) setState(() => error = e is ApiException ? e.message : '$e');
    }
  }

  Future<void> _cancel() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: K.surface,
        title: Text('Cancel this booking?', style: kText(17, weight: w900)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Keep it')),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: K.red500), onPressed: () => Navigator.pop(d, true), child: const Text('Cancel booking')),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    setState(() => busy = true);
    try {
      final b = await _api(context).cancel(widget.token);
      if (mounted) setState(() => booking = b);
    } catch (e) {
      if (mounted) setState(() => error = e is ApiException ? e.message : '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = booking;
    final kitchen = b?['kitchen'] is Map ? (b!['kitchen'] as Map).cast<String, dynamic>() : const <String, dynamic>{};
    final deposit = b?['deposit'] is Map ? (b!['deposit'] as Map).cast<String, dynamic>() : const <String, dynamic>{};
    final required = (deposit['required_rwf'] as num?) ?? 0;
    final preorder = b?['preorder_items'] is List ? (b!['preorder_items'] as List).whereType<Map>().toList() : const <Map>[];
    final status = _status['${b?['status']}'];
    final party = (b?['party_size'] as num?)?.toInt() ?? 0;
    Widget line(IconData icon, String text) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(children: [Icon(icon, size: 20, color: K.brown500), const SizedBox(width: 12), Expanded(child: Text(text, style: kText(14)))]),
        );
    return MarketPage(
      title: 'Your table',
      subtitle: '${kitchen['name'] ?? ''}'.isEmpty ? null : '${kitchen['name']}',
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.all(20), children: [
          if (error != null) ...[Notice(error!), const SizedBox(height: 12)],
          if (b == null && error == null) const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
          if (b != null)
            Panel(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Notice(status?.$1 ?? '${b['status']}', tone: status?.$2 ?? NoticeTone.info),
                const SizedBox(height: 12),
                line(Icons.event_available_outlined, _when(b['starts_at'])),
                line(Icons.people_outline, '$party ${party == 1 ? tr('guest') : tr('guests')}'),
                line(Icons.schedule, '${tr('About')} ${b['duration_minutes']} ${tr('minutes')}'),
                if ('${kitchen['address'] ?? ''}'.isNotEmpty) line(Icons.location_on_outlined, '${kitchen['address']}'),
                if (preorder.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Notice('${tr('Ordered ahead')}: ${preorder.map((i) => '${i['quantity']}× ${i['name']}').join(', ')}. ${tr('Prepared when you are seated.')}', tone: NoticeTone.brand),
                ],
                if (required > 0) ...[
                  const SizedBox(height: 8),
                  Text(
                    '${tr('Deposit')}: ${rwf(required)} ${deposit['status'] == 'paid' ? tr('(paid, taken off your bill)') : deposit['status'] == 'required' ? tr('(to pay at the kitchen)') : '(${deposit['status']})'}. ${tr('Cancel at least')} ${b['refund_deposit_hours']} ${tr('hours before to get it back.')}',
                    style: kText(13, color: K.stone600),
                  ),
                ],
                if ('${b['special_requests'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text('“${b['special_requests']}”', style: kText(13, color: K.stone600))),
                const SizedBox(height: 16),
                Row(children: [
                  if ('${kitchen['id'] ?? ''}'.isNotEmpty) Expanded(child: OutlinedButton(onPressed: () => MarketNav.kitchen(context, '${kitchen['id']}'), child: const Text('View the menu'))),
                  if (b['can_cancel'] == true) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(foregroundColor: K.red500),
                        onPressed: busy ? null : _cancel,
                        icon: const Icon(Icons.cancel_outlined, size: 18),
                        label: const Text('Cancel booking'),
                      ),
                    ),
                  ],
                ]),
              ]),
            ),
        ]),
      ),
    );
  }
}

/// The table bookings made on this phone (their private tokens are kept here).
class MyTableBookingsScreen extends StatefulWidget {
  const MyTableBookingsScreen({super.key});

  @override
  State<MyTableBookingsScreen> createState() => _MyTableBookingsScreenState();
}

class _MyTableBookingsScreenState extends State<MyTableBookingsScreen> {
  List<(String, Map<String, dynamic>)>? rows;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final api = _api(context);
    final tokens = await BookingStore.read();
    final found = <(String, Map<String, dynamic>)>[];
    for (final t in tokens) {
      try {
        found.add((t, await api.get(t)));
      } on ApiException catch (e) {
        // A booking the server no longer knows is forgotten; a network error keeps it.
        if (e.code == 'RESERVATION_NOT_FOUND') await BookingStore.remove(t);
      } catch (_) {}
    }
    if (mounted) setState(() => rows = found);
  }

  @override
  Widget build(BuildContext context) => MarketPage(
        title: 'My table bookings',
        body: RefreshIndicator(
          onRefresh: _load,
          child: ListView(padding: const EdgeInsets.all(20), children: [
            if (rows == null) const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
            if (rows != null && rows!.isEmpty)
              Padding(
                padding: const EdgeInsets.all(30),
                child: Text('No table bookings on this phone yet. Book one from a restaurant’s page.', textAlign: TextAlign.center, style: kText(13, color: K.stone500)),
              ),
            for (final (token, b) in rows ?? const <(String, Map<String, dynamic>)>[])
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Panel(
                  padding: EdgeInsets.zero,
                  child: ListTile(
                    leading: CircleAvatar(backgroundColor: K.stone100, child: Icon(Icons.event_seat_outlined, color: K.brown700)),
                    title: Text('${(b['kitchen'] as Map?)?['name'] ?? ''}', style: kText(14.5, weight: w900)),
                    subtitle: Text('${_when(b['starts_at'])} · ${b['party_size']} · ${tr(_status['${b['status']}']?.$1 ?? '${b['status']}')}', style: kText(12, color: K.stone500)),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () async {
                      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => TableBookingScreen(token: token)));
                      _load();
                    },
                  ),
                ),
              ),
          ]),
        ),
      );
}
