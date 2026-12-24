import 'package:flutter/material.dart' hide Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/formatters.dart';
import '../../i18n/kl_text.dart';
import '../../i18n/language.dart';
import 'floor_screens.dart' show selectField;
import 'ops_kit.dart';

const _tone = {
  'pending': Tone.warning,
  'confirmed': Tone.info,
  'booked': Tone.info,
  'arrived': Tone.brand,
  'seated': Tone.success,
  'completed': Tone.neutral,
  'cancelled': Tone.danger,
  'rejected': Tone.danger,
  'no_show': Tone.warning,
};
const _label = {
  'pending': 'To confirm',
  'confirmed': 'Confirmed',
  'booked': 'Confirmed',
  'arrived': 'Arrived',
  'seated': 'Seated',
  'completed': 'Finished',
  'cancelled': 'Cancelled',
  'rejected': 'Declined',
  'no_show': 'No-show',
};
const _deposit = {
  'required': ('Deposit due', Tone.warning),
  'paid': ('Deposit paid', Tone.success),
  'applied': ('Deposit on the bill', Tone.neutral),
  'refunded': ('Give deposit back', Tone.danger),
  'forfeited': ('Deposit kept', Tone.neutral),
};

/// The step buttons the server allows next (`allowed_next_statuses`): path, label, permission.
const _steps = {
  'confirmed': ('confirm', 'Confirm', 'reservations.confirm'),
  'rejected': ('reject', 'Decline', 'reservations.confirm'),
  'arrived': ('arrive', 'Arrived', 'reservations.check_in'),
  'seated': ('seat', 'Seat', 'reservations.manage_sessions'),
  'cancelled': ('cancel', 'Cancel', 'reservations.cancel'),
  'no_show': ('no-show', 'No-show', 'reservations.cancel'),
};

/// Rwanda wall-clock time (UTC+2) for a server time, whatever the phone's zone.
DateTime rwandaTime(DateTime at) => at.toUtc().add(const Duration(hours: 2));

/// The moment a Rwanda wall-clock time stands for.
DateTime fromRwanda(DateTime wall) => DateTime.utc(wall.year, wall.month, wall.day, wall.hour, wall.minute).subtract(const Duration(hours: 2));

String _two(int n) => n.toString().padLeft(2, '0');
String rwandaClock(DateTime at) {
  final t = rwandaTime(at);
  return '${_two(t.hour)}:${_two(t.minute)}';
}

String rwandaDay(DateTime at) {
  const days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
  const months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
  final t = rwandaTime(at);
  return '${days[t.weekday - 1]} ${t.day} ${months[t.month - 1]}';
}

/// Picks a date and a time (Rwanda time) starting at [initial]. Null when cancelled.
Future<DateTime?> pickRwandaDateTime(BuildContext context, DateTime initial) async {
  final wall = rwandaTime(initial);
  final day = await showDatePicker(
    context: context,
    initialDate: DateTime(wall.year, wall.month, wall.day),
    firstDate: DateTime(wall.year - 1),
    lastDate: DateTime(wall.year + 2),
  );
  if (day == null || !context.mounted) return null;
  final time = await showTimePicker(context: context, initialTime: TimeOfDay(hour: wall.hour, minute: wall.minute));
  if (time == null) return null;
  return fromRwanda(DateTime(day.year, day.month, day.day, time.hour, time.minute));
}

/// Reservations (the website's VendorReservationsPage): table bookings,
/// which tables are free, and who is dining right now.
class ReservationsScreen extends ConsumerStatefulWidget {
  const ReservationsScreen({super.key});

  @override
  ConsumerState<ReservationsScreen> createState() => _ReservationsScreenState();
}

class _ReservationsScreenState extends ConsumerState<ReservationsScreen> {
  String? tab;

  @override
  Widget build(BuildContext context) {
    final ws = ref.watch(workspaceProvider).value ?? const KitchenWorkspace();
    final tabs = {
      if (ws.canIn('reservations.view')) 'bookings': 'Bookings',
      if (ws.canIn('reservations.table_availability') || ws.canIn('reservations.view')) 'availability': 'Free tables',
      if (ws.canIn('reservations.active_sessions') || ws.canIn('tables.sessions_view')) 'sessions': 'Dining now',
    };
    final current = tabs.containsKey(tab) ? tab! : (tabs.keys.isEmpty ? 'bookings' : tabs.keys.first);
    return Scaffold(
      appBar: AppBar(title: const Text('Reservations')),
      body: Column(children: [
        if (tabs.length > 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: SizedBox(width: double.infinity, child: Segments<String>(value: current, options: tabs, onChanged: (v) => setState(() => tab = v))),
          ),
        Expanded(
          child: switch (current) {
            'availability' => const _Availability(),
            'sessions' => const _Sessions(),
            _ => const _Bookings(),
          },
        ),
      ]),
    );
  }
}

class _Bookings extends ConsumerStatefulWidget {
  const _Bookings();

  @override
  ConsumerState<_Bookings> createState() => _BookingsState();
}

class _BookingsState extends ConsumerState<_Bookings> with OpsPage {
  String status = '';

  @override
  Duration? get every => const Duration(seconds: 20);

  @override
  Future<Object?> fetch() => api.get('/vendor/reservations');

  String _id(Json r) => Uri.encodeComponent(str(r['id']));

  bool _may(String next, String perm) =>
      ws.canIn(perm) ||
      (next == 'seated' && ws.canIn('tables.seat')) ||
      (next == 'arrived' && ws.canIn('tables.seat')) ||
      (next == 'no_show' && (ws.canIn('reservations.edit') || ws.canIn('reservations.check_in')));

  Future<void> _step(Json r, String next) async {
    final step = _steps[next]!;
    if (next == 'seated' && r['table'] == null) {
      await _openForm(r, seatOnly: true);
      return;
    }
    if (next == 'cancelled' || next == 'rejected') {
      final yes = await confirm(context, title: '${step.$2} the booking of ${str(r['name'])}?', message: 'The guest is told.', confirmLabel: step.$2, destructive: true);
      if (!yes) return;
    }
    await run('${r['id']}$next', () => api.post('/vendor/reservations/${_id(r)}/${step.$1}', data: const <String, dynamic>{}));
  }

  Future<void> _openForm(Json booking, {bool seatOnly = false}) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _BookingForm(booking: booking, seatOnly: seatOnly),
    );
    if (saved == true) {
      await load(silent: true);
      if (mounted) showSuccess(context, seatOnly ? 'Seated.' : 'Booking saved.');
    }
  }

  Future<void> _openDeposit(Json booking) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _DepositForm(booking: booking),
    );
    if (saved == true) {
      await load(silent: true);
      if (mounted) showSuccess(context, 'Deposit recorded.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final counts = asJson(data?['counts']);
    final rows = asJsonList(data?['reservations']).where((r) => status.isEmpty || r['status'] == status).toList();
    final byDay = <String, List<Json>>{};
    for (final r in rows) {
      final at = dateOrNull(r['starts_at']);
      byDay.putIfAbsent(at == null ? '' : rwandaDay(at), () => []).add(r);
    }
    final filters = {'': 'All', 'pending': 'To confirm', 'confirmed': 'Confirmed', 'arrived': 'Arrived', 'seated': 'Seated'};
    return Scaffold(
      floatingActionButton: ws.canIn('reservations.create')
          ? FloatingActionButton.extended(onPressed: () => _openForm(const {}), icon: const Icon(Icons.add), label: const Text('New booking'))
          : null,
      body: body(header: [
        SizedBox(
          height: 40,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final e in filters.entries)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  label: Text(e.key.isNotEmpty && intOf(counts[e.key]) > 0 ? '${tr(e.value)} · ${intOf(counts[e.key])}' : e.value),
                  selected: status == e.key,
                  onSelected: (_) => setState(() => status = e.key),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 8),
      ], (json) {
        if (rows.isEmpty) return [const EmptyState(icon: Icons.event_available_outlined, title: 'No bookings in the next two weeks')];
        return [
          for (final day in byDay.entries) ...[
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 6),
              child: Text(day.key.toUpperCase(), style: Theme.of(context).textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w900)),
            ),
            for (final r in day.value) Padding(padding: const EdgeInsets.only(bottom: 10), child: _card(r)),
          ],
          const SizedBox(height: 70),
        ];
      }),
    );
  }

  Widget _card(Json r) {
    final at = dateOrNull(r['starts_at']);
    final table = r['table'] is Map ? asJson(r['table']) : null;
    final deposit = asJson(r['deposit']);
    final dep = _deposit[str(deposit['status'])];
    final preorder = asJsonList(r['preorder_items']);
    final requests = [strOrNull(r['special_requests']), strOrNull(r['dietary_notes'])].whereType<String>().where((s) => s.isNotEmpty).join(' · ');
    final s = str(r['status']);
    final small = Theme.of(context).textTheme.bodySmall;
    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(str(r['name']), style: const TextStyle(fontWeight: FontWeight.w900)),
              Text('${at == null ? '' : rwandaClock(at)} · ${intOf(r['duration_minutes'])} min · ${intOf(r['party_size'])} guests', style: small),
              Text('${table == null ? tr('No table yet') : str(table['label'])}${strOrNull(r['phone']) != null ? ' · ${r['phone']}' : ''}', style: small),
              if (strOrNull(r['notes']) != null) Text(str(r['notes']), style: small),
            ]),
          ),
          StatusChip(label: _label[s] ?? s, tone: _tone[s] ?? Tone.neutral, dense: true),
        ]),
        if (requests.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text('“$requests”', style: small)),
        Wrap(spacing: 6, runSpacing: 6, children: [
          if (r['source'] == 'online') const StatusChip(label: 'Online', tone: Tone.brand, dense: true),
          if (dep != null)
            StatusChip(
              label: '${tr(dep.$1)}${intOf(deposit['paid_rwf']) > 0 ? ' · ${formatRwf(intOf(deposit['paid_rwf']))}' : intOf(deposit['required_rwf']) > 0 ? ' · ${formatRwf(intOf(deposit['required_rwf']))}' : ''}',
              tone: dep.$2,
              dense: true,
            ),
          if (preorder.isNotEmpty)
            StatusChip(
              label: '${tr('Pre-order')}: ${preorder.map((i) => '${intOf(i['quantity'])}× ${str(i['name'])}').join(', ')}${boolOf(r['preorder_sent']) ? ' (${tr('sent')})' : ''}',
              tone: Tone.info,
              dense: true,
            ),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 6, children: [
          for (final next in stringList(r['allowed_next_statuses']))
            if (_steps[next] != null && _may(next, _steps[next]!.$3))
              (next == 'cancelled' || next == 'rejected' ? OutlinedButton.new : FilledButton.tonal)(
                onPressed: busy.isNotEmpty ? null : () => _step(r, next),
                child: Text(_steps[next]!.$2),
              ),
          if (const ['pending', 'confirmed', 'arrived', 'seated'].contains(s) &&
              ws.canIn('reservations.deposits') &&
              const ['none', 'required', 'paid'].contains(strOrNull(deposit['status']) ?? 'none'))
            OutlinedButton(onPressed: () => _openDeposit(r), child: const Text('Deposit')),
          if (s == 'seated' && (ws.canIn('reservations.extend_close') || ws.canIn('reservations.edit')))
            OutlinedButton(
              onPressed: busy.isNotEmpty ? null : () => run('${r['id']}extend', () => api.patch('/vendor/reservations/${_id(r)}', data: {'duration_minutes': intOf(r['duration_minutes']) + 30}), success: 'Added 30 minutes.'),
              child: const Text('+30 min'),
            ),
          if (const ['pending', 'confirmed', 'booked'].contains(s) && ws.canIn('reservations.edit'))
            OutlinedButton(onPressed: () => _openForm(r), child: const Text('Edit')),
        ]),
      ]),
    );
  }
}

class _BookingForm extends ConsumerStatefulWidget {
  const _BookingForm({required this.booking, this.seatOnly = false});
  final Json booking;
  final bool seatOnly;

  @override
  ConsumerState<_BookingForm> createState() => _BookingFormState();
}

class _BookingFormState extends ConsumerState<_BookingForm> {
  late final name = TextEditingController(text: str(widget.booking['name']));
  late final phone = TextEditingController(text: str(widget.booking['phone']));
  late final guests = TextEditingController(text: '${intOf(widget.booking['party_size'], 2)}');
  late final minutes = TextEditingController(text: '${intOf(widget.booking['duration_minutes'], 90)}');
  late final requests = TextEditingController(text: str(widget.booking['special_requests']));
  late final notes = TextEditingController(text: str(widget.booking['notes']));
  late DateTime startsAt = dateOrNull(widget.booking['starts_at']) ?? DateTime.now().add(const Duration(hours: 1));
  late String tableId = str(asJson(widget.booking['table'])['id']);
  List<Json> tables = const [];
  bool busy = false;
  bool more = false;

  bool get isNew => strOrNull(widget.booking['id']) == null;
  KitchenWorkspace get ws => ref.read(workspaceProvider).value ?? const KitchenWorkspace();

  @override
  void initState() {
    super.initState();
    _loadTables();
  }

  @override
  void dispose() {
    for (final c in [name, phone, guests, minutes, requests, notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadTables() async {
    if (!ws.canIn('reservations.assign_tables')) return;
    try {
      final result = asJson(await ref.read(apiClientProvider).get('/vendor/reservations/availability', query: {
        'at': startsAt.toUtc().toIso8601String(),
        'party_size': int.tryParse(guests.text) ?? 2,
        'duration_minutes': int.tryParse(minutes.text) ?? 90,
      }));
      if (mounted) setState(() => tables = asJsonList(result['tables']));
    } catch (_) {
      // The table list is a help; the booking can still be saved without it.
    }
  }

  Future<void> _save() async {
    setState(() => busy = true);
    final api = ref.read(apiClientProvider);
    try {
      final id = Uri.encodeComponent(str(widget.booking['id']));
      if (widget.seatOnly) {
        await api.post('/vendor/reservations/$id/seat', data: {'table_id': tableId});
      } else {
        final body = <String, dynamic>{
          'name': name.text.trim(),
          'phone': phone.text.trim(),
          'party_size': int.tryParse(guests.text) ?? 0,
          'duration_minutes': int.tryParse(minutes.text) ?? 0,
          'starts_at': startsAt.toUtc().toIso8601String(),
          'special_requests': requests.text.trim(),
          'notes': notes.text.trim(),
          if (ws.canIn('reservations.assign_tables') && tableId.isNotEmpty) 'table_id': tableId,
        };
        if (isNew) {
          await api.post('/vendor/reservations', data: body);
        } else {
          await api.patch('/vendor/reservations/$id', data: body);
        }
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) await reportFailure(context, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String _tableLabel(Json t) {
    final parts = StringBuffer(str(t['label']));
    if (intOf(t['capacity']) > 0) parts.write(' (${intOf(t['capacity'])})');
    if (strOrNull(t['booked_by']) != null) {
      parts.write(' · ${tr('booked by')} ${t['booked_by']}');
    } else if (!boolOf(t['fits'], true)) {
      parts.write(' · ${tr('too small')}');
    } else if (!boolOf(t['is_active'], true)) {
      parts.write(' · ${tr('off')}');
    }
    return parts.toString();
  }

  @override
  Widget build(BuildContext context) {
    final mayAssign = ws.canIn('reservations.assign_tables');
    final current = str(asJson(widget.booking['table'])['id']);
    final free = [for (final t in tables) if (boolOf(t['free']) || str(t['id']) == current) t];
    final tableField = mayAssign
        ? selectField<String>(
            'Table',
            free.any((t) => str(t['id']) == tableId) ? tableId : '',
            {if (!widget.seatOnly) '': 'Choose later', for (final t in free) str(t['id']): _tableLabel(t)},
            (v) => setState(() => tableId = v ?? ''),
          )
        : const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(context).bottom + 20),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(widget.seatOnly ? 'Seat ${str(widget.booking['name'])}' : isNew ? 'New booking' : 'Edit booking: ${str(widget.booking['name'])}',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          if (widget.seatOnly) ...[
            tableField,
            if (free.isEmpty) const Padding(padding: EdgeInsets.only(top: 8), child: Text('No table is free for this booking right now.')),
          ] else ...[
            TextField(controller: name, autofocus: isNew, decoration: InputDecoration(labelText: trn('Name'))),
            const SizedBox(height: 10),
            TextField(controller: phone, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: trn('Phone'))),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                child: TextField(controller: guests, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: trn('Guests')), onChanged: (_) => _loadTables()),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(controller: minutes, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: trn('Minutes')), onChanged: (_) => _loadTables()),
              ),
            ]),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              icon: const Icon(Icons.schedule),
              label: Text('${rwandaDay(startsAt)} · ${rwandaClock(startsAt)}'),
              onPressed: () async {
                final picked = await pickRwandaDateTime(context, startsAt);
                if (picked != null) {
                  setState(() => startsAt = picked);
                  _loadTables();
                }
              },
            ),
            if (mayAssign) ...[const SizedBox(height: 10), tableField],
            TextButton(onPressed: () => setState(() => more = !more), child: Text(more ? 'Fewer details' : 'More details (optional)')),
            if (more) ...[
              TextField(controller: requests, decoration: InputDecoration(labelText: trn("Guest's requests"), hintText: trn('Birthday, high chair, window seat…'))),
              const SizedBox(height: 10),
              TextField(controller: notes, decoration: InputDecoration(labelText: trn('Notes for the team'))),
            ],
          ],
          const SizedBox(height: 14),
          FilledButton(
            onPressed: busy || (widget.seatOnly && tableId.isEmpty) ? null : _save,
            child: Text(widget.seatOnly ? 'Seat at this table' : 'Save booking'),
          ),
        ]),
      ),
    );
  }
}

class _DepositForm extends ConsumerStatefulWidget {
  const _DepositForm({required this.booking});
  final Json booking;

  @override
  ConsumerState<_DepositForm> createState() => _DepositFormState();
}

class _DepositFormState extends ConsumerState<_DepositForm> {
  late final deposit = asJson(widget.booking['deposit']);
  late final amount = TextEditingController(text: () {
    final due = intOf(deposit['required_rwf']) - intOf(deposit['paid_rwf']);
    return due > 0 ? '$due' : '';
  }());
  final reference = TextEditingController();
  String method = 'cash';
  bool busy = false;

  @override
  void dispose() {
    amount.dispose();
    reference.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => busy = true);
    try {
      await ref.read(apiClientProvider).post('/vendor/reservations/${Uri.encodeComponent(str(widget.booking['id']))}/deposit', data: {
        'amount_rwf': int.tryParse(amount.text) ?? 0,
        'method': method,
        'reference': reference.text.trim(),
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) await reportFailure(context, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(context).bottom + 20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Deposit: ${str(widget.booking['name'])}', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          const Text("Counted on the table's bill when the guests are seated. If they cancel late or don't come, your rules decide whether it's kept."),
          const SizedBox(height: 12),
          TextField(controller: amount, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: trn('Amount (RWF)'))),
          const SizedBox(height: 10),
          selectField<String>('Paid by', method, const {'cash': 'Cash', 'mobile_money': 'Mobile Money', 'card': 'Card', 'other': 'Other'}, (v) => setState(() => method = v ?? 'cash')),
          const SizedBox(height: 10),
          TextField(controller: reference, maxLength: 80, decoration: InputDecoration(labelText: trn('Reference (optional)'))),
          FilledButton(onPressed: busy ? null : _save, child: const Text('Record deposit')),
        ]),
      );
}

class _Availability extends ConsumerStatefulWidget {
  const _Availability();

  @override
  ConsumerState<_Availability> createState() => _AvailabilityState();
}

class _AvailabilityState extends ConsumerState<_Availability> with OpsPage {
  DateTime at = DateTime.now();
  int party = 2;

  @override
  Duration? get every => const Duration(seconds: 30);

  @override
  Future<Object?> fetch() => api.get('/vendor/reservations/availability', query: {'at': at.toUtc().toIso8601String(), 'party_size': party});

  @override
  Widget build(BuildContext context) {
    return body(header: [
      Row(children: [
        Expanded(
          child: OutlinedButton.icon(
            icon: const Icon(Icons.schedule),
            label: Text('${rwandaDay(at)} · ${rwandaClock(at)}', overflow: TextOverflow.ellipsis),
            onPressed: () async {
              final picked = await pickRwandaDateTime(context, at);
              if (picked != null) {
                setState(() => at = picked);
                load();
              }
            },
          ),
        ),
        const SizedBox(width: 8),
        IconButton.outlined(onPressed: party > 1 ? () => setState(() { party--; load(); }) : null, icon: const Icon(Icons.remove)),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Text('$party', style: const TextStyle(fontWeight: FontWeight.w900))),
        IconButton.outlined(onPressed: () => setState(() { party++; load(); }), icon: const Icon(Icons.add)),
      ]),
      const SizedBox(height: 10),
    ], (json) {
      final tables = asJsonList(json['tables']);
      if (tables.isEmpty) return [const EmptyState(icon: Icons.table_restaurant_outlined, title: 'No tables yet')];
      return [
        GridView.count(
          crossAxisCount: 3,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 1.1,
          children: [
            for (final t in tables)
              AppCard(
                color: toneColors(context, boolOf(t['free']) ? Tone.success : Tone.neutral).background,
                padding: const EdgeInsets.all(8),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text(str(t['label']), style: const TextStyle(fontWeight: FontWeight.w900), maxLines: 1, overflow: TextOverflow.ellipsis),
                  if (intOf(t['capacity']) > 0) Text('${intOf(t['capacity'])} seats', style: Theme.of(context).textTheme.bodySmall),
                  Text(
                    boolOf(t['free'])
                        ? 'Free'
                        : strOrNull(t['booked_by']) != null
                            ? '${tr('Booked')}: ${t['booked_by']}'
                            : !boolOf(t['is_active'], true)
                                ? 'Off'
                                : 'Too small',
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                  ),
                ]),
              ),
          ],
        ),
      ];
    });
  }
}

class _Sessions extends ConsumerStatefulWidget {
  const _Sessions();

  @override
  ConsumerState<_Sessions> createState() => _SessionsState();
}

class _SessionsState extends ConsumerState<_Sessions> with OpsPage {
  @override
  Duration? get every => const Duration(seconds: 15);

  @override
  Future<Object?> fetch() => api.get('/vendor/sessions');

  @override
  Widget build(BuildContext context) {
    final mayClose = ws.canIn('tables.close_sessions') || ws.canIn('reservations.manage_sessions') || ws.canIn('reservations.extend_close');
    return body((json) {
      final rows = asJsonList(json['sessions']);
      if (rows.isEmpty) return [const EmptyState(icon: Icons.people_outline, title: 'No tables in use')];
      final small = Theme.of(context).textTheme.bodySmall;
      return [
        for (final r in rows)
          Builder(builder: (context) {
            final table = asJson(r['table']);
            final bill = r['bill'] is Map ? asJson(r['bill']) : null;
            final reservation = r['reservation'] is Map ? asJson(r['reservation']) : null;
            final server = r['server'] is Map ? asJson(r['server']) : null;
            final open = intOf(r['open_orders']);
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AppCard(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(str(table['label']), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900)),
                  Text('Since ${whenLabel(r['since'])} · $open ${open == 1 ? 'order' : 'orders'} in progress', style: small),
                  if (reservation != null) Text('Booking: ${str(reservation['name'])} (${intOf(reservation['party_size'])})', style: small),
                  if (bill != null) Text('${str(bill['invoice_number'])}: ${formatRwf(intOf(bill['balance_due_rwf']))} due', style: const TextStyle(fontWeight: FontWeight.w800)),
                  if (server != null) Text('Server: ${str(server['name'])}${intOf(r['guest_count']) > 0 ? ' · ${intOf(r['guest_count'])} guests' : ''}', style: small),
                  if ((strOrNull(r['session_id']) != null || bill != null) && mayClose)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: OutlinedButton(
                        onPressed: busy.isNotEmpty
                            ? null
                            : () => run(
                                  str(table['id']),
                                  () => strOrNull(r['session_id']) != null
                                      ? api.post('/vendor/table-sessions/${Uri.encodeComponent(str(r['session_id']))}/close', data: const <String, dynamic>{})
                                      : api.post('/vendor/invoices/${Uri.encodeComponent(str(bill!['id']))}/close', data: const <String, dynamic>{}),
                                  success: 'Session closed.',
                                ),
                        child: const Text('Close the session'),
                      ),
                    ),
                ]),
              ),
            );
          }),
      ];
    });
  }
}
