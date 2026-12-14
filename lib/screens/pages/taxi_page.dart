import 'package:flutter/material.dart' hide Text;
import '../../i18n/kl_text.dart';
import '../../i18n/language.dart';
import 'package:provider/provider.dart';

import '../../api/api_client.dart';
import '../../state/admin_session.dart';
import '../../ui/format.dart';
import '../../ui/open_document.dart' as document;
import '../../ui/query.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';

/// TAXI administration, one tab each: overview, journeys, bookings and
/// disputes, safety reports, driver payouts and driver verification. The
/// website's AdminTaxiPages and AdminTaxiDriversPage.
class TaxiPage extends StatefulWidget {
  const TaxiPage({super.key, this.initialTab});
  final String? initialTab;

  @override
  State<TaxiPage> createState() => _TaxiPageState();
}

const _tabs = [
  ('overview', 'Overview', 'drivers:read'),
  ('journeys', 'Journeys', 'drivers:read'),
  ('bookings', 'Bookings & disputes', 'drivers:read'),
  ('reports', 'Safety reports', 'complaints:read'),
  ('payouts', 'Driver payouts', 'payouts:read'),
  ('drivers', 'Drivers', 'drivers:read'),
];

class _TaxiPageState extends State<TaxiPage> {
  late final session = context.read<AdminSession>();
  late String tab = _tabs.any((t) => t.$1 == widget.initialTab) ? widget.initialTab! : 'overview';

  @override
  Widget build(BuildContext context) {
    final visible = _tabs.where((t) => session.can(t.$3)).toList();
    final current = visible.any((t) => t.$1 == tab) ? tab : (visible.isEmpty ? 'overview' : visible.first.$1);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: Row(children: [
          for (final t in visible)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(label: Text(t.$2), selected: t.$1 == current, onSelected: (_) => setState(() => tab = t.$1)),
            ),
        ]),
      ),
      Expanded(
        child: KeyedSubtree(
          key: ValueKey(current),
          child: switch (current) {
            'journeys' => const _Journeys(),
            'bookings' => const _Bookings(),
            'reports' => const _Reports(),
            'payouts' => const _Payouts(),
            'drivers' => const _Drivers(),
            _ => const _Overview(),
          },
        ),
      ),
    ]);
  }
}

/// A one-line answer (a reason, a reference). Null when dismissed or empty.
Future<String?> _ask(BuildContext context, String title) async {
  final field = TextEditingController();
  final text = await showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: TextField(controller: field, autofocus: true, maxLines: 3),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Back')),
        FilledButton(onPressed: () => Navigator.pop(dialogContext, field.text.trim()), child: const Text('OK')),
      ],
    ),
  );
  return text == null || text.isEmpty ? null : text;
}

String _words(String status) => status.replaceAll('_', ' ');

/// A list tab: a status filter over one query.
abstract class _ListTab extends StatefulWidget {
  const _ListTab();
}

abstract class _ListTabState<W extends _ListTab> extends State<W> {
  late final session = context.read<AdminSession>();
  late String status = initialStatus;
  Object? error;
  String get initialStatus;
  Future<dynamic> fetch();
  late final query = Query<Json>(() async => jmap(await fetch()), client: session.client);

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  Future<void> act(Future<dynamic> Function() action) async {
    try {
      await action();
      setState(() => error = null);
      await query.load();
    } catch (err) {
      if (mounted) setState(() => error = err);
    }
  }

  Widget page({required String title, required String description, required Map<String, String> statuses, required Widget Function(List<Json> items) list, IconData icon = Icons.flag_outlined}) =>
      PageBody(onRefresh: query.load, children: [
        PageHeader(title: title, description: description),
        if (error != null) ErrorNote(error: error),
        WebSelect<String>(
          value: status,
          options: statuses,
          onChanged: (v) {
            setState(() => status = v);
            query.load();
          },
        ),
        SectionCard(
          child: QueryView<Json>(
            query: query,
            builder: (context, data) {
              final items = jlist(data['items']);
              return items.isEmpty ? EmptyState(icon: icon, title: 'Nothing here') : list(items);
            },
          ),
        ),
      ]);
}

// ---------------------------------------------------------------- overview

class _Overview extends StatefulWidget {
  const _Overview();

  @override
  State<_Overview> createState() => _OverviewState();
}

class _OverviewState extends State<_Overview> {
  late final session = context.read<AdminSession>();
  late final query = Query<Json>(() async => jmap(await session.api.taxiOverview()), client: session.client);

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return PageBody(onRefresh: query.load, children: [
      QueryView<Json>(
        query: query,
        builder: (context, data) {
          final money = jmap(data['money']);
          final policy = jmap(data['policy']);
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: spaced([
            PageHeader(title: 'Taxi', description: data['open'] == true ? 'Taxi is open to customers.' : 'Taxi is closed to customers (the server setting TAXI_ENABLED is off).'),
            ResponsiveGrid(minWidth: 1, maxColumns: 2, children: [
              StatCard(label: 'Drivers waiting for review', value: formatNumber(jmap(data['drivers'])['pending'] ?? 0), icon: Icons.directions_car_outlined, tone: Tone.amber),
              StatCard(label: 'Journeys on the road', value: formatNumber(jmap(data['journeys'])['in_progress'] ?? 0), icon: Icons.route_outlined),
              StatCard(label: 'Open disputes', value: formatNumber(jmap(data['bookings'])['disputed'] ?? 0), icon: Icons.flag_outlined, tone: Tone.red),
              StatCard(
                label: 'Open reports',
                value: formatNumber(data['open_reports'] ?? 0),
                hint: jint(data['urgent_reports']) > 0 ? '${jint(data['urgent_reports'])} urgent' : null,
                icon: Icons.flag_outlined,
                tone: jint(data['urgent_reports']) > 0 ? Tone.red : Tone.slate,
              ),
            ]),
            SectionCard(
              title: 'Money',
              child: Column(children: [
                for (final row in [
                  ('Seat payments held', money['held_rwf']),
                  ('Owed to drivers', money['drivers_owed_rwf']),
                  ('Platform fees earned', money['platform_fees_rwf']),
                  ('Collected (mobile money)', money['collected_rwf']),
                  ('Paid out to drivers', money['paid_out_rwf']),
                ])
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(children: [
                      Expanded(child: Text(row.$1, style: TextStyle(fontSize: 13, color: p.muted))),
                      Text(formatRwf(row.$2), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: p.text)),
                    ]),
                  ),
              ]),
            ),
            SectionCard(
              title: 'Rules (server settings)',
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (final line in [
                  'Fares: by road distance, with the delivery fee prices (Settings → Delivery fee). Paid in the app.',
                  'Platform fee: ${policy['platform_fee_percent']}% of each fare.',
                  'Free cancellation until ${policy['free_cancel_minutes']} minutes before departure; later, ${policy['late_cancel_fee_percent']}% goes to the driver.',
                  'No-show: ${policy['no_show_fee_percent']}% goes to the driver.',
                  'Disputes can be opened up to ${policy['dispute_window_hours']} hours after a ride.',
                  'Smallest driver payout: ${formatRwf(policy['min_payout_rwf'])}.',
                ])
                  Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Text('• $line', style: TextStyle(fontSize: 13, color: p.text))),
              ]),
            ),
          ]));
        },
      ),
    ]);
  }
}

// ---------------------------------------------------------------- journeys

class _Journeys extends _ListTab {
  const _Journeys();

  @override
  State<_Journeys> createState() => _JourneysState();
}

class _JourneysState extends _ListTabState<_Journeys> {
  @override
  String get initialStatus => 'in_progress';
  @override
  Future<dynamic> fetch() => session.api.taxiJourneys({'status': status});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return page(
      title: 'Journeys',
      description: 'Every journey drivers published, with where the car is during a trip.',
      icon: Icons.route_outlined,
      statuses: {for (final s in ['published', 'in_progress', 'completed', 'cancelled', 'draft']) s: _words(s)},
      list: (items) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final j in items)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text(
                  '${jstr(j['reference'])} · ${jstr(jmap(j['origin'])['address'], 'Start')} → ${jstr(jmap(j['destination'])['address'], 'Destination')}',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: p.text),
                ),
                ToneBadge(_words(jstr(j['status'])), tone: j['status'] == 'in_progress' ? Tone.green : Tone.slate),
              ]),
              Text(
                '${jstr(jmap(j['driver'])['name'])} (${jstr(jmap(j['driver'])['phone'])}) · ${jstr(jmap(j['vehicle'])['plate_number'])} · leaves ${formatDate(j['departure_at'])} · '
                '${jint(j['seats_available'])}/${jint(j['seats_total'])} seats free${j['price_per_seat_rwf'] != null ? ' · ${formatRwf(j['price_per_seat_rwf'])} a seat the whole way' : ''}',
                style: TextStyle(fontSize: 12, color: p.muted),
              ),
              if (j['driver_location'] is Map)
                Text(
                  'Last position ${formatDate(jmap(j['driver_location'])['at'])} (${jnum(jmap(j['driver_location'])['lat']).toStringAsFixed(4)}, ${jnum(jmap(j['driver_location'])['lng']).toStringAsFixed(4)})',
                  style: TextStyle(fontSize: 12, color: Tone.green.foreground(context)),
                ),
            ]),
          ),
      ]),
    );
  }
}

// ---------------------------------------------------------------- bookings

class _Bookings extends _ListTab {
  const _Bookings();

  @override
  State<_Bookings> createState() => _BookingsState();
}

class _BookingsState extends _ListTabState<_Bookings> {
  @override
  String get initialStatus => 'disputed';
  @override
  Future<dynamic> fetch() => session.api.taxiBookings({'status': status});

  Future<void> _open(Json b) async {
    final decided = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => _BookingScreen(booking: b)));
    if (decided == true) await query.load();
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return page(
      title: 'Bookings & disputes',
      description: "Passengers' seats. Disputes wait for a decision here.",
      statuses: {for (final s in ['disputed', 'confirmed', 'picked_up', 'completed', 'no_show', 'cancelled', 'requested']) s: _words(s)},
      list: (items) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final b in items)
          InkWell(
            onTap: () => _open(b),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text('${jstr(b['reference'])} · ${jstr(jmap(b['passenger'])['name'])} with ${jstr(jmap(b['driver'])['name'])}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: p.text)),
                  ToneBadge(jstr(b['status_label'], jstr(b['status'])), tone: b['status'] == 'disputed' ? Tone.red : Tone.slate),
                ]),
                Text(
                  '${formatRwf(b['total_rwf'])}${jint(b['distance_m']) > 0 ? ' · ${(jint(b['distance_m']) / 1000).toStringAsFixed(1)} km' : ''} · ${jstr(b['payment_method'], 'not chosen')} · ${jstr(b['payment_status'])}'
                  '${jint(b['paid_rwf']) > 0 ? ' · paid ${formatRwf(b['paid_rwf'])}' : ''}${jint(b['refunded_rwf']) > 0 ? ' · refunded ${formatRwf(b['refunded_rwf'])}' : ''}',
                  style: TextStyle(fontSize: 12, color: p.muted),
                ),
                if (b['dispute'] is Map) Text('${jstr(jmap(b['dispute'])['opened_by'])} disputes: ${jstr(jmap(b['dispute'])['reason'])}', style: TextStyle(fontSize: 12, color: Tone.red.foreground(context))),
              ]),
            ),
          ),
      ]),
    );
  }
}

/// One booking: both people, the money, history and messages; decide a dispute.
class _BookingScreen extends StatefulWidget {
  const _BookingScreen({required this.booking});
  final Json booking;

  @override
  State<_BookingScreen> createState() => _BookingScreenState();
}

class _BookingScreenState extends State<_BookingScreen> {
  late final session = context.read<AdminSession>();
  late final Json b = widget.booking;
  late String outcome = jmap(b['dispute'])['opened_by'] == 'passenger' ? 'cancelled' : 'completed';
  final refund = TextEditingController(text: '0');
  final note = TextEditingController();
  bool busy = false;
  Object? error;

  @override
  void dispose() {
    refund.dispose();
    note.dispose();
    super.dispose();
  }

  Future<void> _decide() async {
    setState(() => busy = true);
    try {
      await session.api.resolveTaxiBooking(jstr(b['id']), {'outcome': outcome, 'refund_rwf': int.tryParse(refund.text.trim()) ?? 0, 'note': note.text.trim()});
      if (mounted) Navigator.pop(context, true);
    } catch (err) {
      if (mounted) setState(() => error = err);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final passenger = jmap(b['passenger']);
    final driver = jmap(b['driver']);
    final refundable = (jint(b['paid_rwf']) - jint(b['refunded_rwf'])).clamp(0, 1 << 31);
    TextStyle small([Color? c]) => TextStyle(fontSize: 13, color: c ?? p.text);
    return Scaffold(
      appBar: AppBar(title: Text(jstr(b['reference']))),
      body: ListView(padding: const EdgeInsets.all(16), children: spaced([
        Text('Passenger: ${jstr(passenger['name'])} (${jstr(passenger['phone'])}) · Driver: ${jstr(driver['name'])} (${jstr(driver['phone'])})', style: small()),
        Text('${jstr(jmap(b['pickup'])['label'], 'Pickup')} → ${jstr(jmap(b['dropoff'])['label'], 'Drop-off')} · ${jint(b['seats'])} seat(s) · ${formatRwf(b['total_rwf'])}', style: small(p.muted)),
        Text(
          'Payment: ${jstr(b['payment_method'], 'not chosen')} · ${jstr(b['payment_status'])} · paid ${formatRwf(b['paid_rwf'])} · fee kept ${formatRwf(b['fee_rwf'])} · '
          'refunded ${formatRwf(b['refunded_rwf'])} · driver got ${formatRwf(b['driver_earning_rwf'])}',
          style: small(p.muted),
        ),
        if (b['rating_by_passenger'] is Map) Text('Passenger rated ${jmap(b['rating_by_passenger'])['stars']}★ ${jstr(jmap(b['rating_by_passenger'])['comment'])}', style: small()),
        SectionCard(
          title: 'History',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final h in jlist(b['history'])) Text('${formatDate(h['at'])} · ${jstr(h['by'])}: ${jstr(h['note'], jstr(h['status']))}', style: TextStyle(fontSize: 12, color: p.muted)),
          ]),
        ),
        if (jlist(b['messages']).isNotEmpty)
          SectionCard(
            title: 'Messages',
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final m in jlist(b['messages'])) Text('${jstr(m['from'])}: ${jstr(m['body'])}', style: TextStyle(fontSize: 12, color: p.text)),
            ]),
          ),
        if (b['status'] == 'disputed' && session.can('refunds:write'))
          SectionCard(
            title: 'Decide the dispute',
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: spaced([
              Text('${jstr(jmap(b['dispute'])['opened_by'])} says: ${jstr(jmap(b['dispute'])['reason'])}', style: small()),
              WebSelect<String>(
                value: outcome,
                options: const {'completed': 'Completed (the ride happened)', 'no_show': 'No-show (the passenger did not come)', 'cancelled': 'Cancelled'},
                onChanged: (v) => setState(() => outcome = v),
              ),
              TextField(controller: refund, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: 'Refund to the passenger (at most ${formatRwf(refundable)})')),
              TextField(controller: note, maxLines: 2, maxLength: 1000, onChanged: (_) => setState(() {}), decoration: InputDecoration(labelText: trn('Decision (both sides see it)'))),
              if (error != null) ErrorNote(error: error),
              FilledButton(onPressed: busy || note.text.trim().isEmpty ? null : _decide, child: const Text('Decide')),
            ])),
          ),
      ])),
    );
  }
}

// ---------------------------------------------------------------- reports

const _categories = {
  'unsafe_driving': 'Unsafe driving',
  'harassment': 'Harassment',
  'wrong_vehicle': 'Wrong car or person',
  'no_show': 'No-show',
  'overcharging': 'Asked for more money',
  'payment': 'Payment',
  'other': 'Other',
};

class _Reports extends _ListTab {
  const _Reports();

  @override
  State<_Reports> createState() => _ReportsState();
}

class _ReportsState extends _ListTabState<_Reports> {
  @override
  String get initialStatus => 'open';
  @override
  Future<dynamic> fetch() => session.api.taxiReports({'status': status});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final canWrite = session.can('complaints:write');
    return page(
      title: 'Safety reports',
      description: 'Reports and SOS alerts from passengers and drivers. Urgent ones first.',
      statuses: const {'open': 'open', 'reviewing': 'reviewing', 'resolved': 'resolved'},
      list: (items) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final r in items)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text('${jstr(r['reference'])} · ${_categories[jstr(r['category'])] ?? jstr(r['category'])}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: p.text)),
                if (r['urgent'] == true) const ToneBadge('Urgent', tone: Tone.red),
                Text(formatDate(r['created_at']), style: TextStyle(fontSize: 11, color: p.faint)),
              ]),
              Text(
                '${jstr(r['reporter_role'])} ${jstr(jmap(r['reporter'])['name'])} (${jstr(jmap(r['reporter'])['phone'])}) about ${jstr(jmap(r['about'])['name'])} (${jstr(jmap(r['about'])['phone'])}) · booking ${jstr(r['booking_reference'])}',
                style: TextStyle(fontSize: 12, color: p.muted),
              ),
              Text(jstr(r['details']), style: TextStyle(fontSize: 13, color: p.text)),
              if (jstr(r['resolution']).isNotEmpty) Text('Resolution: ${jstr(r['resolution'])}', style: TextStyle(fontSize: 12, color: Tone.green.foreground(context))),
              if (canWrite && r['status'] != 'resolved')
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Wrap(spacing: 8, children: [
                    if (r['status'] == 'open') SmallButton("I'm looking at it", onPressed: () => act(() => session.api.updateTaxiReport(jstr(r['id']), {'status': 'reviewing'}))),
                    SmallButton('Resolve', primary: true, onPressed: () async {
                      final resolution = await _ask(context, 'What was done? (the reporter sees it)');
                      if (resolution != null) await act(() => session.api.updateTaxiReport(jstr(r['id']), {'status': 'resolved', 'resolution': resolution}));
                    }),
                  ]),
                ),
            ]),
          ),
      ]),
    );
  }
}

// ---------------------------------------------------------------- payouts

class _Payouts extends _ListTab {
  const _Payouts();

  @override
  State<_Payouts> createState() => _PayoutsState();
}

class _PayoutsState extends _ListTabState<_Payouts> {
  @override
  String get initialStatus => 'processing';
  @override
  Future<dynamic> fetch() => session.api.taxiPayouts({'status': status});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final canWrite = session.can('payouts:write');
    return page(
      title: 'Driver payouts',
      description: 'Send the money, then record the transfer reference. A payout is never marked sent without it.',
      icon: Icons.account_balance_wallet_outlined,
      statuses: const {'processing': 'To send', 'completed': 'completed', 'failed': 'failed'},
      list: (items) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final w in items)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${formatRwf(w['amount_rwf'])} to ${jstr(w['phone'])}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.text)),
              Text(
                '${jstr(jmap(w['driver'])['name'])} · asked ${formatDate(w['created_at'])}${jstr(w['reference']).isNotEmpty ? ' · ref ${jstr(w['reference'])}' : ''}${jstr(w['failure_reason']).isNotEmpty ? ' · ${jstr(w['failure_reason'])}' : ''}',
                style: TextStyle(fontSize: 12, color: p.muted),
              ),
              if (canWrite && w['status'] == 'processing')
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Wrap(spacing: 8, children: [
                    SmallButton('Mark sent', primary: true, onPressed: () async {
                      final ref = await _ask(context, 'Transfer reference (e.g. the MoMo transaction id)');
                      if (ref != null) await act(() => session.api.completeTaxiPayout(jstr(w['id']), ref));
                    }),
                    SmallButton('Failed', danger: true, onPressed: () async {
                      final reason = await _ask(context, 'Why did it fail? (the driver sees it)');
                      if (reason != null) await act(() => session.api.failTaxiPayout(jstr(w['id']), reason));
                    }),
                  ]),
                ),
            ]),
          ),
      ]),
    );
  }
}

// ---------------------------------------------------------------- drivers

const _driverStatuses = {'pending': 'Waiting for review', 'approved': 'Verified', 'rejected': 'Asked for changes', 'suspended': 'Suspended'};
const _driverTone = {'pending': Tone.amber, 'approved': Tone.green, 'rejected': Tone.red, 'suspended': Tone.slate};

class _Drivers extends _ListTab {
  const _Drivers();

  @override
  State<_Drivers> createState() => _DriversState();
}

class _DriversState extends _ListTabState<_Drivers> {
  String search = '';
  @override
  String get initialStatus => 'pending';
  @override
  Future<dynamic> fetch() => session.api.taxiDrivers({'status': status, 'search': search});

  Future<void> _open(Json d) async {
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => _DriverScreen(driverId: jstr(d['id']))));
    if (changed == true) await query.load();
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final counts = jmap(query.data?['counts']);
    return PageBody(onRefresh: query.load, children: [
      const PageHeader(title: 'Taxi drivers', description: "Check each driver's licence, ID and car before they can take passengers."),
      if (error != null) ErrorNote(error: error),
      ListenableBuilder(
        listenable: query,
        builder: (context, _) => WebSelect<String>(
          value: status,
          options: {for (final e in _driverStatuses.entries) e.key: '${e.value}${counts[e.key] != null ? ' (${counts[e.key]})' : ''}'},
          onChanged: (v) {
            setState(() => status = v);
            query.load();
          },
        ),
      ),
      WebSearchInput(hint: 'Name, phone or plate', onSubmit: (v) {
        setState(() => search = v.trim());
        query.load();
      }),
      SectionCard(
        child: QueryView<Json>(
          query: query,
          builder: (context, data) {
            final items = jlist(data['items']);
            if (items.isEmpty) return const EmptyState(icon: Icons.directions_car_outlined, title: 'No drivers here', description: 'Drivers appear here when they apply from Taxi → Drive.');
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final d in items)
                InkWell(
                  onTap: () => _open(d),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                        Text(jstr(d['full_name']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.text)),
                        ToneBadge(_driverStatuses[jstr(d['status'])] ?? jstr(d['status']), tone: _driverTone[jstr(d['status'])] ?? Tone.slate),
                      ]),
                      Text('${jstr(d['phone'])} · ${jstr(jmap(d['vehicle'])['make'])} ${jstr(jmap(d['vehicle'])['model'])} · ${jstr(jmap(d['vehicle'])['plate_number'])}', style: TextStyle(fontSize: 12, color: p.muted)),
                      Text('Applied ${formatDate(d['created_at'])}', style: TextStyle(fontSize: 11, color: p.faint)),
                    ]),
                  ),
                ),
            ]);
          },
        ),
      ),
    ]);
  }
}

class _DriverScreen extends StatefulWidget {
  const _DriverScreen({required this.driverId});
  final String driverId;

  @override
  State<_DriverScreen> createState() => _DriverScreenState();
}

class _DriverScreenState extends State<_DriverScreen> {
  late final session = context.read<AdminSession>();
  late final query = Query<Json>(() async => jmap(await session.api.taxiDriver(widget.driverId)), client: session.client);
  final reason = TextEditingController();
  Object? error;
  bool busy = false;

  @override
  void dispose() {
    query.dispose();
    reason.dispose();
    super.dispose();
  }

  Future<void> _review(String decision) async {
    setState(() => busy = true);
    try {
      await session.api.reviewTaxiDriver(widget.driverId, decision, reason.text.trim());
      if (mounted) Navigator.pop(context, true);
    } catch (err) {
      if (mounted) setState(() => error = err);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  // Private documents open with the admin's sign-in (they have no public link).
  Future<void> _openDocument(Json doc) async {
    try {
      final index = jint(doc['index']);
      final (bytes, type) = await session.client.file(session.api.taxiDriverDocumentPath(widget.driverId, index));
      if (!mounted) return;
      if (type.startsWith('image/')) {
        await Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => Scaffold(appBar: AppBar(title: Text(jstr(doc['label']))), body: InteractiveViewer(maxScale: 6, child: Center(child: Image.memory(bytes)))),
        ));
      } else {
        await document.openDocument(bytes, type.split(';').first, 'taxi-driver-${widget.driverId}-$index');
      }
    } catch (err) {
      if (mounted) setState(() => error = err);
    }
  }

  static const _labels = {'approve': 'Verify driver', 'reject': 'Ask for changes', 'suspend': 'Suspend', 'reinstate': 'Reinstate'};

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Taxi driver')),
      body: PageBody(onRefresh: query.load, children: [
        QueryView<Json>(
          query: query,
          builder: (context, data) {
            final d = jmap(data['driver']);
            final car = jmap(d['vehicle']);
            final decisions = const {
                  'pending': ['approve', 'reject'],
                  'rejected': ['approve'],
                  'approved': ['suspend'],
                  'suspended': ['reinstate'],
                }[jstr(d['status'])] ??
                const <String>[];
            Widget line(String label, String value) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(children: [
                    SizedBox(width: 110, child: Text(label, style: TextStyle(fontSize: 12, color: p.muted))),
                    Expanded(child: Text(value, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.text))),
                  ]),
                );
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: spaced([
              Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text(jstr(d['full_name']), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: p.text)),
                ToneBadge(_driverStatuses[jstr(d['status'])] ?? jstr(d['status']), tone: _driverTone[jstr(d['status'])] ?? Tone.slate),
              ]),
              SectionCard(
                title: 'Identity',
                child: Column(children: [
                  line('Phone', jstr(d['phone'])),
                  // Older applications only: new drivers send just a licence photo.
                  if (jstr(d['national_id_number']).isNotEmpty) line('National ID', jstr(d['national_id_number'])),
                  if (jstr(d['licence_number']).isNotEmpty)
                    line('Licence', '${jstr(d['licence_number'])}${d['licence_expiry'] == null ? '' : ' · until ${formatDate(d['licence_expiry'], withTime: false)}'}'),
                  line('Journeys', '${jint(d['journeys'])}'),
                ]),
              ),
              SectionCard(
                title: 'Vehicle',
                child: Text(
                  '${[jstr(car['colour']), jstr(car['make']), jstr(car['model']), jstr(car['year'])].where((x) => x.isNotEmpty).join(' ')} · ${jstr(car['plate_number'])} · ${jint(car['seats'])} passenger seats',
                  style: TextStyle(fontSize: 13, color: p.text),
                ),
              ),
              SectionCard(
                title: 'Documents',
                child: Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final doc in jlist(d['documents'])) SmallButton(jstr(doc['label']), icon: Icons.description_outlined, onPressed: () => _openDocument(doc)),
                ]),
              ),
              if (jstr(d['rejection_reason']).isNotEmpty) Text('Last note: ${jstr(d['rejection_reason'])}', style: TextStyle(fontSize: 12, color: p.muted)),
              if (error != null) ErrorNote(error: error),
              if (session.can('drivers:write') && decisions.isNotEmpty) ...[
                if (decisions.any((x) => x == 'reject' || x == 'suspend'))
                  TextField(controller: reason, maxLines: 2, maxLength: 300, decoration: InputDecoration(labelText: trn('Reason (sent to the driver; needed to ask for changes or suspend)'))),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final x in decisions)
                    x == 'approve' || x == 'reinstate'
                        ? FilledButton(onPressed: busy ? null : () => _review(x), child: Text(_labels[x]!))
                        : OutlinedButton(onPressed: busy ? null : () => _review(x), child: Text(_labels[x]!)),
                ]),
              ],
            ]));
          },
        ),
      ]),
    );
  }
}
