import 'dart:convert';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../i18n/kl_text.dart';
import '../../i18n/language.dart';
import 'ops_kit.dart';

/// Operations settings (the website's VendorOperationsPage): when dine-in
/// guests pay, table ordering, partial service, stock deduction, team alerts,
/// loyalty, who delivers, closing tables and table bookings. Each part is
/// sent only when the person's role may change it, exactly like the website.
class OperationsSettingsScreen extends ConsumerStatefulWidget {
  const OperationsSettingsScreen({super.key});

  @override
  ConsumerState<OperationsSettingsScreen> createState() => _OperationsSettingsScreenState();
}

class _OperationsSettingsScreenState extends ConsumerState<OperationsSettingsScreen> {
  Map<String, dynamic>? s;
  Object? error;
  bool saving = false;
  int generation = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => error = null);
    try {
      final r = asJson(await ref.read(apiClientProvider).get('/vendor/operations'));
      if (mounted) setState(() => _take(r));
    } catch (e) {
      if (mounted) setState(() => error = e);
    }
  }

  // A deep, editable copy of what the server sent.
  void _take(Json r) {
    s = jsonDecode(jsonEncode(r)) as Map<String, dynamic>;
    generation++;
  }

  Map<String, dynamic> _part(String key) => (s![key] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};

  Future<void> _save(KitchenWorkspace ws) async {
    final st = s!;
    bool can(String p) => ws.canIn(p);
    num n(Object? v, [num fallback = 0]) => v is num ? v : num.tryParse('$v') ?? fallback;
    final body = <String, dynamic>{};
    if (can('settings.payment_preferences') || can('finance.settings')) body['payment_timing'] = st['payment_timing'];
    if (can('settings.operational_rules')) {
      body.addAll({
        'table_ordering_enabled': st['table_ordering_enabled'],
        'allow_partial_service': st['allow_partial_service'],
        'inventory_auto_deduct': st['inventory_auto_deduct'],
        'require_packing': st['require_packing'],
        'session_close': st['session_close'],
        'escalate_after_minutes': n(st['escalate_after_minutes'], 5),
      });
    }
    if (st['reservations'] != null && (can('settings.operational_rules') || can('reservations.edit'))) {
      final r = _part('reservations');
      body['reservations'] = {
        for (final k in const ['enabled_online', 'require_confirmation', 'keep_deposit_on_no_show', 'preorders']) k: r[k],
        for (final k in const ['duration_minutes', 'buffer_minutes', 'max_party', 'refund_deposit_hours', 'reminder_minutes']) k: n(r[k]),
        if (can('reservations.deposits') || can('finance.settings')) 'deposit_per_guest_rwf': n(r['deposit_per_guest_rwf']),
      };
    }
    if (st['delivery'] != null && (can('delivery.settings') || can('settings.operational_rules'))) {
      final d = _part('delivery');
      body['delivery'] = {'own_couriers_first': d['own_couriers_first'] == true, 'courier_window_minutes': n(d['courier_window_minutes'], 5)};
    }
    final alerts = {
      for (final t in asJsonList(st['alert_types']))
        if (can(str(t['setting'])) || can('settings.notifications')) str(t['id']): _part('alerts')[str(t['id'])] != false,
    };
    if (alerts.isNotEmpty) body['alerts'] = alerts;
    if (can('customers.loyalty') || can('settings.operational_rules')) {
      final l = _part('loyalty');
      body['loyalty'] = {'enabled': l['enabled'], 'earn_per_rwf': n(l['earn_per_rwf']), 'point_value_rwf': n(l['point_value_rwf'])};
    }
    setState(() => saving = true);
    try {
      final r = asJson(await ref.read(apiClientProvider).put('/vendor/operations', data: body));
      if (!mounted) return;
      setState(() => _take(r));
      showSuccess(context, 'Saved.');
    } catch (e) {
      if (mounted) await reportFailure(context, e);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ws = ref.watch(workspaceProvider).value ?? const KitchenWorkspace();
    bool can(String p) => ws.canIn(p);
    final st = s;
    final small = Theme.of(context).textTheme.bodySmall;
    if (st == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Operations settings')),
        body: error != null ? ErrorState(error: error!, onRetry: _load) : const Center(child: CircularProgressIndicator()),
      );
    }
    Widget toggle(bool on, VoidCallback? onTap, String title, [String hint = '']) => SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: on,
          onChanged: onTap == null ? null : (_) => setState(onTap),
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
          subtitle: hint.isEmpty ? null : Text(hint, style: small),
        );
    Widget number(String label, Object? value, ValueChanged<String> onChanged, {String? hint}) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: TextFormField(
            key: ValueKey('$generation-$label'),
            initialValue: '${value ?? ''}',
            keyboardType: TextInputType.number,
            onChanged: onChanged,
            decoration: InputDecoration(labelText: trn(label), helperText: hint == null ? null : trn(hint), helperMaxLines: 3),
          ),
        );
    Widget card(List<Widget> children, {String? title, String? intro}) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: AppCard(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (title != null) Text(title, style: const TextStyle(fontWeight: FontWeight.w900)),
              if (intro != null) Padding(padding: const EdgeInsets.only(top: 2, bottom: 6), child: Text(intro, style: small)),
              ...children,
            ]),
          ),
        );
    final alerts = _part('alerts');
    final loyalty = st['loyalty'] == null ? null : _part('loyalty');
    final delivery = st['delivery'] == null ? null : _part('delivery');
    final close = st['session_close'] == null ? null : _part('session_close');
    final res = st['reservations'] == null ? null : _part('reservations');
    final timingHint = {'preparation': 'Departments start once the bill is paid.', 'collection': 'Food can be prepared, but leaves the counter only once paid.'};
    return Scaffold(
      appBar: AppBar(title: const Text('Operations settings')),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: FilledButton(onPressed: saving ? null : () => _save(ws), child: Text(saving ? 'Saving…' : 'Save settings')),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
          card(
            title: 'When do dine-in guests pay?',
            intro: 'App orders are always paid in the app first. A change here counts for new orders only.',
            [
              RadioGroup<String>(
                groupValue: str(st['payment_timing']),
                onChanged: (v) => setState(() => st['payment_timing'] = v),
                child: Column(children: [
                  for (final t in asJsonList(st['payment_timings']))
                    RadioListTile<String>(
                      contentPadding: EdgeInsets.zero,
                      value: str(t['id']),
                      title: Text(str(t['label']), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                      subtitle: Text(timingHint[str(t['gate'])] ?? 'The cashier settles the bill at the end.', style: small),
                    ),
                ]),
              ),
            ],
          ),
          card([
            toggle(st['table_ordering_enabled'] == true, () => st['table_ordering_enabled'] = st['table_ordering_enabled'] != true, 'Guests can order from table QR codes'),
            toggle(st['allow_partial_service'] == true, () => st['allow_partial_service'] = st['allow_partial_service'] != true, 'Serve items as soon as each department is done'),
            toggle(st['inventory_auto_deduct'] == true, () => st['inventory_auto_deduct'] = st['inventory_auto_deduct'] != true, 'Take stock off automatically from recipes'),
          ]),
          if (asJsonList(st['alert_types']).isNotEmpty)
            card(title: 'Team alerts', intro: 'They go to the inbox of the right people. Each person can turn some off for themselves.', [
              for (final t in asJsonList(st['alert_types']))
                () {
                  final id = str(t['id']);
                  final mayChange = can(str(t['setting'])) || can('settings.notifications');
                  return toggle(
                    alerts[id] != false,
                    mayChange ? () => st['alerts'] = {...alerts, id: alerts[id] == false} : null,
                    str(t['label']),
                    mayChange ? '' : 'Your role cannot change this one.',
                  );
                }(),
            ]),
          if (loyalty != null)
            card([
              toggle(loyalty['enabled'] == true, () => st['loyalty'] = {...loyalty, 'enabled': loyalty['enabled'] != true}, 'Loyalty points'),
              if (loyalty['enabled'] == true) ...[
                number('1 point for every (RWF)', loyalty['earn_per_rwf'], (v) => st['loyalty'] = {..._part('loyalty'), 'earn_per_rwf': v}),
                number('1 point is worth (RWF)', loyalty['point_value_rwf'], (v) => st['loyalty'] = {..._part('loyalty'), 'point_value_rwf': v}),
              ],
            ]),
          if (delivery != null && (can('delivery.settings') || can('settings.operational_rules')))
            card(title: 'Who delivers your orders', [
              toggle(
                delivery['own_couriers_first'] == true,
                () => st['delivery'] = {...delivery, 'own_couriers_first': delivery['own_couriers_first'] != true},
                'Our couriers first',
                'Nearby delivery orders go to your own couriers (staff with the Delivery Driver role) first. If none of them takes it in time, KitchenLink delivery workers get it. When your courier delivers, your kitchen keeps the delivery fee.',
              ),
              if (delivery['own_couriers_first'] == true)
                number('Minutes your couriers have to take it', delivery['courier_window_minutes'] ?? 5, (v) => st['delivery'] = {..._part('delivery'), 'courier_window_minutes': v},
                    hint: 'After this, the order goes to KitchenLink delivery workers (1–60).'),
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text('On Deliveries you can still give an order to one of your couriers, or send it to KitchenLink workers, until a KitchenLink worker takes it.', style: small),
              ),
            ]),
          if (close != null && can('settings.operational_rules'))
            card(title: 'New orders, packing and closing tables', [
              toggle(st['require_packing'] == true, () => st['require_packing'] = st['require_packing'] != true, 'Pack delivery and pickup orders before they leave'),
              number('Warn the managers when an order waits (minutes)', st['escalate_after_minutes'] ?? 5, (v) => st['escalate_after_minutes'] = v,
                  hint: 'After how many minutes with nobody accepting a new order we send an urgent alert and an SMS. 0 = never.'),
              Text('A table can close when…', style: small?.copyWith(fontWeight: FontWeight.w800)),
              for (final (key, title) in const [
                ('orders_complete', 'Every order is served or cancelled'),
                ('paid', 'The bill is paid'),
                ('packing_resolved', 'Leftovers and takeaway are handed over'),
                ('requests_resolved', 'No guest request is still open'),
              ])
                toggle(close[key] == true, () => st['session_close'] = {...close, key: close[key] != true}, title, key == 'paid' ? 'A manager with the override permission can still close it, with a reason.' : ''),
            ]),
          if (res != null && (can('settings.operational_rules') || can('reservations.edit')))
            card(title: 'Table bookings', [
              for (final (key, title, hint) in const [
                ('enabled_online', 'Guests can book a table from your kitchen page', ''),
                ('require_confirmation', 'You confirm online bookings yourself', 'Off: a free table is held for the guest straight away.'),
                ('preorders', 'Guests can order dishes ahead', 'Sent to the kitchen when they are seated, never earlier.'),
                ('keep_deposit_on_no_show', "Keep the deposit if guests don't come", ''),
              ])
                toggle(res[key] == true, () => st['reservations'] = {...res, key: res[key] != true}, title, hint),
              const SizedBox(height: 6),
              for (final (key, label) in [
                ('duration_minutes', 'Table time (min)'),
                ('buffer_minutes', 'Gap between bookings (min)'),
                ('max_party', 'Largest online party'),
                ('refund_deposit_hours', 'Deposit back if cancelled (hours before)'),
                ('reminder_minutes', 'Remind before (min)'),
                if (can('reservations.deposits') || can('finance.settings')) ('deposit_per_guest_rwf', 'Deposit per guest (RWF, 0 = none)'),
              ])
                number(label, res[key], (v) => st['reservations'] = {..._part('reservations'), key: v}),
            ]),
        ]),
      ),
    );
  }
}
