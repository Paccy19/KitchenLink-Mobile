import '../../i18n/language.dart';
import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import '../../i18n/kl_text.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../api/api_client.dart';
import '../../ui/maps.dart';
import '../client_theme.dart';
import '../customer_api.dart';
import '../customer_session.dart';
import '../gps.dart';
import '../location.dart';
import '../market_nav.dart';
import '../taxi_api.dart';
import '../widgets/cards.dart' show Pill;
import '../widgets/market_ui.dart';
import 'service_screens.dart' show ServiceSwitcher;

/// TAXI on the phone: the website's TaxiPage, TaxiBookingsPage,
/// TaxiBookingPage, TaxiDrivePage, TaxiJourneyFormPage,
/// TaxiDriverJourneyPage and TaxiEarningsPage. Until the service opens it
/// says so; then "Find a ride", "My rides" and "Drive". The server decides
/// prices, matches and which actions are allowed (`allowed_actions`).

String _s(Object? v, [String fallback = '']) => v == null || '$v'.isEmpty ? fallback : '$v';
num _n(Object? v) => v is num ? v : num.tryParse('$v') ?? 0;
int _i(Object? v) => _n(v).round();
Json _map(Object? v) => v is Map ? v.cast<String, dynamic>() : <String, dynamic>{};
List<Json> _list(Object? v) => v is List ? v.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList() : const [];
String _rwf(Object? n) => 'RWF ${_i(n).toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',')}';
String _meters(Object? m) => _n(m) < 1000 ? '${_n(m).round()} m' : '${(_n(m) / 1000).toStringAsFixed(1)} km';
String _duration(Object? seconds) {
  final minutes = (_n(seconds) / 60).round();
  return minutes < 60 ? '$minutes min' : '${minutes ~/ 60} h ${minutes % 60} min';
}

const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String _two(int n) => n.toString().padLeft(2, '0');
String _clock(DateTime d) => '${_two(d.hour)}:${_two(d.minute)}';
String _time(Object? iso) {
  final d = DateTime.tryParse(_s(iso))?.toLocal();
  return d == null ? '' : '${_days[d.weekday - 1]} ${d.day} ${_months[d.month - 1]}, ${_clock(d)}';
}

String _message(Object e) => e is ApiException ? e.message : '$e';

Future<void> _run(BuildContext context, Future<Object?> Function() action, {String? done, VoidCallback? then}) async {
  try {
    final result = await action();
    if (!context.mounted) return;
    final paymentError = result is Map ? result['payment_error'] : null;
    if (paymentError != null) {
      showMarketSnack(context, '$paymentError');
    } else if (done != null) {
      showMarketSnack(context, done);
    }
    then?.call();
  } catch (e) {
    if (context.mounted) showMarketSnack(context, _message(e));
  }
}

/// A one-line answer (a reason, a code). Null when dismissed.
Future<String?> _ask(BuildContext context, String title, {String hint = '', bool number = false}) {
  final field = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: field,
        autofocus: true,
        keyboardType: number ? TextInputType.number : TextInputType.text,
        decoration: InputDecoration(hintText: trn(hint)),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Back')),
        FilledButton(onPressed: () => Navigator.pop(dialogContext, field.text.trim()), child: const Text('OK')),
      ],
    ),
  );
}

Future<bool> _sure(BuildContext context, String message) async =>
    await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Back')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Yes')),
        ],
      ),
    ) ==
    true;

// ---------------------------------------------------------------- the service

/// TAXI: "Coming soon" until the service opens, then Find a ride / My rides / Drive.
class TaxiScreen extends StatefulWidget {
  const TaxiScreen({super.key, this.initialTab = 'find'});
  final String initialTab;

  @override
  State<TaxiScreen> createState() => _TaxiScreenState();
}

class _TaxiScreenState extends State<TaxiScreen> {
  bool? _open;
  late String _tab = widget.initialTab;

  @override
  void initState() {
    super.initState();
    context.read<CustomerApi>().services().then((list) {
      final taxi = list.where((s) => s['code'] == 'taxi').firstOrNull;
      if (mounted) setState(() => _open = taxi?['available'] == true);
    }).catchError((_) {
      if (mounted) setState(() => _open = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_open == null) {
      return Scaffold(backgroundColor: K.page, appBar: AppBar(title: const Text('Taxi')), body: const Center(child: CircularProgressIndicator()));
    }
    if (_open == false) return const _ComingSoon();
    final signedIn = context.watch<CustomerSession>().isSignedIn;
    final body = switch (_tab) {
      'rides' => signedIn ? const _MyRides() : const _SignInFirst(message: 'Your seat requests and rides are kept in your account.'),
      'drive' => signedIn ? const _Drive() : const _SignInFirst(message: 'Driving uses your KitchenLink account.'),
      _ => const _FindRide(),
    };
    return Scaffold(
      backgroundColor: K.page,
      appBar: AppBar(title: const Text('Taxi')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Column(children: [
            const ServiceSwitcher(active: 'taxi'),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'find', label: Text('Find a ride')),
                  ButtonSegment(value: 'rides', label: Text('My rides')),
                  ButtonSegment(value: 'drive', label: Text('Drive')),
                ],
                selected: {_tab},
                showSelectedIcon: false,
                onSelectionChanged: (s) => setState(() => _tab = s.first),
              ),
            ),
          ]),
        ),
        Expanded(child: KeyedSubtree(key: ValueKey(_tab), child: body)),
      ]),
    );
  }
}

class _SignInFirst extends StatelessWidget {
  const _SignInFirst({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Sign in to continue', style: kText(16, weight: FontWeight.w800, color: K.gray900)),
            const SizedBox(height: 4),
            Text(message, textAlign: TextAlign.center, style: kText(13, color: K.stone500)),
            const SizedBox(height: 14),
            FilledButton.icon(onPressed: () => MarketNav.requireSignIn(context), icon: const Icon(Icons.login_rounded), label: const Text('Sign in')),
          ]),
        ),
      );
}

class _ComingSoon extends StatelessWidget {
  const _ComingSoon();

  static const _steps = [
    (icon: Icons.route_outlined, title: 'Drivers share their trips', text: 'People already driving from one place to another offer their free seats.'),
    (icon: Icons.place_outlined, title: 'Find a ride going your way', text: 'Enter where you are and where you are going. We match you with drivers on your route.'),
    (icon: Icons.event_seat_outlined, title: 'Request a seat', text: 'See the driver, the car, the pickup point and the price before you ask for a seat.'),
    (icon: Icons.verified_user_outlined, title: 'Verified drivers', text: 'Every driver and car is checked by KitchenLink before they can take passengers.'),
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: K.page,
        appBar: AppBar(title: const Text('Taxi')),
        body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
          const ServiceSwitcher(active: 'taxi'),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(color: const Color(0xFF1C1C1F), borderRadius: BorderRadius.circular(24)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: const Color(0xFFF28C18), borderRadius: BorderRadius.circular(99)),
                child: Text('Coming soon', style: kText(11, weight: FontWeight.w900, color: Colors.white)),
              ),
              const SizedBox(height: 10),
              Text('Share a ride going your way', style: kDisplay(26, color: Colors.white)),
              const SizedBox(height: 6),
              Text(
                'KitchenLink Taxi connects you with drivers already travelling your route. It is not open yet: we will let you know when you can book your first ride.',
                style: kText(13, color: Colors.white70),
              ),
            ]),
          ),
          const SizedBox(height: 20),
          Text('How it will work', style: kText(16, weight: FontWeight.w800, color: K.gray900)),
          const SizedBox(height: 10),
          for (final step in _steps)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Panel(
                padding: const EdgeInsets.all(14),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(step.icon, color: K.brown700),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(step.title, style: kText(14, weight: FontWeight.w800, color: K.gray900)),
                      const SizedBox(height: 2),
                      Text(step.text, style: kText(12, color: K.stone500)),
                    ]),
                  ),
                ]),
              ),
            ),
        ]),
      );
}

// ---------------------------------------------------------------- shared pieces

/// A place: type, pick a suggestion (or use my location).
class _PlaceField extends StatefulWidget {
  const _PlaceField({required this.label, required this.value, required this.onChanged, this.hint = 'Search a place', this.allowMyLocation = false});
  final String label;
  final String hint;
  final TaxiPlace? value;
  final ValueChanged<TaxiPlace?> onChanged;
  final bool allowMyLocation;

  @override
  State<_PlaceField> createState() => _PlaceFieldState();
}

class _PlaceFieldState extends State<_PlaceField> {
  late final _field = TextEditingController(text: widget.value?.address ?? '');
  List<Json> _suggestions = const [];
  Timer? _debounce;
  bool _busy = false;

  @override
  void didUpdateWidget(covariant _PlaceField old) {
    super.didUpdateWidget(old);
    if (widget.value != old.value && widget.value != null && _field.text != widget.value!.address) _field.text = widget.value!.address;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _field.dispose();
    super.dispose();
  }

  void _typed(String text) {
    if (widget.value != null) widget.onChanged(null);
    _debounce?.cancel();
    final q = text.trim();
    if (q.length < 2) {
      setState(() => _suggestions = const []);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      final loc = context.read<ClientLocation>();
      try {
        final found = await context.read<CustomerApi>().placeSuggestions(q, lat: loc.lat, lng: loc.lng);
        if (mounted && _field.text.trim() == q) setState(() => _suggestions = found);
      } catch (_) {}
    });
  }

  Future<void> _pick(Json s) async {
    final address = [_s(s['name']), _s(s['secondary'])].where((x) => x.isNotEmpty).join(', ');
    setState(() {
      _suggestions = const [];
      _field.text = address;
    });
    FocusScope.of(context).unfocus();
    var lat = s['lat'] is num ? (s['lat'] as num).toDouble() : null;
    var lng = s['lng'] is num ? (s['lng'] as num).toDouble() : null;
    if (lat == null || lng == null) {
      setState(() => _busy = true);
      try {
        final place = await context.read<CustomerApi>().placeDetails(_s(s['id']));
        lat = (place['lat'] as num?)?.toDouble();
        lng = (place['lng'] as num?)?.toDouble();
      } catch (_) {}
      if (mounted) setState(() => _busy = false);
    }
    if (lat != null && lng != null) widget.onChanged(TaxiPlace(lat: lat, lng: lng, address: address));
  }

  Future<void> _mine() async {
    setState(() => _busy = true);
    final pos = await currentPosition();
    if (!mounted) return;
    setState(() => _busy = false);
    if (pos == null) {
      showMarketSnack(context, 'Your location is not available. Type the place instead.');
      return;
    }
    _field.text = 'My location';
    widget.onChanged(TaxiPlace(lat: pos.lat, lng: pos.lng, address: 'My location'));
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
          controller: _field,
          decoration: InputDecoration(
            labelText: trn(widget.label),
            hintText: trn(widget.hint),
            prefixIcon: Icon(Icons.place_outlined, color: K.brown700),
            suffixIcon: _busy
                ? const Padding(padding: EdgeInsets.all(14), child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)))
                : widget.allowMyLocation
                    ? IconButton(tooltip: trn('Use my location'), icon: const Icon(Icons.my_location_rounded), onPressed: _mine)
                    : null,
          ),
          onChanged: _typed,
        ),
        if (_suggestions.isNotEmpty)
          Card(
            margin: const EdgeInsets.only(top: 4),
            child: Column(children: [
              for (final s in _suggestions.take(6))
                ListTile(
                  dense: true,
                  title: Text(_s(s['name']), style: kText(13, weight: FontWeight.w800)),
                  subtitle: _s(s['secondary']).isEmpty ? null : Text(_s(s['secondary']), style: kText(11, color: K.stone500)),
                  onTap: () => _pick(s),
                ),
            ]),
          ),
      ]);
}

/// The driver as passengers see them: photo, first name, verified, rating, car.
class _DriverBadge extends StatelessWidget {
  const _DriverBadge({required this.driver});
  final Json driver;

  @override
  Widget build(BuildContext context) {
    final car = _map(driver['vehicle']);
    final carText = [_s(car['colour']), _s(car['make']), _s(car['model'])].where((x) => x.isNotEmpty).join(' ');
    final photo = context.read<CustomerApi>().media(_s(driver['profile_photo_url']));
    return Row(children: [
      CircleAvatar(
        radius: 22,
        backgroundColor: const Color(0xFFFBEEE0),
        backgroundImage: photo == null || photo.isEmpty ? null : NetworkImage(photo),
        child: photo == null || photo.isEmpty ? Icon(Icons.directions_car_filled_outlined, color: K.brown700) : null,
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Flexible(child: Text(_s(driver['name'], 'Driver'), style: kText(14, weight: FontWeight.w800, color: K.gray900), overflow: TextOverflow.ellipsis)),
            if (driver['verified'] != false) ...[const SizedBox(width: 4), const Icon(Icons.verified_rounded, size: 16, color: Color(0xFF15803D))],
            if (driver['rating'] != null) ...[const SizedBox(width: 6), const Icon(Icons.star_rounded, size: 15, color: Colors.amber), Text('${driver['rating']}', style: kText(12, weight: FontWeight.w700))],
          ]),
          if (carText.isNotEmpty) Text(carText, style: kText(12, color: K.stone500)),
        ]),
      ),
    ]);
  }
}

Widget _row(String label, String value, {bool strong = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: kText(13, weight: strong ? FontWeight.w800 : FontWeight.w500, color: strong ? K.gray900 : K.stone500)),
        const SizedBox(width: 12),
        Expanded(child: Text(value, textAlign: TextAlign.right, style: kText(13, weight: strong ? FontWeight.w900 : FontWeight.w700, color: K.gray900))),
      ]),
    );

// ---------------------------------------------------------------- find a ride

class _FindRide extends StatefulWidget {
  const _FindRide();

  @override
  State<_FindRide> createState() => _FindRideState();
}

class _FindRideState extends State<_FindRide> {
  TaxiPlace? _from;
  TaxiPlace? _to;
  DateTime _when = DateTime.now();
  int _seats = 1;
  int _flex = 60;
  bool _searching = false;
  List<Json>? _results;
  String? _error;
  int _selected = 0;

  Future<void> _pickWhen() async {
    final now = DateTime.now();
    final day = await showDatePicker(context: context, firstDate: DateTime(now.year, now.month, now.day), lastDate: now.add(const Duration(days: 60)), initialDate: _when);
    if (day == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_when));
    if (time == null) return;
    setState(() => _when = DateTime(day.year, day.month, day.day, time.hour, time.minute));
  }

  Future<void> _search() async {
    if (_from == null || _to == null) return;
    setState(() {
      _searching = true;
      _error = null;
      _selected = 0;
    });
    try {
      final res = await context.read<TaxiApi>().search(from: _from!, to: _to!, at: _when, seats: _seats, timeFlexMinutes: _flex);
      if (mounted) setState(() => _results = _list(res['results']));
    } catch (e) {
      if (mounted) setState(() => _error = _message(e));
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final results = _results ?? const <Json>[];
    final active = results.isEmpty ? null : results[_selected.clamp(0, results.length - 1)];
    final j = active == null ? null : _map(active['journey']);
    final suggested = active == null ? null : _map(active['suggested_pickup']);
    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
      Text('Find a ride', style: kDisplay(26)),
      Text('Drivers already going your way share their free seats. Pick where from, where to and when.', style: kText(13, color: K.stone500)),
      const SizedBox(height: 12),
      Panel(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _PlaceField(label: 'From', hint: 'Where are you?', value: _from, allowMyLocation: true, onChanged: (v) => setState(() => _from = v)),
          const SizedBox(height: 10),
          _PlaceField(label: 'To', hint: 'Where are you going?', value: _to, onChanged: (v) => setState(() => _to = v)),
          const SizedBox(height: 10),
          OutlinedButton.icon(onPressed: _pickWhen, icon: const Icon(Icons.schedule_rounded), label: Text('Leaving ${_time(_when.toIso8601String())}')),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: DropdownButtonFormField<int>(
                initialValue: _seats,
                decoration: InputDecoration(labelText: trn('Seats')),
                items: [for (var n = 1; n <= 4; n++) DropdownMenuItem(value: n, child: Text('$n'))],
                onChanged: (v) => setState(() => _seats = v ?? 1),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: DropdownButtonFormField<int>(
                initialValue: _flex,
                decoration: InputDecoration(labelText: trn('Give or take')),
                items: const [
                  DropdownMenuItem(value: 30, child: Text('30 min')),
                  DropdownMenuItem(value: 60, child: Text('1 hour')),
                  DropdownMenuItem(value: 120, child: Text('2 hours')),
                  DropdownMenuItem(value: 240, child: Text('4 hours')),
                ],
                onChanged: (v) => setState(() => _flex = v ?? 60),
              ),
            ),
          ]),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _from == null || _to == null || _searching ? null : _search,
            icon: const Icon(Icons.search_rounded),
            label: Text(_searching ? 'Searching…' : 'Find rides'),
          ),
        ]),
      ),
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Notice(_error!, tone: NoticeTone.warning)),
      if (_results != null && _error == null) ...[
        const SizedBox(height: 16),
        if (results.isEmpty)
          Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('No driver is going your way yet', style: kText(15, weight: FontWeight.w800, color: K.gray900)),
              const SizedBox(height: 4),
              Text('Post a ride request: drivers on your route are told and can offer you a seat.', style: kText(13, color: K.stone500)),
              const SizedBox(height: 10),
              FilledButton(onPressed: _postRequest, child: const Text('Post a ride request')),
            ]),
          )
        else ...[
          if (j != null)
            TaxiRouteMap(
              route: j['route'] is List ? j['route'] as List : null,
              points: [
                if (_from != null) (lat: _from!.lat, lng: _from!.lng, emoji: 'A', color: const Color(0xFF2B1206)),
                if (_to != null) (lat: _to!.lat, lng: _to!.lng, emoji: 'B', color: const Color(0xFFB5652B)),
                if (suggested != null && suggested['latitude'] is num)
                  (lat: _n(suggested['latitude']).toDouble(), lng: _n(suggested['longitude']).toDouble(), emoji: '●', color: const Color(0xFF15803D)),
              ],
            ),
          const SizedBox(height: 12),
          Text('${results.length} ${results.length == 1 ? 'ride' : 'rides'} on your route', style: kText(13, weight: FontWeight.w800, color: K.stone500)),
          const SizedBox(height: 8),
          for (final (i, r) in results.indexed) _ResultCard(result: r, seats: _seats, selected: i == _selected, onSelect: () => setState(() => _selected = i), onBook: () => _request(r)),
          TextButton(onPressed: _postRequest, child: const Text('None of these? Post a ride request')),
        ],
      ],
    ]);
  }

  Future<void> _request(Json result) async {
    if (!await MarketNav.requireSignIn(context) || !mounted) return;
    final bookingId = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _RequestSeatSheet(result: result, seats: _seats, from: _from!, to: _to!),
    );
    if (bookingId != null && mounted) {
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TaxiBookingScreen(bookingId: bookingId)));
    }
  }

  Future<void> _postRequest() async {
    if (_from == null || _to == null) return;
    if (!await MarketNav.requireSignIn(context) || !mounted) return;
    final note = await _ask(context, 'Post a ride request', hint: 'A note for drivers (optional)');
    if (note == null || !mounted) return;
    final earliest = _when.subtract(Duration(minutes: _flex));
    await _run(
      context,
      () => context.read<TaxiApi>().createRideRequest({
        'origin': TaxiApi.place(_from!),
        'destination': TaxiApi.place(_to!),
        'earliest_at': (earliest.isBefore(DateTime.now()) ? DateTime.now() : earliest).toUtc().toIso8601String(),
        'latest_at': _when.add(Duration(minutes: _flex)).toUtc().toIso8601String(),
        'seats': _seats,
        'note': note,
      }),
      done: 'Ride request posted. Drivers going your way will be told.',
    );
  }
}

class _ResultCard extends StatelessWidget {
  const _ResultCard({required this.result, required this.seats, required this.selected, required this.onSelect, required this.onBook});
  final Json result;
  final int seats;
  final bool selected;
  final VoidCallback onSelect;
  final VoidCallback onBook;

  @override
  Widget build(BuildContext context) {
    final j = _map(result['journey']);
    final pickupAt = DateTime.tryParse(_s(result['driver_at_pickup']))?.toLocal();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        onTap: onSelect,
        borderRadius: BorderRadius.circular(20),
        child: Panel(
          padding: const EdgeInsets.all(14),
          border: selected ? K.brown700 : null,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: _DriverBadge(driver: _map(j['driver']))),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(_rwf(_n(j['contribution_rwf']) * seats), style: kText(15, weight: FontWeight.w900, color: K.brown750)),
                Text(seats > 1 ? '${_rwf(j['contribution_rwf'])} a seat' : 'per seat', style: kText(11, color: K.stone500)),
              ]),
            ]),
            const SizedBox(height: 8),
            Text('${_s(_map(j['origin'])['address'], 'Start')} → ${_s(_map(j['destination'])['address'], 'Destination')}', style: kText(12, color: K.stone600)),
            Text(
              [
                if (pickupAt != null) 'At your pickup ${_clock(pickupAt)}',
                '${_i(j['seats_available'])} ${_i(j['seats_available']) == 1 ? 'seat' : 'seats'} left',
                if (_n(result['walk_to_pickup_m']) > 0) 'Walk ${_meters(result['walk_to_pickup_m'])} to meet',
              ].join(' · '),
              style: kText(12, color: K.stone600),
            ),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: Text('Leaves ${_time(j['departure_at'])} · ${_duration(j['route_duration_s'])} trip', style: kText(11, color: K.stone400))),
              FilledButton(onPressed: onBook, child: const Text('Request a seat')),
            ]),
          ]),
        ),
      ),
    );
  }
}

class _RequestSeatSheet extends StatefulWidget {
  const _RequestSeatSheet({required this.result, required this.seats, required this.from, required this.to});
  final Json result;
  final int seats;
  final TaxiPlace from;
  final TaxiPlace to;

  @override
  State<_RequestSeatSheet> createState() => _RequestSeatSheetState();
}

class _RequestSeatSheetState extends State<_RequestSeatSheet> {
  late bool _useSuggested = _n(widget.result['walk_to_pickup_m']) > 0 && widget.result['suggested_pickup'] is Map;
  final _note = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.result;
    final j = _map(r['journey']);
    final pickup = _useSuggested ? _map(r['suggested_pickup']) : {'latitude': widget.from.lat, 'longitude': widget.from.lng, 'label': widget.from.address};
    final dropoff = _n(r['walk_from_dropoff_m']) > 0 && r['suggested_dropoff'] is Map
        ? _map(r['suggested_dropoff'])
        : {'latitude': widget.to.lat, 'longitude': widget.to.lng, 'label': widget.to.address};
    Future<void> send() async {
      setState(() => _busy = true);
      try {
        final booking = await context.read<TaxiApi>().requestSeats(_s(j['id']), seats: widget.seats, pickup: pickup, dropoff: dropoff, message: _note.text.trim());
        if (!context.mounted) return;
        showMarketSnack(context, 'Seat requested. The driver will answer soon.');
        Navigator.pop(context, _s(booking['id']));
      } catch (e) {
        if (context.mounted) showMarketSnack(context, _message(e));
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    }

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(18, 18, 18, 18 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Text('Request ${widget.seats} ${widget.seats == 1 ? 'seat' : 'seats'}', style: kText(18, weight: FontWeight.w900)),
        const SizedBox(height: 10),
        _DriverBadge(driver: _map(j['driver'])),
        const SizedBox(height: 10),
        _row('Pickup', _s(pickup['label'], 'Your point')),
        _row('Drop-off', _s(dropoff['label'], 'Your point')),
        _row('Driver at your pickup', _time(r['driver_at_pickup'])),
        const Divider(),
        _row('You contribute', _rwf(_n(j['contribution_rwf']) * widget.seats), strong: true),
        if (r['suggested_pickup'] is Map && _n(r['walk_to_pickup_m']) > 0)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _useSuggested,
            onChanged: (v) => setState(() => _useSuggested = v ?? false),
            title: Text('Meet the driver at ${_s(_map(r['suggested_pickup'])['label'])} (${_meters(r['walk_to_pickup_m'])} walk)', style: kText(13)),
          ),
        TextField(controller: _note, maxLength: 300, maxLines: 2, decoration: InputDecoration(hintText: trn('A message for the driver (optional)'))),
        Text('The amount is agreed now. Your seat is kept once the driver accepts and you confirm.', style: kText(12, color: K.stone500)),
        const SizedBox(height: 12),
        FilledButton(onPressed: _busy ? null : send, child: Text(_busy ? 'Sending…' : 'Send request')),
      ]),
    );
  }
}

// ---------------------------------------------------------------- my rides

class _MyRides extends StatefulWidget {
  const _MyRides();

  @override
  State<_MyRides> createState() => _MyRidesState();
}

class _MyRidesState extends State<_MyRides> {
  Json? _active;
  Json? _past;
  Json? _requests;
  Object? _error;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _load();
    _poll = Timer.periodic(const Duration(seconds: 15), (_) => _load());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final api = context.read<TaxiApi>();
    try {
      final results = await Future.wait([api.bookings('active'), api.bookings('past'), api.rideRequests()]);
      if (mounted) {
        setState(() {
          _active = results[0];
          _past = results[1];
          _requests = results[2];
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_active == null) {
      return Center(child: _error != null ? Notice(_message(_error!), tone: NoticeTone.warning) : const CircularProgressIndicator());
    }
    final active = _list(_active!['bookings']);
    final past = _list(_past?['bookings']);
    final open = _list(_requests?['requests']).where((r) => r['status'] == 'open').toList();
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
        const _SafetyCard(),
        const SizedBox(height: 16),
        Text('Current', style: kText(16, weight: FontWeight.w900)),
        const SizedBox(height: 8),
        if (active.isEmpty)
          Panel(child: Text('No rides yet. Find a ride going your way, or post a ride request.', style: kText(13, color: K.stone500)))
        else
          for (final b in active) _BookingRow(booking: b, onBack: _load),
        if (open.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('My ride requests', style: kText(16, weight: FontWeight.w900)),
          const SizedBox(height: 8),
          for (final r in open)
            Panel(
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${_s(_map(r['origin'])['address'], 'From')} → ${_s(_map(r['destination'])['address'], 'To')}', style: kText(13, weight: FontWeight.w800)),
                    Text('${_i(r['seats'])} ${_i(r['seats']) == 1 ? 'seat' : 'seats'} · ${_time(r['earliest_at'])} · waiting for a driver', style: kText(12, color: K.stone500)),
                  ]),
                ),
                TextButton(
                  onPressed: () => _run(context, () => context.read<TaxiApi>().cancelRideRequest(_s(r['id'])), done: 'Ride request cancelled.', then: _load),
                  child: const Text('Cancel'),
                ),
              ]),
            ),
        ],
        if (past.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('Past', style: kText(16, weight: FontWeight.w900)),
          const SizedBox(height: 8),
          for (final b in past) _BookingRow(booking: b, onBack: _load),
        ],
      ]),
    );
  }
}

class _BookingRow extends StatelessWidget {
  const _BookingRow({required this.booking, required this.onBack});
  final Json booking;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final b = booking;
    final j = _map(b['journey']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () async {
          await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TaxiBookingScreen(bookingId: _s(b['id']))));
          onBack();
        },
        child: Panel(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: j.isEmpty ? const SizedBox.shrink() : _DriverBadge(driver: _map(j['driver']))),
              Pill(_s(b['status_label']), background: const Color(0xFFFBEEE0), foreground: K.brown700),
            ]),
            const SizedBox(height: 6),
            Text('${_s(_map(b['pickup'])['label'], 'Pickup')} → ${_s(_map(b['dropoff'])['label'], 'Drop-off')}', style: kText(13, weight: FontWeight.w700)),
            if (j.isNotEmpty)
              Text('Leaves ${_time(j['departure_at'])} · ${_i(b['seats'])} ${_i(b['seats']) == 1 ? 'seat' : 'seats'} · ${_rwf(b['contribution_rwf'])}', style: kText(12, color: K.stone500)),
          ]),
        ),
      ),
    );
  }
}

/// Someone to tell in an emergency (SOS texts them your ride's link).
class _SafetyCard extends StatefulWidget {
  const _SafetyCard();

  @override
  State<_SafetyCard> createState() => _SafetyCardState();
}

class _SafetyCardState extends State<_SafetyCard> {
  Json? _contact;
  bool _editing = false;
  final _name = TextEditingController();
  final _phone = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final data = await context.read<TaxiApi>().safety();
      if (!mounted) return;
      setState(() {
        _contact = data['emergency_contact'] is Map ? _map(data['emergency_contact']) : null;
        _name.text = _s(_contact?['name']);
        _phone.text = _s(_contact?['phone']);
      });
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) => Panel(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Icon(Icons.shield_outlined, color: Color(0xFF15803D)),
            const SizedBox(width: 8),
            Expanded(child: Text('Safety', style: kText(15, weight: FontWeight.w900))),
            if (!_editing) TextButton(onPressed: () => setState(() => _editing = true), child: Text(_contact != null ? 'Change' : 'Add an emergency contact')),
          ]),
          if (!_editing)
            Text(
              _contact != null
                  ? "Emergency contact: ${_s(_contact!['name'])} (${_s(_contact!['phone'])}). SOS during a ride texts them your ride's link."
                  : 'Add someone we can text your ride to if you press SOS.',
              style: kText(12, color: K.stone500),
            )
          else ...[
            TextField(controller: _name, decoration: InputDecoration(labelText: trn('Name'))),
            const SizedBox(height: 8),
            TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(hintText: '07XXXXXXXX')),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: () => _run(
                context,
                () => context.read<TaxiApi>().updateSafety(_name.text.trim(), _phone.text.trim()),
                done: 'Emergency contact saved.',
                then: () {
                  setState(() => _editing = false);
                  _load();
                },
              ),
              child: const Text('Save'),
            ),
          ],
        ]),
      );
}

// ---------------------------------------------------------------- one booking

const _paymentLabel = {
  'paid': 'Paid by mobile money (held until the ride ends)',
  'pending': 'Approve the payment on your phone',
  'failed': 'The payment did not go through',
  'unpaid': 'Pay cash in the car',
  'partly_refunded': 'Partly refunded',
  'refunded': 'Refunded',
};

/// One seat booking for the passenger: status, the trip on the map, what they can do now.
class TaxiBookingScreen extends StatefulWidget {
  const TaxiBookingScreen({super.key, required this.bookingId});
  final String bookingId;

  @override
  State<TaxiBookingScreen> createState() => _TaxiBookingScreenState();
}

class _TaxiBookingScreenState extends State<TaxiBookingScreen> {
  Json? _b;
  Object? _error;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _load();
    _poll = Timer.periodic(const Duration(seconds: 10), (_) => _load());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final b = await context.read<TaxiApi>().booking(widget.bookingId);
      if (mounted) setState(() => _b = b['booking'] is Map ? _map(b['booking']) : b);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  TaxiApi get _api => context.read<TaxiApi>();

  Future<void> _pay(bool confirming) async {
    final b = _b!;
    final choice = await showModalBottomSheet<(String, String)>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _PaymentSheet(amount: _i(b['contribution_rwf']), title: confirming ? 'Confirm your seat' : 'Pay for your seat'),
    );
    if (choice == null || !mounted) return;
    await _run(
      context,
      () => confirming ? _api.confirm(_s(b['id']), choice.$1, choice.$2) : _api.pay(_s(b['id']), choice.$1, choice.$2),
      done: confirming ? 'Seat confirmed.' : 'Payment sent.',
      then: _load,
    );
  }

  Future<void> _cancel() async {
    final b = _b!;
    final fee = _i(b['cancellation_fee_rwf']);
    final reason = await _ask(context, fee > 0 ? 'Cancelling now costs ${_rwf(fee)} (it goes to the driver). Why are you cancelling?' : 'Why are you cancelling? (optional)');
    if (reason == null || !mounted) return;
    await _run(context, () => _api.bookingAction(_s(b['id']), 'cancel', {'reason': reason}), done: 'Seat cancelled.', then: _load);
  }

  Future<void> _dispute() async {
    final reason = await _ask(context, 'What went wrong? KitchenLink will look at it (at least 10 characters).');
    if (reason == null || reason.isEmpty || !mounted) return;
    await _run(context, () => _api.dispute(_s(_b!['id']), reason), done: 'Dispute sent.', then: _load);
  }

  Future<void> _share() async {
    try {
      final res = await _api.share(_s(_b!['id']));
      await Clipboard.setData(ClipboardData(text: _s(res['url'])));
      if (mounted) showMarketSnack(context, 'Link copied: send it to someone you trust.');
    } catch (e) {
      if (mounted) showMarketSnack(context, _message(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = _b;
    if (b == null) {
      return MarketPage(
        title: 'My ride',
        body: Center(child: _error != null ? Notice(_message(_error!), tone: NoticeTone.warning) : const CircularProgressIndicator()),
      );
    }
    final j = _map(b['journey']);
    final vehicle = j['vehicle'] is Map ? _map(j['vehicle']) : _map(_map(j['driver'])['vehicle']);
    final status = _s(b['status']);
    final live = ['accepted', 'confirmed', 'driver_arriving', 'picked_up'].contains(status);
    final actions = [for (final a in (b['allowed_actions'] is List ? b['allowed_actions'] as List : const [])) '$a'];
    bool has(String a) => actions.contains(a);
    final pickup = _map(b['pickup']);
    final dropoff = _map(b['dropoff']);
    final suggested = b['suggested_pickup'] is Map ? _map(b['suggested_pickup']) : null;
    final driverAt = b['driver_location'] is Map ? _map(b['driver_location']) : null;
    final dispute = b['dispute'] is Map ? _map(b['dispute']) : null;
    return MarketPage(
      title: _s(b['reference'], 'My ride'),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
          Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: Text(_s(b['reference']), style: kText(12, weight: FontWeight.w700, color: K.stone500))),
                Pill(_s(b['status_label']), background: const Color(0xFFFBEEE0), foreground: K.brown700),
              ]),
              if (j.isNotEmpty) ...[const SizedBox(height: 10), _DriverBadge(driver: _map(j['driver']))],
              if (_s(b['pickup_code']).isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(color: const Color(0xFF2B1206), borderRadius: BorderRadius.circular(18)),
                  child: Column(children: [
                    Text('Your pickup code: show it to the driver', style: kText(12, weight: FontWeight.w700, color: Colors.white70)),
                    const SizedBox(height: 4),
                    Text(_s(b['pickup_code']), style: kText(36, weight: FontWeight.w900, color: Colors.white).copyWith(letterSpacing: 10)),
                  ]),
                ),
              ],
              const SizedBox(height: 10),
              _row('Pickup', _s(pickup['label'], 'Your point')),
              _row('Drop-off', _s(dropoff['label'], 'Your point')),
              if (live && b['eta_pickup'] != null) _row('Driver at your pickup', _time(b['eta_pickup'])),
              if (_s(vehicle['plate_number']).isNotEmpty && ['confirmed', 'driver_arriving', 'picked_up'].contains(status))
                _row('Car', '${[_s(vehicle['colour']), _s(vehicle['make']), _s(vehicle['model'])].where((x) => x.isNotEmpty).join(' ')} · ${_s(vehicle['plate_number'])}'),
              _row('Seats', '${_i(b['seats'])}'),
              const Divider(),
              _row('You contribute', _rwf(b['contribution_rwf']), strong: true),
              if (_s(b['payment_method']).isNotEmpty) _row('Payment', _paymentLabel[_s(b['payment_status'])] ?? _s(b['payment_status'])),
              if (_i(b['fee_rwf']) > 0) _row('Fee kept', _rwf(b['fee_rwf'])),
              if (_i(b['refunded_rwf']) > 0) _row('Refund', _rwf(b['refunded_rwf'])),
              if (b['payment_status'] == 'pending')
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(onPressed: () => _run(context, () => _api.checkPayment(_s(b['id'])), then: _load), child: const Text('I approved it: check again')),
                ),
              if (suggested != null) Padding(padding: const EdgeInsets.only(top: 6), child: Notice('The driver suggests meeting at ${_s(suggested['label'])}.', tone: NoticeTone.success)),
              if (dispute != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Notice('Dispute: ${_s(dispute['reason'])}${_s(dispute['resolution']).isNotEmpty ? ' · Decision: ${_s(dispute['resolution'])}' : ' · KitchenLink is looking into it.'}', tone: NoticeTone.warning),
                ),
              if (_s(b['decline_reason']).isNotEmpty) Text("Driver's note: ${_s(b['decline_reason'])}", style: kText(12, color: K.stone500)),
              if (_s(b['cancel_reason']).isNotEmpty) Text('Reason: ${_s(b['cancel_reason'])}', style: kText(12, color: K.stone500)),
              if (_s(j['notes']).isNotEmpty) Text("Driver's notes: ${_s(j['notes'])}", style: kText(12, color: K.stone500)),
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 8, children: [
                if (has('confirm')) FilledButton(onPressed: () => _pay(true), child: const Text('Confirm my seat')),
                if (has('pay')) FilledButton(onPressed: () => _pay(false), child: const Text('Pay')),
                if (has('use_suggested_pickup'))
                  OutlinedButton(
                    onPressed: () => _run(context, () => _api.bookingAction(_s(b['id']), 'use-suggested-pickup'), done: 'Pickup point changed.', then: _load),
                    child: const Text('Use the suggested pickup'),
                  ),
                if (has('rate')) FilledButton(onPressed: () => _rate(b), child: const Text('Rate your driver')),
                if (has('decline'))
                  OutlinedButton(
                    onPressed: () => _run(context, () => _api.bookingAction(_s(b['id']), 'decline', {'reason': ''}), done: 'Offer declined.', then: _load),
                    child: const Text('Decline this offer'),
                  ),
                if (has('cancel'))
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(foregroundColor: K.red500),
                    onPressed: _cancel,
                    child: Text('Cancel my seat${_i(b['cancellation_fee_rwf']) > 0 ? ' (${_rwf(b['cancellation_fee_rwf'])} fee)' : ''}'),
                  ),
                if (has('dispute')) OutlinedButton(onPressed: _dispute, child: const Text('Something went wrong')),
              ]),
            ]),
          ),
          if (live) ...[
            const SizedBox(height: 12),
            Panel(
              padding: const EdgeInsets.all(12),
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                OutlinedButton.icon(onPressed: _share, icon: const Icon(Icons.share_outlined, size: 18), label: const Text('Share my ride')),
                OutlinedButton.icon(
                  onPressed: () => showModalBottomSheet<void>(context: context, isScrollControlled: true, useSafeArea: true, builder: (_) => _ReportSheet(bookingId: _s(b['id']))),
                  icon: const Icon(Icons.flag_outlined, size: 18),
                  label: const Text('Report'),
                ),
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
                  onPressed: () => showModalBottomSheet<void>(context: context, useSafeArea: true, builder: (_) => _SosSheet(bookingId: _s(b['id']))),
                  icon: const Icon(Icons.sos_rounded, size: 18),
                  label: const Text('SOS'),
                ),
              ]),
            ),
          ],
          const SizedBox(height: 12),
          TaxiRouteMap(
            route: j['route'] is List ? j['route'] as List : null,
            points: [
              if (pickup['latitude'] is num) (lat: _n(pickup['latitude']).toDouble(), lng: _n(pickup['longitude']).toDouble(), emoji: 'A', color: const Color(0xFF2B1206)),
              if (dropoff['latitude'] is num) (lat: _n(dropoff['latitude']).toDouble(), lng: _n(dropoff['longitude']).toDouble(), emoji: 'B', color: const Color(0xFFB5652B)),
              if (suggested != null && suggested['latitude'] is num)
                (lat: _n(suggested['latitude']).toDouble(), lng: _n(suggested['longitude']).toDouble(), emoji: '★', color: const Color(0xFF15803D)),
              if (driverAt != null && driverAt['latitude'] is num)
                (lat: _n(driverAt['latitude']).toDouble(), lng: _n(driverAt['longitude']).toDouble(), emoji: '🚗', color: const Color(0xFF1D4ED8)),
            ],
          ),
          if (b['can_message'] == true) ...[const SizedBox(height: 12), _ChatPanel(bookingId: _s(b['id']), title: 'Messages with your driver')],
          const SizedBox(height: 12),
          Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final h in _list(b['history']))
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text('${_s(h['note'], _s(h['status']))} · ${_time(h['at'])}', style: kText(12, color: K.stone600)),
                ),
            ]),
          ),
        ]),
      ),
    );
  }

  Future<void> _rate(Json b) async {
    final rating = await showModalBottomSheet<(int, String)>(context: context, isScrollControlled: true, useSafeArea: true, builder: (_) => const _RateSheet(who: 'driver'));
    if (rating == null || !mounted) return;
    await _run(context, () => _api.rate(_s(b['id']), rating.$1, rating.$2), done: 'Thank you for rating.', then: _load);
  }
}

/// Mobile money now (held until the ride ends) or cash in the car. Pops (method, phone).
class _PaymentSheet extends StatefulWidget {
  const _PaymentSheet({required this.amount, required this.title});
  final int amount;
  final String title;

  @override
  State<_PaymentSheet> createState() => _PaymentSheetState();
}

class _PaymentSheetState extends State<_PaymentSheet> {
  String _method = 'mobile_money';
  // Starts with the account's number, like food checkout; the rider can change it.
  late final _phone = TextEditingController(text: context.read<CustomerSession>().phone);

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget option(String value, IconData icon, String label, String hint) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Material(
            color: _method == value ? const Color(0xFFFAF6F2) : K.surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: _method == value ? K.brown700 : K.stone200, width: _method == value ? 2 : 1)),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => setState(() => _method = value),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(icon, color: K.brown700),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(label, style: kText(14, weight: FontWeight.w800)),
                      Text(hint, style: kText(12, color: K.stone500)),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
        );
    final ok = _method == 'cash' || _phone.text.trim().length >= 10;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(18, 18, 18, 18 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Text(widget.title, style: kText(18, weight: FontWeight.w900)),
        const SizedBox(height: 4),
        Text('You contribute ${_rwf(widget.amount)}.', style: kText(13, color: K.stone600)),
        const SizedBox(height: 12),
        option('mobile_money', Icons.smartphone_rounded, 'Mobile money now', 'KitchenLink keeps it safe and pays the driver after the ride. Refunded if the driver cancels.'),
        option('cash', Icons.payments_outlined, 'Cash in the car', 'Pay the driver when you get in.'),
        if (_method == 'mobile_money')
          TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: trn('Mobile money number'), hintText: '07XXXXXXXX'),
          ),
        const SizedBox(height: 14),
        FilledButton(
          onPressed: ok ? () => Navigator.pop(context, (_method, _phone.text.trim())) : null,
          child: Text(_method == 'cash' ? 'Confirm' : 'Confirm and pay'),
        ),
      ]),
    );
  }
}

/// Stars (1-5) and a comment, once after the ride. Pops (stars, comment).
class _RateSheet extends StatefulWidget {
  const _RateSheet({required this.who});
  final String who;

  @override
  State<_RateSheet> createState() => _RateSheetState();
}

class _RateSheetState extends State<_RateSheet> {
  int _stars = 0;
  final _comment = TextEditingController();

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(18, 18, 18, 18 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text('Rate your ${widget.who}', style: kText(18, weight: FontWeight.w900)),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var n = 1; n <= 5; n++)
              IconButton(
                tooltip: trn('$n star${n == 1 ? '' : 's'}'),
                onPressed: () => setState(() => _stars = n),
                icon: Icon(n <= _stars ? Icons.star_rounded : Icons.star_outline_rounded, size: 36, color: n <= _stars ? Colors.amber : K.stone300),
              ),
          ]),
          TextField(controller: _comment, maxLength: 500, maxLines: 3, decoration: InputDecoration(hintText: trn('Anything to add? (optional)'))),
          FilledButton(onPressed: _stars == 0 ? null : () => Navigator.pop(context, (_stars, _comment.text.trim())), child: const Text('Send')),
        ]),
      );
}

const _reportCategories = [
  ('unsafe_driving', 'Unsafe driving'),
  ('harassment', 'Harassment or rude behaviour'),
  ('wrong_vehicle', 'Not the car or person shown'),
  ('no_show', 'Did not show up'),
  ('overcharging', 'Asked for more money'),
  ('payment', 'A payment problem'),
  ('other', 'Something else'),
];

class _ReportSheet extends StatefulWidget {
  const _ReportSheet({required this.bookingId});
  final String bookingId;

  @override
  State<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<_ReportSheet> {
  String _category = 'unsafe_driving';
  final _details = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _busy = true);
    try {
      final r = await context.read<TaxiApi>().report(widget.bookingId, _category, _details.text.trim());
      if (!mounted) return;
      showMarketSnack(context, 'Report ${_s(r['reference'])} sent. KitchenLink will look into it.');
      Navigator.pop(context);
    } catch (e) {
      if (mounted) showMarketSnack(context, _message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(18, 18, 18, 18 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text('Report a problem', style: kText(18, weight: FontWeight.w900)),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            initialValue: _category,
            items: [for (final c in _reportCategories) DropdownMenuItem(value: c.$1, child: Text(c.$2))],
            onChanged: (v) => setState(() => _category = v ?? 'other'),
          ),
          const SizedBox(height: 10),
          TextField(controller: _details, maxLength: 2000, maxLines: 4, onChanged: (_) => setState(() {}), decoration: InputDecoration(hintText: trn('What happened?'))),
          FilledButton(onPressed: _busy || _details.text.trim().length < 5 ? null : _send, child: const Text('Send report')),
        ]),
      );
}

/// In danger: call 112, and tell KitchenLink (urgent) and your emergency contact.
class _SosSheet extends StatefulWidget {
  const _SosSheet({required this.bookingId});
  final String bookingId;

  @override
  State<_SosSheet> createState() => _SosSheetState();
}

class _SosSheetState extends State<_SosSheet> {
  Json? _result;
  bool _busy = false;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text('Emergency', style: kText(18, weight: FontWeight.w900)),
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626), padding: const EdgeInsets.symmetric(vertical: 16)),
            onPressed: () => launchUrl(Uri.parse('tel:112')),
            icon: const Icon(Icons.call_rounded),
            label: const Text('Call 112 (police)'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(onPressed: () => launchUrl(Uri.parse('tel:912')), child: const Text('Call 912 (ambulance)')),
          const SizedBox(height: 12),
          if (_result != null)
            Notice(
              'KitchenLink was alerted.${_result!['emergency_contact_told'] == true ? ' Your emergency contact got a text with your ride.' : ''}',
              tone: NoticeTone.success,
            )
          else
            FilledButton.icon(
              onPressed: _busy
                  ? null
                  : () async {
                      setState(() => _busy = true);
                      try {
                        final r = await context.read<TaxiApi>().sos(widget.bookingId, 'SOS pressed during the ride.');
                        if (mounted) setState(() => _result = r);
                      } catch (e) {
                        if (context.mounted) showMarketSnack(context, _message(e));
                      } finally {
                        if (mounted) setState(() => _busy = false);
                      }
                    },
              icon: const Icon(Icons.warning_amber_rounded),
              label: const Text('Alert KitchenLink and my emergency contact'),
            ),
          const SizedBox(height: 8),
          Text('Set your emergency contact in My rides → Safety.', style: kText(12, color: K.stone500)),
        ]),
      );
}

/// Messages between passenger and driver: phone numbers are hidden by KitchenLink.
class _ChatPanel extends StatefulWidget {
  const _ChatPanel({required this.bookingId, required this.title});
  final String bookingId;
  final String title;

  @override
  State<_ChatPanel> createState() => _ChatPanelState();
}

class _ChatPanelState extends State<_ChatPanel> {
  Json? _data;
  final _text = TextEditingController();
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _load();
    _poll = Timer.periodic(const Duration(seconds: 10), (_) => _load());
  }

  @override
  void dispose() {
    _poll?.cancel();
    _text.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final d = await context.read<TaxiApi>().messages(widget.bookingId);
      if (mounted) setState(() => _data = d);
    } catch (_) {}
  }

  Future<void> _send() async {
    final body = _text.text.trim();
    if (body.isEmpty) return;
    try {
      final next = await context.read<TaxiApi>().sendMessage(widget.bookingId, body);
      if (!mounted) return;
      _text.clear();
      setState(() => _data = next);
    } catch (e) {
      if (mounted) showMarketSnack(context, _message(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final messages = _list(_data?['messages']);
    return Panel(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(widget.title, style: kText(15, weight: FontWeight.w900)),
        const SizedBox(height: 8),
        if (messages.isEmpty)
          Text('No messages yet. Phone numbers are hidden: talk here.', style: kText(12, color: K.stone500))
        else
          for (final m in messages)
            Align(
              alignment: m['mine'] == true ? Alignment.centerRight : Alignment.centerLeft,
              child: Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                constraints: const BoxConstraints(maxWidth: 280),
                decoration: BoxDecoration(color: m['mine'] == true ? const Color(0xFF2B1206) : K.stone100, borderRadius: BorderRadius.circular(16)),
                child: Text(_s(m['body']), style: kText(13, color: m['mine'] == true ? Colors.white : K.gray900)),
              ),
            ),
        if (_data?['can_message'] != false)
          Row(children: [
            Expanded(child: TextField(controller: _text, maxLength: 1000, decoration: InputDecoration(hintText: trn('Write a message'), counterText: ''))),
            IconButton(tooltip: trn('Send'), onPressed: _send, icon: const Icon(Icons.send_rounded)),
          ]),
      ]),
    );
  }
}

// ---------------------------------------------------------------- drive

class _Drive extends StatefulWidget {
  const _Drive();

  @override
  State<_Drive> createState() => _DriveState();
}

class _DriveState extends State<_Drive> {
  Json? _me;
  Object? _error;
  String _scope = 'upcoming';
  Json? _journeys;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final api = context.read<TaxiApi>();
    try {
      final me = await api.driver();
      final driver = me['driver'] is Map ? _map(me['driver']) : null;
      final journeys = driver?['status'] == 'approved' ? await api.myJourneys(_scope) : null;
      if (mounted) {
        setState(() {
          _me = me;
          _journeys = journeys;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _open(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_me == null) return Center(child: _error != null ? Notice(_message(_error!), tone: NoticeTone.warning) : const CircularProgressIndicator());
    final driver = _me!['driver'] is Map ? _map(_me!['driver']) : null;
    final status = _s(driver?['status']);
    final intro = [
      Text('Drive', style: kDisplay(26)),
      Text('Going somewhere anyway? Share your free seats with passengers on your route.', style: kText(13, color: K.stone500)),
      const SizedBox(height: 12),
    ];
    if (driver == null || status == 'rejected') {
      return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
        ...intro,
        if (status == 'rejected') Notice('KitchenLink asked for changes: ${_s(driver?['rejection_reason'])}', tone: NoticeTone.warning),
        Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Become a driver', style: kText(16, weight: FontWeight.w900)),
            const SizedBox(height: 4),
            Text('Send your licence, ID and car details. KitchenLink checks them before you can take passengers.', style: kText(13, color: K.stone500)),
            const SizedBox(height: 10),
            FilledButton(onPressed: () => _open(_DriverApplicationScreen(driver: driver)), child: Text(driver == null ? 'Apply to drive' : 'Send my changes')),
          ]),
        ),
      ]);
    }
    if (status == 'pending') {
      return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
        ...intro,
        Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('KitchenLink is checking your documents', style: kText(16, weight: FontWeight.w900)),
            const SizedBox(height: 4),
            Text('We check your licence, your ID and your car before you can take passengers. You will get a notification.', style: kText(13, color: K.stone500)),
            TextButton(onPressed: () => _open(_DriverApplicationScreen(driver: driver)), child: const Text('Change my details')),
          ]),
        ),
      ]);
    }
    if (status == 'suspended') {
      return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
        ...intro,
        Notice('Your driver account is suspended. ${_s(driver['rejection_reason'], 'Contact KitchenLink support.')}', tone: NoticeTone.warning),
      ]);
    }
    final vehicle = _map(driver['vehicle']);
    final list = _list(_journeys?['journeys']);
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
        ...intro,
        Notice('Verified driver · ${_s(vehicle['make'])} ${_s(vehicle['model'])} · ${_s(vehicle['plate_number'])}', tone: NoticeTone.success),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: OutlinedButton.icon(onPressed: () => _open(const _EarningsScreen()), icon: const Icon(Icons.account_balance_wallet_outlined), label: const Text('My earnings'))),
          const SizedBox(width: 8),
          Expanded(child: FilledButton.icon(onPressed: () => _open(const _JourneyFormScreen()), icon: const Icon(Icons.add_rounded), label: const Text('Publish a journey'))),
        ]),
        const SizedBox(height: 12),
        SegmentedButton<String>(
          segments: const [ButtonSegment(value: 'upcoming', label: Text('Upcoming')), ButtonSegment(value: 'past', label: Text('Past'))],
          selected: {_scope},
          showSelectedIcon: false,
          onSelectionChanged: (s) {
            setState(() => _scope = s.first);
            _load();
          },
        ),
        const SizedBox(height: 10),
        if (list.isEmpty)
          Panel(
            child: Text(
              _scope == 'upcoming' ? 'No journeys yet. Publish a trip you are making and passengers on your route can ask for a seat.' : 'No past journeys.',
              style: kText(13, color: K.stone500),
            ),
          )
        else
          for (final j in list)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => _open(TaxiDriverJourneyScreen(journeyId: _s(j['id']))),
                child: Panel(
                  padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${_s(_map(j['origin'])['address'], 'Start')} → ${_s(_map(j['destination'])['address'], 'Destination')}', style: kText(14, weight: FontWeight.w800)),
                    Text(
                      '${_time(j['departure_at'])} · ${_i(j['seats_available'])}/${_i(j['seats_total'])} seats free · ${_rwf(j['contribution_rwf'])} a seat · ${_s(j['status'])}',
                      style: kText(12, color: K.stone500),
                    ),
                    if (_i(j['requests_waiting']) > 0 || _i(j['passengers_confirmed']) > 0)
                      Text('${_i(j['requests_waiting'])} waiting · ${_i(j['passengers_confirmed'])} confirmed', style: kText(12, weight: FontWeight.w800, color: K.brown700)),
                  ]),
                ),
              ),
            ),
      ]),
    );
  }
}

const _docs = [
  ('licence', 'Driving licence', true),
  ('national_id', 'National ID', true),
  ('vehicle_registration', 'Vehicle registration (carte jaune)', true),
  ('insurance', 'Insurance (optional)', false),
  ('profile_photo', 'Your photo (passengers see it)', false),
];

class _DriverApplicationScreen extends StatefulWidget {
  const _DriverApplicationScreen({this.driver});
  final Json? driver;

  @override
  State<_DriverApplicationScreen> createState() => _DriverApplicationScreenState();
}

class _DriverApplicationScreenState extends State<_DriverApplicationScreen> {
  late final Json _d = widget.driver ?? const {};
  late final Json _car = _map(_d['vehicle']);
  late final _name = TextEditingController(text: _s(_d['full_name']));
  late final _nationalId = TextEditingController(text: _s(_d['national_id_number']));
  late final _licence = TextEditingController(text: _s(_d['licence_number']));
  late DateTime? _expiry = DateTime.tryParse(_s(_d['licence_expiry']));
  late final _make = TextEditingController(text: _s(_car['make']));
  late final _model = TextEditingController(text: _s(_car['model']));
  late final _colour = TextEditingController(text: _s(_car['colour']));
  late final _plate = TextEditingController(text: _s(_car['plate_number']));
  late final _year = TextEditingController(text: _s(_car['year']));
  late int _seats = _i(_car['seats']) > 0 ? _i(_car['seats']) : 3;
  final Map<String, (String, Uint8List)> _files = {};
  bool _busy = false;

  bool _sent(String kind) => _list(_d['documents']).any((doc) => doc['kind'] == kind);

  Future<void> _pickFile(String kind) async {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: kind == 'profile_photo' ? const ['jpg', 'jpeg', 'png', 'webp'] : const ['jpg', 'jpeg', 'png', 'webp', 'pdf'],
    );
    if (picked.isEmpty) return;
    final file = picked.first;
    final bytes = await file.readAsBytes();
    if (mounted) setState(() => _files[kind] = (file.name, bytes));
  }

  Future<void> _send() async {
    final missing = _docs.where((d) => d.$3 && !_sent(d.$1) && !_files.containsKey(d.$1)).map((d) => d.$2).toList();
    if (_name.text.trim().length < 3 || _licence.text.trim().length < 5 || _expiry == null || _make.text.trim().isEmpty || _model.text.trim().isEmpty || _plate.text.trim().isEmpty) {
      showMarketSnack(context, 'Fill in your name, licence, its expiry date and your car.');
      return;
    }
    if (missing.isNotEmpty) {
      showMarketSnack(context, 'Add: ${missing.join(', ')}.');
      return;
    }
    setState(() => _busy = true);
    try {
      await context.read<TaxiApi>().applyDriver({
        'full_name': _name.text.trim(),
        'national_id_number': _nationalId.text.trim(),
        'licence_number': _licence.text.trim(),
        'licence_expiry': DateTime(_expiry!.year, _expiry!.month, _expiry!.day, 12).toUtc().toIso8601String(),
        'vehicle': '{"make":${_jsonText(_make.text)},"model":${_jsonText(_model.text)},"colour":${_jsonText(_colour.text)},"plate_number":${_jsonText(_plate.text)},"year":${int.tryParse(_year.text.trim()) ?? 'null'},"seats":$_seats}',
      }, _files);
      if (!mounted) return;
      showMarketSnack(context, 'Sent. KitchenLink will check your documents.');
      Navigator.pop(context);
    } catch (e) {
      if (mounted) showMarketSnack(context, _message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static String _jsonText(String v) => '"${v.trim().replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';

  @override
  Widget build(BuildContext context) {
    InputDecoration label(String text) => InputDecoration(labelText: trn(text));
    return MarketPage(
      title: 'Apply to drive',
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        Text('About you', style: kText(16, weight: FontWeight.w900)),
        const SizedBox(height: 8),
        TextField(controller: _name, decoration: label('Full name (as on your ID)')),
        const SizedBox(height: 8),
        TextField(controller: _nationalId, keyboardType: TextInputType.number, decoration: label('National ID number (16 digits)')),
        const SizedBox(height: 8),
        TextField(controller: _licence, decoration: label('Driving licence number')),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () async {
            final now = DateTime.now();
            final day = await showDatePicker(context: context, firstDate: now, lastDate: DateTime(now.year + 15), initialDate: _expiry != null && _expiry!.isAfter(now) ? _expiry! : now.add(const Duration(days: 365)));
            if (day != null) setState(() => _expiry = day);
          },
          icon: const Icon(Icons.event_outlined),
          label: Text(_expiry == null ? 'Licence valid until…' : 'Licence valid until ${_expiry!.day} ${_months[_expiry!.month - 1]} ${_expiry!.year}'),
        ),
        const SizedBox(height: 16),
        Text('Your car', style: kText(16, weight: FontWeight.w900)),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: TextField(controller: _make, decoration: label('Make'))),
          const SizedBox(width: 8),
          Expanded(child: TextField(controller: _model, decoration: label('Model'))),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: TextField(controller: _colour, decoration: label('Colour'))),
          const SizedBox(width: 8),
          Expanded(child: TextField(controller: _plate, decoration: label('Plate number'))),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: TextField(controller: _year, keyboardType: TextInputType.number, decoration: label('Year'))),
          const SizedBox(width: 8),
          Expanded(
            child: DropdownButtonFormField<int>(
              initialValue: _seats,
              decoration: label('Passenger seats'),
              items: [for (var n = 1; n <= 8; n++) DropdownMenuItem(value: n, child: Text('$n'))],
              onChanged: (v) => setState(() => _seats = v ?? 3),
            ),
          ),
        ]),
        const SizedBox(height: 16),
        Text('Documents', style: kText(16, weight: FontWeight.w900)),
        Text('Photos or PDFs. Only KitchenLink sees your documents.', style: kText(12, color: K.stone500)),
        const SizedBox(height: 8),
        for (final doc in _docs)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(_files.containsKey(doc.$1) || _sent(doc.$1) ? Icons.check_circle_rounded : Icons.upload_file_rounded, color: _files.containsKey(doc.$1) || _sent(doc.$1) ? const Color(0xFF15803D) : K.stone400),
            title: Text(doc.$2, style: kText(13, weight: FontWeight.w700)),
            subtitle: Text(_files[doc.$1]?.$1 ?? (_sent(doc.$1) ? 'sent' : doc.$3 ? 'required' : 'optional'), style: kText(11, color: K.stone500)),
            trailing: TextButton(onPressed: () => _pickFile(doc.$1), child: Text(_files.containsKey(doc.$1) ? 'Change' : 'Choose')),
          ),
        const SizedBox(height: 12),
        FilledButton(onPressed: _busy ? null : _send, child: Text(_busy ? 'Sending…' : widget.driver != null ? 'Send my changes' : 'Send for verification')),
      ]),
    );
  }
}

/// Publish a journey: where from and to (the road route is drawn), when, seats, price, detour.
class _JourneyFormScreen extends StatefulWidget {
  const _JourneyFormScreen();

  @override
  State<_JourneyFormScreen> createState() => _JourneyFormScreenState();
}

class _JourneyFormScreenState extends State<_JourneyFormScreen> {
  TaxiPlace? _origin;
  TaxiPlace? _destination;
  bool _leaveNow = false;
  DateTime _when = DateTime.now().add(const Duration(hours: 1));
  int _seats = 3;
  final _price = TextEditingController(text: '1500');
  double _detour = 2000;
  final _notes = TextEditingController();
  Json? _route;
  String? _routeError;
  bool _busy = false;

  @override
  void dispose() {
    _price.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _preview() async {
    setState(() {
      _route = null;
      _routeError = null;
    });
    if (_origin == null || _destination == null) return;
    try {
      final r = await context.read<TaxiApi>().previewRoute(_origin!, _destination!);
      if (mounted) setState(() => _route = r);
    } catch (e) {
      if (mounted) setState(() => _routeError = _message(e));
    }
  }

  Future<void> _submit(bool publish) async {
    if (_origin == null || _destination == null) return;
    setState(() => _busy = true);
    try {
      final journey = await context.read<TaxiApi>().createJourney({
        'origin': TaxiApi.place(_origin!),
        'destination': TaxiApi.place(_destination!),
        if (_leaveNow) 'leave_now': true else 'departure_at': _when.toUtc().toIso8601String(),
        'seats': _seats,
        'contribution_rwf': int.tryParse(_price.text.trim()) ?? 0,
        'max_detour_m': _detour.round(),
        'notes': _notes.text.trim(),
        'publish': publish,
      });
      if (!mounted) return;
      showMarketSnack(context, publish ? 'Journey published.' : 'Saved as a draft.');
      Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => TaxiDriverJourneyScreen(journeyId: _s(journey['id']))));
    } catch (e) {
      if (mounted) showMarketSnack(context, _message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => MarketPage(
        title: 'Publish a journey',
        body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
          Text('Passengers on your route see it and can ask for a seat. You decide who rides with you.', style: kText(13, color: K.stone500)),
          const SizedBox(height: 12),
          _PlaceField(label: 'Starting from', value: _origin, allowMyLocation: true, onChanged: (v) {
            setState(() => _origin = v);
            _preview();
          }),
          const SizedBox(height: 10),
          _PlaceField(label: 'Going to', value: _destination, onChanged: (v) {
            setState(() => _destination = v);
            _preview();
          }),
          if (_route != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '${_meters(_route!['distance_m'])} by road · about ${_duration(_route!['duration_s'])}${_route!['source'] == 'straight' ? ' (estimated: no road route found)' : ''}',
                style: kText(12, weight: FontWeight.w700, color: K.stone600),
              ),
            ),
          if (_routeError != null) Padding(padding: const EdgeInsets.only(top: 8), child: Notice(_routeError!, tone: NoticeTone.warning)),
          if (_route != null) ...[
            const SizedBox(height: 10),
            TaxiRouteMap(
              route: _route!['route'] is List ? _route!['route'] as List : null,
              points: [
                (lat: _origin!.lat, lng: _origin!.lng, emoji: 'A', color: const Color(0xFF2B1206)),
                (lat: _destination!.lat, lng: _destination!.lng, emoji: 'B', color: const Color(0xFFB5652B)),
              ],
            ),
          ],
          SwitchListTile(contentPadding: EdgeInsets.zero, value: _leaveNow, onChanged: (v) => setState(() => _leaveNow = v), title: const Text('I am leaving now')),
          if (!_leaveNow)
            OutlinedButton.icon(
              onPressed: () async {
                final now = DateTime.now();
                final day = await showDatePicker(context: context, firstDate: DateTime(now.year, now.month, now.day), lastDate: now.add(const Duration(days: 60)), initialDate: _when);
                if (day == null || !context.mounted) return;
                final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_when));
                if (time != null) setState(() => _when = DateTime(day.year, day.month, day.day, time.hour, time.minute));
              },
              icon: const Icon(Icons.schedule_rounded),
              label: Text('Departure ${_time(_when.toIso8601String())}'),
            ),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: DropdownButtonFormField<int>(
                initialValue: _seats,
                decoration: InputDecoration(labelText: trn('Free seats')),
                items: [for (var n = 1; n <= 8; n++) DropdownMenuItem(value: n, child: Text('$n'))],
                onChanged: (v) => setState(() => _seats = v ?? 3),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(child: TextField(controller: _price, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: trn('Contribution a seat (RWF)')))),
          ]),
          const SizedBox(height: 10),
          Text('Most extra distance you accept for pickups: ${_meters(_detour)}', style: kText(12, weight: FontWeight.w700)),
          Slider(value: _detour, min: 0, max: 10000, divisions: 20, onChanged: (v) => setState(() => _detour = v)),
          TextField(controller: _notes, maxLength: 500, maxLines: 2, decoration: InputDecoration(hintText: trn('Notes for passengers (luggage, music, stops…)'))),
          const SizedBox(height: 8),
          FilledButton(onPressed: _busy || _route == null ? null : () => _submit(true), child: Text(_busy ? 'Saving…' : 'Publish')),
          const SizedBox(height: 8),
          OutlinedButton(onPressed: _busy || _route == null ? null : () => _submit(false), child: const Text('Save draft')),
        ]),
      );
}

const _actionLabel = {
  'accept': 'Accept',
  'decline': 'Decline',
  'cancel': 'Cancel seat',
  'suggest_pickup': 'Suggest pickup',
  'arriving': "I'm on my way",
  'pick_up': 'Picked up (code)',
  'drop_off': 'Dropped off',
  'no_show': 'No-show',
  'rate': 'Rate passenger',
  'dispute': 'Something went wrong',
};
const _paidLabel = {
  'paid': 'paid by mobile money',
  'pending': 'mobile money pending',
  'failed': 'mobile money failed',
  'unpaid': 'pays cash',
  'refunded': 'refunded',
  'partly_refunded': 'partly refunded',
};

/// The driver's journey: route and stops, seat requests to answer, passengers waiting on the route.
class TaxiDriverJourneyScreen extends StatefulWidget {
  const TaxiDriverJourneyScreen({super.key, required this.journeyId});
  final String journeyId;

  @override
  State<TaxiDriverJourneyScreen> createState() => _TaxiDriverJourneyScreenState();
}

class _TaxiDriverJourneyScreenState extends State<TaxiDriverJourneyScreen> {
  Json? _j;
  Json? _waiting;
  Object? _error;
  Timer? _poll;
  Timer? _gps;
  String? _picking; // a booking waiting for a map tap (suggest pickup)
  String? _chatFor;

  @override
  void initState() {
    super.initState();
    _load();
    _poll = Timer.periodic(const Duration(seconds: 15), (_) => _load());
  }

  @override
  void dispose() {
    _poll?.cancel();
    _gps?.cancel();
    super.dispose();
  }

  TaxiApi get _api => context.read<TaxiApi>();

  Future<void> _load() async {
    try {
      final j = await _api.journey(widget.journeyId);
      final journey = j['journey'] is Map ? _map(j['journey']) : j;
      final waiting = journey['status'] == 'published' ? await _api.journeyRideRequests(widget.journeyId) : null;
      if (!mounted) return;
      setState(() {
        _j = journey;
        _waiting = waiting;
        _error = null;
      });
      _trackGps(journey['status'] == 'in_progress');
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  /// While the trip is on, the driver's position goes to their passengers (this screen open).
  void _trackGps(bool on) {
    if (!on) {
      _gps?.cancel();
      _gps = null;
      return;
    }
    if (_gps != null) return;
    Future<void> send() async {
      final pos = await currentPosition();
      if (pos != null && mounted) await _api.sendLocation(widget.journeyId, pos.lat, pos.lng).catchError((_) => <String, dynamic>{});
    }

    send();
    _gps = Timer.periodic(const Duration(seconds: 15), (_) => send());
  }

  Future<void> _bookingAction(Json b, String action) async {
    final id = _s(b['id']);
    final name = _s(_map(b['passenger'])['name'], 'the passenger');
    switch (action) {
      case 'suggest_pickup':
        setState(() => _picking = id);
        showMarketSnack(context, 'Tap the map where you suggest meeting.');
        return;
      case 'rate':
        final rating = await showModalBottomSheet<(int, String)>(context: context, isScrollControlled: true, useSafeArea: true, builder: (_) => const _RateSheet(who: 'passenger'));
        if (rating == null || !mounted) return;
        return _run(context, () => _api.rate(id, rating.$1, rating.$2), done: 'Thank you for rating.', then: _load);
      case 'pick_up':
        final code = await _ask(context, 'Ask $name for their pickup code', number: true);
        if (code == null || code.isEmpty || !mounted) return;
        return _run(context, () => _api.pickUp(id, code), done: 'Passenger on board.', then: _load);
      case 'dispute':
        final reason = await _ask(context, 'What went wrong? KitchenLink will look at it (at least 10 characters).');
        if (reason == null || reason.isEmpty || !mounted) return;
        return _run(context, () => _api.dispute(id, reason), done: 'Dispute sent.', then: _load);
      case 'arriving' || 'drop_off' || 'no_show':
        if (action == 'no_show' && !await _sure(context, 'Mark this passenger as a no-show? They can dispute it.')) return;
        if (!mounted) return;
        final path = {'arriving': 'arriving', 'drop_off': 'drop-off', 'no_show': 'no-show'}[action]!;
        return _run(context, () => _api.bookingAction(id, path), done: action == 'drop_off' ? 'Ride complete.' : 'Done.', then: _load);
      default:
        final needsReason = action == 'decline' || action == 'cancel';
        final reason = needsReason ? await _ask(context, 'Tell the passenger why (optional)') : '';
        if (reason == null || !mounted) return;
        return _run(
          context,
          () => _api.bookingAction(id, action, needsReason ? {'reason': reason} : const {}),
          done: action == 'accept' ? 'Seat accepted: the passenger confirms next.' : 'Done.',
          then: _load,
        );
    }
  }

  Future<void> _suggestAt(double lat, double lng) async {
    final id = _picking;
    if (id == null) return;
    setState(() => _picking = null);
    final label = await _ask(context, 'Name this meeting point', hint: 'e.g. Petrol station');
    if (label == null || !mounted) return;
    await _run(
      context,
      () => _api.bookingAction(id, 'suggest-pickup', {'latitude': lat, 'longitude': lng, 'label': label.isEmpty ? 'Suggested pickup point' : label}),
      done: 'Suggestion sent to the passenger.',
      then: _load,
    );
  }

  @override
  Widget build(BuildContext context) {
    final j = _j;
    if (j == null) {
      return MarketPage(title: 'My journey', body: Center(child: _error != null ? Notice(_message(_error!), tone: NoticeTone.warning) : const CircularProgressIndicator()));
    }
    final status = _s(j['status']);
    final actions = [for (final a in (j['allowed_actions'] is List ? j['allowed_actions'] as List : const [])) '$a'];
    final bookings = _list(j['bookings']);
    final active = bookings.where((b) => ['requested', 'accepted', 'confirmed', 'driver_arriving', 'picked_up'].contains(b['status'])).toList();
    final ended = bookings.where((b) => !active.contains(b)).toList();
    final origin = _map(j['origin']);
    final destination = _map(j['destination']);
    return MarketPage(
      title: _s(j['reference'], 'My journey'),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
          Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: Text(_s(j['reference']), style: kText(12, weight: FontWeight.w700, color: K.stone500))),
                Pill(status, background: const Color(0xFFFBEEE0), foreground: K.brown700),
              ]),
              const SizedBox(height: 6),
              Text('${_s(origin['address'], 'Start')} → ${_s(destination['address'], 'Destination')}', style: kText(15, weight: FontWeight.w900)),
              Text(
                '${_time(j['departure_at'])} · ${_meters(j['route_distance_m'])} · ${_i(j['seats_available'])}/${_i(j['seats_total'])} seats free · ${_rwf(j['contribution_rwf'])} a seat',
                style: kText(12, color: K.stone500),
              ),
              Text('Detour left for pickups: ${_meters(j['detour_left_m'])}', style: kText(12, color: K.stone500)),
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 8, children: [
                if (actions.contains('publish')) FilledButton(onPressed: () => _run(context, () => _api.publishJourney(widget.journeyId), done: 'Journey published.', then: _load), child: const Text('Publish')),
                if (status == 'published')
                  FilledButton.icon(
                    onPressed: () => _run(context, () => _api.startJourney(widget.journeyId), done: 'Journey started: your passengers can follow you.', then: _load),
                    icon: const Icon(Icons.navigation_rounded),
                    label: const Text('Start journey'),
                  ),
                if (status == 'in_progress')
                  FilledButton(
                    onPressed: () async {
                      if (!await _sure(context, 'Finish the journey? Everyone on board is dropped off.') || !context.mounted) return;
                      await _run(context, () => _api.completeJourney(widget.journeyId), done: 'Journey complete.', then: _load);
                    },
                    child: const Text('Finish journey'),
                  ),
                if (actions.contains('cancel'))
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(foregroundColor: K.red500),
                    onPressed: () async {
                      final reason = await _ask(context, 'Why are you cancelling? Your passengers are told.');
                      if (reason == null || !context.mounted) return;
                      await _run(context, () => _api.cancelJourney(widget.journeyId, reason), done: 'Journey cancelled.', then: _load);
                    },
                    child: const Text('Cancel journey'),
                  ),
              ]),
              if (status == 'in_progress')
                Padding(padding: const EdgeInsets.only(top: 6), child: Text('Sharing your position with your passengers while this screen is open.', style: kText(12, color: const Color(0xFF15803D)))),
            ]),
          ),
          const SizedBox(height: 12),
          if (_picking != null) Notice('Tap the map where you suggest meeting.', tone: NoticeTone.info),
          TaxiRouteMap(
            route: j['route'] is List ? j['route'] as List : null,
            onTap: _picking == null ? null : (p) => _suggestAt(p.latitude, p.longitude),
            points: [
              if (origin['latitude'] is num) (lat: _n(origin['latitude']).toDouble(), lng: _n(origin['longitude']).toDouble(), emoji: 'A', color: const Color(0xFF2B1206)),
              if (destination['latitude'] is num) (lat: _n(destination['latitude']).toDouble(), lng: _n(destination['longitude']).toDouble(), emoji: 'B', color: const Color(0xFFB5652B)),
              for (final b in active)
                if (_map(b['pickup'])['latitude'] is num)
                  (
                    lat: _n(_map(b['pickup'])['latitude']).toDouble(),
                    lng: _n(_map(b['pickup'])['longitude']).toDouble(),
                    emoji: '●',
                    color: b['status'] == 'requested' ? const Color(0xFFD97706) : const Color(0xFF15803D),
                  ),
            ],
          ),
          const SizedBox(height: 16),
          Text('Passengers', style: kText(16, weight: FontWeight.w900)),
          const SizedBox(height: 8),
          if (active.isEmpty) Text('No seat requests yet.', style: kText(13, color: K.stone500)),
          for (final b in active) _passenger(b),
          for (final b in ended.where((b) => b['allowed_actions'] is List && (b['allowed_actions'] as List).isNotEmpty)) _passenger(b),
          if (ended.isNotEmpty) Text('${ended.length} ended request${ended.length == 1 ? '' : 's'} (declined, cancelled or expired).', style: kText(12, color: K.stone400)),
          if (status == 'published') ...[
            const SizedBox(height: 16),
            Text('Passengers waiting on your route', style: kText(16, weight: FontWeight.w900)),
            const SizedBox(height: 8),
            if (_list(_waiting?['requests']).isEmpty)
              Text('Nobody right now. We tell you when someone posts a request that fits.', style: kText(13, color: K.stone500))
            else
              for (final r in _list(_waiting?['requests']))
                Panel(
                  padding: const EdgeInsets.all(12),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${_s(_map(r['passenger'])['name'])}: ${_s(_map(r['origin'])['address'], 'From')} → ${_s(_map(r['destination'])['address'], 'To')}', style: kText(13, weight: FontWeight.w800)),
                        Text('${_i(r['seats'])} ${_i(r['seats']) == 1 ? 'seat' : 'seats'} · ${_rwf(r['contribution_rwf'])} · you reach them ${_time(r['driver_at_pickup'])}', style: kText(12, color: K.stone500)),
                      ]),
                    ),
                    TextButton(
                      onPressed: () => _run(context, () => _api.offerSeats(widget.journeyId, _s(r['id'])), done: 'Seat offered: the passenger confirms next.', then: _load),
                      child: const Text('Offer a seat'),
                    ),
                  ]),
                ),
          ],
        ]),
      ),
    );
  }

  Widget _passenger(Json b) {
    final p = _map(b['passenger']);
    final actions = [for (final a in (b['allowed_actions'] is List ? b['allowed_actions'] as List : const [])) '$a'];
    final history = _list(b['history']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Panel(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: Text(
                '${_s(p['name'], 'Passenger')}${p['rating'] != null ? ' ★${p['rating']}' : ''} · ${_i(b['seats'])} ${_i(b['seats']) == 1 ? 'seat' : 'seats'} · ${_rwf(b['contribution_rwf'])}',
                style: kText(13, weight: FontWeight.w800),
              ),
            ),
            Pill(_s(b['status_label']), background: const Color(0xFFFBEEE0), foreground: K.brown700),
          ]),
          Text(
            'Pickup: ${_s(_map(b['pickup'])['label'], 'their point')} · Drop-off: ${_s(_map(b['dropoff'])['label'], 'their point')}${_n(b['detour_m']) > 0 ? ' · detour ${_meters(b['detour_m'])}' : ''}',
            style: kText(12, color: K.stone500),
          ),
          if (b['suggested_pickup'] is Map) Text('You suggested: ${_s(_map(b['suggested_pickup'])['label'])}', style: kText(12, color: const Color(0xFF15803D))),
          if (_s(b['payment_method']).isNotEmpty)
            Text(
              'Payment: ${_paidLabel[_s(b['payment_status'])] ?? _s(b['payment_status'])}${_i(b['driver_earning_rwf']) > 0 ? ' · you get ${_rwf(b['driver_earning_rwf'])}' : ''}',
              style: kText(12, color: K.stone600),
            ),
          if (history.isNotEmpty && _s(history.first['note']).isNotEmpty && history.first['by'] == 'passenger')
            Text('“${_s(history.first['note'])}”', style: kText(12, color: K.stone600).copyWith(fontStyle: FontStyle.italic)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (b['can_message'] == true)
              OutlinedButton.icon(
                onPressed: () => setState(() => _chatFor = _chatFor == _s(b['id']) ? null : _s(b['id'])),
                icon: const Icon(Icons.chat_bubble_outline_rounded, size: 18),
                label: const Text('Messages'),
              ),
            for (final a in actions)
              a == 'accept' || a == 'pick_up' || a == 'drop_off'
                  ? FilledButton(onPressed: () => _bookingAction(b, a), child: Text(_actionLabel[a] ?? a))
                  : OutlinedButton(onPressed: () => _bookingAction(b, a), child: Text(_actionLabel[a] ?? a)),
          ]),
          if (_chatFor == _s(b['id'])) ...[const SizedBox(height: 8), _ChatPanel(bookingId: _s(b['id']), title: 'Messages with ${_s(p['name'], 'your passenger')}')],
        ]),
      ),
    );
  }
}

const _payoutLabel = {'processing': 'Being sent', 'completed': 'Sent', 'failed': 'Failed'};

/// Driver earnings: the taxi balance, each settled ride, and payouts.
class _EarningsScreen extends StatefulWidget {
  const _EarningsScreen();

  @override
  State<_EarningsScreen> createState() => _EarningsScreenState();
}

class _EarningsScreenState extends State<_EarningsScreen> {
  Json? _data;
  Object? _error;
  final _amount = TextEditingController();
  final _phone = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _amount.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final d = await context.read<TaxiApi>().earnings();
      if (mounted) setState(() => _data = d);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _data;
    if (d == null) {
      return MarketPage(title: 'My earnings', body: Center(child: _error != null ? Notice(_message(_error!), tone: NoticeTone.warning) : const CircularProgressIndicator()));
    }
    final canPay = _i(d['balance_rwf']) >= _i(d['min_payout_rwf']);
    return MarketPage(
      title: 'My earnings',
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
          Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Balance', style: kText(13, weight: FontWeight.w700, color: K.stone500)),
              Text(_rwf(d['balance_rwf']), style: kDisplay(30)),
              const SizedBox(height: 4),
              Text(
                'Earned so far ${_rwf(d['total_earned_rwf'])}. KitchenLink keeps ${d['platform_fee_percent']}% of each contribution; for cash rides that fee comes off this balance.',
                style: kText(12, color: K.stone500),
              ),
            ]),
          ),
          const SizedBox(height: 12),
          Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              TextField(controller: _amount, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: 'Amount (at least ${_rwf(d['min_payout_rwf'])})')),
              const SizedBox(height: 8),
              TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: trn('Mobile money number (your phone if empty)'), hintText: '07XXXXXXXX')),
              const SizedBox(height: 10),
              FilledButton(
                onPressed: !canPay
                    ? null
                    : () => _run(
                          context,
                          () => context.read<TaxiApi>().requestPayout(int.tryParse(_amount.text.trim()) ?? 0, _phone.text),
                          done: 'Payout requested. You will be told when it is sent.',
                          then: () {
                            _amount.clear();
                            _load();
                          },
                        ),
                child: const Text('Get paid'),
              ),
            ]),
          ),
          const SizedBox(height: 16),
          Text('Payouts', style: kText(16, weight: FontWeight.w900)),
          const SizedBox(height: 6),
          if (_list(d['payouts']).isEmpty) Text('No payouts yet.', style: kText(13, color: K.stone500)),
          for (final p in _list(d['payouts']))
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('${_rwf(p['amount_rwf'])} to ${_s(p['phone'])}', style: kText(13, weight: FontWeight.w800)),
              subtitle: Text(
                '${_time(p['created_at'])} · ${_payoutLabel[_s(p['status'])] ?? _s(p['status'])}${_s(p['reference']).isNotEmpty ? ' · ref ${_s(p['reference'])}' : ''}${_s(p['failure_reason']).isNotEmpty ? ' · ${_s(p['failure_reason'])}' : ''}',
                style: kText(12, color: K.stone500),
              ),
            ),
          const SizedBox(height: 16),
          Text('Rides', style: kText(16, weight: FontWeight.w900)),
          const SizedBox(height: 6),
          if (_list(d['rides']).isEmpty) Text('No settled rides yet. A ride is settled when you drop the passenger off.', style: kText(13, color: K.stone500)),
          for (final r in _list(d['rides']))
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                '${_s(r['reference'])} · ${r['status'] == 'completed' ? 'ride' : _s(r['status'])} · ${r['payment_method'] == 'cash' ? 'cash' : 'mobile money'}',
                style: kText(13, weight: FontWeight.w700),
              ),
              trailing: Text(
                r['payment_method'] == 'cash' && r['status'] == 'completed' ? 'fee ${_rwf(r['platform_fee_rwf'])}' : '+${_rwf(r['driver_earning_rwf'])}',
                style: kText(13, weight: FontWeight.w900),
              ),
            ),
        ]),
      ),
    );
  }
}
