part of 'services_screen.dart';

/* ------------------------------- car rental ------------------------------- */

// MY NEIGHBOUR → NEARBY SERVICES → CAR RENTAL (the backend's CAR_RENTAL.md,
// the website's components/neighbour/CarRental.jsx). Customers browse cars,
// pick a period and options, read the owner's agreement and book; owners keep
// their fleet, their agreement and record the handover and the return. Every
// price, the availability and which buttons show come from the server;
// rentals are bookings, so paying, cancelling and messages are the bookings' own.

const _vehicleStatus = {
  'available': 'Available',
  'reserved': 'Reserved',
  'rented': 'Rented',
  'maintenance': 'In maintenance',
  'inactive': 'Not offered',
};
const _carCategories = [
  ('sedan', 'Sedan'),
  ('suv', 'SUV'),
  ('hatchback', 'Hatchback'),
  ('pickup', 'Pickup'),
  ('van', 'Van'),
  ('minibus', 'Minibus'),
  ('luxury', 'Luxury'),
  ('coupe', 'Coupe'),
  ('convertible', 'Convertible'),
  ('other', 'Other'),
];
const _fuelLevels = [('empty', 'Empty'), ('quarter', '1/4'), ('half', '1/2'), ('three_quarters', '3/4'), ('full', 'Full')];
String _fuelLabel(String key) => _fuelLevels.firstWhere((f) => f.$1 == key, orElse: () => (key, key)).$2;
String _cap(String s) => s.isEmpty ? '' : '${s[0].toUpperCase()}${s.substring(1)}';

/// The car's facts in one line ("Automatic · Petrol · 5 seats").
String _specs(Json v) => [_cap(nbStr(v['transmission'])), _cap(nbStr(v['fuel'])), '${nbInt(v['seats'])} seats'].join(' · ');

/// Today in Rwanda plus [days], as "2027-01-05".
String _rwDay([int days = 0]) => _rwanda(DateTime.now().toUtc().add(Duration(days: days))).date;

/// A Rwanda date and time ("2027-01-05", "09:00") as an ISO instant, or ''.
String _fromRwanda(String date, String time) {
  if (date.isEmpty || time.isEmpty) return '';
  final parsed = DateTime.tryParse('${date}T$time:00+02:00');
  return parsed == null ? '' : parsed.toUtc().toIso8601String();
}

/// "Mon 5/1" for a Rwanda date.
String _dayLabel(String date) {
  final d = DateTime.tryParse(date);
  if (d == null) return '';
  return '${tr(_dayNames[d.weekday % 7])} ${d.day}/${d.month}';
}

final _halfHours = [for (var h = 0; h < 24; h++) for (final m in ['00', '30']) '${h.toString().padLeft(2, '0')}:$m'];

int? _numOrNull(String s) => s.trim().isEmpty ? null : int.tryParse(s.trim());
String _strOf(Object? n) => n == null ? '' : '$n';

final _digits = [FilteringTextInputFormatter.digitsOnly];

/// A date button and a time list side by side (Rwanda time).
class _DateTimeRow extends StatelessWidget {
  const _DateTimeRow({required this.label, required this.date, required this.time, required this.onDate, required this.onTime, this.firstDate});
  final String label;
  final String date;
  final String time;
  final ValueChanged<String> onDate;
  final ValueChanged<String> onTime;
  final String? firstDate;

  Future<void> _pick(BuildContext context) async {
    final first = DateTime.parse(firstDate ?? _rwDay());
    final current = DateTime.tryParse(date);
    final picked = await showDatePicker(
      context: context,
      firstDate: first,
      lastDate: first.add(const Duration(days: 270)),
      initialDate: current != null && !current.isBefore(first) ? current : first,
    );
    if (picked == null) return;
    String two(int n) => n.toString().padLeft(2, '0');
    onDate('${picked.year}-${two(picked.month)}-${two(picked.day)}');
  }

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.inkSecondary)),
      const SizedBox(height: 4),
      Row(children: [
        Expanded(
          child: OutlinedButton.icon(
            key: ValueKey('date-$label'),
            onPressed: () => _pick(context),
            icon: const Icon(Icons.calendar_today_rounded, size: 16),
            label: Text(date.isEmpty ? tr('Choose a day') : _dayLabel(date), maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ),
        const SizedBox(width: 6),
        SizedBox(
          width: 112,
          child: DropdownButtonFormField<String>(
            key: ValueKey('time-$label'),
            initialValue: _halfHours.contains(time) ? time : '09:00',
            isDense: true,
            isExpanded: true,
            decoration: const InputDecoration(isDense: true),
            items: [for (final t in _halfHours) DropdownMenuItem(value: t, child: Text(t))],
            onChanged: (t) => onTime(t ?? '09:00'),
          ),
        ),
      ]),
    ]);
  }
}

class _VehicleStatusPill extends StatelessWidget {
  const _VehicleStatusPill(this.status);
  final String status;

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final (bg, fg) = switch (status) {
      'available' => (c.successSoft, c.success),
      'reserved' => (c.warningSoft, c.warning),
      'rented' => (c.fill, c.ink),
      _ => (c.fill, c.inkSecondary),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
      child: Text(_vehicleStatus[status] ?? status, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: fg)),
    );
  }
}

Widget _tag(BuildContext context, String text, {bool good = false}) {
  final c = nbColors(context);
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(color: good ? c.successSoft : c.fill, borderRadius: BorderRadius.circular(20)),
    child: Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: good ? c.success : c.inkSecondary)),
  );
}

/// A car in a list: photo, name, status, facts, price and what it offers.
class _VehicleCard extends StatelessWidget {
  const _VehicleCard({required this.api, required this.vehicle, required this.onOpen, this.footer});
  final NeighbourApi api;
  final Json vehicle;
  final VoidCallback onOpen;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final v = vehicle;
    final o = nbMap(v['options']);
    final location = nbMap(v['location']);
    final url = api.media(nbStr(v['image_url']));
    final placeholder = Container(height: 90, color: c.warningSoft, alignment: Alignment.center, child: const Icon(Icons.directions_car_rounded, size: 32, color: Color(0xFF8A5332)));
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: c.line)),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InkWell(
          key: ValueKey('vehicle-${nbStr(v['id'])}'),
          onTap: onOpen,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (url == null || url.isEmpty) placeholder else Image.network(url, height: 140, fit: BoxFit.cover, errorBuilder: (_, _, _) => placeholder),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: Text(nbStr(v['title']), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w800, color: c.ink))),
                  const SizedBox(width: 6),
                  _VehicleStatusPill(nbStr(v['status'])),
                ]),
                Text('${tr(nbStr(v['category_label']))} · ${tr(_specs(v))}', maxLines: 1, overflow: TextOverflow.ellipsis, style: KLType.caption(c.inkSecondary)),
                const SizedBox(height: 4),
                Wrap(spacing: 10, runSpacing: 2, children: [
                  Text(nbStr(v['from_label']), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: c.primary)),
                  if (nbInt(v['deposit_rwf']) > 0) Text('Deposit ${nbRwf(v['deposit_rwf'])}', style: KLType.caption(c.inkSecondary)),
                  if (nbStr(location['label']).isNotEmpty)
                    Text('${nbStr(location['label'])}${v['distance_km'] != null ? ' · ${v['distance_km']} km' : ''}', style: KLType.caption(c.inkSecondary)),
                ]),
                const SizedBox(height: 4),
                Wrap(spacing: 4, runSpacing: 4, children: [
                  if (o['self_drive'] != false) _tag(context, tr('Self-drive')),
                  if (o['chauffeur'] == true) _tag(context, tr('With a driver')),
                  if (o['delivery'] == true) _tag(context, tr('Delivered')),
                  if (v['instant_booking'] == true) _tag(context, tr('Instant booking'), good: true),
                ]),
              ]),
            ),
          ]),
        ),
        ?footer,
      ]),
    );
  }
}

/* ---------------------------------- find ---------------------------------- */

/// The cars to rent (the website's CarRentalFind), inside Find's list.
class _CarRentalFind extends StatefulWidget {
  const _CarRentalFind({required this.api, required this.phone, required this.here, required this.onBooked, required this.onListCar});
  final NeighbourApi api;
  final String phone;
  final ({double lat, double lng})? here;
  final ValueChanged<String> onBooked;
  final VoidCallback onListCar;

  @override
  State<_CarRentalFind> createState() => _CarRentalFindState();
}

class _CarRentalFindState extends State<_CarRentalFind> {
  String _category = '';
  String _transmission = '';
  String _driver = '';
  String _seats = '';
  final _priceMax = TextEditingController();
  final _q = TextEditingController();
  String _from = '';
  String _fromTime = '09:00';
  String _to = '';
  String _toTime = '09:00';
  Timer? _debounce;
  int _page = 1;
  Json? _data;
  String _error = '';
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _priceMax.dispose();
    _q.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final seq = ++_seq;
    final pickup = _fromRwanda(_from, _fromTime);
    final ret = _fromRwanda(_to, _toTime);
    final both = pickup.isNotEmpty && ret.isNotEmpty;
    final q = _q.text.trim();
    try {
      final data = await widget.api.rentalVehicles({
        'category': _category.isEmpty ? null : _category,
        'transmission': _transmission.isEmpty ? null : _transmission,
        'driver': _driver.isEmpty ? null : _driver,
        'seats_min': _seats.isEmpty ? null : _seats,
        'price_max': _priceMax.text.trim().isEmpty ? null : _priceMax.text.trim(),
        'q': q.isEmpty ? null : q,
        'pickup_at': both ? pickup : null,
        'return_at': both ? ret : null,
        'lat': widget.here?.lat,
        'lng': widget.here?.lng,
        'page': _page,
      });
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

  void _set(VoidCallback change) {
    setState(() {
      change();
      _page = 1;
    });
    _load();
  }

  void _later() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => _set(() {}));
  }

  Future<void> _open(Json v) async {
    final bookingId = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _VehicleSheet(api: widget.api, id: nbStr(v['id']), phone: widget.phone),
    );
    if (bookingId != null && bookingId.isNotEmpty) widget.onBooked(bookingId);
  }

  Widget _select(String label, String value, List<(String, String)> options, ValueChanged<String> onChanged) => DropdownButtonFormField<String>(
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(isDense: true, labelText: tr(label)),
        items: [for (final (k, l) in options) DropdownMenuItem(value: k, child: Text(l, maxLines: 1, overflow: TextOverflow.ellipsis))],
        onChanged: (v) => onChanged(v ?? ''),
      );

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final vehicles = nbList(_data?['vehicles']);
    final meta = nbMap(_data?['meta']);
    final hasMore = _page * (nbInt(meta['limit']) == 0 ? 20 : nbInt(meta['limit'])) < nbInt(meta['total']);
    return Column(key: const ValueKey('car-rental-find'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          NbChip(label: 'All cars', selected: _category.isEmpty, onTap: () => _set(() => _category = '')),
          for (final (key, label) in _carCategories) ...[
            const SizedBox(width: 6),
            NbChip(label: label, selected: _category == key, onTap: () => _set(() => _category = _category == key ? '' : key)),
          ],
        ]),
      ),
      const SizedBox(height: 10),
      NbSearchField(controller: _q, hint: 'Search cars or places', onChanged: (_) => _later()),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(child: _select('Gearbox', _transmission, const [('', 'Any gearbox'), ('automatic', 'Automatic'), ('manual', 'Manual')], (v) => _set(() => _transmission = v))),
        const SizedBox(width: 8),
        Expanded(child: _select('Driver', _driver, const [('', 'Self-drive or with a driver'), ('self', 'Self-drive'), ('chauffeur', 'With a driver')], (v) => _set(() => _driver = v))),
      ]),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: _select('Seats', _seats, [('', 'Any seats'), for (final n in [4, 5, 7, 9, 14]) ('$n', '$n+ seats')], (v) => _set(() => _seats = v))),
        const SizedBox(width: 8),
        Expanded(
          child: TextField(
            controller: _priceMax,
            keyboardType: TextInputType.number,
            inputFormatters: [..._digits, LengthLimitingTextInputFormatter(8)],
            onChanged: (_) => _later(),
            decoration: InputDecoration(isDense: true, labelText: tr('Max per day (RWF)')),
          ),
        ),
      ]),
      const SizedBox(height: 10),
      Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: c.fill, borderRadius: BorderRadius.circular(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Free between (optional)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.ink)),
          const SizedBox(height: 6),
          _DateTimeRow(label: 'Pickup', date: _from, time: _fromTime, onDate: (d) => _set(() => _from = d), onTime: (t) => _set(() => _fromTime = t)),
          const SizedBox(height: 6),
          _DateTimeRow(label: 'Return', date: _to, time: _toTime, onDate: (d) => _set(() => _to = d), onTime: (t) => _set(() => _toTime = t), firstDate: _from.isEmpty ? null : _from),
          if (_from.isNotEmpty || _to.isNotEmpty)
            Align(alignment: Alignment.centerRight, child: TextButton(onPressed: () => _set(() => _from = _to = ''), child: const Text('Clear'))),
        ]),
      ),
      const SizedBox(height: 10),
      if (_error.isNotEmpty)
        Text(_error, style: KLType.body(c.danger))
      else if (_data == null)
        const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
      else if (vehicles.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 32),
          child: Column(children: [
            Text('No cars here yet', style: TextStyle(fontWeight: FontWeight.w800, color: c.ink)),
            const SizedBox(height: 4),
            Text('Have a car to rent out? List it in My services → My cars.', textAlign: TextAlign.center, style: KLType.caption(c.inkSecondary)),
          ]),
        )
      else ...[
        for (final v in vehicles) _VehicleCard(api: widget.api, vehicle: v, onOpen: () => _open(v)),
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
            }, child: const Text('More cars')),
        ]),
      ],
      const SizedBox(height: 12),
      OutlinedButton.icon(
        key: const ValueKey('list-a-car'),
        onPressed: widget.onListCar,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(48),
          foregroundColor: c.ink,
          side: BorderSide(color: c.line, width: 1.5),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
        icon: const Icon(Icons.add_rounded, size: 20),
        label: const Text('List a car', style: TextStyle(fontWeight: FontWeight.w800)),
      ),
    ]);
  }
}

/* --------------------------- vehicle and booking --------------------------- */

/// A car: photos, facts, prices, the times already taken, and booking it
/// (the website's VehicleSheet). Pops with the new booking's id.
class _VehicleSheet extends StatefulWidget {
  const _VehicleSheet({required this.api, required this.id, required this.phone});
  final NeighbourApi api;
  final String id;
  final String phone;

  @override
  State<_VehicleSheet> createState() => _VehicleSheetState();
}

class _VehicleSheetState extends State<_VehicleSheet> {
  Json? _data;
  String _loadError = '';
  String _error = '';
  int _photo = 0;
  String _from = _rwDay(1);
  String _fromTime = '09:00';
  late String _to = _rwDay(3);
  String _toTime = '09:00';
  String _driver = 'self';
  String _handover = 'pickup';
  String _insurance = '';
  final Set<String> _extras = {};
  final _address = TextEditingController();
  final _name = TextEditingController();
  final _licence = TextEditingController();
  final _licenceYears = TextEditingController();
  final _age = TextEditingController();
  final _idNumber = TextEditingController();
  late final _phone = TextEditingController(text: widget.phone);
  bool _accept = false;
  bool _busy = false;
  Json? _price;
  bool _pricing = false;
  Timer? _debounce;
  int _seq = 0;

  Json get _v => nbMap(_data?['vehicle']);
  Json get _agreement => nbMap(_data?['agreement']);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    for (final t in [_address, _name, _licence, _licenceYears, _age, _idNumber, _phone]) {
      t.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final data = await widget.api.rentalVehicle(widget.id);
      if (!mounted) return;
      setState(() {
        _data = data;
        final o = nbMap(_v['options']);
        final required = nbList(o['insurance']).where((i) => i['required'] == true).toList();
        if (required.isNotEmpty && _insurance.isEmpty) _insurance = nbStr(required.first['id']);
        if (o['self_drive'] == false) _driver = 'chauffeur';
        if (o['pickup'] == false) _handover = o['delivery'] == true ? 'delivery' : 'airport';
      });
      _reprice();
    } catch (e) {
      if (mounted) setState(() => _loadError = nbError(e));
    }
  }

  Json get _choice => {
        'pickup_at': _fromRwanda(_from, _fromTime),
        'return_at': _fromRwanda(_to, _toTime),
        'driver': _driver,
        'handover': _handover,
        if (_insurance.isNotEmpty) 'insurance_id': _insurance,
        'extras': _extras.toList(),
      };

  /// The server's price, 300 ms after the last change.
  void _reprice() {
    if (nbStr(_v['registration']).isNotEmpty) return; // the owner's own car
    final choice = _choice;
    if (nbStr(choice['pickup_at']).isEmpty || nbStr(choice['return_at']).isEmpty) {
      setState(() => _price = null);
      return;
    }
    _debounce?.cancel();
    setState(() => _pricing = true);
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      final seq = ++_seq;
      try {
        final data = await widget.api.priceRental(widget.id, choice);
        if (mounted && seq == _seq) {
          setState(() {
            _price = data;
            _pricing = false;
          });
        }
      } catch (e) {
        if (mounted && seq == _seq) {
          setState(() {
            _price = null;
            _pricing = false;
            _error = nbError(e);
          });
        }
      }
    });
  }

  void _change(VoidCallback change) {
    setState(() {
      change();
      _error = '';
    });
    _reprice();
  }

  Future<void> _book() async {
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      final data = await widget.api.bookRental(widget.id, {
        ..._choice,
        if (_handover != 'pickup') 'handover_address': _address.text.trim(),
        'accept_agreement': _accept,
        'driver_details': {
          'name': _name.text.trim(),
          'licence_number': _licence.text.trim(),
          if (_licenceYears.text.isNotEmpty) 'licence_years': int.tryParse(_licenceYears.text),
          if (_age.text.isNotEmpty) 'age': int.tryParse(_age.text),
          'id_number': _idNumber.text.trim(),
        },
        'phone': _phone.text.trim(),
      });
      if (mounted) Navigator.of(context).pop(nbStr(nbMap(data['booking'])['id']));
    } catch (e) {
      if (mounted) setState(() => _error = nbError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _box(BuildContext context, List<Widget> children) => Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: nbColors(context).fill, borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      );

  Widget _row(BuildContext context, String left, String right, {Color? color, bool bold = false}) {
    final c = nbColors(context);
    final style = TextStyle(fontSize: 12, color: color ?? c.inkSecondary, fontWeight: bold ? FontWeight.w800 : FontWeight.w400);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: Text(left, style: style)),
        const SizedBox(width: 8),
        Text(right, style: style.copyWith(fontWeight: FontWeight.w700)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    if (_data == null) {
      return SizedBox(height: 160, child: Center(child: _loadError.isEmpty ? const CircularProgressIndicator() : Text(_loadError, style: TextStyle(color: c.danger))));
    }
    final v = _v;
    final o = nbMap(v['options']);
    final t = nbMap(v['tariff']);
    final images = nbList(v['images']);
    final provider = nbMap(v['provider']);
    final location = nbMap(v['location']);
    final req = nbMap(_agreement['requirements']);
    final mine = nbStr(v['registration']).isNotEmpty;
    final p = nbMap(_price?['price']);
    final instant = v['instant_booking'] == true;
    final available = _price?['available'] == true;
    final insurance = nbList(o['insurance']);
    final extras = nbList(o['extras']);
    final busy = nbList(_data?['busy']);
    final prices = [('hourly_rwf', 'Per hour'), ('daily_rwf', 'Per day'), ('weekly_rwf', 'Per week'), ('monthly_rwf', 'Per month (30 days)')].where((e) => nbInt(t[e.$1]) > 0);
    final photoUrl = images.isEmpty ? null : widget.api.media(nbStr(images[_photo.clamp(0, images.length - 1)]['url']));
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        key: const ValueKey('vehicle-sheet'),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(nbStr(v['title']), style: KLType.title(c.ink)),
          const SizedBox(height: 8),
          if (photoUrl != null) ...[
            ClipRRect(borderRadius: BorderRadius.circular(16), child: Image.network(photoUrl, height: 180, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox.shrink())),
            if (images.length > 1)
              SizedBox(
                height: 48,
                child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.only(top: 6), children: [
                  for (var i = 0; i < images.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: InkWell(
                        onTap: () => setState(() => _photo = i),
                        child: Container(
                          decoration: BoxDecoration(border: Border.all(color: i == _photo ? c.primary : Colors.transparent, width: 2), borderRadius: BorderRadius.circular(8)),
                          child: ClipRRect(borderRadius: BorderRadius.circular(6), child: Image.network(widget.api.media(nbStr(images[i]['url'])) ?? '', width: 52, height: 36, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox(width: 52))),
                        ),
                      ),
                    ),
                ]),
              ),
            const SizedBox(height: 8),
          ],
          Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            _VehicleStatusPill(nbStr(v['status'])),
            Text(nbStr(v['category_label']), style: KLType.caption(c.inkSecondary)),
            Text(_cap(nbStr(v['transmission'])), style: KLType.caption(c.inkSecondary)),
            Text(_cap(nbStr(v['fuel'])), style: KLType.caption(c.inkSecondary)),
            Text('${nbInt(v['seats'])} seats', style: KLType.caption(c.inkSecondary)),
          ]),
          _iconLine(context, Icons.place_outlined, nbStr(location['label'])),
          if (nbStr(v['description']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(nbStr(v['description']), style: KLType.body(c.inkSecondary))),
          if (provider.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text('${tr('Owner:')} ${nbStr(provider['display_name'])}', style: KLType.body(c.ink))),
          const SizedBox(height: 10),
          _box(context, [
            Text('Prices', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: c.ink)),
            for (final (k, label) in prices) _row(context, tr(label), nbRwf(t[k])),
            for (final cu in nbList(t['custom'])) _row(context, '${nbStr(cu['label'])} (${nbInt(cu['hours'])} h)', nbRwf(cu['price_rwf'])),
            if (nbInt(t['min_hours']) > 1) Text('Shortest rental: ${nbInt(t['min_hours'])} hours', style: KLType.caption(c.inkTertiary)),
            for (final d in nbList(t['discounts'])) Text('${nbInt(d['percent'])}% off from ${nbInt(d['min_days'])} days', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: c.success)),
            if (nbInt(v['deposit_rwf']) > 0) _row(context, tr('Refundable deposit'), nbRwf(v['deposit_rwf'])),
            if (nbInt(o['mileage_km_per_day']) > 0)
              Text('${nbInt(o['mileage_km_per_day'])} km a day included${nbInt(o['extra_km_rwf']) > 0 ? ', then ${nbRwf(o['extra_km_rwf'])} per km' : ''}', style: KLType.caption(c.inkTertiary)),
          ]),
          if (busy.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('Already taken', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: c.ink)),
            for (final b in busy.take(8))
              Text('${_whenText(b['from'])} → ${_whenText(b['to'])}${b['reason'] == 'maintenance' ? ' · ${tr('In maintenance')}' : ''}', style: KLType.caption(c.inkSecondary)),
          ],
          const SizedBox(height: 12),
          if (mine)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: c.warningSoft, borderRadius: BorderRadius.circular(12)),
              child: Text('This is your car. Change it in My services → My cars.', style: TextStyle(fontSize: 12, color: c.warning)),
            )
          else ...[
            Divider(color: c.line),
            Text('Book this car', style: TextStyle(fontWeight: FontWeight.w900, color: c.ink)),
            const SizedBox(height: 8),
            _DateTimeRow(label: 'Pickup', date: _from, time: _fromTime, onDate: (d) => _change(() => _from = d), onTime: (t) => _change(() => _fromTime = t)),
            const SizedBox(height: 8),
            _DateTimeRow(label: 'Return', date: _to, time: _toTime, onDate: (d) => _change(() => _to = d), onTime: (t) => _change(() => _toTime = t), firstDate: _from),
            const SizedBox(height: 8),
            if (o['self_drive'] != false && o['chauffeur'] == true)
              Wrap(spacing: 6, runSpacing: 6, children: [
                NbChip(label: 'I drive', selected: _driver == 'self', onTap: () => _change(() => _driver = 'self')),
                NbChip(label: 'With a driver (${nbRwf(o['chauffeur_rwf_per_day'])} a day)', selected: _driver == 'chauffeur', onTap: () => _change(() => _driver = 'chauffeur')),
              ]),
            if (o['delivery'] == true || o['airport'] == true) ...[
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: [
                if (o['pickup'] != false) NbChip(label: 'I collect it', selected: _handover == 'pickup', onTap: () => _change(() => _handover = 'pickup')),
                if (o['delivery'] == true)
                  NbChip(label: 'Bring it to me${nbInt(o['delivery_rwf']) > 0 ? ' (${nbRwf(o['delivery_rwf'])})' : ''}', selected: _handover == 'delivery', onTap: () => _change(() => _handover = 'delivery')),
                if (o['airport'] == true)
                  NbChip(label: 'Airport${nbInt(o['airport_rwf']) > 0 ? ' (${nbRwf(o['airport_rwf'])})' : ''}', selected: _handover == 'airport', onTap: () => _change(() => _handover = 'airport')),
              ]),
            ],
            if (_handover != 'pickup') ...[
              const SizedBox(height: 8),
              TextField(
                controller: _address,
                maxLength: 200,
                decoration: InputDecoration(isDense: true, counterText: '', hintText: tr(_handover == 'airport' ? 'Flight number and arrival time' : 'Where should the car be brought?')),
              ),
            ],
            if (insurance.isNotEmpty) ...[
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: _insurance,
                isExpanded: true,
                decoration: InputDecoration(isDense: true, labelText: tr('Insurance')),
                items: [
                  if (!insurance.any((i) => i['required'] == true)) DropdownMenuItem(value: '', child: Text('No extra insurance')),
                  for (final i in insurance)
                    DropdownMenuItem(
                      value: nbStr(i['id']),
                      child: Text(
                        '${nbStr(i['name'])}${nbInt(i['rwf_per_day']) > 0 ? ' · ${nbRwf(i['rwf_per_day'])} ${tr('a day')}' : ''}${i['required'] == true ? ' (${tr('required')})' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (x) => _change(() => _insurance = x ?? ''),
              ),
            ],
            if (extras.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('Extras', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.inkSecondary)),
              for (final x in extras)
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _extras.contains(nbStr(x['id'])),
                  onChanged: (on) => _change(() => on == true ? _extras.add(nbStr(x['id'])) : _extras.remove(nbStr(x['id']))),
                  title: Text('${nbStr(x['name'])}  ${nbRwf(x['price_rwf'])}${x['per'] == 'day' ? ' ${tr('a day')}' : ''}', style: TextStyle(fontSize: 12, color: c.ink)),
                ),
            ],
            const SizedBox(height: 8),
            Container(
              key: const ValueKey('rental-price'),
              child: _box(context, [
                if (p.isNotEmpty) ...[
                  for (final l in nbList(p['lines']))
                    _row(context, nbStr(l['label']), nbInt(l['amount_rwf']) < 0 ? '− ${nbRwf(-nbInt(l['amount_rwf']))}' : nbRwf(l['amount_rwf']), color: l['kind'] == 'discount' ? c.success : null),
                  if (nbInt(p['deposit_rwf']) > 0) _row(context, tr('Refundable deposit (comes back after the return)'), nbRwf(p['deposit_rwf'])),
                  Divider(height: 10, color: c.line),
                  _row(context, tr(instant ? 'To pay now' : 'Total (paid once accepted)'), nbRwf(p['total_rwf']), color: c.ink, bold: true),
                  for (final m in nbMap(p['errors']).values) Text(nbStr(m), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: c.danger)),
                ] else
                  Text(_pricing ? 'Working out the price…' : 'Choose the dates to see the price.', style: KLType.caption(c.inkTertiary)),
                if (_price != null && !available && nbStr(_price?['unavailable_reason']).isNotEmpty)
                  Text(nbStr(_price?['unavailable_reason']), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: c.danger)),
              ]),
            ),
            if (_driver == 'self') ...[
              const SizedBox(height: 10),
              Text('The driver', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.inkSecondary)),
              const SizedBox(height: 4),
              TextField(controller: _name, maxLength: 80, decoration: InputDecoration(isDense: true, counterText: '', hintText: tr('Full name'))),
              const SizedBox(height: 6),
              if (req['licence_required'] != false) ...[
                TextField(controller: _licence, maxLength: 40, decoration: InputDecoration(isDense: true, counterText: '', hintText: tr('Licence number'))),
                const SizedBox(height: 6),
              ],
              Row(children: [
                if (nbInt(req['min_age']) > 0)
                  Expanded(child: TextField(controller: _age, keyboardType: TextInputType.number, inputFormatters: [..._digits, LengthLimitingTextInputFormatter(3)], decoration: InputDecoration(isDense: true, hintText: tr('Age')))),
                if (nbInt(req['min_age']) > 0 && nbInt(req['licence_years_min']) > 0) const SizedBox(width: 8),
                if (nbInt(req['licence_years_min']) > 0)
                  Expanded(
                    child: TextField(controller: _licenceYears, keyboardType: TextInputType.number, inputFormatters: [..._digits, LengthLimitingTextInputFormatter(2)], decoration: InputDecoration(isDense: true, hintText: tr('Years with a licence'))),
                  ),
              ]),
            ],
            if (req['id_required'] == true) ...[
              const SizedBox(height: 6),
              TextField(controller: _idNumber, maxLength: 40, decoration: InputDecoration(isDense: true, counterText: '', hintText: tr('ID or passport number'))),
            ],
            const SizedBox(height: 6),
            TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: InputDecoration(isDense: true, hintText: tr('Mobile money number'))),
            const SizedBox(height: 8),
            Container(
              key: const ValueKey('rental-agreement'),
              decoration: BoxDecoration(border: Border.all(color: c.line), borderRadius: BorderRadius.circular(12)),
              child: ExpansionTile(
                dense: true,
                shape: const Border(),
                title: Text('Rental agreement', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: c.ink)),
                childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (nbStr(_agreement['terms']).isNotEmpty)
                    Text(nbStr(_agreement['terms']), style: KLType.caption(c.ink))
                  else
                    Text("The owner has not written their own terms. KitchenLink's rules apply.", style: KLType.caption(c.inkSecondary)),
                  if (nbStr(_agreement['fuel_policy']).isNotEmpty) Text('${tr('Fuel:')} ${nbStr(_agreement['fuel_policy'])}', style: KLType.caption(c.ink)),
                  if (nbStr(_agreement['late_return']).isNotEmpty) Text('${tr('Late return:')} ${nbStr(_agreement['late_return'])}', style: KLType.caption(c.ink)),
                  if (nbInt(req['min_age']) > 0) Text('The driver must be at least ${nbInt(req['min_age'])}.', style: KLType.caption(c.ink)),
                  if (nbInt(req['licence_years_min']) > 0) Text('A licence held for at least ${nbInt(req['licence_years_min'])} years.', style: KLType.caption(c.ink)),
                  if (nbStr(req['other']).isNotEmpty) Text(nbStr(req['other']), style: KLType.caption(c.ink)),
                  Text('Extra charges at the return come out of the deposit, and you can dispute them.', style: KLType.caption(c.inkSecondary)),
                ],
              ),
            ),
            CheckboxListTile(
              key: const ValueKey('accept-agreement'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _accept,
              onChanged: (on) => setState(() => _accept = on == true),
              title: Text('I have read and accept the rental agreement.', style: TextStyle(fontSize: 12, color: c.ink)),
            ),
            Text(instant ? 'Booked as soon as you pay.' : 'The owner accepts your request first (within 24 hours), then you pay.', style: KLType.caption(c.inkTertiary)),
            const SizedBox(height: 8),
            FilledButton.icon(
              key: const ValueKey('book-car'),
              onPressed: _busy || !_accept || !available ? null : _book,
              icon: const Icon(Icons.check_rounded, size: 18),
              label: Text(instant ? 'Book and pay${p.isNotEmpty ? ' ${nbRwf(p['total_rwf'])}' : ''}' : 'Send the request'),
            ),
            const SizedBox(height: 6),
            Row(children: [
              if (nbStr(provider['handle']).isNotEmpty)
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _message(context, widget.api, nbStr(provider['handle']), (m) => setState(() => _error = m)),
                    icon: const Icon(Icons.chat_bubble_outline_rounded, size: 18),
                    label: const Text('Message the owner'),
                  ),
                ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: nbStr(provider['handle']).isEmpty
                    ? null
                    : () async {
                        final sent = await showNbReport(context, api: widget.api, handle: nbStr(provider['handle']), name: nbStr(provider['display_name']), vehicleId: nbStr(v['id']));
                        if (sent && context.mounted) nbSnack(context, 'Thank you. KitchenLink will look at it.');
                      },
                icon: const Icon(Icons.flag_outlined, size: 18),
                label: const Text('Report'),
              ),
            ]),
          ],
          _errorText(context, _error),
        ]),
      ),
    );
  }
}

/// A rental booking inside the bookings' sheet (the website's RentalBooking):
/// the period, the money and each side's next step. [run] is the sheet's own
/// call runner (it shows the new booking or the server's message).
class _RentalBooking extends StatefulWidget {
  const _RentalBooking({required this.api, required this.booking, required this.run, required this.busy});
  final NeighbourApi api;
  final Json booking;
  final Future<void> Function(Future<Json> Function() action) run;
  final bool busy;

  @override
  State<_RentalBooking> createState() => _RentalBookingState();
}

class _RentalBookingState extends State<_RentalBooking> {
  bool _disputing = false;
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final b = widget.booking;
    final r = nbMap(b['rental']);
    final vehicle = nbMap(r['vehicle']);
    final details = nbMap(r['driver_details']);
    final role = nbStr(b['role']);
    final status = nbStr(b['status']);
    final charges = nbList(r['extra_charges']);
    final imageUrl = widget.api.media(nbStr(vehicle['image_url']));
    final icon = Container(width: 72, height: 52, decoration: BoxDecoration(color: c.warningSoft, borderRadius: BorderRadius.circular(12)), child: const Icon(Icons.directions_car_rounded, color: Color(0xFF8A5332)));
    Widget line(String left, String right, {Color? color, bool bold = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 1),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Text(left, style: TextStyle(fontSize: 12, color: color ?? c.inkSecondary, fontWeight: bold ? FontWeight.w800 : FontWeight.w400))),
            const SizedBox(width: 8),
            Text(right, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color ?? (bold ? c.ink : c.inkSecondary))),
          ]),
        );
    final expires = nbStr(b['expires_at']).isNotEmpty ? _whenText(b['expires_at']) : '';
    return Column(key: const ValueKey('rental-booking'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        if (imageUrl == null || imageUrl.isEmpty) icon else ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.network(imageUrl, width: 72, height: 52, fit: BoxFit.cover, errorBuilder: (_, _, _) => icon)),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${tr('From')} ${_whenText(r['pickup_at'])}', style: KLType.caption(c.ink)),
            Text('${tr('To')} ${_whenText(r['return_at'])}', style: KLType.caption(c.ink)),
            if (nbStr(vehicle['registration']).isNotEmpty) Text('${tr('Plate:')} ${nbStr(vehicle['registration'])}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.ink)),
          ]),
        ),
      ]),
      const SizedBox(height: 6),
      Text(
        '${tr(r['driver'] == 'chauffeur' ? 'With a driver' : 'Self-drive')} · ${tr(r['handover'] == 'delivery' ? 'Brought to you' : r['handover'] == 'airport' ? 'Airport' : 'Collected')}${nbStr(r['handover_address']).isNotEmpty ? ' · ${nbStr(r['handover_address'])}' : ''}',
        style: KLType.caption(c.inkSecondary),
      ),
      if (nbStr(details['name']).isNotEmpty)
        Text('${tr('Driver:')} ${nbStr(details['name'])}${nbStr(details['licence_number']).isNotEmpty ? ' · ${nbStr(details['licence_number'])}' : ''}', style: KLType.caption(c.inkSecondary)),
      const SizedBox(height: 6),
      Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: c.fill, borderRadius: BorderRadius.circular(12)),
        child: Column(children: [
          for (final l in nbList(r['lines']))
            line(nbStr(l['label']), nbInt(l['amount_rwf']) < 0 ? '− ${nbRwf(-nbInt(l['amount_rwf']))}' : nbRwf(l['amount_rwf']), color: l['kind'] == 'discount' ? c.success : null),
          if (nbInt(r['deposit_rwf']) > 0) line(tr('Refundable deposit'), nbRwf(r['deposit_rwf'])),
          Divider(height: 10, color: c.line),
          line(tr('Total'), nbRwf(b['price_rwf']), bold: true),
        ]),
      ),
      if (status == 'requested' && role == 'customer')
        _note1(context, '${tr('Waiting for the owner to accept')}${expires.isNotEmpty ? ' (${tr('until')} $expires)' : ''}. ${tr('You pay once they accept.')}'),
      if (b['can_accept'] == true)
        Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: c.warningSoft, borderRadius: BorderRadius.circular(16)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('${tr('New request')}${expires.isNotEmpty ? ': ${tr('answer by')} $expires' : ''}. ${tr('Or decline it below.')}', style: TextStyle(fontSize: 12, color: c.warning)),
            const SizedBox(height: 8),
            FilledButton.icon(
              key: const ValueKey('accept-rental'),
              onPressed: widget.busy ? null : () => widget.run(() => widget.api.acceptRental(nbStr(b['id']))),
              icon: const Icon(Icons.check_rounded, size: 18),
              label: const Text('Accept the request'),
            ),
          ]),
        ),
      if (role == 'customer' && status == 'confirmed' && nbStr(b['confirmation_code']).isNotEmpty)
        Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: c.successSoft, borderRadius: BorderRadius.circular(16)),
          child: Column(children: [
            Text('Your code: give it to the owner when you collect the car', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: c.success)),
            const SizedBox(height: 4),
            Text(nbStr(b['confirmation_code']), style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900, letterSpacing: 8, color: c.success)),
          ]),
        ),
      if (b['can_handover'] == true) _HandoverForm(api: widget.api, booking: b, run: widget.run, busy: widget.busy),
      if (nbStr(b['handover_blocked']).isNotEmpty)
        Padding(padding: const EdgeInsets.only(top: 4), child: Text(nbStr(b['handover_blocked']), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: c.warning))),
      if (nbMap(r['pickup']).isNotEmpty) _ConditionRecord(api: widget.api, title: 'Handed over', record: nbMap(r['pickup'])),
      if (b['can_return'] == true) _ReturnForm(api: widget.api, booking: b, run: widget.run, busy: widget.busy),
      if (nbMap(r['return']).isNotEmpty) _ConditionRecord(api: widget.api, title: 'Returned', record: nbMap(r['return'])),
      if (charges.isNotEmpty)
        Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(border: Border.all(color: c.line), borderRadius: BorderRadius.circular(12)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Extra charges (from the deposit)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: c.ink)),
            for (final ch in charges) line('${nbStr(ch['label'])}${nbStr(ch['note']).isNotEmpty ? ' · ${nbStr(ch['note'])}' : ''}', nbRwf(ch['amount_rwf'])),
            Divider(height: 10, color: c.line),
            line(tr('In all'), nbRwf(r['extra_charges_rwf']), bold: true),
            if (r['charges_status'] == 'disputed') Text('Disputed: KitchenLink will decide.', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: c.warning)),
            if (r['charges_status'] == 'resolved') Text('${tr('KitchenLink decided:')} ${nbRwf(b['fee_rwf'])} ${tr('kept by the owner.')}', style: KLType.caption(c.inkSecondary)),
          ]),
        ),
      if (b['can_answer_charges'] == true && !_disputing)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(children: [
            Expanded(
              child: FilledButton(
                key: const ValueKey('accept-charges'),
                onPressed: widget.busy ? null : () => widget.run(() => widget.api.answerRentalCharges(nbStr(b['id']), {'decision': 'accept'})),
                child: const Text('Accept the charges'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(child: OutlinedButton(onPressed: () => setState(() => _disputing = true), child: const Text('Dispute'))),
          ]),
        ),
      if (_disputing)
        Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: c.warningSoft, borderRadius: BorderRadius.circular(12)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(controller: _note, maxLength: 500, decoration: InputDecoration(isDense: true, counterText: '', hintText: tr('What do you disagree with?'))),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: OutlinedButton(onPressed: () => setState(() => _disputing = false), child: const Text('Back'))),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  onPressed: widget.busy
                      ? null
                      : () async {
                          await widget.run(() => widget.api.answerRentalCharges(nbStr(b['id']), {'decision': 'dispute', 'note': _note.text.trim()}));
                          if (mounted && nbMap(widget.booking['rental'])['charges_status'] == 'disputed') setState(() => _disputing = false);
                        },
                  child: const Text('Send'),
                ),
              ),
            ]),
          ]),
        ),
      if (status == 'completed' && r['deposit_refund_rwf'] != null)
        Padding(padding: const EdgeInsets.only(top: 6), child: Text('${tr('Deposit back to the customer:')} ${nbRwf(r['deposit_refund_rwf'])}.', style: KLType.caption(c.inkSecondary))),
    ]);
  }

  Widget _note1(BuildContext context, String text) {
    final c = nbColors(context);
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: c.warningSoft, borderRadius: BorderRadius.circular(12)),
      child: Text(text, style: TextStyle(fontSize: 12, color: c.warning)),
    );
  }
}

class _ConditionRecord extends StatelessWidget {
  const _ConditionRecord({required this.api, required this.title, required this.record});
  final NeighbourApi api;
  final String title;
  final Json record;

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final photos = (record['photos'] is List ? record['photos'] as List : const []).map(nbStr).toList();
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(border: Border.all(color: c.line), borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${tr(title)} ${_whenText(record['at'])}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: c.ink)),
        Text('${nbRwf(record['mileage_km']).replaceFirst('RWF ', '')} km · ${tr('fuel')} ${tr(_fuelLabel(nbStr(record['fuel_level'])))}', style: KLType.caption(c.inkSecondary)),
        if (nbStr(record['condition']).isNotEmpty) Text(nbStr(record['condition']), style: KLType.caption(c.inkSecondary)),
        if (nbStr(record['damage']).isNotEmpty) Text('${tr('Damage:')} ${nbStr(record['damage'])}', style: KLType.caption(c.inkSecondary)),
        if (photos.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Wrap(spacing: 6, runSpacing: 6, children: [
              for (final u in photos)
                ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.network(api.media(u) ?? '', width: 52, height: 52, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox(width: 52, height: 52))),
            ]),
          ),
      ]),
    );
  }
}

/// Mileage, fuel, condition and damage (the handover's and the return's).
class _ConditionFields extends StatelessWidget {
  const _ConditionFields({required this.mileage, required this.fuel, required this.condition, required this.damage, required this.onFuel});
  final TextEditingController mileage;
  final String fuel;
  final TextEditingController condition;
  final TextEditingController damage;
  final ValueChanged<String> onFuel;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: TextField(
              controller: mileage,
              keyboardType: TextInputType.number,
              inputFormatters: [..._digits, LengthLimitingTextInputFormatter(7)],
              decoration: InputDecoration(isDense: true, labelText: tr('Mileage (km)')),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: DropdownButtonFormField<String>(
              initialValue: fuel.isEmpty ? null : fuel,
              isExpanded: true,
              decoration: InputDecoration(isDense: true, labelText: tr('Fuel level')),
              items: [for (final (k, l) in _fuelLevels) DropdownMenuItem(value: k, child: Text(l))],
              onChanged: (v) => onFuel(v ?? ''),
            ),
          ),
        ]),
        const SizedBox(height: 6),
        TextField(controller: condition, maxLength: 500, decoration: InputDecoration(isDense: true, counterText: '', hintText: tr('Condition (optional)'))),
        const SizedBox(height: 6),
        TextField(controller: damage, maxLength: 500, decoration: InputDecoration(isDense: true, counterText: '', hintText: tr('Damage seen (optional)'))),
      ]);
}

/// Photos of the car at the handover or the return.
class _StagePhotos extends StatelessWidget {
  const _StagePhotos({required this.api, required this.booking, required this.stage, required this.run, required this.busy});
  final NeighbourApi api;
  final Json booking;
  final String stage;
  final Future<void> Function(Future<Json> Function() action) run;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final photos = nbList(nbMap(booking['rental'])['photos']).where((p) => p['stage'] == stage).toList();
    return Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
      for (final p in photos)
        ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.network(api.media(nbStr(p['url'])) ?? '', width: 48, height: 48, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox(width: 48, height: 48))),
      OutlinedButton.icon(
        onPressed: busy
            ? null
            : () async {
                final file = await _pickPhoto(context);
                if (file == null) return;
                await run(() => api.addRentalPhoto(nbStr(booking['id']), stage, file.name, file.bytes));
              },
        icon: const Icon(Icons.photo_camera_outlined, size: 18),
        label: const Text('Add a photo'),
      ),
    ]);
  }
}

/// A photo (JPG, PNG, WebP) from the phone, or null.
Future<NbFile?> _pickPhoto(BuildContext context) async {
  final file = await nbPickFile(context, allowPdf: false);
  if (file == null) return null;
  if (file.isVideo) {
    if (context.mounted) nbSnack(context, 'Add a photo (JPG, PNG, WebP).');
    return null;
  }
  return file;
}

class _HandoverForm extends StatefulWidget {
  const _HandoverForm({required this.api, required this.booking, required this.run, required this.busy});
  final NeighbourApi api;
  final Json booking;
  final Future<void> Function(Future<Json> Function() action) run;
  final bool busy;

  @override
  State<_HandoverForm> createState() => _HandoverFormState();
}

class _HandoverFormState extends State<_HandoverForm> {
  final _code = TextEditingController();
  final _mileage = TextEditingController();
  final _condition = TextEditingController();
  final _damage = TextEditingController();
  String _fuel = '';

  @override
  void dispose() {
    for (final t in [_code, _mileage, _condition, _damage]) {
      t.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final ready = _code.text.length == 4 && _mileage.text.isNotEmpty && _fuel.isNotEmpty;
    return Container(
      key: const ValueKey('handover-form'),
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(border: Border.all(color: c.line), borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Hand over the car', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: c.ink)),
        Text('Check the car with the customer, take photos, then enter their 4-digit code.', style: KLType.caption(c.inkTertiary)),
        const SizedBox(height: 6),
        _StagePhotos(api: widget.api, booking: widget.booking, stage: 'pickup', run: widget.run, busy: widget.busy),
        const SizedBox(height: 6),
        _ConditionFields(mileage: _mileage, fuel: _fuel, condition: _condition, damage: _damage, onFuel: (f) => setState(() => _fuel = f)),
        const SizedBox(height: 6),
        Row(children: [
          SizedBox(
            width: 110,
            child: TextField(
              controller: _code,
              keyboardType: TextInputType.number,
              inputFormatters: [..._digits, LengthLimitingTextInputFormatter(4)],
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(isDense: true, hintText: tr('Code')),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton(
              key: const ValueKey('handover-submit'),
              onPressed: !ready || widget.busy
                  ? null
                  : () => widget.run(() => widget.api.handoverRental(nbStr(widget.booking['id']), {
                        'code': _code.text,
                        'mileage_km': int.parse(_mileage.text),
                        'fuel_level': _fuel,
                        'condition': _condition.text.trim(),
                        'damage': _damage.text.trim(),
                      })),
              child: const Text('Hand over'),
            ),
          ),
        ]),
      ]),
    );
  }
}

class _ReturnForm extends StatefulWidget {
  const _ReturnForm({required this.api, required this.booking, required this.run, required this.busy});
  final NeighbourApi api;
  final Json booking;
  final Future<void> Function(Future<Json> Function() action) run;
  final bool busy;

  @override
  State<_ReturnForm> createState() => _ReturnFormState();
}

class _ReturnFormState extends State<_ReturnForm> {
  final _mileage = TextEditingController();
  final _condition = TextEditingController();
  final _damage = TextEditingController();
  String _fuel = '';
  final List<(TextEditingController, TextEditingController)> _charges = [];

  @override
  void dispose() {
    for (final t in [_mileage, _condition, _damage]) {
      t.dispose();
    }
    for (final (a, b) in _charges) {
      a.dispose();
      b.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final r = nbMap(widget.booking['rental']);
    final ready = _mileage.text.isNotEmpty && _fuel.isNotEmpty;
    return Container(
      key: const ValueKey('return-form'),
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(border: Border.all(color: c.line), borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('The car is back', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: c.ink)),
        if (nbInt(r['included_km']) > 0) Text('${nbInt(r['included_km'])} km included. Extra kilometres are added by themselves.', style: KLType.caption(c.inkTertiary)),
        const SizedBox(height: 6),
        _StagePhotos(api: widget.api, booking: widget.booking, stage: 'return', run: widget.run, busy: widget.busy),
        const SizedBox(height: 6),
        _ConditionFields(mileage: _mileage, fuel: _fuel, condition: _condition, damage: _damage, onFuel: (f) => setState(() => _fuel = f)),
        for (var i = 0; i < _charges.length; i++)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(children: [
              Expanded(child: TextField(controller: _charges[i].$1, maxLength: 80, decoration: InputDecoration(isDense: true, counterText: '', hintText: tr('Charge for (fuel, cleaning, damage…)')))),
              const SizedBox(width: 6),
              SizedBox(
                width: 100,
                child: TextField(controller: _charges[i].$2, keyboardType: TextInputType.number, inputFormatters: [..._digits, LengthLimitingTextInputFormatter(8)], decoration: const InputDecoration(isDense: true, hintText: 'RWF')),
              ),
              IconButton(
                tooltip: tr('Remove'),
                onPressed: () => setState(() {
                  final (a, b) = _charges.removeAt(i);
                  a.dispose();
                  b.dispose();
                }),
                icon: const Icon(Icons.delete_outline_rounded, size: 20),
              ),
            ]),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(onPressed: () => setState(() => _charges.add((TextEditingController(), TextEditingController()))), child: const Text('+ Add an extra charge')),
        ),
        Text('Charges come out of the deposit (${nbRwf(r['deposit_rwf'])} at most). The customer accepts them or KitchenLink decides.', style: KLType.caption(c.inkTertiary)),
        const SizedBox(height: 8),
        FilledButton(
          key: const ValueKey('return-submit'),
          onPressed: !ready || widget.busy
              ? null
              : () => widget.run(() => widget.api.returnRental(nbStr(widget.booking['id']), {
                    'mileage_km': int.parse(_mileage.text),
                    'fuel_level': _fuel,
                    'condition': _condition.text.trim(),
                    'damage': _damage.text.trim(),
                    'charges': [
                      for (final (label, amount) in _charges)
                        if (label.text.trim().isNotEmpty && amount.text.isNotEmpty) {'label': label.text.trim(), 'amount_rwf': int.parse(amount.text)},
                    ],
                  })),
          child: const Text('Record the return'),
        ),
      ]),
    );
  }
}

/* ---------------------------------- fleet ---------------------------------- */

/// The owner's cars and their rental agreement (the website's MyFleet).
class _MyFleet extends StatefulWidget {
  const _MyFleet({required this.api});
  final NeighbourApi api;

  @override
  State<_MyFleet> createState() => _MyFleetState();
}

class _MyFleetState extends State<_MyFleet> {
  Json? _data;
  String _loadError = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final data = await widget.api.myFleet();
      if (mounted) {
        setState(() {
          _data = data;
          _loadError = '';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _loadError = nbError(e));
    }
  }

  Future<void> _edit(Json? vehicle) async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => _VehicleForm(api: widget.api, vehicle: vehicle)));
    if (saved == true) _load();
  }

  Future<void> _agreement() async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => _AgreementForm(api: widget.api, agreement: nbMap(_data?['agreement']))));
    if (saved == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    if (_data == null) {
      return Center(child: _loadError.isEmpty ? const CircularProgressIndicator() : Padding(padding: const EdgeInsets.all(16), child: Text(_loadError, style: TextStyle(color: c.danger))));
    }
    final settings = nbMap(_data?['settings']);
    final vehicles = nbList(_data?['vehicles']);
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(key: const ValueKey('my-fleet'), padding: const EdgeInsets.fromLTRB(12, 4, 12, 24), children: [
        if (settings['car_rental'] == false)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: c.warningSoft, borderRadius: BorderRadius.circular(12)),
            child: Text('Car rental is paused by KitchenLink for now.', style: TextStyle(fontSize: 12, color: c.warning)),
          ),
        if (settings['review'] == true) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('New cars are checked by KitchenLink before customers see them.', style: KLType.caption(c.inkSecondary))),
        Row(children: [
          Expanded(child: FilledButton.icon(key: const ValueKey('add-vehicle'), onPressed: () => _edit(null), icon: const Icon(Icons.add_rounded, size: 18), label: const Text('Add a car'))),
          const SizedBox(width: 8),
          OutlinedButton.icon(key: const ValueKey('edit-agreement'), onPressed: _agreement, icon: const Icon(Icons.edit_outlined, size: 18), label: const Text('Rental agreement')),
        ]),
        const SizedBox(height: 10),
        if (vehicles.isEmpty)
          Padding(padding: const EdgeInsets.symmetric(vertical: 32), child: Text('No cars yet. Add your first car to rent it out.', textAlign: TextAlign.center, style: KLType.body(c.inkSecondary)))
        else
          for (final v in vehicles) _FleetCard(key: ValueKey('fleet-${nbStr(v['id'])}'), api: widget.api, vehicle: v, onEdit: () => _edit(v), onChanged: _load),
      ]),
    );
  }
}

class _FleetCard extends StatefulWidget {
  const _FleetCard({super.key, required this.api, required this.vehicle, required this.onEdit, required this.onChanged});
  final NeighbourApi api;
  final Json vehicle;
  final VoidCallback onEdit;
  final Future<void> Function() onChanged;

  @override
  State<_FleetCard> createState() => _FleetCardState();
}

class _FleetCardState extends State<_FleetCard> {
  String _error = '';
  bool _busy = false;
  bool _blocking = false;
  String _blockFrom = _rwDay();
  String _blockTo = _rwDay();
  String _blockReason = 'maintenance';

  String get _id => nbStr(widget.vehicle['id']);

  Future<void> _act(Future<Json> Function() action) async {
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      await action();
      await widget.onChanged();
    } catch (e) {
      if (mounted) setState(() => _error = nbError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final v = widget.vehicle;
    final review = nbMap(v['review']);
    final images = nbList(v['images']);
    final blocked = nbList(v['blocked']);
    return _VehicleCard(
      api: widget.api,
      vehicle: v,
      onOpen: widget.onEdit,
      footer: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(
            '${nbStr(v['registration'])}${nbInt(v['upcoming_rentals']) > 0 ? ' · ${nbInt(v['upcoming_rentals'])} ${tr('upcoming')}' : ''}${nbInt(v['requests']) > 0 ? ' · ${nbInt(v['requests'])} ${tr('to answer')}' : ''}',
            style: KLType.caption(c.inkSecondary),
          ),
          if (v['published'] == false) Text('Hidden from customers', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.inkTertiary)),
          if (review['status'] == 'pending') Text("Waiting for KitchenLink's check", style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.warning)),
          if (review['status'] == 'paused') Text('${tr('Paused by KitchenLink:')} ${nbStr(review['note'])}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.danger)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            for (final img in images)
              Stack(clipBehavior: Clip.none, children: [
                ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.network(widget.api.media(nbStr(img['url'])) ?? '', width: 48, height: 48, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox(width: 48, height: 48))),
                Positioned(
                  top: -8,
                  right: -8,
                  child: IconButton(
                    tooltip: tr('Remove photo'),
                    visualDensity: VisualDensity.compact,
                    onPressed: _busy ? null : () => _act(() => widget.api.deleteVehicleImage(_id, nbStr(img['id']))),
                    icon: const Icon(Icons.cancel_rounded, size: 18),
                  ),
                ),
              ]),
            if (images.length < 8)
              OutlinedButton.icon(
                onPressed: _busy
                    ? null
                    : () async {
                        final file = await _pickPhoto(context);
                        if (file != null) await _act(() => widget.api.addVehicleImage(_id, file.name, file.bytes));
                      },
                icon: const Icon(Icons.photo_camera_outlined, size: 16),
                label: const Text('Photo'),
              ),
          ]),
          for (final b in blocked)
            Row(children: [
              Expanded(child: Text('${tr(b['reason'] == 'maintenance' ? 'Maintenance' : 'Not available')}: ${_whenText(b['from'])} → ${_whenText(b['to'])}', style: KLType.caption(c.inkSecondary))),
              IconButton(tooltip: tr('Remove'), visualDensity: VisualDensity.compact, onPressed: _busy ? null : () => _act(() => widget.api.deleteVehicleBlock(_id, nbStr(b['id']))), icon: const Icon(Icons.close_rounded, size: 16)),
            ]),
          const SizedBox(height: 6),
          if (_blocking)
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: c.fill, borderRadius: BorderRadius.circular(12)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Expanded(child: _DayPick(label: 'From', date: _blockFrom, onDate: (d) => setState(() => _blockFrom = d))),
                  const SizedBox(width: 8),
                  Expanded(child: _DayPick(label: 'To', date: _blockTo, onDate: (d) => setState(() => _blockTo = d), firstDate: _blockFrom)),
                ]),
                const SizedBox(height: 6),
                DropdownButtonFormField<String>(
                  initialValue: _blockReason,
                  decoration: InputDecoration(isDense: true, labelText: tr('Why')),
                  items: const [DropdownMenuItem(value: 'maintenance', child: Text('Maintenance')), DropdownMenuItem(value: 'unavailable', child: Text('Not available'))],
                  onChanged: (v) => setState(() => _blockReason = v ?? 'maintenance'),
                ),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: OutlinedButton(onPressed: () => setState(() => _blocking = false), child: const Text('Back'))),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                      key: const ValueKey('block-save'),
                      onPressed: _busy
                          ? null
                          : () async {
                              await _act(() => widget.api.addVehicleBlock(_id, {'from': _fromRwanda(_blockFrom, '00:00'), 'to': _fromRwanda(_blockTo, '23:59'), 'reason': _blockReason}));
                              if (mounted && _error.isEmpty) setState(() => _blocking = false);
                            },
                      child: const Text('Block'),
                    ),
                  ),
                ]),
              ]),
            )
          else
            Wrap(spacing: 6, runSpacing: 6, children: [
              OutlinedButton.icon(onPressed: widget.onEdit, icon: const Icon(Icons.edit_outlined, size: 16), label: const Text('Edit')),
              OutlinedButton(key: const ValueKey('block-dates'), onPressed: () => setState(() => _blocking = true), child: const Text('Block dates')),
              OutlinedButton(onPressed: _busy ? null : () => _act(() => widget.api.updateVehicle(_id, {'published': v['published'] == false})), child: Text(v['published'] == false ? 'Show to customers' : 'Hide')),
              IconButton(
                tooltip: tr('Remove this car'),
                color: c.danger,
                onPressed: _busy
                    ? null
                    : () async {
                        if (!await nbConfirm(context, tr('Remove this car?'), yes: 'Remove')) return;
                        await _act(() => widget.api.deleteVehicle(_id));
                      },
                icon: const Icon(Icons.delete_outline_rounded),
              ),
            ]),
          _errorText(context, _error),
        ]),
      ),
    );
  }
}

/// One day (a block's start or end).
class _DayPick extends StatelessWidget {
  const _DayPick({required this.label, required this.date, required this.onDate, this.firstDate});
  final String label;
  final String date;
  final ValueChanged<String> onDate;
  final String? firstDate;

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: c.inkSecondary)),
      OutlinedButton(
        key: ValueKey('day-$label'),
        onPressed: () async {
          final first = DateTime.parse(firstDate ?? _rwDay());
          final current = DateTime.tryParse(date);
          final picked = await showDatePicker(context: context, firstDate: first, lastDate: first.add(const Duration(days: 365)), initialDate: current != null && !current.isBefore(first) ? current : first);
          if (picked == null) return;
          String two(int n) => n.toString().padLeft(2, '0');
          onDate('${picked.year}-${two(picked.month)}-${two(picked.day)}');
        },
        child: Text(_dayLabel(date)),
      ),
    ]);
  }
}

/// Add or edit a car: the make, model, year, price per day and plate in
/// front; everything else under "More details (optional)" (the website's VehicleForm).
class _VehicleForm extends StatefulWidget {
  const _VehicleForm({required this.api, this.vehicle});
  final NeighbourApi api;
  final Json? vehicle;

  @override
  State<_VehicleForm> createState() => _VehicleFormState();
}

class _Row2 {
  _Row2(Json row, List<String> keys) : values = {for (final k in keys) k: TextEditingController(text: _strOf(row[k]))}, flags = {'required': row['required'] == true}, per = nbStr(row['per']).isEmpty ? 'rental' : nbStr(row['per']), id = nbStr(row['id']);
  final Map<String, TextEditingController> values;
  final Map<String, bool> flags;
  String per;
  final String id;
  void dispose() {
    for (final t in values.values) {
      t.dispose();
    }
  }
}

class _VehicleFormState extends State<_VehicleForm> {
  late final Json _v = widget.vehicle ?? const {};
  late final Json _t = nbMap(_v['tariff']);
  late final Json _o = nbMap(_v['options']);
  late final _brand = TextEditingController(text: nbStr(_v['brand']));
  late final _model = TextEditingController(text: nbStr(_v['model']));
  late final _year = TextEditingController(text: _strOf(_v['year']));
  late final _daily = TextEditingController(text: _strOf(_t['daily_rwf']));
  late final _plate = TextEditingController(text: nbStr(_v['registration']));
  late String _category = nbStr(_v['category']).isEmpty ? 'sedan' : nbStr(_v['category']);
  late String _transmission = nbStr(_v['transmission']).isEmpty ? 'automatic' : nbStr(_v['transmission']);
  late String _fuel = nbStr(_v['fuel']).isEmpty ? 'petrol' : nbStr(_v['fuel']);
  late final _seats = TextEditingController(text: _strOf(_v['seats'] ?? 5));
  late final _hourly = TextEditingController(text: _strOf(_t['hourly_rwf']));
  late final _weekly = TextEditingController(text: _strOf(_t['weekly_rwf']));
  late final _monthly = TextEditingController(text: _strOf(_t['monthly_rwf']));
  late final _minHours = TextEditingController(text: _strOf(_t['min_hours'] ?? 1));
  late final List<_Row2> _custom = [for (final r in nbList(_t['custom'])) _Row2(r, ['label', 'hours', 'price_rwf'])];
  late final List<_Row2> _discounts = [for (final r in nbList(_t['discounts'])) _Row2(r, ['min_days', 'percent'])];
  late bool _selfDrive = _o['self_drive'] != false;
  late bool _chauffeur = _o['chauffeur'] == true;
  late final _chauffeurRwf = TextEditingController(text: _strOf(_o['chauffeur_rwf_per_day']));
  late bool _pickup = _o['pickup'] != false;
  late bool _delivery = _o['delivery'] == true;
  late final _deliveryRwf = TextEditingController(text: _strOf(_o['delivery_rwf']));
  late bool _airport = _o['airport'] == true;
  late final _airportRwf = TextEditingController(text: _strOf(_o['airport_rwf']));
  late final _mileage = TextEditingController(text: _strOf(_o['mileage_km_per_day']));
  late final _extraKm = TextEditingController(text: _strOf(_o['extra_km_rwf']));
  late final List<_Row2> _insurance = [for (final r in nbList(_o['insurance'])) _Row2(r, ['name', 'rwf_per_day'])];
  late final List<_Row2> _extras = [for (final r in nbList(_o['extras'])) _Row2(r, ['name', 'price_rwf'])];
  late final _deposit = TextEditingController(text: _strOf(_v['deposit_rwf']));
  late final _buffer = TextEditingController(text: _strOf(_v['buffer_minutes'] ?? 120));
  late bool _instant = _v['instant_booking'] == true;
  late final _description = TextEditingController(text: nbStr(_v['description']));
  late String _status = nbStr(_v['own_status']).isEmpty ? 'available' : nbStr(_v['own_status']);
  late final _area = TextEditingController(text: nbStr(nbMap(_v['location'])['label']));
  final _street = TextEditingController();
  late double? _lat = (nbMap(_v['location'])['lat'] as num?)?.toDouble();
  late double? _lng = (nbMap(_v['location'])['lng'] as num?)?.toDouble();
  NbFile? _photo;
  bool _more = false;
  bool _busy = false;
  bool _locating = false;
  String _error = '';

  bool get _editing => widget.vehicle != null;

  @override
  void dispose() {
    for (final t in [_brand, _model, _year, _daily, _plate, _seats, _hourly, _weekly, _monthly, _minHours, _chauffeurRwf, _deliveryRwf, _airportRwf, _mileage, _extraKm, _deposit, _buffer, _description, _area, _street]) {
      t.dispose();
    }
    for (final r in [..._custom, ..._discounts, ..._insurance, ..._extras]) {
      r.dispose();
    }
    super.dispose();
  }

  Future<void> _here() async {
    setState(() => _locating = true);
    final p = await gps.currentPosition();
    if (!mounted) return;
    setState(() {
      _locating = false;
      if (p != null) {
        _lat = p.lat;
        _lng = p.lng;
      }
    });
    nbSnack(context, p == null ? 'Could not get your location. Allow location access and try again.' : 'Your location is saved with the car.');
  }

  int? _n(TextEditingController t) => _numOrNull(t.text);

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = '';
    });
    final label = [_street.text.trim(), _area.text.trim()].where((s) => s.isNotEmpty).join(', ');
    final body = <String, dynamic>{
      'brand': _brand.text.trim(),
      'model': _model.text.trim(),
      'year': _n(_year),
      'registration': _plate.text.trim(),
      'category': _category,
      'transmission': _transmission,
      'fuel': _fuel,
      'seats': _n(_seats),
      'description': _description.text.trim(),
      'status': _status,
      'tariff': {
        'hourly_rwf': _n(_hourly),
        'daily_rwf': _n(_daily),
        'weekly_rwf': _n(_weekly),
        'monthly_rwf': _n(_monthly),
        'min_hours': _n(_minHours) ?? 1,
        'custom': [
          for (final r in _custom) {if (r.id.isNotEmpty) 'id': r.id, 'label': r.values['label']!.text.trim(), 'hours': _numOrNull(r.values['hours']!.text), 'price_rwf': _numOrNull(r.values['price_rwf']!.text)},
        ],
        'discounts': [for (final r in _discounts) {'min_days': _numOrNull(r.values['min_days']!.text), 'percent': _numOrNull(r.values['percent']!.text)}],
      },
      'options': {
        'self_drive': _selfDrive,
        'chauffeur': _chauffeur,
        'chauffeur_rwf_per_day': _n(_chauffeurRwf),
        'pickup': _pickup,
        'delivery': _delivery,
        'delivery_rwf': _n(_deliveryRwf),
        'airport': _airport,
        'airport_rwf': _n(_airportRwf),
        'mileage_km_per_day': _n(_mileage),
        'extra_km_rwf': _n(_extraKm),
        'insurance': [
          for (final r in _insurance) {if (r.id.isNotEmpty) 'id': r.id, 'name': r.values['name']!.text.trim(), 'rwf_per_day': _numOrNull(r.values['rwf_per_day']!.text), 'required': r.flags['required'] == true},
        ],
        'extras': [
          for (final r in _extras) {if (r.id.isNotEmpty) 'id': r.id, 'name': r.values['name']!.text.trim(), 'price_rwf': _numOrNull(r.values['price_rwf']!.text), 'per': r.per},
        ],
      },
      'deposit_rwf': _n(_deposit) ?? 0,
      'buffer_minutes': _n(_buffer) ?? 120,
      'instant_booking': _instant,
      if (label.isNotEmpty) 'location': {'label': label, 'lat': _lat, 'lng': _lng},
    };
    try {
      final data = _editing ? await widget.api.updateVehicle(nbStr(_v['id']), body) : await widget.api.createVehicle(body);
      final id = nbStr(nbMap(data['vehicle'])['id']);
      if (!_editing && _photo != null && id.isNotEmpty) {
        try {
          await widget.api.addVehicleImage(id, _photo!.name, _photo!.bytes);
        } catch (e) {
          if (mounted) nbSnack(context, nbError(e));
        }
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = nbError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _num(TextEditingController t, String label, {int max = 8, String? hint}) => TextField(
        controller: t,
        keyboardType: TextInputType.number,
        inputFormatters: [..._digits, LengthLimitingTextInputFormatter(max)],
        decoration: InputDecoration(isDense: true, labelText: tr(label), hintText: hint == null ? null : tr(hint)),
      );

  Widget _check(String label, bool value, ValueChanged<bool> onChanged) => CheckboxListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        value: value,
        onChanged: (v) => setState(() => onChanged(v == true)),
        title: Text(label, style: const TextStyle(fontSize: 13)),
      );

  Widget _rows(String title, List<_Row2> rows, _Row2 Function() blank, Widget Function(_Row2 row) render) {
    final c = nbColors(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(title, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.inkSecondary)),
      for (final r in rows)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(children: [
            Expanded(child: render(r)),
            IconButton(
              tooltip: tr('Remove'),
              onPressed: () => setState(() {
                rows.remove(r);
                r.dispose();
              }),
              icon: const Icon(Icons.delete_outline_rounded, size: 20),
            ),
          ]),
        ),
      Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: () => setState(() => rows.add(blank())), child: const Text('+ Add'))),
    ]);
  }

  Widget _small(TextEditingController t, String hint, {bool digits = false, int max = 60}) => TextField(
        controller: t,
        keyboardType: digits ? TextInputType.number : TextInputType.text,
        inputFormatters: [if (digits) ..._digits, LengthLimitingTextInputFormatter(max)],
        decoration: InputDecoration(isDense: true, hintText: tr(hint)),
      );

  Widget _drop(String label, String value, List<(String, String)> options, ValueChanged<String> onChanged) => DropdownButtonFormField<String>(
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(isDense: true, labelText: tr(label)),
        items: [for (final (k, l) in options) DropdownMenuItem(value: k, child: Text(l))],
        onChanged: (v) => setState(() => onChanged(v ?? value)),
      );

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    const gap = SizedBox(height: 10);
    return Scaffold(
      backgroundColor: c.canvas,
      appBar: AppBar(title: Text(_editing ? 'Edit the car' : 'Add a car')),
      body: SafeArea(
        top: false,
        child: ListView(key: const ValueKey('vehicle-form'), padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
          Row(children: [
            Expanded(child: TextField(key: const ValueKey('vehicle-brand'), controller: _brand, maxLength: 40, decoration: InputDecoration(isDense: true, counterText: '', labelText: tr('Make'), hintText: 'Toyota'))),
            const SizedBox(width: 8),
            Expanded(child: TextField(key: const ValueKey('vehicle-model'), controller: _model, maxLength: 40, decoration: InputDecoration(isDense: true, counterText: '', labelText: tr('Model'), hintText: 'RAV4'))),
          ]),
          gap,
          Row(children: [
            Expanded(child: KeyedSubtree(key: const ValueKey('vehicle-year'), child: _num(_year, 'Year', max: 4, hint: '2020'))),
            const SizedBox(width: 8),
            Expanded(child: KeyedSubtree(key: const ValueKey('vehicle-daily'), child: _num(_daily, 'Price per day (RWF)', hint: '40000'))),
          ]),
          gap,
          TextField(
            key: const ValueKey('vehicle-plate'),
            controller: _plate,
            maxLength: 20,
            textCapitalization: TextCapitalization.characters,
            decoration: InputDecoration(isDense: true, counterText: '', labelText: tr('Plate number'), hintText: 'RAD 123 A', helperText: tr('Only you, KitchenLink and confirmed customers see it.')),
          ),
          if (!_editing) ...[
            gap,
            Row(children: [
              OutlinedButton.icon(
                onPressed: () async {
                  final file = await _pickPhoto(context);
                  if (file != null) setState(() => _photo = file);
                },
                icon: const Icon(Icons.photo_camera_outlined, size: 18),
                label: Text(_photo == null ? 'Photo (optional)' : 'Change the photo'),
              ),
              if (_photo != null) ...[const SizedBox(width: 8), ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.memory(_photo!.bytes, width: 64, height: 44, fit: BoxFit.cover))],
            ]),
          ],
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(key: const ValueKey('vehicle-more'), onPressed: () => setState(() => _more = !_more), child: Text(_more ? 'Fewer details' : 'More details (optional)')),
          ),
          if (_more) ...[
            Row(children: [
              Expanded(child: _drop('Kind', _category, _carCategories, (v) => _category = v)),
              const SizedBox(width: 8),
              Expanded(child: _num(_seats, 'Seats', max: 2)),
            ]),
            gap,
            Row(children: [
              Expanded(child: _drop('Gearbox', _transmission, const [('automatic', 'Automatic'), ('manual', 'Manual')], (v) => _transmission = v)),
              const SizedBox(width: 8),
              Expanded(child: _drop('Fuel', _fuel, [for (final k in ['petrol', 'diesel', 'hybrid', 'electric']) (k, _cap(k))], (v) => _fuel = v)),
            ]),
            gap,
            Text('Where customers collect it', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.inkSecondary)),
            const SizedBox(height: 6),
            TextField(controller: _area, maxLength: 60, decoration: InputDecoration(isDense: true, counterText: '', labelText: tr('Area'))),
            const SizedBox(height: 6),
            TextField(controller: _street, maxLength: 120, decoration: InputDecoration(isDense: true, counterText: '', labelText: tr('Street or place'))),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _locating ? null : _here,
                icon: Icon(_lat != null ? Icons.check_circle_outline_rounded : Icons.my_location_rounded, size: 18),
                label: Text(_locating ? 'Finding you…' : _lat != null ? 'Location saved. Update it' : 'Use where I am now'),
              ),
            ),
            Row(children: [
              Expanded(child: _num(_hourly, 'Per hour')),
              const SizedBox(width: 8),
              Expanded(child: _num(_weekly, 'Per week')),
              const SizedBox(width: 8),
              Expanded(child: _num(_monthly, 'Per month')),
            ]),
            gap,
            _num(_minHours, 'Shortest rental (hours)', max: 3),
            gap,
            _rows('Your own periods (for example Weekend, 48 hours)', _custom, () => _Row2(const {}, ['label', 'hours', 'price_rwf']), (r) => Row(children: [
                  Expanded(flex: 3, child: _small(r.values['label']!, 'Name', max: 30)),
                  const SizedBox(width: 6),
                  Expanded(flex: 2, child: _small(r.values['hours']!, 'Hours', digits: true, max: 4)),
                  const SizedBox(width: 6),
                  Expanded(flex: 2, child: _small(r.values['price_rwf']!, 'RWF', digits: true, max: 8)),
                ])),
            _rows('Discounts for long rentals', _discounts, () => _Row2(const {}, ['min_days', 'percent']), (r) => Row(children: [
                  Expanded(child: _small(r.values['percent']!, '% off', digits: true, max: 2)),
                  const SizedBox(width: 6),
                  Text('from', style: KLType.caption(c.inkSecondary)),
                  const SizedBox(width: 6),
                  Expanded(child: _small(r.values['min_days']!, 'days', digits: true, max: 2)),
                  const SizedBox(width: 6),
                  Text('days', style: KLType.caption(c.inkSecondary)),
                ])),
            Text('Driving', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.inkSecondary)),
            _check('Self-drive', _selfDrive, (v) => _selfDrive = v),
            _check('With a driver', _chauffeur, (v) => _chauffeur = v),
            if (_chauffeur) _num(_chauffeurRwf, 'Driver, RWF a day'),
            gap,
            Text('Getting the car', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.inkSecondary)),
            _check('The customer collects it', _pickup, (v) => _pickup = v),
            _check('I bring it to them', _delivery, (v) => _delivery = v),
            if (_delivery) _num(_deliveryRwf, 'Delivery fee, RWF (empty: free)'),
            _check('Airport pickup', _airport, (v) => _airport = v),
            if (_airport) _num(_airportRwf, 'Airport fee, RWF (empty: free)'),
            gap,
            Row(children: [
              Expanded(child: _num(_mileage, 'Km included a day', max: 4, hint: 'Empty: no limit')),
              const SizedBox(width: 8),
              Expanded(child: _num(_extraKm, 'Each km more (RWF)', max: 6)),
            ]),
            gap,
            Row(children: [
              Expanded(child: KeyedSubtree(key: const ValueKey('vehicle-deposit'), child: _num(_deposit, 'Refundable deposit (RWF)'))),
              const SizedBox(width: 8),
              Expanded(child: _num(_buffer, 'Time between rentals (minutes)', max: 4)),
            ]),
            gap,
            _rows('Insurance options', _insurance, () => _Row2(const {}, ['name', 'rwf_per_day']), (r) => Row(children: [
                  Expanded(flex: 3, child: _small(r.values['name']!, 'Name')),
                  const SizedBox(width: 6),
                  Expanded(flex: 2, child: _small(r.values['rwf_per_day']!, 'RWF a day', digits: true, max: 7)),
                  Checkbox(value: r.flags['required'] == true, onChanged: (v) => setState(() => r.flags['required'] = v == true)),
                  Text('Required', style: KLType.caption(c.inkSecondary)),
                ])),
            _rows('Extras (child seat, GPS…)', _extras, () => _Row2(const {}, ['name', 'price_rwf']), (r) => Row(children: [
                  Expanded(flex: 3, child: _small(r.values['name']!, 'Name')),
                  const SizedBox(width: 6),
                  Expanded(flex: 2, child: _small(r.values['price_rwf']!, 'RWF', digits: true, max: 7)),
                  const SizedBox(width: 6),
                  DropdownButton<String>(
                    value: r.per,
                    items: const [DropdownMenuItem(value: 'rental', child: Text('once')), DropdownMenuItem(value: 'day', child: Text('a day'))],
                    onChanged: (v) => setState(() => r.per = v ?? 'rental'),
                  ),
                ])),
            _check('Instant booking (customers pay at once, no request to accept)', _instant, (v) => _instant = v),
            gap,
            _drop('Status', _status, const [('available', 'Available'), ('maintenance', 'In maintenance'), ('inactive', 'Not offered')], (v) => _status = v),
            gap,
            TextField(controller: _description, maxLength: 1000, maxLines: 3, decoration: InputDecoration(labelText: tr('Description'))),
          ],
          _errorText(context, _error),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: OutlinedButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel'))),
            const SizedBox(width: 8),
            Expanded(child: FilledButton(key: const ValueKey('vehicle-save'), onPressed: _busy ? null : _save, child: const Text('Save'))),
          ]),
        ]),
      ),
    );
  }
}

/// The owner's rental agreement: customers read and accept it before booking.
class _AgreementForm extends StatefulWidget {
  const _AgreementForm({required this.api, required this.agreement});
  final NeighbourApi api;
  final Json agreement;

  @override
  State<_AgreementForm> createState() => _AgreementFormState();
}

class _AgreementFormState extends State<_AgreementForm> {
  late final Json _r = nbMap(widget.agreement['requirements']);
  late final _terms = TextEditingController(text: nbStr(widget.agreement['terms']));
  late final _fuel = TextEditingController(text: nbStr(widget.agreement['fuel_policy']));
  late final _late = TextEditingController(text: nbStr(widget.agreement['late_return']));
  late final _minAge = TextEditingController(text: _strOf(_r['min_age']));
  late final _years = TextEditingController(text: _strOf(_r['licence_years_min']));
  late final _other = TextEditingController(text: nbStr(_r['other']));
  late bool _licence = _r['licence_required'] != false;
  late bool _id = _r['id_required'] == true;
  bool _busy = false;
  String _error = '';

  @override
  void dispose() {
    for (final t in [_terms, _fuel, _late, _minAge, _years, _other]) {
      t.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      await widget.api.updateRentalAgreement({
        'terms': _terms.text.trim(),
        'fuel_policy': _fuel.text.trim(),
        'late_return': _late.text.trim(),
        'requirements': {
          'min_age': _numOrNull(_minAge.text),
          'licence_years_min': _numOrNull(_years.text),
          'licence_required': _licence,
          'id_required': _id,
          'other': _other.text.trim(),
        },
      });
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = nbError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    const gap = SizedBox(height: 10);
    return Scaffold(
      backgroundColor: c.canvas,
      appBar: AppBar(title: const Text('Rental agreement')),
      body: SafeArea(
        top: false,
        child: ListView(key: const ValueKey('agreement-form'), padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
          Text('Customers read and accept it before booking any of your cars.', style: KLType.caption(c.inkSecondary)),
          gap,
          TextField(controller: _terms, maxLength: 4000, maxLines: 5, decoration: InputDecoration(labelText: tr('Terms'), hintText: tr('Return the car clean. No smoking. …'))),
          gap,
          Row(children: [
            Expanded(child: TextField(controller: _minAge, keyboardType: TextInputType.number, inputFormatters: [..._digits, LengthLimitingTextInputFormatter(2)], decoration: InputDecoration(isDense: true, labelText: tr('Minimum age')))),
            const SizedBox(width: 8),
            Expanded(child: TextField(controller: _years, keyboardType: TextInputType.number, inputFormatters: [..._digits, LengthLimitingTextInputFormatter(2)], decoration: InputDecoration(isDense: true, labelText: tr('Years with a licence')))),
          ]),
          CheckboxListTile(dense: true, contentPadding: EdgeInsets.zero, controlAffinity: ListTileControlAffinity.leading, value: _licence, onChanged: (v) => setState(() => _licence = v == true), title: const Text('A driving licence number is needed', style: TextStyle(fontSize: 13))),
          CheckboxListTile(dense: true, contentPadding: EdgeInsets.zero, controlAffinity: ListTileControlAffinity.leading, value: _id, onChanged: (v) => setState(() => _id = v == true), title: const Text('An ID or passport number is needed', style: TextStyle(fontSize: 13))),
          TextField(controller: _fuel, maxLength: 200, decoration: InputDecoration(isDense: true, counterText: '', labelText: tr('Fuel policy'), hintText: tr('Return it with the same fuel level'))),
          gap,
          TextField(controller: _late, maxLength: 200, decoration: InputDecoration(isDense: true, counterText: '', labelText: tr('Late return'), hintText: tr('Each hour late is charged per hour'))),
          gap,
          TextField(controller: _other, maxLength: 300, decoration: InputDecoration(isDense: true, counterText: '', labelText: tr('Anything else'))),
          _errorText(context, _error),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: OutlinedButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel'))),
            const SizedBox(width: 8),
            Expanded(child: FilledButton(key: const ValueKey('agreement-save'), onPressed: _busy ? null : _save, child: const Text('Save'))),
          ]),
        ]),
      ),
    );
  }
}
