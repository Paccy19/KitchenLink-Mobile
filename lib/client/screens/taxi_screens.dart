import '../../i18n/language.dart';
import 'dart:async';
import 'dart:convert';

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
import '../widgets/hero_adverts.dart';
import '../widgets/market_ui.dart';
import 'search_screen.dart' show ServiceSearchField;
import 'service_screens.dart' show ServiceSwitcher;

/// TAXI on the phone: the website's TaxiPage, TaxiBookingsPage,
/// TaxiBookingPage, TaxiDrivePage, TaxiJourneyFormPage,
/// TaxiDriverJourneyPage and TaxiEarningsPage. Until the service opens it
/// says so; then "Find a ride" (every ride going somewhere), "My rides" and
/// "Drive". Booking is instant and paid in the app by mobile money; the
/// server prices each seat by distance, like delivery, and decides which
/// actions are allowed (`allowed_actions`).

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

// The website's taxiCategories.jsx: TAXI (a car just for you), RIDE (a seat
// on a ride going your way) and MOVE IN/OUT (a rifani, pickup or truck).
const _categories = [
  (id: 'taxi', label: 'Taxi', hint: 'A car just for you', icon: Icons.local_taxi_outlined),
  (id: 'ride', label: 'Ride', hint: 'Share a ride going your way', icon: Icons.route_outlined),
  (id: 'move', label: 'Move in/out', hint: 'Rifani, pickup or truck', icon: Icons.local_shipping_outlined),
];
const _moveKinds = [
  (id: 'rifani', label: 'Rifani', plural: 'Rifani'),
  (id: 'pickup', label: 'Pickup (like a Hilux)', plural: 'Pickups'),
  (id: 'truck', label: 'Truck', plural: 'Trucks'),
];
const _serviceLabel = {'ride': 'Ride', 'taxi': 'Taxi', 'move': 'Move in/out'};
String _kindLabel(Object? kind) => _moveKinds.where((k) => k.id == '$kind').firstOrNull?.label ?? 'Car';
String _kindPlural(String kind) => _moveKinds.where((k) => k.id == kind).firstOrNull?.plural ?? 'Vehicles';

/// "Find a taxi", "Find a ride", "Find trucks".
String _findLabel(String service, String kind) => switch (service) {
      'taxi' => 'Find a taxi',
      'move' => 'Find ${_kindPlural(kind).toLowerCase()}',
      _ => 'Find a ride',
    };

/// A place the API sent (`{ latitude, longitude, address }`), or null.
TaxiPlace? _placeOf(Object? v) {
  final m = _map(v);
  if (m['latitude'] is! num || m['longitude'] is! num) return null;
  return TaxiPlace(lat: _n(m['latitude']).toDouble(), lng: _n(m['longitude']).toDouble(), address: _s(m['address']));
}

/// A big radio card: a title and a short hint, espresso when chosen.
class _ChoiceCard extends StatelessWidget {
  const _ChoiceCard({super.key, required this.selected, required this.title, this.hint = '', this.extra = '', this.icon, required this.onTap});
  final bool selected;
  final String title;
  final String hint;
  final String extra;
  final IconData? icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        selected: selected,
        button: true,
        child: Material(
          color: selected ? K.strong : K.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: selected ? K.strong : K.stone200)),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (icon != null) Icon(icon, size: 20, color: selected ? const Color(0xFFF7A23B) : K.brown700),
                Text(title, style: kText(13, weight: FontWeight.w900, color: selected ? K.onStrong : K.gray900)),
                if (hint.isNotEmpty) Text(hint, style: kText(11, color: selected ? K.onStrong.withValues(alpha: 0.75) : K.stone500)),
                if (extra.isNotEmpty) Text(extra, style: kText(11, weight: FontWeight.w800, color: selected ? const Color(0xFFF7A23B) : K.brown700)),
              ]),
            ),
          ),
        ),
      );
}

/// "Available", "In use", "Off duty", "Booked at that time".
class _NowBadge extends StatelessWidget {
  const _NowBadge({required this.now, required this.label});
  final String now;
  final String label;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (now) {
      'available' => (const Color(0xFFD1FAE5), const Color(0xFF065F46)),
      'in_use' || 'booked' => (const Color(0xFFFEF3C7), const Color(0xFF92400E)),
      _ => (K.stone100, K.stone600),
    };
    return Pill(label, background: bg, foreground: fg);
  }
}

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
  const TaxiScreen({super.key, this.initialTab = 'find', this.initialService = '', this.initialQuery = ''});
  final String initialTab;
  /// `ride`, `taxi` or `move` (the website's ?service=), and the place the ride list starts on (?q=).
  final String initialService;
  final String initialQuery;

  @override
  State<TaxiScreen> createState() => _TaxiScreenState();
}

class _TaxiScreenState extends State<TaxiScreen> {
  bool? _open;
  late String _tab = widget.initialTab;
  // The website's ?service=&kind=: Find, My rides follow it.
  late String _service = const ['ride', 'taxi', 'move'].contains(widget.initialService) ? widget.initialService : 'ride';
  String _kind = 'rifani';
  // My rides shows every kind of ride until a category is picked, like the website.
  late bool _picked = widget.initialService.isNotEmpty;

  void _choose(String service, [String? kind]) => setState(() {
        _picked = true;
        _service = service;
        if (kind != null) _kind = kind;
      });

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
    // Find starts like the website's hero: the search, the three choices, then the adverts.
    final picker = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const ServiceSearchField(service: 'taxi', label: 'Search in Taxi: a place, a ride, a vehicle…'),
      const SizedBox(height: 12),
      _CategoryPicker(service: _service, kind: _kind, onChanged: _choose),
      const SizedBox(height: 16),
      const HeroAdverts(service: 'taxi'),
    ]);
    final body = switch (_tab) {
      'rides' => signedIn ? _MyRides(service: _picked ? _service : '') : const _SignInFirst(message: 'Your rides are kept in your account.'),
      'drive' => signedIn ? const _Drive() : const _SignInFirst(message: 'Driving uses your KitchenLink account.'),
      _ => _service == 'ride'
          ? _FindRide(header: picker, initialQuery: widget.initialQuery)
          : _HireFinder(key: ValueKey('$_service-$_kind'), service: _service, kind: _service == 'move' ? _kind : 'car', header: picker, onKind: (k) => _choose('move', k)),
    };
    return Scaffold(
      backgroundColor: K.page,
      appBar: AppBar(title: const Text('Taxi')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Column(children: [
            const ServiceSwitcher(active: 'taxi'),
            // On Find the search is at the top of the page (with the adverts); My rides and Drive keep it here.
            if (_tab != 'find') ...[
              const SizedBox(height: 10),
              const ServiceSearchField(service: 'taxi', label: 'Search in Taxi: a place, a ride, a vehicle…'),
            ],
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<String>(
                segments: [
                  ButtonSegment(value: 'find', label: Text(_findLabel(_service, _kind))),
                  const ButtonSegment(value: 'rides', label: Text('My rides')),
                  const ButtonSegment(value: 'drive', label: Text('Drive')),
                ],
                selected: {_tab},
                showSelectedIcon: false,
                onSelectionChanged: (s) => setState(() => _tab = s.first),
              ),
            ),
          ]),
        ),
        Expanded(child: KeyedSubtree(key: ValueKey(_tab == 'find' ? 'find-$_service' : _tab), child: body)),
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
    (icon: Icons.route_outlined, title: 'Drivers post their rides', text: 'People already driving somewhere offer their free seats.'),
    (icon: Icons.place_outlined, title: 'Pick a ride going your way', text: 'Every upcoming ride is listed: where it goes, when it leaves, the driver and the car.'),
    (icon: Icons.event_seat_outlined, title: 'Pay in the app', text: 'The price is set by distance, like delivery. Pay by Mobile Money and your seat is booked.'),
    (icon: Icons.verified_user_outlined, title: 'Verified drivers', text: 'Every driver and car is checked by KitchenLink before they can take passengers.'),
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: K.page,
        appBar: AppBar(title: const Text('Taxi')),
        body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
          const ServiceSwitcher(active: 'taxi'),
          const SizedBox(height: 10),
          const ServiceSearchField(service: 'taxi', label: 'Search in Taxi: a place, a ride, a vehicle…'),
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
          const SizedBox(height: 16),
          const HeroAdverts(service: 'taxi'),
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

// ---------------------------------------------------------------- rides (the Taxi home)

/// Every upcoming ride with a free seat, soonest first. "Where are you going?" filters by place.
class _FindRide extends StatefulWidget {
  const _FindRide({this.header, this.initialQuery = ''});
  final Widget? header;
  final String initialQuery;

  @override
  State<_FindRide> createState() => _FindRideState();
}

class _FindRideState extends State<_FindRide> {
  late final _q = TextEditingController(text: widget.initialQuery);
  Timer? _debounce;
  List<Json>? _rides;
  String? _error;
  String? _selected;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final res = await context.read<TaxiApi>().rides(_q.text.trim());
      if (mounted) {
        setState(() {
          _rides = _list(res['rides']);
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = _message(e));
    }
  }

  void _typed(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), _load);
  }

  Future<void> _book(Json ride) async {
    if (!await MarketNav.requireSignIn(context) || !mounted) return;
    final bookingId = await showModalBottomSheet<String>(context: context, isScrollControlled: true, useSafeArea: true, builder: (_) => _BookSheet(ride: ride));
    if (bookingId == null || !mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TaxiBookingScreen(bookingId: bookingId)));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final rides = _rides ?? const <Json>[];
    final active = rides.where((r) => _s(r['id']) == _selected).firstOrNull ?? rides.firstOrNull;
    final search = _q.text.trim();
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
        if (widget.header != null) ...[widget.header!, const SizedBox(height: 16)],
        Text('Rides going somewhere', style: kDisplay(26)),
        Text('Drivers going somewhere share their free seats. Pick a ride going your way, pay in the app, and you are booked.', style: kText(13, color: K.stone500)),
        const SizedBox(height: 12),
        TextField(
          controller: _q,
          onChanged: _typed,
          decoration: InputDecoration(hintText: trn('Where are you going? (e.g. Remera)'), prefixIcon: const Icon(Icons.search_rounded)),
        ),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Notice(_error!, tone: NoticeTone.warning)),
        const SizedBox(height: 12),
        if (_rides == null && _error == null)
          const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
        else if (rides.isEmpty && _error == null)
          Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(search.isEmpty ? 'No rides right now' : 'No ride going to "$search" right now', style: kText(15, weight: FontWeight.w800, color: K.gray900)),
              const SizedBox(height: 4),
              Text('New rides appear here as soon as drivers post them. Check again soon.', style: kText(13, color: K.stone500)),
              if (search.isNotEmpty)
                TextButton(
                  onPressed: () {
                    _q.clear();
                    _load();
                  },
                  child: const Text('Show all rides'),
                ),
            ]),
          )
        else if (rides.isNotEmpty) ...[
          if (active != null)
            TaxiRouteMap(
              route: active['route'] is List ? active['route'] as List : null,
              points: [
                if (_map(active['origin'])['latitude'] is num)
                  (lat: _n(_map(active['origin'])['latitude']).toDouble(), lng: _n(_map(active['origin'])['longitude']).toDouble(), emoji: 'A', color: const Color(0xFF2B1206)),
                if (_map(active['destination'])['latitude'] is num)
                  (lat: _n(_map(active['destination'])['latitude']).toDouble(), lng: _n(_map(active['destination'])['longitude']).toDouble(), emoji: 'B', color: const Color(0xFFB5652B)),
              ],
            ),
          const SizedBox(height: 12),
          for (final r in rides) _RideCard(ride: r, selected: identical(r, active), onSelect: () => setState(() => _selected = _s(r['id'])), onBook: () => _book(r)),
        ],
      ]),
    );
  }
}

class _RideCard extends StatelessWidget {
  const _RideCard({required this.ride, required this.selected, required this.onSelect, required this.onBook});
  final Json ride;
  final bool selected;
  final VoidCallback onSelect;
  final VoidCallback onBook;

  @override
  Widget build(BuildContext context) {
    final j = ride;
    final left = _i(j['seats_available']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        onTap: onSelect,
        borderRadius: BorderRadius.circular(20),
        child: Panel(
          padding: const EdgeInsets.all(14),
          border: selected ? K.brown700 : null,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('${_s(_map(j['origin'])['address'], 'Start')} → ${_s(_map(j['destination'])['address'], 'Destination')}', style: kText(15, weight: FontWeight.w900, color: K.gray900)),
            const SizedBox(height: 8),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: _DriverBadge(driver: _map(j['driver']))),
              if (j['price_per_seat_rwf'] != null)
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(_rwf(j['price_per_seat_rwf']), style: kText(15, weight: FontWeight.w900, color: K.brown750)),
                  Text('a seat the whole way', style: kText(11, color: K.stone500)),
                ]),
            ]),
            const SizedBox(height: 8),
            Text('Leaves ${_time(j['departure_at'])} · $left ${left == 1 ? 'seat' : 'seats'} left', style: kText(12, color: K.stone600)),
            Text('${_meters(j['route_distance_m'])} · ${_duration(j['route_duration_s'])}', style: kText(11, color: K.stone400)),
            const SizedBox(height: 8),
            Align(alignment: Alignment.centerRight, child: FilledButton(onPressed: onBook, child: const Text('Book a seat'))),
          ]),
        ),
      ),
    );
  }
}

/// Book seats on a ride: seats, optionally where you get on and off, the price
/// by distance (from the server), and the mobile money number. Pops the booking id.
class _BookSheet extends StatefulWidget {
  const _BookSheet({required this.ride});
  final Json ride;

  @override
  State<_BookSheet> createState() => _BookSheetState();
}

class _BookSheetState extends State<_BookSheet> {
  int _seats = 1;
  bool _otherPlaces = false;
  TaxiPlace? _pickup;
  TaxiPlace? _dropoff;
  Json? _quote;
  String? _quoteError;
  bool _quoting = false;
  bool _busy = false;
  int _asked = 0;
  // Starts with the account's number, like food checkout; the rider can change it.
  late final _phone = TextEditingController(text: context.read<CustomerSession>().phone);

  @override
  void initState() {
    super.initState();
    _price();
  }

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  String get _id => _s(widget.ride['id']);
  TaxiPlace? get _from => _otherPlaces ? _pickup : null;
  TaxiPlace? get _to => _otherPlaces ? _dropoff : null;

  Future<void> _price() async {
    final ask = ++_asked;
    setState(() {
      _quoting = true;
      _quoteError = null;
    });
    try {
      final q = await context.read<TaxiApi>().quote(_id, seats: _seats, pickup: _from, dropoff: _to);
      if (mounted && ask == _asked) setState(() => _quote = q);
    } catch (e) {
      if (mounted && ask == _asked) {
        setState(() {
          _quote = null;
          _quoteError = _message(e);
        });
      }
    } finally {
      if (mounted && ask == _asked) setState(() => _quoting = false);
    }
  }

  Future<void> _book() async {
    setState(() => _busy = true);
    try {
      final booking = await context.read<TaxiApi>().book(_id, seats: _seats, pickup: _from, dropoff: _to, phone: _phone.text.trim());
      if (!mounted) return;
      final paymentError = booking['payment_error'];
      showMarketSnack(context, paymentError != null ? '$paymentError' : 'Approve the payment on your phone. Your seat is booked as soon as it arrives.');
      Navigator.pop(context, _s(booking['id']));
    } catch (e) {
      if (mounted) showMarketSnack(context, _message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final j = widget.ride;
    final q = _quote;
    final canPay = !_busy && !_quoting && q != null && _phone.text.trim().length >= 10;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(18, 18, 18, 18 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Text('Book a seat', style: kText(18, weight: FontWeight.w900)),
        Text('${_s(_map(j['origin'])['address'], 'Start')} → ${_s(_map(j['destination'])['address'], 'Destination')}', style: kText(13, color: K.stone600)),
        const SizedBox(height: 10),
        _DriverBadge(driver: _map(j['driver'])),
        const SizedBox(height: 12),
        DropdownButtonFormField<int>(
          initialValue: _seats,
          decoration: InputDecoration(labelText: trn('Seats')),
          items: [for (var n = 1; n <= _i(j['seats_available']).clamp(1, 8); n++) DropdownMenuItem(value: n, child: Text('$n ${n == 1 ? 'seat' : 'seats'}'))],
          onChanged: (v) {
            setState(() => _seats = v ?? 1);
            _price();
          },
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: _otherPlaces,
          onChanged: (v) {
            setState(() => _otherPlaces = v ?? false);
            _price();
          },
          title: Text('I get on or off somewhere on the way', style: kText(13)),
        ),
        if (_otherPlaces) ...[
          _PlaceField(
            label: 'Get on at',
            hint: 'Start: ${_s(_map(j['origin'])['address'], 'the start')}',
            value: _pickup,
            allowMyLocation: true,
            onChanged: (v) {
              setState(() => _pickup = v);
              _price();
            },
          ),
          const SizedBox(height: 10),
          _PlaceField(
            label: 'Get off at',
            hint: 'End: ${_s(_map(j['destination'])['address'], 'the end')}',
            value: _dropoff,
            onChanged: (v) {
              setState(() => _dropoff = v);
              _price();
            },
          ),
          const SizedBox(height: 6),
        ],
        const Divider(),
        if (_quoting)
          Text('Working out the price…', style: kText(13, color: K.stone500))
        else if (_quoteError != null)
          Notice(_quoteError!, tone: NoticeTone.warning)
        else if (q != null) ...[
          if (_n(q['distance_m']) > 0) _row('Distance', _meters(q['distance_m'])),
          if (q['driver_at_pickup'] != null) _row('Driver at your pickup', _time(q['driver_at_pickup'])),
          _row('You pay', _rwf(q['total_rwf']), strong: true),
        ],
        Text('The price is set by distance, like delivery. Pay by Mobile Money and your seat is booked.', style: kText(12, color: K.stone500)),
        const SizedBox(height: 10),
        TextField(
          controller: _phone,
          keyboardType: TextInputType.phone,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: trn('Mobile money number'), hintText: '07XXXXXXXX'),
        ),
        const SizedBox(height: 14),
        FilledButton(
          onPressed: canPay ? _book : null,
          child: Text(_busy ? 'Booking…' : q != null ? 'Pay ${_rwf(q['total_rwf'])}' : 'Pay'),
        ),
      ]),
    );
  }
}


/// What do you need? Taxi, Ride or Move in/out, and for a move the vehicle.
class _CategoryPicker extends StatelessWidget {
  const _CategoryPicker({required this.service, required this.kind, required this.onChanged});
  final String service;
  final String kind;
  final void Function(String service, [String? kind]) onChanged;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final (i, c) in _categories.indexed) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(child: _ChoiceCard(selected: service == c.id, title: c.label, icon: c.icon, onTap: () => onChanged(c.id))),
          ],
        ]),
        if (service == 'move') ...[
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            key: ValueKey('move-$kind'),
            initialValue: kind,
            decoration: InputDecoration(labelText: trn('Vehicle')),
            items: [for (final k in _moveKinds) DropdownMenuItem(value: k.id, child: Text(k.label))],
            onChanged: (v) => onChanged('move', v ?? kind),
          ),
        ],
        // Car rental lives in My Neighbour → Nearby services (CAR_RENTAL.md): rent one, or rent yours out.
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: _ChoiceCard(
              key: const ValueKey('taxi-rent-a-car'),
              selected: false,
              title: 'Rent a car',
              hint: 'Drive it yourself or with a driver',
              icon: Icons.directions_car_filled_outlined,
              onTap: () => MarketNav.nearbyServices(context, category: 'car_rental'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _ChoiceCard(
              key: const ValueKey('taxi-list-a-car'),
              selected: false,
              title: 'List a car',
              hint: 'Rent your car out',
              icon: Icons.key_rounded,
              onTap: () => MarketNav.nearbyServices(context, tab: 'mine', mineCars: true),
            ),
          ),
        ]),
      ]);
}

const _hireTitle = {
  'taxi': ('Find a taxi', 'A car just for you. Say where you are and where you are going, pick a driver near you and pay in the app.'),
  'move': ('Find a vehicle for your move', 'Moving your things? Choose a rifani, a pickup or a truck, pick one near you and pay in the app.'),
};

/// TAXI and MOVE IN/OUT (the website's HireFinder), each working its own way:
/// - TAXI: full-time taxis are always listed (Available, In use, Off duty).
///   Say where from and where to, see the price, take an available one.
/// - MOVE IN/OUT: pick the vehicle by what it fits (rifani, pickup, truck), now
///   or a date, loaders and what you are moving; the driver accepts the job.
/// Either way you pay in the app and it is then a ride like any other.
class _HireFinder extends StatefulWidget {
  const _HireFinder({super.key, required this.service, required this.kind, this.header, required this.onKind});
  final String service;
  final String kind;
  final Widget? header;
  final ValueChanged<String> onKind;

  @override
  State<_HireFinder> createState() => _HireFinderState();
}

class _HireFinderState extends State<_HireFinder> {
  TaxiPlace? _pickup;
  TaxiPlace? _dropoff;
  bool _dated = false;
  DateTime? _date;
  int _loaders = 0;
  final _items = TextEditingController();
  Json? _result;
  String _error = '';
  bool _busy = false;
  Json? _options;
  List<Json>? _taxis;
  Timer? _poll;

  bool get _move => widget.service == 'move';
  String get _plural => _move ? _kindPlural(widget.kind).toLowerCase() : 'taxis';
  String get _when => _move && _dated && _date != null ? _date!.toUtc().toIso8601String() : 'now';

  @override
  void initState() {
    super.initState();
    if (_move) {
      context.read<TaxiApi>().moveOptions().then((o) {
        if (mounted) setState(() => _options = o);
      }).catchError((_) {});
    } else {
      _loadTaxis();
      // TAXI: every taxi near you, always shown, refreshed (In use changes).
      _poll = Timer.periodic(const Duration(seconds: 20), (_) => _loadTaxis());
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    _items.dispose();
    super.dispose();
  }

  Future<void> _loadTaxis() async {
    final loc = context.read<ClientLocation>();
    try {
      final res = await context.read<TaxiApi>().taxis(loc.isLocated ? (lat: loc.lat, lng: loc.lng) : null);
      if (mounted) setState(() => _taxis = _list(res['taxis']));
    } catch (_) {
      if (mounted) setState(() => _taxis ??= const []);
    }
  }

  void _reset() => setState(() => _result = null);

  Future<void> _find() async {
    FocusScope.of(context).unfocus();
    if (_pickup == null || _dropoff == null) return setState(() => _error = 'Choose where from and where to.');
    if (_move && _dated && _date == null) return setState(() => _error = 'Choose the date and time of your move.');
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      final r = await context.read<TaxiApi>().hireVehicles(
            service: widget.service,
            kind: widget.kind,
            pickup: _pickup!,
            dropoff: _dropoff!,
            when: _when,
            loaders: _move ? _loaders : null,
            items: _move ? _items.text.trim() : null,
          );
      if (mounted) setState(() => _result = r);
    } catch (e) {
      if (mounted) {
        setState(() {
          _result = null;
          _error = _message(e);
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final day = await showDatePicker(context: context, firstDate: now, lastDate: now.add(const Duration(days: 60)), initialDate: _date ?? now);
    if (day == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_date ?? now.add(const Duration(hours: 1))));
    if (time == null || !mounted) return;
    setState(() {
      _date = DateTime(day.year, day.month, day.day, time.hour, time.minute);
      _result = null;
    });
  }

  Future<void> _pick(Json v) async {
    final result = _result;
    if (result == null) {
      setState(() => _error = 'Say where from and where to first: then you see the price.');
      return;
    }
    if (!await MarketNav.requireSignIn(context) || !mounted) return;
    final outcome = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _HireSheet(
        service: widget.service,
        kind: widget.kind,
        vehicle: v,
        result: result,
        pickup: _pickup!,
        dropoff: _dropoff!,
        when: _when,
        loaders: _move ? _loaders : null,
        items: _move ? _items.text.trim() : null,
      ),
    );
    if (outcome == null || !mounted) return;
    if (outcome == 'gone') {
      _find();
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TaxiBookingScreen(bookingId: outcome)));
  }

  @override
  Widget build(BuildContext context) {
    final move = _move;
    final r = _result;
    final title = _hireTitle[widget.service]!;
    final shown = r != null ? _list(r['vehicles']) : !move ? (_taxis ?? const <Json>[]) : const <Json>[];
    final opt = _options;
    final maxLoaders = opt == null ? 4 : _i(opt['max_loaders']);
    final vehicles = opt != null ? _list(opt['vehicles']) : [for (final k in _moveKinds) <String, dynamic>{'kind': k.id, 'label': k.label}];
    return RefreshIndicator(
      onRefresh: () async {
        if (!move) await _loadTaxis();
        if (r != null) await _find();
      },
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
        if (widget.header != null) ...[widget.header!, const SizedBox(height: 16)],
        Text(title.$1, style: kDisplay(26)),
        Text(title.$2, style: kText(13, color: K.stone500)),
        const SizedBox(height: 12),
        if (move) ...[
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final (i, v) in vehicles.indexed) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: _ChoiceCard(
                  selected: widget.kind == _s(v['kind']),
                  title: _s(v['label'], _kindLabel(v['kind'])),
                  hint: _s(v['fits']),
                  extra: v['rate_per_km_rwf'] != null ? '${_rwf(v['rate_per_km_rwf'])} per km' : '',
                  onTap: () => widget.onKind(_s(v['kind'])),
                ),
              ),
            ],
          ]),
          const SizedBox(height: 12),
        ],
        Panel(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _PlaceField(
              label: move ? 'Pick up from' : 'Pickup',
              hint: 'Where are you?',
              value: _pickup,
              allowMyLocation: true,
              onChanged: (p) => setState(() {
                _pickup = p;
                _result = null;
              }),
            ),
            const SizedBox(height: 10),
            _PlaceField(
              label: move ? 'Deliver to' : 'Drop-off',
              hint: 'Where are you going?',
              value: _dropoff,
              onChanged: (p) => setState(() {
                _dropoff = p;
                _result = null;
              }),
            ),
            if (move) ...[
              const SizedBox(height: 12),
              Text('When', style: kText(12, weight: FontWeight.w700, color: K.stone500)),
              const SizedBox(height: 6),
              SegmentedButton<bool>(
                segments: const [ButtonSegment(value: false, label: Text('Now')), ButtonSegment(value: true, label: Text('Choose a date'))],
                selected: {_dated},
                showSelectedIcon: false,
                onSelectionChanged: (s) {
                  setState(() {
                    _dated = s.first;
                    _result = null;
                  });
                  if (_dated && _date == null) _pickDate();
                },
              ),
              if (_dated)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _pickDate,
                    icon: const Icon(Icons.event_outlined, size: 18),
                    label: Text(_date == null ? 'Date and time' : _time(_date!.toIso8601String())),
                  ),
                ),
              const SizedBox(height: 10),
              DropdownButtonFormField<int>(
                initialValue: _loaders.clamp(0, maxLoaders),
                decoration: InputDecoration(labelText: trn('Loaders (people to help carry)')),
                items: [
                  for (var n = 0; n <= maxLoaders; n++)
                    DropdownMenuItem(
                      value: n,
                      child: Text(n == 0 ? 'No loaders' : '$n ${n == 1 ? 'loader' : 'loaders'}${opt != null ? ' (+${_rwf(n * _i(opt['loader_rwf']))})' : ''}'),
                    ),
                ],
                onChanged: (v) {
                  setState(() => _loaders = v ?? 0);
                  _reset();
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _items,
                maxLength: 500,
                minLines: 2,
                maxLines: 4,
                decoration: InputDecoration(labelText: trn('What are you moving?'), hintText: trn('e.g. a sofa, a bed, a fridge and 10 boxes'), helperText: trn('You can add a photo after booking.')),
              ),
            ],
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: _busy ? null : _find,
              icon: const Icon(Icons.search_rounded),
              label: Text(_busy ? 'Looking…' : move ? _findLabel(widget.service, widget.kind) : 'See the price'),
            ),
            if (_error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error, style: kText(13, color: K.red500))),
          ]),
        ),
        if (r != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: K.stone100, borderRadius: BorderRadius.circular(20)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _row('Distance', '${_meters(r['distance_m'])} · ${_duration(r['duration_s'])}'),
              _row('${move ? _kindLabel(widget.kind) : 'Car'}: ${_rwf(r['rate_per_km_rwf'])} per km', _rwf(r['distance_rwf'])),
              if (_i(r['loaders']) > 0) _row('${_i(r['loaders'])} ${_i(r['loaders']) == 1 ? 'loader' : 'loaders'}', _rwf(r['loaders_rwf'])),
              if (move) _row('When', r['when'] == 'now' ? 'Now' : _time(r['when'])),
              const Divider(),
              _row('You pay', _rwf(r['total_rwf']), strong: true),
            ]),
          ),
        ],
        const SizedBox(height: 12),
        TaxiRouteMap(
          route: r?['route'] is List ? r!['route'] as List : null,
          points: [
            if (_pickup != null) (lat: _pickup!.lat, lng: _pickup!.lng, emoji: 'A', color: const Color(0xFF2B1206)),
            if (_dropoff != null) (lat: _dropoff!.lat, lng: _dropoff!.lng, emoji: 'B', color: const Color(0xFFB5652B)),
          ],
        ),
        const SizedBox(height: 12),
        if (!move && r == null)
          Text('Taxis near you${_taxis != null ? ' · ${_taxis!.where((t) => t['now'] == 'available').length} available' : ''}', style: kText(13, weight: FontWeight.w800, color: K.stone500)),
        if (r != null)
          Text(
            '${shown.where((v) => v['can_hire'] == true).length} of ${shown.length} $_plural ${move && r['when'] != 'now' ? 'free at that time' : 'available now'}',
            style: kText(13, weight: FontWeight.w800, color: K.stone500),
          ),
        const SizedBox(height: 8),
        if (!move && _taxis == null && r == null)
          const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
        else if ((r != null || !move) && shown.isEmpty)
          Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('No $_plural near you yet', style: kText(15, weight: FontWeight.w800, color: K.gray900)),
              const SizedBox(height: 4),
              Text(move ? 'Try another vehicle, or another date.' : 'Taxis appear here as drivers join KitchenLink.', style: kText(13, color: K.stone500)),
            ]),
          ),
        for (final v in shown) _vehicleCard(v, r),
      ]),
    );
  }

  Widget _vehicleCard(Json v, Json? r) {
    final canHire = v['can_hire'] == true;
    final label = _move ? 'Hire · ${r != null ? _rwf(v['total_rwf']) : ''}' : r != null ? 'Take this taxi · ${_rwf(v['total_rwf'])}' : 'Take this taxi';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Opacity(
        opacity: canHire ? 1 : 0.7,
        child: Panel(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: _DriverBadge(driver: _map(v['driver']))),
              const SizedBox(width: 8),
              _NowBadge(now: _s(v['now']), label: _s(v['now_label'])),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              Icon(Icons.schedule_rounded, size: 14, color: K.stone500),
              const SizedBox(width: 4),
              Expanded(child: Text('${_meters(v['distance_to_pickup_m'])} away${canHire ? ' · about ${_i(v['minutes_away'])} min' : ''}', style: kText(12, color: K.stone600))),
              if (canHire)
                FilledButton(onPressed: () => _pick(v), child: Text(label))
              else
                Text(v['now'] == 'off_duty' ? 'Not working now' : 'Busy', style: kText(12, weight: FontWeight.w800, color: K.stone400)),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// Confirm and pay: the mobile money number, then the booking screen.
/// Pops the booking id, or 'gone' when the vehicle was just taken.
class _HireSheet extends StatefulWidget {
  const _HireSheet({
    required this.service,
    required this.kind,
    required this.vehicle,
    required this.result,
    required this.pickup,
    required this.dropoff,
    required this.when,
    this.loaders,
    this.items,
  });
  final String service;
  final String kind;
  final Json vehicle;
  final Json result;
  final TaxiPlace pickup;
  final TaxiPlace dropoff;
  final String when;
  final int? loaders;
  final String? items;

  @override
  State<_HireSheet> createState() => _HireSheetState();
}

class _HireSheetState extends State<_HireSheet> {
  late final _phone = TextEditingController(text: context.read<CustomerSession>().phone);
  bool _busy = false;

  bool get _move => widget.service == 'move';

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  Future<void> _pay() async {
    setState(() => _busy = true);
    try {
      final booking = await context.read<TaxiApi>().hire(
            service: widget.service,
            kind: widget.kind,
            driverId: _s(_map(widget.vehicle['driver'])['id']),
            pickup: widget.pickup,
            dropoff: widget.dropoff,
            phone: _phone.text.trim(),
            when: widget.when,
            loaders: widget.loaders,
            items: widget.items,
          );
      if (!mounted) return;
      final paymentError = booking['payment_error'];
      showMarketSnack(
        context,
        paymentError != null
            ? '$paymentError'
            : _move
                ? 'Paid. The driver now accepts your move.'
                : booking['status'] == 'confirmed'
                    ? 'Booked. Your taxi is coming.'
                    : 'Approve the payment on your phone.',
      );
      Navigator.pop(context, _s(booking['id']));
    } catch (e) {
      if (!mounted) return;
      showMarketSnack(context, _message(e));
      if (e is ApiException && e.code == 'VEHICLE_NOT_AVAILABLE') Navigator.pop(context, 'gone');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.result;
    final v = widget.vehicle;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(18, 18, 18, 18 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Text(_move ? 'Hire this ${widget.kind}' : 'Take this taxi', style: kText(18, weight: FontWeight.w900)),
        const SizedBox(height: 10),
        _DriverBadge(driver: _map(v['driver'])),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: K.stone100, borderRadius: BorderRadius.circular(16)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _row(_move ? 'Pick up from' : 'Pickup', widget.pickup.address.isEmpty ? 'Your point' : widget.pickup.address),
            _row(_move ? 'Deliver to' : 'Drop-off', widget.dropoff.address.isEmpty ? 'Your point' : widget.dropoff.address),
            if (_move) _row('When', r['when'] == 'now' ? 'Now' : _time(r['when'])),
            if (_move && _i(r['loaders']) > 0) _row('Loaders', '${_i(r['loaders'])}'),
            if (_move && (widget.items ?? '').isNotEmpty) _row('Items', widget.items!),
            const Divider(),
            _row('You pay', _rwf(v['total_rwf']), strong: true),
          ]),
        ),
        const SizedBox(height: 10),
        Text(
          _move
              ? 'You pay in the app now. The driver accepts the job (or you are refunded). Cancelling is free until the driver is on the way.'
              : 'You pay in the app now. KitchenLink pays the driver after the trip, and refunds you if the driver cancels. Cancelling is free until the driver is on the way.',
          style: kText(12, color: K.stone500),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _phone,
          keyboardType: TextInputType.phone,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: trn('Mobile money number'), hintText: '07XXXXXXXX'),
        ),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Back'))),
          const SizedBox(width: 8),
          Expanded(
            flex: 2,
            child: FilledButton(
              onPressed: _busy || _phone.text.trim().length < 10 ? null : _pay,
              child: Text(_busy ? 'Booking…' : 'Pay ${_rwf(v['total_rwf'])}'),
            ),
          ),
        ]),
      ]),
    );
  }
}

// ---------------------------------------------------------------- my rides

/// My rides: every ride is kept, current then past (finished, cancelled), for
/// Taxi, Ride and Move in/out. One list, refreshed together.
class _MyRides extends StatefulWidget {
  const _MyRides({this.service = ''});
  final String service;

  @override
  State<_MyRides> createState() => _MyRidesState();
}

const _finished = ['declined', 'cancelled', 'expired', 'completed', 'no_show', 'disputed'];

class _MyRidesState extends State<_MyRides> {
  Json? _all;
  Object? _error;
  Timer? _poll;
  late String _service = widget.service;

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
      final service = _service;
      final all = await api.bookings('all', service);
      if (mounted && service == _service) {
        setState(() {
          _all = all;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_all == null && _error != null) return Center(child: Notice(_message(_error!), tone: NoticeTone.warning));
    final bookings = _list(_all?['bookings']);
    final active = bookings.where((b) => !_finished.contains(b['status'])).toList();
    final past = bookings.where((b) => _finished.contains(b['status'])).toList();
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
        const _SafetyCard(),
        const SizedBox(height: 16),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final c in [(id: '', label: 'All'), for (final c in _categories) (id: c.id, label: c.label)])
            ChoiceChip(
              label: Text(c.label),
              selected: _service == c.id,
              showCheckmark: false,
              onSelected: (_) {
                setState(() {
                  _service = c.id;
                  _all = null;
                });
                _load();
              },
            ),
        ]),
        const SizedBox(height: 16),
        Text('Current', style: kText(16, weight: FontWeight.w900)),
        const SizedBox(height: 8),
        if (_all == null)
          const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
        else if (active.isEmpty)
          Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Nothing on the way', style: kText(15, weight: FontWeight.w800, color: K.gray900)),
              const SizedBox(height: 4),
              Text('Book a taxi, a ride or a vehicle for your move on the Taxi page.', style: kText(13, color: K.stone500)),
            ]),
          )
        else
          for (final b in active) _BookingRow(booking: b, onBack: _load),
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
              Expanded(flex: 3, child: j.isEmpty ? const SizedBox.shrink() : _DriverBadge(driver: _map(j['driver']))),
              const SizedBox(width: 8),
              Flexible(flex: 2, child: Align(alignment: Alignment.centerRight, child: Pill(_s(b['status_label']), background: const Color(0xFFFBEEE0), foreground: K.brown700))),
            ]),
            const SizedBox(height: 6),
            Text('${_s(_map(b['pickup'])['label'], 'Pickup')} → ${_s(_map(b['dropoff'])['label'], 'Drop-off')}', style: kText(13, weight: FontWeight.w700)),
            if (j.isNotEmpty)
              Text(
                '${_serviceLabel[_s(b['service'])] ?? 'Ride'} · ${_s(b['service'], 'ride') == 'ride' ? 'Leaves ${_time(j['departure_at'])} · ${_i(b['seats'])} ${_i(b['seats']) == 1 ? 'seat' : 'seats'}' : _time(b['created_at'])} · ${_rwf(b['total_rwf'])}',
                style: kText(12, color: K.stone500),
              ),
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
  'unpaid': 'Not paid yet',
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
    _schedule();
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  /// Every 4 s while the payment is on its way, then every 10 s.
  void _schedule() {
    final fast = _b?['status'] == 'pending_payment';
    _poll?.cancel();
    _poll = Timer.periodic(Duration(seconds: fast ? 4 : 10), (_) => _load());
  }

  Future<void> _load() async {
    try {
      final b = await context.read<TaxiApi>().booking(widget.bookingId);
      if (!mounted) return;
      final wasPending = _b?['status'] == 'pending_payment';
      setState(() => _b = b['booking'] is Map ? _map(b['booking']) : b);
      if (wasPending != (_b?['status'] == 'pending_payment')) _schedule();
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  TaxiApi get _api => context.read<TaxiApi>();

  Future<void> _pay() async {
    final b = _b!;
    final phone = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _PaymentSheet(amount: _i(b['total_rwf'])),
    );
    if (phone == null || !mounted) return;
    await _run(context, () => _api.pay(_s(b['id']), phone), done: 'Approve the payment on your phone.', then: _load);
  }

  Future<void> _cancel() async {
    final b = _b!;
    final fee = _i(b['cancellation_fee_rwf']);
    final reason = await _ask(context, fee > 0 ? 'Cancelling now costs ${_rwf(fee)} (it goes to the driver). Why are you cancelling?' : 'Why are you cancelling? (optional)');
    if (reason == null || !mounted) return;
    final hire = const ['taxi', 'move'].contains(_s(b['service']));
    await _run(context, () => _api.bookingAction(_s(b['id']), 'cancel', {'reason': reason}), done: hire ? 'Cancelled.' : 'Seat cancelled.', then: _load);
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
    final live = ['confirmed', 'driver_arriving', 'picked_up'].contains(status);
    final actions = [for (final a in (b['allowed_actions'] is List ? b['allowed_actions'] as List : const [])) '$a'];
    bool has(String a) => actions.contains(a);
    final pickup = _map(b['pickup']);
    final dropoff = _map(b['dropoff']);
    final driverAt = b['driver_location'] is Map ? _map(b['driver_location']) : null;
    final dispute = b['dispute'] is Map ? _map(b['dispute']) : null;
    final hire = const ['taxi', 'move'].contains(_s(b['service']));
    final move = j['move'] is Map ? _map(j['move']) : null;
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
              if (!hire) _row('Seats', '${_i(b['seats'])}'),
              if (move != null) _row('When', move['scheduled'] == true ? _time(move['at']) : 'Now'),
              if (move != null && _i(move['loaders']) > 0) _row('Loaders', '${_i(move['loaders'])}${_i(move['loaders_rwf']) > 0 ? ' · ${_rwf(move['loaders_rwf'])}' : ''}'),
              if (move != null && _s(move['items']).isNotEmpty) _row('Moving', _s(move['items'])),
              if (_n(b['distance_m']) > 0) _row('Distance', _meters(b['distance_m'])),
              const Divider(),
              _row('Fare', _rwf(b['total_rwf']), strong: true),
              if (_s(b['payment_method']).isNotEmpty) _row('Payment', _paymentLabel[_s(b['payment_status'])] ?? _s(b['payment_status'])),
              if (_i(b['fee_rwf']) > 0) _row('Fee kept', _rwf(b['fee_rwf'])),
              if (_i(b['refunded_rwf']) > 0) _row('Refund', _rwf(b['refunded_rwf'])),
              if (b['payment_status'] == 'pending')
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(onPressed: () => _run(context, () => _api.checkPayment(_s(b['id'])), then: _load), child: const Text('I approved it: check again')),
                ),
              if (status == 'pending_payment')
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Notice(
                    b['payment_status'] == 'pending'
                        ? 'Approve the payment on your phone. Your seat is booked as soon as it arrives.'
                        : 'Pay to keep your seat: unpaid seats are freed after 15 minutes.',
                    tone: NoticeTone.info,
                  ),
                ),
              if (status == 'confirmed') Padding(padding: const EdgeInsets.only(top: 6), child: Notice('Your seat is booked.', tone: NoticeTone.success)),
              if (dispute != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Notice('Dispute: ${_s(dispute['reason'])}${_s(dispute['resolution']).isNotEmpty ? ' · Decision: ${_s(dispute['resolution'])}' : ' · KitchenLink is looking into it.'}', tone: NoticeTone.warning),
                ),
              if (_s(b['decline_reason']).isNotEmpty) Text("Driver's note: ${_s(b['decline_reason'])}", style: kText(12, color: K.stone500)),
              if (_s(b['cancel_reason']).isNotEmpty) Text('Reason: ${_s(b['cancel_reason'])}', style: kText(12, color: K.stone500)),
              if (_s(j['notes']).isNotEmpty) Text("Driver's notes: ${_s(j['notes'])}", style: kText(12, color: K.stone500)),
              if (move != null) ...[const SizedBox(height: 10), _MovePhoto(booking: b, move: move, onDone: _load)],
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 8, children: [
                if (has('pay')) FilledButton(onPressed: _pay, child: Text('Pay ${_rwf(b['total_rwf'])}')),
                if (has('rate')) FilledButton(onPressed: () => _rate(b), child: const Text('Rate your driver')),
                if (has('cancel'))
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(foregroundColor: K.red500),
                    onPressed: _cancel,
                    child: Text('${hire ? 'Cancel' : 'Cancel my seat'}${_i(b['cancellation_fee_rwf']) > 0 ? ' (${_rwf(b['cancellation_fee_rwf'])} fee)' : ''}'),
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
                if (_s(b['driver_phone']).isNotEmpty)
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFF059669)),
                    onPressed: () => launchUrl(Uri(scheme: 'tel', path: _s(b['driver_phone']))),
                    icon: const Icon(Icons.phone_in_talk_rounded, size: 18),
                    label: const Text('Call the driver'),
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

/// MOVE IN/OUT: a photo of the things to move, so the driver knows what to expect.
class _MovePhoto extends StatefulWidget {
  const _MovePhoto({required this.booking, required this.move, required this.onDone});
  final Json booking;
  final Json move;
  final VoidCallback onDone;

  @override
  State<_MovePhoto> createState() => _MovePhotoState();
}

class _MovePhotoState extends State<_MovePhoto> {
  bool _busy = false;

  Future<void> _upload() async {
    final picked = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['jpg', 'jpeg', 'png', 'webp']);
    if (picked.isEmpty || !mounted) return;
    final file = picked.first;
    setState(() => _busy = true);
    final bytes = await file.readAsBytes();
    if (!mounted) return;
    await _run(context, () => context.read<TaxiApi>().itemsPhoto(_s(widget.booking['id']), file.name, bytes), done: 'Photo added: your driver can see it.', then: widget.onDone);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final photo = context.read<CustomerApi>().media(_s(widget.move['items_photo_url']));
    final open = const ['pending_payment', 'confirmed', 'driver_arriving'].contains(_s(widget.booking['status']));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (photo != null && photo.isNotEmpty)
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Image.network(photo, height: 180, width: double.infinity, fit: BoxFit.cover, semanticLabel: trn('What you are moving'), errorBuilder: (_, _, _) => const SizedBox.shrink()),
        ),
      if (open)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: OutlinedButton.icon(
            onPressed: _busy ? null : _upload,
            icon: const Icon(Icons.photo_camera_outlined, size: 18),
            label: Text(_busy ? 'Sending…' : photo != null && photo.isNotEmpty ? 'Change the photo of your things' : 'Add a photo of your things'),
          ),
        ),
    ]);
  }
}

/// Mobile money, held by KitchenLink until the ride ends. Pops the phone number.
class _PaymentSheet extends StatefulWidget {
  const _PaymentSheet({required this.amount});
  final int amount;

  @override
  State<_PaymentSheet> createState() => _PaymentSheetState();
}

class _PaymentSheetState extends State<_PaymentSheet> {
  // Starts with the account's number, like food checkout; the rider can change it.
  late final _phone = TextEditingController(text: context.read<CustomerSession>().phone);

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(18, 18, 18, 18 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text('Pay for your seat', style: kText(18, weight: FontWeight.w900)),
          const SizedBox(height: 4),
          Text('The price is set by distance, like delivery. You pay in the app now; KitchenLink pays the driver after the ride, and refunds you if the driver cancels.', style: kText(13, color: K.stone600)),
          const SizedBox(height: 12),
          TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: trn('Mobile money number'), hintText: '07XXXXXXXX'),
          ),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: _phone.text.trim().length >= 10 ? () => Navigator.pop(context, _phone.text.trim()) : null,
            child: Text('Pay ${_rwf(widget.amount)}'),
          ),
        ]),
      );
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
      Text('Share your free seats on a trip you are making, or take Taxi and Move in/out hires.', style: kText(13, color: K.stone500)),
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
            Text('Send a photo of your licence and your car details. KitchenLink checks them before you can take passengers.', style: kText(13, color: K.stone500)),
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
            Text('We check your licence and your car before you can take passengers. You will get a notification.', style: kText(13, color: K.stone500)),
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
    final kind = _s(vehicle['kind'], 'car');
    final service = _s(driver['service'], kind == 'car' ? 'ride' : 'move');
    final ride = service == 'ride';
    final empty = ride
        ? 'Post a ride you are making: passengers see it on the Taxi page and book a seat.'
        : service == 'taxi'
            ? 'Go on duty: customers near you see your taxi and hire it.'
            : 'Go on duty: customers moving house see your vehicle and book it.';
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
        ...intro,
        Notice(
          'Verified driver · ${_serviceLabel[service]} · ${_kindLabel(kind)} · ${[_s(vehicle['make']), _s(vehicle['model'])].where((x) => x.isNotEmpty).join(' ')} · ${_s(vehicle['plate_number'])}',
          tone: NoticeTone.success,
        ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: OutlinedButton.icon(onPressed: () => _open(const _EarningsScreen()), icon: const Icon(Icons.account_balance_wallet_outlined), label: const Text('My earnings'))),
          if (ride) ...[
            const SizedBox(width: 8),
            Expanded(child: FilledButton.icon(onPressed: () => _open(const _JourneyFormScreen()), icon: const Icon(Icons.add_rounded), label: const Text('Offer a ride'))),
          ],
        ]),
        const SizedBox(height: 12),
        if (ride) _TaxiSwitch(driver: driver, onChanged: _load) else _Availability(driver: driver, onChanged: _load),
        const SizedBox(height: 12),
        SegmentedButton<String>(
          segments: [ButtonSegment(value: 'upcoming', label: Text(ride ? 'Upcoming' : 'My jobs')), const ButtonSegment(value: 'past', label: Text('Past'))],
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
              _scope == 'upcoming' ? '${ride ? 'No journeys yet' : 'No jobs yet'}. $empty' : 'No past journeys.',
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
                    Text(
                      '${_s(j['service']).isNotEmpty && j['service'] != 'ride' ? '${_serviceLabel[_s(j['service'])] ?? ''}: ' : ''}${_s(_map(j['origin'])['address'], 'Start')} → ${_s(_map(j['destination'])['address'], 'Destination')}',
                      style: kText(14, weight: FontWeight.w800),
                    ),
                    if (_s(j['service']).isNotEmpty && j['service'] != 'ride')
                      Text(
                        '${_time(_map(j['move'])['at'] ?? j['created_at'])} · hired by a customer · ${_s(j['status'])}${_i(_map(j['move'])['loaders']) > 0 ? ' · ${_i(_map(j['move'])['loaders'])} loaders' : ''}',
                        style: kText(12, color: K.stone500),
                      )
                    else
                      Text(
                        '${_time(j['departure_at'])} · ${_i(j['seats_available'])}/${_i(j['seats_total'])} seats free${j['price_per_seat_rwf'] != null ? ' · ${_rwf(j['price_per_seat_rwf'])} a seat the whole way' : ''} · ${_s(j['status'])}',
                        style: kText(12, color: K.stone500),
                      ),
                    if (j['move'] is Map && _map(j['move'])['accepted'] != true && j['status'] != 'cancelled')
                      Text('New job: open it to accept', style: kText(12, weight: FontWeight.w900, color: const Color(0xFFB45309))),
                    if (_i(j['passengers_booked']) > 0 || _i(j['passengers_paying']) > 0)
                      Text('${_i(j['passengers_booked'])} booked${_i(j['passengers_paying']) > 0 ? ' · ${_i(j['passengers_paying'])} paying' : ''}', style: kText(12, weight: FontWeight.w800, color: K.brown700)),
                  ]),
                ),
              ),
            ),
      ]),
    );
  }
}

/// TAXI and MOVE IN/OUT: on duty, customers see you as Available (or In use
/// while on a job); off duty, a taxi stays listed as Off duty. The position goes
/// with it, and again every minute while this screen is open (no background
/// location); a taxi without a fresh position is shown at its stage.
class _Availability extends StatefulWidget {
  const _Availability({required this.driver, required this.onChanged});
  final Json driver;
  final VoidCallback onChanged;

  @override
  State<_Availability> createState() => _AvailabilityState();
}

class _AvailabilityState extends State<_Availability> {
  bool _busy = false;
  Timer? _timer;

  bool get _on => (widget.driver['on_duty'] ?? widget.driver['available']) == true;
  bool get _taxi => widget.driver['service'] == 'taxi';

  @override
  void initState() {
    super.initState();
    _keepFresh();
  }

  @override
  void didUpdateWidget(covariant _Availability old) {
    super.didUpdateWidget(old);
    _keepFresh();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _keepFresh() {
    if (!_on) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    _timer ??= Timer.periodic(const Duration(minutes: 1), (_) async {
      final p = await currentPosition();
      if (p == null || !mounted) return;
      try {
        await context.read<TaxiApi>().setAvailability(true, (lat: p.lat, lng: p.lng));
      } catch (_) {}
    });
  }

  Future<void> _set(bool next) async {
    setState(() => _busy = true);
    try {
      ({double lat, double lng})? point;
      if (next) {
        final p = await currentPosition();
        // A taxi with a stage can go on duty without sharing its location.
        if (p == null && !(_taxi && widget.driver['stage'] != null)) throw 'Allow location so customers near you can find you.';
        if (p != null) point = (lat: p.lat, lng: p.lng);
      }
      if (!mounted) return;
      await context.read<TaxiApi>().setAvailability(next, point);
      if (!mounted) return;
      showMarketSnack(context, next ? 'You are on duty.' : 'You are off duty.');
      widget.onChanged();
    } catch (e) {
      if (mounted) showMarketSnack(context, _message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.driver;
    final on = _on;
    final kind = _s(_map(d['vehicle'])['kind'], 'car');
    final text = on
        ? (d['now'] == 'in_use'
            ? 'You are on a job: customers see your vehicle as In use until you finish it.'
            : 'Customers near you can hire you now. Keep this page open so your position stays fresh.')
        : _taxi
            ? 'Customers still see your taxi, marked Off duty. Go on duty to take hires.'
            : 'Go on duty when you can take moving jobs.';
    return Panel(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Icon(Icons.sensors_rounded, size: 20, color: on ? const Color(0xFF059669) : K.stone400),
                Text(_taxi ? 'Your taxi' : 'Move in/out · ${_kindLabel(kind)}', style: kText(14, weight: FontWeight.w800, color: K.gray900)),
                if (_s(d['now_label']).isNotEmpty) _NowBadge(now: _s(d['now']), label: _s(d['now_label'])),
              ]),
              const SizedBox(height: 4),
              Text(text, style: kText(12, color: K.stone500)),
            ]),
          ),
          const SizedBox(width: 10),
          Semantics(
            toggled: on,
            child: FilledButton(
              style: FilledButton.styleFrom(backgroundColor: on ? const Color(0xFF059669) : K.stone100, foregroundColor: on ? Colors.white : K.gray900),
              onPressed: _busy ? null : () => _set(!on),
              child: Text(on ? 'On duty' : 'Off duty'),
            ),
          ),
        ]),
        if (_taxi) ...[const Divider(height: 20), _TaxiSwitch(driver: d, onChanged: widget.onChanged, inline: true)],
      ]),
    );
  }
}

/// A car drives for RIDE (posts its trips) or TAXI (always listed, hired on
/// demand from its stage). Ride drivers can become a taxi here, and back.
class _TaxiSwitch extends StatefulWidget {
  const _TaxiSwitch({required this.driver, required this.onChanged, this.inline = false});
  final Json driver;
  final VoidCallback onChanged;
  final bool inline;

  @override
  State<_TaxiSwitch> createState() => _TaxiSwitchState();
}

class _TaxiSwitchState extends State<_TaxiSwitch> {
  bool _open = false;
  bool _busy = false;
  late TaxiPlace? _stage = _placeOf(widget.driver['stage']);

  bool get _taxi => widget.driver['service'] == 'taxi';

  Future<void> _save({required String service, TaxiPlace? stage, required String done}) async {
    setState(() => _busy = true);
    try {
      await context.read<TaxiApi>().updateDriver(service: service, stage: stage);
      if (!mounted) return;
      showMarketSnack(context, done);
      setState(() => _open = false);
      widget.onChanged();
    } catch (e) {
      if (mounted) showMarketSnack(context, _message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_s(_map(widget.driver['vehicle'])['kind'], 'car') != 'car') return const SizedBox.shrink();
    final Widget content;
    if (!_open) {
      content = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.place_outlined, size: 18, color: K.brown700),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              _taxi ? 'Stage: ${_s(_map(widget.driver['stage'])['address'], 'not set')}' : 'You post the trips you make. Drive full time? Work as a taxi.',
              style: kText(12, color: K.stone600),
            ),
          ),
        ]),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 6, children: [
          OutlinedButton(onPressed: () => setState(() => _open = true), child: Text(_taxi ? 'Change my stage' : 'Work as a taxi')),
          if (_taxi) OutlinedButton(onPressed: _busy ? null : () => _save(service: 'ride', done: 'You now post rides.'), child: const Text('Go back to Ride')),
        ]),
      ]);
    } else {
      content = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _PlaceField(label: 'Your stage (where you wait for customers)', hint: 'e.g. Nyabugogo taxi park', value: _stage, allowMyLocation: true, onChanged: (p) => setState(() => _stage = p)),
        const SizedBox(height: 8),
        Wrap(alignment: WrapAlignment.end, spacing: 8, children: [
          TextButton(onPressed: () => setState(() => _open = false), child: const Text('Back')),
          FilledButton(
            onPressed: _busy || _stage == null ? null : () => _save(service: 'taxi', stage: _stage, done: _taxi ? 'Stage saved.' : 'You are now a taxi. Go on duty to take hires.'),
            child: Text(_taxi ? 'Save' : 'Work as a taxi'),
          ),
        ]),
      ]);
    }
    return widget.inline ? content : Panel(padding: const EdgeInsets.all(14), child: content);
  }
}

/// The driver application, kept short: how they drive (Ride, Taxi with its
/// stage, Move in/out), the vehicle (type, name, colour, plate, seats for a
/// car) and a photo of the driving licence. The name and phone come from the account.
class _DriverApplicationScreen extends StatefulWidget {
  const _DriverApplicationScreen({this.driver});
  final Json? driver;

  @override
  State<_DriverApplicationScreen> createState() => _DriverApplicationScreenState();
}

class _DriverApplicationScreenState extends State<_DriverApplicationScreen> {
  late final Json _d = widget.driver ?? const {};
  late final Json _car = _map(_d['vehicle']);
  late final _make = TextEditingController(text: [_s(_car['make']), _s(_car['model'])].where((x) => x.isNotEmpty).join(' '));
  late final _colour = TextEditingController(text: _s(_car['colour']));
  late final _plate = TextEditingController(text: _s(_car['plate_number']));
  late int _seats = _i(_car['seats']) > 0 ? _i(_car['seats']) : 3;
  late String _kind = _s(_car['kind'], 'car');
  late String _service = _s(_d['service'], _kind == 'car' ? 'ride' : 'move');
  late TaxiPlace? _stage = _placeOf(_d['stage']);
  final Map<String, (String, Uint8List)> _files = {};

  void _pickService(String service) => setState(() {
        _service = service;
        _kind = service == 'move' ? (_kind == 'car' ? 'pickup' : _kind) : 'car';
      });
  bool _busy = false;

  bool get _licenceSent => _list(_d['documents']).any((doc) => doc['kind'] == 'licence');
  bool get _hasLicence => _licenceSent || _files.containsKey('licence');

  Future<void> _pickLicence() async {
    final picked = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['jpg', 'jpeg', 'png', 'webp', 'pdf']);
    if (picked.isEmpty) return;
    final file = picked.first;
    final bytes = await file.readAsBytes();
    if (mounted) setState(() => _files['licence'] = (file.name, bytes));
  }

  Future<void> _send() async {
    if (_make.text.trim().isEmpty || _colour.text.trim().isEmpty || _plate.text.trim().isEmpty) {
      showMarketSnack(context, 'Fill in your car, its colour and its plate number.');
      return;
    }
    if (_service == 'taxi' && _stage == null) {
      showMarketSnack(context, 'Choose your stage: where you wait for customers.');
      return;
    }
    if (!_hasLicence) {
      showMarketSnack(context, 'Add a photo of your driving licence.');
      return;
    }
    setState(() => _busy = true);
    try {
      await context.read<TaxiApi>().applyDriver({
        'service': _service,
        if (_service == 'taxi' && _stage != null) 'stage': jsonEncode(TaxiApi.place(_stage!)),
        'vehicle': jsonEncode({
          'kind': _kind,
          'make': _make.text.trim(),
          'colour': _colour.text.trim(),
          'plate_number': _plate.text.trim(),
          if (_kind == 'car') 'seats': _seats,
        }),
      }, _files);
      if (!mounted) return;
      showMarketSnack(context, 'Sent. KitchenLink will check your licence.');
      Navigator.pop(context);
    } catch (e) {
      if (mounted) showMarketSnack(context, _message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    InputDecoration label(String text, [String? hint]) => InputDecoration(labelText: trn(text), hintText: hint);
    return MarketPage(
      title: 'Apply to drive',
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        if (_d['status'] == 'rejected') ...[Notice('KitchenLink asked for changes: ${_s(_d['rejection_reason'])}', tone: NoticeTone.warning), const SizedBox(height: 10)],
        Text('How will you drive?', style: kText(16, weight: FontWeight.w900)),
        const SizedBox(height: 8),
        for (final o in const [
          ('ride', 'Ride', 'Post the trips you make and share your free seats.'),
          ('taxi', 'Taxi', 'Drive full time: customers hire you on demand from your stage.'),
          ('move', 'Move in/out', 'A rifani, pickup or truck for moving house or office.'),
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _ChoiceCard(selected: _service == o.$1, title: o.$2, hint: o.$3, onTap: () => _pickService(o.$1)),
          ),
        const SizedBox(height: 8),
        Text('Your vehicle', style: kText(16, weight: FontWeight.w900)),
        const SizedBox(height: 8),
        if (_service == 'move') ...[
          DropdownButtonFormField<String>(
            key: ValueKey('kind-$_kind'),
            initialValue: _kind == 'car' ? 'pickup' : _kind,
            decoration: label('Type'),
            items: [for (final k in _moveKinds) DropdownMenuItem(value: k.id, child: Text(k.label))],
            onChanged: (v) => setState(() => _kind = v ?? 'pickup'),
          ),
          const SizedBox(height: 8),
        ],
        TextField(controller: _make, textCapitalization: TextCapitalization.words, decoration: label(_kind == 'car' ? 'Car' : 'Make and model', _kind == 'car' ? 'Toyota Corolla' : 'Isuzu Elf')),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: TextField(controller: _colour, textCapitalization: TextCapitalization.words, decoration: label('Colour', 'Silver'))),
          const SizedBox(width: 8),
          Expanded(child: TextField(controller: _plate, textCapitalization: TextCapitalization.characters, decoration: label('Plate number', 'RAB 123 C'))),
        ]),
        const SizedBox(height: 8),
        if (_kind == 'car')
          DropdownButtonFormField<int>(
            initialValue: _seats,
            decoration: label('Passenger seats'),
            items: [for (var n = 1; n <= 8; n++) DropdownMenuItem(value: n, child: Text('$n'))],
            onChanged: (v) => setState(() => _seats = v ?? 3),
          ),
        if (_service == 'taxi') ...[
          const SizedBox(height: 8),
          _PlaceField(label: 'Your stage (where you wait for customers)', hint: 'e.g. Nyabugogo taxi park', value: _stage, allowMyLocation: true, onChanged: (p) => setState(() => _stage = p)),
        ],
        const SizedBox(height: 16),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(_hasLicence ? Icons.check_circle_rounded : Icons.upload_file_rounded, color: _hasLicence ? const Color(0xFF15803D) : K.stone400),
          title: Text('Driving licence', style: kText(13, weight: FontWeight.w700)),
          subtitle: Text(_files['licence']?.$1 ?? (_licenceSent ? 'sent' : 'A photo or PDF. Only KitchenLink sees it.'), style: kText(11, color: K.stone500)),
          trailing: TextButton(onPressed: _pickLicence, child: Text(_files.containsKey('licence') ? 'Change' : 'Choose')),
        ),
        const SizedBox(height: 12),
        FilledButton(onPressed: _busy ? null : _send, child: Text(_busy ? 'Sending…' : widget.driver != null ? 'Send my changes' : 'Send for verification')),
      ]),
    );
  }
}

/// Offer a ride: where from and to (the road route is drawn), when and how many seats. Passengers pay by distance.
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
  final _notes = TextEditingController();
  Json? _route;
  String? _routeError;
  bool _busy = false;

  @override
  void dispose() {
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
        'notes': _notes.text.trim(),
        'publish': publish,
      });
      if (!mounted) return;
      showMarketSnack(context, publish ? 'Your ride is on the Taxi page.' : 'Saved as a draft.');
      Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => TaxiDriverJourneyScreen(journeyId: _s(journey['id']))));
    } catch (e) {
      if (mounted) showMarketSnack(context, _message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => MarketPage(
        title: 'Offer a ride',
        body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
          Text('Your ride shows on the Taxi page. Passengers book a seat and pay in the app.', style: kText(13, color: K.stone500)),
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
          DropdownButtonFormField<int>(
            initialValue: _seats,
            decoration: InputDecoration(labelText: trn('Free seats')),
            items: [for (var n = 1; n <= 8; n++) DropdownMenuItem(value: n, child: Text('$n'))],
            onChanged: (v) => setState(() => _seats = v ?? 3),
          ),
          const SizedBox(height: 8),
          Text("You don't set a price: each passenger pays by distance, like delivery, in the app. KitchenLink pays you after the ride (less the platform fee).", style: kText(12, color: K.stone500)),
          const SizedBox(height: 8),
          TextField(controller: _notes, maxLength: 500, maxLines: 2, decoration: InputDecoration(hintText: trn('Notes for passengers (luggage, music…)'))),
          const SizedBox(height: 8),
          FilledButton(onPressed: _busy || _route == null ? null : () => _submit(true), child: Text(_busy ? 'Saving…' : 'Publish')),
          const SizedBox(height: 8),
          OutlinedButton(onPressed: _busy || _route == null ? null : () => _submit(false), child: const Text('Save draft')),
        ]),
      );
}

const _actionLabel = {
  'cancel': 'Cancel seat',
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
  'unpaid': 'not paid yet',
  'refunded': 'refunded',
  'partly_refunded': 'partly refunded',
};

/// The driver's journey: the route, the passengers who booked, and the trip steps.
class TaxiDriverJourneyScreen extends StatefulWidget {
  const TaxiDriverJourneyScreen({super.key, required this.journeyId});
  final String journeyId;

  @override
  State<TaxiDriverJourneyScreen> createState() => _TaxiDriverJourneyScreenState();
}

class _TaxiDriverJourneyScreenState extends State<TaxiDriverJourneyScreen> {
  Json? _j;
  Object? _error;
  Timer? _poll;
  Timer? _gps;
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
      if (!mounted) return;
      setState(() {
        _j = journey;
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
        final needsReason = action == 'cancel';
        final reason = needsReason ? await _ask(context, 'Tell the passenger why (optional). They get all their money back.') : '';
        if (reason == null || !mounted) return;
        return _run(context, () => _api.bookingAction(id, action, needsReason ? {'reason': reason} : const {}), done: 'Done.', then: _load);
    }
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
    final active = bookings.where((b) => ['pending_payment', 'requested', 'accepted', 'confirmed', 'driver_arriving', 'picked_up'].contains(b['status'])).toList();
    final ended = bookings.where((b) => !active.contains(b)).toList();
    final origin = _map(j['origin']);
    final destination = _map(j['destination']);
    final hire = const ['taxi', 'move'].contains(_s(j['service']));
    final move = j['move'] is Map ? _map(j['move']) : null;
    final waitingAccept = move != null && move['accepted'] != true;
    final movePhoto = move == null ? null : context.read<CustomerApi>().media(_s(move['items_photo_url']));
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
              Text(
                '${hire ? (j['service'] == 'move' ? 'Move in/out: ' : 'Taxi: ') : ''}${_s(origin['address'], 'Start')} → ${_s(destination['address'], 'Destination')}',
                style: kText(15, weight: FontWeight.w900),
              ),
              if (hire) ...[
                Text('${_meters(j['route_distance_m'])} · a customer hired you', style: kText(12, color: K.stone500)),
                if (move != null)
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: K.stone100, borderRadius: BorderRadius.circular(16)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      _row('When', move['scheduled'] == true ? _time(move['at']) : 'Now'),
                      _row('Loaders', _i(move['loaders']) > 0 ? '${_i(move['loaders'])}' : 'None'),
                      if (_s(move['items']).isNotEmpty) _row('Moving', _s(move['items'])),
                      if (movePhoto != null && movePhoto.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Image.network(movePhoto, height: 180, fit: BoxFit.cover, semanticLabel: trn('What the customer is moving'), errorBuilder: (_, _, _) => const SizedBox.shrink()),
                          ),
                        ),
                    ]),
                  ),
                if (waitingAccept && status == 'published')
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Notice('New moving job: accept it, or refuse it (the customer is refunded). Not accepted in time, it is cancelled for you.', tone: NoticeTone.warning),
                  ),
                const SizedBox(height: 6),
                Text('Start when the customer has paid, go to the pickup, take their code, and finish at the drop-off. KitchenLink pays you after the trip.', style: kText(12, color: K.stone500)),
              ] else ...[
                Text(
                  '${_time(j['departure_at'])} · ${_meters(j['route_distance_m'])} · ${_i(j['seats_available'])}/${_i(j['seats_total'])} seats free',
                  style: kText(12, color: K.stone500),
                ),
                Text(
                  '${j['price_per_seat_rwf'] != null ? 'A seat the whole way: ${_rwf(j['price_per_seat_rwf'])}. ' : ''}KitchenLink prices each passenger by distance, like delivery, and pays you after the ride.',
                  style: kText(12, color: K.stone500),
                ),
              ],
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 8, children: [
                if (actions.contains('publish')) FilledButton(onPressed: () => _run(context, () => _api.publishJourney(widget.journeyId), done: 'Your ride is on the Taxi page.', then: _load), child: const Text('Publish')),
                if (actions.contains('accept'))
                  FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFF059669)),
                    onPressed: () => _run(context, () => _api.acceptJourney(widget.journeyId), done: 'Job accepted: the customer is told.', then: _load),
                    child: const Text('Accept this job'),
                  ),
                if (status == 'published' && !waitingAccept)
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
                    child: Text(hire ? 'Refuse this job' : 'Cancel journey'),
                  ),
              ]),
              if (status == 'in_progress')
                Padding(padding: const EdgeInsets.only(top: 6), child: Text('Sharing your position with your passengers while this screen is open.', style: kText(12, color: const Color(0xFF15803D)))),
            ]),
          ),
          const SizedBox(height: 12),
          TaxiRouteMap(
            route: j['route'] is List ? j['route'] as List : null,
            points: [
              if (origin['latitude'] is num) (lat: _n(origin['latitude']).toDouble(), lng: _n(origin['longitude']).toDouble(), emoji: 'A', color: const Color(0xFF2B1206)),
              if (destination['latitude'] is num) (lat: _n(destination['latitude']).toDouble(), lng: _n(destination['longitude']).toDouble(), emoji: 'B', color: const Color(0xFFB5652B)),
              for (final b in active)
                if (_map(b['pickup'])['latitude'] is num)
                  (
                    lat: _n(_map(b['pickup'])['latitude']).toDouble(),
                    lng: _n(_map(b['pickup'])['longitude']).toDouble(),
                    emoji: '●',
                    color: b['status'] == 'pending_payment' ? const Color(0xFFD97706) : const Color(0xFF15803D),
                  ),
            ],
          ),
          const SizedBox(height: 16),
          Text('Passengers', style: kText(16, weight: FontWeight.w900)),
          const SizedBox(height: 8),
          if (active.isEmpty) Text('Nobody has booked yet. Passengers see your ride on the Taxi page.', style: kText(13, color: K.stone500)),
          for (final b in active) _passenger(b),
          for (final b in ended.where((b) => b['allowed_actions'] is List && (b['allowed_actions'] as List).isNotEmpty)) _passenger(b),
          if (ended.isNotEmpty) Text('${ended.length} ended booking${ended.length == 1 ? '' : 's'} (cancelled or not paid in time).', style: kText(12, color: K.stone400)),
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
                '${_s(p['name'], 'Passenger')}${p['rating'] != null ? ' ★${p['rating']}' : ''} · ${_i(b['seats'])} ${_i(b['seats']) == 1 ? 'seat' : 'seats'} · ${_rwf(b['total_rwf'])}',
                style: kText(13, weight: FontWeight.w800),
              ),
            ),
            Pill(_s(b['status_label']), background: const Color(0xFFFBEEE0), foreground: K.brown700),
          ]),
          Text(
            'Pickup: ${_s(_map(b['pickup'])['label'], 'their point')} · Drop-off: ${_s(_map(b['dropoff'])['label'], 'their point')}${_n(b['distance_m']) > 0 ? ' · ${_meters(b['distance_m'])}' : ''}',
            style: kText(12, color: K.stone500),
          ),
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
              a == 'pick_up' || a == 'drop_off'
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
