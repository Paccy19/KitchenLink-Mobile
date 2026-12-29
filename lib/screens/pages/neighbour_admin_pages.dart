import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../api/api_client.dart';
import '../../i18n/kl_text.dart';
import '../../i18n/language.dart';
import '../../state/admin_session.dart';
import '../../ui/format.dart';
import '../../ui/query.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';

/// My Neighbour for admins: reports (the website's AdminNeighbourReportsPage)
/// and nearby services bookings and provider payouts
/// (AdminNeighbourServicesPage).

const _reason = {'spam': 'Spam', 'harassment': 'Harassment', 'scam': 'Scam', 'inappropriate': 'Inappropriate', 'other': 'Other'};
const _action = {'none': 'Dismissed', 'warned': 'Warned', 'restricted': 'Stopped from sending'};

/// Support → My Neighbour reports. Admins see only what was reported (a copy
/// of that one message), never the rest of the private chat.
class NeighbourReportsPage extends StatefulWidget {
  const NeighbourReportsPage({super.key});

  @override
  State<NeighbourReportsPage> createState() => _NeighbourReportsPageState();
}

class _NeighbourReportsPageState extends State<NeighbourReportsPage> {
  late final session = context.read<AdminSession>();
  String _status = 'open';
  int _page = 1;
  late final query = Query<Json>(
    () async => jmap(await session.api.neighbourReports({'status': _status.isEmpty ? null : _status, 'page': _page, 'limit': 20})),
    client: session.client,
    poll: const Duration(seconds: 30),
  );
  Object? error;

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  void _set(String status) {
    setState(() {
      _status = status;
      _page = 1;
    });
    query.load();
  }

  Future<void> _lift(String id) async {
    try {
      await session.api.liftNeighbourRestriction(id);
    } catch (err) {
      if (mounted) setState(() => error = err);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canWrite = session.can('neighbour:write');
    final p = Palette.of(context);
    return PageBody(onRefresh: query.load, children: [
      const PageHeader(title: 'My Neighbour reports', description: 'People reported in direct messages. You see only the reported message, never the whole conversation.'),
      if (error != null) ErrorNote(error: error),
      SectionCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final (key, label) in const [('open', 'Open'), ('actioned', 'Acted on'), ('dismissed', 'Dismissed'), ('', 'All')])
              SmallButton(label, primary: _status == key, onPressed: () => _set(key)),
          ]),
          const SizedBox(height: 12),
          QueryView<Json>(
            query: query,
            builder: (context, data) {
              final items = jlist(data['items']);
              if (items.isEmpty) return const EmptyState(icon: Icons.flag_outlined, title: 'No reports', description: 'Nothing to look at here.');
              final meta = jmap(data['meta']);
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (final r in items)
                  Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: p.divider)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                        ToneBadge(_reason[jstr(r['reason'])] ?? jstr(r['reason']), tone: Tone.red),
                        Text(jstr(r['reported_name']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.text)),
                        if (jstr(r['reported_username']).isNotEmpty) Text('@${jstr(r['reported_username'])}', style: TextStyle(fontSize: 12, color: p.muted)),
                        if (jint(r['reports_against_person']) > 1) ToneBadge('${jint(r['reports_against_person'])} ${tr('reports')}', tone: Tone.amber),
                        if (r['reported_restricted_until'] != null)
                          ToneBadge("${tr("Can't send until")} ${formatDate(r['reported_restricted_until'], withTime: false)}"),
                      ]),
                      const SizedBox(height: 4),
                      Text(formatDate(r['created_at']), style: TextStyle(fontSize: 11, color: p.faint)),
                      Text('${tr('Reported by')} ${jstr(r['reporter_name'], tr('someone'))}', style: TextStyle(fontSize: 12, color: p.muted)),
                      if (r['message'] is Map)
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(top: 6),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(color: p.stone100, border: Border(left: BorderSide(color: p.divider, width: 4))),
                          child: Text(
                            jstr(jmap(r['message'])['body']).isNotEmpty
                                ? jstr(jmap(r['message'])['body'])
                                : jstr(jmap(r['message'])['attachment_name']).isNotEmpty
                                    ? '[${jstr(jmap(r['message'])['attachment_name'])}]'
                                    : '',
                            style: TextStyle(fontSize: 13, color: p.text),
                          ),
                        ),
                      if (jstr(r['details']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text('“${jstr(r['details'])}”', style: TextStyle(fontSize: 13, color: p.text))),
                      if (jstr(r['status']) != 'open')
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            '${tr(_action[jstr(r['action'])] ?? jstr(r['status']))} · ${formatDate(r['resolved_at'])}${jstr(r['admin_note']).isNotEmpty ? ' · ${jstr(r['admin_note'])}' : ''}',
                            style: TextStyle(fontSize: 12, color: p.muted),
                          ),
                        ),
                      if (canWrite)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Wrap(spacing: 8, runSpacing: 8, children: [
                            if (jstr(r['status']) == 'open')
                              SmallButton('Handle', primary: true, onPressed: () async {
                                final done = await showAppSheet<bool>(context, _HandleReport(id: jstr(r['id'])));
                                if (done == true) query.load();
                              }),
                            if (r['reported_restricted_until'] != null) SmallButton('Let them send again', onPressed: () => _lift(jstr(r['id']))),
                          ]),
                        ),
                    ]),
                  ),
                if (jint(meta['total']) > jint(meta['limit'], 20))
                  Pager(
                    page: _page,
                    limit: jint(meta['limit'], 20),
                    total: jint(meta['total']),
                    onPage: (page) {
                      setState(() => _page = page);
                      query.load();
                    },
                  ),
              ]);
            },
          ),
        ]),
      ),
    ]);
  }
}

class _HandleReport extends StatefulWidget {
  const _HandleReport({required this.id});
  final String id;

  @override
  State<_HandleReport> createState() => _HandleReportState();
}

class _HandleReportState extends State<_HandleReport> {
  String _action = 'warn';
  final _days = TextEditingController(text: '7');
  final _note = TextEditingController();
  bool _busy = false;
  Object? _error;

  @override
  void dispose() {
    _days.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await context.read<AdminSession>().api.resolveNeighbourReport(widget.id, {
        'action': _action,
        if (_action == 'restrict') 'days': int.tryParse(_days.text) ?? 7,
        if (_note.text.trim().isNotEmpty) 'note': _note.text.trim(),
      });
      if (mounted) Navigator.of(context).pop(true);
    } catch (err) {
      if (mounted) setState(() => _error = err);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SheetScaffold(
        title: 'Handle report',
        actions: [
          SmallButton('Cancel', onPressed: () => Navigator.of(context).pop(false)),
          SmallButton(_busy ? 'Saving…' : 'Save', primary: true, onPressed: _busy ? null : _save),
        ],
        children: [
          WebField(
            label: 'What to do',
            child: WebSelect<String>(
              value: _action,
              options: const {'warn': 'Warn them', 'restrict': 'Stop them sending messages for a while', 'dismiss': 'Nothing wrong: dismiss'},
              onChanged: (v) => setState(() => _action = v),
            ),
          ),
          if (_action == 'restrict') ...[
            const SizedBox(height: 12),
            WebField(
              label: 'For how many days (1–90)',
              child: WebInput(controller: _days, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(2)]),
            ),
          ],
          const SizedBox(height: 12),
          WebField(label: 'Note for the team (optional)', child: WebInput(controller: _note, inputFormatters: [LengthLimitingTextInputFormatter(500)])),
          if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: ErrorNote(error: _error)),
        ],
      );
}

const _bookingStatus = {
  'quote_requested': 'Waiting for a price',
  'quoted': 'Price sent',
  'requested': 'Waiting for the owner',
  'pending_payment': 'Waiting for payment',
  'confirmed': 'Confirmed',
  'active': 'Car out',
  'returned': 'Car returned',
  'completed': 'Done',
  'cancelled': 'Cancelled',
  'expired': 'Not paid in time',
};

/// Finance → Service bookings: every nearby service booking (who, when, money).
/// Car rentals are bookings too (CAR_RENTAL.md): the Kind filter shows them,
/// and disputed extra charges are settled here.
class ServiceBookingsPage extends StatefulWidget {
  const ServiceBookingsPage({super.key, this.initialKind = ''});

  /// `rental`, `service` or `disputed` (a notification's `?kind=`).
  final String initialKind;

  @override
  State<ServiceBookingsPage> createState() => _ServiceBookingsPageState();
}

class _ServiceBookingsPageState extends State<ServiceBookingsPage> {
  late final session = context.read<AdminSession>();
  String _status = '';
  String _q = '';
  late String _kind = const ['service', 'rental', 'disputed'].contains(widget.initialKind) ? widget.initialKind : '';
  late final query = Query<Json>(
    () async => jmap(await session.api.serviceBookings({
      'status': _status.isEmpty ? null : _status,
      'q': _q.isEmpty ? null : _q,
      'kind': _kind == 'disputed' ? 'rental' : (_kind.isEmpty ? null : _kind),
      'disputed': _kind == 'disputed' ? 'true' : null,
    })),
    client: session.client,
  );

  Future<void> _settle(Json b) async {
    final done = await showAppSheet<bool>(context, _ResolveCharges(booking: b));
    if (done == true) await query.load();
  }

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return PageBody(onRefresh: query.load, children: [
      const PageHeader(title: 'Service bookings', description: 'Nearby services booked in My Neighbour. Money is held until the job is done, then the provider is paid minus the platform fee.'),
      SectionCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(spacing: 8, runSpacing: 8, children: [
            SizedBox(
              width: 240,
              child: WebSelect<String>(
                value: _status,
                options: {'': 'All', ..._bookingStatus},
                onChanged: (v) {
                  setState(() => _status = v);
                  query.load();
                },
              ),
            ),
            SizedBox(
              width: 240,
              child: WebSelect<String>(
                value: _kind,
                options: const {'': 'Services and car rentals', 'service': 'Services', 'rental': 'Car rentals', 'disputed': 'Disputed rental charges'},
                onChanged: (v) {
                  setState(() => _kind = v);
                  query.load();
                },
              ),
            ),
            SizedBox(
              width: 240,
              child: WebSearchInput(
                hint: 'Reference or service',
                onSubmit: (v) {
                  setState(() => _q = v.trim());
                  query.load();
                },
              ),
            ),
          ]),
          const SizedBox(height: 12),
          QueryView<Json>(
            query: query,
            builder: (context, data) {
              final items = jlist(data['items']);
              if (items.isEmpty) return const EmptyState(icon: Icons.event_available_outlined, title: 'No bookings');
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (final b in items)
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: p.divider)),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('${jstr(jmap(b['service'])['name'])} · ${jstr(b['reference'])}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.text)),
                          Text(
                            '${formatDate(b['starts_at'])} · ${jstr(jmap(b['customer'])['display_name'])} → ${jstr(jmap(b['provider'])['display_name'])} · ${formatRwf(b['price_rwf'])}'
                            '${jint(b['provider_earning_rwf']) > 0 ? ' · ${tr('provider')} ${formatRwf(b['provider_earning_rwf'])} · ${tr('fee')} ${formatRwf(b['platform_fee_rwf'])}' : ''}'
                            '${jint(b['refunded_rwf']) > 0 ? ' · ${tr('refunded')} ${formatRwf(b['refunded_rwf'])}' : ''}',
                            style: TextStyle(fontSize: 12, color: p.muted),
                          ),
                          if (b['kind'] == 'rental') _RentalLine(booking: b),
                        ]),
                      ),
                      const SizedBox(width: 8),
                      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        ToneBadge(_bookingStatus[jstr(b['status'])] ?? jstr(b['status'])),
                        if (b['kind'] == 'rental' && b['status'] == 'returned' && const ['pending', 'disputed'].contains(jstr(jmap(b['rental'])['charges_status'])) && session.can('neighbour:write'))
                          Padding(padding: const EdgeInsets.only(top: 6), child: SmallButton('Settle the charges', primary: true, onPressed: () => _settle(b))),
                      ]),
                    ]),
                  ),
              ]);
            },
          ),
        ]),
      ),
    ]);
  }
}

/// A rental's period, deposit, extra charges, the dispute and the decision.
class _RentalLine extends StatelessWidget {
  const _RentalLine({required this.booking});
  final Json booking;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final r = jmap(booking['rental']);
    final charges = jlist(r['extra_charges']);
    final plate = jstr(jmap(r['vehicle'])['registration']);
    final style = TextStyle(fontSize: 12, color: p.muted);
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${tr('Car rental')} · ${tr('to')} ${formatDate(r['return_at'])} · ${tr('deposit')} ${formatRwf(r['deposit_rwf'])}${plate.isNotEmpty ? ' · $plate' : ''}', style: style),
        if (charges.isNotEmpty)
          Text('${tr('Extra charges')} ${formatRwf(r['extra_charges_rwf'])}: ${charges.map((c) => '${jstr(c['label'])} ${formatRwf(c['amount_rwf'])}').join(', ')}', style: style),
        if (jstr(jmap(r['dispute'])['note']).isNotEmpty) Text('${tr('Customer disputes:')} ${jstr(jmap(r['dispute'])['note'])}', style: TextStyle(fontSize: 12, color: Colors.red.shade700)),
        if (jstr(jmap(r['resolution'])['note']).isNotEmpty) Text('${tr('KitchenLink decided:')} ${jstr(jmap(r['resolution'])['note'])}', style: style),
        if (r['deposit_refund_rwf'] != null) Text('${tr('Deposit back:')} ${formatRwf(r['deposit_refund_rwf'])}', style: style),
      ]),
    );
  }
}

/// Settles a rental's extra charges: the owner keeps what is set here; the
/// rest of the deposit goes back to the customer. Pops true once settled.
class _ResolveCharges extends StatefulWidget {
  const _ResolveCharges({required this.booking});
  final Json booking;

  @override
  State<_ResolveCharges> createState() => _ResolveChargesState();
}

class _ResolveChargesState extends State<_ResolveCharges> {
  late final amount = TextEditingController(text: '${jint(jmap(widget.booking['rental'])['extra_charges_rwf'])}');
  final note = TextEditingController();
  bool busy = false;
  Object? error;

  @override
  void dispose() {
    amount.dispose();
    note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await context.read<AdminSession>().api.resolveRentalCharges(jstr(widget.booking['id']), {'charges_rwf': int.tryParse(amount.text) ?? 0, 'note': note.text.trim()});
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final r = jmap(widget.booking['rental']);
    return SheetScaffold(
      title: '${tr('Settle')} ${jstr(widget.booking['reference'])}',
      actions: [
        OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: busy || note.text.trim().length < 3 ? null : _save, child: const Text('Settle')),
      ],
      children: [
        Text(
          '${tr('The owner asked for')} ${formatRwf(r['extra_charges_rwf'])} ${tr('from the deposit. The owner keeps what you set here; the rest of the deposit goes back to the customer.')}',
          style: TextStyle(fontSize: 13, color: p.muted),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: amount,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(8)],
          decoration: InputDecoration(labelText: trn('The owner keeps (RWF)')),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: note,
          minLines: 3,
          maxLines: 4,
          inputFormatters: [LengthLimitingTextInputFormatter(300)],
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: trn('Why? Both sides see it.')),
        ),
        if (error != null) ErrorNote(error: error),
      ],
    );
  }
}

/// Finance → Service payouts: send the money, then record the transfer reference.
class ServicePayoutsPage extends StatefulWidget {
  const ServicePayoutsPage({super.key});

  @override
  State<ServicePayoutsPage> createState() => _ServicePayoutsPageState();
}

class _ServicePayoutsPageState extends State<ServicePayoutsPage> {
  late final session = context.read<AdminSession>();
  String _status = 'processing';
  late final query = Query<Json>(() async => jmap(await session.api.servicePayouts({'status': _status})), client: session.client);
  Object? error;

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  Future<void> _act(String id, bool complete) async {
    final value = await _ask(context, complete ? 'Transfer reference (e.g. the MoMo transaction id)' : 'Why did it fail? (the provider sees it)');
    if (value == null || value.isEmpty) return;
    try {
      if (complete) {
        await session.api.completeServicePayout(id, value);
      } else {
        await session.api.failServicePayout(id, value);
      }
      if (mounted) setState(() => error = null);
    } catch (err) {
      if (mounted) setState(() => error = err);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final canWrite = session.can('payouts:write');
    return PageBody(onRefresh: query.load, children: [
      const PageHeader(title: 'Service provider payouts', description: 'Send the money, then record the transfer reference. A payout is never marked sent without it.'),
      if (error != null) ErrorNote(error: error),
      SectionCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Align(
            alignment: Alignment.centerLeft,
            child: SizedBox(
              width: 240,
              child: WebSelect<String>(
                value: _status,
                options: const {'processing': 'To send', 'completed': 'Completed', 'failed': 'Failed'},
                onChanged: (v) {
                  setState(() => _status = v);
                  query.load();
                },
              ),
            ),
          ),
          const SizedBox(height: 12),
          QueryView<Json>(
            query: query,
            builder: (context, data) {
              final items = jlist(data['items']);
              if (items.isEmpty) return const EmptyState(icon: Icons.account_balance_wallet_outlined, title: 'Nothing here');
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (final w in items)
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: p.divider)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${formatRwf(w['amount_rwf'])} ${tr('to')} ${jstr(w['phone'])}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.text)),
                      Text(
                        '${jstr(jmap(w['provider'])['display_name'])} · ${tr('asked')} ${formatDate(w['created_at'])}'
                        '${jstr(w['reference']).isNotEmpty ? ' · ref ${jstr(w['reference'])}' : ''}'
                        '${jstr(w['failure_reason']).isNotEmpty ? ' · ${jstr(w['failure_reason'])}' : ''}',
                        style: TextStyle(fontSize: 12, color: p.muted),
                      ),
                      if (canWrite && jstr(w['status']) == 'processing')
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Wrap(spacing: 8, children: [
                            SmallButton('Mark sent', primary: true, onPressed: () => _act(jstr(w['id']), true)),
                            SmallButton('Failed', danger: true, onPressed: () => _act(jstr(w['id']), false)),
                          ]),
                        ),
                    ]),
                  ),
              ]);
            },
          ),
        ]),
      ),
    ]);
  }
}

Future<String?> _ask(BuildContext context, String title) async {
  final controller = TextEditingController();
  final answer = await showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(title),
        const SizedBox(height: 10),
        WebInput(controller: controller),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(dialogContext, controller.text.trim()), child: const Text('OK')),
      ],
    ),
  );
  controller.dispose();
  return answer;
}
