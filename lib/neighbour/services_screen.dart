import 'dart:async';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart' show FilteringTextInputFormatter, LengthLimitingTextInputFormatter;

import '../api/api_client.dart' show ApiException, Json;
import '../client/gps.dart' as gps;
import '../design/tokens.dart';
import '../i18n/kl_text.dart';
import '../i18n/language.dart';
import 'conversation_screen.dart' show NbConversationScreen;
import 'neighbour_api.dart';
import 'neighbour_ui.dart';
import 'service_menu_parts.dart';

part 'services_mine.dart';
part 'car_rental.dart';

/// MY NEIGHBOUR → NEARBY SERVICES (the website's NeighbourServicesPage).
/// People book a barber, a salon, laundry, a car wash, home cleaning or a
/// massage near them (or any service a provider added), pick a free time and
/// pay by mobile money in the app. Providers list their services with a fixed
/// price, how long it takes, where and when they work. The server decides the
/// free times, fees and refunds; these screens show what it returns.
class NbServicesScreen extends StatefulWidget {
  const NbServicesScreen({super.key, required this.api, this.phone = '', this.here, this.initialTab, this.initialCategory = '', this.mineCars = false, this.initialBooking = '', this.initialService = '', this.initialVehicle = ''});
  final NeighbourApi api;

  /// Where it opens (the website's `?tab=`, `?cat=car_rental` and `?mine=cars`):
  /// the taxi page's "Rent a car" opens Find on Car rental, "List a car" My cars.
  final String? initialTab;
  final String initialCategory;
  final bool mineCars;

  /// A booking to open at once (a notification's `?booking=`).
  final String initialBooking;
  /// Opens straight on this service's or this rental car's sheet (a search result's link).
  final String initialService;
  final String initialVehicle;

  /// The person's mobile money number, filled in for them (they can change it).
  final String phone;

  /// Where the person is, when known (nearest services first).
  final ({double lat, double lng})? here;

  @override
  State<NbServicesScreen> createState() => _NbServicesScreenState();
}

const _tabs = [('find', 'Find'), ('bookings', 'Bookings'), ('mine', 'My services'), ('earnings', 'Earnings')];

class _NbServicesScreenState extends State<NbServicesScreen> {
  late String _tab = _tabs.any((t) => t.$1 == widget.initialTab) ? widget.initialTab! : 'find';
  late bool _mineCars = widget.mineCars;
  late String _findCategory = widget.initialCategory;

  @override
  void initState() {
    super.initState();
    if (widget.initialBooking.isNotEmpty) {
      _tab = 'bookings';
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) showNbBooking(context, api: widget.api, id: widget.initialBooking, phone: widget.phone);
      });
    } else if (widget.initialService.isNotEmpty || widget.initialVehicle.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        final bookingId = await showModalBottomSheet<String>(
          context: context,
          isScrollControlled: true,
          showDragHandle: true,
          builder: (_) => widget.initialService.isNotEmpty
              ? _ServiceSheet(api: widget.api, id: widget.initialService, phone: widget.phone)
              : _VehicleSheet(api: widget.api, id: widget.initialVehicle, phone: widget.phone),
        );
        if (mounted && bookingId != null && bookingId.isNotEmpty) _openBooking(bookingId);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    return Scaffold(
      backgroundColor: c.canvas,
      appBar: AppBar(title: const Text('Nearby services')),
      body: SafeArea(
        top: false,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text('Book a time, pay in the app, and show your code when it is done.', style: KLType.caption(c.inkSecondary)),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(color: c.fill, borderRadius: BorderRadius.circular(16)),
              child: Row(children: [
                for (final (key, label) in _tabs)
                  Expanded(
                    child: Semantics(
                      selected: _tab == key,
                      button: true,
                      child: Material(
                        color: _tab == key ? c.surface : Colors.transparent,
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => setState(() => _tab = key),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 9),
                            child: Text(label,
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _tab == key ? c.ink : c.inkSecondary)),
                          ),
                        ),
                      ),
                    ),
                  ),
              ]),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: switch (_tab) {
              'bookings' => _BookingsList(api: widget.api, phone: widget.phone),
              'mine' => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  // My services and My cars (car rental): the same place a provider manages what they offer.
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                    child: Row(children: [
                      NbChip(key: const ValueKey('mine-services'), label: 'Services', selected: !_mineCars, onTap: () => setState(() => _mineCars = false)),
                      const SizedBox(width: 6),
                      NbChip(key: const ValueKey('mine-cars'), label: 'My cars', selected: _mineCars, onTap: () => setState(() => _mineCars = true)),
                    ]),
                  ),
                  Expanded(child: _mineCars ? _MyFleet(api: widget.api) : _MyServices(api: widget.api)),
                ]),
              'earnings' => _Earnings(api: widget.api, phone: widget.phone),
              _ => _FindServices(
                  api: widget.api,
                  phone: widget.phone,
                  here: widget.here,
                  initialCategory: _findCategory,
                  onCategory: (key) => _findCategory = key,
                  onBooked: (id) => _openBooking(id),
                  onAddService: () => setState(() {
                    _tab = 'mine';
                    _mineCars = false;
                  }),
                  onListCar: () => setState(() {
                    _tab = 'mine';
                    _mineCars = true;
                  }),
                ),
            },
          ),
        ]),
      ),
    );
  }

  Future<void> _openBooking(String id) async {
    setState(() => _tab = 'bookings');
    await showNbBooking(context, api: widget.api, id: id, phone: widget.phone);
  }
}

String nbRwf(Object? n) {
  final value = nbInt(n);
  final text = value.abs().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  return 'RWF ${value < 0 ? '-' : ''}$text';
}

const _dayNames = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];

String _durationText(int minutes) {
  if (minutes < 60) return '$minutes min';
  final h = minutes ~/ 60;
  final m = minutes % 60;
  return m > 0 ? '$h h $m min' : '$h h';
}

/// Rwanda time (UTC+2), whatever the phone's clock says.
({String date, String time, int day}) _rwanda(DateTime utc) {
  final d = utc.toUtc().add(const Duration(hours: 2));
  String two(int n) => n.toString().padLeft(2, '0');
  return (date: '${d.year}-${two(d.month)}-${two(d.day)}', time: '${two(d.hour)}:${two(d.minute)}', day: d.weekday % 7);
}

String _whenText(Object? iso) {
  final parsed = DateTime.tryParse(nbStr(iso));
  if (parsed == null) return '';
  final r = _rwanda(parsed);
  final parts = r.date.split('-');
  return '${tr(_dayNames[r.day])} ${int.parse(parts[2])}/${int.parse(parts[1])} ${tr('at')} ${r.time}';
}

String _hours(List<Json> hours) {
  if (hours.isEmpty) return '';
  final byTime = <String, List<int>>{};
  for (final h in hours) {
    byTime.putIfAbsent('${nbStr(h['open'])}–${nbStr(h['close'])}', () => []).add(nbInt(h['day']));
  }
  return byTime.entries.map((e) => '${(e.value..sort()).map((d) => tr(_dayNames[d])).join(', ')} ${e.key}').join(' · ');
}

const _statusLabel = {
  'quote_requested': 'Waiting for a price',
  'quoted': 'Price sent',
  'requested': 'Waiting for the owner',
  'active': 'Car out',
  'returned': 'Car returned',
  'pending_payment': 'Waiting for payment',
  'confirmed': 'Confirmed',
  'completed': 'Done',
  'cancelled': 'Cancelled',
  'expired': 'Not paid in time',
};

IconData _categoryIcon(String key) => switch (key) {
      'barbershop' => Icons.content_cut_rounded,
      'beauty_salon' => Icons.auto_awesome_outlined,
      'laundry' => Icons.local_laundry_service_outlined,
      'car_wash' => Icons.local_car_wash_outlined,
      'home_cleaning' => Icons.cleaning_services_outlined,
      'spa_massage' => Icons.spa_outlined,
      _ => Icons.build_outlined,
    };

class _StatusPill extends StatelessWidget {
  const _StatusPill(this.status);
  final String status;

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final (bg, fg) = switch (status) {
      'pending_payment' || 'quote_requested' || 'quoted' || 'requested' || 'returned' => (c.warningSoft, c.warning),
      'confirmed' || 'active' => (c.successSoft, c.success),
      'cancelled' => (c.dangerSoft, c.danger),
      _ => (c.fill, c.inkSecondary),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
      child: Text(_statusLabel[status] ?? status, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: fg)),
    );
  }
}

Widget _errorText(BuildContext context, String text) =>
    text.isEmpty ? const SizedBox.shrink() : Padding(padding: const EdgeInsets.only(top: 6), child: Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: nbColors(context).danger)));

Future<void> _message(BuildContext context, NeighbourApi api, String handle, void Function(String) onError) async {
  try {
    final data = await api.open(handle);
    final id = nbStr(nbMap(data['conversation'])['id']);
    if (context.mounted) await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => NbConversationScreen(api: api, id: id)));
  } catch (e) {
    onError(nbError(e));
  }
}

/* --------------------------------- find --------------------------------- */

class _FindServices extends StatefulWidget {
  const _FindServices({required this.api, required this.phone, required this.here, required this.onBooked, this.onAddService, this.onListCar, this.initialCategory = '', this.onCategory});
  final NeighbourApi api;
  final String phone;
  final ({double lat, double lng})? here;
  final ValueChanged<String> onBooked;

  /// "Add another service": opens My services, where services are added.
  final VoidCallback? onAddService;

  /// Car rental's "List a car": opens My services → My cars.
  final VoidCallback? onListCar;

  /// The category it opens on (`car_rental` from the taxi page), and each new pick.
  final String initialCategory;
  final ValueChanged<String>? onCategory;

  @override
  State<_FindServices> createState() => _FindServicesState();
}

class _FindServicesState extends State<_FindServices> {
  Json? _cats;
  late String _category = widget.initialCategory;
  String _categoryName = '';
  final _q = TextEditingController();
  Timer? _debounce;
  int _page = 1;
  Json? _data;
  String _error = '';
  int _seq = 0;
  late ({double lat, double lng})? _here = widget.here;
  bool _locating = false;

  @override
  void initState() {
    super.initState();
    widget.api.serviceCategories().then((d) {
      if (mounted) setState(() => _cats = d);
    }).catchError((_) {});
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_category == 'car_rental') return; // car rental lists its cars itself
    final seq = ++_seq;
    final q = _q.text.trim();
    try {
      final data = await widget.api.services(
        category: _category.isEmpty ? null : _category,
        categoryName: _category == 'other' ? _categoryName : null,
        q: q.isEmpty ? null : q,
        lat: _here?.lat,
        lng: _here?.lng,
        page: _page,
      );
      if (mounted && seq == _seq) {
        setState(() {
          _data = data;
          _error = '';
        });
      }
    } catch (e) {
      if (mounted && seq == _seq) setState(() => _error = nbError(e));
    }
  }

  void _pick(String key, String name) {
    setState(() {
      final same = _category == key && _categoryName == name;
      _category = same ? '' : key;
      _categoryName = same ? '' : name;
      _page = 1;
    });
    widget.onCategory?.call(_category);
    _load();
  }

  Future<void> _locate() async {
    setState(() => _locating = true);
    final p = await gps.currentPosition();
    if (!mounted) return;
    setState(() {
      _locating = false;
      if (p != null) _here = (lat: p.lat, lng: p.lng);
    });
    if (p == null) {
      nbSnack(context, 'Could not get your location. Allow location access and try again.');
    } else {
      _load();
    }
  }

  Widget _tile(BuildContext context, String cat, String name, IconData icon, {Key? key}) {
    final c = nbColors(context);
    final on = _category == cat;
    return Semantics(
      key: key,
      selected: on,
      button: true,
      child: Material(
        color: on ? c.warningSoft : c.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: on ? c.primary : c.line)),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _pick(cat, ''),
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, size: 22, color: const Color(0xFF8A5332)),
              const SizedBox(height: 4),
              Text(name, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, height: 1.15, fontWeight: FontWeight.w700, color: c.ink)),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final categories = nbList(_cats?['categories']);
    final others = nbList(_cats?['other_categories']);
    final services = nbList(_data?['services']);
    final meta = nbMap(_data?['meta']);
    final hasMore = _page * (nbInt(meta['limit']) == 0 ? 20 : nbInt(meta['limit'])) < nbInt(meta['total']);
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.fromLTRB(12, 4, 12, 24), children: [
        LayoutBuilder(builder: (context, box) {
          final columns = box.maxWidth >= 560 ? 6 : 3;
          return GridView.count(
            crossAxisCount: columns,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 1.15,
            children: [
              for (final cat in categories) _tile(context, nbStr(cat['key']), nbStr(cat['name']), _categoryIcon(nbStr(cat['key']))),
              // Car rental: its own browse, booking and fleet (CAR_RENTAL.md), shown while KitchenLink has it on.
              if (nbMap(_cats?['car_rental'])['enabled'] == true) _tile(context, 'car_rental', 'Car rental', Icons.directions_car_rounded, key: const ValueKey('category-car-rental')),
            ],
          );
        }),
        if (_category == 'car_rental') ...[
          const SizedBox(height: 10),
          _CarRentalFind(api: widget.api, phone: widget.phone, here: _here, onBooked: widget.onBooked, onListCar: widget.onListCar ?? () {}),
        ] else ...[
        if (others.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text('Other services:', style: KLType.caption(c.inkSecondary)),
            for (final o in others) NbChip(label: nbStr(o['name']), selected: _category == 'other' && _categoryName == nbStr(o['name']), onTap: () => _pick('other', nbStr(o['name']))),
          ]),
        ],
        const SizedBox(height: 10),
        NbSearchField(
          controller: _q,
          hint: 'Search services or places',
          onChanged: (_) {
            _debounce?.cancel();
            _debounce = Timer(const Duration(milliseconds: 350), () {
              setState(() => _page = 1);
              _load();
            });
          },
        ),
        ServiceCurrencyPicker(currencies: [...nbList(_data?['currencies']).map(nbMap)]),
        if (_here == null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _locating ? null : _locate,
              icon: const Icon(Icons.my_location_rounded, size: 16),
              label: Text(_locating ? 'Finding you…' : 'Show the nearest first'),
            ),
          ),
        const SizedBox(height: 6),
        if (_error.isNotEmpty)
          Text(_error, style: KLType.body(c.danger))
        else if (_data == null)
          const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
        else if (services.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 32),
            child: Column(children: [
              Text('No services here yet', style: TextStyle(fontWeight: FontWeight.w800, color: c.ink)),
              const SizedBox(height: 4),
              Text('Do you offer one? Add it in My services.', style: KLType.caption(c.inkSecondary)),
            ]),
          )
        else ...[
          for (final s in services)
            _ServiceCard(
              api: widget.api,
              service: s,
              onOpen: () async {
                final bookingId = await showModalBottomSheet<String>(
                  context: context,
                  isScrollControlled: true,
                  showDragHandle: true,
                  builder: (_) => _ServiceSheet(api: widget.api, id: nbStr(s['id']), phone: widget.phone),
                );
                if (bookingId != null && bookingId.isNotEmpty) widget.onBooked(bookingId);
              },
            ),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            if (_page > 1)
              TextButton(onPressed: () {
                setState(() => _page--);
                _load();
              }, child: const Text('Previous'))
            else
              const SizedBox.shrink(),
            if (hasMore)
              TextButton(onPressed: () {
                setState(() => _page++);
                _load();
              }, child: const Text('More services')),
          ]),
        ],
        if (widget.onAddService != null) ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(
            key: const ValueKey('find-add-service'),
            onPressed: widget.onAddService,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              foregroundColor: c.ink,
              side: BorderSide(color: c.line, width: 1.5),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
            icon: const Icon(Icons.add_rounded, size: 20),
            label: const Text('Add another service', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ],
        ],
      ]),
    );
  }
}

class _ServiceCard extends StatelessWidget {
  const _ServiceCard({required this.api, required this.service, required this.onOpen, this.footer});
  final NeighbourApi api;
  final Json service;
  final VoidCallback onOpen;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final s = service;
    final provider = nbMap(s['provider']);
    final location = nbMap(s['location']);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: c.line)),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _ServiceThumb(api: api, service: s),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(nbStr(s['name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.ink)),
                Text.rich(
                  TextSpan(children: [
                    TextSpan(text: nbStr(s['category_label'])),
                    if (provider.isNotEmpty) TextSpan(text: ' · ${nbStr(provider['display_name'])}'),
                  ]),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: KLType.caption(c.inkSecondary),
                ),
                const SizedBox(height: 4),
                Wrap(spacing: 10, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  ServicePriceTag(service: s),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.schedule_rounded, size: 12, color: c.inkTertiary),
                    const SizedBox(width: 3),
                    Text(_durationText(nbInt(s['duration_minutes'])), style: KLType.caption(c.inkSecondary)),
                  ]),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.place_outlined, size: 12, color: c.inkTertiary),
                    const SizedBox(width: 3),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 180),
                      child: Text(
                        '${nbStr(location['label'])}${s['distance_km'] != null ? ' · ${s['distance_km']} km' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: KLType.caption(c.inkSecondary),
                      ),
                    ),
                  ]),
                ]),
                ?footer,
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}


/// The service's photo, else its category's icon.
class _ServiceThumb extends StatelessWidget {
  const _ServiceThumb({required this.api, required this.service});
  final NeighbourApi api;
  final Json service;

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final icon = Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(color: c.warningSoft, borderRadius: BorderRadius.circular(12)),
      child: Icon(_categoryIcon(nbStr(service['category'])), color: const Color(0xFF8A5332)),
    );
    final url = api.media(nbStr(service['image_url']));
    if (url == null || url.isEmpty) return icon;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Image.network(url, width: 52, height: 52, fit: BoxFit.cover, errorBuilder: (_, _, _) => icon),
    );
  }
}

/// A service: details, the customer's choices with the server's live price,
/// more services from the same provider, who serves them, a day, a free time
/// and the mobile money number (or, for a quotation, a request for a price).
/// Pops with the new booking's id.
class _ServiceSheet extends StatefulWidget {
  const _ServiceSheet({required this.api, required this.id, required this.phone});
  final NeighbourApi api;
  final String id;
  final String phone;

  @override
  State<_ServiceSheet> createState() => _ServiceSheetState();
}

class _ServiceSheetState extends State<_ServiceSheet> {
  Json? _data;
  String _loadError = '';
  String _day = '';
  List<Json>? _slots;
  String _slotError = '';
  String _slot = '';
  Json _selection = {};
  List<({Json service, Json selection})> _moreServices = [];
  List<Json> _others = [];
  bool _adding = false;
  String _member = '';
  Json? _price;
  String _priceError = '';
  bool _pricing = false;
  int _priceSeq = 0;
  Timer? _priceTimer;
  int? _slotMinutes;
  String _slotMember = '';
  late final _phone = TextEditingController(text: widget.phone);
  final _note = TextEditingController();
  bool _more = false;
  bool _busy = false;
  String _error = '';
  Timer? _slotTimer;

  Json get _service => nbMap(_data?['service']);
  Json get _policy => nbMap(_data?['policy']);
  List<Json> get _team => nbList(_data?['team']);
  Json get _settings => nbMap(_data?['settings']);
  bool get _quotation => nbMap(_service['pricing'])['model'] == 'QUOTATION';

  List<({String date, String time, int day})> get _dates {
    final days = nbInt(_policy['booking_days_ahead']) == 0 ? 14 : nbInt(_policy['booking_days_ahead']);
    final now = DateTime.now().toUtc();
    return [for (var i = 0; i < days; i++) _rwanda(now.add(Duration(days: i)))];
  }

  Set<int> get _openDays => {for (final h in nbList(_service['hours'])) nbInt(h['day'])};

  /// How long the booking takes: the server's preview, or the service's own length for a quotation.
  /// No times from a stale length: while the preview has failed, none.
  int? get _minutes {
    if (_quotation) return nbInt(_service['duration_minutes']);
    if (_priceError.isNotEmpty) return null;
    final m = nbInt(_price?['duration_minutes']);
    return m > 0 ? m : null;
  }

  Json get _body => {
        'selection': _selection,
        'more_services': [for (final m in _moreServices) {'service_id': m.service['id'], 'selection': m.selection}],
      };

  @override
  void initState() {
    super.initState();
    _load();
    _slotTimer = Timer.periodic(const Duration(seconds: 60), (_) => _loadSlots());
  }

  @override
  void dispose() {
    _slotTimer?.cancel();
    _priceTimer?.cancel();
    _phone.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final data = await widget.api.service(widget.id);
      if (!mounted) return;
      setState(() => _data = data);
      final open = _openDays;
      final dates = _dates;
      _day = dates.where((d) => open.contains(d.day)).map((d) => d.date).firstOrNull ?? (dates.isEmpty ? '' : dates.first.date);
      if (_service['is_mine'] == true) return;
      if (_quotation) {
        _loadSlots();
      } else {
        _loadPrice();
        _loadOthers();
      }
    } catch (e) {
      if (mounted) setState(() => _loadError = nbError(e));
    }
  }

  /// The provider's other services that can go in the same booking.
  Future<void> _loadOthers() async {
    final handle = nbStr(nbMap(_service['provider'])['handle']);
    if (handle.isEmpty || _settings['multi_service'] == false) return;
    try {
      final data = await widget.api.providerServiceMenu(handle);
      if (!mounted) return;
      setState(() => _others = [
            for (final section in nbList(data['sections']))
              for (final s in nbList(section['services']))
                if (nbStr(s['id']) != widget.id && nbMap(s['pricing'])['model'] != 'QUOTATION') s,
          ]);
    } catch (_) {}
  }

  /// Every change to the choices asks the server again, 300 ms after the last one.
  void _changed() {
    _priceTimer?.cancel();
    setState(() => _pricing = true);
    _priceTimer = Timer(const Duration(milliseconds: 300), _loadPrice);
  }

  Future<void> _loadPrice() async {
    final seq = ++_priceSeq;
    setState(() => _pricing = true);
    try {
      final data = await widget.api.priceService(widget.id, _body);
      if (!mounted || seq != _priceSeq) return;
      setState(() {
        _price = data;
        _priceError = '';
        _pricing = false;
      });
    } catch (e) {
      if (!mounted || seq != _priceSeq) return;
      setState(() {
        _priceError = nbError(e);
        _pricing = false;
      });
    }
    _loadSlots();
  }

  Future<void> _loadSlots() async {
    if (_data == null || _day.isEmpty || _service['is_mine'] == true) return;
    final minutes = _minutes;
    if (minutes == null) return;
    // A change to what is chosen can change how long it takes: pick the time again.
    if (minutes != _slotMinutes || _member != _slotMember) {
      setState(() {
        _slot = '';
        _slots = null;
        _slotMinutes = minutes;
        _slotMember = _member;
      });
    }
    final day = _day;
    final member = _member;
    try {
      final data = await widget.api.serviceSlots(widget.id, day, minutes: minutes, member: member.isEmpty ? null : member);
      if (mounted && day == _day && minutes == _minutes && member == _member) {
        setState(() {
          _slots = nbList(data['slots']);
          _slotError = '';
        });
      }
    } catch (e) {
      if (mounted && day == _day) setState(() => _slotError = nbError(e));
    }
  }

  Future<void> _book() async {
    setState(() {
      _busy = true;
      _error = '';
    });
    final note = _note.text.trim();
    try {
      final data = _quotation
          ? await widget.api.requestQuote(widget.id, {'starts_at': _slot, 'selection': _selection, if (note.isNotEmpty) 'note': note})
          : await widget.api.bookService(widget.id, {
              ..._body,
              'starts_at': _slot,
              'phone': _phone.text.trim(),
              if (note.isNotEmpty) 'note': note,
              if (_member.isNotEmpty) 'team_member_id': _member,
            });
      if (mounted) Navigator.of(context).pop(nbStr(nbMap(data['booking'])['id']));
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
      if (e.code == 'SLOT_TAKEN') {
        setState(() => _slot = '');
        _loadSlots();
      }
    } catch (e) {
      if (mounted) setState(() => _error = nbError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _label(BuildContext context, String text) =>
      Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: nbColors(context).inkSecondary)));

  Widget _times(BuildContext context) {
    final c = nbColors(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _label(context, 'Choose a day'),
      SizedBox(
        height: 52,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          for (final d in _dates)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: _DayButton(
                day: d,
                open: _openDays.contains(d.day),
                selected: _day == d.date,
                onTap: () {
                  setState(() {
                    _day = d.date;
                    _slot = '';
                    _slots = null;
                  });
                  _loadSlots();
                },
              ),
            ),
        ]),
      ),
      const SizedBox(height: 12),
      _label(context, _quotation ? 'When would you like it?' : 'Choose a time'),
      if (_minutes == null)
        Text('The times show once the price is worked out.', style: KLType.caption(c.inkSecondary))
      else if (_slotError.isNotEmpty)
        Text(_slotError, style: TextStyle(fontSize: 12, color: c.danger))
      else if (_slots == null)
        const Padding(padding: EdgeInsets.all(8), child: LinearProgressIndicator())
      else if (_slots!.isEmpty)
        Text('No free times this day. Try another day.', style: KLType.caption(c.inkSecondary))
      else
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final slot in _slots!)
            ChoiceChip(
              label: Text(nbStr(slot['time'])),
              selected: _slot == nbStr(slot['starts_at']),
              showCheckmark: false,
              selectedColor: c.primary,
              labelStyle: TextStyle(fontWeight: FontWeight.w700, color: _slot == nbStr(slot['starts_at']) ? c.onPrimary : c.ink),
              onSelected: (_) => setState(() => _slot = nbStr(slot['starts_at'])),
            ),
        ]),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final s = _service;
    final provider = nbMap(s['provider']);
    final imageUrl = widget.api.media(nbStr(s['image_url']));
    final others = _others.where((o) => !_moreServices.any((m) => nbStr(m.service['id']) == nbStr(o['id']))).toList();
    final ready = _price?['ready'] == true && !_pricing;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: _data == null
          ? SizedBox(height: 160, child: Center(child: _loadError.isEmpty ? const CircularProgressIndicator() : Text(_loadError, style: TextStyle(color: c.danger))))
          : SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(nbStr(s['name']), style: KLType.title(c.ink)),
                const SizedBox(height: 4),
                if (imageUrl != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: Image.network(imageUrl, height: 180, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox.shrink()),
                    ),
                  ),
                Text.rich(TextSpan(children: [
                  TextSpan(text: nbStr(s['category_label'])),
                  if (provider.isNotEmpty) TextSpan(text: ' · ${nbStr(provider['display_name'])}'),
                ]), style: KLType.caption(c.inkSecondary)),
                const SizedBox(height: 6),
                Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  ServicePriceTag(service: s, fontSize: 18),
                  Text('· ${_durationText(nbInt(s['duration_minutes']))}', style: KLType.caption(c.inkSecondary)),
                ]),
                ServiceCurrencyPicker(currencies: [...nbList(_settings['currencies']).map(nbMap)]),
                const SizedBox(height: 6),
                _iconLine(context, Icons.place_outlined, nbStr(nbMap(s['location'])['label'])),
                _iconLine(context, Icons.schedule_rounded, _hours(nbList(s['hours']))),
                if (nbStr(s['description']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(nbStr(s['description']), style: KLType.body(c.inkSecondary))),
                if (nbStr(provider['handle']).isNotEmpty && s['is_mine'] != true)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => _message(context, widget.api, nbStr(provider['handle']), (m) => setState(() => _error = m)),
                      icon: const Icon(Icons.chat_bubble_outline_rounded, size: 16),
                      label: const Text('Message the provider'),
                    ),
                  ),
                const SizedBox(height: 8),
                if (s['is_mine'] == true)
                  Text('This is your service. People book it here.', style: KLType.body(c.inkSecondary))
                else if (_quotation) ...[
                  ServiceChoices(service: s, value: _selection, onChanged: (v) => setState(() => _selection = v)),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: c.warningSoft, borderRadius: BorderRadius.circular(12)),
                    child: Text('This service is priced by quotation. Answer the questions, choose when you would like it and ask for a price. You pay only if you accept it.', style: TextStyle(fontSize: 12, color: c.warning)),
                  ),
                  const SizedBox(height: 12),
                  _times(context),
                  const SizedBox(height: 12),
                  TextField(controller: _note, maxLines: 2, maxLength: 300, decoration: InputDecoration(labelText: tr('Anything else the provider should know (optional)'))),
                  _errorText(context, _error),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    onPressed: _slot.isEmpty || _busy ? null : _book,
                    icon: _busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.request_quote_outlined, size: 18),
                    label: const Text('Ask for a quotation'),
                  ),
                ] else ...[
                  ServiceChoices(service: s, value: _selection, onChanged: (v) {
                    setState(() => _selection = v);
                    _changed();
                  }),
                  for (final (i, m) in _moreServices.indexed)
                    Container(
                      margin: const EdgeInsets.only(top: 12),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: c.line)),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Row(children: [
                          Expanded(child: Text(nbStr(m.service['name']), style: TextStyle(fontWeight: FontWeight.w800, color: c.ink))),
                          TextButton(
                            style: TextButton.styleFrom(foregroundColor: c.danger),
                            onPressed: () {
                              setState(() => _moreServices = [for (final (j, x) in _moreServices.indexed) if (j != i) x]);
                              _changed();
                            },
                            child: const Text('Remove'),
                          ),
                        ]),
                        ServiceChoices(
                          service: m.service,
                          value: m.selection,
                          onChanged: (v) {
                            setState(() => _moreServices = [for (final (j, x) in _moreServices.indexed) j == i ? (service: x.service, selection: v) : x]);
                            _changed();
                          },
                        ),
                      ]),
                    ),
                  if (others.isNotEmpty && _moreServices.length < 4) ...[
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(onPressed: () => setState(() => _adding = !_adding), child: Text(_adding ? 'Close' : '+ Add another service from this provider')),
                    ),
                    if (_adding)
                      Wrap(spacing: 6, runSpacing: 6, children: [
                        for (final o in others)
                          OutlinedButton(
                            onPressed: () {
                              setState(() {
                                _moreServices = [..._moreServices, (service: o, selection: <String, dynamic>{})];
                                _adding = false;
                              });
                              _changed();
                            },
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(nbStr(o['name'])),
                              Text(nbStr(o['price_label']), style: KLType.caption(c.inkSecondary)),
                            ]),
                          ),
                      ]),
                  ],
                  if (_team.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _label(context, 'Who would you like?'),
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      for (final t in [<String, dynamic>{'id': '', 'name': 'Anyone'}, ..._team])
                        ChoiceChip(
                          label: Text(nbStr(t['name'])),
                          selected: _member == nbStr(t['id']),
                          showCheckmark: false,
                          selectedColor: c.primary,
                          labelStyle: TextStyle(fontWeight: FontWeight.w700, color: _member == nbStr(t['id']) ? c.onPrimary : c.ink),
                          onSelected: (_) {
                            setState(() => _member = nbStr(t['id']));
                            _loadSlots();
                          },
                        ),
                    ]),
                  ],
                  const SizedBox(height: 12),
                  _times(context),
                  const SizedBox(height: 12),
                  PriceSummary(price: _price, loading: _pricing),
                  if (_priceError.isNotEmpty) _errorText(context, _priceError),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _phone,
                    keyboardType: TextInputType.phone,
                    inputFormatters: [LengthLimitingTextInputFormatter(20)],
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(labelText: tr('Mobile money number to pay with'), hintText: '07...'),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(onPressed: () => setState(() => _more = !_more), child: Text(_more ? 'Fewer details' : 'More details')),
                  ),
                  if (_more)
                    TextField(controller: _note, maxLines: 2, maxLength: 300, decoration: InputDecoration(labelText: tr('Note for the provider (optional)'))),
                  if (_policy.isNotEmpty)
                    Text(
                      '${tr('Free to cancel until')} ${nbInt(_policy['free_cancel_minutes'])} ${tr('minutes before. Later,')} ${nbInt(_policy['late_cancel_fee_percent'])}% ${tr('goes to the provider.')}',
                      style: TextStyle(fontSize: 11, color: c.inkTertiary),
                    ),
                  _errorText(context, _error),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    onPressed: _slot.isEmpty || _phone.text.trim().isEmpty || !ready || _busy ? null : _book,
                    icon: _busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.event_available_rounded, size: 18),
                    label: Text(_price?['ready'] == true ? '${tr('Book and pay')} ${nbRwf(_price!['total_rwf'])}' : tr('Book and pay')),
                  ),
                  if (_price?['ready'] == true) Padding(padding: const EdgeInsets.only(top: 4), child: ServiceEquivalent(equivalents: _price!['total_equivalents'], textAlign: TextAlign.center)),
                ],
              ]),
            ),
    );
  }
}

Widget _iconLine(BuildContext context, IconData icon, String text) {
  final c = nbColors(context);
  if (text.isEmpty) return const SizedBox.shrink();
  return Padding(
    padding: const EdgeInsets.only(top: 3),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(icon, size: 16, color: c.inkTertiary),
      const SizedBox(width: 6),
      Expanded(child: Text(text, style: KLType.body(c.ink))),
    ]),
  );
}

class _DayButton extends StatelessWidget {
  const _DayButton({required this.day, required this.open, required this.selected, required this.onTap});
  final ({String date, String time, int day}) day;
  final bool open;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final parts = day.date.split('-');
    final fg = selected ? c.onPrimary : open ? c.ink : c.inkTertiary.withValues(alpha: 0.5);
    return Material(
      color: selected ? c.primary : open ? c.surface : c.fill,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: selected ? c.primary : c.line)),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: open ? onTap : null,
        child: SizedBox(
          width: 56,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Text(_dayNames[day.day], style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: fg)),
            Text('${int.parse(parts[2])}/${int.parse(parts[1])}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: fg)),
          ]),
        ),
      ),
    );
  }
}

/* ------------------------------- bookings ------------------------------- */

class _BookingsList extends StatefulWidget {
  const _BookingsList({required this.api, required this.phone});
  final NeighbourApi api;
  final String phone;

  @override
  State<_BookingsList> createState() => _BookingsListState();
}

class _BookingsListState extends State<_BookingsList> with NbPolling<_BookingsList> {
  String _as = 'customer';
  String _when = 'upcoming';
  int _page = 1;
  Json? _data;
  String _error = '';
  int _seq = 0;

  @override
  NeighbourApi get pollApi => widget.api;
  @override
  Duration get pollEvery => const Duration(seconds: 30);

  @override
  void initState() {
    super.initState();
    startPolling();
  }

  @override
  Future<void> poll() async {
    final seq = ++_seq;
    try {
      final data = await widget.api.bookings(as: _as, when: _when, page: _page);
      if (mounted && seq == _seq) {
        setState(() {
          _data = data;
          _error = '';
        });
      }
    } catch (e) {
      if (mounted && seq == _seq && _data == null) setState(() => _error = nbError(e));
    }
  }

  void _set(VoidCallback change) {
    setState(() {
      change();
      _page = 1;
      _data = null;
    });
    poll();
  }

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final bookings = nbList(_data?['bookings']);
    final meta = nbMap(_data?['meta']);
    final hasMore = _page * (nbInt(meta['limit']) == 0 ? 20 : nbInt(meta['limit'])) < nbInt(meta['total']);
    return RefreshIndicator(
      onRefresh: poll,
      child: ListView(padding: const EdgeInsets.fromLTRB(12, 4, 12, 24), children: [
        Wrap(spacing: 6, runSpacing: 6, children: [
          NbChip(label: 'I booked', selected: _as == 'customer', onTap: () => _set(() => _as = 'customer')),
          NbChip(label: 'Booked with me', selected: _as == 'provider', onTap: () => _set(() => _as = 'provider')),
          const SizedBox(width: 8),
          NbChip(label: 'Upcoming', selected: _when == 'upcoming', onTap: () => _set(() => _when = 'upcoming')),
          NbChip(label: 'Past', selected: _when == 'past', onTap: () => _set(() => _when = 'past')),
        ]),
        const SizedBox(height: 10),
        if (_error.isNotEmpty)
          Text(_error, style: KLType.body(c.danger))
        else if (_data == null)
          const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
        else if (bookings.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 32),
            child: Text(_as == 'customer' ? 'No bookings yet. Find a service to book.' : 'Nobody has booked your services yet.', textAlign: TextAlign.center, style: KLType.body(c.inkSecondary)),
          )
        else ...[
          for (final b in bookings)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: c.line)),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () async {
                  await showNbBooking(context, api: widget.api, id: nbStr(b['id']), phone: widget.phone);
                  poll();
                },
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text.rich(
                          TextSpan(children: [
                            TextSpan(text: nbStr(nbMap(b['service'])['name'])),
                            TextSpan(text: '  ${nbStr(b['reference'])}', style: TextStyle(fontSize: 11, color: c.inkTertiary, fontWeight: FontWeight.w600)),
                          ]),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.ink),
                        ),
                        Text(
                          '${_whenText(b['starts_at'])} · ${nbStr(nbMap(_as == 'customer' ? b['provider'] : b['customer'])['display_name'])}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: KLType.caption(c.inkSecondary),
                        ),
                      ]),
                    ),
                    const SizedBox(width: 8),
                    _StatusPill(nbStr(b['status'])),
                  ]),
                ),
              ),
            ),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            if (_page > 1)
              TextButton(onPressed: () {
                setState(() => _page--);
                poll();
              }, child: const Text('Previous'))
            else
              const SizedBox.shrink(),
            if (hasMore)
              TextButton(onPressed: () {
                setState(() => _page++);
                poll();
              }, child: const Text('More')),
          ]),
        ],
      ]),
    );
  }
}

/// One booking: pay, the code, complete, cancel, message (the website's BookingSheet).
Future<void> showNbBooking(BuildContext context, {required NeighbourApi api, required String id, String phone = ''}) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _BookingSheet(api: api, id: id, phone: phone),
    );

class _BookingSheet extends StatefulWidget {
  const _BookingSheet({required this.api, required this.id, required this.phone});
  final NeighbourApi api;
  final String id;
  final String phone;

  @override
  State<_BookingSheet> createState() => _BookingSheetState();
}

class _BookingSheetState extends State<_BookingSheet> {
  Json? _data;
  String _loadError = '';
  String _error = '';
  late final _phone = TextEditingController(text: widget.phone);
  final _code = TextEditingController();
  final _reason = TextEditingController();
  final _quotePrice = TextEditingController();
  final _quoteMessage = TextEditingController();
  int _quoteMinutes = 0;
  int _quoteDays = 3;
  final _adjustPrice = TextEditingController();
  final _adjustReason = TextEditingController();
  bool _adjusting = false;
  bool _cancelling = false;
  bool _busy = false;
  Timer? _refresh;
  Timer? _paymentCheck;

  Json get _b => nbMap(_data?['booking']);
  Json get _policy => nbMap(_data?['policy']);
  bool get _waiting => _b['payment_status'] == 'pending' && _b['status'] == 'pending_payment' && _b['role'] == 'customer';

  @override
  void initState() {
    super.initState();
    _load();
    _refresh = Timer.periodic(const Duration(seconds: 20), (_) => _load());
  }

  @override
  void dispose() {
    _refresh?.cancel();
    _paymentCheck?.cancel();
    _phone.dispose();
    _code.dispose();
    _reason.dispose();
    _quotePrice.dispose();
    _quoteMessage.dispose();
    _adjustPrice.dispose();
    _adjustReason.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final data = await widget.api.booking(widget.id);
      if (!mounted) return;
      setState(() => _data = data);
      _watchPayment();
    } catch (e) {
      if (mounted && _data == null) setState(() => _loadError = nbError(e));
    }
  }

  void _apply(Json data) {
    if (data['booking'] is Map && mounted) setState(() => _data = {...?_data, 'booking': data['booking']});
    _watchPayment();
  }

  /// A mobile money prompt waiting on the phone: ask for its answer now and then.
  void _watchPayment() {
    if (_waiting) {
      _paymentCheck ??= Timer.periodic(const Duration(seconds: 5), (_) {
        widget.api.checkBookingPayment(widget.id).then(_apply).catchError((_) {});
      });
    } else {
      _paymentCheck?.cancel();
      _paymentCheck = null;
    }
  }

  Future<void> _run(Future<Json> Function() action) async {
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      _apply(await action());
    } catch (e) {
      if (mounted) setState(() => _error = nbError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _box(BuildContext context, List<Widget> children, {Color? color, Color? border}) {
    final c = nbColors(context);
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: color, border: Border.all(color: border ?? c.line), borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final (i, w) in children.indexed) Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : 8), child: w),
      ]),
    );
  }

  /// A quotation: waiting for the provider's price, the provider's form, the price sent and the customer's answer.
  List<Widget> _quoteParts(BuildContext context, Json b, String role, String status) {
    final c = nbColors(context);
    final quote = nbMap(b['quote']);
    final out = <Widget>[];
    if (status == 'quote_requested' && role == 'customer') {
      out.add(_box(context, [Text('You asked for a price. The provider answers here, and you pay only if you accept it.', style: TextStyle(fontSize: 12, color: c.warning))], color: c.warningSoft, border: c.warningSoft));
    }
    if (b['can_quote'] == true) {
      final minutes = _quoteMinutes == 0 ? (nbInt(b['duration_minutes']) == 0 ? 60 : nbInt(b['duration_minutes'])) : _quoteMinutes;
      out.add(_box(context, [
        Text(status == 'quoted' ? 'Change your price' : 'Send your price', style: TextStyle(fontWeight: FontWeight.w800, color: c.ink)),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _quotePrice,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(7)],
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: tr('Price (RWF)'), isDense: true),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: DropdownButtonFormField<int>(
              initialValue: minutes,
              isExpanded: true,
              decoration: InputDecoration(labelText: tr('How long it takes'), isDense: true),
              items: [for (final m in ({30, 60, 90, 120, 180, 240, 300, 360, 480, 600, 720, minutes}.toList()..sort())) DropdownMenuItem(value: m, child: Text(_durationText(m)))],
              onChanged: (m) => setState(() => _quoteMinutes = m ?? minutes),
            ),
          ),
        ]),
        DropdownButtonFormField<int>(
          initialValue: _quoteDays,
          isExpanded: true,
          decoration: InputDecoration(labelText: tr('The customer can accept it for'), isDense: true),
          items: [for (final d in const [1, 2, 3, 5, 7, 14]) DropdownMenuItem(value: d, child: Text(d == 1 ? tr('1 day') : '$d ${tr('days')}'))],
          onChanged: (d) => setState(() => _quoteDays = d ?? 3),
        ),
        TextField(controller: _quoteMessage, maxLines: 2, maxLength: 300, decoration: InputDecoration(labelText: tr('Message (optional)'), isDense: true)),
        FilledButton(
          onPressed: _busy || (int.tryParse(_quotePrice.text) ?? 0) <= 0
              ? null
              : () => _run(() => widget.api.sendQuote(widget.id, {
                    'price_rwf': int.parse(_quotePrice.text),
                    'duration_minutes': minutes,
                    'valid_days': _quoteDays,
                    if (_quoteMessage.text.trim().isNotEmpty) 'message': _quoteMessage.text.trim(),
                  })),
          child: const Text('Send the price'),
        ),
      ]));
    }
    if (nbInt(quote['price_rwf']) > 0 && (status == 'quoted' || status == 'expired' || (status == 'quote_requested' && role == 'provider'))) {
      final until = DateTime.tryParse(nbStr(quote['valid_until']));
      out.add(_box(context, [
        Text('${tr('Quotation:')} ${nbRwf(quote['price_rwf'])} · ${_durationText(nbInt(quote['duration_minutes']))}', style: TextStyle(fontWeight: FontWeight.w800, color: c.ink)),
        if (nbStr(quote['message']).isNotEmpty) Text('“${nbStr(quote['message'])}”', style: KLType.body(c.inkSecondary)),
        if (until != null) Text('${tr('Valid until')} ${_whenText(quote['valid_until'])}', style: KLType.caption(c.inkSecondary)),
        if (b['can_accept_quote'] == true) ...[
          TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: InputDecoration(hintText: tr('Mobile money number'), isDense: true)),
          FilledButton(
            onPressed: _busy ? null : () => _run(() => widget.api.acceptQuote(widget.id, {if (_phone.text.trim().isNotEmpty) 'phone': _phone.text.trim()})),
            child: Text('${tr('Accept and pay')} ${nbRwf(quote['price_rwf'])}'),
          ),
        ],
      ], color: c.fill, border: c.fill));
    }
    return out;
  }

  /// A change of price after booking: the provider asks, the customer accepts (paying the difference, or getting it back) or declines.
  List<Widget> _adjustmentParts(BuildContext context, Json b, String role) {
    final c = nbColors(context);
    final pending = nbMap(b['pending_adjustment']);
    final out = <Widget>[];
    if (pending.isNotEmpty) {
      final from = nbInt(pending['from_rwf']);
      final to = nbInt(pending['to_rwf']);
      final more = to > from;
      out.add(_box(context, [
        Text(
          role == 'customer'
              ? '${tr('The provider asks to change the price from')} ${nbRwf(from)} ${tr('to')} ${nbRwf(to)}.'
              : '${tr('You asked to change the price from')} ${nbRwf(from)} ${tr('to')} ${nbRwf(to)}. ${tr('Waiting for the customer.')}',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.warning),
        ),
        if (nbStr(pending['reason']).isNotEmpty) Text('“${nbStr(pending['reason'])}”', style: KLType.body(c.inkSecondary)),
        if (b['can_answer_adjustment'] == true) ...[
          if (more) TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: InputDecoration(hintText: tr('Mobile money number'), isDense: true)),
          Row(children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _busy ? null : () => _run(() => widget.api.answerAdjustment(widget.id, nbStr(pending['id']), {'decision': 'decline'})),
                child: const Text('Keep the old price'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton(
                onPressed: _busy
                    ? null
                    : () => _run(() => widget.api.answerAdjustment(widget.id, nbStr(pending['id']), {
                          'decision': 'accept',
                          if (more && _phone.text.trim().isNotEmpty) 'phone': _phone.text.trim(),
                        })),
                child: Text(more ? '${tr('Accept and pay')} ${nbRwf(to - from)}' : '${tr('Accept')} (${nbRwf(from - to)} ${tr('back')})'),
              ),
            ),
          ]),
        ],
      ], color: c.warningSoft, border: c.warningSoft));
    }
    for (final a in nbList(b['adjustments']).where((a) => a['status'] != 'pending')) {
      out.add(Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(
          '${tr('Price change')} ${nbRwf(a['from_rwf'])} → ${nbRwf(a['to_rwf'])}: ${tr(a['status'] == 'accepted' ? 'accepted' : a['status'] == 'declined' ? 'declined' : a['status'] == 'awaiting_payment' ? 'waiting for payment' : 'closed')}',
          style: KLType.caption(c.inkSecondary),
        ),
      ));
    }
    if (b['can_adjust'] == true && pending.isEmpty) {
      if (!_adjusting) {
        out.add(Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(onPressed: () => setState(() => _adjusting = true), icon: const Icon(Icons.price_change_outlined, size: 16), label: const Text('Ask to change the price')),
        ));
      } else {
        out.add(_box(context, [
          Text('The job turned out different? Ask the customer for a new price. Nothing changes until they accept.', style: KLType.caption(c.inkSecondary)),
          TextField(
            controller: _adjustPrice,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(7)],
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: tr('New price (RWF)'), isDense: true),
          ),
          TextField(controller: _adjustReason, maxLength: 300, onChanged: (_) => setState(() {}), decoration: InputDecoration(labelText: tr('Why?'), isDense: true)),
          Row(children: [
            Expanded(child: OutlinedButton(onPressed: () => setState(() => _adjusting = false), child: const Text('Cancel'))),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton(
                onPressed: _busy || (int.tryParse(_adjustPrice.text) ?? 0) <= 0 || _adjustReason.text.trim().isEmpty
                    ? null
                    : () async {
                        await _run(() => widget.api.proposeAdjustment(widget.id, {'price_rwf': int.parse(_adjustPrice.text), 'reason': _adjustReason.text.trim()}));
                        if (mounted && _error.isEmpty) setState(() => _adjusting = false);
                      },
                child: const Text('Send'),
              ),
            ),
          ]),
        ]));
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    if (_data == null) {
      return SizedBox(height: 160, child: Center(child: _loadError.isEmpty ? const CircularProgressIndicator() : Text(_loadError, style: TextStyle(color: c.danger))));
    }
    final b = _b;
    final role = nbStr(b['role']);
    final status = nbStr(b['status']);
    final other = nbMap(role == 'customer' ? b['provider'] : b['customer']);
    final service = nbMap(b['service']);
    final rental = b['kind'] == 'rental';
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(nbStr(service['name']), style: KLType.title(c.ink)),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(child: Text(nbStr(b['reference']), style: KLType.caption(c.inkTertiary))),
            _StatusPill(status),
          ]),
          const SizedBox(height: 8),
          if (rental) ...[
            // A car rental: its own period, money and steps (car_rental.dart).
            _RentalBooking(api: widget.api, booking: b, run: _run, busy: _busy),
            const SizedBox(height: 6),
            Text('${tr(role == 'customer' ? 'Owner:' : 'Customer:')} ${nbStr(other['display_name'])}', style: KLType.body(c.ink)),
          ] else ...[
          _iconLine(context, Icons.event_rounded, '${_whenText(b['starts_at'])} · ${_durationText(nbInt(b['duration_minutes']))}'),
          _iconLine(context, Icons.place_outlined, nbStr(service['location_label'])),
          const SizedBox(height: 4),
          Text('${tr(role == 'customer' ? 'Provider' : 'Customer')}: ${nbStr(other['display_name'])}', style: KLType.body(c.ink)),
          if (nbMap(b['team_member']).isNotEmpty) Text('${tr('With:')} ${nbStr(nbMap(b['team_member'])['name'])}', style: KLType.body(c.ink)),
          const SizedBox(height: 6),
          _BookingItems(booking: b),
          if (nbStr(b['note']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text('“${nbStr(b['note'])}”', style: KLType.body(c.inkSecondary))),
          ..._quoteParts(context, b, role, status),
          ..._adjustmentParts(context, b, role),
          ],
          const SizedBox(height: 10),
          if (!rental && role == 'customer' && status == 'confirmed' && nbStr(b['confirmation_code']).isNotEmpty)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: c.successSoft, borderRadius: BorderRadius.circular(16)),
              child: Column(children: [
                Text('Your code: show it to the provider when the service is done', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: c.success)),
                const SizedBox(height: 4),
                Text(nbStr(b['confirmation_code']), style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900, letterSpacing: 8, color: c.success)),
              ]),
            ),
          if (_waiting)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: c.warningSoft, borderRadius: BorderRadius.circular(12)),
              child: Row(children: [
                const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                const SizedBox(width: 10),
                Expanded(child: Text('Approve the payment on your phone. This page updates by itself.', style: TextStyle(fontSize: 12, color: c.warning))),
              ]),
            ),
          if (role == 'customer' && b['can_pay'] == true)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: c.warningSoft, borderRadius: BorderRadius.circular(16)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(
                  '${tr('Not paid yet. Pay to keep this time')}${DateTime.tryParse(nbStr(b['expires_at'])) != null ? ' (${tr('until')} ${_rwanda(DateTime.parse(nbStr(b['expires_at']))).time})' : ''}.',
                  style: TextStyle(fontSize: 12, color: c.warning),
                ),
                const SizedBox(height: 8),
                TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: InputDecoration(hintText: tr('Mobile money number'), isDense: true)),
                const SizedBox(height: 8),
                FilledButton(onPressed: _busy ? null : () => _run(() => widget.api.payBooking(widget.id, _phone.text.trim())), child: Text('${tr('Pay')} ${nbRwf(b['price_rwf'])}')),
              ]),
            ),
          if (nbInt(b['refunded_rwf']) > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('${tr('Refund:')} ${nbRwf(b['refunded_rwf'])} ${tr('back to your mobile money')}${b['payment_status'] == 'refunded' ? ' (${tr('sent')})' : ''}.', style: KLType.caption(c.inkSecondary)),
            ),
          if (role == 'provider' && status == 'completed')
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('${tr('You earned')} ${nbRwf(b['provider_earning_rwf'])} (${tr('platform fee')} ${nbRwf(b['platform_fee_rwf'])}).', style: KLType.caption(c.inkSecondary)),
            ),
          if (status == 'cancelled')
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '${tr(b['cancelled_by'] == 'provider' ? 'Cancelled by the provider' : b['cancelled_by'] == 'customer' ? 'Cancelled by the customer' : 'Cancelled by KitchenLink')}${nbStr(b['cancel_reason']).isNotEmpty ? ': ${nbStr(b['cancel_reason'])}' : ''}.',
                style: KLType.caption(c.inkSecondary),
              ),
            ),
          if (role == 'provider' && status == 'confirmed' && !rental)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(border: Border.all(color: c.line), borderRadius: BorderRadius.circular(16)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text("When the job is done, enter the customer's 4-digit code to get paid.", style: KLType.caption(c.inkSecondary)),
                const SizedBox(height: 8),
                Row(children: [
                  SizedBox(
                    width: 110,
                    child: TextField(
                      controller: _code,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(hintText: tr('Code'), isDense: true),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: _code.text.length != 4 || _busy || b['can_complete'] != true ? null : () => _run(() => widget.api.completeBooking(widget.id, _code.text)),
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: const Text('Done'),
                  ),
                ]),
                if (b['can_complete'] != true && nbStr(b['complete_blocked']).isNotEmpty)
                  Padding(padding: const EdgeInsets.only(top: 4), child: Text(nbStr(b['complete_blocked']), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: c.warning))),
              ]),
            ),
          if (role == 'customer' && b['can_complete'] == true)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton.icon(
                onPressed: _busy
                    ? null
                    : () async {
                        if (!await nbConfirm(context, tr('Confirm the service is done? The provider will be paid.'))) return;
                        await _run(() => widget.api.completeBooking(widget.id, null));
                      },
                icon: const Icon(Icons.check_rounded, size: 18),
                label: const Text('The service is done'),
              ),
            ),
          if (nbStr(other['handle']).isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton.icon(
                onPressed: () => _message(context, widget.api, nbStr(other['handle']), (m) => setState(() => _error = m)),
                icon: const Icon(Icons.chat_bubble_outline_rounded, size: 18),
                label: Text(role == 'customer' ? (rental ? 'Message the owner' : 'Message the provider') : 'Message the customer'),
              ),
            ),
          if (b['can_cancel'] == true && !_cancelling)
            TextButton(
              onPressed: () => setState(() => _cancelling = true),
              style: TextButton.styleFrom(foregroundColor: c.danger),
              child: Text(status == 'requested' && role == 'provider' ? 'Decline the request' : 'Cancel booking'),
            ),
          if (_cancelling)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: c.dangerSoft, borderRadius: BorderRadius.circular(16)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(
                  role == 'provider'
                      ? tr('The customer gets all their money back.')
                      : nbInt(b['cancellation_fee_rwf']) > 0
                          ? '${tr('It is less than')} ${_policy['free_cancel_minutes'] ?? 60} ${tr('minutes before:')} ${nbRwf(b['cancellation_fee_rwf'])} ${tr('goes to the provider, the rest comes back to you.')}'
                          : tr('Free to cancel now. Any money paid comes back to you.'),
                  style: TextStyle(fontSize: 12, color: c.danger),
                ),
                const SizedBox(height: 8),
                TextField(controller: _reason, maxLength: 300, decoration: InputDecoration(hintText: tr('Why? (optional)'), isDense: true, counterText: '')),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: OutlinedButton(onPressed: () => setState(() => _cancelling = false), child: const Text('Keep it'))),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: c.danger, foregroundColor: Colors.white),
                      onPressed: _busy
                          ? null
                          : () async {
                              await _run(() => widget.api.cancelBooking(widget.id, _reason.text.trim()));
                              if (mounted && _error.isEmpty) setState(() => _cancelling = false);
                            },
                      child: const Text('Cancel booking'),
                    ),
                  ),
                ]),
              ]),
            ),
          _errorText(context, _error),
        ]),
      ),
    );
  }
}

/* -------------------------------- earnings -------------------------------- */

class _Earnings extends StatefulWidget {
  const _Earnings({required this.api, required this.phone});
  final NeighbourApi api;
  final String phone;

  @override
  State<_Earnings> createState() => _EarningsState();
}

class _EarningsState extends State<_Earnings> {
  Json? _data;
  String _loadError = '';
  final _amount = TextEditingController();
  late final _phone = TextEditingController(text: widget.phone);
  bool _busy = false;
  String _error = '';
  String _done = '';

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
      final data = await widget.api.serviceEarnings();
      if (mounted) setState(() => _data = data);
    } catch (e) {
      if (mounted) setState(() => _loadError = nbError(e));
    }
  }

  Future<void> _payout() async {
    setState(() {
      _busy = true;
      _error = '';
      _done = '';
    });
    try {
      await widget.api.requestServicePayout(int.tryParse(_amount.text) ?? 0, _phone.text.trim());
      _amount.clear();
      if (mounted) setState(() => _done = 'Asked. You get a notification when the money is sent.');
      await _load();
    } catch (e) {
      if (mounted) setState(() => _error = nbError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final e = _data;
    if (e == null) {
      return Center(child: _loadError.isEmpty ? const CircularProgressIndicator() : Text(_loadError, style: TextStyle(color: c.danger)));
    }
    Widget stat(String label, Object? value, Color color) => Expanded(
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: c.line)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: KLType.caption(c.inkSecondary)),
              FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(nbRwf(value), style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: color))),
            ]),
          ),
        );
    final payouts = nbList(e['payouts']);
    final bookings = nbList(e['bookings']);
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.fromLTRB(12, 4, 12, 24), children: [
        Row(children: [stat(tr('Balance'), e['balance_rwf'], c.primary), const SizedBox(width: 10), stat(tr('Earned in total'), e['total_earned_rwf'], c.ink)]),
        const SizedBox(height: 8),
        Text('${tr('You get the price minus the')} ${nbInt(e['platform_fee_percent'])}% ${tr('platform fee when a booking is done.')}', style: KLType.caption(c.inkSecondary)),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: c.line)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [Icon(Icons.account_balance_wallet_outlined, size: 18, color: c.ink), const SizedBox(width: 6), Text('Get paid', style: KLType.headline(c.ink))]),
            const SizedBox(height: 10),
            TextField(
              controller: _amount,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(8)],
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: tr('Amount'), hintText: '${tr('At least')} ${nbInt(e['min_payout_rwf'])}'),
            ),
            const SizedBox(height: 10),
            TextField(controller: _phone, keyboardType: TextInputType.phone, onChanged: (_) => setState(() {}), decoration: InputDecoration(labelText: tr('Mobile money number'))),
            _errorText(context, _error),
            if (_done.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_done, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.success))),
            const SizedBox(height: 10),
            FilledButton(onPressed: _amount.text.isEmpty || _phone.text.trim().isEmpty || _busy ? null : _payout, child: const Text('Ask for payout')),
          ]),
        ),
        if (payouts.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('Payouts', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.inkSecondary)),
          const SizedBox(height: 6),
          for (final p in payouts)
            _Line(
              left: '${nbRwf(p['amount_rwf'])} ${tr('to')} ${nbStr(p['phone'])}${nbStr(p['reference']).isNotEmpty ? ' · ref ${nbStr(p['reference'])}' : ''}${nbStr(p['failure_reason']).isNotEmpty ? ' · ${nbStr(p['failure_reason'])}' : ''}',
              right: tr(p['status'] == 'processing' ? 'Being sent' : p['status'] == 'completed' ? 'Sent' : 'Failed'),
            ),
        ],
        if (bookings.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('Paid bookings', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.inkSecondary)),
          const SizedBox(height: 6),
          for (final b in bookings)
            _Line(
              left: '${nbStr(b['service_name'])} · ${nbStr(b['reference'])}${b['status'] == 'cancelled' ? ' · ${tr('late cancellation')}' : ''}',
              right: '+${nbRwf(b['provider_earning_rwf'])}',
              rightColor: c.success,
            ),
        ],
      ]),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.left, required this.right, this.rightColor});
  final String left;
  final String right;
  final Color? rightColor;

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(12), border: Border.all(color: c.line)),
      child: Row(children: [
        Expanded(child: Text(left, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: c.ink))),
        const SizedBox(width: 8),
        Text(right, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: rightColor ?? c.ink)),
      ]),
    );
  }
}

/// What was booked, line by line, and the total (the website's booking sheet items).
bool _hasDiscount(Json it) => nbList(it['lines']).any((l) => l['kind'] == 'discount');

class _BookingItems extends StatelessWidget {
  const _BookingItems({required this.booking});
  final Json booking;

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final b = booking;
    final items = nbList(b['items']);
    if (items.isEmpty) {
      return Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text('${tr('Price')}: ${nbRwf(b['price_rwf'])}', style: KLType.body(c.ink)),
        ServiceEquivalent(equivalents: b['price_equivalents']),
      ]);
    }
    final quote = b['price_status'] == 'quote';
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: c.fill, borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final it in items) ...[
          if (smItemLines(it, items.length > 1).heading || (items.length == 1 && !_hasDiscount(it))) Text(nbStr(it['name']), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: c.inkSecondary)),
          for (final l in smItemLines(it, items.length > 1).lines.where((l) => items.length > 1 || l['kind'] != 'base' || nbInt(l['quantity']) > 1 || _hasDiscount(it)))
            if (l['kind'] == 'discount')
              Row(children: [
                Expanded(child: Text(nbStr(l['name']), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.success))),
                Text(smDiscountAmount(l['amount_rwf']), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.success)),
              ])
            else
            Row(children: [
              Expanded(child: Text('${nbStr(l['name'])}${nbInt(l['quantity']) > 1 ? ' × ${nbInt(l['quantity'])}' : ''}', style: KLType.caption(c.inkSecondary))),
              Text(nbRwf(l['amount_rwf']), style: KLType.caption(c.inkSecondary)),
            ]),
          for (final a in nbList(it['answers']))
            Text('${nbStr(a['label'])}: ${a['value'] == true ? tr('Yes') : a['value'] == false ? tr('No') : '${a['value']}'}', style: KLType.caption(c.inkTertiary)),
        ],
        const Divider(height: 12),
        Row(children: [
          Expanded(child: Text(b['price_status'] == 'estimated' ? 'Estimated total' : 'Total', style: TextStyle(fontWeight: FontWeight.w800, color: c.ink))),
          Text(quote ? tr('By quotation') : nbRwf(b['price_rwf']), style: TextStyle(fontWeight: FontWeight.w800, color: c.ink)),
        ]),
        if (!quote) Align(alignment: Alignment.centerRight, child: ServiceEquivalent(equivalents: b['price_equivalents'])),
      ]),
    );
  }
}
