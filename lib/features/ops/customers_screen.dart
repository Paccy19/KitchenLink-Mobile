import 'package:flutter/material.dart' hide Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/formatters.dart';
import '../../i18n/kl_text.dart';
import '../../i18n/language.dart';
import 'ops_kit.dart';

/// The kitchen's customers, their loyalty points and discounts, and what
/// guests say (the website's VendorCustomersPage).
class CustomersScreen extends ConsumerStatefulWidget {
  const CustomersScreen({super.key});

  @override
  ConsumerState<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends ConsumerState<CustomersScreen> {
  String? tab;

  @override
  Widget build(BuildContext context) {
    final ws = ref.watch(workspaceProvider).value ?? const KitchenWorkspace();
    final tabs = {
      if (ws.canIn('customers.view')) 'customers': 'Customers',
      if (ws.canIn('customers.feedback')) 'feedback': 'Feedback',
      if (ws.canIn('customers.reviews') || ws.canIn('customers.feedback')) 'reviews': 'Public reviews',
    };
    final current = tabs.containsKey(tab) ? tab! : (tabs.isEmpty ? 'customers' : tabs.keys.first);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Customers'),
        actions: [
          if (ws.canIn('notifications.customer'))
            IconButton(
              tooltip: trn('Message customers'),
              onPressed: () => showModalBottomSheet<void>(context: context, isScrollControlled: true, showDragHandle: true, builder: (_) => const _NotifySheet()),
              icon: const Icon(Icons.campaign_outlined),
            ),
        ],
      ),
      body: Column(children: [
        if (tabs.length > 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: SizedBox(width: double.infinity, child: Segments<String>(value: current, options: tabs, onChanged: (v) => setState(() => tab = v))),
          ),
        Expanded(
          child: switch (current) {
            'feedback' => const _Feedback(key: ValueKey('feedback')),
            'reviews' => const _Feedback(key: ValueKey('reviews'), reviews: true),
            _ => const _CustomersTab(),
          },
        ),
      ]),
    );
  }
}

class _CustomersTab extends ConsumerStatefulWidget {
  const _CustomersTab();

  @override
  ConsumerState<_CustomersTab> createState() => _CustomersTabState();
}

class _CustomersTabState extends ConsumerState<_CustomersTab> with OpsPage {
  final search = TextEditingController();

  @override
  Future<Object?> fetch() => api.get('/vendor/customers', query: {if (search.text.trim().isNotEmpty) 'q': search.text.trim(), 'limit': 60});

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final saved = await showModalBottomSheet<bool>(context: context, isScrollControlled: true, showDragHandle: true, builder: (_) => const _AddCustomer());
    if (saved == true) {
      await load(silent: true);
      if (mounted) showSuccess(context, 'Customer added.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: ws.canIn('customers.manage') ? FloatingActionButton.extended(onPressed: _add, icon: const Icon(Icons.person_add_alt), label: const Text('Add customer')) : null,
      body: body(header: [
        TextField(
          controller: search,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => load(),
          decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: trn('Name, phone or tag')),
        ),
        const SizedBox(height: 10),
      ], (json) {
        final list = asJsonList(json['customers']);
        if (list.isEmpty) {
          return [const EmptyState(icon: Icons.handshake_outlined, title: 'No customers yet', message: 'App customers appear here once they order. Add regulars to give them loyalty points.')];
        }
        final small = Theme.of(context).textTheme.bodySmall;
        return [
          for (final c in list)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AppCard(
                onTap: ws.canIn('customers.profiles')
                    ? () async {
                        await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _CustomerScreen(customerId: str(c['id']))));
                        load(silent: true);
                      }
                    : null,
                padding: const EdgeInsets.all(12),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Wrap(spacing: 4, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                        Text(str(c['name']), style: const TextStyle(fontWeight: FontWeight.w900)),
                        if (boolOf(c['app_customer'])) const StatusChip(label: 'App', tone: Tone.info, dense: true),
                        for (final t in stringList(c['tags'])) StatusChip(label: t, tone: Tone.neutral, dense: true),
                      ]),
                      Text(
                        [str(c['phone']), '${intOf(c['orders_count'])} ${tr('orders')}', if (c['last_order_at'] != null) '${tr('last')} ${whenLabel(c['last_order_at'])}'].where((s) => s.isNotEmpty).join(' · '),
                        style: small,
                      ),
                    ]),
                  ),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text(formatRwf(intOf(c['total_spent_rwf'])), style: const TextStyle(fontWeight: FontWeight.w900)),
                    Text('${intOf(c['loyalty_points'])} pts${intOf(c['discount_percent']) > 0 ? ' · ${intOf(c['discount_percent'])}% off' : ''}', style: small),
                  ]),
                ]),
              ),
            ),
          const SizedBox(height: 70),
        ];
      }),
    );
  }
}

class _AddCustomer extends ConsumerStatefulWidget {
  const _AddCustomer();

  @override
  ConsumerState<_AddCustomer> createState() => _AddCustomerState();
}

class _AddCustomerState extends ConsumerState<_AddCustomer> {
  final name = TextEditingController();
  final phone = TextEditingController();
  final notes = TextEditingController();
  bool busy = false;

  @override
  void dispose() {
    name.dispose();
    phone.dispose();
    notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => busy = true);
    try {
      await ref.read(apiClientProvider).post('/vendor/customers', data: {'name': name.text.trim(), 'phone': phone.text.trim().isEmpty ? null : phone.text.trim(), 'notes': notes.text.trim()});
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
          Text('Add a customer', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          TextField(controller: name, autofocus: true, onChanged: (_) => setState(() {}), decoration: InputDecoration(labelText: trn('Name'))),
          const SizedBox(height: 8),
          TextField(controller: phone, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: trn('Phone (optional)'), hintText: '078…')),
          const SizedBox(height: 8),
          TextField(controller: notes, decoration: InputDecoration(labelText: trn('Notes (optional)'), hintText: trn('Allergic to nuts'))),
          const SizedBox(height: 14),
          FilledButton(onPressed: busy || name.text.trim().isEmpty ? null : _save, child: const Text('Save')),
        ]),
      );
}

class _CustomerScreen extends ConsumerStatefulWidget {
  const _CustomerScreen({required this.customerId});
  final String customerId;

  @override
  ConsumerState<_CustomerScreen> createState() => _CustomerScreenState();
}

class _CustomerScreenState extends ConsumerState<_CustomerScreen> with OpsPage {
  final notes = TextEditingController();
  final discount = TextEditingController();
  final points = TextEditingController();
  final reason = TextEditingController();
  bool _seeded = false;

  String get _id => Uri.encodeComponent(widget.customerId);

  @override
  Duration? get every => const Duration(seconds: 60);

  @override
  Future<Object?> fetch() => api.get('/vendor/customers/$_id');

  @override
  void dispose() {
    for (final c in [notes, discount, points, reason]) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _stat(String label, String value) => Expanded(
        child: AppCard(
          padding: const EdgeInsets.all(10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: Theme.of(context).textTheme.bodySmall),
            Text(value, style: const TextStyle(fontWeight: FontWeight.w900)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final c = data;
    if (c != null && !_seeded) {
      _seeded = true;
      notes.text = str(c['notes']);
      discount.text = '${intOf(c['discount_percent'])}';
    }
    return Scaffold(
      appBar: AppBar(title: Text(c == null ? 'Customer' : str(c['name']))),
      body: body((c) {
        final small = Theme.of(context).textTheme.bodySmall;
        return [
          Row(children: [
            _stat(tr('Orders'), '${intOf(c['orders_count'])}'),
            const SizedBox(width: 6),
            _stat(tr('Spent'), formatRwf(intOf(c['total_spent_rwf']))),
          ]),
          const SizedBox(height: 6),
          Row(children: [
            _stat(tr('Points'), '${intOf(c['loyalty_points'])}'),
            const SizedBox(width: 6),
            _stat(tr('Discount'), '${intOf(c['discount_percent'])}%'),
          ]),
          const SizedBox(height: 10),
          Text([str(c['phone']), str(c['email'])].where((s) => s.isNotEmpty).join(' · ').isEmpty ? tr('No contact details') : [str(c['phone']), str(c['email'])].where((s) => s.isNotEmpty).join(' · ')),
          if (ws.canIn('customers.manage')) ...[
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: TextField(controller: notes, decoration: InputDecoration(labelText: trn('Notes about this customer')))),
              const SizedBox(width: 8),
              OutlinedButton(onPressed: busy.isNotEmpty ? null : () => run('n', () => api.patch('/vendor/customers/$_id', data: {'notes': notes.text.trim()}), success: 'Saved.'), child: const Text('Save')),
            ]),
          ],
          if (ws.canIn('customers.discounts')) ...[
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: TextField(controller: discount, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: trn('Standing discount on table bills (%)')))),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: busy.isNotEmpty ? null : () => run('d', () => api.patch('/vendor/customers/$_id', data: {'discount_percent': int.tryParse(discount.text) ?? 0}), success: 'Saved.'),
                child: const Text('Save'),
              ),
            ]),
          ],
          if (ws.canIn('customers.loyalty')) ...[
            const SizedBox(height: 12),
            AppCard(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text('Loyalty points', style: TextStyle(fontWeight: FontWeight.w900)),
                const SizedBox(height: 6),
                Row(children: [
                  SizedBox(
                    width: 100,
                    child: TextField(controller: points, keyboardType: const TextInputType.numberWithOptions(signed: true), decoration: InputDecoration(hintText: trn('+10 or -5'))),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: TextField(controller: reason, decoration: InputDecoration(hintText: trn('Why')))),
                ]),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: busy.isNotEmpty
                      ? null
                      : () async {
                          final r = await run('p', () => api.post('/vendor/customers/$_id/points', data: {'points': int.tryParse(points.text.trim()) ?? 0, 'reason': reason.text.trim()}), success: 'Points changed.');
                          if (r != null) {
                            points.clear();
                            reason.clear();
                          }
                        },
                  child: const Text('Change points'),
                ),
                for (final h in asJsonList(c['loyalty_history']))
                  Text('${intOf(h['points']) > 0 ? '+' : ''}${intOf(h['points'])} · ${str(h['reason'])} · ${whenLabel(h['at'])}', style: small),
              ]),
            ),
          ],
          if (c['orders'] is List) ...[
            const SizedBox(height: 12),
            const SectionHeader('Order history'),
            for (final o in asJsonList(c['orders']))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  Expanded(child: Text('${str(o['order_number'])} · ${stringList(o['items']).join(', ')}')),
                  Text(formatRwf(intOf(o['total_rwf'])), style: const TextStyle(fontWeight: FontWeight.w800)),
                ]),
              ),
          ],
        ];
      }),
    );
  }
}

class _Feedback extends ConsumerStatefulWidget {
  const _Feedback({super.key, this.reviews = false});
  final bool reviews;

  @override
  ConsumerState<_Feedback> createState() => _FeedbackState();
}

class _FeedbackState extends ConsumerState<_Feedback> with OpsPage {
  @override
  Future<Object?> fetch() => api.get('/vendor/feedback', query: widget.reviews ? {'public': 'true'} : null);

  Future<void> _reply(Json f) async {
    final text = await askText(context, title: 'Reply', hint: 'Your reply', required: true, confirmLabel: 'Send');
    if (text == null || text.length < 2) return;
    await run(str(f['id']), () => api.post('/vendor/feedback/${Uri.encodeComponent(str(f['id']))}/reply', data: {'reply': text}), success: 'Reply sent.');
  }

  @override
  Widget build(BuildContext context) {
    return body((json) {
      final rows = asJsonList(json['feedback']);
      final avg = json['average_rating'];
      final small = Theme.of(context).textTheme.bodySmall;
      return [
        Row(children: [
          Expanded(
            child: AppCard(
              padding: const EdgeInsets.all(10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Average rating', style: small),
                Text(avg == null || avg == 0 ? '—' : '$avg ★', style: const TextStyle(fontWeight: FontWeight.w900)),
              ]),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: AppCard(
              padding: const EdgeInsets.all(10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Ratings', style: small),
                Text('${intOf(json['count'])}', style: const TextStyle(fontWeight: FontWeight.w900)),
              ]),
            ),
          ),
        ]),
        const SizedBox(height: 10),
        if (rows.isEmpty) const EmptyState(icon: Icons.star_outline, title: 'No feedback yet', message: 'Guests can rate their order from the table page.'),
        for (final f in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: AppCard(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Text('★' * intOf(f['rating']).clamp(0, 5), style: TextStyle(color: toneColors(context, Tone.warning).foreground, fontWeight: FontWeight.w900)),
                  Text('★' * (5 - intOf(f['rating']).clamp(0, 5)), style: TextStyle(color: Theme.of(context).disabledColor)),
                  const Spacer(),
                  Text(whenLabel(f['created_at']), style: small),
                ]),
                Text(strOrNull(f['comment']) ?? tr('No comment')),
                Text(
                  [str(f['name']), str(f['table']), str(f['order_number']), if (boolOf(f['is_public'])) tr('public')].where((s) => s.isNotEmpty).join(' · '),
                  style: small,
                ),
                if (strOrNull(f['reply']) != null)
                  Padding(padding: const EdgeInsets.only(top: 6), child: Note('${str(f['replied_by'])}: ${f['reply']}', tone: Tone.brand))
                else if (ws.canIn('customers.complaints'))
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(onPressed: busy.isNotEmpty ? null : () => _reply(f), icon: const Icon(Icons.reply, size: 18), label: const Text('Reply')),
                  ),
              ]),
            ),
          ),
      ];
    });
  }
}

class _NotifySheet extends ConsumerStatefulWidget {
  const _NotifySheet();

  @override
  ConsumerState<_NotifySheet> createState() => _NotifySheetState();
}

class _NotifySheetState extends ConsumerState<_NotifySheet> {
  final title = TextEditingController();
  final body = TextEditingController();
  bool busy = false;
  int? sent;

  @override
  void dispose() {
    title.dispose();
    body.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => busy = true);
    try {
      final r = asJson(await ref.read(apiClientProvider).post('/vendor/customers/notify', data: {'title': title.text.trim(), 'body': body.text.trim()}));
      if (mounted) setState(() => sent = intOf(r['sent']));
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
          Text('Message your customers', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          const Text('Goes to the app customers who ordered from you in the last 90 days, as a KitchenLink notification. At most 3 a day.', style: TextStyle(fontSize: 12)),
          const SizedBox(height: 12),
          TextField(controller: title, onChanged: (_) => setState(() {}), decoration: InputDecoration(labelText: trn('Title'))),
          const SizedBox(height: 8),
          TextField(controller: body, minLines: 2, maxLines: 4, decoration: InputDecoration(labelText: trn('Message'))),
          if (sent != null) Padding(padding: const EdgeInsets.only(top: 8), child: Note('Sent to $sent ${sent == 1 ? 'customer' : 'customers'}.', tone: Tone.success)),
          const SizedBox(height: 12),
          FilledButton.icon(onPressed: busy || title.text.trim().isEmpty ? null : _send, icon: const Icon(Icons.send_rounded), label: const Text('Send')),
        ]),
      );
}
