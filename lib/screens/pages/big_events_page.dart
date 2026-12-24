import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import '../../i18n/kl_text.dart';
import '../../i18n/language.dart';
import 'package:provider/provider.dart';

import '../../api/api_client.dart';
import '../../state/admin_session.dart';
import '../../ui/format.dart';
import '../../ui/query.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';

const _statuses = [
  'pending_vendor_review',
  'awaiting_customer_information',
  'negotiation_accepted',
  'negotiating',
  'quotation_submitted',
  'quotation_revision_requested',
  'quotation_rejected',
  'quotation_expired',
  'quotation_accepted',
  'delivery_confirmed',
  'completed',
  'vendor_declined',
  'customer_cancelled',
  'disputed',
];

String _words(String value) => value.replaceAll('_', ' ');

/// Deliveries → Big events: big-event delivery pricing and every special
/// delivery negotiation, with its quotations, chat (read only), history and
/// dispute resolution. The website's AdminDeliveryManagementPage, one for one.
class BigEventsPage extends StatelessWidget {
  const BigEventsPage({super.key, this.openRequest});

  /// A request to open at once (`?request=` in a notification link).
  final String? openRequest;

  @override
  Widget build(BuildContext context) {
    return PageBody(children: [
      const PageHeader(title: 'Delivery Management', description: 'Big-event delivery pricing and special delivery negotiations between customers and kitchens.'),
      const _PricingCard(),
      _RequestsCard(openRequest: openRequest),
    ]);
  }
}

class _PricingCard extends StatefulWidget {
  const _PricingCard();

  @override
  State<_PricingCard> createState() => _PricingCardState();
}

class _PricingCardState extends State<_PricingCard> with BusyState {
  late final session = context.read<AdminSession>();
  Json? saved;
  Object? loadError;
  bool enabled = true;
  String note = '';
  final starting = TextEditingController();
  final perMeter = TextEditingController();
  final minimum = TextEditingController();
  final ceiling = TextEditingController();
  final validity = TextEditingController();
  final exampleKm = TextEditingController(text: '40');

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [starting, perMeter, minimum, ceiling, validity, exampleKm]) {
      c.dispose();
    }
    super.dispose();
  }

  void _apply(Json data) {
    saved = data;
    enabled = data['enabled'] == true;
    starting.text = jstr(data['starting_fee_rwf']);
    perMeter.text = jstr(data['per_meter_rwf']);
    minimum.text = jstr(data['min_fee_rwf']);
    ceiling.text = jstr(data['auto_ceiling_rwf']);
    validity.text = jstr(data['quotation_validity_hours']);
  }

  Future<void> _load() async {
    try {
      final data = jmap(await session.api.bigEventDelivery());
      if (mounted) setState(() => _apply(data));
    } catch (err) {
      if (mounted) setState(() => loadError = err);
    }
  }

  num _n(TextEditingController c) => num.tryParse(c.text.trim()) ?? 0;

  Future<void> _save() async {
    final ok = await run(() async {
      final data = jmap(await session.api.saveBigEventDelivery({
        'enabled': enabled,
        'starting_fee_rwf': _n(starting),
        'per_meter_rwf': _n(perMeter),
        'min_fee_rwf': _n(minimum),
        'auto_ceiling_rwf': _n(ceiling),
        'quotation_validity_hours': _n(validity),
      }));
      setState(() => _apply(data));
    });
    if (ok && mounted) setState(() => note = 'Big-event delivery pricing saved. It applies to new quotes and orders.');
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final editable = session.can('deliveries:write');
    if (saved == null) {
      return SectionCard(title: 'Big-event delivery pricing', child: loadError != null ? ErrorNote(error: loadError) : const LoadingBlock());
    }
    // The same preview as the website (it only explains the rule; the server charges).
    final meters = (num.tryParse(exampleKm.text.trim()) ?? 0).clamp(0, 100000) * 1000;
    final fee = [_n(minimum), (_n(starting) + meters * _n(perMeter)).round()].reduce((a, b) => a > b ? a : b);
    final negotiated = !enabled || fee > _n(ceiling);
    final ceilingKm = _n(perMeter) > 0 ? ((_n(ceiling) - _n(starting)) / _n(perMeter) / 1000).clamp(0, double.infinity) : null;
    Widget field(String label, TextEditingController c, {String? hint, bool decimal = false}) => WebField(
          label: label,
          hint: hint == null ? null : Text(hint),
          child: WebInput(
            controller: c,
            enabled: editable,
            keyboardType: TextInputType.numberWithOptions(decimal: decimal),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(decimal ? r'[0-9.]' : r'[0-9]'))],
            onChanged: (_) => setState(() {}),
          ),
        );
    return SectionCard(
      title: 'Big-event delivery pricing',
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: spaced([
        Text('Charged when a kitchen delivers a big-event order. Kitchens cannot change it; orders keep the price they were charged.', style: TextStyle(fontSize: 12, color: p.muted)),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: enabled,
          onChanged: editable ? (v) => setState(() => enabled = v) : null,
          title: const Text('Automatic big-event pricing on'),
          subtitle: const Text('(off: every big-event delivery is quoted by the kitchen)'),
        ),
        field('Starting fee (RWF)', starting),
        field('Price per meter (RWF)', perMeter, hint: 'Up to 3 decimals', decimal: true),
        field('Minimum fee (RWF)', minimum),
        field('Automatic ceiling (RWF)', ceiling, hint: 'Above it: negotiated'),
        field('Quotations valid (hours)', validity),
        _Box(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              '${trn('Fee')} = ${formatRwf(_n(starting))} + ${trn('road meters')} × ${perMeter.text} RWF (${trn('at least')} ${formatRwf(_n(minimum))}).'
              '${ceilingKm != null ? ' ${trn('Reaches the ceiling at about')} ${ceilingKm.toStringAsFixed(1)} km.' : ''}',
            ),
            const SizedBox(height: 6),
            Row(children: [
              const Text('Example:'),
              const SizedBox(width: 6),
              SizedBox(
                width: 80,
                child: WebInput(controller: exampleKm, keyboardType: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => setState(() {})),
              ),
              const SizedBox(width: 6),
              Expanded(child: Text('km → ${negotiated ? '${trn('special delivery')} (${trn('formula')} ${formatRwf(fee)} ${trn('is not charged')})' : formatRwf(fee)}')),
            ]),
            const SizedBox(height: 4),
            const Text('Above the ceiling, the customer and the kitchen agree a price instead.'),
          ]),
        ),
        if (actionError != null) ErrorNote(error: actionError),
        if (note.isNotEmpty && actionError == null) Text(note, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Tone.green.foreground(context))),
        if (editable)
          Wrap(spacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
            WebButton(label: busy ? 'Saving…' : 'Save pricing', onPressed: busy ? null : _save),
            if (saved?['updated_at'] != null) Text('${trn('Last saved')} ${formatDate(saved!['updated_at'])}', style: TextStyle(fontSize: 11, color: p.faint)),
            if (saved?['saved'] != true) Text('Using the starting values (not saved yet).', style: TextStyle(fontSize: 11, color: p.faint)),
          ]),
      ])),
    );
  }
}

class _RequestsCard extends StatefulWidget {
  const _RequestsCard({this.openRequest});

  final String? openRequest;

  @override
  State<_RequestsCard> createState() => _RequestsCardState();
}

class _RequestsCardState extends State<_RequestsCard> {
  late final session = context.read<AdminSession>();
  String status = '';
  String search = '';
  int page = 1;
  late final query = Query<Json>(
    () async => jmap(await session.api.specialDeliveries({'status': status, 'search': search, 'page': page, 'limit': 20})),
    client: session.client,
  );

  @override
  void initState() {
    super.initState();
    final id = widget.openRequest;
    if (id != null && id.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _open(id));
    }
  }

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  void apply(VoidCallback change) {
    setState(change);
    query.load();
  }

  Future<void> _open(String id) async {
    await showAppSheet<void>(context, _RequestSheet(id: id));
    if (mounted) query.load();
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return SectionCard(
      title: 'Special delivery negotiations',
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: spaced([
        Text('Requests outside a kitchen\'s coverage or above the automatic ceiling.', style: TextStyle(fontSize: 12, color: p.muted)),
        WebSelect<String>(
          value: status,
          options: {'': 'All statuses', for (final s in _statuses) s: _words(s)},
          onChanged: (v) => apply(() {
            status = v;
            page = 1;
          }),
        ),
        WebSearchInput(
          hint: 'Reference, e.g. SD-000124',
          onSubmit: (v) => apply(() {
            search = v.trim();
            page = 1;
          }),
        ),
        QueryView<Json>(
          query: query,
          builder: (context, data) {
            final items = jlist(data['items']);
            if (items.isEmpty) return const EmptyState(icon: Icons.local_shipping_outlined, title: 'No special delivery requests.');
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final item in items)
                InkWell(
                  onTap: () => _open(jstr(item['id'])),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                        Text(jstr(item['reference']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.text)),
                        ToneBadge(jstr(item['status_label']).isEmpty ? _words(jstr(item['status'])) : jstr(item['status_label']), tone: item['status'] == 'disputed' ? Tone.red : Tone.slate),
                      ]),
                      Text(
                        '${jstr(jmap(item['customer'])['name'])} → ${jstr(jmap(item['vendor'])['name'])} · ${jstr(jmap(item['destination_district'])['name']).isNotEmpty ? jstr(jmap(item['destination_district'])['name']) : jstr(jmap(item['delivery_location'])['address'])}',
                        style: TextStyle(fontSize: 12, color: p.muted),
                      ),
                      Text(
                        '${item['agreed_fee_rwf'] != null ? '${formatRwf(item['agreed_fee_rwf'])} ${trn('agreed')}' : item['active_quotation'] != null ? '${formatRwf(jmap(item['active_quotation'])['fee_rwf'])} ${trn('quoted')}' : '—'} · ${formatDate(item['updated_at'])}',
                        style: TextStyle(fontSize: 12, color: p.muted),
                      ),
                    ]),
                  ),
                ),
              Pager.of(data, onPage: (n) => apply(() => page = n)),
            ]);
          },
        ),
      ])),
    );
  }
}

class _RequestSheet extends StatefulWidget {
  const _RequestSheet({required this.id});

  final String id;

  @override
  State<_RequestSheet> createState() => _RequestSheetState();
}

class _RequestSheetState extends State<_RequestSheet> with BusyState {
  late final session = context.read<AdminSession>();
  Json? request;
  Object? loadError;
  String outcome = 'completed';
  String note = '';
  final resolution = TextEditingController();
  final reduction = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    resolution.dispose();
    reduction.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final data = jmap(await session.api.specialDelivery(widget.id));
      if (mounted) setState(() => request = data);
    } catch (err) {
      if (mounted) setState(() => loadError = err);
    }
  }

  Future<void> _resolve() async {
    final cut = int.tryParse(reduction.text.trim()) ?? 0;
    final ok = await run(() async {
      await session.api.resolveSpecialDeliveryDispute(widget.id, {
        'outcome': outcome,
        'resolution': resolution.text.trim(),
        if (outcome != 'customer_cancelled' && cut > 0) 'fee_reduction_rwf': cut,
      });
      await _load();
    });
    if (ok && mounted) setState(() => note = 'Dispute resolved.');
  }

  Widget _label(String text) {
    final p = Palette.of(context);
    return Padding(padding: const EdgeInsets.only(top: 8, bottom: 4), child: Text(text.toUpperCase(), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: p.muted)));
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final r = request;
    if (r == null) {
      return SheetScaffold(title: 'Special delivery', children: [loadError != null ? ErrorNote(error: loadError) : const LoadingBlock()]);
    }
    final customer = jmap(r['customer']);
    final vendor = jmap(r['vendor']);
    final order = jmap(r['order']);
    final dispute = jmap(r['dispute']);
    final location = jmap(r['delivery_location']);
    final event = jmap(r['event']);
    final small = TextStyle(fontSize: 12, color: p.text);
    return SheetScaffold(title: '${trn('Special delivery')} ${jstr(r['reference'])}', children: [
      Text('${jstr(customer['name'])} ${jstr(customer['phone'])} → ${jstr(vendor['name'])} ${jstr(vendor['phone'])}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.text)),
      const SizedBox(height: 4),
      ToneBadge(jstr(r['status_label']).isEmpty ? _words(jstr(r['status'])) : jstr(r['status_label']), tone: r['status'] == 'disputed' ? Tone.red : Tone.slate),
      _label('Where'),
      Text(jstr(location['address']), style: small),
      if (jmap(r['destination_district']).isNotEmpty) Text('${jstr(jmap(r['destination_district'])['name'])} ${trn('district')}', style: small),
      _label('When'),
      Text(formatDate(r['requested_delivery_at']), style: small),
      if (event['event_at'] != null) Text('${trn('Event')}: ${formatDate(event['event_at'])}', style: small),
      _label('What'),
      Text([jstr(event['package_name']), if (event['guests'] != null) '${jstr(event['guests'])} ${trn('guests')}'].where((x) => x.isNotEmpty).join(' · ').ifEmpty('—'), style: small),
      if (jstr(event['description']).isNotEmpty) Text(jstr(event['description']), style: small),
      if (r['agreed_fee_rwf'] != null) ...[
        const SizedBox(height: 8),
        Text(
          '${trn('Agreed')} ${formatRwf(r['agreed_fee_rwf'])} ${trn('on')} ${formatDate(r['agreed_at'])}${order.isNotEmpty ? ' · ${trn('order')} ${jstr(order['order_number'])} (${jstr(order['status'])}, ${jstr(order['payment_status'])})' : ''}',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Tone.green.foreground(context)),
        ),
      ],
      if (dispute.isNotEmpty) ...[
        const SizedBox(height: 8),
        _Box(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${trn('Dispute by the')} ${dispute['raised_by'] == 'vendor' ? trn('kitchen') : trn('customer')} · ${formatDate(dispute['raised_at'])}', style: const TextStyle(fontWeight: FontWeight.w700)),
            Text(jstr(dispute['reason'])),
            if (jstr(dispute['resolution']).isNotEmpty) Text('${trn('Resolved')}: ${jstr(dispute['resolution'])}'),
            if (jint(dispute['fee_reduced_by_rwf']) > 0)
              Text(
                '${trn('Delivery fee reduced by')} ${formatRwf(dispute['fee_reduced_by_rwf'])}${jint(dispute['refund_rwf']) > 0 ? ', ${formatRwf(dispute['refund_rwf'])} ${trn('refunded')}' : ' (${trn('off the unpaid balance')})'}.',
              ),
          ]),
        ),
      ],
      if (r['status'] == 'disputed' && session.can('deliveries:write')) ...[
        _label('Resolve the dispute'),
        WebSelect<String>(
          value: outcome,
          options: const {
            'completed': 'Delivered — close as completed',
            'delivery_confirmed': 'Back to confirmed (delivery still to happen)',
            'customer_cancelled': 'Cancel the arrangement',
          },
          onChanged: (v) => setState(() => outcome = v),
        ),
        const SizedBox(height: 8),
        if (outcome == 'customer_cancelled')
          Text('The order is cancelled and everything the customer paid is refunded automatically (less any refund already given).', style: TextStyle(fontSize: 11, color: p.muted))
        else
          WebField(
            label: 'Reduce the delivery fee by (RWF)',
            hint: Text(
              '${trn('Optional. At most')} ${formatRwf(order['delivery_fee_rwf'] ?? 0)}. ${trn('Comes off any unpaid balance first; what the customer already overpaid is refunded. The kitchen is paid that much less.')}',
            ),
            child: WebInput(
              controller: reduction,
              hint: '0',
              enabled: order.isNotEmpty && order['payment_status'] == 'paid',
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(8)],
            ),
          ),
        const SizedBox(height: 8),
        TextField(
          controller: resolution,
          maxLines: 3,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(hintText: trn('What was decided (both sides see this)')),
        ),
        const SizedBox(height: 8),
        if (actionError != null) ErrorNote(error: actionError),
        Align(
          alignment: Alignment.centerLeft,
          child: WebButton(label: busy ? 'Saving…' : 'Resolve', onPressed: busy || resolution.text.trim().isEmpty ? null : _resolve),
        ),
        if (order['payout_on_hold'] == true)
          Padding(padding: const EdgeInsets.only(top: 6), child: Text('The kitchen\'s payout for this order is on hold until the dispute is resolved.', style: TextStyle(fontSize: 11, color: p.muted))),
      ],
      if (note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(note, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Tone.green.foreground(context)))),
      if (jlist(r['refunds']).isNotEmpty) ...[
        _label('Refunds'),
        for (final refund in jlist(r['refunds']))
          Text(
            '${formatRwf(refund['amount_rwf'])} · ${jstr(refund['kind_label'])} · ${jstr(refund['status_label'])} · ${trn('to')} ${jstr(jmap(refund['destination'])['label'])}${jstr(refund['reference']).isNotEmpty ? ' · ref ${jstr(refund['reference'])}' : ''}',
            style: small,
          ),
      ],
      if (jlist(r['quotations']).isNotEmpty) ...[
        _label('Quotations'),
        for (final q in jlist(r['quotations']))
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: q['status'] == 'accepted' ? Tone.green.foreground(context) : p.divider),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text('${trn('Quotation')} ${jstr(q['reference'])}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.muted))),
                Text((q['expired'] == true ? 'expired' : jstr(q['status'])).toUpperCase(), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: p.muted)),
              ]),
              Text(formatRwf(q['fee_rwf']), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: p.text)),
              if (q['proposed_delivery_at'] != null) Text('${trn('Delivery')}: ${formatDate(q['proposed_delivery_at'])}', style: small),
              if (jlist(q['arrangements']).isNotEmpty || jstr(q['arrangement_description']).isNotEmpty)
                Text(
                  '${jlist(q['arrangements']).map((a) => jstr(a['label'])).join(', ')}${jstr(q['arrangement_description']).isNotEmpty ? ' — ${jstr(q['arrangement_description'])}' : ''}',
                  style: small,
                ),
              if (jstr(jmap(q['destination'])['address']).isNotEmpty) Text('${trn('To')}: ${jstr(jmap(q['destination'])['address'])}', style: small),
            ]),
          ),
      ],
      _label('Chat (read only)'),
      if (jlist(r['messages']).isEmpty)
        Text('No messages.', style: TextStyle(fontSize: 12, color: p.muted))
      else
        for (final m in jlist(r['messages']))
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              '${jstr(m['author_role']).toUpperCase()} ${formatDate(m['created_at'])}: ${m['kind'] == 'image' ? trn('photo') : m['kind'] == 'location' ? '📍 ${jstr(jmap(m['location'])['label'])} (${jstr(jmap(m['location'])['latitude'])}, ${jstr(jmap(m['location'])['longitude'])})' : jstr(m['body'])}',
              style: small,
            ),
          ),
      _label('History'),
      for (final h in jlist(r['status_history']))
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(
            '${_words(jstr(h['to']))} · ${jstr(h['actor_role'])} · ${formatDate(h['at'])}${jstr(h['reason']).isNotEmpty ? '\n${jstr(h['reason'])}' : ''}',
            style: small,
          ),
        ),
    ]);
  }
}

/// A soft box around a few lines of explanation (the website's grey panels).
class _Box extends StatelessWidget {
  const _Box({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: p.divider)),
      child: DefaultTextStyle.merge(style: TextStyle(fontSize: 12, color: p.text), child: child),
    );
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}
