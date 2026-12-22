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

/// MY NEIGHBOUR → NEARBY SERVICES (the website's NeighbourServicesPage).
/// People book a barber, a salon, laundry, a car wash, home cleaning or a
/// massage near them (or any service a provider added), pick a free time and
/// pay by mobile money in the app. Providers list their services with a fixed
/// price, how long it takes, where and when they work. The server decides the
/// free times, fees and refunds; these screens show what it returns.
class NbServicesScreen extends StatefulWidget {
  const NbServicesScreen({super.key, required this.api, this.phone = '', this.here});
  final NeighbourApi api;

  /// The person's mobile money number, filled in for them (they can change it).
  final String phone;

  /// Where the person is, when known (nearest services first).
  final ({double lat, double lng})? here;

  @override
  State<NbServicesScreen> createState() => _NbServicesScreenState();
}

const _tabs = [('find', 'Find'), ('bookings', 'Bookings'), ('mine', 'My services'), ('earnings', 'Earnings')];

class _NbServicesScreenState extends State<NbServicesScreen> {
  String _tab = 'find';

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
              'mine' => _MyServices(api: widget.api),
              'earnings' => _Earnings(api: widget.api, phone: widget.phone),
              _ => _FindServices(api: widget.api, phone: widget.phone, here: widget.here, onBooked: (id) => _openBooking(id)),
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
      'pending_payment' => (c.warningSoft, c.warning),
      'confirmed' => (c.successSoft, c.success),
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
  const _FindServices({required this.api, required this.phone, required this.here, required this.onBooked});
  final NeighbourApi api;
  final String phone;
  final ({double lat, double lng})? here;
  final ValueChanged<String> onBooked;

  @override
  State<_FindServices> createState() => _FindServicesState();
}

class _FindServicesState extends State<_FindServices> {
  Json? _cats;
  String _category = '';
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
              for (final cat in categories)
                Semantics(
                  selected: _category == nbStr(cat['key']),
                  button: true,
                  child: Material(
                    color: _category == nbStr(cat['key']) ? c.warningSoft : c.surface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(color: _category == nbStr(cat['key']) ? c.primary : c.line),
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => _pick(nbStr(cat['key']), ''),
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                          Icon(_categoryIcon(nbStr(cat['key'])), size: 22, color: const Color(0xFF8A5332)),
                          const SizedBox(height: 4),
                          Text(nbStr(cat['name']), textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, height: 1.15, fontWeight: FontWeight.w700, color: c.ink)),
                        ]),
                      ),
                    ),
                  ),
                ),
            ],
          );
        }),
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
      ]),
    );
  }
}

class _ServiceCard extends StatelessWidget {
  const _ServiceCard({required this.service, required this.onOpen, this.footer});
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
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: c.warningSoft, borderRadius: BorderRadius.circular(12)),
              child: Icon(_categoryIcon(nbStr(s['category'])), color: const Color(0xFF8A5332)),
            ),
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
                  Text(nbRwf(s['price_rwf']), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: c.primary)),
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

/// A service: details, a day, a free time and the mobile money number. Pops with the new booking's id.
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
  late final _phone = TextEditingController(text: widget.phone);
  final _note = TextEditingController();
  bool _more = false;
  bool _busy = false;
  String _error = '';
  Timer? _slotTimer;

  Json get _service => nbMap(_data?['service']);
  Json get _policy => nbMap(_data?['policy']);

  List<({String date, String time, int day})> get _dates {
    final days = nbInt(_policy['booking_days_ahead']) == 0 ? 14 : nbInt(_policy['booking_days_ahead']);
    final now = DateTime.now().toUtc();
    return [for (var i = 0; i < days; i++) _rwanda(now.add(Duration(days: i)))];
  }

  Set<int> get _openDays => {for (final h in nbList(_service['hours'])) nbInt(h['day'])};

  @override
  void initState() {
    super.initState();
    _load();
    _slotTimer = Timer.periodic(const Duration(seconds: 60), (_) => _loadSlots());
  }

  @override
  void dispose() {
    _slotTimer?.cancel();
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
      _loadSlots();
    } catch (e) {
      if (mounted) setState(() => _loadError = nbError(e));
    }
  }

  Future<void> _loadSlots() async {
    if (_data == null || _day.isEmpty || _service['is_mine'] == true) return;
    final day = _day;
    try {
      final data = await widget.api.serviceSlots(widget.id, day);
      if (mounted && day == _day) {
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
    try {
      final data = await widget.api.bookService(widget.id, {
        'starts_at': _slot,
        'phone': _phone.text.trim(),
        if (_note.text.trim().isNotEmpty) 'note': _note.text.trim(),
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

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final s = _service;
    final provider = nbMap(s['provider']);
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: _data == null
          ? SizedBox(height: 160, child: Center(child: _loadError.isEmpty ? const CircularProgressIndicator() : Text(_loadError, style: TextStyle(color: c.danger))))
          : SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(nbStr(s['name']), style: KLType.title(c.ink)),
                const SizedBox(height: 4),
                Text.rich(TextSpan(children: [
                  TextSpan(text: nbStr(s['category_label'])),
                  if (provider.isNotEmpty) TextSpan(text: ' · ${nbStr(provider['display_name'])}'),
                ]), style: KLType.caption(c.inkSecondary)),
                const SizedBox(height: 6),
                Text.rich(TextSpan(children: [
                  TextSpan(text: nbRwf(s['price_rwf']), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: c.primary)),
                  TextSpan(text: '  · ${_durationText(nbInt(s['duration_minutes']))}', style: KLType.caption(c.inkSecondary)),
                ])),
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
                else ...[
                  Text('Choose a day', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.inkSecondary)),
                  const SizedBox(height: 6),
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
                  Text('Choose a time', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.inkSecondary)),
                  const SizedBox(height: 6),
                  if (_slotError.isNotEmpty)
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
                    onPressed: _slot.isEmpty || _phone.text.trim().isEmpty || _busy ? null : _book,
                    icon: _busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.event_available_rounded, size: 18),
                    label: Text('${tr('Book and pay')} ${nbRwf(s['price_rwf'])}'),
                  ),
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
          _iconLine(context, Icons.event_rounded, '${_whenText(b['starts_at'])} · ${_durationText(nbInt(b['duration_minutes']))}'),
          _iconLine(context, Icons.place_outlined, nbStr(service['location_label'])),
          const SizedBox(height: 4),
          Text('${tr(role == 'customer' ? 'Provider' : 'Customer')}: ${nbStr(other['display_name'])}', style: KLType.body(c.ink)),
          Text('${tr('Price')}: ${nbRwf(b['price_rwf'])}', style: KLType.body(c.ink)),
          if (nbStr(b['note']).isNotEmpty) Text('“${nbStr(b['note'])}”', style: KLType.body(c.inkSecondary)),
          const SizedBox(height: 10),
          if (role == 'customer' && status == 'confirmed' && nbStr(b['confirmation_code']).isNotEmpty)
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
          if (role == 'provider' && status == 'confirmed')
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
                if (b['can_complete'] != true)
                  Padding(padding: const EdgeInsets.only(top: 4), child: Text('You can finish it from 30 minutes before it starts.', style: TextStyle(fontSize: 11, color: c.inkTertiary))),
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
                label: Text(role == 'customer' ? 'Message the provider' : 'Message the customer'),
              ),
            ),
          if (b['can_cancel'] == true && !_cancelling)
            TextButton(onPressed: () => setState(() => _cancelling = true), style: TextButton.styleFrom(foregroundColor: c.danger), child: const Text('Cancel booking')),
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

/* ------------------------------ my services ------------------------------ */

class _MyServices extends StatefulWidget {
  const _MyServices({required this.api});
  final NeighbourApi api;

  @override
  State<_MyServices> createState() => _MyServicesState();
}

class _MyServicesState extends State<_MyServices> {
  List<Json>? _services;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final data = await widget.api.myServices();
      if (mounted) {
        setState(() {
          _services = nbList(data['services']);
          _error = '';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = nbError(e));
    }
  }

  Future<void> _edit(Json? service) async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => _ServiceForm(api: widget.api, service: service)));
    if (saved == true) _load();
  }

  Future<void> _act(Future<Json> Function() action) async {
    try {
      await action();
      await _load();
    } catch (e) {
      if (mounted) setState(() => _error = nbError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final services = _services;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.fromLTRB(12, 4, 12, 24), children: [
        Row(children: [
          Expanded(child: Text('Offer a service and get booked and paid in the app.', style: KLType.body(c.inkSecondary))),
          const SizedBox(width: 8),
          FilledButton.icon(onPressed: () => _edit(null), icon: const Icon(Icons.add_rounded, size: 18), label: const Text('Add a service')),
        ]),
        _errorText(context, _error),
        const SizedBox(height: 10),
        if (services == null && _error.isEmpty)
          const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
        else if (services != null && services.isEmpty)
          Padding(padding: const EdgeInsets.symmetric(vertical: 32), child: Text('You have not added a service yet.', textAlign: TextAlign.center, style: KLType.body(c.inkSecondary)))
        else
          for (final s in services ?? const <Json>[])
            _ServiceCard(
              service: s,
              onOpen: () => _edit(s),
              footer: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  if (s['status'] != 'active')
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(color: c.fill, borderRadius: BorderRadius.circular(20)),
                      child: Text('Paused', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: c.inkSecondary)),
                    ),
                  _SmallAction(icon: Icons.edit_outlined, label: 'Edit', onTap: () => _edit(s)),
                  _SmallAction(
                    icon: s['status'] == 'active' ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    label: s['status'] == 'active' ? 'Pause' : 'Turn on',
                    onTap: () => _act(() => widget.api.updateService(nbStr(s['id']), {'status': s['status'] == 'active' ? 'paused' : 'active'})),
                  ),
                  _SmallAction(
                    icon: Icons.delete_outline_rounded,
                    label: 'Remove',
                    danger: true,
                    onTap: () async {
                      if (!await nbConfirm(context, tr('Remove this service? Bookings already made stay.'), yes: 'Remove')) return;
                      await _act(() => widget.api.deleteService(nbStr(s['id'])));
                    },
                  ),
                ]),
              ),
            ),
      ]),
    );
  }
}

class _SmallAction extends StatelessWidget {
  const _SmallAction({required this.icon, required this.label, required this.onTap, this.danger = false});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final c = nbColors(context);
    final fg = danger ? c.danger : c.inkSecondary;
    return Material(
      color: c.fill,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 14, color: fg),
            const SizedBox(width: 4),
            Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: fg)),
          ]),
        ),
      ),
    );
  }
}

const _durations = [15, 30, 45, 60, 90, 120, 180, 240];

/// Add or edit a service: five things in front, the rest under "More details".
class _ServiceForm extends StatefulWidget {
  const _ServiceForm({required this.api, this.service});
  final NeighbourApi api;
  final Json? service;

  @override
  State<_ServiceForm> createState() => _ServiceFormState();
}

class _ServiceFormState extends State<_ServiceForm> {
  List<Json> _categories = [];
  late String _category = nbStr(widget.service?['category']).isEmpty ? 'barbershop' : nbStr(widget.service?['category']);
  late final _categoryName = TextEditingController(text: nbStr(widget.service?['category_name']));
  late final _name = TextEditingController(text: nbStr(widget.service?['name']));
  late final _price = TextEditingController(text: widget.service == null ? '' : '${nbInt(widget.service!['price_rwf'])}');
  late int _duration = widget.service == null ? 30 : nbInt(widget.service!['duration_minutes']);
  final _area = TextEditingController();
  late final _address = TextEditingController(text: nbStr(nbMap(widget.service?['location'])['label']));
  late double? _lat = _num(nbMap(widget.service?['location'])['lat']);
  late double? _lng = _num(nbMap(widget.service?['location'])['lng']);
  late final _description = TextEditingController(text: nbStr(widget.service?['description']));
  late Set<int> _days = widget.service == null ? {1, 2, 3, 4, 5, 6} : {for (final h in nbList(widget.service!['hours'])) nbInt(h['day'])};
  late String _open = _firstHours('open', '08:00');
  late String _close = _firstHours('close', '18:00');
  bool _more = false;
  bool _busy = false;
  bool _locating = false;
  String _error = '';

  static double? _num(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}');

  String _firstHours(String key, String fallback) {
    final hours = nbList(widget.service?['hours']);
    return hours.isEmpty ? fallback : nbStr(hours.first[key]);
  }

  @override
  void initState() {
    super.initState();
    widget.api.serviceCategories().then((d) {
      if (mounted) setState(() => _categories = nbList(d['categories']));
    }).catchError((_) {});
  }

  @override
  void dispose() {
    for (final c in [_categoryName, _name, _price, _area, _address, _description]) {
      c.dispose();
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
    nbSnack(context, p == null ? 'Could not get your location. Allow location access and try again.' : 'Your location is saved with the service.');
  }

  Future<void> _pickTime(bool opening) async {
    final current = (opening ? _open : _close).split(':');
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: int.tryParse(current.first) ?? 8, minute: int.tryParse(current.last) ?? 0),
    );
    if (picked == null) return;
    final text = '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
    setState(() => opening ? _open = text : _close = text);
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = '';
    });
    final label = [_address.text.trim(), _area.text.trim()].where((s) => s.isNotEmpty).join(', ');
    final body = <String, dynamic>{
      'category': _category,
      if (_category == 'other') 'category_name': _categoryName.text.trim(),
      'name': _name.text.trim(),
      'price_rwf': int.tryParse(_price.text) ?? 0,
      'duration_minutes': _duration,
      'location': {'label': label, 'lat': _lat, 'lng': _lng},
      'description': _description.text.trim(),
      'hours': [for (final d in (_days.toList()..sort())) {'day': d, 'open': _open, 'close': _close}],
    };
    try {
      final service = widget.service;
      if (service == null) {
        await widget.api.createService(body);
      } else {
        await widget.api.updateService(nbStr(service['id']), body);
      }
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
    final suggestions = [
      for (final s in (_categories.where((cat) => nbStr(cat['key']) == _category).firstOrNull?['suggestions'] as List? ?? const [])) '$s',
    ];
    final durations = {..._durations, _duration}.toList()..sort();
    final hoursText = _hours([for (final d in _days) {'day': d, 'open': _open, 'close': _close}]);
    return Scaffold(
      backgroundColor: c.canvas,
      appBar: AppBar(title: Text(widget.service == null ? 'Add a service' : 'Edit service')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        DropdownButtonFormField<String>(
          initialValue: _category,
          isExpanded: true,
          decoration: InputDecoration(labelText: tr('Category')),
          items: [
            for (final cat in _categories) DropdownMenuItem(value: nbStr(cat['key']), child: Text(nbStr(cat['name']))),
            if (!_categories.any((cat) => nbStr(cat['key']) == _category) && _category != 'other') DropdownMenuItem(value: _category, child: Text(_category)),
            const DropdownMenuItem(value: 'other', child: Text('Something else (add your own)')),
          ],
          onChanged: (v) => setState(() => _category = v ?? _category),
        ),
        if (_category == 'other') ...[
          const SizedBox(height: 12),
          TextField(controller: _categoryName, maxLength: 40, decoration: InputDecoration(labelText: tr('Your category'), hintText: tr('e.g. Tailoring, Plumbing'))),
        ],
        const SizedBox(height: 12),
        TextField(controller: _name, maxLength: 60, onChanged: (_) => setState(() {}), decoration: InputDecoration(labelText: tr('Service name'), hintText: tr('e.g. Haircut'))),
        if (suggestions.isNotEmpty)
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final s in suggestions) NbChip(label: s, selected: _name.text == s, onTap: () => setState(() => _name.text = s)),
          ]),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _price,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(7)],
              decoration: InputDecoration(labelText: tr('Fixed price (RWF)'), hintText: '3000'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: DropdownButtonFormField<int>(
              initialValue: _duration,
              isExpanded: true,
              decoration: InputDecoration(labelText: tr('How long it takes')),
              items: [for (final m in durations) DropdownMenuItem(value: m, child: Text(_durationText(m)))],
              onChanged: (v) => setState(() => _duration = v ?? _duration),
            ),
          ),
        ]),
        const SizedBox(height: 16),
        Text('Where you offer it', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.inkSecondary)),
        const SizedBox(height: 6),
        TextField(controller: _area, maxLength: 60, decoration: InputDecoration(labelText: tr('Area'), counterText: '')),
        const SizedBox(height: 10),
        TextField(controller: _address, maxLength: 120, decoration: InputDecoration(labelText: tr('Street or place'), counterText: '')),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _locating ? null : _here,
            icon: Icon(_lat != null ? Icons.check_circle_outline_rounded : Icons.my_location_rounded, size: 18),
            label: Text(_locating ? 'Finding you…' : _lat != null ? 'Location saved. Update it' : 'Use where I am now'),
          ),
        ),
        Text('At your place of work now? Tap “Use where I am now”. Otherwise, type your area and street.', style: TextStyle(fontSize: 11, color: c.inkTertiary)),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(onPressed: () => setState(() => _more = !_more), child: Text(_more ? 'Fewer details' : 'More details')),
        ),
        if (_more) ...[
          Text('Days you work', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.inkSecondary)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (var d = 0; d < 7; d++)
              FilterChip(
                label: Text(_dayNames[d]),
                selected: _days.contains(d),
                showCheckmark: false,
                selectedColor: c.primary,
                labelStyle: TextStyle(fontWeight: FontWeight.w700, color: _days.contains(d) ? c.onPrimary : c.inkSecondary),
                onSelected: (on) => setState(() => _days = on ? {..._days, d} : (_days.toSet()..remove(d))),
              ),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: OutlinedButton(onPressed: () => _pickTime(true), child: Text('${tr('Opens')} $_open'))),
            const SizedBox(width: 10),
            Expanded(child: OutlinedButton(onPressed: () => _pickTime(false), child: Text('${tr('Closes')} $_close'))),
          ]),
          const SizedBox(height: 12),
          TextField(controller: _description, maxLines: 2, maxLength: 300, decoration: InputDecoration(labelText: tr('Description (optional)'))),
        ] else
          Text('${tr('Open')} $hoursText. ${tr('Change it under More details.')}', style: TextStyle(fontSize: 11, color: c.inkTertiary)),
        _errorText(context, _error),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(child: OutlinedButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel'))),
          const SizedBox(width: 10),
          Expanded(child: FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Saving…' : widget.service == null ? 'Add service' : 'Save'))),
        ]),
      ]),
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
